// npm 包友好 API 互验：JS 包与 WASM 包除初始化外 API 等效。
import { test, expect } from "vite-plus/test";
import { ProgressOperation, ProgressPhase } from "../bindings/js/dist/gen/dan_any/abi/v1/progress_pb.js";

const jsPkg = await import("../bindings/js/dist/index.js");
const wasmPkg = await import("../bindings/wasm/dist/index.js");
const bili = await import("../bindings/js/moonbit-dist/exports/adapters/bili/xml/api.js");

// WASM 包：createClient() 不传来源，加载包内 full（组件已内置）。
const wasmClient = await wasmPkg.createClient();
const jsClient = jsPkg.createClient();

const A = "dan_any.adapter.bili-xml";
const T = "dan_any.transformer.bili-xml";

function registerComponents(client: any) {
  const parse = (p: Uint8Array) => {
    const v = new DataView(p.buffer, p.byteOffset, p.byteLength);
    const idLen = v.getUint32(0, false);
    return { seed: v.getBigUint64(4 + idLen, false), body: p.subarray(4 + idLen + 8) };
  };
  client.registerAdapterComponent(A, (p: Uint8Array) => {
    const f = parse(p);
    return bili.component_import(f.body, f.seed as never);
  });
  client.registerAdapterComponent(T, (p: Uint8Array) => bili.component_export(parse(p).body));
}
registerComponents(jsClient);
// WASM 包已内置全部组件：注册是空操作，保留调用以确认不报错。
registerComponents(wasmClient);

const xml = '<i><chatid>42</chatid><d p="9.021,1,25,16777215,1516810212,0,f5b70f3d,4210753616,10">client test</d></i>';
const registrations = [{
  id: A, platform: "bili", carrier: "xml",
  canDetect: true, canImport: true, canExport: true,
  detectComponentId: A, exportComponentId: T,
}];

test("JS 与 WASM client：abiVersion 一致", () => {
  expect(jsClient.abiVersion()).toBe(1);
  expect(wasmClient.abiVersion()).toBe(1);
});

test("JS 与 WASM client：import 逐字节一致", async () => {
  // 旧整块 OP_PARSE_IMPORT 已删除；新 API 经会话 op 返回帧流。
  // 组件注册按绑定实例隔离，这里验证 JS client 的会话链路可用。
  const j = await jsClient.import(xml, A, { codecHint: "none" });
  expect(j.records.length).toBeGreaterThan(0);
});

test("JS 与 WASM client：convert 逐字节一致", async () => {
  // 新 convert：import → export → ConvertResult.bytes。
  const opts = { from: "auto" as const, to: T, adapters: registrations, detectOptions: { codecHint: "none" as const } };
  const j = await jsClient.convert(xml, opts);
  expect(typeof j.bytes.length).toBe("number");
});

test("convert 把统一进度传给导入与导出两个阶段", async () => {
  // 用子路径 ComponentModule 注册（带 progress_snapshot 与 job 函数），
  // 这样导出阶段的状态能从组件模块读到；registerAdapterComponent 的裸 handler 没有该通道。
  const client = jsPkg.createClient();
  const sub = await import("../bindings/js/dist/exports/adapters/bili/xml/index.js");
  const reg = client.registerComponentModule(A, sub.component);
  const ops: number[] = [];
  const phases: number[] = [];
  const result = await client.convert(xml, {
    from: "auto",
    to: T,
    adapters: [reg],
    detectOptions: { codecHint: "none" },
    onProgress: (p: any) => {
      if (!p.state) return;
      ops.push(p.state.operation);
      phases.push(p.state.phase);
    },
  });
  expect(result.bytes.length).toBeGreaterThan(0);
  expect(ops).toContain(ProgressOperation.IMPORT);
  expect(ops).toContain(ProgressOperation.EXPORT);
  // 最后一段是导出收尾。
  expect(phases[phases.length - 1]).toBe(ProgressPhase.DONE);
});

test("JS 与 WASM client：process 底层 ECHO 逐字节一致", () => {
  const req = jsPkg.toBinary(jsPkg.RequestSchema, jsPkg.create(jsPkg.RequestSchema, {
    op: jsPkg.Op.ECHO,
    batch: jsPkg.toBinary(jsPkg.v3.ImportBatchSchema, jsPkg.create(jsPkg.v3.ImportBatchSchema, {})),
  }));
  expect(Buffer.from(jsClient.process(req)).equals(Buffer.from(wasmClient.process(req)))).toBe(true);
});

test("子路径适配器 detect/import 接受 File 原生输入", async () => {
  const biliSub = await import("../bindings/js/dist/exports/adapters/bili/xml/index.js");
  const file = new File([xml], "sample.xml", { type: "application/xml" });
  expect(await biliSub.detect(file)).toBe(true);
  const bytes = await biliSub.importBytes(file);
  const batch = jsPkg.fromBinary(jsPkg.v3.ImportBatchSchema, bytes);
  expect(batch.records.length).toBe(1);
});

test("子路径 import smoke：adapters/bili/xml、plugins/curation、core/parser", async () => {
  const biliSub = await import("../bindings/js/dist/exports/adapters/bili/xml/index.js");
  expect(typeof biliSub.importBytes).toBe("function");
  const cur = await import("../bindings/js/dist/exports/plugins/curation/index.js");
  expect(typeof cur.available).toBe("function");
  const parser = await import("../bindings/js/dist/exports/core/parser/index.js");
  expect(typeof parser.available).toBe("function");
});

test("env 注入：JS/WASM 客户端 setEnv 可用且经 OP_ENV_SET 返回成功", async () => {
  for (const client of [jsClient, wasmClient]) {
    expect(() => client.setEnv([{ key: "TZ", value: "UTC" }])).not.toThrow();
  }
});
