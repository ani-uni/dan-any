// 把整程序 MoonBit JS（moonbit-dist/all.js）按组件切分成模块的 Rolldown 插件。
//
// 只在 vp pack 时使用，不随包发布。分析全部在 analyze.ts 里（纯函数，可单测）。
// 步骤：
//   1. buildStart 读入 all.js，分析顶层语句与组件可达性，按强连通分量合并成模块；
//   2. resolveId 把各 TS 入口对 moonbit-dist/<…>/api.js 的导入改指向虚拟入口模块；
//   3. load 为每个模块/入口生成代码（原始语句按原顺序拼接，跨模块引用变成具名 import）。
// 初始化顺序不安全时直接让构建失败，不带着隐患发布。

import { readFile } from "node:fs/promises";
import { dirname, resolve } from "node:path";
import {
  aliasesFromExports,
  analyzeTopLevel,
  checkSplit,
  componentsOf,
  planSplit,
  type EsNode,
  type SplitPlan,
  type TopLevel,
} from "./analyze.ts";

const MODULE_PREFIX = "\0dan-any-mb:module:";
const ENTRY_PREFIX = "\0dan-any-mb:entry:";

interface SplitState {
  source: string;
  top: TopLevel;
  plan: SplitPlan;
  /** 组件名 → 这个组件的导出名 → 局部名。 */
  entryExports: Map<string, Map<string, string>>;
}

export interface RuntimeSplitOptions {
  /** all.js 的路径；默认相对插件文件位置（bindings/js/moonbit-dist/all.js）。 */
  allJs?: string;
}

/** npm 子路径 → 组件别名（`-` 与 `/` 换成 `_`，与生成器一致）。 */
function aliasOf(npmPath: string): string {
  return npmPath.replace(/[-/]/g, "_");
}

/** 把 TS 入口里对 MoonBit 产物的导入路径映射到组件名；不认识时返回 null。 */
function componentOfImport(file: string): string | null {
  const marker = "moonbit-dist/";
  const at = file.lastIndexOf(marker);
  if (at < 0) return null;
  const rest = file.slice(at + marker.length);
  if (rest === "api.js") return "main";
  const match = /^exports\/(.+)\/api\.js$/.exec(rest);
  return match ? aliasOf(match[1]!) : null;
}

function analyze(source: string, program: EsNode): SplitState {
  const top = analyzeTopLevel(program);
  const components = componentsOf(top, aliasesFromExports(top));
  const plan = planSplit(top, components);
  const violations = checkSplit(top, plan);
  if (violations.length > 0) {
    const detail = violations
      .slice(0, 10)
      .map((v) =>
        v.kind === "writes-top-level"
          ? `  函数「${v.name}」@${v.statement} 给顶层绑定赋值，切分后写给导入绑定会抛错`
          : `  语句 ${v.statement}（${top.statements[v.statement]!.type}）不能提升到组件模块`,
      )
      .join("\n");
    throw new Error(`dan-any split: 切分安全检查未通过，共 ${violations.length} 处：\n${detail}`);
  }
  // 入口模块还要导出它自己的组件入口（这些名字可能没有其它模块引用，不在 plan 的导出集里）。
  const entryExports = new Map<string, Map<string, string>>();
  for (const component of components) {
    const module = plan.entryModule.get(component.name);
    if (module === undefined) throw new Error(`dan-any split: 组件 ${component.name} 没有入口模块`);
    const exported = new Map<string, string>();
    for (const [name, local] of Object.entries(top.exportMap)) {
      const owner =
        component.name === "main"
          ? name.startsWith("dan_any_")
            ? "main"
            : null
          : name.startsWith(`${component.name}__`)
            ? component.name
            : null;
      if (owner !== component.name) continue;
      exported.set(component.name === "main" ? name : name.slice(component.name.length + 2), local);
    }
    entryExports.set(component.name, exported);
  }
  return { source, top, plan, entryExports };
}

function assertSafeNaming(state: SplitState): void {
  for (const module of state.plan.modules) {
    const declared = new Set(module.statements.flatMap((i) => state.top.statements[i]!.declares));
    for (const { names } of module.imports) {
      for (const name of names) {
        if (declared.has(name)) {
          throw new Error(`dan-any split: 模块 ${module.id} 同时声明并导入 ${name}`);
        }
      }
    }
  }
}

