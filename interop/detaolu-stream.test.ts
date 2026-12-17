// detaolu 插件语义 + 流式会话（processor）保证：
// - 通过 client.plugin() 验证 detaolu 的批内聚类/严格去重语义；
// - 流式会话的 processor 配置、错误中毒、无 processor 的 core 去重路径；
// - callPlugin 对有/无 report 的 method 返回 { bundle?, report? }，不抛错。
import { test, expect } from "vite-plus/test";

const jsPkg = await import("../bindings/js/dist/index.js");
const biliSub = await import("../bindings/js/dist/exports/adapters/bili/xml/index.js");
const detaoluSub = await import("../bindings/js/dist/exports/plugins/detaolu/index.js");
const { DetaoluConfigSchema } = await import("../bindings/js/dist/gen/dan_any/v3/detaolu_pb.js");
const { DanmakuBundleSchema } = await import("../bindings/js/dist/gen/dan_any/v3/bundle_pb.js");
const { DetaoluReportSchema } = await import("../bindings/js/dist/gen/dan_any/v3/detaolu_pb.js");
const { PluginStatus } = await import("../bindings/js/dist/gen/dan_any/v3/plugin_pb.js");
const { DanmakuRecordSchema } = await import("../bindings/js/dist/gen/dan_any/v3/danmaku_pb.js");


const A = "dan_any.adapter.bili-xml";
const P = "1.000,1,25,16777215,1516810212,0,abc,0,10";
const OTHER_P = "2.000,1,25,16777215,1516810213,0,def,0,10";
const d = (p: string, text: string) => `<d p="${p}">${text}</d>`;

function makeClient() {
  const client = jsPkg.createClient();
  client.registerComponentModule(A, biliSub.component);
  client.registerPluginModule(detaoluSub.PLUGIN_ID, detaoluSub.component);
  return client;
}

async function importBundle(xml: string) {
  const client = makeClient();
  const reg = client.registerComponentModule(A, biliSub.component);
  return client.import(xml, A, { adapters: [reg], codecHint: "none" });
}

function textOf(rec: any): string {
  const body = rec?.data?.content?.body;
  return body && "value" in body && typeof body.value === "string" ? body.value : "";
}

function detaoluConfig(nonStrict: boolean) {
  return jsPkg.toBinary(DetaoluConfigSchema, jsPkg.create(DetaoluConfigSchema, { nonStrict }));
}

test("detaolu run(nonStrict)：批内重复聚类为一条代表记录", async () => {
  const bundle = await importBundle(
    `<i><chatid>1</chatid>${d(P, "重复")}${d(P, "重复")}${d(OTHER_P, "其他")}</i>`,
  );
  const client = makeClient();
  const resp = client.plugin(detaoluSub.PLUGIN_ID, "run", detaoluConfig(true),
    jsPkg.toBinary(DanmakuBundleSchema, bundle));
  expect(resp.status).toBe(PluginStatus.OK);
  const out = jsPkg.fromBinary(DanmakuBundleSchema, resp.outputBundle);
  expect(out.records.map(textOf).sort()).toEqual(["其他", "重复"]);
  expect(resp.report.length).toBeGreaterThan(0);
});

test("callPlugin(dedupe/merge/similar)：reportless method 返回 report=undefined 而非全零报告/抛错", async () => {
  const bundle = await importBundle(
    `<i><chatid>1</chatid>${d(P, "重复")}${d(OTHER_P, "其他")}</i>`,
  );
  const batch = jsPkg.toBinary(DanmakuBundleSchema, bundle);
  const config = detaoluConfig(true);
  for (const method of ["dedupe", "merge", "similar"]) {
    const result = detaoluSub.callPlugin(detaoluSub.PLUGIN_ID, method, DetaoluConfigSchema, { nonStrict: true }, batch);
    expect(result.bundle).toBeDefined();
    expect(result.report).toBeUndefined();
  }
  // 有 report 的 run 方法可解码 report。
  const withReport = detaoluSub.callPlugin(detaoluSub.PLUGIN_ID, "run", DetaoluConfigSchema, { nonStrict: true }, batch, DetaoluReportSchema);
  expect(withReport.bundle).toBeDefined();
  expect(withReport.report).toBeDefined();
});

test("未注册的处理器：PUSH 报错，后续 PUSH 也不再谎报成功", () => {
  const client = jsPkg.createClient();
  const reg = client.registerComponentModule(A, biliSub.component);
  const stream = client.createStream(A, {
    adapters: [reg],
    codec: "none",
    processor: { pluginId: "dan_any.plugin.not_registered", method: "run", config: detaoluConfig(true) },
  });
  expect(() => stream.push(new TextEncoder().encode(`<i><chatid>1</chatid>${d(P, "重复")}</i>`))).toThrow();
  expect(() => stream.push(new TextEncoder().encode(`${d(OTHER_P, "另一条")}</i>`))).toThrow();
  stream.close();
});

test("不配置 processor：流式行为走 core 严格去重", () => {
  const client = jsPkg.createClient();
  const reg = client.registerComponentModule(A, biliSub.component);
  const stream = client.createStream(A, { adapters: [reg], codec: "none" });
  stream.push(new TextEncoder().encode(`<i><chatid>1</chatid>`));
  stream.push(new TextEncoder().encode(`${d(P, "重复")}${d(P, "重复")}`));
  stream.push(new TextEncoder().encode(`${d(P, "重复")}${d(OTHER_P, "其他")}</i>`));
  const count = stream.finish();
  const frames = stream.pull();
  const records: any[] = [];
  let pos = 0;
  while (pos < frames.length) {
    let len = 0, shift = 0, p = pos;
    while (p < frames.length) {
      const b = frames[p++];
      len |= (b & 0x7f) << shift;
      if (b < 0x80) break;
      shift += 7;
    }
    records.push(jsPkg.fromBinary(DanmakuRecordSchema, frames.subarray(p, p + len)));
    pos = p + len;
  }
  stream.close();
  expect(records.map(textOf).sort()).toEqual(["其他", "重复"]);
  expect(count).toBe(2);
});

test("流式会话：注册 processor 后按批去重并输出真实记录帧", () => {
  const client = makeClient();
  const stream = client.createStream(A, {
    codec: "none",
    processor: { pluginId: detaoluSub.PLUGIN_ID, method: "run", config: detaoluConfig(true) },
  });
  stream.push(new TextEncoder().encode(`<i><chatid>1</chatid>${d(P, "重复")}${d(P, "重复")}${d(OTHER_P, "其他")}</i>`));
  const count = stream.finish();
  const frames = stream.pull();
  stream.close();
  const records: any[] = [];
  let pos = 0;
  while (pos < frames.length) {
    let len = 0, shift = 0, p = pos;
    while (p < frames.length) {
      const b = frames[p++];
      len |= (b & 0x7f) << shift;
      if (b < 0x80) break;
      shift += 7;
    }
    records.push(jsPkg.fromBinary(DanmakuRecordSchema, frames.subarray(p, p + len)));
    pos = p + len;
  }
  expect(count).toBe(2);
  expect(records.map(textOf).sort()).toEqual(["其他", "重复"]);
});
