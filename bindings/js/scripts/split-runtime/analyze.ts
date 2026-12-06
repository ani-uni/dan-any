// 整程序 MoonBit JS 的顶层切分分析。与打包器无关的纯函数：输入 ESTree 形态的 Program
// （Rolldown 插件的 this.parse 或 Vite 的 parseAst），输出每个顶层语句的声明与引用、
// 按组件可达性分出的组、组之间的依赖，以及初始化顺序检查的结果。

/** ESTree 节点的最小结构（带 start / end 源码偏移）。 */
export interface EsNode {
  type: string;
  start: number;
  end: number;
  [key: string]: unknown;
}

interface Scope {
  names: ReadonlySet<string>;
  parent: Scope | null;
}

const isNode = (v: unknown): v is EsNode =>
  typeof v === "object" && v !== null && typeof (v as EsNode).type === "string";
const isIdent = (v: unknown): v is EsNode & { name: string } =>
  isNode(v) && v.type === "Identifier";
const nodes = (v: unknown): EsNode[] => (Array.isArray(v) ? v.filter(isNode) : []);
const isFunction = (n: EsNode): boolean =>
  n.type === "FunctionExpression" || n.type === "ArrowFunctionExpression";

/** 节点的全部子节点（按对象键的出现顺序）。 */
function childNodes(node: EsNode): EsNode[] {
  const out: EsNode[] = [];
  for (const [key, value] of Object.entries(node)) {
    if (key === "type" || key === "start" || key === "end") continue;
    if (isNode(value)) out.push(value);
    else if (Array.isArray(value)) out.push(...nodes(value));
  }
  return out;
}

/** 不进入嵌套函数地遍历一个函数的内部。 */
function walkWithinFunction(node: EsNode, fn: (n: EsNode) => void): void {
  fn(node);
  if (node.type === "FunctionDeclaration" || isFunction(node)) return;
  for (const child of childNodes(node)) walkWithinFunction(child, fn);
}

/** 绑定模式里声明的名字。 */
function patternNames(pattern: unknown, into: Set<string>): void {
  if (!isNode(pattern)) return;
  switch (pattern.type) {
    case "Identifier":
      into.add(pattern.name as string);
      return;
    case "ObjectPattern":
      for (const p of nodes(pattern.properties)) {
        patternNames(isNode(p.value) ? p.value : p.argument, into);
      }
      return;
    case "ArrayPattern":
      for (const element of nodes(pattern.elements)) patternNames(element, into);
      return;
    case "AssignmentPattern":
      patternNames(pattern.left, into);
      return;
    case "RestElement":
      patternNames(pattern.argument, into);
      return;
    default:
      return;
  }
}

/** 一个函数作用域内被提升的名字：var 声明与任意块深度的函数声明。 */
function hoistedNames(body: unknown, into: Set<string>): void {
  if (!isNode(body)) return;
  walkWithinFunction(body, (n) => {
    if (n.type === "VariableDeclaration" && n.kind === "var") {
      for (const d of nodes(n.declarations)) patternNames(d.id, into);
    } else if (n.type === "FunctionDeclaration" && isIdent(n.id)) {
      into.add(n.id.name);
    }
  });
}

/** 一个语句列表里直接声明的词法名字（let / const / class / 函数声明）。 */
function lexicalNames(statements: EsNode[]): Set<string> {
  const names = new Set<string>();
  for (const s of statements) {
    if (s.type === "VariableDeclaration" && s.kind !== "var") {
      for (const d of nodes(s.declarations)) patternNames(d.id, names);
    } else if (
      (s.type === "FunctionDeclaration" || s.type === "ClassDeclaration") &&
      isIdent(s.id)
    ) {
      names.add(s.id.name);
    }
  }
  return names;
}

const unwrapParens = (n: unknown): EsNode | null => {
  let cur = isNode(n) ? n : null;
  while (cur && cur.type === "ParenthesizedExpression")
    cur = isNode(cur.expression) ? cur.expression : null;
  return cur;
};

/**
 * 收集一个顶层语句对顶层名字的引用。
 * immediate 是「模块求值时就会执行到」的引用；函数体、实例字段初始化器里的引用要等调用才发生，不算。
 */
