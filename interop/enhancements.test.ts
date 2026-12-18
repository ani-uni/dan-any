// 全面增强端到端互操作验收：JS (@dan-uni/dan-any) 与 WASM (@ani-uni/dan-any) 逐字节一致。
import { test, expect } from "vite-plus/test";
import { gzipSync } from "node:zlib";
import { create, toBinary, fromBinary } from "@bufbuild/protobuf";

const jsPkg = await import("../bindings/js/dist/index.js");
const wasmPkg = await import("../bindings/wasm/dist/index.js");
const jsBiliXml = await import("../bindings/js/dist/exports/adapters/bili/xml/index.js");
const jsDdplay = await import("../bindings/js/dist/exports/adapters/ddplay/json/index.js");
const jsDanuniV2Pb = await import("../bindings/js/dist/exports/adapters/danuni/v2-pb/index.js");
const jsTencentPb = await import("../bindings/js/dist/exports/adapters/tencent/pb/index.js");
const jsAss = await import("../bindings/js/dist/exports/adapters/generic/ass/index.js");
const jsDelimited = await import("../bindings/js/dist/exports/adapters/generic/delimited/index.js");
const jsPluginsAll = await import("../bindings/js/dist/exports/plugins/all/index.js");

const { DanmakuBundleSchema } = await import("../bindings/js/dist/gen/dan_any/v3/bundle_pb.js");
const { AdOffsetConfigSchema, AdOffsetReportSchema } = await import("../bindings/js/dist/gen/dan_any/v3/ad_offset_pb.js");
const { DetaoluConfigSchema, DetaoluReportSchema } = await import("../bindings/js/dist/gen/dan_any/v3/detaolu_pb.js");
const { LikeCountReportSchema } = await import("../bindings/js/dist/gen/dan_any/v3/weight_formula_pb.js");
const { TransformConfigSchema, TransformReportSchema, ColorTransformMode } = await import("../bindings/js/dist/gen/dan_any/v3/transform_pb.js");

const dec = new TextDecoder();

function makeJsClient() {
  const client = jsPkg.createClient();
  client.use([
    jsBiliXml.component,
    jsDdplay.component,
    jsDanuniV2Pb.component,
    jsTencentPb.component,
    jsAss.component,
    jsDelimited.component,
  ]);
  for (const [id, comp] of Object.entries(jsPluginsAll.allPluginComponents)) {
    client.registerPluginModule(id, comp as any);
  }
  return client;
}

test("A1: 空 DanmakuBundle 导出 danuni-v2-pb / tencent-pb 返回 0 字节不报 NOT_REGISTERED（JS/WASM 一致）", async () => {
  const jsClient = makeJsClient();
  const wasmClient = await wasmPkg.createClient();
  const emptyBundle = toBinary(DanmakuBundleSchema, create(DanmakuBundleSchema, {}));

  for (const target of ["danuni-v2-pb", "tencent-pb"]) {
    const outJs = jsClient.export(emptyBundle, target);
    const outWasm = wasmClient.export(emptyBundle, target);
    expect(outJs.length).toBe(0);
    expect(outWasm).toEqual(outJs);
  }
});

test("A2 + A3: client.detect 自动识别 gzip (.xml.gz) 与 UTF-16LE BOM 文本（JS/WASM 一致）", async () => {
  const jsClient = makeJsClient();
  const wasmClient = await wasmPkg.createClient();
  const xml = '<i><chatid>42</chatid><d p="1.5,1,25,16777215,1700000000,0,u1,1001,5">hello gzip</d></i>';

  // gzip 压缩 XML
  const gz = new Uint8Array(gzipSync(Buffer.from(xml, "utf8")));
  const dJsGz = await jsClient.detect(gz, { filename: "sample.xml.gz" });
  const dWasmGz = await wasmClient.detect(gz, { filename: "sample.xml.gz" });
  expect(dJsGz.candidates[0]?.adapterId).toBe("dan_any.adapter.bili-xml");
  expect(dWasmGz.candidates[0]?.adapterId).toBe("dan_any.adapter.bili-xml");
  expect(dJsGz.codec).toBe(jsPkg.parser.Codec.GZIP);
  expect(dWasmGz.codec).toBe(wasmPkg.parser.Codec.GZIP);
  expect(dJsGz.normalizedSize).toBe(Buffer.byteLength(xml, "utf8"));

  // UTF-16LE BOM 编码的 XML
  const utf16 = Buffer.concat([Buffer.from([0xFF, 0xFE]), Buffer.from(xml, "utf16le")]);
  const dJs16 = await jsClient.detect(new Uint8Array(utf16), { filename: "utf16.xml" });
  const dWasm16 = await wasmClient.detect(new Uint8Array(utf16), { filename: "utf16.xml" });
  expect(dJs16.candidates[0]?.adapterId).toBe("dan_any.adapter.bili-xml");
  expect(dWasm16.candidates[0]?.adapterId).toBe("dan_any.adapter.bili-xml");
  const impJs16 = await jsClient.importBytes(new Uint8Array(utf16), "bili-xml");
  const impWasm16 = await wasmClient.importBytes(new Uint8Array(utf16), "bili-xml");
  expect(impWasm16).toEqual(impJs16);
  expect(fromBinary(DanmakuBundleSchema, impJs16).records.length).toBe(1);
});

