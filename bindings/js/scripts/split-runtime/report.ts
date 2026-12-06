// 原型报告：分析整程序 all.js 的顶层切分结果，不改动任何构建产物。
// usage: (cd bindings/js && node scripts/split-runtime/report.ts moonbit-dist/all.js)
import { readFile } from "node:fs/promises";
import { gzipSync } from "node:zlib";
import { parseAst } from "vite-plus";
import {
  aliasesFromExports,
  analyzeTopLevel,
  checkSplit,
  componentsOf,
  planSplit,
  type EsNode,
} from "./analyze.ts";

const file = process.argv[2];
if (!file) {
  console.error("usage: node scripts/split-runtime/report.ts <all.js>");
  process.exit(2);
}
const code = await readFile(file, "utf8");
const kb = (n: number) => `${(n / 1024).toFixed(1)} KB`;
const gz = (text: string) => gzipSync(Buffer.from(text)).length;

const t0 = performance.now();
const top = analyzeTopLevel(parseAst(code) as unknown as EsNode);
const parseMs = performance.now() - t0;
const byType = new Map<string, number>();
for (const s of top.statements) byType.set(s.type, (byType.get(s.type) ?? 0) + 1);
console.log(
  `file: ${kb(code.length)} | top-level statements: ${top.statements.length} | names: ${top.declIndex.size} | analyze: ${parseMs.toFixed(0)} ms`,
);
console.log(`statement types: ${[...byType.entries()].map(([k, v]) => `${k}=${v}`).join(", ")}`);
console.log(
  `exporter at ${top.exporter}, exports: ${Object.keys(top.exportMap).length} | callbacks in immediate context: ${top.callbacksInImmediateContext}`,
);

const components = componentsOf(top, aliasesFromExports(top));
console.log(`components: ${components.length} (${components.map((c) => c.name).join(", ")})`);

const plan = planSplit(top, components);
const violations = checkSplit(top, plan);
const text = (statements: number[]) =>
  statements.map((i) => code.slice(top.statements[i]!.start, top.statements[i]!.end)).join("\n");
const gzText = (statements: number[]) => gz(text(statements));
console.log(
  `split plan: init module ${plan.init.statements.length} statements, ${kb(plan.init.bytes)} raw, gz≈${kb(gzText(plan.init.statements))}`,
);
console.log(
  `  unreachable functions: ${plan.unreachable.length} (${kb(plan.unreachable.reduce((n, i) => n + top.statements[i]!.end - top.statements[i]!.start, 0))})`,
);
console.log(
  `  violations: ${violations.length}${violations.length ? " → " + JSON.stringify(violations.slice(0, 5)) : ""}`,
);
for (const m of plan.modules
  .slice(1)
  .sort((x, y) => y.bytes - x.bytes)
  .slice(0, 14)) {
  console.log(
    `  module ${m.id}: ${m.components.length === 1 ? m.components[0] : `(shared: ${m.components.length})`} statements=${m.statements.length} bytes=${kb(m.bytes)} gz≈${kb(gzText(m.statements))} imports=${m.imports.reduce((n, i) => n + i.names.length, 0)}`,
  );
}
const own = plan.modules.slice(1).filter((m) => m.components.length === 1);
const gzs = own.map((m) => gzText(m.statements)).sort((x, y) => x - y);
console.log(
  `per-component function modules: ${own.length} | own gz median ≈ ${kb(gzs[Math.floor(gzs.length / 2)] ?? 0)} (min ${kb(gzs[0] ?? 0)}, max ${kb(gzs[gzs.length - 1] ?? 0)})`,
);
console.log(
  `sum gz (init + modules): ${kb(gzText(plan.init.statements) + plan.modules.slice(1).reduce((n, m) => n + gzText(m.statements), 0))}`,
);