class ReferenceCollector {
  readonly refs = new Set<string>();
  readonly immediate = new Set<string>();
  /** 对顶层名字的写入（赋值、复合赋值、自增自减）。ESM 里写给导入绑定会抛错，必须与声明同模块。 */
  readonly writes = new Set<string>();
  /** 模块求值时作为调用参数出现的函数（回调）：其函数体是否立即执行取决于被调用方。 */
  callbacksInImmediateContext = 0;

  private readonly topLevelNames: ReadonlySet<string>;

  constructor(topLevelNames: ReadonlySet<string>) {
    this.topLevelNames = topLevelNames;
  }

  run(statement: EsNode): void {
    const scope: Scope = { names: this.topLevelNames, parent: null };
    switch (statement.type) {
      case "FunctionDeclaration":
        this.visitFunction(statement, scope);
        return;
      case "VariableDeclaration":
        for (const d of nodes(statement.declarations)) {
          this.visitPatternRefs(d.id, scope, true);
          this.visit(d.init, scope, true);
        }
        return;
      case "ClassDeclaration":
        this.visitClass(statement, scope, true, false);
        return;
      default:
        this.visit(statement, scope, true);
    }
  }

  private isTopLevel(name: string, scope: Scope): boolean {
    // 最外层作用域就是顶层本身（它的名字集合等于 topLevelNames），只检查嵌套作用域。
    for (let s: Scope | null = scope; s && s.parent; s = s.parent) {
      if (s.names.has(name)) return false;
    }
    return this.topLevelNames.has(name);
  }

  private reference(node: EsNode & { name: string }, scope: Scope, immediate: boolean): void {
    if (!this.isTopLevel(node.name, scope)) return;
    this.refs.add(node.name);
    if (immediate) this.immediate.add(node.name);
  }

  /** 赋值目标：标识符算写入；成员访问只算读它的对象。 */
  private writeTarget(target: unknown, scope: Scope): void {
    if (isIdent(target)) {
      if (!this.isTopLevel(target.name, scope)) return;
      this.writes.add(target.name);
      this.refs.add(target.name);
      this.immediate.add(target.name);
      return;
    }
    this.visitPatternWrite(target, scope);
  }

  private visitPatternWrite(pattern: unknown, scope: Scope): void {
    if (!isNode(pattern)) return;
    switch (pattern.type) {
      case "Identifier":
        this.writeTarget(pattern, scope);
        return;
      case "ObjectPattern":
        for (const p of nodes(pattern.properties)) {
          if (p.type === "Property") {
            if (p.computed) this.visit(p.key, scope, true);
            this.visitPatternWrite(p.value, scope);
          } else {
            this.visitPatternWrite(p.argument, scope);
          }
        }
        return;
      case "ArrayPattern":
        for (const element of nodes(pattern.elements)) this.visitPatternWrite(element, scope);
        return;
      case "AssignmentPattern":
        this.visitPatternWrite(pattern.left, scope);
        this.visit(pattern.right, scope, true);
        return;
      case "RestElement":
        this.visitPatternWrite(pattern.argument, scope);
        return;
      default:
        this.visit(pattern, scope, true);
    }
  }

  private visitAssignment(node: EsNode, scope: Scope, immediate: boolean): void {
    const operator = node.operator as string;
    if (operator === "=") this.writeTarget(node.left, scope);
    else {
      // 复合赋值既读又写。
      this.writeTarget(node.left, scope);
    }
    this.visit(node.right, scope, immediate);
  }

  private visitUpdate(node: EsNode, scope: Scope): void {
    const arg = unwrapParens(node.argument);
    if (isIdent(arg)) this.writeTarget(arg, scope);
    else this.visit(node.argument, scope, true);
  }

  /** 绑定模式里「不是声明」的部分：计算属性键与默认值表达式。 */
  private visitPatternRefs(pattern: unknown, scope: Scope, immediate: boolean): void {
    if (!isNode(pattern)) return;
    switch (pattern.type) {
      case "Identifier":
        return;
      case "ObjectPattern":
        for (const p of nodes(pattern.properties)) {
          if (p.type === "Property") {
            if (p.computed) this.visit(p.key, scope, immediate);
            this.visitPatternRefs(p.value, scope, immediate);
          } else {
            this.visitPatternRefs(p.argument, scope, immediate);
          }
        }
        return;
      case "ArrayPattern":
        for (const element of nodes(pattern.elements))
          this.visitPatternRefs(element, scope, immediate);
        return;
      case "AssignmentPattern":
        this.visitPatternRefs(pattern.left, scope, immediate);
        this.visit(pattern.right, scope, immediate);
        return;
      case "RestElement":
        this.visitPatternRefs(pattern.argument, scope, immediate);
        return;
      default:
        this.visit(pattern, scope, immediate);
    }
  }

