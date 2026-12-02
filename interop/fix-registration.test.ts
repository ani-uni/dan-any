// 回归测试：registerComponentModule 按 role 分发 + OP_DETECT/IMPORT 走注册表 + 插件目录修正。
import { test, expect } from "vite-plus/test";

const jsPkg = await import("../bindings/js/dist/index.js");
const biliSub = await import("../bindings/js/dist/exports/adapters/bili/xml/index.js");
const detaoluSub = await import("../bindings/js/dist/exports/plugins/detaolu/index.js");

const A = "dan_any.adapter.bili-xml";
const T = "dan_any.transformer.bili-xml";
const xml = '<i><chatid>42</chatid><d p="9.021,1,25,16777215,1516810212,0,f5b70f3d,4210753616,10">role test</d></i>';

test("registerComponentModule 返回元数据，detect/import/export 各自独立", () => {
  const client = jsPkg.createClient();
  const reg = client.registerComponentModule(A, biliSub.component);

  expect(reg.id).toBe(A);
  expect(reg.componentId).toBe(A);
  expect(reg.detectComponentId).toBe(`${A}:detect`);
  expect(reg.exportComponentId).toBe(T);
  expect(reg.platform).toBe("bili");
  expect(reg.carrier).toBe("xml");
  expect(reg.canDetect).toBe(true);
  expect(reg.canImport).toBe(true);
  expect(reg.canExport).toBe(true);

  // detect 组件注册在 id:detect，export 注册在 transformer id —— 互不覆盖。
  // 直接调 detect key：返回 1 字节 [1]（命中）；旧实现会误调 component_import 返回 ImportBatch。
  const idBytes = new TextEncoder().encode(`${A}:detect`);
  const inputBytes = new TextEncoder().encode(xml);
  const frame = new Uint8Array(4 + idBytes.length + inputBytes.length);
  new DataView(frame.buffer).setUint32(0, idBytes.length, false);
  frame.set(idBytes, 4);
  frame.set(inputBytes, 4 + idBytes.length);
  const req = jsPkg.toBinary(jsPkg.RequestSchema, jsPkg.create(jsPkg.RequestSchema, {
    op: jsPkg.Op.COMPONENT_CALL,
    componentId: `${A}:detect`,
    componentPayload: frame,
  }));
  const resp = jsPkg.fromBinary(jsPkg.ResponseSchema, client.process(req));
  expect(resp.status).toBe(0);
  expect(Array.from(resp.componentResult!)).toEqual([1]);
  // export key 返回 XML 字节（而非 ImportBatch）由下面的 convert 测试覆盖。
});

test("用 registerComponentModule 返回的 registration 直接 convert 成功", async () => {
  const client = jsPkg.createClient();
  const reg = client.registerComponentModule(A, biliSub.component);
  const result = await client.convert(xml, {
    from: "auto",
    to: T,
    adapters: [reg],
    detectOptions: { codecHint: "none" },
  });
  expect(result.inputAdapterId).toBe(A);
  expect(result.outputTransformerId).toBe(T);
  expect(new TextDecoder().decode(result.bytes)).toContain("role test");
});

test("OP_DETECT 走注册表：带 adapters 时按 hint 收窄且识别正确", async () => {
  const client = jsPkg.createClient();
  const reg = client.registerComponentModule(A, biliSub.component);
  // 未知扩展名（.dat）应回退全量扫描，仍能识别出 bili-xml。
  const file = new File([xml], "unknown.dat", { type: "application/octet-stream" });
  const result = await client.detect(file, { adapters: [reg], codecHint: "none" });
  expect(result.candidates.length).toBeGreaterThan(0);
  expect(result.candidates[0].adapterId).toBe(A);
});

test("importBatch 带 adapters 时走统一解析器，File.name 生效", async () => {
  const client = jsPkg.createClient();
  const reg = client.registerComponentModule(A, biliSub.component);
  const file = new File([xml], "sample.xml", { type: "application/xml" });
  const batch = await client.importBatch(file, A, { adapters: [reg], codecHint: "none" });
  expect(batch.records.length).toBe(1);
});

test("PLUGIN_METHODS：detaolu 的 dedupe/merge/similar 报告为空", () => {
  expect(detaoluSub.PLUGIN_METHODS["run"].report).toBe("DetaoluReport");
  expect(detaoluSub.PLUGIN_METHODS["strict_deduplicate"].report).toBe("DetaoluReport");
  expect(detaoluSub.PLUGIN_METHODS["dedupe"].report).toBe("");
  expect(detaoluSub.PLUGIN_METHODS["merge"].report).toBe("");
  expect(detaoluSub.PLUGIN_METHODS["similar"].report).toBe("");
});

test("callPlugin 对无 report 的 method 明确报错而非返回全零报告", async () => {
  // 构造一个空 batch（无记录）；dedupe 方法返回 batch 但 report 为空。
  const batchBytes = jsPkg.toBinary(jsPkg.v3.ImportBatchSchema, jsPkg.create(jsPkg.v3.ImportBatchSchema, {}));
  const { DetaoluConfigSchema, DetaoluReportSchema } = await import(
    "../bindings/js/dist/gen/dan_any/v3/detaolu_pb.js"
  );
  expect(() =>
    detaoluSub.callPlugin(
      detaoluSub.PLUGIN_ID,
      "dedupe",
      DetaoluConfigSchema,
      {},
      batchBytes,
      DetaoluReportSchema,
    )
  ).toThrow(/未产出 report/);
});

test("client 插件通道：allPluginComponents + client.plugin 端到端可用", async () => {
  const { allPluginComponents } = await import("../bindings/js/dist/exports/plugins/all/index.js");
  const { HeatmapConfigSchema, HeatmapReportSchema } = await import(
    "../bindings/js/dist/gen/dan_any/v3/analytics_pb.js"
  );
  const client = jsPkg.createClient();
  for (const [id, component] of Object.entries(allPluginComponents)) {
    client.registerPluginModule(id, component as any);
  }

  // 用 bili-xml 导入一个真实 batch，再调用 analytics.heatmap。
  const reg = client.registerComponentModule(A, biliSub.component);
  const batch = await client.importBatch(xml, A, { adapters: [reg], codecHint: "none" });
  const batchBytes = jsPkg.toBinary(jsPkg.v3.ImportBatchSchema, batch);
  const configBytes = jsPkg.toBinary(HeatmapConfigSchema, jsPkg.create(HeatmapConfigSchema, {}));
  const resp = client.plugin("dan_any.plugin.analytics", "heatmap", configBytes, batchBytes);
  expect(resp.status).toBe(0);
  const report = jsPkg.fromBinary(HeatmapReportSchema, resp.report);
  expect(report.inputCount).toBe(1);
});
