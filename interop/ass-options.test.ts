// ASS 导出配置：JS (@dan-uni/dan-any) 与 WASM (@ani-uni/dan-any) 同形且产物逐字节一致。
import { test, expect } from "vite-plus/test";
import { create, toBinary } from "@bufbuild/protobuf";

const jsPkg = await import("../bindings/js/dist/index.js");
const wasmPkg = await import("../bindings/wasm/dist/index.js");
const jsDdplay = await import("../bindings/js/dist/exports/adapters/ddplay/json/index.js");
const jsBili = await import("../bindings/js/dist/exports/adapters/bili/xml/index.js");
const jsAss = await import("../bindings/js/dist/exports/adapters/generic/ass/index.js");
const wasmAss = await import("../bindings/wasm/dist/exports/adapters/generic/ass/index.js");

const DDPLAY_JSON = JSON.stringify({
  count: 3,
  comments: [
    { cid: 1, p: "1.00,1,16777215,u1", m: "scroll one" },
    { cid: 2, p: "1.00,5,16711680,u2", m: "top two" },
    { cid: 3, p: "1.00,4,65280,u3", m: "bottom three" },
  ],
});

const BILI_XML_SIZES =
  '<i><chatid>42</chatid>' +
  '<d p="1.0,1,25,16777215,1516810212,0,a1,1,10">size25</d>' +
  '<d p="2.0,5,36,16711680,1516810212,0,a2,2,10">size36</d></i>';

const dec = new TextDecoder();

function makeJsClient() {
  const client = jsPkg.createClient();
  client.use([jsDdplay.component, jsBili.component, jsAss.component]);
  return client;
}

test("主包与子路径均导出 AssOptionsSchema / AssFontSizeMode 且 JS/WASM 同形", async () => {
  await wasmAss.ready;
  expect(jsPkg.ass.AssOptionsSchema).toBeDefined();
  expect(wasmPkg.ass.AssOptionsSchema).toBeDefined();
  expect(jsAss.AssOptionsSchema).toBeDefined();
  expect(wasmAss.AssOptionsSchema).toBeDefined();
  expect(jsAss.AssFontSizeMode.OVERRIDE).toBe(wasmAss.AssFontSizeMode.OVERRIDE);
  expect(jsAss.AssFontSizeMode.SCALE).toBe(wasmAss.AssFontSizeMode.SCALE);
  expect(typeof jsAss.encodeAssOptions).toBe("function");
  expect(typeof wasmAss.encodeAssOptions).toBe("function");
});

test("ddplay-json → ASS 全套配置：client.export / job / convert / exportBytes 在 JS 与 WASM 逐字节一致", async () => {
  await wasmAss.ready;
  const jsClient = makeJsClient();
  const wasmClient = await wasmPkg.createClient();

  const optionsInit = {
    playResX: 1280,
    playResY: 720,
    fontName: "Microsoft YaHei",
    baseFontSize: 40,
    fontSizeMode: jsAss.AssFontSizeMode.OVERRIDE,
    bold: true,
    overrideBold: true,
    outline: 1.333,
    shadow: 0.5,
    opacity: 0,
    overrideOpacity: true,
    bottomReservePx: 432,
    scrollTimeMs: 10000,
    fixTimeMs: 5000,
    lineGap: 2,
    sideMargin: 4,
    includeRaw: false,
    maxDelayMs: 0,
    dropOverflow: true,
  };
  const configBytes = toBinary(
    jsPkg.ass.AssOptionsSchema,
    create(jsPkg.ass.AssOptionsSchema, optionsInit),
  );

  const bundleBytesJs = await jsClient.importBytes(DDPLAY_JSON, "ddplay-json");
  const bundleBytesWasm = await wasmClient.importBytes(DDPLAY_JSON, "ddplay-json");
  expect(bundleBytesWasm).toEqual(bundleBytesJs);

  // 1. client.export（无进度）
  const outJs = jsClient.export(bundleBytesJs, "generic-ass", undefined, { config: configBytes });
  const outWasm = wasmClient.export(bundleBytesWasm, "generic-ass", undefined, { config: configBytes });
  expect(outWasm).toEqual(outJs);

  // 2. client.export（带 onProgress 走分片 job）
  let jsProgressCalls = 0;
  let wasmProgressCalls = 0;
  const outJsJob = jsClient.export(bundleBytesJs, "generic-ass", undefined, {
    config: configBytes,
    progressStepUnits: 1,
    onProgress: () => { jsProgressCalls += 1; },
  });
  const outWasmJob = wasmClient.export(bundleBytesWasm, "generic-ass", undefined, {
    config: configBytes,
    progressStepUnits: 1,
    onProgress: () => { wasmProgressCalls += 1; },
  });
  expect(jsProgressCalls).toBeGreaterThan(0);
  expect(wasmProgressCalls).toBeGreaterThan(0);
  expect(outJsJob).toEqual(outJs);
  expect(outWasmJob).toEqual(outJs);

  // 3. client.convert（透传 exportConfig）
  const convJs = await jsClient.convert(DDPLAY_JSON, {
    from: "ddplay-json",
    to: "generic-ass",
    exportConfig: configBytes,
  });
  const convWasm = await wasmClient.convert(DDPLAY_JSON, {
    from: "ddplay-json",
    to: "generic-ass",
    exportConfig: configBytes,
  });
  expect(convJs.bytes).toEqual(outJs);
  expect(convWasm.bytes).toEqual(outJs);

  // 4. 子路径 exportBytes（支持 Uint8Array 与 AssOptionsInit 对象）
  expect(jsAss.exportBytes(bundleBytesJs, configBytes)).toEqual(outJs);
  expect(jsAss.exportBytes(bundleBytesJs, optionsInit)).toEqual(outJs);
  expect(wasmAss.exportBytes(bundleBytesWasm, configBytes)).toEqual(outJs);
  expect(wasmAss.exportBytes(bundleBytesWasm, optionsInit)).toEqual(outJs);

  // 验证 ASS 内容关键字段
  const text = dec.decode(outJs);
  expect(text).toContain("PlayResX: 1280");
  expect(text).toContain("PlayResY: 720");
  expect(text).toContain(
    "Style: Default,Microsoft YaHei,40,&HFFFFFFFF,&HFFFFFFFF,&HFF000000,&HFF000000,1,0,0,0,100,100,0,0,1,1.333,0.5,7,0,0,0,0",
  );
  expect(text).toContain("\\fs40}scroll one");
  expect(text).toContain("\\fs40}top two");
  expect(text).not.toContain("DanAnyV3");
  expect(text).not.toContain("RawPb");
});