  private visitBlockBody(block: EsNode, scope: Scope, immediate: boolean): void {
    const body = nodes(block.body);
    const blockScope: Scope = { names: lexicalNames(body), parent: scope };
    for (const s of body) this.visit(s, blockScope, immediate);
  }

  /** 函数的参数与函数体在调用时才求值，函数体内的引用一律不算 immediate。 */
  private visitFunction(fn: EsNode, scope: Scope): void {
    const names = new Set<string>();
    if (fn.type !== "ArrowFunctionExpression" && isIdent(fn.id)) names.add(fn.id.name);
    for (const p of nodes(fn.params)) patternNames(p, names);
    hoistedNames(fn.body, names);
    const fnScope: Scope = { names, parent: scope };
    for (const p of nodes(fn.params)) this.visitPatternRefs(p, fnScope, false);
    if (isNode(fn.body) && fn.body.type === "BlockStatement") {
      this.visitBlockBody(fn.body, fnScope, false);
    } else {
      this.visit(fn.body, fnScope, false);
    }
  }

  private visitClass(cls: EsNode, scope: Scope, immediate: boolean, innerName: boolean): void {
    const names = new Set<string>();
    if (innerName && isIdent(cls.id)) names.add(cls.id.name);
    const classScope: Scope = { names, parent: scope };
    if (cls.superClass) this.visit(cls.superClass, classScope, immediate);
    const body = isNode(cls.body) ? cls.body : cls;
    for (const member of nodes(body.body)) {
      if (member.computed) this.visit(member.key, classScope, immediate);
      const isStatic = member.static === true;
      switch (member.type) {
        case "StaticBlock":
          this.visitBlockBody(member, classScope, immediate);
          break;
        case "PropertyDefinition":
        case "AccessorProperty":
          // 静态字段在类定义时初始化；实例字段在构造时才初始化。
          this.visit(member.value, classScope, immediate && isStatic);
          break;
        default:
          if (isNode(member.value)) this.visitFunction(member.value, classScope);
      }
    }
  }

  private visitCall(node: EsNode, scope: Scope, immediate: boolean): void {
    const callee = unwrapParens(node.callee);
    if (callee && isFunction(callee)) {
      // 立即调用的函数：函数体在模块求值时执行。
      const names = new Set<string>();
      if (callee.type !== "ArrowFunctionExpression" && isIdent(callee.id))
        names.add(callee.id.name);
      for (const p of nodes(callee.params)) patternNames(p, names);
      hoistedNames(callee.body, names);
      const fnScope: Scope = { names, parent: scope };
      for (const p of nodes(callee.params)) this.visitPatternRefs(p, fnScope, immediate);
      if (isNode(callee.body) && callee.body.type === "BlockStatement") {
        this.visitBlockBody(callee.body, fnScope, immediate);
      } else {
        this.visit(callee.body, fnScope, immediate);
      }
    } else if (callee) {
      this.visit(callee, scope, immediate);
    }
    for (const arg of nodes(node.arguments)) {
      const fn = unwrapParens(arg);
      if (fn && isFunction(fn)) {
        if (immediate) this.callbacksInImmediateContext++;
        this.visitFunction(fn, scope);
      } else {
        this.visit(arg, scope, immediate);
      }
    }
  }

