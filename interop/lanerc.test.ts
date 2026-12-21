// Lanerc JSON 适配器：JS (@dan-uni/dan-any) 与 WASM (@ani-uni/dan-any) 逐字节一致。
import { test, expect } from "vite-plus/test";
import { create, toBinary, fromBinary } from "@bufbuild/protobuf";

const jsPkg = await import("../bindings/js/dist/index.js");
const wasmPkg = await import("../bindings/wasm/dist/index.js");
const jsLanerc = await import("../bindings/js/dist/exports/adapters/lanerc/json/index.js");
const wasmLanerc = await import("../bindings/wasm/dist/exports/adapters/lanerc/json/index.js");
const { DanmakuBundleSchema } = await import("../bindings/js/dist/gen/dan_any/v3/bundle_pb.js");

const SAMPLE = JSON.stringify({
  code: 200,
  data: {
    old_barrages: [
      { id: 1, second: 8.04, position: 0, bcolor: "#80ff0000", content: "滚动" },
      { id: 2, second: 9, position: 1, bcolor: "#00ff00", content: "顶部" },
      { id: 3, second: 10, position: 2, bcolor: 255, content: "底部" },
    ],
    new_barrages: [
      { id: 1, second: 8.04, position: 0, bcolor: "#80ff0000", content: "滚动" },
      { id: 4, second: 11, position: 0, bcolor: "#ffffff", content: "" },
    ],
  },
});

const dec = new TextDecoder();

test("lanerc-json：detect / import / export (Embed & Pure) 在 JS 与 WASM 逐字节一致", async () => {
  await wasmLanerc.ready;
  const jsClient = jsPkg.createClient();
  jsClient.use(jsLanerc.component);
  const wasmClient = await wasmPkg.createClient();

  const detJs = await jsClient.detect(SAMPLE, { filename: "lanerc.json" });
  const detWasm = await wasmClient.detect(SAMPLE, { filename: "lanerc.json" });
  expect(detJs.candidates[0]?.adapterId).toBe("dan_any.adapter.lanerc-json");
  expect(detWasm.candidates[0]?.adapterId).toBe("dan_any.adapter.lanerc-json");

  const impCfg = jsLanerc.encodeImportOptions({ mediaId: "2302:1" });
  const bJs = await jsClient.importBytes(SAMPLE, "lanerc-json", { config: impCfg });
  const bWasm = await wasmClient.importBytes(SAMPLE, "lanerc-json", { config: impCfg });
  expect(bWasm).toEqual(bJs);

  const bundle = fromBinary(DanmakuBundleSchema, bJs);
  expect(bundle.records.length).toBe(4);
  expect(bundle.records[0]!.id).toBe("old:1");
  expect(bundle.records[3]!.id).toBe("new:1");
  expect(new Set(bundle.records.map(r => r.id)).size).toBe(4);
  expect(bundle.originMetas[bundle.origins[0]!.metaIndex]!.sourceMedia?.mediaId).toBe("2302:1");

  const expJs = jsClient.export(bJs, "lanerc-json");
  const expWasm = wasmClient.export(bWasm, "lanerc-json");
  expect(expWasm).toEqual(expJs);

  const pureCfg = toBinary(
    jsPkg.adapterOptions.AdapterExportOptionsSchema,
    create(jsPkg.adapterOptions.AdapterExportOptionsSchema, {
      embedMode: jsPkg.adapterOptions.ExportEmbedMode.NONE,
    }),
  );
  const pureJs = jsClient.export(bJs, "lanerc-json", undefined, { config: pureCfg });
  const pureWasm = wasmClient.export(bWasm, "lanerc-json", undefined, { config: pureCfg });
  expect(pureWasm).toEqual(pureJs);
  const parsedPure = JSON.parse(dec.decode(pureJs));
  expect(parsedPure.dan_any).toBeUndefined();
  expect(parsedPure.old_barrages.length).toBe(3);
  expect(wasmLanerc.exportBytes(bWasm, { embedMode: wasmLanerc.ExportEmbedMode.NONE })).toEqual(pureJs);
});
