// 囧次元 JSON 适配器：JS (@dan-uni/dan-any) 与 WASM (@ani-uni/dan-any) 逐字节一致。
import { test, expect } from "vite-plus/test";
import { create, toBinary, fromBinary } from "@bufbuild/protobuf";

const jsPkg = await import("../bindings/js/dist/index.js");
const wasmPkg = await import("../bindings/wasm/dist/index.js");
const jsJcy = await import("../bindings/js/dist/exports/adapters/jcy/json/index.js");
const wasmJcy = await import("../bindings/wasm/dist/exports/adapters/jcy/json/index.js");
const { DanmakuBundleSchema } = await import("../bindings/js/dist/gen/dan_any/v3/bundle_pb.js");

const SAMPLE = JSON.stringify({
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

const LEGACY_SAMPLE = JSON.stringify({
  code: 200,
  message: "success",
  data: {
    total: 1,
    items: [
      {
        id: 1,
        uid: 1001,
        time_point: 8040,
        content: JSON.stringify({ content: "滚动", color: 4294967295, type: 0 }),
      },
    ],
  },
});

const jsLiteAll = await import("../bindings/js/dist/exports/lite/all/index.js");
const jsLiteJcy = await import("../bindings/js/dist/exports/lite/adapters/jcy/json/index.js");

const dec = new TextDecoder();
const enc = new TextEncoder();

test("Lite：检测收紧、多层 data 解包与 opacity 导出", () => {
  expect(jsLiteAll.detectLiteSync(enc.encode(SAMPLE))).toBe("dan_any.adapter.jcy-json");
  expect(jsLiteAll.detectLiteSync(enc.encode(LEGACY_SAMPLE))).not.toBe("dan_any.adapter.jcy-json");
  expect(
    jsLiteAll.detectLiteSync(
      enc.encode(
        JSON.stringify({
          code: 0,
          message: "0",
          data: { result: [{ id_str: "888", msg: "up danmaku", progress: 2500 }] },
          extra: { list: [], content: "x" },
        }),
      ),
    ),
  ).not.toBe("dan_any.adapter.jcy-json");
  const nested = JSON.stringify({
    code: 200,
    message: "操作成功",
    data: { data: JSON.parse(SAMPLE).data },
  });
  expect(jsLiteJcy.importLiteSync(nested).length).toBe(3);
  const liteOut = jsLiteJcy.exportLiteTextSync([
    {
      id: "1",
      positionMs: 8000,
      placement: 1,
      colorRgb: 0xff0000,
      gradEndRgb: -1,
      likeCount: -1,
      fontSize: 25,
      opacity: 50,
      sendTime: 0,
      author: "",
      text: "半透明",
      sourceTag: "",
      flags: 0,
    },
  ]);
  expect(JSON.parse(liteOut).data[0].list[0].color).toBe("#80ff0000");
});


test("jcy-json：detect / import / export (Embed & Pure) 在 JS 与 WASM 逐字节一致", async () => {
  await wasmJcy.ready;
  const jsClient = jsPkg.createClient();
  jsClient.use(jsJcy.component);
  const wasmClient = await wasmPkg.createClient();

  const detJs = await jsClient.detect(SAMPLE, { filename: "jcy.json" });
  const detWasm = await wasmClient.detect(SAMPLE, { filename: "jcy.json" });
  expect(detJs.candidates[0]?.adapterId).toBe("dan_any.adapter.jcy-json");
  expect(detWasm.candidates[0]?.adapterId).toBe("dan_any.adapter.jcy-json");

  const detLegacyJs = await jsClient.detect(LEGACY_SAMPLE, { filename: "jcy.json" });
  const detLegacyWasm = await wasmClient.detect(LEGACY_SAMPLE, { filename: "jcy.json" });
  expect(detLegacyJs.candidates).not.toContainEqual(
    expect.objectContaining({ adapterId: "dan_any.adapter.jcy-json" }),
  );
  expect(detLegacyWasm.candidates).not.toContainEqual(
    expect.objectContaining({ adapterId: "dan_any.adapter.jcy-json" }),
  );

  const impCfg = jsJcy.encodeImportOptions({ mediaId: "vid-bullet" });
  const bJs = await jsClient.importBytes(SAMPLE, "jcy-json", { config: impCfg });
  const bWasm = await wasmClient.importBytes(SAMPLE, "jcy-json", { config: impCfg });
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

  const expJs = jsClient.export(bJs, "jcy-json");
  const expWasm = wasmClient.export(bWasm, "jcy-json");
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
  const pureJs = jsClient.export(bJs, "jcy-json", undefined, { config: pureCfg });
  const pureWasm = wasmClient.export(bWasm, "jcy-json", undefined, { config: pureCfg });
  expect(pureWasm).toEqual(pureJs);
  const parsedPure = JSON.parse(dec.decode(pureJs));
  expect(parsedPure.dan_any).toBeUndefined();
  expect(parsedPure.message).toBe("操作成功");
  expect(parsedPure.data.length).toBe(2);
  expect(wasmJcy.exportBytes(bWasm, { embedMode: wasmJcy.ExportEmbedMode.NONE })).toEqual(pureJs);
});