  visit(node: unknown, scope: Scope, immediate: boolean): void {
    if (!isNode(node)) return;
    switch (node.type) {
      case "Identifier":
        this.reference(node as EsNode & { name: string }, scope, immediate);
        return;
      case "PrivateIdentifier":
      case "MetaProperty":
      case "BreakStatement":
      case "ContinueStatement":
      case "ImportDeclaration":
      case "EmptyStatement":
        return;
      case "VariableDeclaration":
        // 名字已由所在作用域的预扫描登记，这里只看初始值。
        for (const d of nodes(node.declarations)) {
          this.visitPatternRefs(d.id, scope, immediate);
          this.visit(d.init, scope, immediate);
        }
        return;
      case "FunctionDeclaration":
        this.visitFunction(node, scope);
        return;
      case "FunctionExpression":
      case "ArrowFunctionExpression":
        this.visitFunction(node, scope);
        return;
      case "ClassDeclaration":
        this.visitClass(node, scope, immediate, false);
        return;
      case "ClassExpression":
        this.visitClass(node, scope, immediate, true);
        return;
      case "BlockStatement":
        this.visitBlockBody(node, scope, immediate);
        return;
      case "LabeledStatement":
        this.visit(node.body, scope, immediate);
        return;
      case "ForStatement": {
        const init = node.init;
        const names = new Set<string>();
        if (isNode(init) && init.type === "VariableDeclaration" && init.kind !== "var") {
          for (const d of nodes(init.declarations)) patternNames(d.id, names);
        }
        const loopScope: Scope = { names, parent: scope };
        this.visit(init, loopScope, immediate);
        this.visit(node.test, loopScope, immediate);
        this.visit(node.update, loopScope, immediate);
        this.visit(node.body, loopScope, immediate);
        return;
      }
      case "ForInStatement":
      case "ForOfStatement": {
        const left = node.left;
        const names = new Set<string>();
        if (isNode(left) && left.type === "VariableDeclaration" && left.kind !== "var") {
          for (const d of nodes(left.declarations)) patternNames(d.id, names);
        }
        const loopScope: Scope = { names, parent: scope };
        if (isNode(left) && left.type === "VariableDeclaration") {
          for (const d of nodes(left.declarations))
            this.visitPatternRefs(d.id, loopScope, immediate);
        } else {
          this.visit(left, loopScope, immediate);
        }
        this.visit(node.right, loopScope, immediate);
        this.visit(node.body, loopScope, immediate);
        return;
      }
      case "CatchClause": {
        const names = new Set<string>();
        patternNames(node.param, names);
        const catchScope: Scope = { names, parent: scope };
        this.visitPatternRefs(node.param, catchScope, immediate);
        this.visit(node.body, catchScope, immediate);
        return;
      }
      case "SwitchStatement": {
        const cases = nodes(node.cases);
        const consequents = cases.flatMap((c) => nodes(c.consequent));
        const names = lexicalNames(consequents);
        for (const c of cases) this.visit(c.test, scope, immediate);
        const switchScope: Scope = { names, parent: scope };
        for (const s of consequents) this.visit(s, switchScope, immediate);
        return;
      }
      case "Property":
        // 简写属性 { a } 的 key 与 value 是同一个节点，只走 value。
        if (node.computed) this.visit(node.key, scope, immediate);
        this.visit(node.value, scope, immediate);
        return;
      case "MemberExpression":
        this.visit(node.object, scope, immediate);
        if (node.computed) this.visit(node.property, scope, immediate);
        return;
      case "MethodDefinition":
      case "PropertyDefinition":
        if (node.computed) this.visit(node.key, scope, immediate);
        this.visit(node.value, scope, immediate);
        return;
      case "CallExpression":
      case "NewExpression":
        this.visitCall(node, scope, immediate);
        return;
      case "AssignmentExpression":
        this.visitAssignment(node, scope, immediate);
        return;
      case "UpdateExpression":
        this.visitUpdate(node, scope);
        return;
      case "ExportNamedDeclaration":
        for (const spec of nodes(node.specifiers)) {
          if (isIdent(spec.local)) this.reference(spec.local, scope, immediate);
        }
        this.visit(node.declaration, scope, immediate);
        return;
      default:
        for (const child of childNodes(node)) this.visit(child, scope, immediate);
    }
  }
}

export interface StatementInfo {
  index: number;
  type: string;
  /** 语句声明的第一个顶层名字，没有声明时为空串（仅用于报错信息）。 */
  name: string;
  start: number;
  end: number;
  declares: string[];
  /** 语句内引用到的全部顶层名字（含延迟执行的函数体里的）。 */
  refs: Set<string>;
  /** 模块求值时就会执行到的引用。 */
  immediate: Set<string>;
  /** 对顶层名字的写入。写入方必须与声明同模块。 */
  writes: Set<string>;
}

