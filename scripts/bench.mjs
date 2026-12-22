#!/usr/bin/env node
// 可复现的全量 / 轻量性能与产物体积基准脚本（先构建 npm 包：./scripts/build-npm.sh）。
// 用法：node scripts/bench.mjs  或  vpx scripts/bench.mjs

import { performance } from "node:perf_hooks";
import { readFileSync, existsSync } from "node:fs";
import { gzipSync } from "node:zlib";
import { fileURLToPath } from "node:url";
import { dirname, resolve } from "node:path";

const root = resolve(dirname(fileURLToPath(import.meta.url)), "..");

const jsFull = await import(resolve(root, "bindings/js/dist/index.js"));
const wasmFull = await import(resolve(root, "bindings/wasm/dist/index.js"));
const jsLite = await import(resolve(root, "bindings/js/dist/lite.js"));
const wasmLite = await import(resolve(root, "bindings/wasm/dist/lite.js"));

const biliXmlMod = await import(resolve(root, "bindings/js/dist/exports/adapters/bili/xml/index.js"));
const biliPbMod = await import(resolve(root, "bindings/js/dist/exports/adapters/bili/pb/index.js"));
const ddplayMod = await import(resolve(root, "bindings/js/dist/exports/adapters/ddplay/json/index.js"));
const tencentMod = await import(resolve(root, "bindings/js/dist/exports/adapters/tencent/json/index.js"));
const assMod = await import(resolve(root, "bindings/js/dist/exports/adapters/generic/ass/index.js"));

const enc = new TextEncoder();

function makeSeedRecords(n) {
  const colors = [0xffffff, 0xff2244, 0x00ccff, 0xffe600, 0x66ff66];
  // Unified Placement enum: 1=SCROLL_RTL, 3=TOP, 4=BOTTOM
  const modes = [1, 1, 1, 1, 1, 1, 1, 3, 4, 1];
  const out = new Array(n);
  for (let i = 0; i < n; i++) {
    out[i] = {
      id: String(7000000000000000000n + BigInt(i)),
      positionMs: i * 15,
      placement: modes[i % modes.length],
      colorRgb: colors[i % colors.length],
      gradEndRgb: i % 5 === 0 ? 0x0066ff : -1,
      likeCount: i % 120,
      fontSize: 25,
      opacity: -1,
      sendTime: 1700000000 + i,
      author: `u${10000 + (i % 5000)}`,
      sourceTag: i % 2 === 0 ? "bili" : "tencent",
      flags: i % 5 === 0 ? 1 : 0,
      text: i % 7 === 0 ? "前方高能预警哈哈哈" : `弹幕性能测试文本_${i}_2333`,
    };
  }
  return out;
}

function median(values) {
  const s = [...values].sort((a, b) => a - b);
  const m = s.length >> 1;
  return s.length % 2 === 1 ? s[m] : (s[m - 1] + s[m]) / 2;
}

function measureSync(fn, runs = 5) {
  fn();
  const times = [];
  for (let i = 0; i < runs; i++) {
    const t0 = performance.now();
    fn();
    times.push(performance.now() - t0);
  }
  return median(times);
}

async function measureAsync(fn, runs = 5) {
  await fn();
  const times = [];
  for (let i = 0; i < runs; i++) {
    const t0 = performance.now();
    await fn();
    times.push(performance.now() - t0);
  }
  return median(times);
}

const fmt = (ms) => (ms == null ? "—" : ms.toFixed(1));

// ---------- 1. 构造 10,000 条标准样本 ----------
const N = 10000;
const seed10k = makeSeedRecords(N);
const xml10k = jsLite.exportLiteSync(seed10k, "bili-xml");
const pb10k = jsLite.exportLiteSync(seed10k, "bili-pb");
const ddplay10k = jsLite.exportLiteSync(seed10k, "ddplay-json");
const tencent10k = jsLite.exportLiteSync(seed10k, "tencent-json");
const tencent10kObj = JSON.parse(new TextDecoder().decode(tencent10k));

// ---------- 2. 初始化客户端与冷启动计时 ----------
const jsClient = jsFull.createClient();
jsClient.use([
  biliXmlMod.component,
  biliPbMod.component,
  ddplayMod.component,
  tencentMod.component,
  assMod.component,
]);

