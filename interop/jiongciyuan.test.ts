// 囧次元 JSON 适配器：JS (@dan-uni/dan-any) 与 WASM (@ani-uni/dan-any) 逐字节一致。
import { test, expect } from "vite-plus/test";
import { create, toBinary, fromBinary } from "@bufbuild/protobuf";

const jsPkg = await import("../bindings/js/dist/index.js");
const wasmPkg = await import("../bindings/wasm/dist/index.js");
const jsJiong = await import("../bindings/js/dist/exports/adapters/jiongciyuan/json/index.js");
const wasmJiong = await import("../bindings/wasm/dist/exports/adapters/jiongciyuan/json/index.js");
const { DanmakuBundleSchema } = await import("../bindings/js/dist/gen/dan_any/v3/bundle_pb.js");

const item = (
  id: number | string,
  uid: number | string,
  time_point: number,
  text: string,
  color: number,
  type: number,
) => ({
  id,
  uid,
  time_point,
  content: JSON.stringify({ content: text, color, type }),
});

const SAMPLE = JSON.stringify({
  code: 200,
  message: "success",
  data: {
    total: 3,
    items: [
      item(1, 1001, 8040, "滚动", 4294967295, 0),
      item(2, 0, 9000, "顶部", 4278190335, 2),
      item("n-3", "42", 10000, "底部", 2147483648, 4),
    ],
  },
});

const dec = new TextDecoder();

test("jiongciyuan-json：detect / import / export (Embed & Pure) 在 JS 与 WASM 逐字节一致", async () => {
  await wasmJiong.ready;
  const jsClient = jsPkg.createClient();
  jsClient.use(jsJiong.component);
  const wasmClient = await wasmPkg.createClient();

  const detJs = await jsClient.detect(SAMPLE, { filename: "jiongciyuan.json" });
  const detWasm = await wasmClient.detect(SAMPLE, { filename: "jiongciyuan.json" });
  expect(detJs.candidates[0]?.adapterId).toBe("dan_any.adapter.jiongciyuan-json");
  expect(detWasm.candidates[0]?.adapterId).toBe("dan_any.adapter.jiongciyuan-json");

  const impCfg = jsJiong.encodeImportOptions({ mediaId: "vid-1" });
  const bJs = await jsClient.importBytes(SAMPLE, "jiongciyuan-json", { config: impCfg });
  const bWasm = await wasmClient.importBytes(SAMPLE, "jiongciyuan-json", { config: impCfg });
  expect(bWasm).toEqual(bJs);

  const bundle = fromBinary(DanmakuBundleSchema, bJs);
  expect(bundle.records.length).toBe(3);
  expect(bundle.records[0]!.id).toBe("1");
  expect(bundle.records[2]!.id).toBe("n-3");
  expect(bundle.originMetas[bundle.origins[0]!.metaIndex]!.sourceMedia?.mediaId).toBe("vid-1");
  expect(bundle.records[0]!.data?.content?.body.case).toBe("text");
  expect(bundle.records[2]!.data?.appearance?.placement).toBe(4);

  const expJs = jsClient.export(bJs, "jiongciyuan-json");
  const expWasm = wasmClient.export(bWasm, "jiongciyuan-json");
  expect(expWasm).toEqual(expJs);
  const parsed = JSON.parse(dec.decode(expJs));
  expect(parsed.code).toBe(200);
  expect(parsed.data.total).toBe(3);
  expect(parsed.data.items[0].id).toBe(1);
  expect(parsed.data.items[0].uid).toBe(1001);
  expect(parsed.data.items[0].time_point).toBe(8040);
  expect(JSON.parse(parsed.data.items[0].content)).toEqual({
    content: "滚动",
    color: 4294967295,
    type: 0,
  });
  expect(parsed.data.items[2].id).toBe("n-3");
  expect(parsed.data.items[2].time_point).toBe(10000);

  const pureCfg = toBinary(
    jsPkg.adapterOptions.AdapterExportOptionsSchema,
    create(jsPkg.adapterOptions.AdapterExportOptionsSchema, {
      embedMode: jsPkg.adapterOptions.ExportEmbedMode.NONE,
    }),
  );
  const pureJs = jsClient.export(bJs, "jiongciyuan-json", undefined, { config: pureCfg });
  const pureWasm = wasmClient.export(bWasm, "jiongciyuan-json", undefined, { config: pureCfg });
  expect(pureWasm).toEqual(pureJs);
  const parsedPure = JSON.parse(dec.decode(pureJs));
  expect(parsedPure.dan_any).toBeUndefined();
  expect(parsedPure.data.items.length).toBe(3);
  expect(wasmJiong.exportBytes(bWasm, { embedMode: wasmJiong.ExportEmbedMode.NONE })).toEqual(pureJs);
});