export interface TopLevel {
  statements: StatementInfo[];
  /** 顶层 `export { … }` 语句的下标；没有时为 -1。它不参与分组，导出由切分插件重新生成。 */
  exporter: number;
  /** 导出名 → 局部名。 */
  exportMap: Record<string, string>;
  /** 顶层名字 → 声明它的语句下标。 */
  declIndex: Map<string, number>;
  callbacksInImmediateContext: number;
}

/**
 * 分析整程序的顶层语句。顶层语句类型不设白名单：MoonBit 会把循环等展开到顶层
 * （`let _tmp = 144; while (true) { … }`），它们同样是模块求值时执行、参与分组的语句。
 * 未知结构由引用收集器按通用遍历处理；不做猜测性改写，只做保守的「同模块」约束。
 */
export function analyzeTopLevel(program: EsNode): TopLevel {
  const body = nodes(program.body);
  const topLevelNames = new Set<string>();
  for (const s of body) {
    if (s.type === "ExportNamedDeclaration") continue;
    if (s.type === "VariableDeclaration") {
      for (const d of nodes(s.declarations)) patternNames(d.id, topLevelNames);
    } else if (
      (s.type === "FunctionDeclaration" || s.type === "ClassDeclaration") &&
      isIdent(s.id)
    ) {
      topLevelNames.add(s.id.name);
    }
  }

  const collector = new ReferenceCollector(topLevelNames);
  const statements: StatementInfo[] = [];
  const exportMap: Record<string, string> = {};
  const declIndex = new Map<string, number>();
  let exporter = -1;
  let callbacks = 0;
  body.forEach((s, index) => {
    if (s.type === "ExportNamedDeclaration") {
      if (isNode(s.declaration)) {
        throw new Error(`dan-any split: 不支持带声明的 export 语句（偏移 ${s.start}）`);
      }
      exporter = index;
      for (const spec of nodes(s.specifiers)) {
        const exported = isNode(spec.exported) ? spec.exported.name : undefined;
        if (!isIdent(spec.local) || typeof exported !== "string") {
          throw new Error(`dan-any split: 无法识别的 export 说明符（偏移 ${s.start}）`);
        }
        exportMap[exported] = spec.local.name;
      }
      return;
    }
    const declares: string[] = [];
    if (s.type === "VariableDeclaration") {
      const names = new Set<string>();
      for (const d of nodes(s.declarations)) patternNames(d.id, names);
      declares.push(...names);
    } else if (isIdent(s.id)) {
      declares.push(s.id.name);
    }
    collector.refs.clear();
    collector.immediate.clear();
    collector.writes.clear();
    collector.callbacksInImmediateContext = 0;
    collector.run(s);
    callbacks += collector.callbacksInImmediateContext;
    for (const name of declares) {
      if (declIndex.has(name)) {
        throw new Error(`dan-any split: 顶层名字 ${name} 声明了多次`);
      }
      declIndex.set(name, index);
    }
    statements.push({
      index,
      type: s.type,
      name: declares[0] ?? "",
      start: s.start,
      end: s.end,
      declares,
      refs: new Set(collector.refs),
      immediate: new Set(collector.immediate),
      writes: new Set(collector.writes),
    });
  });
  return { statements, exporter, exportMap, declIndex, callbacksInImmediateContext: callbacks };
}

/** 包装包导出的函数名；`<别名>__<函数名>` 里别名与函数名以这组名字为界。 */
const COMPONENT_EXPORT_FNS = [
  "component_info",
  "component_detect",
  "component_import",
  "component_export",
  "component_call",
  "set_progress_callback",
  "available",
  "extract_dedupe_keys",
  "filter_by_keys",
];

/** 从导出名里取出全部包装包的别名（npm 路径里的 `-` 与 `/` 换成 `_`）。 */
export function aliasesFromExports(top: TopLevel): string[] {
  const aliases = new Set<string>();
  for (const exported of Object.keys(top.exportMap)) {
    for (const fn of COMPONENT_EXPORT_FNS) {
      const suffix = `__${fn}`;
      if (exported.endsWith(suffix)) {
        aliases.add(exported.slice(0, -suffix.length));
        break;
      }
    }
  }
  return [...aliases].sort();
}