const tGcFull0 = performance.now();
const gcClient = await wasmFull.createClient({ target: "wasm-gc" });
const gcFullCold = performance.now() - tGcFull0;

const tLinFull0 = performance.now();
const linClient = await wasmFull.createClient({ target: "wasm" });
const linFullCold = performance.now() - tLinFull0;

const tGcLite0 = performance.now();
await wasmLite.readyLite({ target: "wasm-gc" });
const gcLiteCold = performance.now() - tGcLite0;

const tLinLite0 = performance.now();
await wasmLite.readyLite({ target: "wasm" });
const linLiteCold = performance.now() - tLinLite0;

const fullBundle10k = await gcClient.importBytes(xml10k, "dan_any.adapter.bili-xml");
const liteRecs10k = jsLite.importLiteSync(xml10k, "bili-xml");
const liteColsGc10k = await wasmLite.importLiteColumns(xml10k, "bili-xml", { target: "wasm-gc" });
const liteColsLin10k = await wasmLite.importLiteColumns(xml10k, "bili-xml", { target: "wasm" });

console.log(`Node ${process.version} | 10,000 条样本：`);
console.log(
  `  bili-xml=${(xml10k.byteLength / 1024).toFixed(1)} KiB | bili-pb=${(pb10k.byteLength / 1024).toFixed(1)} KiB | ddplay-json=${(ddplay10k.byteLength / 1024).toFixed(1)} KiB | tencent-json=${(tencent10k.byteLength / 1024).toFixed(1)} KiB | DanmakuBundle=${(fullBundle10k.byteLength / 1024).toFixed(1)} KiB`,
);
console.log(
  `冷启动：full.gc=${gcFullCold.toFixed(1)}ms | full.wasm=${linFullCold.toFixed(1)}ms | lite.gc=${gcLiteCold.toFixed(1)}ms | lite.wasm=${linLiteCold.toFixed(1)}ms\n`,
);

