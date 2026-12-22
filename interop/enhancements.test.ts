// 全面增强端到端互操作验收：JS (@dan-uni/dan-any) 与 WASM (@ani-uni/dan-any) 逐字节一致。
import { test, expect } from "vite-plus/test";
import { gzipSync } from "node:zlib";
import { create, toBinary, fromBinary } from "@bufbuild/protobuf";

const jsPkg = await import("../bindings/js/dist/index.js");
const wasmPkg = await import("../bindings/wasm/dist/index.js");
const jsBiliXml = await import("../bindings/js/dist/exports/adapters/bili/xml/index.js");
const jsDdplay = await import("../bindings/js/dist/exports/adapters/ddplay/json/index.js");
const jsDanuniV2Pb = await import("../bindings/js/dist/exports/adapters/danuni/v2-pb/index.js");
const jsIqiyiPb = await import("../bindings/js/dist/exports/adapters/iqiyi/pb/index.js");
const jsIqiyiXml = await import("../bindings/js/dist/exports/adapters/iqiyi/xml/index.js");
const jsTencentPb = await import("../bindings/js/dist/exports/adapters/tencent/pb/index.js");
const jsAss = await import("../bindings/js/dist/exports/adapters/generic/ass/index.js");
const jsDelimited = await import("../bindings/js/dist/exports/adapters/generic/delimited/index.js");
const jsLeshi = await import("../bindings/js/dist/exports/adapters/leshi/json/index.js");
const jsXigua = await import("../bindings/js/dist/exports/adapters/xigua/json/index.js");
const jsMaiduidui = await import("../bindings/js/dist/exports/adapters/maiduidui/json/index.js");
const jsPluginsAll = await import("../bindings/js/dist/exports/plugins/all/index.js");
const jsCatalog = await import("../bindings/js/dist/exports/adapters/catalog/index.js");
const wasmCatalog = await import("../bindings/wasm/dist/exports/adapters/catalog/index.js");
const jsLazy = await import("../bindings/js/dist/exports/lazy/index.js");
const wasmLazy = await import("../bindings/wasm/dist/exports/lazy/index.js");

const { DanmakuBundleSchema } = await import("../bindings/js/dist/gen/dan_any/v3/bundle_pb.js");
const { DanmakuRecordSchema, DanmakuSchema, DanmakuTimeSchema } = await import(
  "../bindings/js/dist/gen/dan_any/v3/danmaku_pb.js"
);
const { DanmakuContentSchema } = await import("../bindings/js/dist/gen/dan_any/v3/content_pb.js");
const { AppearanceSchema, ColorStopSchema, TextGradientSchema, FontStyleSchema, Placement } = await import(
  "../bindings/js/dist/gen/dan_any/v3/appearance_pb.js"
);
const { OriginMetaSchema, OriginLinkSchema, OriginAttachmentSchema } = await import(
  "../bindings/js/dist/gen/dan_any/v3/provenance_pb.js"
);
const { WeightSignalSchema } = await import("../bindings/js/dist/gen/dan_any/v3/processing_pb.js");
const { TimelineConfigSchema, TimelineReportSchema, TimelineNegativePolicy } = await import(
  "../bindings/js/dist/gen/dan_any/v3/timeline_pb.js"
);
const { DetaoluConfigSchema, DetaoluReportSchema, DetaoluRegexRuleSchema } = await import(
  "../bindings/js/dist/gen/dan_any/v3/detaolu_pb.js"
);
const {
  TransformConfigSchema,
  TransformReportSchema,
  ColorTransformMode,
  LikeBadgeConfigSchema,
  PlatformHotThresholdSchema,
} = await import("../bindings/js/dist/gen/dan_any/v3/transform_pb.js");
const {
  CurationBatchesInputSchema,
  CurationBatchesReportSchema,
  AutoAlignConfigSchema,
  CrossSourceMatchConfigSchema,
} = await import("../bindings/js/dist/gen/dan_any/v3/curation_pb.js");
const {
  WatermarkInjectConfigSchema,
  WatermarkInjectReportSchema,
  WatermarkVerifyConfigSchema,
  WatermarkVerifyReportSchema,
  WatermarkStripReportSchema,
} = await import("../bindings/js/dist/gen/dan_any/v3/watermark_pb.js");
const {
  ScriptConvertConfigSchema,
  ScriptConvertReportSchema,
  ScriptConvertDirection,
} = await import("../bindings/js/dist/gen/dan_any/v3/script_convert_pb.js");
const { LikeCountReportSchema } = await import("../bindings/js/dist/gen/dan_any/v3/weight_formula_pb.js");
const { AssOptionsSchema } = await import("../bindings/js/dist/gen/dan_any/v3/ass_pb.js");

const dec = new TextDecoder();
const enc = new TextEncoder();
const HAIR = "\u200A";

function makeJsClient() {
  const client = jsPkg.createClient();
  client.use([
    jsBiliXml.component,
    jsDdplay.component,
    jsDanuniV2Pb.component,
    jsIqiyiPb.component,
    jsIqiyiXml.component,
    jsTencentPb.component,
    jsAss.component,
    jsDelimited.component,
    jsLeshi.component,
    jsXigua.component,
    jsMaiduidui.component,
  ]);
  for (const [id, comp] of Object.entries(jsPluginsAll.allPluginComponents)) {
    client.registerPluginModule(id, comp as any);
  }
  return client;
}

async function makeClients() {
  return { jsClient: makeJsClient(), wasmClient: await wasmPkg.createClient() };
}

type RecInit = {
  id: string;
  text?: string;
  pos: number;
  author?: string;
  color?: number;
  placement?: number;
  fontSize?: number;
  gradientEnd?: number;
};

function mkRecord(init: RecInit): any {
  const font: any = {};
  if (init.color !== undefined) font.colorArgb = (0xff000000 | (init.color & 0xffffff)) >>> 0;
  if (init.fontSize !== undefined) font.sizePx = init.fontSize;
  if (init.gradientEnd !== undefined) {
    font.gradient = create(TextGradientSchema, {
      stops: [
        create(ColorStopSchema, { colorArgb: (0xff000000 | (init.color ?? 0xffffff)) >>> 0 }),
        create(ColorStopSchema, { colorArgb: (0xff000000 | init.gradientEnd) >>> 0 }),
      ],
    });
  }
  return create(DanmakuRecordSchema, {
    id: init.id,
    data: create(DanmakuSchema, {
      time: create(DanmakuTimeSchema, { positionMs: init.pos }),
      author: init.author ? { id: { domain: "test", id: init.author } } : undefined,
      appearance: create(AppearanceSchema, {
        placement: init.placement ?? Placement.SCROLL_RTL,
        font: create(FontStyleSchema, font),
      }),
      content: create(DanmakuContentSchema, { body: { case: "text", value: init.text ?? "" } }),
    }),
  });
}