export interface Component {
  /** 组件名（main 或包装包的别名，如 adapters_bili_xml）。 */
  name: string;
  /** 这个组件入口函数所在的语句下标。 */
  roots: number[];
}

/** 由导出名确定组件：`dan_any_*` 是 main，`<别名>__*` 是各包装包。 */
export function componentsOf(top: TopLevel, aliases: readonly string[]): Component[] {
  const roots = new Map<string, number[]>();
  const sorted = [...aliases].sort((a, b) => b.length - a.length);
  for (const [exported, local] of Object.entries(top.exportMap)) {
    const alias = sorted.find((a) => exported.startsWith(`${a}__`));
    const name = alias ?? (exported.startsWith("dan_any_") ? "main" : undefined);
    if (!name) continue;
    const statement = top.declIndex.get(local);
    if (statement === undefined) {
      throw new Error(`dan-any split: 导出 ${exported} 指向的 ${local} 不是顶层名字`);
    }
    const list = roots.get(name) ?? [];
    if (!list.includes(statement)) list.push(statement);
    roots.set(name, list);
  }
  return [...roots.entries()]
    .map(([name, list]) => ({ name, roots: list.sort((a, b) => a - b) }))
    .sort((a, b) => a.name.localeCompare(b.name));
}

export interface SplitModule {
  id: number;
  /** 模块里的语句（下标，按原顺序排列）。 */
  statements: number[];
  bytes: number;
  /** 可达这个模块的组件；共享模块有多个。初始化模块是全部组件。 */
  components: string[];
  /** 需要从别的模块导入的名字。 */
  imports: { from: number; names: string[] }[];
  /** 被别的模块引用的名字。 */
  exports: string[];
}

export interface SplitPlan {
  /** 初始化模块（id 0）：全部非函数声明语句，保持原顺序。 */
  init: SplitModule;
  /** 其余模块：只含函数声明（提升的，跨模块顺序无关）。 */
  modules: SplitModule[];
  /** 没有任何组件入口能到达的函数声明。 */
  unreachable: number[];
  /** 组件名 → 入口函数所在模块号。 */
  entryModule: Map<string, number>;
}

/**
 * 两层切分。
 *
 * 为什么不是「按可达性把任意语句分到组件」：MoonBit 的顶层 `var x = new X()` 在模块求值时
 * 就会调用构造函数，构造函数体里再读别的顶层状态；只按「直接引用」判断初始化顺序不够，
 * 原型方法还可能被动态派发调用。原型实测下来这条反复出问题。
 *
 * 两层模型把不确定性彻底消掉：
 *   - 初始化模块（id 0）放**全部非函数声明语句**，顺序与原来完全一致——初始化顺序问题不存在；
 *   - 其余模块只放函数声明。函数声明在模块实例化阶段就初始化（早于求值），跨模块（含环）都安全；
 *     函数体要等调用才执行，读到的顶层状态与原来同一时刻相同。
 * 函数若直接给顶层绑定赋值（ESM 里写给导入绑定会抛错），则不能被分出去，见 checkSplit。
 */
