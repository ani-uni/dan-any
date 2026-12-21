// 通用适配器/转换器配置：JS (@dan-uni/dan-any) 与 WASM (@ani-uni/dan-any) 同形且产物逐字节一致。
import { test, expect } from "vite-plus/test";
import { create, toBinary, fromBinary } from "@bufbuild/protobuf";

const jsPkg = await import("../bindings/js/dist/index.js");
const wasmPkg = await import("../bindings/wasm/dist/index.js");
const jsDdplay = await import("../bindings/js/dist/exports/adapters/ddplay/json/index.js");
const wasmDdplay = await import("../bindings/wasm/dist/exports/adapters/ddplay/json/index.js");
const jsArt = await import("../bindings/js/dist/exports/adapters/artplayer/json/index.js");
const wasmArt = await import("../bindings/wasm/dist/exports/adapters/artplayer/json/index.js");
const jsBili = await import("../bindings/js/dist/exports/adapters/bili/xml/index.js");
const wasmBili = await import("../bindings/wasm/dist/exports/adapters/bili/xml/index.js");
const jsXigua = await import("../bindings/js/dist/exports/adapters/xigua/json/index.js");
const wasmXigua = await import("../bindings/wasm/dist/exports/adapters/xigua/json/index.js");
const { DanmakuBundleSchema } = await import("../bindings/js/dist/gen/dan_any/v3/bundle_pb.js");

const DDPLAY_JSON = JSON.stringify({
  count: 2,
  comments: [
    { cid: 101, p: "1.50,1,16777215,u1", m: "hello ddplay" },
    { cid: 102, p: "3.00,5,16711680,u2", m: "second" },
  ],
});

const ARTPLAYER_JSON = JSON.stringify([
  { text: "hello art", time: 2.5, mode: 0, color: "#FFFFFF", border: false, style: {} },
]);

const dec = new TextDecoder();

function makeJsClient() {
  const client = jsPkg.createClient();
  client.use([jsDdplay.component, jsArt.component, jsBili.component, jsXigua.component]);
  return client;
}

test("主包与子路径均导出 AdapterImportOptionsSchema / AdapterExportOptionsSchema / ExportEmbedMode", async () => {
  await wasmDdplay.ready;
  expect(jsPkg.adapterOptions.AdapterImportOptionsSchema).toBeDefined();
  expect(wasmPkg.adapterOptions.AdapterImportOptionsSchema).toBeDefined();
  expect(jsPkg.adapterOptions.AdapterExportOptionsSchema).toBeDefined();
  expect(wasmPkg.adapterOptions.AdapterExportOptionsSchema).toBeDefined();
  expect(jsDdplay.ExportEmbedMode.LOSSY).toBe(wasmDdplay.ExportEmbedMode.LOSSY);
  expect(typeof jsDdplay.encodeImportOptions).toBe("function");
  expect(typeof wasmDdplay.encodeExportOptions).toBe("function");
});

test("ddplay-json：传入 mediaId 影响 source_media、origin.id 与导出 dan_any.data（JS/WASM 逐字节一致）", async () => {
  await wasmDdplay.ready;
  const jsClient = makeJsClient();
  const wasmClient = await wasmPkg.createClient();

  const cfgBytes = toBinary(
    jsPkg.adapterOptions.AdapterImportOptionsSchema,
    create(jsPkg.adapterOptions.AdapterImportOptionsSchema, { mediaId: "123456" }),
  );

  // client.importBytes
  const defJs = await jsClient.importBytes(DDPLAY_JSON, "ddplay-json");
  const epJs = await jsClient.importBytes(DDPLAY_JSON, "ddplay-json", { config: cfgBytes });
  const epWasm = await wasmClient.importBytes(DDPLAY_JSON, "ddplay-json", { config: cfgBytes });
  expect(epWasm).toEqual(epJs);

  const bDef = fromBinary(DanmakuBundleSchema, defJs);
  const bEp = fromBinary(DanmakuBundleSchema, epJs);
  expect(bDef.originMetas[bDef.origins[0]!.metaIndex]!.sourceMedia?.mediaId).toBe("0");
  expect(bEp.originMetas[bEp.origins[0]!.metaIndex]!.sourceMedia?.mediaId).toBe("123456");
  expect(bEp.origins[0]!.id).not.toBe(bDef.origins[0]!.id);

  // 子路径 importBytes 支持 Uint8Array 与对象两种形式
  const subJsObj = await jsDdplay.importBytes(DDPLAY_JSON, 1n, { mediaId: "123456" });
  const subJsBin = await jsDdplay.importBytes(DDPLAY_JSON, 1n, cfgBytes);
  const subWasmObj = await wasmDdplay.importBytes(DDPLAY_JSON, 1n, { mediaId: "123456" });
  expect(subJsObj).toEqual(subJsBin);
  expect(subWasmObj).toEqual(subJsObj);

  // 反向导出 ddplay-json，根部 dan_any.data 携带 123456
  const outJs = jsClient.export(epJs, "ddplay-json");
  const outWasm = wasmClient.export(epWasm, "ddplay-json");
  expect(outWasm).toEqual(outJs);
  expect(dec.decode(outJs)).toContain('"data":"123456"');
});