test("B1 + B2 + D3: EXPORT_EMBED_MODE_NONE 纯净导出、bili_xml_legacy_p8 与 ddplay color_v2（JS/WASM 一致）", async () => {
  const jsClient = makeJsClient();
  const wasmClient = await wasmPkg.createClient();

  const ddplayWithGrad = JSON.stringify({
    count: 1,
    comments: [
      { cid: 10, p: "2.50,1,16777215,u1", m: "grad text", color_v2: "16478873,3389695" },
    ],
  });
  const bundleJs = await jsClient.importBytes(ddplayWithGrad, "ddplay-json");
  const bundleWasm = await wasmClient.importBytes(ddplayWithGrad, "ddplay-json");
  expect(bundleWasm).toEqual(bundleJs);
  const decoded = fromBinary(DanmakuBundleSchema, bundleJs);
  expect(decoded.records[0]!.data?.appearance?.font?.gradient?.stops.length).toBe(2);

  // bili-xml 纯净导出 + 8 字段 p
  const biliPureP8 = toBinary(
    jsPkg.adapterOptions.AdapterExportOptionsSchema,
    create(jsPkg.adapterOptions.AdapterExportOptionsSchema, {
      embedMode: jsPkg.adapterOptions.ExportEmbedMode.NONE,
      biliXmlLegacyP8: true,
    }),
  );
  const xmlJs = jsClient.export(bundleJs, "bili-xml", undefined, { config: biliPureP8 });
  const xmlWasm = wasmClient.export(bundleWasm, "bili-xml", undefined, { config: biliPureP8 });
  expect(xmlWasm).toEqual(xmlJs);
  const xmlText = dec.decode(xmlJs);
  expect(xmlText).not.toContain("dan_any");
  const pMatch = xmlText.match(/p="([^"]+)"/);
  expect(pMatch).toBeTruthy();
  expect(pMatch![1]!.split(",").length).toBe(8);

  // ddplay-json 纯净导出 + color_v2
  const ddPureGrad = toBinary(
    jsPkg.adapterOptions.AdapterExportOptionsSchema,
    create(jsPkg.adapterOptions.AdapterExportOptionsSchema, {
      embedMode: jsPkg.adapterOptions.ExportEmbedMode.NONE,
      ddplayEmitColorV2: true,
    }),
  );
  const ddJs = jsClient.export(bundleJs, "ddplay-json", undefined, { config: ddPureGrad });
  const ddWasm = wasmClient.export(bundleWasm, "ddplay-json", undefined, { config: ddPureGrad });
  expect(ddWasm).toEqual(ddJs);
  const ddObj = JSON.parse(dec.decode(ddJs));
  expect(ddObj.dan_any).toBeUndefined();
  expect(ddObj.comments[0].dan_any).toBeUndefined();
  expect(ddObj.comments[0].color_v2).toBe("16478873,3389695");
});