function mkBundle(records: (RecInit | ReturnType<typeof mkRecord>)[], extras: Partial<{
  origins: any[];
  originMetas: any[];
  originLinks: any[];
  weightSignals: any[];
  contentDigests: boolean;
}> = {}) {
  const withDigests = extras.contentDigests !== false;
  return toBinary(
    DanmakuBundleSchema,
    create(DanmakuBundleSchema, {
      records: records.map((raw) => {
        const r = "$typeName" in raw ? raw : mkRecord(raw as RecInit);
        if (!withDigests) return r;
        r.contentDigest = create(DanmakuRecordSchema.fields.find((f) => f.localName === "contentDigest")!.message!, {
          algorithm: "sha256",
          value: new Uint8Array(32).fill(1),
        });
        return r;
      }),
      origins: extras.origins ?? [],
      originMetas: extras.originMetas ?? [],
      originLinks: extras.originLinks ?? [],
      weightSignals: extras.weightSignals ?? [],
    }),
  );
}

function positions(bundleBytes: Uint8Array): [string, number][] {
  return fromBinary(DanmakuBundleSchema, bundleBytes).records.map((r) => [
    r.id,
    r.data?.time?.positionMs ?? 0,
  ]);
}

function texts(bundleBytes: Uint8Array): [string, string][] {
  return fromBinary(DanmakuBundleSchema, bundleBytes).records.map((r) => [
    r.id,
    r.data?.content?.body.case === "text" ? r.data.content.body.value : "",
  ]);
}

function reportOf(r: { report: Uint8Array }, schema: any) {
  return fromBinary(schema, r.report) as any;
}

test("A1: 空 DanmakuBundle 导出 danuni-v2-pb / tencent-pb 返回 0 字节不报 NOT_REGISTERED（JS/WASM 一致）", async () => {
  const { jsClient, wasmClient } = await makeClients();
  const emptyBundle = toBinary(DanmakuBundleSchema, create(DanmakuBundleSchema, {}));

  for (const target of ["danuni-v2-pb", "tencent-pb"]) {
    const outJs = jsClient.export(emptyBundle, target);
    const outWasm = wasmClient.export(emptyBundle, target);
    expect(outJs.length).toBe(0);
    expect(outWasm).toEqual(outJs);
  }
});