// ---------- 3. Full vs Lite（10,000 条） ----------
const rows = [
  [
    "import (bili-xml)",
    await measureAsync(() => jsClient.importBytes(xml10k, "dan_any.adapter.bili-xml"), 3),
    await measureAsync(() => gcClient.importBytes(xml10k, "dan_any.adapter.bili-xml"), 3),
    measureSync(() => jsLite.importLiteSync(xml10k, "bili-xml")),
    await measureAsync(() => wasmLite.importLiteColumns(xml10k, "bili-xml", { target: "wasm-gc" })),
    await measureAsync(() => wasmLite.importLiteColumns(xml10k, "bili-xml", { target: "wasm" })),
  ],
  [
    "import (bili-pb)",
    await measureAsync(() => jsClient.importBytes(pb10k, "dan_any.adapter.bili-pb"), 3),
    await measureAsync(() => gcClient.importBytes(pb10k, "dan_any.adapter.bili-pb"), 3),
    measureSync(() => jsLite.importLiteSync(pb10k, "bili-pb")),
    await measureAsync(() => wasmLite.importLiteColumns(pb10k, "bili-pb", { target: "wasm-gc" })),
    await measureAsync(() => wasmLite.importLiteColumns(pb10k, "bili-pb", { target: "wasm" })),
  ],
  [
    "import (ddplay-json)",
    await measureAsync(() => jsClient.importBytes(ddplay10k, "dan_any.adapter.ddplay-json"), 3),
    await measureAsync(() => gcClient.importBytes(ddplay10k, "dan_any.adapter.ddplay-json"), 3),
    measureSync(() => jsLite.importLiteSync(ddplay10k, "ddplay-json")),
    await measureAsync(() => wasmLite.importLiteColumns(ddplay10k, "ddplay-json", { target: "wasm-gc" })),
    await measureAsync(() => wasmLite.importLiteColumns(ddplay10k, "ddplay-json", { target: "wasm" })),
  ],
  [
    "import (tencent-json bytes)",
    await measureAsync(() => jsClient.importBytes(tencent10k, "dan_any.adapter.tencent-json"), 3),
    await measureAsync(() => gcClient.importBytes(tencent10k, "dan_any.adapter.tencent-json"), 3),
    measureSync(() => jsLite.importLiteSync(tencent10k, "tencent-json")),
    await measureAsync(() => wasmLite.importLiteColumns(tencent10k, "tencent-json", { target: "wasm-gc" })),
    await measureAsync(() => wasmLite.importLiteColumns(tencent10k, "tencent-json", { target: "wasm" })),
  ],
  [
    "importLiteObject (tencent-json)",
    null,
    null,
    measureSync(() => jsLite.importLiteObjectSync(tencent10kObj, "tencent-json")),
    null,
    null,
  ],
  [
    "export (bili-xml)",
    measureSync(() => jsClient.export(fullBundle10k, "dan_any.adapter.bili-xml"), 3),
    measureSync(() => gcClient.export(fullBundle10k, "dan_any.adapter.bili-xml"), 3),
    measureSync(() => jsLite.exportLiteSync(liteRecs10k, "bili-xml")),
    await measureAsync(() => wasmLite.exportLite(liteColsGc10k, "bili-xml", { target: "wasm-gc" })),
    await measureAsync(() => wasmLite.exportLite(liteColsLin10k, "bili-xml", { target: "wasm" })),
  ],
  [
    "export (ddplay-json)",
    measureSync(() => jsClient.export(fullBundle10k, "dan_any.adapter.ddplay-json"), 3),
    measureSync(() => gcClient.export(fullBundle10k, "dan_any.adapter.ddplay-json"), 3),
    measureSync(() => jsLite.exportLiteSync(liteRecs10k, "ddplay-json")),
    await measureAsync(() => wasmLite.exportLite(liteColsGc10k, "ddplay-json", { target: "wasm-gc" })),
    await measureAsync(() => wasmLite.exportLite(liteColsLin10k, "ddplay-json", { target: "wasm" })),
  ],
  [
    "export (generic-ass)",
    measureSync(() => jsClient.export(fullBundle10k, "dan_any.adapter.generic-ass"), 3),
    measureSync(() => gcClient.export(fullBundle10k, "dan_any.adapter.generic-ass"), 3),
    measureSync(() => jsLite.exportLiteSync(liteRecs10k, "generic-ass"), 3),
    await measureAsync(() => wasmLite.exportLite(liteColsGc10k, "generic-ass", { target: "wasm-gc" }), 3),
    await measureAsync(() => wasmLite.exportLite(liteColsLin10k, "generic-ass", { target: "wasm" }), 3),
  ],
  [
    "transcode (tencent → bili-xml)",
    await measureAsync(() => jsClient.convert(tencent10k, { from: "tencent-json", to: "bili-xml" }), 3),
    await measureAsync(() => gcClient.convert(tencent10k, { from: "tencent-json", to: "bili-xml" }), 3),
    measureSync(() => jsLite.transcodeLiteSync(tencent10k, "tencent-json", "bili-xml")),
    await measureAsync(() => wasmLite.transcodeLite(tencent10k, "tencent-json", "bili-xml", { target: "wasm-gc" })),
    await measureAsync(() => wasmLite.transcodeLite(tencent10k, "tencent-json", "bili-xml", { target: "wasm" })),
  ],
  [
    "processLite (regex+bucket+transform)",
    null,
    null,
    measureSync(() =>
      jsLite.processLiteSync(liteRecs10k, {
        offsetMs: 500,
        blockedWords: "垃圾,/测试.*999$/",
        groupBucketMs: 60000,
        appendCountSuffix: true,
        foldTopBottom: true,
        colorMode: "palette",
        gradientSkin: "bilibili",
        gradientChance: 0.25,
        randomSeed: 42,
      }),
    ),
    await measureAsync(() =>
      wasmLite.processLiteColumns(liteColsGc10k, {
        offsetMs: 500,
        blockedWords: "垃圾,/测试.*999$/",
        groupBucketMs: 60000,
        appendCountSuffix: true,
        foldTopBottom: true,
        colorMode: "palette",
        gradientSkin: "bilibili",
        gradientChance: 0.25,
        randomSeed: 42,
        target: "wasm-gc",
      }),
    ),
    await measureAsync(() =>
      wasmLite.processLiteColumns(liteColsLin10k, {
        offsetMs: 500,
        blockedWords: "垃圾,/测试.*999$/",
        groupBucketMs: 60000,
        appendCountSuffix: true,
        foldTopBottom: true,
        colorMode: "palette",
        gradientSkin: "bilibili",
        gradientChance: 0.25,
        randomSeed: 42,
        target: "wasm",
      }),
    ),
  ],
];