test("bili-xml 字号模式 FALLBACK / OVERRIDE / SCALE 在 JS 与 WASM 一致", async () => {
  await wasmAss.ready;
  const jsClient = makeJsClient();
  const wasmClient = await wasmPkg.createClient();
  const bundle = await jsClient.importBytes(BILI_XML_SIZES, "bili-xml");

  for (const [mode, expected25, expected36] of [
    [jsAss.AssFontSizeMode.FALLBACK, "\\fs25}size25", "\\fs36}size36"],
    [jsAss.AssFontSizeMode.OVERRIDE, "\\fs50}size25", "\\fs50}size36"],
    [jsAss.AssFontSizeMode.SCALE, "\\fs50}size25", "\\fs72}size36"],
  ] as const) {
    const config = jsAss.encodeAssOptions({
      baseFontSize: 50,
      fontSizeMode: mode,
      includeRaw: false,
    });
    const outJs = jsClient.export(bundle, "generic-ass", undefined, { config });
    const outWasm = wasmClient.export(bundle, "generic-ass", undefined, { config });
    expect(outWasm).toEqual(outJs);
    const text = dec.decode(outJs);
    expect(text).toContain(expected25);
    expect(text).toContain(expected36);
  }
});

test("共享 client 交替使用不同 AssOptions 互不串扰（按次传参并发安全）", async () => {
  await wasmAss.ready;
  const jsClient = makeJsClient();
  const wasmClient = await wasmPkg.createClient();
  const bundle = await jsClient.importBytes(DDPLAY_JSON, "ddplay-json");

  const cfg720 = jsAss.encodeAssOptions({
    playResX: 1280,
    playResY: 720,
    baseFontSize: 28,
    fontSizeMode: jsAss.AssFontSizeMode.OVERRIDE,
    opacity: 60,
    includeRaw: false,
  });
  const cfg4k = jsAss.encodeAssOptions({
    playResX: 3840,
    playResY: 2160,
    baseFontSize: 80,
    fontSizeMode: jsAss.AssFontSizeMode.OVERRIDE,
    opacity: 100,
    includeRaw: false,
  });

  const a1Js = jsClient.export(bundle, "generic-ass", undefined, { config: cfg720 });
  const b1Js = jsClient.export(bundle, "generic-ass", undefined, { config: cfg4k });
  const a2Js = jsClient.export(bundle, "generic-ass", undefined, { config: cfg720 });
  const defJs = jsClient.export(bundle, "generic-ass");

  const a1Wasm = wasmClient.export(bundle, "generic-ass", undefined, { config: cfg720 });
  const b1Wasm = wasmClient.export(bundle, "generic-ass", undefined, { config: cfg4k });
  const a2Wasm = wasmClient.export(bundle, "generic-ass", undefined, { config: cfg720 });
  const defWasm = wasmClient.export(bundle, "generic-ass");

  expect(a1Js).toEqual(a2Js);
  expect(a1Wasm).toEqual(a1Js);
  expect(b1Wasm).toEqual(b1Js);
  expect(a2Wasm).toEqual(a2Js);
  expect(defWasm).toEqual(defJs);
  expect(dec.decode(a1Js)).toContain("PlayResX: 1280");
  expect(dec.decode(b1Js)).toContain("PlayResX: 3840");
  expect(dec.decode(defJs)).toContain("PlayResX: 1920");
  expect(dec.decode(defJs)).toContain("DanAnyV3");
});