export function planSplit(top: TopLevel, components: Component[]): SplitPlan {
  const hoistable = (s: StatementInfo) => s.type === "FunctionDeclaration";
  const initStatements: number[] = [];
  const functionStatements: StatementInfo[] = [];
  for (const s of top.statements) {
    if (hoistable(s)) functionStatements.push(s);
    else initStatements.push(s.index);
  }

  // 可达性：沿引用求闭包。初始化语句对每个组件都算起点——它总会被加载，
  // 所以它引用的函数实际上被每个组件使用（于是进共享模块）。
  const statementOf = new Map<string, number>();
  for (const s of top.statements) for (const name of s.declares) statementOf.set(name, s.index);
  const deps = new Map<number, number[]>();
  for (const s of top.statements) {
    const out: number[] = [];
    for (const name of s.refs) {
      const target = statementOf.get(name);
      if (target !== undefined && target !== s.index) out.push(target);
    }
    deps.set(s.index, out);
  }
  const byIndex = new Map(top.statements.map((s) => [s.index, s]));
  const reach = (roots: number[]): Set<number> => {
    const seen = new Set<number>();
    const stack = [...roots];
    while (stack.length) {
      const i = stack.pop()!;
      if (seen.has(i)) continue;
      seen.add(i);
      stack.push(...(deps.get(i) ?? []));
    }
    return seen;
  };

  const initStatementsForReach = initStatements;
  const ownersOf = new Map<number, string[]>();
  for (const c of components) {
    for (const i of reach([...c.roots, ...initStatementsForReach])) {
      const list = ownersOf.get(i);
      if (list) list.push(c.name);
      else ownersOf.set(i, [c.name]);
    }
  }

  const groupsByOwners = new Map<string, number[]>();
  const unreachable: number[] = [];
  for (const s of functionStatements) {
    const owners = [...new Set(ownersOf.get(s.index) ?? [])].sort();
    if (owners.length === 0) {
      unreachable.push(s.index);
      continue;
    }
    const key = owners.join("\u0000");
    const list = groupsByOwners.get(key);
    if (list) list.push(s.index);
    else groupsByOwners.set(key, [s.index]);
  }

  const init: SplitModule = {
    id: 0,
    statements: initStatements.sort((x, y) => x - y),
    bytes: 0,
    components: components.map((c) => c.name).sort(),
    imports: [],
    exports: [],
  };
  const modules: SplitModule[] = [init];
  for (const [key, statements] of groupsByOwners.entries()) {
    const owners = key.split("\u0000");
    modules.push({
      id: modules.length,
      statements: statements.sort((x, y) => x - y),
      bytes: 0,
      components: owners,
      imports: [],
      exports: [],
    });
  }

  // 语句 → 模块。
  const moduleOf = new Map<number, number>();
  init.statements.forEach((i) => moduleOf.set(i, 0));
  for (const m of modules.slice(1)) m.statements.forEach((i) => moduleOf.set(i, m.id));
  const nameModule = new Map<string, number>();
  for (const s of top.statements) {
    const m = moduleOf.get(s.index);
    if (m === undefined) continue;
    for (const name of s.declares) nameModule.set(name, m);
  }
  for (const m of modules) {
    m.bytes = m.statements.reduce((n, i) => n + (byIndex.get(i)!.end - byIndex.get(i)!.start), 0);
  }

  // 导入/导出。
  const importNames = modules.map(() => new Map<number, Set<string>>());
  const exportNames = modules.map(() => new Set<string>());
  for (const s of top.statements) {
    const from = moduleOf.get(s.index);
    if (from === undefined) continue;
    for (const name of s.refs) {
      const to = nameModule.get(name);
      if (to === undefined || to === from) continue;
      let names = importNames[from]!.get(to);
      if (!names) importNames[from]!.set(to, (names = new Set<string>()));
      names!.add(name);
      exportNames[to]!.add(name);
    }
  }
  modules.forEach((m, i) => {
    m.imports = [...importNames[i]!.entries()]
      .map(([from, names]) => ({ from, names: [...names].sort() }))
      .sort((x, y) => x.from - y.from);
    m.exports = [...exportNames[i]!].sort();
  });

  const entryModule = new Map<string, number>();
  for (const c of components) {
    for (const root of c.roots) {
      const m = moduleOf.get(root);
      if (m !== undefined) entryModule.set(c.name, m);
    }
  }
  return { init, modules, unreachable, entryModule };
}

export interface SplitViolation {
  statement: number;
  name: string;
  kind: "writes-top-level" | "not-hoistable";
}

/**
 * 切分计划的安全检查：
 *   1. 初始化模块之外的模块只能含函数声明（它们是提升的，跨模块求值顺序无关）；
 *   2. 函数声明不得给顶层绑定赋值（ESM 里写给导入绑定会抛错；必须并进初始化模块或报错）。
 */
export function checkSplit(top: TopLevel, plan: SplitPlan): SplitViolation[] {
  const violations: SplitViolation[] = [];
  for (const m of plan.modules.slice(1)) {
    for (const i of m.statements) {
      const s = top.statements[i]!;
      if (s.type !== "FunctionDeclaration") {
        violations.push({ statement: i, name: s.name, kind: "not-hoistable" });
      } else if (s.writes.size > 0) {
        violations.push({ statement: i, name: s.name, kind: "writes-top-level" });
      }
    }
  }
  return violations;
}
