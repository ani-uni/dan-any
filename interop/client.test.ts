// npm 包友好 API 互验：JS 包与 WASM 包除初始化外 API 等效。
import { test, expect } from "vite-plus/test";
import { ProgressOperation, ProgressPhase } from "../bindings/js/dist/gen/dan_any/v3/progress_pb.js";

const jsPkg = await import("../bindings/js/dist/index.js");
const wasmPkg = await import("../bindings/wasm/dist/index.js");
const bili = await import("../bindings/js/dist/exports/adapters/bili/xml/index.js");

// WASM 包：createClient() 不传来源，加载包内 full（组件已内置）。
const wasmClient = await wasmPkg.createClient();
const jsClient = jsPkg.createClient();

const A = "dan_any.adapter.bili-xml";

const xml = '<i><chatid>42</chatid><d p="9.021,1,25,16777215,1516810212,0,f5b70f3d,4210753616,10">client test</d></i>';

test("JS 与 WASM client：abiVersion 一致", () => {
  expect(jsClient.abiVersion()).toBe(1);
  expect(wasmClient.abiVersion()).toBe(1);
});

test("JS client：import 经 client.use() 注册后可用", async () => {
  const client = jsPkg.createClient();
  client.use(bili.component);
  const j = await client.import(xml, A, { codecHint: "none" });
  expect(j.records.length).toBeGreaterThan(0);
});

test("WASM client：零样板 detect/convert（内置适配器）", async () => {
  const result = await wasmClient.convert(xml, { from: "bili-xml", to: "bili-xml" });
  expect(result.bundle.records.length).toBeGreaterThan(0);
  expect(result.bytes.length).toBeGreaterThan(0);
});

test("convert 把统一进度传给导入与导出两个阶段", async () => {
  const client = jsPkg.createClient();
  client.use(bili.component);
  const ops: number[] = [];
  const phases: number[] = [];
  await client.convert(xml, {
    from: "bili-xml",
    to: "bili-xml",
    onProgress: (p: any) => {
      if (!p.state) return;
      ops.push(p.state.operation);
      phases.push(p.state.phase);
    },
  });
  expect(ops).toContain(ProgressOperation.IMPORT);
  expect(ops).toContain(ProgressOperation.EXPORT);
  expect(phases[phases.length - 1]).toBe(ProgressPhase.DONE);
});

test("JS 与 WASM client：process 底层 ECHO 逐字节一致", () => {
  const req = jsPkg.toBinary(jsPkg.RequestSchema, jsPkg.create(jsPkg.RequestSchema, {
    payload: {
      case: "echo",
      value: jsPkg.create(jsPkg.EchoRequestSchema, {
        bundle: jsPkg.toBinary(jsPkg.v3.DanmakuBundleSchema, jsPkg.create(jsPkg.v3.DanmakuBundleSchema, {})),
      }),
    },
  }));
  expect(Buffer.from(jsClient.process(req)).equals(Buffer.from(wasmClient.process(req)))).toBe(true);
});

test("子路径适配器 detect/import 接受 File 原生输入", async () => {
  const biliSub = await import("../bindings/js/dist/exports/adapters/bili/xml/index.js");
  const file = new File([xml], "sample.xml", { type: "application/xml" });
  expect(await biliSub.detect(file)).toBe(true);
  const bytes = await biliSub.importBytes(file);
  const bundle = jsPkg.fromBinary(jsPkg.v3.DanmakuBundleSchema, bytes);
  expect(bundle.records.length).toBe(1);
});

test("子路径 import smoke：adapters/bili/xml、plugins/curation、core/parser", async () => {
  const biliSub = await import("../bindings/js/dist/exports/adapters/bili/xml/index.js");
  expect(typeof biliSub.importBytes).toBe("function");
  const cur = await import("../bindings/js/dist/exports/plugins/curation/index.js");
  expect(typeof cur.available).toBe("function");
  const parser = await import("../bindings/js/dist/exports/core/parser/index.js");
  expect(typeof parser.available).toBe("function");
});

test("env 注入：JS/WASM 客户端 setEnv 可用且经 EnvSet 返回成功", async () => {
  for (const client of [jsClient, wasmClient]) {
    expect(() => client.setEnv([{ key: "TZ", value: "UTC" }])).not.toThrow();
  }
});