console.log("| 操作（10,000 条） | Full JS | Full WASM-GC | Lite JS | Lite WASM-GC | Lite WASM 线性 |");
console.log("|---|---:|---:|---:|---:|---:|");
for (const [label, fj, fg, lj, lg, ll] of rows) {
  console.log(`| ${label} | ${fmt(fj)} | ${fmt(fg)} | ${fmt(lj)} | ${fmt(lg)} | ${fmt(ll)} |`);
}

// ---------- 4. 23,290 条真实规模腾讯实时路径 ----------
const seed23k = makeSeedRecords(23290);
const tencent23k = jsLite.exportLiteSync(seed23k, "tencent-json");
const tencent23kObj = JSON.parse(new TextDecoder().decode(tencent23k));
const recs23k = jsLite.importLiteObjectSync(tencent23kObj, "tencent-json");
let ttfb23k = 0;
const chunked23k = await measureAsync(async () => {
  const t0 = performance.now();
  let first = -1;
  await jsLite.importLiteChunked(tencent23kObj, "tencent-json", {
    chunkSize: 1000,
    onChunk() {
      if (first < 0) first = performance.now() - t0;
    },
  });
  ttfb23k = first;
});

console.log("\n=== 23,290 条腾讯 JSON 实时端到端（ms，中位数）===");
console.log("  Lite JS importLiteObject         :", fmt(measureSync(() => jsLite.importLiteObjectSync(tencent23kObj, "tencent-json"))), "ms");
console.log("  Lite JS importLiteChunked (1000) :", fmt(chunked23k), "ms  (TTFB:", ttfb23k.toFixed(2), "ms)");
console.log("  Lite JS exportLite (bili-xml)    :", fmt(measureSync(() => jsLite.exportLiteSync(recs23k, "bili-xml"))), "ms");
console.log("  Lite WASM-GC transcode (→ XML)   :", fmt(await measureAsync(() => wasmLite.transcodeLite(tencent23k, "tencent-json", "bili-xml", { target: "wasm-gc" }))), "ms");
console.log("  Lite WASM linear transcode (→XML):", fmt(await measureAsync(() => wasmLite.transcodeLite(tencent23k, "tencent-json", "bili-xml", { target: "wasm" }))), "ms");

// ---------- 5. 产物体积（原始 / Gzip level 9） ----------
const files = [
  ["JS Full 核心 (bindings/js/dist/index.js)", "bindings/js/dist/index.js"],
  ["JS Lite 全量 (bindings/js/dist/lite.js)", "bindings/js/dist/lite.js"],
  ["WASM-GC Full (dan-any-full.gc.wasm)", "bindings/wasm/moonbit-dist/full/dan-any-full.gc.wasm"],
  ["WASM 线性 Full (dan-any-full.wasm)", "bindings/wasm/moonbit-dist/full/dan-any-full.wasm"],
  ["WASM-GC Lite (dan-any-lite.gc.wasm)", "bindings/wasm/moonbit-dist/lite/dan-any-lite.gc.wasm"],
  ["WASM 线性 Lite (dan-any-lite.wasm)", "bindings/wasm/moonbit-dist/lite/dan-any-lite.wasm"],
];
console.log("\n=== 产物体积（KiB，Gzip level 9）===");
for (const [label, rel] of files) {
  const p = resolve(root, rel);
  if (!existsSync(p)) continue;
  const buf = readFileSync(p);
  const gz = gzipSync(buf, { level: 9 });
  console.log(`  ${label.padEnd(48)} ${(buf.byteLength / 1024).toFixed(1).padStart(7)} KiB raw | ${(gz.byteLength / 1024).toFixed(1).padStart(6)} KiB gzip`);
}

// Keep unused vars referenced cleanly
void linClient;
void enc;