test("artplayer-json / bili-xml / xigua-json：Embed vs Lossy 与分片导出在 JS/WASM 逐字节一致", async () => {
  await wasmArt.ready;
  const jsClient = makeJsClient();
  const wasmClient = await wasmPkg.createClient();

  const artCfg = jsArt.encodeImportOptions({ mediaId: "player-99" });
  const artBundleJs = await jsClient.importBytes(ARTPLAYER_JSON, "artplayer-json", { config: artCfg });
  const artBundleWasm = await wasmClient.importBytes(ARTPLAYER_JSON, "artplayer-json", { config: artCfg });
  expect(artBundleWasm).toEqual(artBundleJs);
  const bArt = fromBinary(DanmakuBundleSchema, artBundleJs);
  expect(bArt.originMetas[bArt.origins[0]!.metaIndex]!.sourceMedia?.mediaId).toBe("player-99");

  const lossyCfg = jsDdplay.encodeExportOptions({ embedMode: jsDdplay.ExportEmbedMode.LOSSY });
  const biliLossyCfg = jsBili.encodeExportOptions({
    embedMode: jsBili.ExportEmbedMode.LOSSY,
    skipCommand: false,
  });

  // artplayer bundle → ddplay-json (Lossy) + 分片 onProgress
  let jsTicks = 0;
  let wasmTicks = 0;
  const ddLossyJs = jsClient.export(artBundleJs, "ddplay-json", undefined, {
    config: lossyCfg,
    progressStepUnits: 1,
    onProgress: () => { jsTicks += 1; },
  });
  const ddLossyWasm = wasmClient.export(artBundleWasm, "ddplay-json", undefined, {
    config: lossyCfg,
    progressStepUnits: 1,
    onProgress: () => { wasmTicks += 1; },
  });
  expect(jsTicks).toBeGreaterThan(0);
  expect(wasmTicks).toBeGreaterThan(0);
  expect(ddLossyWasm).toEqual(ddLossyJs);
  expect(dec.decode(ddLossyJs)).toContain('"dan_any":"lossy"');

  // 子路径 exportBytes（对象形式）
  expect(jsDdplay.exportBytes(artBundleJs, { embedMode: jsDdplay.ExportEmbedMode.LOSSY })).toEqual(ddLossyJs);
  expect(wasmDdplay.exportBytes(artBundleWasm, { embedMode: wasmDdplay.ExportEmbedMode.LOSSY })).toEqual(ddLossyJs);

  // client.convert 同时传 importConfig 与 exportConfig（artplayer → bili-xml Lossy）
  const convJs = await jsClient.convert(ARTPLAYER_JSON, {
    from: "artplayer-json",
    to: "bili-xml",
    importConfig: artCfg,
    exportConfig: biliLossyCfg,
  });
  const convWasm = await wasmClient.convert(ARTPLAYER_JSON, {
    from: "artplayer-json",
    to: "bili-xml",
    importConfig: artCfg,
    exportConfig: biliLossyCfg,
  });
  expect(convWasm.bytes).toEqual(convJs.bytes);
  expect(dec.decode(convJs.bytes)).toContain('dan_any="lossy"');
  expect(dec.decode(convJs.bytes)).toContain("<chatid>player-99</chatid>");

  // ExportPolicy 族：xigua-json Lossy
  const xgJs = jsXigua.exportBytes(artBundleJs, { embedMode: jsXigua.ExportEmbedMode.LOSSY });
  const xgWasm = wasmXigua.exportBytes(artBundleWasm, { embedMode: wasmXigua.ExportEmbedMode.LOSSY });
  expect(xgWasm).toEqual(xgJs);
  expect(dec.decode(xgJs)).toContain('"dan_any":"lossy"');
});