test("C1..C4: ad-offset 偏移缩放、detaolu 后缀/黑名单统计、weight-formula 点赞提取与 transform 插件（JS/WASM 一致）", async () => {
  const jsClient = makeJsClient();
  const wasmClient = await wasmPkg.createClient();

  const dd = JSON.stringify({
    count: 6,
    comments: [
      { cid: 1, p: "1.00,5,16777215,u1", m: "spam word" },
      { cid: 2, p: "2.00,1,16777215,u2", m: "haha" },
      { cid: 3, p: "2.50,1,16777215,u3", m: "haha" },
      { cid: 4, p: "3.00,1,16777215,u4", m: "haha" },
      { cid: 5, p: "10.00,4,16777215,u5", m: "bottom" },
      { cid: 6, p: "20.00,1,16777215,u6", m: "late" },
    ],
  });
  const bundle = await jsClient.importBytes(dd, "ddplay-json");

  // 1. ad-offset: scale + signed offset
  const offCfg = toBinary(
    AdOffsetConfigSchema,
    create(AdOffsetConfigSchema, { scaleRatio: 0.5, offsetMs: 1000n }),
  );
  const offJs = jsClient.plugin("dan_any.plugin.ad-offset", "apply", offCfg, bundle);
  const offWasm = wasmClient.plugin("dan_any.plugin.ad-offset", "apply", offCfg, bundle);
  expect(offWasm.outputBundle).toEqual(offJs.outputBundle);
  const offRep = fromBinary(AdOffsetReportSchema, offJs.report);
  expect(offRep.keptCount).toBe(6);

  // 2. detaolu: count suffix + blacklist stats
  const detCfg = toBinary(
    DetaoluConfigSchema,
    create(DetaoluConfigSchema, {
      timeWindowMs: 5000,
      blacklist: [{ pattern: "spam", isRegex: false }],
      appendCountSuffix: true,
      blacklistSampleLimit: 3,
    }),
  );
  const detJs = jsClient.plugin("dan_any.plugin.detaolu", "run", detCfg, bundle);
  const detWasm = wasmClient.plugin("dan_any.plugin.detaolu", "run", detCfg, bundle);
  expect(detWasm.outputBundle).toEqual(detJs.outputBundle);
  const detRep = fromBinary(DetaoluReportSchema, detJs.report);
  expect(detRep.blacklistStats[0]?.hitCount).toBe(1);
  expect(detRep.blacklistStats[0]?.samples).toContain("spam word");
  const detBundle = fromBinary(DanmakuBundleSchema, detJs.outputBundle);
  expect(
    detBundle.records.some((r) => r.data?.content?.body.case === "text" && r.data.content.body.value.includes("x\u200A3")),
  ).toBe(true);

  // 3. transform: fold + palette + uniform sampling
  const trCfg = toBinary(
    TransformConfigSchema,
    create(TransformConfigSchema, {
      maxRecords: 3,
      foldTopBottomToScroll: true,
      colorMode: ColorTransformMode.COLOR_TRANSFORM_PALETTE,
      colorPool: [0xFFFF0000, 0xFF00FF00],
      randomSeed: 42n,
    }),
  );
  const trJs = jsClient.plugin("dan_any.plugin.transform", "apply", trCfg, bundle);
  const trWasm = wasmClient.plugin("dan_any.plugin.transform", "apply", trCfg, bundle);
  expect(trWasm.outputBundle).toEqual(trJs.outputBundle);
  const trRep = fromBinary(TransformReportSchema, trJs.report);
  expect(trRep.outputCount).toBe(3);
  expect(trRep.sampledDropped).toBe(3);

  // 4. weight-formula: extract_like_counts
  const wfJs = jsClient.plugin("dan_any.plugin.weight-formula", "extract_like_counts", new Uint8Array(0), bundle);
  const wfWasm = wasmClient.plugin("dan_any.plugin.weight-formula", "extract_like_counts", new Uint8Array(0), bundle);
  expect(wfWasm.outputBundle).toEqual(wfJs.outputBundle);
  const likeRep = fromBinary(LikeCountReportSchema, wfJs.report);
  expect(likeRep.algorithmId).toBe("dan_any.signal.like_count");
});

test("D1 + D2: generic-ass SSA/绘图导入与 generic-delimited CSV/TSV 互转（JS/WASM 一致）", async () => {
  const jsClient = makeJsClient();
  const wasmClient = await wasmPkg.createClient();

  const ssa = [
    "[Script Info]",
    "WrapStyle: 0",
    "[V4 Styles]",
    "Format: Name, Fontname, Fontsize, PrimaryColour, SecondaryColour, TertiaryColour, BackColour, Bold, Italic, BorderStyle, Outline, Shadow, Alignment, MarginL, MarginR, MarginV, AlphaLevel, Encoding",
    "Style: Default,Arial,28,255,0,0,0,0,0,1,2,0,2,0,0,0,0,0",
    "[Events]",
    "Format: Marked, Start, End, Style, Name, MarginL, MarginR, MarginV, Effect, Text",
    "Dialogue: Marked=0,0:00:01.00,0:00:05.00,Default,,0,0,0,,{\\p1}m 0 0 l 10 10{\\p0}",
    "Dialogue: Marked=0,0:00:02.00,0:00:06.00,Default,,0,0,0,,{\\a6\\t(0,500,\\c&H00FF00&)}line1\\nline2",
  ].join("\n");
  const assJs = await jsClient.importBytes(ssa, "generic-ass");
  const assWasm = await wasmClient.importBytes(ssa, "generic-ass");
  expect(assWasm).toEqual(assJs);
  const assBundle = fromBinary(DanmakuBundleSchema, assJs);
  expect(assBundle.records.length).toBe(1);
  expect(assBundle.records[0]!.data?.content?.body).toEqual({ case: "text", value: "line1 line2" });

  const csv = "# comment\n00:01:02.500,first line\n12.5\tsecond line\n";
  const detJs = await jsClient.detect(csv, { filename: "local.csv" });
  const detWasm = await wasmClient.detect(csv, { filename: "local.csv" });
  expect(detJs.candidates[0]?.adapterId).toBe("dan_any.adapter.generic-delimited");
  expect(detWasm.candidates[0]?.adapterId).toBe("dan_any.adapter.generic-delimited");

  const impJs = await jsClient.importBytes(csv, "generic-delimited");
  const impWasm = await wasmClient.importBytes(csv, "generic-delimited");
  expect(impWasm).toEqual(impJs);
  expect(fromBinary(DanmakuBundleSchema, impJs).records.length).toBe(2);
});