test("A2 + A3: client.detect 自动识别 gzip (.xml.gz) 与 UTF-16LE BOM 文本（JS/WASM 一致）", async () => {
  const { jsClient, wasmClient } = await makeClients();
  const xml = '<i><chatid>42</chatid><d p="1.5,1,25,16777215,1700000000,0,u1,1001,5">hello gzip</d></i>';

  const gz = new Uint8Array(gzipSync(Buffer.from(xml, "utf8")));
  const dJsGz = await jsClient.detect(gz, { filename: "sample.xml.gz" });
  const dWasmGz = await wasmClient.detect(gz, { filename: "sample.xml.gz" });
  expect(dJsGz.candidates[0]?.adapterId).toBe("dan_any.adapter.bili-xml");
  expect(dWasmGz.candidates[0]?.adapterId).toBe("dan_any.adapter.bili-xml");
  expect(dJsGz.codec).toBe(jsPkg.parser.Codec.GZIP);
  expect(dWasmGz.codec).toBe(wasmPkg.parser.Codec.GZIP);
  expect(dJsGz.normalizedSize).toBe(Buffer.byteLength(xml, "utf8"));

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
  const { jsClient, wasmClient } = await makeClients();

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

test("C1: timeline 偏移缩放/裁剪/负值策略/分段拼接（JS/WASM 逐字节一致）", async () => {
  const { jsClient, wasmClient } = await makeClients();
  const bundle = mkBundle([
    { id: "below", pos: 500, text: "a" },
    { id: "s1a", pos: 1500, text: "b" },
    { id: "s1b", pos: 1999, text: "c" },
    { id: "s2a", pos: 2000, text: "d" },
    { id: "s2b", pos: 2500, text: "e" },
    { id: "above", pos: 6000, text: "f" },
  ]);

  const globalCfg = toBinary(
    TimelineConfigSchema,
    create(TimelineConfigSchema, {
      clipStartMs: 1000,
      clipEndMs: 5000,
      scaleRatio: 1.5,
      offsetMs: 200n,
      negativePolicy: TimelineNegativePolicy.TIMELINE_NEGATIVE_CLAMP_ZERO,
      includeDecisions: true,
    }),
  );
  const globalJs = jsClient.plugin("dan_any.plugin.timeline", "apply", globalCfg, bundle);
  const globalWasm = wasmClient.plugin("dan_any.plugin.timeline", "apply", globalCfg, bundle);
  expect(globalWasm.outputBundle).toEqual(globalJs.outputBundle);
  expect(globalWasm.report).toEqual(globalJs.report);
  expect(positions(globalJs.outputBundle)).toEqual([
    ["s1a", 2450],
    ["s1b", 3199],
    ["s2a", 3200],
    ["s2b", 3950],
  ]);
  const globalReport = reportOf(globalJs, TimelineReportSchema);
  expect(globalReport.keptCount).toBe(4);
  expect(globalReport.clampedCount).toBe(0);
  expect(globalReport.decisions.length).toBe(6);

  const clampCfg = toBinary(
    TimelineConfigSchema,
    create(TimelineConfigSchema, {
      offsetMs: -3000n,
      negativePolicy: TimelineNegativePolicy.TIMELINE_NEGATIVE_CLAMP_ZERO,
    }),
  );
  const clampJs = jsClient.plugin("dan_any.plugin.timeline", "apply", clampCfg, bundle);
  const clampWasm = wasmClient.plugin("dan_any.plugin.timeline", "apply", clampCfg, bundle);
  expect(clampWasm.outputBundle).toEqual(clampJs.outputBundle);
  expect(positions(clampJs.outputBundle).some(([, pos]) => pos === 0)).toBe(true);

  const segmentCfg = toBinary(
    TimelineConfigSchema,
    create(TimelineConfigSchema, {
      segments: [
        { clipStartMs: 1000, clipEndMs: 1999, offsetMs: 0n },
        { clipStartMs: 2000, offsetMs: 100n, scaleRatio: 0.5 },
      ],
    }),
  );
  const segJs = jsClient.plugin("dan_any.plugin.timeline", "apply", segmentCfg, bundle);
  const segWasm = wasmClient.plugin("dan_any.plugin.timeline", "apply", segmentCfg, bundle);
  expect(segWasm.outputBundle).toEqual(segJs.outputBundle);
  expect(positions(segJs.outputBundle)).toEqual([
    ["s1a", 500],
    ["s1b", 999],
    ["s2a", 100],
    ["s2b", 350],
    ["above", 2100],
  ]);
});

test("C2: detaolu 正则/黑名单统计/blockedWordsRaw/includeDecisions/桶/容差/后缀/点赞/渐变（JS/WASM 一致）", async () => {
  const { jsClient, wasmClient } = await makeClients();
  const bundle = mkBundle([
    { id: "a", pos: 1000, text: "xxFOO123BARyy", author: "u1" },
    { id: "b", pos: 2009, text: "同文", author: "u2", color: 0xffffff, gradientEnd: 0x00ff00 },
    { id: "c", pos: 2015, text: "同文", author: "u3" },
    { id: "d", pos: 3000, text: "98765", author: "u4" },
    { id: "e", pos: 4000, text: "a[b", author: "u5" },
    { id: "f", pos: 5000, text: "广告，正常", author: "u6" },
    { id: "g", pos: 6000, text: "clean", author: "u7" },
  ]);
  const cfg = toBinary(
    DetaoluConfigSchema,
    create(DetaoluConfigSchema, {
      timeWindowMs: 0,
      maxEditDistance: 0,
      maxCosine: 100,
      blacklist: [
        create(DetaoluRegexRuleSchema, { pattern: "foo.*bar", isRegex: true, flags: "i" }),
        create(DetaoluRegexRuleSchema, { pattern: "^\\d+$", isRegex: true, flags: "" }),
        create(DetaoluRegexRuleSchema, { pattern: "(", isRegex: true, flags: "" }),
      ],
      blockedWordsRaw: "广告，/xyz/i",
      blacklistSampleLimit: 2,
      includeDecisions: true,
      bucketDurationMs: 1000,
      timePointToleranceMs: 10,
      stripCountSuffix: true,
      appendCountSuffix: true,
      countSuffixFormat: `{text}${HAIR}x${HAIR}{count}`,
      normalizeByDistinctOrigins: true,
      aggregateLikes: true,
      inheritGradient: true,
    }),
  );
  const js = jsClient.plugin("dan_any.plugin.detaolu", "run", cfg, bundle);
  const wasm = wasmClient.plugin("dan_any.plugin.detaolu", "run", cfg, bundle);
  expect(wasm.outputBundle).toEqual(js.outputBundle);
  expect(wasm.report).toEqual(js.report);
  const report = reportOf(js, DetaoluReportSchema);
  expect(report.invalidPatterns).toEqual(["(", "xyz"].filter((p) => report.invalidPatterns.includes(p)));
  expect(report.invalidPatterns.length).toBeGreaterThan(0);
  expect(report.blacklistStats.length).toBe(5);
  expect(report.filterDecisions.length).toBe(7);

  const defaultCfgBytes = toBinary(
    DetaoluConfigSchema,
    create(DetaoluConfigSchema, { timeWindowMs: 0, maxEditDistance: 0, maxCosine: 100 }),
  );
  const defJs = jsClient.plugin("dan_any.plugin.detaolu", "run", defaultCfgBytes, bundle);
  const defWasm = wasmClient.plugin("dan_any.plugin.detaolu", "run", defaultCfgBytes, bundle);
  expect(defWasm.outputBundle).toEqual(defJs.outputBundle);
  expect(reportOf(defJs, DetaoluReportSchema).filterDecisions.length).toBe(0);
});

test("C3: transform gradientSkin/forceRecolor/likeBadge（JS/WASM 逐字节一致）", async () => {
  const { jsClient, wasmClient } = await makeClients();
  const bundle = mkBundle(
    [
      { id: "white", pos: 500, text: "heat", color: 0xffffff },
      { id: "red", pos: 1500, text: "colored", color: 0xff0000 },
      { id: "top", pos: 2500, text: "top", color: 0xffffff, placement: Placement.TOP },
      { id: "ltr", pos: 3500, text: "reverse", color: 0xffffff, placement: Placement.SCROLL_LTR },
    ],
    {
      originMetas: [
        create(OriginMetaSchema, { platform: "fake", format: "fake.json", adapterId: "dan_any.adapter.fake" }),
      ],
      origins: [
        create(DanmakuBundleSchema.fields.find((f) => f.localName === "origins")!.message!, {
          id: "orig-fake-1",
          metaIndex: 0,
        }),
      ],
      originLinks: [
        create(OriginLinkSchema, {
          recordId: "white",
          origins: [create(OriginAttachmentSchema, { originId: "orig-fake-1" })],
        }),
      ],
      weightSignals: [
        create(WeightSignalSchema, {
          targetRecordId: "white",
          value: 150,
          algorithmId: "dan_any.signal.like_count.raw",
          algorithmVersion: "1",
        }),
        create(WeightSignalSchema, {
          targetRecordId: "red",
          value: 999,
          algorithmId: "dan_any.signal.like_count.raw",
          algorithmVersion: "1",
        }),
      ],
    },
  );
  const cfg = toBinary(
    TransformConfigSchema,
    create(TransformConfigSchema, {
      foldTopBottomToScroll: true,
      foldReverseToScroll: true,
      colorMode: ColorTransformMode.COLOR_TRANSFORM_PALETTE,
      onlyRecolorWhite: true,
      gradientSkin: "bilibili",
      forceRecolorPlatforms: ["fake"],
      gradientChance: 1,
      gradientCycleMs: 1000,
      randomSeed: 1n,
      likeBadge: create(LikeBadgeConfigSchema, {
        enabled: true,
        minDisplay: 5,
        hotThreshold: 1000,
        platformHotThresholds: [
          create(PlatformHotThresholdSchema, { platform: "fake", hotThreshold: 100 }),
        ],
      }),
    }),
  );
  const js = jsClient.plugin("dan_any.plugin.transform", "apply", cfg, bundle);
  const wasm = wasmClient.plugin("dan_any.plugin.transform", "apply", cfg, bundle);
  expect(wasm.outputBundle).toEqual(js.outputBundle);
  expect(wasm.report).toEqual(js.report);
  const report = reportOf(js, TransformReportSchema);
  expect(report.likeBadgesApplied).toBe(2);
  const outTexts = texts(js.outputBundle);
  expect(outTexts.some(([, t]) => t.includes(`${HAIR}♡`))).toBe(true);
  expect(outTexts.some(([, t]) => t.includes(`${HAIR}🔥`))).toBe(true);
});

test("C4: curation auto_align / curate_batches（直接 DanmakuBundle[]，+15s 自动发现与对齐）", async () => {
  const { jsClient, wasmClient } = await makeClients();
  const reference = mkBundle([
    { id: "r1", pos: 1000, text: "alpha" },
    { id: "r2", pos: 5000, text: "beta" },
    { id: "r3", pos: 10000, text: "gamma" },
  ]);
  const shifted = mkBundle([
    { id: "t1", pos: 16000, text: "alpha" },
    { id: "t2", pos: 20000, text: "beta" },
    { id: "t3", pos: 25000, text: "gamma" },
  ]);
  const input = toBinary(
    CurationBatchesInputSchema,
    create(CurationBatchesInputSchema, {
      bundles: [reference, shifted],
      batchIds: ["ref", "target"],
      autoAlign: create(AutoAlignConfigSchema, { applyAlignment: true }),
      matchConfig: create(CrossSourceMatchConfigSchema, {
        enabled: true,
        timeToleranceMs: 100,
        allowDigestMatch: true,
        allowTextMatch: true,
      }),
    }),
  );
  const js = jsClient.plugin("dan_any.plugin.curation", "curate_batches", new Uint8Array(0), input);
  const wasm = wasmClient.plugin("dan_any.plugin.curation", "curate_batches", new Uint8Array(0), input);
  expect(wasm.report).toEqual(js.report);
  const report = reportOf(js, CurationBatchesReportSchema);
  expect(report.estimates[1]!.estimatedOffsetMs).toBe(15000);
  expect(report.estimates[1]!.applied).toBe(true);
  expect(report.alignedBundles.length).toBe(2);
  expect(positions(report.alignedBundles[1]!)).toEqual([
    ["t1", 1000],
    ["t2", 5000],
    ["t3", 10000],
  ]);

  const jsAlign = jsClient.plugin("dan_any.plugin.curation", "auto_align", new Uint8Array(0), input);
  const wasmAlign = wasmClient.plugin("dan_any.plugin.curation", "auto_align", new Uint8Array(0), input);
  expect(wasmAlign.report).toEqual(jsAlign.report);
});

test("C5: watermark inject → verify（正确密钥 resourceMatched / 错误密钥失败）→ strip（JS/WASM 逐字节一致）", async () => {
  const { jsClient, wasmClient } = await makeClients();
  const bundle = mkBundle([
    { id: "w1", pos: 10000, text: "original" },
    { id: "w2", pos: 20000, text: "other" },
  ]);
  const injectCfg = toBinary(
    WatermarkInjectConfigSchema,
    create(WatermarkInjectConfigSchema, {
      text: "内部水印",
      secret: "test-secret-0123456789",
      resourceKey: "episode:1",
      intervalSec: 30,
      firstSec: 5,
      maxWatermarks: 1,
      timestampMs: 1700000000000n,
      nonce: 0xabcd,
      randomSeed: 12345n,
    }),
  );
  const injJs = jsClient.plugin("dan_any.plugin.watermark", "inject", injectCfg, bundle);
  const injWasm = wasmClient.plugin("dan_any.plugin.watermark", "inject", injectCfg, bundle);
  expect(injWasm.outputBundle).toEqual(injJs.outputBundle);
  expect(injWasm.report).toEqual(injJs.report);
  expect(reportOf(injJs, WatermarkInjectReportSchema).injectedCount).toBeGreaterThan(0);
  const injected = injJs.outputBundle;
  expect(texts(injected)[0]![1]).not.toBe("original");

  const verifyCfg = toBinary(
    WatermarkVerifyConfigSchema,
    create(WatermarkVerifyConfigSchema, {
      secret: "test-secret-0123456789",
      expectedResourceKey: "episode:1",
    }),
  );
  const verJs = jsClient.plugin("dan_any.plugin.watermark", "verify", verifyCfg, injected);
  const verWasm = wasmClient.plugin("dan_any.plugin.watermark", "verify", verifyCfg, injected);
  expect(verWasm.report).toEqual(verJs.report);
  const verReport = reportOf(verJs, WatermarkVerifyReportSchema);
  expect(verReport.validCount).toBeGreaterThan(0);
  expect(verReport.matches[0]!.resourceMatched).toBe(true);

  const wrongCfg = toBinary(
    WatermarkVerifyConfigSchema,
    create(WatermarkVerifyConfigSchema, { secret: "wrong-secret-9876543210" }),
  );
  const wrongJs = jsClient.plugin("dan_any.plugin.watermark", "verify", wrongCfg, injected);
  const wrongWasm = wasmClient.plugin("dan_any.plugin.watermark", "verify", wrongCfg, injected);
  expect(wrongWasm.report).toEqual(wrongJs.report);
  expect(reportOf(wrongJs, WatermarkVerifyReportSchema).validCount).toBe(0);

  const stripJs = jsClient.plugin("dan_any.plugin.watermark", "strip", new Uint8Array(0), injected);
  const stripWasm = wasmClient.plugin("dan_any.plugin.watermark", "strip", new Uint8Array(0), injected);
  expect(stripWasm.outputBundle).toEqual(stripJs.outputBundle);
  expect(reportOf(stripJs, WatermarkStripReportSchema).strippedCount).toBeGreaterThan(0);
  for (const [, text] of texts(stripJs.outputBundle)) {
    expect(text.includes(HAIR)).toBe(false);
  }

  // Provenance 深度联动：由上游 Origin 自动派生 resource_key、写入溯源链并在 verify 中联合反查。
  const importedBili = await jsClient.importBytes(
    '<i><chatid>98765</chatid><d p="10.0,1,25,16777215,1700000000,0,u1,5001,5">hello origin</d></i>',
    "bili-xml",
    { seed: 7n },
  );
  const provInjectCfg = toBinary(
    WatermarkInjectConfigSchema,
    create(WatermarkInjectConfigSchema, {
      text: "溯源水印",
      secret: "test-secret-0123456789",
      intervalSec: 30,
      firstSec: 5,
      maxWatermarks: 1,
      timestampMs: 1700000000000n,
      nonce: 0x1234,
      randomSeed: 99n,
    }),
  );
  const provInjJs = jsClient.plugin("dan_any.plugin.watermark", "inject", provInjectCfg, importedBili);
  const provInjWasm = wasmClient.plugin("dan_any.plugin.watermark", "inject", provInjectCfg, importedBili);
  expect(provInjWasm.outputBundle).toEqual(provInjJs.outputBundle);
  expect(provInjWasm.report).toEqual(provInjJs.report);
  const provInjRep = reportOf(provInjJs, WatermarkInjectReportSchema);
  expect(provInjRep.injectedCount).toBe(1);
  expect(provInjRep.provenanceOriginsAdded).toBe(1);

  const provVerCfg = toBinary(
    WatermarkVerifyConfigSchema,
    create(WatermarkVerifyConfigSchema, {
      secret: "test-secret-0123456789",
      attachVerifiedProvenance: true,
    }),
  );
  const provVerJs = jsClient.plugin("dan_any.plugin.watermark", "verify", provVerCfg, provInjJs.outputBundle);
  const provVerWasm = wasmClient.plugin("dan_any.plugin.watermark", "verify", provVerCfg, provInjWasm.outputBundle);
  expect(provVerWasm.report).toEqual(provVerJs.report);
  expect(provVerWasm.outputBundle).toEqual(provVerJs.outputBundle);
  const provVerRep = reportOf(provVerJs, WatermarkVerifyReportSchema);
  expect(provVerRep.validCount).toBe(1);
  expect(provVerRep.provenanceMatchedCount).toBe(1);
  expect(provVerRep.matches[0]!.resourceMatched).toBe(true);
  expect(provVerRep.matches[0]!.sourcePlatforms).toContain("bili");
  expect(provVerRep.matches[0]!.sourceMediaIds).toContain("98765");
  expect(provVerRep.matches[0]!.hasWatermarkProvenance).toBe(true);
  expect(provVerRep.matches[0]!.provenanceConsistent).toBe(true);
});

test("C6: script-convert TO_SIMPLIFIED / TO_TRADITIONAL / customEntries（JS/WASM 逐字节一致）", async () => {
  const { jsClient, wasmClient } = await makeClients();
  const bundle = mkBundle([
    { id: "s1", pos: 1000, text: "動畫視頻" },
    { id: "s2", pos: 2000, text: "动画视频" },
  ]);
  const simpCfg = toBinary(
    ScriptConvertConfigSchema,
    create(ScriptConvertConfigSchema, {
      direction: ScriptConvertDirection.SCRIPT_CONVERT_TO_SIMPLIFIED,
      customEntries: [{ from: "視頻", to: "视频" }],
    }),
  );
  const simpJs = jsClient.plugin("dan_any.plugin.script-convert", "apply", simpCfg, bundle);
  const simpWasm = wasmClient.plugin("dan_any.plugin.script-convert", "apply", simpCfg, bundle);
  expect(simpWasm.outputBundle).toEqual(simpJs.outputBundle);
  expect(simpWasm.report).toEqual(simpJs.report);
  expect(texts(simpJs.outputBundle)).toEqual([
    ["s1", "动画视频"],
    ["s2", "动画视频"],
  ]);
  expect(reportOf(simpJs, ScriptConvertReportSchema).convertedCount).toBe(1);

  const tradCfg = toBinary(
    ScriptConvertConfigSchema,
    create(ScriptConvertConfigSchema, {
      direction: ScriptConvertDirection.SCRIPT_CONVERT_TO_TRADITIONAL,
      customEntries: [
        { from: "内存", to: "記憶體" },
        { from: "鼠标", to: "滑鼠" },
      ],
    }),
  );
  const tradBundle = mkBundle([{ id: "m", pos: 1000, text: "内存鼠标" }]);
  const tradJs = jsClient.plugin("dan_any.plugin.script-convert", "apply", tradCfg, tradBundle);
  const tradWasm = wasmClient.plugin("dan_any.plugin.script-convert", "apply", tradCfg, tradBundle);
  expect(tradWasm.outputBundle).toEqual(tradJs.outputBundle);
  expect(texts(tradJs.outputBundle)).toEqual([["m", "記憶體滑鼠"]]);
});

test("C7: client.runPipeline timeline→script-convert→transform→watermark 的 once_at_end / skip_for_view（JS/WASM 一致）", async () => {
  const { jsClient, wasmClient } = await makeClients();
  const bundle = mkBundle([
    { id: "p1", pos: 1000, text: "動畫", color: 0xffffff },
    { id: "p2", pos: 2000, text: "弹幕", color: 0xffffff },
  ]);
  const timelineCfg = toBinary(
    TimelineConfigSchema,
    create(TimelineConfigSchema, { offsetMs: 500n }),
  );
  const scriptCfg = toBinary(
    ScriptConvertConfigSchema,
    create(ScriptConvertConfigSchema, {
      direction: ScriptConvertDirection.SCRIPT_CONVERT_TO_SIMPLIFIED,
    }),
  );
  const transformCfg = toBinary(
    TransformConfigSchema,
    create(TransformConfigSchema, {
      foldTopBottomToScroll: true,
      colorMode: ColorTransformMode.COLOR_TRANSFORM_RESET,
      resetColorArgb: 0xff00ff00,
    }),
  );
  const watermarkCfg = toBinary(
    WatermarkInjectConfigSchema,
    create(WatermarkInjectConfigSchema, {
      text: "管线水印",
      secret: "pipeline-secret-0123456789",
      resourceKey: "pipeline:1",
      intervalSec: 30,
      firstSec: 1,
      maxWatermarks: 1,
      timestampMs: 1700000000000n,
      nonce: 1,
      randomSeed: 7n,
    }),
  );
  const steps = [
    { pluginId: "dan_any.plugin.timeline", method: "apply", config: timelineCfg },
    { pluginId: "dan_any.plugin.script-convert", method: "apply", config: scriptCfg },
    { pluginId: "dan_any.plugin.transform", method: "apply", config: transformCfg },
    { pluginId: "dan_any.plugin.watermark", method: "inject", config: watermarkCfg },
  ];
  const jsOnce = jsClient.runPipeline(bundle, steps, { digestMode: "once_at_end" });
  const wasmOnce = wasmClient.runPipeline(bundle, steps, { digestMode: "once_at_end" });
  expect(wasmOnce.bundle).toEqual(jsOnce.bundle);
  expect(wasmOnce.stepReports).toEqual(jsOnce.stepReports);
  expect(jsOnce.stepReports.map((r: any) => r.pluginId)).toEqual(steps.map((s) => s.pluginId));
  expect(positions(jsOnce.bundle)).toEqual([
    ["p1", 1500],
    ["p2", 2500],
  ]);

  const jsSkip = jsClient.runPipeline(bundle, steps, { digestMode: "skip_for_view" });
  const wasmSkip = wasmClient.runPipeline(bundle, steps, { digestMode: "skip_for_view" });
  expect(wasmSkip.bundle).toEqual(jsSkip.bundle);
  expect(jsSkip.stepReports.map((r: any) => r.pluginId)).toEqual(jsOnce.stepReports.map((r: any) => r.pluginId));
});

test("C8: generic-ass referenceHeight 自动缩放 + 控制字符/字体名清理（JS/WASM 逐字节一致）", async () => {
  const { jsClient, wasmClient } = await makeClients();
  const bundle = mkBundle([
    { id: "a", pos: 1000, text: "a\u0001b\u0007c\u001Bd\u007Fe\nnext" },
    { id: "b", pos: 2000, text: "\u0000\u0007\u001B\u007F", color: 0xff0000 },
  ]);
  const cfg = toBinary(
    AssOptionsSchema,
    create(AssOptionsSchema, {
      playResX: 1280,
      playResY: 720,
      referenceHeight: 1080,
      baseFontSize: 25,
      outline: 2,
      shadow: 1.5,
      lineGap: 2,
      sideMargin: 4,
      bottomReservePx: 60,
      fontName: " Bad,Font\nName\rX ",
      includeRaw: false,
    }),
  );
  const js = jsClient.export(bundle, "generic-ass", undefined, { config: cfg });
  const wasm = wasmClient.export(bundle, "generic-ass", undefined, { config: cfg });
  expect(wasm).toEqual(js);
  const text = dec.decode(js);
  expect(text).toContain("PlayResX: 1280");
  expect(text).toContain("PlayResY: 720");
  expect(text).toContain("Style: Default,Bad Font Name X,17,");
  expect(text).toContain(",1.333,1,7");
  expect(text).toContain("a b c d e\\Nnext");
  for (const ch of ["\u0000", "\u0001", "\u0007", "\u001B", "\u007F"]) {
    expect(text.includes(ch)).toBe(false);
  }
});

test("C9: 宽松适配器 leshi/xigua/maiduidui/ddplay（JS/WASM 逐字节一致）", async () => {
  const { jsClient, wasmClient } = await makeClients();
  const cases = [
    {
      id: "leshi-json",
      input: JSON.stringify([
        {
          _id: "1234567890123456789",
          txt: "leshi bare",
          start: "12.5",
          position: 1,
          color: "FF0000",
          font: "l",
          uid: 12345,
          addtime: 1700000009,
        },
      ]),
    },
    {
      id: "xigua-json",
      input: JSON.stringify([
        {
          danmaku_id: "xg1",
          text: "xigua bare",
          offset_time: 2500,
          digg_count: "7",
          user_info: { user_id: "u9" },
          text_color: "0xFF0000",
          gradient_colors: ["0xFF0000", "0x0000FF"],
        },
      ]),
    },
    {
      id: "maiduidui-json",
      input: JSON.stringify([
        {
          uuid: "m1",
          content: "mdd color fallback",
          times: 3,
          color: "#FF00AA",
          memberUuid: "u",
          likeNum: 2,
        },
      ]),
    },
    {
      id: "ddplay-json",
      input: JSON.stringify({
        count: 2,
        comments: [
          { cid: 1, p: "1.50,1,biliFF0000,u1", m: "legacy hex prefix" },
          { cid: 2, p: "2.50,6,FF0000,u2", m: "legacy reverse" },
        ],
      }),
    },
  ] as const;
  for (const { id, input } of cases) {
    const js = await jsClient.importBytes(input, id, { seed: 1n });
    const wasm = await wasmClient.importBytes(input, id, { seed: 1n });
    expect(wasm, id).toEqual(js);
    expect(fromBinary(DanmakuBundleSchema, js).records.length, id).toBeGreaterThan(0);
  }
  const leshi = fromBinary(
    DanmakuBundleSchema,
    await jsClient.importBytes(cases[0].input, "leshi-json", { seed: 1n }),
  );
  expect(leshi.records[0]!.data?.time?.positionMs).toBe(12500);
  const dd = fromBinary(
    DanmakuBundleSchema,
    await jsClient.importBytes(cases[3].input, "ddplay-json", { seed: 1n }),
  );
  expect(dd.records[0]!.data?.appearance?.font?.colorArgb! & 0xffffff).toBe(0xff0000);
  expect(dd.records[1]!.data?.appearance?.placement).toBe(Placement.SCROLL_LTR);
});

test("C10: adapters/catalog、lazy 与 runtime helpers（JS/WASM 同形）", async () => {
  const catRows = jsCatalog.adapterCatalog as any[];
  expect(wasmCatalog.adapterCatalog).toEqual(catRows);
  const ddplay = catRows.find((r) => r.adapterId === "dan_any.adapter.ddplay-json")!;
  expect(ddplay.shortFormat).toBe("ddplay.json");
  expect(ddplay.payloadKind).toBe("json");
  expect(ddplay.primaryExtension).toBe(".json");
  expect(ddplay.primaryMime).toBe("application/json");
  expect(jsCatalog.resolveAdapterEntry("ddplay.json")).toBe(ddplay);
  expect(jsCatalog.resolveAdapterEntry("danuni.json")).toBe(
    catRows.find((r) => r.shortFormat === "danuni.v2.json"),
  );
  expect(jsCatalog.pluginCatalog.map((p: any) => p.slug)).toEqual(
    expect.arrayContaining(["timeline", "detaolu", "curation", "script-convert", "watermark"]),
  );
  expect(wasmCatalog.pluginCatalog).toEqual(jsCatalog.pluginCatalog);

  for (const lazy of [jsLazy, wasmLazy]) {
    const adapter = await lazy.loadAdapter("ddplay.json");
    expect(adapter).toBeDefined();
    const plugin = await lazy.loadPlugin("timeline");
    expect(plugin.PLUGIN_ID).toBe("dan_any.plugin.timeline");
    expect(lazy.selectAdapterIdsForFilename("sample.XML.gz")).toContain(
      "dan_any.adapter.bili-xml",
    );
    expect(lazy.selectAdapterIdsForFilename("unknown.bin").length).toBe(catRows.length);
  }

  for (const pkg of [jsPkg, wasmPkg]) {
    const profile = pkg.detectRuntimeProfile();
    expect(["constrained", "balanced", "high"]).toContain(profile.tier);
    expect(["workers", "edge", "browser", "node"]).toContain(profile.runtime);
    expect(["wasm-gc", "wasm-linear", "none"]).toContain(profile.wasmCapability);
    expect(["js", "wasm"]).toContain(pkg.selectRecommendedBackend({ engine: "lite", op: "import" }));
    expect(pkg.selectRecommendedBackend({ preferred: "js" })).toBe("js");
    expect(pkg.selectRecommendedBackend({ preferred: "wasm" })).toBe("wasm");
  }
});

test("D1 + D2: generic-ass SSA/绘图导入与 generic-delimited CSV/TSV 互转（JS/WASM 一致）", async () => {
  const { jsClient, wasmClient } = await makeClients();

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

test("iqiyi-pb 多条记录默认 Embed 导出重导入与 iqiyi.raw 点赞提取（JS/WASM 一致）", async () => {
  const { jsClient, wasmClient } = await makeClients();

  const dd = JSON.stringify({
    comments: [
      { cid: 101, p: "2.50,1,16711680,u1", m: "滚动弹幕" },
      { cid: 102, p: "5.00,5,65280,u2", m: "顶部弹幕" },
      { cid: 103, p: "8.25,4,255,u3", m: "底部弹幕" },
    ],
  });
  const ddBundleJs = await jsClient.importBytes(dd, "ddplay-json");
  const ddBundleWasm = await wasmClient.importBytes(dd, "ddplay-json");
  expect(ddBundleWasm).toEqual(ddBundleJs);

  const pbJs = jsClient.export(ddBundleJs, "iqiyi-pb");
  const pbWasm = wasmClient.export(ddBundleWasm, "iqiyi-pb");
  expect(pbWasm).toEqual(pbJs);

  const detJs = await jsClient.detect(pbJs);
  const detWasm = await wasmClient.detect(pbWasm);
  expect(detJs.candidates[0]?.adapterId).toBe("dan_any.adapter.iqiyi-pb");
  expect(detWasm.candidates[0]?.adapterId).toBe("dan_any.adapter.iqiyi-pb");
  expect(detJs.normalizedSize).toBe(pbJs.length);

  const reJs = await jsClient.importBytes(pbJs, "iqiyi-pb");
  const reWasm = await wasmClient.importBytes(pbWasm, "iqiyi-pb");
  expect(reWasm).toEqual(reJs);
  const reBundle = fromBinary(DanmakuBundleSchema, reJs);
  expect(reBundle.records.length).toBe(3);

  const iqiyiXml = '<danmu><code>A00000</code><data><entry><int>0</int><list><bulletInfo><contentId>1</contentId><content>爱奇艺XML</content><showTime>5</showTime><color>ff0000</color><likeCount>9</likeCount></bulletInfo></list></entry></data></danmu>';
  const xmlBundleJs = await jsClient.importBytes(iqiyiXml, "iqiyi-xml");
  const xmlBundleWasm = await wasmClient.importBytes(iqiyiXml, "iqiyi-xml");
  expect(xmlBundleWasm).toEqual(xmlBundleJs);

  const xmlLikesJs = jsClient.plugin("dan_any.plugin.weight-formula", "extract_like_counts", new Uint8Array(0), xmlBundleJs);
  const xmlLikesWasm = wasmClient.plugin("dan_any.plugin.weight-formula", "extract_like_counts", new Uint8Array(0), xmlBundleWasm);
  expect(xmlLikesWasm.outputBundle).toEqual(xmlLikesJs.outputBundle);
  const xmlReport = reportOf(xmlLikesJs, LikeCountReportSchema);
  expect(xmlReport.matchedCount).toBe(1);
  expect(xmlReport.entries[0]?.likeCount).toBe(9n);
  expect(xmlReport.entries[0]?.sourceKey).toBe("likeCount");

  const nativePb = jsClient.export(xmlBundleJs, "iqiyi-pb");
  const pbBundleJs = await jsClient.importBytes(nativePb, "iqiyi-pb");
  const pbBundleWasm = await wasmClient.importBytes(nativePb, "iqiyi-pb");
  expect(pbBundleWasm).toEqual(pbBundleJs);

  const pbLikesJs = jsClient.plugin("dan_any.plugin.weight-formula", "extract_like_counts", new Uint8Array(0), pbBundleJs);
  const pbLikesWasm = wasmClient.plugin("dan_any.plugin.weight-formula", "extract_like_counts", new Uint8Array(0), pbBundleWasm);
  expect(pbLikesWasm.outputBundle).toEqual(pbLikesJs.outputBundle);
  const pbReport = reportOf(pbLikesJs, LikeCountReportSchema);
  expect(pbReport.matchedCount).toBe(1);
  expect(pbReport.entries[0]?.likeCount).toBe(9n);
});

test("E1: 兼容无 dan_any 字样导出注入 DANANY|1| 独立标记条目 + 新标记直通/裸 lossy 与损坏标记拒收及显式准许（JS/WASM 一致）", async () => {
  const { jsClient, wasmClient } = await makeClients();
  const biliXml =
    '<i><chatid>42</chatid><d p="3.5,1,25,16711680,1700000000,0,u1,9001,5">跨格式弹幕</d></i>';
  const biliBundle = await jsClient.importBytes(biliXml, "bili-xml", { seed: 11n });

  // 1. EXPORT_EMBED_MODE_NONE 跨格式导出：无 "dan_any" 键，自动注入 DANANY|1|...|pure|ddplay-json|bili|<check8>
  const pureCfg = toBinary(
    jsPkg.adapterOptions.AdapterExportOptionsSchema,
    create(jsPkg.adapterOptions.AdapterExportOptionsSchema, {
      embedMode: jsPkg.adapterOptions.ExportEmbedMode.NONE,
    }),
  );
  const pureJs = jsClient.export(biliBundle, "ddplay-json", undefined, { config: pureCfg });
  const pureWasm = wasmClient.export(biliBundle, "ddplay-json", undefined, { config: pureCfg });
  expect(pureWasm).toEqual(pureJs);
  const pureText = dec.decode(pureJs);
  expect(pureText).not.toContain('"dan_any"');
  expect(pureText).toMatch(/DANANY\|1\|[^|]+\|pure\|ddplay-json\|bili\|[0-9a-f]{8}/);

  // 2. 携带合法 DANANY|1| 标记允许直接重导入（无需 allowLossyReimport），自动剥离标记并诚实标注 FIDELITY_PARTIAL
  const reJs = await jsClient.importBytes(pureJs, "ddplay-json", { seed: 12n });
  const reWasm = await wasmClient.importBytes(pureWasm, "ddplay-json", { seed: 12n });
  expect(reWasm).toEqual(reJs);
  const reBundle = fromBinary(DanmakuBundleSchema, reJs);
  expect(reBundle.records.length).toBe(1);
  expect(reBundle.records[0]!.data?.content?.body).toEqual({ case: "text", value: "跨格式弹幕" });
  expect(
    reBundle.originMetas.some((m) => m.extensions.some((e) => e.payloadType === "dan_any.lossy_reimport")),
  ).toBe(true);
  expect(reBundle.originMetas[0]?.defaultFidelity?.semanticFidelity).toBe(3); // FIDELITY_PARTIAL
  expect(reBundle.preservation?.fieldLosses.some((fl) => fl.reason === "lossy_reimport_marked")).toBe(true);

  // 3. 损坏标记默认拒收，传 allowLossyReimport=true 才放行
  const corrupted = enc.encode(pureText.replace(/\|[0-9a-f]{8}"/, '|deadbeef"'));
  await expect(jsClient.importBytes(corrupted, "ddplay-json", { seed: 13n })).rejects.toThrow();
  await expect(wasmClient.importBytes(corrupted, "ddplay-json", { seed: 13n })).rejects.toThrow();
  const allowCfg = toBinary(
    jsPkg.adapterOptions.AdapterImportOptionsSchema,
    create(jsPkg.adapterOptions.AdapterImportOptionsSchema, { allowLossyReimport: true }),
  );
  const corJs = await jsClient.importBytes(corrupted, "ddplay-json", { seed: 13n, config: allowCfg });
  const corWasm = await wasmClient.importBytes(corrupted, "ddplay-json", { seed: 13n, config: allowCfg });
  expect(corWasm).toEqual(corJs);
  expect(fromBinary(DanmakuBundleSchema, corJs).records.length).toBe(1);

  // 4. 裸 dan_any="lossy" 默认拒收，显式 allowLossyReimport=true 放行并标 FIDELITY_PARTIAL
  const lossyCfg = toBinary(
    jsPkg.adapterOptions.AdapterExportOptionsSchema,
    create(jsPkg.adapterOptions.AdapterExportOptionsSchema, {
      embedMode: jsPkg.adapterOptions.ExportEmbedMode.LOSSY,
    }),
  );
  const lossyBytes = jsClient.export(biliBundle, "ddplay-json", undefined, { config: lossyCfg });
  await expect(jsClient.importBytes(lossyBytes, "ddplay-json", { seed: 14n })).rejects.toThrow();
  await expect(wasmClient.importBytes(lossyBytes, "ddplay-json", { seed: 14n })).rejects.toThrow();
  const bareAllowJs = await jsClient.importBytes(lossyBytes, "ddplay-json", { seed: 14n, config: allowCfg });
  const bareAllowWasm = await wasmClient.importBytes(lossyBytes, "ddplay-json", { seed: 14n, config: allowCfg });
  expect(bareAllowWasm).toEqual(bareAllowJs);
  const bareBundle = fromBinary(DanmakuBundleSchema, bareAllowJs);
  expect(bareBundle.records.length).toBe(1);
  expect(bareBundle.originMetas[0]?.defaultFidelity?.semanticFidelity).toBe(3); // FIDELITY_PARTIAL
  expect(bareBundle.preservation?.fieldLosses.some((fl) => fl.reason === "lossy_reimport_allowed")).toBe(true);
});

test("E2: 同平台溯源弹幕合并优先保留信息更全条目并互补缺失字段（mergeBytes dedupe=true & detaolu strict_deduplicate）", async () => {
  const { jsClient, wasmClient } = await makeClients();
  const metaA = create(OriginMetaSchema, { platform: "bili", format: "bili.xml", adapterId: "dan_any.adapter.bili-xml" });
  const metaB = create(OriginMetaSchema, { platform: "bili", format: "bili.pb", adapterId: "dan_any.adapter.bili-pb" });
  const originMsgSchema = DanmakuBundleSchema.fields.find((f) => f.localName === "origins")!.message!;
  const origA = create(originMsgSchema, { id: "orig-a", metaIndex: 0, platformId: "77777" });
  const origB = create(originMsgSchema, { id: "orig-b", metaIndex: 0, platformId: "77777" });

  const batchA = mkBundle(
    [{ id: "rec-a", pos: 3000, text: "互补弹幕", author: "user_real", color: 0xff0000, fontSize: 25 }],
    {
      originMetas: [metaA],
      origins: [origA],
      originLinks: [create(OriginLinkSchema, { recordId: "rec-a", origins: [create(OriginAttachmentSchema, { originId: "orig-a" })] })],
    },
  );
  const batchB = mkBundle(
    [{ id: "rec-b", pos: 3000, text: "互补弹幕", color: 0xff0000, gradientEnd: 0x00ff00 }],
    {
      originMetas: [metaB],
      origins: [origB],
      originLinks: [create(OriginLinkSchema, { recordId: "rec-b", origins: [create(OriginAttachmentSchema, { originId: "orig-b" })] })],
      weightSignals: [
        create(WeightSignalSchema, {
          targetRecordId: "rec-b",
          value: 42,
          algorithmId: "dan_any.signal.like_count.raw",
          algorithmVersion: "1",
        }),
      ],
    },
  );

  // mergeBytes(dedupe=true) 触发跨格式同 (bili, 77777) 互补合并
  const mergedJs = jsClient.mergeBytes([batchA, batchB], { dedupe: true });
  const mergedWasm = wasmClient.mergeBytes([batchA, batchB], { dedupe: true });
  expect(mergedWasm).toEqual(mergedJs);
  const merged = fromBinary(DanmakuBundleSchema, mergedJs);
  expect(merged.records.length).toBe(1);
  const rec = merged.records[0]!;
  expect(rec.data?.author?.id?.id).toBe("user_real");
  expect(rec.data?.appearance?.font?.sizePx).toBe(25);
  expect(rec.data?.appearance?.font?.gradient?.stops.length).toBe(2);
  expect(merged.originLinks[0]?.origins.length).toBe(2);
  expect(merged.weightSignals.some((w) => w.targetRecordId === rec.id && w.value === 42)).toBe(true);

  // detaolu strict_deduplicate 同口径互补合并
  const rawMerged = jsClient.mergeBytes([batchA, batchB], { dedupe: false });
  const sdJs = jsClient.plugin("dan_any.plugin.detaolu", "strict_deduplicate", new Uint8Array(0), rawMerged);
  const sdWasm = wasmClient.plugin("dan_any.plugin.detaolu", "strict_deduplicate", new Uint8Array(0), rawMerged);
  expect(sdWasm.outputBundle).toEqual(sdJs.outputBundle);
  const sdBundle = fromBinary(DanmakuBundleSchema, sdJs.outputBundle);
  expect(sdBundle.records.length).toBe(1);
  expect(sdBundle.records[0]!.data?.author?.id?.id).toBe("user_real");
  expect(sdBundle.records[0]!.data?.appearance?.font?.gradient?.stops.length).toBe(2);
  expect(sdBundle.weightSignals.some((w) => w.targetRecordId === sdBundle.records[0]!.id && w.value === 42)).toBe(true);
});