test("scrollArea 限制滚动区域同时保持底部弹幕贴底（JS/WASM 逐字节一致）", async () => {
  await wasmAss.ready;
  const jsClient = makeJsClient();
  const wasmClient = await wasmPkg.createClient();
  const comments = Array.from({ length: 12 }, (_, i) => ({
    cid: i + 1,
    p: "1.00,1,16777215,u",
    m: `scroll-${i}`,
  }));
  comments.push({ cid: 100, p: "1.00,5,16711680,u", m: "top-fixed" });
  comments.push({ cid: 101, p: "1.00,4,65280,u", m: "bottom-fixed" });
  const input = JSON.stringify({ count: comments.length, comments });
  const bundleJs = await jsClient.importBytes(input, "ddplay-json");
  const bundleWasm = await wasmClient.importBytes(input, "ddplay-json");
  const config = jsAss.encodeAssOptions({
    playResX: 1920,
    playResY: 1080,
    baseFontSize: 40,
    fontSizeMode: jsAss.AssFontSizeMode.OVERRIDE,
    outline: 2,
    lineGap: 2,
    bottomReservePx: 60,
    scrollArea: 0.4,
    maxDelayMs: 0,
    dropOverflow: true,
    includeRaw: false,
  });
  const outJs = jsClient.export(bundleJs, "generic-ass", undefined, { config });
  const outWasm = wasmClient.export(bundleWasm, "generic-ass", undefined, { config });
  expect(outWasm).toEqual(outJs);
  const text = dec.decode(outJs);
  expect(text).toContain("\\an8\\pos(960,2)");
  expect(text).toContain("\\an2\\pos(960,1020)");
  const scrollYs = [...text.matchAll(/\\move\([^,]+,(\d+),/g)].map((m) => Number(m[1]));
  expect(scrollYs.length).toBeGreaterThan(0);
  expect(scrollYs.length).toBeLessThan(12);
  expect(scrollYs.every((y) => y >= 2 && y + 44 <= 432)).toBe(true);
});

test("topArea 与 bottomIgnoreReserve 限制顶部比例并允许底部贴画布底（JS/WASM 逐字节一致）", async () => {
  await wasmAss.ready;
  const jsClient = makeJsClient();
  const wasmClient = await wasmPkg.createClient();
  const comments = Array.from({ length: 20 }, (_, i) => ({
    cid: i + 1,
    p: "1.00,5,16711680,u",
    m: `top-${i}`,
  }));
  comments.push({ cid: 100, p: "1.00,4,65280,u", m: "bottom-fixed" });
  const input = JSON.stringify({ count: comments.length, comments });
  const bundleJs = await jsClient.importBytes(input, "ddplay-json");
  const bundleWasm = await wasmClient.importBytes(input, "ddplay-json");
  const config = jsAss.encodeAssOptions({
    playResX: 1920,
    playResY: 1080,
    baseFontSize: 40,
    fontSizeMode: jsAss.AssFontSizeMode.OVERRIDE,
    outline: 2,
    lineGap: 2,
    bottomReservePx: 60,
    scrollArea: 0.4,
    topArea: 0.6,
    bottomIgnoreReserve: true,
    maxDelayMs: 0,
    dropOverflow: true,
    includeRaw: false,
  });
  const outJs = jsClient.export(bundleJs, "generic-ass", undefined, { config });
  const outWasm = wasmClient.export(bundleWasm, "generic-ass", undefined, { config });
  expect(outWasm).toEqual(outJs);
  const text = dec.decode(outJs);
  expect(text).toContain("\\an2\\pos(960,1080)");
  const topYs = [...text.matchAll(/\\an8\\pos\(960,(\d+)\)/g)].map((m) => Number(m[1]));
  expect(topYs.length).toBeGreaterThan(0);
  expect(topYs.length).toBeLessThan(20);
  expect(topYs.every((y) => y + 44 <= 648)).toBe(true);
});