const BULLET_SAMPLE = JSON.stringify({
  code: 200,
  message: "操作成功",
  data: [
    {
      time: 8,
      list: [
        { my: false, content: "滚动", color: "#ffffff" },
        { my: true, content: "红色", color: "#FF0000", extra_key: "keep" },
      ],
    },
    {
      time: 12,
      list: [{ my: false, content: "半透明", color: "#80ff0000" }],
    },
  ],
  timestamp: 1797768906605,
  costMs: 10,
  traceId: null,
});

test("jiongciyuan-json：新 /api/bullet/searchForBulletComments 格式在 JS 与 WASM 逐字节一致", async () => {
  await wasmJiong.ready;
  const jsClient = jsPkg.createClient();
  jsClient.use(jsJiong.component);
  const wasmClient = await wasmPkg.createClient();

  const detJs = await jsClient.detect(BULLET_SAMPLE, { filename: "jiongciyuan.json" });
  const detWasm = await wasmClient.detect(BULLET_SAMPLE, { filename: "jiongciyuan.json" });
  expect(detJs.candidates[0]?.adapterId).toBe("dan_any.adapter.jiongciyuan-json");
  expect(detWasm.candidates[0]?.adapterId).toBe("dan_any.adapter.jiongciyuan-json");

  const impCfg = jsJiong.encodeImportOptions({ mediaId: "vid-bullet" });
  const bJs = await jsClient.importBytes(BULLET_SAMPLE, "jiongciyuan-json", { config: impCfg });
  const bWasm = await wasmClient.importBytes(BULLET_SAMPLE, "jiongciyuan-json", { config: impCfg });
  expect(bWasm).toEqual(bJs);

  const bundle = fromBinary(DanmakuBundleSchema, bJs);
  expect(bundle.records.length).toBe(3);
  expect(bundle.records[0]!.data?.time?.positionMs).toBe(8000);
  expect(bundle.records[1]!.data?.appearance?.font?.colorArgb).toBe(0xffff0000);
  expect(bundle.records[2]!.data?.time?.positionMs).toBe(12000);
  expect(bundle.records[2]!.data?.appearance?.font?.colorArgb).toBe(0x80ff0000);
  expect(bundle.records[2]!.data?.appearance?.font?.opacity).toBe(50);
  expect(bundle.records[0]!.data?.author).toBeUndefined();
  expect(bundle.origins[0]!.sourceDanmaku).toBeUndefined();
  expect(bundle.originMetas[bundle.origins[0]!.metaIndex]!.sourceMedia?.mediaId).toBe("vid-bullet");

  const expJs = jsClient.export(bJs, "jiongciyuan-json");
  const expWasm = wasmClient.export(bWasm, "jiongciyuan-json");
  expect(expWasm).toEqual(expJs);
  const parsed = JSON.parse(dec.decode(expJs));
  expect(parsed.code).toBe(200);
  expect(parsed.message).toBe("操作成功");
  expect(Array.isArray(parsed.data)).toBe(true);
  expect(parsed.data.length).toBe(2);
  expect(parsed.data[0].time).toBe(8);
  expect(parsed.data[0].list[1]).toEqual({
    my: true,
    content: "红色",
    color: "#FF0000",
    extra_key: "keep",
  });
  expect(parsed.data[1].list[0].color).toBe("#80ff0000");

  const pureCfg = toBinary(
    jsPkg.adapterOptions.AdapterExportOptionsSchema,
    create(jsPkg.adapterOptions.AdapterExportOptionsSchema, {
      embedMode: jsPkg.adapterOptions.ExportEmbedMode.NONE,
    }),
  );
  const pureJs = jsClient.export(bJs, "jiongciyuan-json", undefined, { config: pureCfg });
  const pureWasm = wasmClient.export(bWasm, "jiongciyuan-json", undefined, { config: pureCfg });
  expect(pureWasm).toEqual(pureJs);
  const parsedPure = JSON.parse(dec.decode(pureJs));
  expect(parsedPure.dan_any).toBeUndefined();
  expect(parsedPure.message).toBe("操作成功");
  expect(parsedPure.data.length).toBe(2);
});
