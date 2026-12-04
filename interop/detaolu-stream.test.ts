// detaolu 非严格模式（流式 ABI 按 PUSH 分批去重）的端到端测试。
// 关键语义：批内仍用 detaolu 聚类；跨批不再做严格键比对 —— 同一弹幕出现在两个 PUSH 会各留一条。
import { test, expect } from "vite-plus/test";

const jsPkg = await import("../bindings/js/dist/index.js");
const biliSub = await import("../bindings/js/dist/exports/adapters/bili/xml/index.js");
const detaoluSub = await import("../bindings/js/dist/exports/plugins/detaolu/index.js");
const { DetaoluConfigSchema } = await import("../bindings/js/dist/gen/dan_any/v3/detaolu_pb.js");
const { DanmakuRecordSchema } = await import("../bindings/js/dist/gen/dan_any/v3/danmaku_pb.js");

const A = "dan_any.adapter.bili-xml";

// 同一 p（时间相同）→ 严格内容摘要相同，strict 模式会视为重复。
const P = "1.000,1,25,16777215,1516810212,0,abc,0,10";
const OTHER_P = "2.000,1,25,16777215,1516810213,0,def,0,10";

function d(p: string, text: string) {
  return `<d p="${p}">${text}</d>`;
}

function decodeFrames(frames: Uint8Array) {
  const out: any[] = [];
  let pos = 0;
  while (pos < frames.length) {
    let len = 0;
    let shift = 0;
    let p = pos;
    while (p < frames.length) {
      const b = frames[p++];
      len |= (b & 0x7f) << shift;
      if (b < 0x80) break;
      shift += 7;
      if (shift > 35) break;
    }
    if (p + len > frames.length) throw new Error("帧长度越界");
    out.push(jsPkg.fromBinary(DanmakuRecordSchema, frames.subarray(p, p + len)));
    pos = p + len;
  }
  return out;
}

function textOf(rec: any): string {
  const body = rec?.data?.content?.body;
  return body && "value" in body && typeof body.value === "string" ? body.value : "";
}

function makeStream(nonStrict: boolean) {
  const client = jsPkg.createClient();
  const reg = client.registerComponentModule(A, biliSub.component);
  client.registerPluginModule(detaoluSub.PLUGIN_ID, detaoluSub.component);
  const config = jsPkg.toBinary(
    DetaoluConfigSchema,
    jsPkg.create(DetaoluConfigSchema, { nonStrict }),
  );
  return client.createStream(A, {
    adapters: [reg],
    codec: "none",
    processor: { pluginId: detaoluSub.PLUGIN_ID, method: "run", config },
  });
}

test("detaolu 非严格：批内重复合并、跨 PUSH 相同弹幕各保留一条", () => {
  const stream = makeStream(true);
  // 首块建立根元素并锁定 codec（不含记录），后续每块各成一批。
  stream.push(new TextEncoder().encode(`<i><chatid>1</chatid>`));
  // 批 1：两条相同弹幕（同 p）应批内合并为 1 条代表记录。
  stream.push(new TextEncoder().encode(`${d(P, "重复")}${d(P, "重复")}`));
  // 批 2：再来一条相同的「重复」（与批 1 跨批，不比对）+ 一条不同文本。
  stream.push(new TextEncoder().encode(`${d(P, "重复")}${d(OTHER_P, "其他")}</i>`));

  const count = stream.finish();
  const records = decodeFrames(stream.pull());
  stream.close();

  // 批内：2 → 1；跨批：批 2 的「重复」独立保留。
  expect(records.map(textOf).sort()).toEqual(["其他", "重复", "重复"]);
  expect(count).toBe(3);
});

test("detaolu 非严格：各批合并代表记录的确定性 ID 不复用", () => {
  const stream = makeStream(true);
  stream.push(new TextEncoder().encode(`<i><chatid>1</chatid>`));
  // 两批各自发生一次合并，两个代表记录的 ID 应不同。
  stream.push(new TextEncoder().encode(`${d(P, "重复")}${d(P, "重复")}`));
  stream.push(new TextEncoder().encode(`${d(OTHER_P, "刷屏")}${d(OTHER_P, "刷屏")}</i>`));
  stream.finish();
  const records = decodeFrames(stream.pull());
  stream.close();
  const ids = records.map((r: any) => r.id);
  expect(ids.length).toBe(2);
  expect(new Set(ids).size).toBe(2);
});

test("detaolu 非严格：首块含记录时也立即成批（首块即 drain）", () => {
  const stream = makeStream(true);
  // 单个首块同时包含根元素与两条可合并记录。
  stream.push(new TextEncoder().encode(`<i><chatid>1</chatid>${d(P, "重复")}${d(P, "重复")}</i>`));
  const afterFirst = decodeFrames(stream.pull());
  // 首块即完成解析与批内合并，不必等到下一次 PUSH。
  expect(afterFirst.map(textOf)).toEqual(["重复"]);
  stream.finish();
  stream.close();
});

test("未注册的处理器：PUSH 报错，后续 PUSH 也不再谎报成功", () => {
  const client = jsPkg.createClient();
  const reg = client.registerComponentModule(A, biliSub.component);
  const config = jsPkg.toBinary(
    DetaoluConfigSchema,
    jsPkg.create(DetaoluConfigSchema, { nonStrict: true }),
  );
  const stream = client.createStream(A, {
    adapters: [reg],
    codec: "none",
    processor: { pluginId: "dan_any.plugin.not_registered", method: "run", config },
  });
  expect(() =>
    stream.push(new TextEncoder().encode(`<i><chatid>1</chatid>${d(P, "重复")}</i>`)),
  ).toThrow();
  // 会话已中毒：再次 PUSH 仍应报错，而不是返回 STATUS_OK 丢块。
  expect(() => stream.push(new TextEncoder().encode(`${d(OTHER_P, "另一条")}</i>`))).toThrow();
  stream.close();
});

test("detaolu 严格（non_strict=false）：跨 PUSH 相同弹幕按去重丢弃", () => {
  const stream = makeStream(false);
  stream.push(new TextEncoder().encode(`<i><chatid>1</chatid>`));
  stream.push(new TextEncoder().encode(`${d(P, "重复")}${d(P, "重复")}`));
  stream.push(new TextEncoder().encode(`${d(P, "重复")}${d(OTHER_P, "其他")}</i>`));

  const count = stream.finish();
  const records = decodeFrames(stream.pull());
  stream.close();

  // 严格模式：三条「重复」最终只留一条（批内+跨批都去重），加上「其他」共 2 条。
  expect(records.map(textOf).sort()).toEqual(["其他", "重复"]);
  expect(count).toBe(2);
});

test("不配置 processor：流式行为与现状一致（无插件介入）", () => {
  const client = jsPkg.createClient();
  const reg = client.registerComponentModule(A, biliSub.component);
  const stream = client.createStream(A, { adapters: [reg], codec: "none" });
  stream.push(new TextEncoder().encode(`<i><chatid>1</chatid>`));
  stream.push(new TextEncoder().encode(`${d(P, "重复")}${d(P, "重复")}`));
  stream.push(new TextEncoder().encode(`${d(P, "重复")}${d(OTHER_P, "其他")}</i>`));
  const count = stream.finish();
  const records = decodeFrames(stream.pull());
  stream.close();
  // 无插件时走 core 的严格流式去重，结果与「严格」一致。
  expect(records.map(textOf).sort()).toEqual(["其他", "重复"]);
  expect(count).toBe(2);
});