/** 模块代码：先导入依赖，再按原顺序拼接语句，最后导出被别的模块用到的名字。 */
function moduleCode(state: SplitState, id: number): string {
  const module = state.plan.modules[id]!;
  const lines: string[] = [];
  for (const dep of module.imports) {
    lines.push(`import { ${dep.names.join(", ")} } from "${MODULE_PREFIX}${dep.from}";`);
  }
  for (const index of module.statements) {
    const s = state.top.statements[index]!;
    lines.push(state.source.slice(s.start, s.end));
  }
  const exported = new Set(module.exports);
  // 入口模块自己的导出名。
  for (const names of state.entryExports.values()) {
    for (const local of names.values()) {
      if (module.statements.some((i) => state.top.statements[i]!.declares.includes(local))) {
        exported.add(local);
      }
    }
  }
  if (exported.size > 0) lines.push(`export { ${[...exported].sort().join(", ")} };`);
  return `${lines.join("\n")}\n`;
}

/** 入口模块代码：从模块里导入入口函数，再按包内的导出名重新导出。 */
function entryCode(state: SplitState, component: string): string {
  const module = state.plan.entryModule.get(component);
  const exported = state.entryExports.get(component);
  if (module === undefined || !exported) {
    throw new Error(`dan-any split: 未分析的组件 ${component}`);
  }
  const locals = [...new Set(exported.values())].sort();
  const lines =
    locals.length > 0 ? [`import { ${locals.join(", ")} } from "${MODULE_PREFIX}${module}";`] : [];
  const specs = [...exported.entries()]
    .map(([name, local]) => (name === local ? local : `${local} as ${name}`))
    .sort();
  if (specs.length > 0) lines.push(`export { ${specs.join(", ")} };`);
  return `${lines.join("\n")}\n`;
}

/** 创建切分插件。测试可以直接调用 analyze/plan 相关的纯函数，不必经过打包器。 */
export function createRuntimeSplitPlugin(options: RuntimeSplitOptions = {}) {
  const allJs = options.allJs ?? new URL("../../.split/all.js", import.meta.url).pathname;
  let state: SplitState | null = null;
  const known = (component: string) => state?.entryExports.has(component) ?? false;

  return {
    name: "dan-any:runtime-split",
    async buildStart(this: { parse: (code: string) => EsNode; info?: (message: string) => void }) {
      let source: string;
      try {
        source = await readFile(allJs, "utf8");
      } catch {
        throw new Error(
          `dan-any split: 缺少整程序 JS 产物 ${allJs}。先运行 ./scripts/build-js.sh（它会产出 bindings/js/.split/all.js）。`,
        );
      }
      state = analyze(source, this.parse(source));
      assertSafeNaming(state);
      const sizes = state.plan.modules.reduce((n, m) => n + m.bytes, 0);
      const shared = state.plan.modules.filter((m) => m.id > 0 && m.components.length > 1);
      this.info?.(
        `dan-any split: 初始化模块 + ${state.plan.modules.length - 1} 个组件模块（${shared.length} 个共享），` +
          `${(sizes / 1024).toFixed(0)} KB 进图，丢弃 ${state.plan.unreachable.length} 条不可达函数`,
      );
    },
    resolveId(
      this: { resolve: (source: string, importer: string) => string | null },
      source: string,
      importer: string | undefined,
    ) {
      if (source.startsWith(MODULE_PREFIX) || source.startsWith(ENTRY_PREFIX)) return source;
      if (!importer) return null;
      const file = source.startsWith(".") ? resolve(dirname(importer), source) : source;
      const component = componentOfImport(file);
      if (!component || !known(component)) return null;
      return `${ENTRY_PREFIX}${component}`;
    },
    load(id: string) {
      if (!state) return null;
      if (id.startsWith(ENTRY_PREFIX)) {
        return { code: entryCode(state, id.slice(ENTRY_PREFIX.length)), moduleSideEffects: true };
      }
      if (id.startsWith(MODULE_PREFIX)) {
        return {
          code: moduleCode(state, Number(id.slice(MODULE_PREFIX.length))),
          moduleSideEffects: true,
        };
      }
      return null;
    },
  };
}
