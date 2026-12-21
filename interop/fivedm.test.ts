// 5dm JSON 适配器：JS (@dan-uni/dan-any) 与 WASM (@ani-uni/dan-any) 逐字节一致，且不抢占 dplayer-json。
import { test, expect } from "vite-plus/test";
import { create, toBinary, fromBinary } from "@bufbuild/protobuf";

const jsPkg = await import("../bindings/js/dist/index.js");
const wasmPkg = await import("../bindings/wasm/dist/index.js");
const jsFiveDm = await import("../bindings/js/dist/exports/adapters/5dm/json/index.js");
const wasmFiveDm = await import("../bindings/wasm/dist/exports/adapters/5dm/json/index.js");
const jsDplayer = await import("../bindings/js/dist/exports/adapters/dplayer/json/index.js");
const { DanmakuBundleSchema } = await import("../bindings/js/dist/gen/dan_any/v3/bundle_pb.js");

const SAMPLE = JSON.stringify({
  code: 0,
  data: [
    [8.04, 0, 16777215, "0", "滚动"],
    [9, 1, "#ff0000", "u", "顶部"],
    [10, 2, 255, "u", "底部"],
    { id: 5, time: 11.5, type: "bottom", color: "rgb(0,255,0)", text: "对象" },
  ],
});

const PURE_DPLAYER = JSON.stringify({
  code: 0,
  data: [[1.5, 0, 16777215, "author", "hello dplayer"]],
});

const OFFICIAL = JSON.stringify({
  code: 0,
  records: [
    { id: 101, time: 1.5, text: "A" },
    { id: 102, time: 2.5, text: "B" },
  ],
  data: [
    [1.5, 0, 16777215, "0", "A"],
    [2.5, 1, 104601, "339666", "B"],
  ],
});

const dec = new TextDecoder();

test("5dm-json：detect / import / export (Embed & Pure) 在 JS 与 WASM 逐字节一致，且不误判纯 dplayer", async () => {
  await wasmFiveDm.ready;
  const jsClient = jsPkg.createClient();
  jsClient.use([jsFiveDm.component, jsDplayer.component]);
  const wasmClient = await wasmPkg.createClient();

  // 含对象/字符串颜色的 5dm 样本命中 5dm-json
  const detJs = await jsClient.detect(SAMPLE, { filename: "5dm.json" });
  const detWasm = await wasmClient.detect(SAMPLE, { filename: "5dm.json" });
  expect(detJs.candidates[0]?.adapterId).toBe("dan_any.adapter.5dm-json");
  expect(detWasm.candidates[0]?.adapterId).toBe("dan_any.adapter.5dm-json");

  // 纯数字五元组仍归 dplayer-json，不被 5dm-json 抢占
  expect(await jsFiveDm.detect(PURE_DPLAYER)).toBe(false);
  expect(await wasmFiveDm.detect(PURE_DPLAYER)).toBe(false);

  const impCfg = jsFiveDm.encodeImportOptions({ mediaId: "56062:1:7" });
  const bJs = await jsClient.importBytes(SAMPLE, "5dm-json", { config: impCfg });
  const bWasm = await wasmClient.importBytes(SAMPLE, "5dm-json", { config: impCfg });
  expect(bWasm).toEqual(bJs);

  const bundle = fromBinary(DanmakuBundleSchema, bJs);
  expect(bundle.records.length).toBe(4);
  expect(bundle.originMetas[bundle.origins[0]!.metaIndex]!.sourceMedia?.mediaId).toBe("56062:1:7");

  // 官方 records+data 按序配对，records[i].id 绑定到记录/来源
  const bOffJs = await jsClient.importBytes(OFFICIAL, "5dm-json", { config: impCfg });
  const bOffWasm = await wasmClient.importBytes(OFFICIAL, "5dm-json", { config: impCfg });
  expect(bOffWasm).toEqual(bOffJs);
  const off = fromBinary(DanmakuBundleSchema, bOffJs);
  expect(off.records.map(r => r.id)).toEqual(["101", "102"]);
  expect(off.origins[0]!.sourceDanmaku?.id).toBe("101");

  const expJs = jsClient.export(bJs, "5dm-json");
  const expWasm = wasmClient.export(bWasm, "5dm-json");
  expect(expWasm).toEqual(expJs);

  const pureCfg = toBinary(
    jsPkg.adapterOptions.AdapterExportOptionsSchema,
    create(jsPkg.adapterOptions.AdapterExportOptionsSchema, {
      embedMode: jsPkg.adapterOptions.ExportEmbedMode.NONE,
    }),
  );
  const pureJs = jsClient.export(bJs, "5dm-json", undefined, { config: pureCfg });
  const pureWasm = wasmClient.export(bWasm, "5dm-json", undefined, { config: pureCfg });
  expect(pureWasm).toEqual(pureJs);
  const parsedPure = JSON.parse(dec.decode(pureJs));
  expect(parsedPure.dan_any).toBeUndefined();
  expect(parsedPure.records.length).toBe(4);
  expect(parsedPure.data.length).toBe(4);
  expect(wasmFiveDm.exportBytes(bWasm, { embedMode: wasmFiveDm.ExportEmbedMode.NONE })).toEqual(pureJs);
});
