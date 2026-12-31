// Full vs Lite parity across ALL 38 adapters + ALL 35 exportable formats + detectLite + importLiteChunked.
import { test, expect, beforeAll } from "vite-plus/test";
import { readFile } from "node:fs/promises";
import { create, fromBinary, toBinary } from "@bufbuild/protobuf";
import { DatabaseSync } from "node:sqlite";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { unlinkSync, readFileSync } from "node:fs";
import {
  DanmakuBundleSchema,
  type DanmakuBundle,
} from "./gen/dan_any/v3/bundle_pb.js";
import { PluginStatus } from "./gen/dan_any/v3/plugin_pb.js";
import { AssOptionsSchema } from "./gen/dan_any/v3/ass_pb.js";
import { LikeCountReportSchema } from "./gen/dan_any/v3/weight_formula_pb.js";
import {
  DmSegMobileReplySchema,
  DmWebViewReplySchema,
} from "./gen/compat/bilibili/dm/v1/dm_pb.js";
import * as jsLite from "../bindings/js/dist/exports/lite/all/index.js";
import * as wasmLite from "../bindings/wasm/dist/exports/lite/all/index.js";
import { createLiteClient as createJsLiteCore } from "../bindings/js/dist/lite.js";
import * as jsLiteTencent from "../bindings/js/dist/exports/lite/adapters/tencent/json/index.js";
import * as jsLiteDdplay from "../bindings/js/dist/exports/lite/adapters/ddplay/json/index.js";
import * as jsLiteNativeDowngrade from "../bindings/js/dist/exports/lite/plugins/native-downgrade/index.js";
import * as wasmLiteNativeDowngrade from "../bindings/wasm/dist/exports/lite/plugins/native-downgrade/index.js";
import * as jsLiteDetaolu from "../bindings/js/dist/exports/lite/plugins/detaolu/index.js";
import * as jsLiteTransform from "../bindings/js/dist/exports/lite/plugins/transform/index.js";
import * as jsLiteScriptConvert from "../bindings/js/dist/exports/lite/plugins/script-convert/index.js";
import * as jsLiteCuration from "../bindings/js/dist/exports/lite/plugins/curation/index.js";
import * as jsLiteWatermark from "../bindings/js/dist/exports/lite/plugins/watermark/index.js";
import * as wasmLiteWatermark from "../bindings/wasm/dist/exports/lite/plugins/watermark/index.js";
import * as wasmLiteTencent from "../bindings/wasm/dist/exports/lite/adapters/tencent/json/index.js";
import {
  decodeLiteSoa,
  encodeLiteExportOptions,
  encodeLiteSoa,
  LITE_FLAG_FROM_LIVE,
  LITE_FLAG_BILI_NATIVE_MASK,
  LITE_FLAG_BILI_NATIVE_MODE7,
  LITE_FLAG_BILI_NATIVE_MODE8,
  LITE_FLAG_BILI_NATIVE_MODE9,
  LITE_FLAG_DOWNGRADED,
  LITE_FLAG_HAS_GRADIENT,
  LITE_PLACEMENT_BOTTOM,
  LITE_PLACEMENT_SCROLL_LTR,
  LITE_PLACEMENT_SCROLL_RTL,
  LITE_PLACEMENT_TOP,
  type LiteRecord,
} from "../bindings/npm-shared/src/lite.js";
import * as wasmFull from "../bindings/wasm/dist/index.js";

const enc = new TextEncoder();
const HAIR = "\u200A";

interface ManifestAdapter {
  npmPath: string;
  id: string;
  canExport: boolean;
}

const manifest: { adapters: ManifestAdapter[] } = JSON.parse(
  await readFile(new URL("../scripts/packages-manifest.json", import.meta.url), "utf8"),
);

let fullClient: Awaited<ReturnType<typeof wasmFull.createClient>>;

beforeAll(async () => {
  fullClient = await wasmFull.createClient();
  await wasmLite.readyLite({ target: "wasm-gc" });
  await wasmLite.readyLite({ target: "wasm" });
});

function placementEnumToLiteMode(p: number | undefined): number {
  // 统一 Placement 与 Lite placement 同值：0(UNSPECIFIED) 在 Lite 侧归一为滚动 1。
  return p && p !== 0 ? p : 1;
}

function extractFullProjection(bundleBytes: Uint8Array): {
  count: number;
  items: {
    positionMs: number;
    placement: number;
    colorRgb: number;
    gradEndRgb: number;
    fontSize: number;
    opacity: number;
    sendTime: number;
    author: string;
    text: string;
    likeCount: number;
    nativeLikeCount: number;
  }[];
} {
  // Run weight-formula extract_like_counts on the full bundle to compare like counts
  const res = fullClient.plugin(
    "dan_any.plugin.weight-formula",
    "extract_like_counts",
    new Uint8Array(0),
    bundleBytes,
  );
  expect(res.status, res.error).toBe(PluginStatus.OK);
  const report = fromBinary(LikeCountReportSchema, res.report);
  const likeMap = new Map(report.entries.map((e) => [e.recordId, Number(e.likeCount)]));
  const bundle: DanmakuBundle = fromBinary(DanmakuBundleSchema, bundleBytes);
  // These carriers preserve the native count outside the default weight profile.
  const nativeCounts = new Map<string, number>();
  const origins = new Map(bundle.origins.map((o) => [o.id, o]));
  const decoder = new TextDecoder();
  for (const link of bundle.originLinks) {
    for (const ref of link.origins) {
      for (const ext of origins.get(ref.originId)?.extensions ?? []) {
        let count: number | undefined;
        if (ext.payloadType === "bili.up" || ext.payloadType === "bstar.elem") {
          count = JSON.parse(decoder.decode(ext.data)).like_count;
        } else if (ext.payloadType === "xigua.raw") {
          const digg = /(?:^|;)5:0:(\d+);/.exec(decoder.decode(ext.data));
          if (digg) count = Number(digg[1]);
        }
        if (count != null) {
          expect(Number.isSafeInteger(Number(count))).toBe(true);
          nativeCounts.set(link.recordId, Number(count));
        }
      }
    }
  }
  const items = bundle.records.map((r) => {
    const d = r.data!;
    const pos = d.time?.positionMs ?? 0;
    const pl = placementEnumToLiteMode(d.appearance?.placement);
    const font = d.appearance?.font;
    const colorRgb = font?.colorArgb != null ? font.colorArgb & 0xffffff : 0xffffff;
    let gradEndRgb = -1;
    const stops = font?.gradient?.stops ?? [];
    if (stops.length >= 2) {
      const c0 = stops[0]!.colorArgb & 0xffffff;
      const cLast = stops[stops.length - 1]!.colorArgb & 0xffffff;
      if (c0 !== cLast) gradEndRgb = cLast;
    }
    const fontSize = font?.sizePx && font.sizePx > 0 ? font.sizePx : 25;
    const sendTime = d.sendTime ? Number(d.sendTime.seconds) : 0;
    const authorRaw = d.author?.id?.id ?? "";
    const author = authorRaw === "anonymous" ? "" : authorRaw;
    let text = "";
    if (d.content?.body.case === "text") {
      text = d.content.body.value;
    } else if (d.content?.body.case === "native") {
      text = new TextDecoder().decode(d.content.body.value);
    } else if (d.content?.body.case === "richText") {
      text = d.content.body.value.blocks
        .map((blk) => (blk.block.case === "text" ? blk.block.value : ""))
        .join("");
    }
    const likeCount = likeMap.has(r.id) ? likeMap.get(r.id)! : -1;
    return {
      positionMs: pos,
      placement: pl,
      colorRgb,
      gradEndRgb,
      fontSize,
      opacity: font?.opacity ?? -1,
      sendTime,
      author,
      text,
      likeCount,
      nativeLikeCount: nativeCounts.get(r.id) ?? -1,
    };
  });
  return { count: items.length, items };
}

function makeAnimekoSqliteFixture(): Uint8Array {
  const tmpPath = join(tmpdir(), `dan-any-lite-test-${process.pid}-${Date.now()}.db`);
  try {
    const db = new DatabaseSync(tmpPath);
    db.exec(`
      CREATE TABLE danmaku (
        id TEXT PRIMARY KEY NOT NULL,
        subjectId INTEGER NOT NULL,
        episodeId INTEGER NOT NULL,
        serviceId TEXT NOT NULL,
        presentationServiceId TEXT NOT NULL,
        senderId TEXT NOT NULL,
        content_playTimeMillis INTEGER NOT NULL,
        content_color INTEGER NOT NULL,
        content_text TEXT NOT NULL,
        content_location TEXT NOT NULL
      );
      INSERT INTO danmaku VALUES ('ak1', 100, 200, 'animeko', 'Bilibili', 'u_ak', 3500, 16711680, 'hello sqlite', 'TOP');
      INSERT INTO danmaku VALUES ('ak2', 100, 200, 'animeko', 'Animeko', '', 6200, 16777215, 'scroll sqlite', 'NORMAL');
    `);
    db.close();
    return new Uint8Array(readFileSync(tmpPath));
  } finally {
    try {
      unlinkSync(tmpPath);
    } catch {
      // ignore
    }
  }
}

function buildSeedRecords(): jsLite.LiteRecord[] {
  return [
    {
      id: "1001",
      positionMs: 1500,
      placement: 1,
      colorRgb: 0xff2244,
      gradEndRgb: 0x00ccff,
      likeCount: 17,
      fontSize: 25,
      opacity: -1,
      sendTime: 1700000000,
      author: "user42",
      text: "hello danmaku",
      sourceTag: "bili",
      flags: 8, // LITE_FLAG_FROM_LIVE
    },
    {
      id: "1002",
      positionMs: 4200,
      placement: 3,
      colorRgb: 0x00ff00,
      gradEndRgb: -1,
      likeCount: 3,
      fontSize: 25,
      opacity: -1,
      sendTime: 1700000100,
      author: "user99",
      text: "top comment",
      sourceTag: "bili",
      flags: 0,
    },
  ];
}

function buildFixtureForAdapter(adapterId: string): { bytes: Uint8Array; isJson: boolean } {
  const seed = buildSeedRecords();
  // Read-only adapters (3)
  if (adapterId === "dan_any.adapter.animeko-sqlite") {
    return { bytes: makeAnimekoSqliteFixture(), isJson: false };
  }
  if (adapterId === "dan_any.adapter.bili-json-up") {
    return {
      bytes: enc.encode(
        JSON.stringify({
          code: 0,
          message: "0",
          data: {
            result: [
              {
                id: 888,
                id_str: "888",
                progress: 2500,
                mode: 5,
                fontsize: 25,
                color: "ff0000",
                mid: 12345,
                msg: "up danmaku",
                ctime: 1700000000,
                pool: 0,
                attrs: "",
                like_count: 9,
              },
            ],
          },
        }),
      ),
      isJson: true,
    };
  }
  if (adapterId === "dan_any.adapter.bili-pb-command") {
    const bytes = toBinary(
      DmWebViewReplySchema,
      create(DmWebViewReplySchema, {
        commandDms: [
          {
            id: 5001n,
            idStr: "5001",
            mid: 777n,
            command: "#UP#",
            content: "cmd text",
            progress: 3200,
            ctime: "2023-11-15 06:13:20",
          },
        ],
      }),
    );
    return { bytes, isJson: false };
  }
  // For bili-pb, build via official protobuf schema to verify PB parity independently
  if (adapterId === "dan_any.adapter.bili-pb" || adapterId === "dan_any.adapter.bili-pb-bstar") {
    const bytes = toBinary(
      DmSegMobileReplySchema,
      create(DmSegMobileReplySchema, {
        elems: [
          {
            id: 2001n,
            idStr: "2001",
            progress: 1800,
            mode: 1,
            fontsize: 25,
            color: 0xff1122,
            midHash: "mhash1",
            content: "pb scroll",
            ctime: 1700000000n,
            likeCount: 12n,
          },
          {
            id: 2002n,
            idStr: "2002",
            progress: 5100,
            mode: 4,
            fontsize: 25,
            color: 0xffffff,
            midHash: "mhash2",
            content: "pb bottom",
            ctime: 1700000050n,
            likeCount: 0n,
          },
        ],
      }),
    );
    return { bytes, isJson: false };
  }
  // All other 33 exportable formats: synthesize valid native carrier bytes via exportLite
  const bytes = jsLite.exportLiteSync(seed, adapterId);
  const isJson =
    adapterId.endsWith("-json") &&
    adapterId !== "dan_any.adapter.generic-ass" &&
    adapterId !== "dan_any.adapter.generic-delimited";
  return { bytes, isJson };
}

test("manifest 覆盖全仓全部 38 个适配器与 35 个可导出格式", () => {
  expect(manifest.adapters.length).toBe(38);
  const exportables = manifest.adapters.filter((a) => a.canExport);
  expect(exportables.length).toBe(35);
});

for (const entry of manifest.adapters) {
  test(`Full vs Lite 严格一致：${entry.id}`, async () => {
    const { bytes, isJson } = buildFixtureForAdapter(entry.id);
    // 1. Full import
    const fullBundle = await fullClient.importBytes(bytes, entry.id, { seed: 1n });
    const fullProj = extractFullProjection(fullBundle);
    expect(fullProj.count, `${entry.id} full count`).toBeGreaterThan(0);
    const nativeLikes: Record<string, number> = {
      "dan_any.adapter.bili-json-up": 9,
      "dan_any.adapter.bili-pb-bstar": 12,
      "dan_any.adapter.xigua-pb": 17,
    };
    if (entry.id in nativeLikes) {
      expect(fullProj.items[0]!.nativeLikeCount).toBe(nativeLikes[entry.id]);
      expect(fullProj.items.map((r) => r.likeCount)).toEqual(fullProj.items.map(() => -1));
    }

    // 2. Lite JS import
    const liteJs = await jsLite.importLite(bytes, entry.id);
    // 3. Lite WASM-GC import (columns + records)
    const liteGcCols = await wasmLite.importLiteColumns(bytes, entry.id, { target: "wasm-gc" });
    const liteGc = liteGcCols.toRecords();
    // 4. Lite WASM linear import
    const liteLin = await wasmLite.importLite(bytes, entry.id, { target: "wasm" });

    // JS, WASM-GC, WASM-Linear must all match identically
    expect(liteJs).toEqual(liteGc);
    expect(liteJs).toEqual(liteLin);

    // JSON adapters must also match via importLiteObject
    if (isJson) {
      const parsed = JSON.parse(new TextDecoder().decode(bytes));
      const liteObj = jsLite.importLiteObjectSync(parsed, entry.id);
      expect(liteObj).toEqual(liteJs);
    }

    // Strict semantic parity against Full
    expect(liteJs.length, `${entry.id} length`).toBe(fullProj.count);
    for (let i = 0; i < fullProj.count; i++) {
      const f = fullProj.items[i]!;
      const l = liteJs[i]!;
      expect(l.text, `${entry.id}[${i}].text`).toBe(f.text);
      expect(l.positionMs, `${entry.id}[${i}].positionMs`).toBe(f.positionMs);
      expect(l.placement, `${entry.id}[${i}].placement`).toBe(f.placement);
      expect(l.colorRgb, `${entry.id}[${i}].colorRgb`).toBe(f.colorRgb);
      expect(l.gradEndRgb, `${entry.id}[${i}].gradEndRgb`).toBe(f.gradEndRgb);
      expect(l.fontSize, `${entry.id}[${i}].fontSize`).toBe(f.fontSize);
      expect(l.sendTime, `${entry.id}[${i}].sendTime`).toBe(f.sendTime);
      expect(l.author, `${entry.id}[${i}].author`).toBe(f.author);
      expect(l.opacity, `${entry.id}[${i}].opacity`).toBe(f.opacity);
      const expectedLikes = entry.id in nativeLikes ? f.nativeLikeCount : f.likeCount;
      expect(l.likeCount, `${entry.id}[${i}].likeCount`).toBe(expectedLikes);
    }
  });
}

test("秒字段：数字和字符串半值、长尾以及 UInt32 上界", async () => {
  const times = [0.5005, "0.5005", "1.0004999999999999999", "4294967.29549", "4294967.2955", 4294968];
  const expected = [501, 501, 1000, 4294967295, 0, 0];
  const cases = [
    ["dplayer-json", { code: 0, data: times.map((t, i) => [t, 0, 1234, "u", `msg${i}`]) }],
    ["artplayer-json", times.map((time, i) => ({ time, mode: 0, color: "#abcdef", text: `msg${i}` }))],
  ] as const;
  for (const [id, input] of cases) {
    const bytes = enc.encode(JSON.stringify(input));
    const objectRows = jsLite.importLiteObjectSync(input, id);
    expect(objectRows.map((r) => r.positionMs), id).toEqual(expected);
    expect(await jsLite.importLite(bytes, id)).toEqual(objectRows);
    for (const target of ["wasm", "wasm-gc"] as const) {
      expect(await wasmLite.importLite(bytes, id, { target })).toEqual(objectRows);
    }
  }
});

test("ASS：全部百分比透明度与非对称 RGB 跨后端往返", async () => {
  const row = buildSeedRecords()[1]!;
  const records = Array.from({ length: 101 }, (_, i) => ({
    ...row, id: String(i + 1), text: `opacity ${i}`, positionMs: i * 10000,
    opacity: i, colorRgb: 0x1122aa + i, placement: [1, 3, 4][i % 3]!,
  }));
  const id = "dan_any.adapter.generic-ass";
  const fields = (r: Pick<jsLite.LiteRecord, "text" | "colorRgb" | "opacity" | "placement">) =>
    [r.text, r.colorRgb, r.opacity, r.placement];
  const expected = records.map(fields);
  for (const target of ["js", "wasm", "wasm-gc"] as const) {
    const bytes = target === "js" ? jsLite.exportLiteSync(records, id)
      : await wasmLite.exportLite(records, id, { target });
    const full = await fullClient.importBytes(bytes, id, { seed: 1n });
    expect(extractFullProjection(full).items.map(fields), target).toEqual(expected);
    const lite = target === "js" ? await jsLite.importLite(bytes, id)
      : await wasmLite.importLite(bytes, id, { target });
    expect(lite.map(fields), target).toEqual(expected);
  }
});

function projectedPlacement(id: string, mode: number): number {
  switch (id) {
    case "dan_any.adapter.maiduidui-json":
    case "dan_any.adapter.renren-json":
    case "dan_any.adapter.sohu-json":
    case "dan_any.adapter.xigua-json":
    case "dan_any.adapter.xigua-pb":
    case "dan_any.adapter.generic-delimited":
    case "dan_any.adapter.jcy-json":
      return 1;
    case "dan_any.adapter.hanjutv-json":
    case "dan_any.adapter.tencent-json":
    case "dan_any.adapter.tencent-pb":
      return mode === 3 ? 3 : 1;
    default:
      return mode;
  }
}

function projectedPosition(id: string, ms: number): number {
  switch (id) {
    case "dan_any.adapter.iqiyi-xml":
    case "dan_any.adapter.iqiyi-pb":
    case "dan_any.adapter.maiduidui-json":
    case "dan_any.adapter.migu-json":
    case "dan_any.adapter.jcy-json":
      return Math.floor(ms / 1000) * 1000;
    case "dan_any.adapter.sohu-json":
      return Math.round(ms / 1000) * 1000;
    case "dan_any.adapter.baha-json":
      return Math.round(ms / 100) * 100;
    case "dan_any.adapter.generic-ass":
      return Math.round(ms / 10) * 10;
    default:
      return ms;
  }
}

test("全部导出格式：三后端导出与转码按条保留正文、顺序和格式规定的时间精度", async () => {
  const seed = buildSeedRecords();
  seed.push({ ...seed[1]!, id: "1003", text: "第三条弹幕 🌙", positionMs: 6789, placement: 4 });
  const srcBytes = jsLite.exportLiteSync(seed, "tencent-json");
  for (const { id } of manifest.adapters.filter((a) => a.canExport)) {
    const expected = seed.map(({ text, positionMs }) => [text, projectedPosition(id, positionMs)]);
    const project = async (bytes: Uint8Array) => {
      const { items } = extractFullProjection(await fullClient.importBytes(bytes, id, { seed: 1n }));
      expect(items.map((r) => [r.text, r.positionMs]), id).toEqual(expected);
      return items;
    };
    const direct = await project(jsLite.exportLiteSync(seed, id));
    const transcode = await project(jsLite.transcodeLiteSync(srcBytes, "tencent-json", id));
    expect(direct.map((r) => r.placement), `${id} placement`).toEqual(
      seed.map((r) => projectedPlacement(id, r.placement)),
    );
    expect(transcode.map((r) => r.placement), `${id} transcode placement`).toEqual(
      seed.map((r) => projectedPlacement(id, projectedPlacement("dan_any.adapter.tencent-json", r.placement))),
    );
    for (const target of ["wasm", "wasm-gc"] as const) {
      const exported = await wasmLite.exportLite(seed, id, { target });
      const converted = await wasmLite.transcodeLite(srcBytes, "tencent-json", id, { target });
      expect(await project(exported), `${id} ${target} export`).toEqual(direct);
      expect(await project(converted), `${id} ${target} transcode`).toEqual(transcode);
    }
  }
});

for (const [id, unit] of [["sohu-json", 1000], ["baha-json", 100]] as const) {
  test(`${id}：半值进位和 UInt32 上限不回绕`, async () => {
    const positions = [0, 49, 50, 499, 500, 999, 1000, 4294966796, 4294967249, 4294967250, 4294967295];
    const row = buildSeedRecords()[0]!;
    const records = positions.map((positionMs, i) => ({
      ...row, positionMs, id: String(1000 + i), text: `时间 ${i} & <弹幕> 🕒`,
    }));
    const units = positions.map((ms) => Math.round(ms / unit));
    const expected = units.map((v) => v * unit > 0xffffffff ? 0 : v * unit);
    const bytes = jsLite.exportLiteSync(records, id);
    const json = JSON.parse(new TextDecoder().decode(bytes));
    const rawItems = id === "sohu-json" ? json.info.comments : json.data.danmu;
    const lastText = id === "sohu-json" ? rawItems[rawItems.length - 1].c : rawItems[rawItems.length - 1].text;
    expect(String(lastText)).toMatch(/^DANANY\|1\|/);
    const encoded = id === "sohu-json"
      ? rawItems.slice(0, -1).map((r: { v: number }) => r.v)
      : rawItems.slice(0, -1).map((r: { time: number }) => r.time);
    expect(encoded).toEqual(units);
    const full = fromBinary(DanmakuBundleSchema, await fullClient.importBytes(bytes, `dan_any.adapter.${id}`, { seed: 1n }));
    expect(full.records.map((r) => r.data?.time?.positionMs)).toEqual(
      units.map((v) => v * unit > 0xffffffff ? undefined : v * unit),
    );
    const js = jsLite.importLiteObjectSync(json, id);
    expect(js.map((r) => r.positionMs)).toEqual(expected);
    expect(js.map((r) => r.text)).toEqual(records.map((r) => r.text));
    for (const target of ["wasm", "wasm-gc"] as const) {
      const out = await wasmLite.exportLite(records, id, { target });
      expect(JSON.parse(new TextDecoder().decode(out))).toEqual(json);
      expect(await wasmLite.importLite(out, id, { target })).toEqual(js);
    }
  });
}

test("detectLite 与 importLiteChunked 与 Full O(N²) 修复回归校验", async () => {
  const tencentMissingCtime = {
    barrage_list: Array.from({ length: 1500 }, (_, i) => ({
      id: String(i + 1),
      time_offset: String(i * 10),
      content: `msg_${i}`,
      up_count: String(i % 5),
    })),
  };
  const bytes = enc.encode(JSON.stringify(tencentMissingCtime));
  expect(jsLite.detectLiteSync(bytes)).toBe("dan_any.adapter.tencent-json");
  expect(await wasmLite.detectLite(bytes, { target: "wasm-gc" })).toBe(
    "dan_any.adapter.tencent-json",
  );

  // importLiteChunked JS object + WASM bytes
  const jsChunks: jsLite.LiteRecord[] = [];
  const jsTotal = await jsLite.importLiteChunked(tencentMissingCtime, "tencent-json", {
    chunkSize: 400,
    onChunk(recs) {
      jsChunks.push(...recs);
    },
  });
  expect(jsTotal).toBe(1500);
  expect(jsChunks.length).toBe(1500);

  const wasmChunks: wasmLite.LiteRecord[] = [];
  const wasmTotal = await wasmLite.importLiteChunked(bytes, "tencent-json", {
    chunkSize: 400,
    target: "wasm-gc",
    onChunk(recs) {
      wasmChunks.push(...recs);
    },
  });
  expect(wasmTotal).toBe(1500);
  expect(wasmChunks).toEqual(jsChunks);

  // Phase 0 O(N²) fix: 1500 records missing create_time in Full completes fast
  const t0 = performance.now();
  const fullOut = await fullClient.importBytes(bytes, "dan_any.adapter.tencent-json", { seed: 1n });
  const dt = performance.now() - t0;
  expect(extractFullProjection(fullOut).count).toBe(1500);
  expect(dt).toBeLessThan(2000);
});

test("审查回归：畸形 JSON/DLT1、detectLite 防误判、VOD 分块 danum、ddplay/renren 转义、WASM 对象分块", async () => {
  // 1. Malformed JSON must not hang WASM
  expect(await wasmLite.importLite('{"comments":[{"cid":1,]}]}', "ddplay-json", { target: "wasm-gc" })).toEqual([]);
  expect(await wasmLite.importLite('{"data":[}]}', "dplayer-json", { target: "wasm-gc" })).toEqual([]);

  // 2. detectLite must not false-positive
  expect(jsLite.detectLiteSync("hello,world")).toBeNull();
  expect(jsLite.detectLiteSync('{"a":1,"b":2}')).toBeNull();
  expect(jsLite.detectLiteSync("<a,b>")).toBeNull();
  expect(await wasmLite.detectLite("hello,world", { target: "wasm-gc" })).toBeNull();

  // 3. VOD danum tail-cut preserved identically under importLiteChunked (JS + WASM object input)
  const vodObj = {
    code: 23,
    name: "ep1",
    danum: 3,
    danmuku: [
      ["0", "right", "#FFFFFF", "sys1", "system hint 1", "", "", "25px", ""],
      ["0", "right", "#FFFFFF", "sys2", "system hint 2", "", "", "25px", ""],
      ["1.0", "right", "#FF0000", "1", "real 1", "", "", "25px", ""],
      ["2.0", "top", "#00FF00", "2", "real 2", "", "", "25px", ""],
      ["3.0", "bottom", "#0000FF", "3", "real 3", "", "", "25px", ""],
    ],
  };
  const vodDirect = jsLite.importLiteObjectSync(vodObj, "vod-json");
  expect(vodDirect.map((r) => r.text)).toEqual(["real 1", "real 2", "real 3"]);
  const vodJsChunked: jsLite.LiteRecord[] = [];
  await jsLite.importLiteChunked(vodObj, "vod-json", {
    chunkSize: 2,
    onChunk(recs) {
      vodJsChunked.push(...recs);
    },
  });
  expect(vodJsChunked).toEqual(vodDirect);
  const vodWasmChunked: wasmLite.LiteRecord[] = [];
  await wasmLite.importLiteChunked(vodObj, "vod-json", {
    chunkSize: 2,
    target: "wasm-gc",
    onChunk(recs) {
      vodWasmChunked.push(...recs);
    },
  });
  expect(vodWasmChunked).toEqual(vodDirect);

  // 4. Special characters in author/id must still produce valid JSON on ddplay & renren
  const tricky: jsLite.LiteRecord[] = [
    {
      id: "007",
      positionMs: 1200,
      placement: 1,
      colorRgb: 0xffffff,
      gradEndRgb: -1,
      likeCount: 1,
      fontSize: 25,
      opacity: -1,
      sendTime: 1700000000,
      author: 'a"b,c\\d',
      text: 'hi "quote"',
    },
  ];
  for (const target of ["ddplay-json", "renren-json"] as const) {
    const outJs = jsLite.exportLiteTextSync(tricky, target);
    const outWasm = await wasmLite.exportLiteText(tricky, target, { target: "wasm-gc" });
    expect(() => JSON.parse(outJs)).not.toThrow();
    expect(() => JSON.parse(outWasm)).not.toThrow();
  }
});

function mkLite(init: Partial<LiteRecord> & { id: string; positionMs: number; text: string }): LiteRecord {
  return {
    placement: LITE_PLACEMENT_SCROLL_RTL,
    colorRgb: 0xffffff,
    gradEndRgb: -1,
    likeCount: -1,
    fontSize: 25,
    opacity: -1,
    sendTime: 0,
    author: "u",
    ...init,
  };
}

test("DLT2 SoA：encodeLiteSoa/decodeLiteSoa 保留 sourceTag 与 flags（JS/WASM 三后端一致）", async () => {
  const records: LiteRecord[] = [
    {
      id: "d1",
      positionMs: 1500,
      placement: LITE_PLACEMENT_TOP,
      colorRgb: 0x112233,
      gradEndRgb: 0x445566,
      likeCount: 9,
      fontSize: 28,
      opacity: 80,
      sendTime: 1700000000,
      author: "u1",
      text: "top <text> & \"quote\"",
      sourceTag: "bili",
      flags: LITE_FLAG_FROM_LIVE,
    },
    {
      id: "d2",
      positionMs: 4200,
      placement: LITE_PLACEMENT_SCROLL_LTR,
      colorRgb: 0xffffff,
      gradEndRgb: -1,
      likeCount: -1,
      fontSize: 25,
      opacity: -1,
      sendTime: 0,
      author: "u2",
      text: "reverse",
      sourceTag: "baha",
      flags: 0,
    },
  ];
  const bytes = encodeLiteSoa(records);
  expect(new TextDecoder().decode(bytes.subarray(0, 4))).toBe("DLT2");
  const jsCols = decodeLiteSoa(bytes);
  expect(jsCols.count).toBe(2);
  expect(jsCols.posMs).toBe(jsCols.positionMs);
  expect(jsCols.flags.length).toBe(2);
  expect(jsCols.sourceAt(0)).toBe("bili");
  expect(jsCols.sourceAt(1)).toBe("baha");
  expect(jsCols.flags[0]).toBe(LITE_FLAG_FROM_LIVE | LITE_FLAG_HAS_GRADIENT);
  expect(jsCols.flags[1]).toBe(0);
  expect(jsCols.toRecords()).toEqual(records.map((r) => ({
    ...r,
    flags: r.gradEndRgb! >= 0 ? LITE_FLAG_FROM_LIVE | LITE_FLAG_HAS_GRADIENT : 0,
  })));

  // DLT1 magic 必须被拒绝。
  const bad = new Uint8Array(bytes.slice());
  bad.set(new TextEncoder().encode("DLT1"));
  expect(decodeLiteSoa(bad).count).toBe(0);

  // 同一份 DLT2 字节在 wasm/wasm-gc processLiteColumns 零拷贝往返保持 sourceTag 与 flags 一致。
  for (const target of ["wasm", "wasm-gc"] as const) {
    const wasmCols = await wasmLite.processLiteColumns(jsCols, { target });
    expect(wasmCols.sourceAt(0)).toBe("bili");
    expect(wasmCols.sourceAt(1)).toBe("baha");
    expect(wasmCols.flags[0]).toBe(LITE_FLAG_FROM_LIVE | LITE_FLAG_HAS_GRADIENT);
  }
});

test("Lite 宽松适配器：leshi/xigua/maiduidui/ddplay 与 Full 一致（JS/WASM 三后端）", async () => {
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
          content: "mdd fallback",
          times: 3,
          color: "#FF00AA",
          memberUuid: "u",
          likeNum: 5,
        },
      ]),
    },
    {
      id: "ddplay-json",
      input: JSON.stringify({
        count: 2,
        comments: [
          { cid: 1, p: "1.50,1,biliFF0000,u1", m: "legacy prefix" },
          { cid: 2, p: "2.50,6,FF0000,u2", m: "legacy reverse" },
        ],
      }),
    },
  ] as const;
  for (const { id, input } of cases) {
    const jsRows = await jsLite.importLite(input, id);
    const gcRows = await wasmLite.importLite(input, id, { target: "wasm-gc" });
    const linRows = await wasmLite.importLite(input, id, { target: "wasm" });
    expect(gcRows, id).toEqual(jsRows);
    expect(linRows, id).toEqual(jsRows);
    const full = await fullClient.importBytes(input, `dan_any.adapter.${id}`, { seed: 1n });
    expect(extractFullProjection(full).count, id).toBe(jsRows.length);
  }
  const leshi = await jsLite.importLite(cases[0].input, "leshi-json");
  expect(leshi[0]!.positionMs).toBe(12500);
  expect(leshi[0]!.placement).toBe(LITE_PLACEMENT_TOP);
  const dd = await jsLite.importLite(cases[3].input, "ddplay-json");
  expect(dd[0]!.colorRgb).toBe(0xff0000);
  expect(dd[1]!.placement).toBe(LITE_PLACEMENT_SCROLL_LTR);
});

test("Lite generic-ass：assReferenceHeight=1080 在 1280x720 自动缩放 + 控制字符/字体名清理（三后端与 Full 一致）", async () => {
  const records: LiteRecord[] = [
    {
      id: "a",
      positionMs: 1000,
      placement: LITE_PLACEMENT_SCROLL_RTL,
      colorRgb: 0xff0000,
      gradEndRgb: -1,
      likeCount: -1,
      fontSize: 25,
      opacity: -1,
      sendTime: 0,
      author: "u",
      text: "a\u0001b\u0007c\u001Bd\u007Fe\nnext",
    },
    {
      id: "b",
      positionMs: 2000,
      placement: LITE_PLACEMENT_SCROLL_RTL,
      colorRgb: 0xffffff,
      gradEndRgb: -1,
      likeCount: -1,
      fontSize: 25,
      opacity: -1,
      sendTime: 0,
      author: "u",
      text: "clean",
    },
  ];
  const options = {
    assPlayResX: 1280,
    assPlayResY: 720,
    assReferenceHeight: 1080,
    assBaseFontSize: 25,
    assOutline: 2,
    assShadow: 1.5,
    assLineGap: 2,
    assSideMargin: 4,
    assBottomReservePx: 60,
    assFontName: " Bad,Font\nName\rX ",
  };
  const js = jsLite.exportLiteTextSync(records, "generic-ass", options);
  const gc = await wasmLite.exportLiteText(records, "generic-ass", { ...options, target: "wasm-gc" });
  const lin = await wasmLite.exportLiteText(records, "generic-ass", { ...options, target: "wasm" });
  expect(gc).toBe(js);
  expect(lin).toBe(js);
  expect(js).toContain("Style: Default,Bad Font Name X,17,");
  expect(js).toContain(",1.333,0,7");
  expect(js).toContain("a b c d e\\Nnext");
  for (const ch of ["\u0000", "\u0001", "\u0007", "\u001B", "\u007F"]) {
    expect(js.includes(ch)).toBe(false);
  }

  // Full generic-ass 同配置产生一致的缩放与清理结果。
  const fullBundle = await fullClient.importBytes(
    JSON.stringify({
      count: 2,
      comments: [
        { cid: 1, p: "1.00,1,16777215,u", m: "a\u0001b\u0007c\u001Bd\u007Fe\nnext" },
        { cid: 2, p: "2.00,1,16777215,u", m: "clean" },
      ],
    }),
    "ddplay-json",
    { seed: 1n },
  );
  const fullAss = new TextDecoder().decode(
    await fullClient.export(
      fullBundle,
      "generic-ass",
      undefined,
      {
        config: toBinary(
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
          }),
        ),
      },
    ),
  );
  expect(fullAss).toContain("Style: Default,Bad Font Name X,17,");
  expect(fullAss).toContain(",1.333,1,7");
});

test("Lite processLite：timeline/正则黑名单/聚合折叠/徽章/水印（JS/WASM 三后端一致）", async () => {
  const records: LiteRecord[] = [
    mkLite({ id: "r1", positionMs: 500, placement: LITE_PLACEMENT_TOP, text: "spam", sourceTag: "bili", likeCount: 10 }),
    mkLite({ id: "r2", positionMs: 1000, placement: LITE_PLACEMENT_TOP, text: "hello", sourceTag: "bili", likeCount: 10, gradEndRgb: 0x00ff00 }),
    mkLite({ id: "r3", positionMs: 1008, placement: LITE_PLACEMENT_TOP, text: "hello", sourceTag: "baha", likeCount: 5 }),
    mkLite({ id: "r4", positionMs: 5000, placement: LITE_PLACEMENT_SCROLL_RTL, text: "BAAAD", sourceTag: "bili", likeCount: 20 }),
    mkLite({ id: "r5", positionMs: 8000, placement: LITE_PLACEMENT_SCROLL_RTL, text: "keep", sourceTag: "bili", likeCount: 1500 }),
  ];
  const options = {
    clipStartMs: 1000,
    clipEndMs: 8000,
    offsetMs: 500,
    blockedWords: "spam,/ba+d/i",
    groupBucketMs: 60000,
    appendCountSuffix: true,
    normalizeByDistinctSources: true,
    aggregateLikes: true,
    inheritGradient: true,
    likeBadgeEnabled: true,
    likeMinDisplay: 5,
    likeHotThreshold: 1000,
    likePlatformHotThresholds: { bili: 500 },
    maxRecords: 4,
    foldTopBottom: true,
    gradientSkin: "bilibili",
    colorMode: "palette",
    randomSeed: 1,
  };
  const js = await jsLite.processLite(records, options);
  const gc = await wasmLite.processLite(records, { ...options, target: "wasm-gc" });
  const lin = await wasmLite.processLite(records, { ...options, target: "wasm" });
  expect(gc).toEqual(js);
  expect(lin).toEqual(js);
  expect(js.map((r) => r.id)).toEqual(["r2", "r5"]);
  const r2 = js.find((r) => r.id === "r2")!;
  expect(r2.positionMs).toBe(1500);
  expect(r2.placement).toBe(LITE_PLACEMENT_SCROLL_RTL);
  expect(r2.text).toBe(`hello${HAIR}♡15`);
  expect(r2.gradEndRgb).toBe(0x00ff00);
  const r5 = js.find((r) => r.id === "r5")!;
  expect(r5.positionMs).toBe(8500);
  expect(r5.text).toContain("🔥");

  const wmOptions = {
    watermarkText: "水印",
    watermarkSecret: "secret-1234567890",
    watermarkResourceKey: "episode:1",
    watermarkIntervalSec: 30,
    watermarkFirstSec: 1,
    watermarkMax: 1,
    watermarkTimestampMs: 1700000000000n,
    watermarkSeed: 123n,
  };
  const injected = await jsLite.processLite(records, wmOptions);
  const injectedGc = await wasmLite.processLite(records, { ...wmOptions, target: "wasm-gc" });
  expect(injectedGc).toEqual(injected);
  const verify = jsLite.verifyWatermarkLiteSync(injected, "secret-1234567890", "episode:1");
  expect(verify.validCount).toBe(1);
  expect(verify.matches[0]!.resourceMatched).toBe(true);
  expect(verify.algorithmId).toBe("dan_any.plugin.watermark");
  const wrong = jsLite.verifyWatermarkLiteSync(injected, "wrong-secret", "episode:1");
  expect(wrong.validCount).toBe(0);
  expect(wrong.invalidSignatureCount).toBe(1);
  const stripped = jsLite.stripWatermarkLiteSync(injected);
  expect(stripped.length).toBe(records.length);
  for (const r of stripped) expect(r.text.includes("\u200B")).toBe(false);
  const strippedGc = await wasmLite.stripWatermarkLite(injected, { target: "wasm-gc" });
  const verifyGc = await wasmLite.verifyWatermarkLite(injected, "secret-1234567890", "episode:1", {
    target: "wasm-gc",
  });
  expect(strippedGc).toEqual(stripped);
  expect(verifyGc).toEqual(verify);
});

test("Lite alignAndMergeLite：自动发现 +15s 偏移并合并排序（JS/WASM 三后端一致）", async () => {
  const ref: LiteRecord[] = [
    mkLite({ id: "a1", positionMs: 1000, text: "hello" }),
    mkLite({ id: "a2", positionMs: 5000, text: "world" }),
    mkLite({ id: "a3", positionMs: 10000, text: "again" }),
  ];
  const shifted: LiteRecord[] = [
    mkLite({ id: "b1", positionMs: 16000, text: "hello" }),
    mkLite({ id: "b2", positionMs: 20000, text: "world" }),
    mkLite({ id: "b3", positionMs: 25000, text: "again" }),
  ];
  const js = await jsLite.alignAndMergeLite([ref, shifted]);
  const gc = await wasmLite.alignAndMergeLite([ref, shifted], { target: "wasm-gc" });
  const lin = await wasmLite.alignAndMergeLite([ref, shifted], { target: "wasm" });
  expect(gc).toEqual(js);
  expect(lin).toEqual(js);
  expect(js.map((r) => [r.id, r.positionMs])).toEqual([
    ["a1", 1000],
    ["b1", 1000],
    ["a2", 5000],
    ["b2", 5000],
    ["a3", 10000],
    ["b3", 10000],
  ]);
});

test("Lite transcodeLiteText：process 选项在单次转码内完成（三后端一致）", async () => {
  const input = JSON.stringify({
    barrage_list: [
      { id: "1", content: "同文", time_offset: "1000" },
      { id: "2", content: "同文", time_offset: "1005" },
      { id: "3", content: "spam", time_offset: "2000" },
    ],
  });
  const options = {
    process: {
      offsetMs: 500,
      blockedWords: "spam",
      timePointToleranceMs: 10,
      appendCountSuffix: true,
    },
  };
  const js = jsLite.transcodeLiteTextSync(input, "tencent-json", "tencent-json", options);
  const gc = await wasmLite.transcodeLiteText(input, "tencent-json", "tencent-json", {
    ...options,
    target: "wasm-gc",
  });
  const lin = await wasmLite.transcodeLiteText(input, "tencent-json", "tencent-json", {
    ...options,
    target: "wasm",
  });
  expect(gc).toBe(js);
  expect(lin).toBe(js);
  const rows = await jsLite.importLite(js, "tencent-json");
  expect(rows.length).toBe(1);
  expect(rows[0]!.positionMs).toBe(1500);
  expect(rows[0]!.text).toBe(`同文${HAIR}x${HAIR}2`);
});

test("Lite 有损标记：默认注入 DANANY|1|...|lite|...、重导入自动剥离并打标、损坏标记拒收与显式放行（三后端一致）", async () => {
  const src: LiteRecord[] = [
    mkLite({ id: "1", positionMs: 1200, text: "hello lite", sourceTag: "bili" }),
  ];
  const markedJs = jsLite.exportLiteTextSync(src, "ddplay-json");
  const markedGc = await wasmLite.exportLiteText(src, "ddplay-json", { target: "wasm-gc" });
  const markedLin = await wasmLite.exportLiteText(src, "ddplay-json", { target: "wasm" });
  expect(markedGc).toBe(markedJs);
  expect(markedLin).toBe(markedJs);
  expect(markedJs).toMatch(/DANANY\|1\|[^|]+\|lite\|ddplay-json\|bili\|[0-9a-f]{8}/);
  expect(markedJs).not.toContain('"dan_any"');

  // 合法标记允许直接重导入并自动剥离，同时剩余记录打 LITE_FLAG_LOSSY_REIMPORT 位。
  const reJs = jsLite.importLiteSync(markedJs, "ddplay-json");
  const reGc = await wasmLite.importLite(markedGc, "ddplay-json", { target: "wasm-gc" });
  const reLin = await wasmLite.importLite(markedLin, "ddplay-json", { target: "wasm" });
  expect(reGc).toEqual(reJs);
  expect(reLin).toEqual(reJs);
  expect(reJs.length).toBe(1);
  expect(reJs[0]!.text).toBe("hello lite");
  expect(((reJs[0]!.flags ?? 0) & jsLite.LITE_FLAG_LOSSY_REIMPORT) !== 0).toBe(true);

  // 关闭 lossyMarker 不注入。
  const noMarker = jsLite.exportLiteTextSync(src, "ddplay-json", { lossyMarker: false });
  expect(noMarker).not.toContain("DANANY|1|");

  // 损坏标记默认拒收，显式 allowLossyReimport 才放行并剥离。
  const corrupted = markedJs.replace(/\|[0-9a-f]{8}"/, '|deadbeef"');
  expect(() => jsLite.importLiteSync(corrupted, "ddplay-json")).toThrow(/lossy reimport rejected/i);
  await expect(wasmLite.importLite(corrupted, "ddplay-json", { target: "wasm-gc" })).rejects.toThrow(
    /lossy reimport rejected/i,
  );
  const allowedJs = jsLite.importLiteSync(corrupted, "ddplay-json", { allowLossyReimport: true });
  const allowedGc = await wasmLite.importLite(corrupted, "ddplay-json", {
    target: "wasm-gc",
    allowLossyReimport: true,
  });
  expect(allowedGc).toEqual(allowedJs);
  expect(allowedJs.length).toBe(1);
  expect(allowedJs[0]!.text).toBe("hello lite");
});

test("Lite 去重开关 + 连续微容差聚簇 + processLiteWithReport + detaolu/timeline/scriptConvert/minLikes（三后端一致）", async () => {
  // 1. 默认 groupBucketMs=0 & timePointToleranceMs=0 跳过去重，保留精确重复；sortByPosition 仍生效。
  const dupInput: LiteRecord[] = [
    mkLite({ id: "b", positionMs: 2000, text: "same" }),
    mkLite({ id: "a", positionMs: 1000, text: "same" }),
    mkLite({ id: "c", positionMs: 1000, text: "same" }),
  ];
  const noDedupeJs = jsLite.processLiteSync(dupInput, { sortByPosition: true });
  const noDedupeGc = await wasmLite.processLite(dupInput, { sortByPosition: true, target: "wasm-gc" });
  expect(noDedupeGc).toEqual(noDedupeJs);
  expect(noDedupeJs.map((r) => r.id)).toEqual(["a", "c", "b"]);

  // 2. 连续微容差排序聚簇 [251260, 251240, 251250] 取最早时间 251240。
  const tolInput: LiteRecord[] = [
    mkLite({ id: "t3", positionMs: 251260, text: "drifted" }),
    mkLite({ id: "t1", positionMs: 251240, text: "drifted" }),
    mkLite({ id: "t2", positionMs: 251250, text: "drifted" }),
  ];
  const tolJs = jsLite.processLiteSync(tolInput, {
    timePointToleranceMs: 10,
    appendCountSuffix: true,
  });
  const tolGc = await wasmLite.processLite(tolInput, {
    timePointToleranceMs: 10,
    appendCountSuffix: true,
    target: "wasm-gc",
  });
  expect(tolGc).toEqual(tolJs);
  expect(tolJs.length).toBe(1);
  expect(tolJs[0]!.positionMs).toBe(251240);
  expect(tolJs[0]!.text).toBe(`drifted${HAIR}x${HAIR}3`);

  // 3. processLiteWithReport + timelineSegments + scriptConvert + minLikes + whitelist/forceRules/相似度。
  const rich: LiteRecord[] = [
    mkLite({ id: "w", positionMs: 1200, text: "保留垃圾", likeCount: 10 }),
    mkLite({ id: "s", positionMs: 1500, text: "普通垃圾", likeCount: 10 }),
    mkLite({ id: "k1", positionMs: 1800, text: "這裡的軟體很好", likeCount: 10 }),
    mkLite({ id: "k2", positionMs: 2100, text: "这里的软件很赞", likeCount: 8 }),
    mkLite({ id: "low", positionMs: 2200, text: "低赞过滤", likeCount: 2 }),
  ];
  const opts = {
    timelineSegments: [{ clipStartMs: 1000, clipEndMs: 3000, offsetMs: 0 }],
    scriptConvert: "simplified" as const,
    scriptConvertRegional: true,
    blockedWords: "垃圾",
    whitelist: "保留",
    keepWhitelistUntouched: true,
    minLikes: 5,
    timeWindowMs: 5000,
    maxEditDistance: 1,
    appendCountSuffix: true,
    blacklistSampleLimit: 2,
  };
  const repJs = jsLite.processLiteWithReportSync(rich, opts);
  const repGc = await wasmLite.processLiteWithReport(rich, { ...opts, target: "wasm-gc" });
  const repLin = await wasmLite.processLiteWithReport(rich, { ...opts, target: "wasm" });
  expect(repGc).toEqual(repJs);
  expect(repLin).toEqual(repJs);
  expect(repJs.report.inputCount).toBe(5);
  expect(repJs.report.scriptConverted).toBeGreaterThanOrEqual(1);
  expect(repJs.report.blacklistHits[0]?.hitCount).toBe(1);
  expect(repJs.report.blacklistHits[0]?.samples).toContain("普通垃圾");
  expect(repJs.records.map((r) => r.id)).toEqual(["w", "k1"]);
  expect(repJs.records[1]!.text).toBe(`这里的软件很好${HAIR}x${HAIR}2`);
});

test("Lite 插件全覆盖：analyticsLite / convertScriptLite / alignBatchesLite / curateLite（三后端一致）", async () => {
  const sample: LiteRecord[] = [
    mkLite({ id: "a1", positionMs: 1000, text: "前方高能", sendTime: 1700000000, author: "u1", sourceTag: "bili" }),
    mkLite({ id: "a2", positionMs: 1500, text: "前方高能", sendTime: 1700000000, author: "u2", sourceTag: "bili" }),
    mkLite({ id: "a3", positionMs: 5000, text: "動畫軟體", sendTime: 1700086400, author: "u1", sourceTag: "baha" }),
  ];

  // analytics: 5 methods
  const hmJs = jsLite.heatmapLiteSync(sample, { granularityMs: 2000 });
  const hmGc = await wasmLite.heatmapLite(sample, { granularityMs: 2000, target: "wasm-gc" });
  const hmLin = await wasmLite.heatmapLite(sample, { granularityMs: 2000, target: "wasm" });
  expect(hmGc).toEqual(hmJs);
  expect(hmLin).toEqual(hmJs);
  expect(hmJs.totalRecords).toBe(3);

  const pkJs = jsLite.findPeakLiteSync(sample, { granularityMs: 2000 });
  const pkGc = await wasmLite.findPeakLite(sample, { granularityMs: 2000, target: "wasm-gc" });
  expect(pkGc).toEqual(pkJs);
  expect(pkJs).toEqual({ timeMs: 0, count: 2 });

  const csJs = jsLite.contentStatsLiteSync(sample, { topN: 5 });
  const csGc = await wasmLite.contentStatsLite(sample, { topN: 5, target: "wasm-gc" });
  expect(csGc).toEqual(csJs);
  expect(csJs.entries[0]).toEqual({ text: "前方高能", count: 2 });

  const fsJs = jsLite.fieldStatsLiteSync(sample, { topN: 5 });
  const fsGc = await wasmLite.fieldStatsLite(sample, { topN: 5, target: "wasm-gc" });
  expect(fsGc).toEqual(fsJs);
  expect(fsJs.sources.length).toBe(2);

  const dhJs = jsLite.dailyHeatmapLiteSync(sample, { tzOffsetSeconds: 28800 });
  const dhGc = await wasmLite.dailyHeatmapLite(sample, { tzOffsetSeconds: 28800, target: "wasm-gc" });
  expect(dhGc).toEqual(dhJs);
  expect(dhJs.days.length).toBeGreaterThanOrEqual(2);

  // script-convert: OpenCC 标准单字 + 正字消歧（默认非地区词）+ 可选 regional 地区词
  const orthoJs = jsLite.convertScriptTextLiteSync("真的为什么群众启动山峰床上面前家里公里", {
    direction: "traditional",
  });
  const orthoGc = await wasmLite.convertScriptTextLite("真的为什么群众启动山峰床上面前家里公里", {
    direction: "traditional",
    target: "wasm-gc",
  });
  expect(orthoGc).toBe(orthoJs);
  expect(orthoJs).toBe("真的為什麼群眾啟動山峰床上面前家裡公里");
  expect(jsLite.convertScriptTextLiteSync("里", { direction: "traditional" })).toBe("裡");
  expect(jsLite.convertScriptTextLiteSync("蓋亞記憶體", { direction: "simplified" })).toBe("盖亚记忆体");
  expect(
    await wasmLite.convertScriptTextLite("蓋亞記憶體", { direction: "simplified", target: "wasm-gc" }),
  ).toBe("盖亚记忆体");

  const scDefaultJs = jsLite.convertScriptTextLiteSync("这里的软件和内存鼠标", {
    direction: "traditional",
  });
  const scDefaultGc = await wasmLite.convertScriptTextLite("这里的软件和内存鼠标", {
    direction: "traditional",
    target: "wasm-gc",
  });
  expect(scDefaultGc).toBe(scDefaultJs);
  expect(scDefaultJs).toBe("這裡的軟件和內存鼠標");

  const scRegJs = jsLite.convertScriptTextLiteSync("这里的软件和内存鼠标", {
    direction: "traditional",
    regional: true,
  });
  const scRegGc = await wasmLite.convertScriptTextLite("这里的软件和内存鼠标", {
    direction: "traditional",
    regional: true,
    target: "wasm-gc",
  });
  expect(scRegGc).toBe(scRegJs);
  expect(scRegJs).toBe("這裡的軟體和記憶體滑鼠");

  const scRecsJs = jsLite.convertScriptLiteSync(sample, { direction: "simplified" });
  const scRecsGc = await wasmLite.convertScriptLite(sample, {
    direction: "simplified",
    target: "wasm-gc",
  });
  expect(scRecsGc).toEqual(scRecsJs);
  expect(scRecsJs[2]!.text).toBe("动画软体");
  const scRecsRegJs = jsLite.convertScriptLiteSync(sample, {
    direction: "simplified",
    regional: true,
  });
  expect(scRecsRegJs[2]!.text).toBe("动画软件");

  // curation: alignBatchesLite (preserves separate batches) + curateLite
  const ref: LiteRecord[] = [
    mkLite({ id: "r1", positionMs: 1000, text: "alpha" }),
    mkLite({ id: "r2", positionMs: 5000, text: "beta" }),
    mkLite({ id: "r3", positionMs: 10000, text: "gamma" }),
  ];
  const shifted: LiteRecord[] = [
    mkLite({ id: "s1", positionMs: 16000, text: "alpha" }),
    mkLite({ id: "s2", positionMs: 20000, text: "beta" }),
    mkLite({ id: "s3", positionMs: 25000, text: "gamma" }),
  ];
  const abJs = jsLite.alignBatchesLiteSync([ref, shifted]);
  const abGc = await wasmLite.alignBatchesLite([ref, shifted], { target: "wasm-gc" });
  const abLin = await wasmLite.alignBatchesLite([ref, shifted], { target: "wasm" });
  expect(abGc).toEqual(abJs);
  expect(abLin).toEqual(abJs);
  expect(abJs.batches.length).toBe(2);
  expect(abJs.estimates[1]!.estimatedOffsetMs).toBe(15000);
  expect(abJs.estimates[1]!.applied).toBe(true);
  expect(abJs.batches[1]!.map((r) => r.positionMs)).toEqual([1000, 5000, 10000]);

  const cuJs = jsLite.curateLiteSync([ref, shifted], { applyAlignment: true, timeToleranceMs: 500 });
  const cuGc = await wasmLite.curateLite([ref, shifted], { applyAlignment: true, timeToleranceMs: 500, target: "wasm-gc" });
  expect(cuGc).toEqual(cuJs);
  expect(cuJs.report.matches.length).toBe(3);
});

test("createLiteClient：JS 独立子路径按需 use() / liteAll 与 WASM 共用 Full 适配器/插件 ID 的统一调用接口与 runPipeline", async () => {
  const jsEmpty = createJsLiteCore();
  expect(() => jsEmpty.import("{}", "tencent-json")).toThrow(/not registered/i);
  expect(() => jsEmpty.export([], "ddplay-json")).toThrow(/not registered/i);
  expect(() => jsEmpty.plugin("detaolu", "apply", {}, [])).toThrow(/not registered/i);

  const jsModular = createJsLiteCore().use([
    jsLiteTencent.component,
    jsLiteDdplay.component,
    jsLiteDetaolu.component,
    jsLiteTransform.component,
    jsLiteScriptConvert.component,
    jsLiteCuration.component,
  ]);
  const modularRaw = JSON.stringify({
    barrage_list: [
      { id: "1", content: "蓋亞記憶體", time_offset: "1000", up_count: "12" },
      { id: "2", content: "刷屏广告", time_offset: "2000", up_count: "1" },
    ],
  });
  // 子路径直调（JS + WASM 同构）
  expect(jsLiteTencent.importLiteObjectSync(JSON.parse(modularRaw)).length).toBe(2);
  expect((await wasmLiteTencent.importLiteObject(JSON.parse(modularRaw), { target: "wasm-gc" })).length).toBe(2);
  const wmDirect = jsLiteWatermark.injectWatermarkLiteSync(
    [mkLite({ id: "m1", positionMs: 6000, text: "正片" })],
    { watermarkText: "wm", watermarkSecret: "secret-1234567890", watermarkFirstSec: 5 },
  );
  expect(wmDirect.report.watermarksInjected).toBe(1);
  expect(
    (await wasmLiteWatermark.verifyWatermarkLite(wmDirect.records, "secret-1234567890", undefined, { target: "wasm-gc" }))
      .validCount,
  ).toBe(1);

  const modRecs = jsModular.importObject(JSON.parse(modularRaw), "tencent-json");
  expect(modRecs.length).toBe(2);
  expect(() => jsModular.import("<i></i>", "bili-xml")).toThrow(/not registered/i);
  expect(() => jsModular.plugin("analytics", "heatmap", {}, modRecs)).toThrow(/not registered/i);
  const modPipe = jsModular.runPipeline(modRecs, [
    { pluginId: "script-convert", method: "apply", config: { direction: "simplified" } },
    { pluginId: "detaolu", method: "apply", config: { blockedWords: "广告" } },
    { pluginId: "transform", method: "apply", config: { foldTopBottom: true } },
  ]);
  expect(modPipe.records.map((r) => r.text)).toEqual(["盖亚记忆体"]);
  // jsModular 仅注册了 4 个阶段，可直接调用 lite.process() 组合执行并拒绝未注册的 watermark 选项
  const modProc = jsModular.process(modRecs, {
    scriptConvert: "simplified",
    blockedWords: "广告",
    foldTopBottom: true,
  });
  expect(modProc.records.map((r) => r.text)).toEqual(["盖亚记忆体"]);
  expect(modProc.report.scriptConverted).toBe(1);
  expect(modProc.report.filteredCount).toBe(1);
  expect(() =>
    jsModular.process(modRecs, { watermarkText: "wm", watermarkSecret: "secret-1234567890" }),
  ).toThrow(/litePluginWatermark/i);
  // 独立阶段函数（timelineLite / detaoluLite / transformLite / injectWatermarkLite）与组合等价
  expect(jsLite.detaoluLiteSync(modRecs, { blockedWords: "广告" }).records.length).toBe(1);
  expect(jsLite.timelineLiteSync(modRecs, { offsetMs: 500 }).records[0]!.positionMs).toBe(1500);
  expect(jsLite.transformLiteSync(modRecs, { maxRecords: 1 }).records.length).toBe(1);
  expect(
    jsLite.injectWatermarkLiteSync(
      [mkLite({ id: "m1", positionMs: 6000, text: "正片" })],
      { watermarkText: "wm", watermarkSecret: "secret-1234567890", watermarkFirstSec: 5 },
    ).report.watermarksInjected,
  ).toBe(1);
  const modDd = jsModular.exportText(modPipe.records, "ddplay-json", { embedMode: "none" });
  expect(modDd).not.toContain("DANANY|1|");
  expect(() =>
    jsModular.exportText(modPipe.records, "ddplay-json", { embedMode: "embed" }),
  ).toThrow(/Full DanmakuBundle/i);

  const jsClient = createJsLiteCore().use(jsLite.liteAll);
  const wasmGcClient = (await wasmLite.createLiteClient({ target: "wasm-gc" })).use(wasmLite.liteAll);
  const wasmLinClient = await wasmLite.createLiteClient({ target: "wasm" });

  const rawJson = JSON.stringify({
    barrage_list: [
      { id: "1", content: "蓋亞記憶體", time_offset: "1000", up_count: "12" },
      { id: "2", content: "刷屏广告", time_offset: "2000", up_count: "1" },
      { id: "3", content: "前方高能", time_offset: "3000", up_count: "50" },
    ],
  });

  for (const [label, client] of [
    ["js", jsClient],
    ["wasm-gc", wasmGcClient],
    ["wasm", wasmLinClient],
  ] as const) {
    expect(client.detect(rawJson), label).toBe("dan_any.adapter.tencent-json");

    // 同时支持完整 ID 与裸 slug
    const recsFullId = client.import(rawJson, "dan_any.adapter.tencent-json");
    const recsSlug = client.import(rawJson, "tencent-json");
    expect(recsSlug, label).toEqual(recsFullId);
    expect(recsSlug.length, label).toBe(3);

    // convert 支持省略 from 自动检测与显式 from/to，以及 embedMode (lossy/none/embed)
    const autoConv = client.convert(rawJson, { to: "dan_any.adapter.ddplay-json" });
    expect(autoConv.inputAdapterId, label).toBe("dan_any.adapter.tencent-json");
    expect(autoConv.outputAdapterId, label).toBe("dan_any.adapter.ddplay-json");
    const exportedText = client.exportText(recsSlug, "bili-xml");
    expect(exportedText, label).toContain("蓋亞記憶體");
    expect(client.exportText(recsSlug, "bili-xml", { embedMode: "lossy" }), label).toContain("DANANY|1|");
    expect(client.exportText(recsSlug, "bili-xml", { embedMode: "none" }), label).not.toContain("DANANY|1|");
    expect(() => client.exportText(recsSlug, "bili-xml", { embedMode: "embed" }), label).toThrow(
      /Full DanmakuBundle/i,
    );

    // 统一 plugin(pluginId, method, config, input) 覆盖 7 个 Lite 插件（全 ID 与裸 slug）
    const scText = client.plugin("script-convert", "convert_text", { direction: "simplified" }, "蓋亞記憶體");
    expect(scText.text, label).toBe("盖亚记忆体");
    const scTextReg = client.plugin(
      "dan_any.plugin.script-convert",
      "convert_text",
      { direction: "simplified", regional: true },
      "記憶體",
    );
    expect(scTextReg.text, label).toBe("内存");

    const tl = client.plugin("dan_any.plugin.timeline", "apply", { offsetMs: 500 }, recsSlug);
    expect(tl.records![0]!.positionMs, label).toBe(1500);

    const dt = client.plugin("detaolu", "apply", { blockedWords: "广告" }, tl.records!);
    expect(dt.records!.length, label).toBe(2);

    const hm = client.plugin("dan_any.plugin.analytics", "heatmap", { granularityMs: 2000 }, dt.records!);
    expect((hm.report as jsLite.LiteHeatmapReport).totalRecords, label).toBe(2);

    // 水印注入严格遵循 firstSec=5：跳过 3s 弹幕，注入 6s 弹幕
    const wmSample: LiteRecord[] = [
      mkLite({ id: "early", positionMs: 3000, text: "片头" }),
      mkLite({ id: "main", positionMs: 6000, text: "正片" }),
    ];
    const wm = client.plugin(
      "watermark",
      "inject",
      { text: "wm", secret: "sec-1234567890", resourceKey: "ep1", firstSec: 5, max: 1 },
      wmSample,
    );
    expect(wm.records![0]!.text, label).toBe("片头");
    expect(wm.records![1]!.text, label).toContain("\u200B");
    const verified = client.plugin(
      "dan_any.plugin.watermark",
      "verify",
      { secret: "sec-1234567890", expectedResourceKey: "ep1" },
      wm.records!,
    );
    expect((verified.report as jsLite.LiteWatermarkVerifyReport).validCount, label).toBe(1);
    const stripped = client.plugin("watermark", "strip", undefined, wm.records!);
    expect(stripped.records!.length, label).toBe(2);

    // curation align
    const shifted = recsSlug.map((r) => ({ ...r, positionMs: r.positionMs + 5000 }));
    const aligned = client.plugin("curation", "align", { referenceIndex: 0 }, [recsSlug, shifted]);
    expect(aligned.batches!.length, label).toBe(2);
    expect(aligned.batches![1]![0]!.positionMs, label).toBe(1000);

    // Full-only 插件清晰报错
    expect(() => client.plugin("weight-formula", "apply", {}, recsSlug)).toThrow(/Full DanmakuBundle/i);
    expect(client.plugin("dan_any.plugin.native-downgrade", "apply", {}, recsSlug).records, label).toEqual(recsSlug);
    const advancedXml = '<i>'
      + '<d p="1,1,25,0,0,0,a,1">[0,0,0,0,"ordinary"]</d>'
      + '<d p="2,7,25,0,0,0,a,2">[0,0,0,0,"advanced"]</d>'
      + '<d p="3,8,25,0,0,0,a,3">script()</d>'
      + '<d p="4,9,25,0,0,0,a,4">def text a { content = "BAS" } def text b { content = "line" }</d>'
      + '<d p="5,7,25,0,0,0,a,5">{"unknown":1}</d></i>';
    const advanced = client.import(advancedXml, "bili-xml");
    expect(advanced.map(r => (r.flags ?? 0) & LITE_FLAG_BILI_NATIVE_MASK), label)
      .toEqual([0, LITE_FLAG_BILI_NATIVE_MODE7, LITE_FLAG_BILI_NATIVE_MODE8, LITE_FLAG_BILI_NATIVE_MODE9, LITE_FLAG_BILI_NATIVE_MODE7]);
    const downgrade = client.plugin("native-downgrade", "apply", {}, advanced);
    expect(downgrade.records!.map(r => r.text), label).toEqual(['[0,0,0,0,"ordinary"]', "advanced", "BAS\nline"]);
    expect(downgrade.records!.map(r => r.colorRgb), label).toEqual([0, 0, 0]);
    expect(downgrade.records!.map(r => (r.flags ?? 0) & (LITE_FLAG_BILI_NATIVE_MASK | LITE_FLAG_DOWNGRADED)), label)
      .toEqual([0, LITE_FLAG_DOWNGRADED, LITE_FLAG_DOWNGRADED]);
    expect(client.plugin("native-downgrade", "apply", { policy: "off" }, advanced).records, label).toEqual(advanced);
    // Proto3 omitted black RGB (0), explicitly encoded zero, and white.
    const pb = Uint8Array.from([
      10, 5, 24, 7, 58, 1, 65,
      10, 7, 24, 1, 40, 0, 58, 1, 66,
      10, 10, 24, 1, 40, 255, 255, 255, 7, 58, 1, 67,
    ]);
    for (const adapter of ["bili-pb", "bili-pb-bstar"]) {
      const pbRecords = client.import(pb, adapter);
      const full = await fullClient.importBytes(pb, adapter, { seed: 1n });
      expect(pbRecords.map(r => r.colorRgb), label).toEqual([0, 0, 0xffffff]);
      expect(pbRecords.map(r => r.colorRgb), label).toEqual(extractFullProjection(full).items.map(r => r.colorRgb));
      expect(pbRecords.map(r => (r.flags ?? 0) & LITE_FLAG_BILI_NATIVE_MASK), label).toEqual([LITE_FLAG_BILI_NATIVE_MODE7, 0, 0]);
    }
    const cols = decodeLiteSoa(encodeLiteSoa(advanced));
    expect(cols.toRecords().map(r => r.flags), label).toEqual(advanced.map(r => r.flags));
    expect(client.runPipeline(cols, [{ pluginId: "native-downgrade" }]).records, label).toEqual(downgrade.records);
    const plainNative = { ...advanced[1]!, text: "readable native text" };
    expect(client.plugin("native-downgrade", "apply", { policy: "raw_text" }, [plainNative, advanced[4]!]).records!.map(r => r.text), label)
      .toEqual(["readable native text"]);
    expect(client.plugin("native-downgrade", "apply", {}, [plainNative]).records, label).toEqual([]);
    for (const platform of ["bili", "bstar"]) {
      expect(client.plugin("native-downgrade", "apply", { applyPlatforms: [platform] }, advanced).records, label)
        .toEqual(downgrade.records);
    }
    expect(client.plugin("native-downgrade", "apply", { applyPlatforms: ["tencent"] }, advanced).records, label)
      .toEqual(advanced);
    const malformed = { ...advanced[1]!, flags: LITE_FLAG_BILI_NATIVE_MODE7 | LITE_FLAG_BILI_NATIVE_MODE9 };
    const malformedResult = client.plugin("native-downgrade", "apply", {}, [malformed]);
    expect(malformedResult.records, label).toEqual([]);
    expect(malformedResult.report, label).toMatchObject({ nativeCount: 1, droppedCount: 1, unsupportedCount: 0 });
    expect(jsLiteNativeDowngrade.nativeDowngradeLiteSync(advanced).records, label).toEqual(downgrade.records);
    expect(wasmLiteNativeDowngrade.nativeDowngradeLiteSync(advanced).records, label).toEqual(downgrade.records);
    expect(createJsLiteCore().use(jsLiteNativeDowngrade.component).plugin("native-downgrade", "apply", {}, advanced).records, label)
      .toEqual(downgrade.records);

    // runPipeline 串联多插件步骤
    const pipe = client.runPipeline(recsSlug, [
      { pluginId: "timeline", method: "apply", config: { offsetMs: 1000 } },
      { pluginId: "dan_any.plugin.script-convert", method: "apply", config: { direction: "simplified" } },
      { pluginId: "detaolu", method: "apply", config: { blockedWords: "广告" } },
      { pluginId: "transform", method: "apply", config: { foldTopBottom: true } },
      { pluginId: "analytics", method: "content_stats", config: { topN: 5 } },
    ]);
    expect(pipe.records.map((r) => r.text), label).toEqual(["盖亚记忆体", "前方高能"]);
    expect(pipe.records[0]!.positionMs, label).toBe(2000);
    expect(pipe.stepReports.length, label).toBe(5);
    expect(pipe.stepReports[4]!.pluginId, label).toBe("dan_any.plugin.analytics");
  }
});

test("Lite generic-ass：topArea / bottomIgnoreReserve 与 Full 逐字节一致", async () => {
  const records: LiteRecord[] = Array.from({ length: 14 }, (_, i) => ({
    id: `t${i}`,
    positionMs: 1000,
    placement: LITE_PLACEMENT_TOP,
    colorRgb: 0xffffff,
    gradEndRgb: -1,
    likeCount: -1,
    fontSize: 40,
    opacity: -1,
    sendTime: 0,
    author: "u",
    text: `top-${i}`,
  }));
  records.push({
    id: "b0",
    positionMs: 1000,
    placement: LITE_PLACEMENT_BOTTOM,
    colorRgb: 0xffffff,
    gradEndRgb: -1,
    likeCount: -1,
    fontSize: 40,
    opacity: -1,
    sendTime: 0,
    author: "u",
    text: "bottom",
  });
  const options = {
    assPlayResX: 1920,
    assPlayResY: 1080,
    assBaseFontSize: 40,
    assOutline: 2,
    assLineGap: 2,
    assBottomReservePx: 60,
    assScrollArea: 0.4,
    assTopArea: 0.6,
    assBottomIgnoreReserve: true,
    assDropOverflow: true,
    lossyMarker: false,
  };
  const js = jsLite.exportLiteTextSync(records, "generic-ass", options);
  const gc = await wasmLite.exportLiteText(records, "generic-ass", { ...options, target: "wasm-gc" });
  const lin = await wasmLite.exportLiteText(records, "generic-ass", { ...options, target: "wasm" });
  expect(gc).toBe(js);
  expect(lin).toBe(js);
  expect(js).toContain("\\an2\\pos(960,1080)");

  const comments = records.map((r, i) => ({
    cid: i + 1,
    p: `1.00,${r.placement === LITE_PLACEMENT_TOP ? 5 : 4},16777215,u`,
    m: r.text,
  }));
  const bundle = await fullClient.importBytes(
    JSON.stringify({ count: comments.length, comments }),
    "ddplay-json",
    { seed: 1n },
  );
  const full = new TextDecoder().decode(
    await fullClient.export(
      bundle,
      "generic-ass",
      undefined,
      {
        config: toBinary(
          AssOptionsSchema,
          create(AssOptionsSchema, {
            playResX: 1920,
            playResY: 1080,
            baseFontSize: 40,
            fontSizeMode: 1,
            outline: 2,
            lineGap: 2,
            bottomReservePx: 60,
            scrollArea: 0.4,
            topArea: 0.6,
            bottomIgnoreReserve: true,
            maxDelayMs: 0,
            dropOverflow: true,
            includeRaw: false,
          }),
        ),
      },
    ),
  );
  expect(full).toBe(js);
});

test("Lite generic-ass：assTopArea 继承 assScrollArea 且非有限值回退一致", async () => {
  const records: LiteRecord[] = Array.from({ length: 14 }, (_, i) => ({
    id: `t${i}`,
    positionMs: 1000,
    placement: LITE_PLACEMENT_TOP,
    colorRgb: 0xffffff,
    gradEndRgb: -1,
    likeCount: -1,
    fontSize: 40,
    opacity: -1,
    sendTime: 0,
    author: "u",
    text: `top-${i}`,
  }));
  const base = {
    assPlayResX: 1920,
    assPlayResY: 1080,
    assBaseFontSize: 40,
    assOutline: 2,
    assLineGap: 2,
    assBottomReservePx: 60,
    assScrollArea: 0.4,
    assDropOverflow: true,
    lossyMarker: false,
  };
  const inherited = jsLite.exportLiteTextSync(records, "generic-ass", base);
  const topYs = [...inherited.matchAll(/\\an8\\pos\(960,(\d+)\)/g)].map((m) => Number(m[1]));
  expect(topYs.length).toBeGreaterThan(0);
  expect(topYs.length).toBeLessThan(14);
  expect(topYs.every((y) => y + 44 <= 432)).toBe(true);

  // 序列化 "Infinity"/"NaN" 会被引擎解析为 0.0，同样落到继承分支
  expect(jsLite.exportLiteTextSync(records, "generic-ass", { ...base, assTopArea: Number("1e400") })).toBe(inherited);
  expect(jsLite.exportLiteTextSync(records, "generic-ass", { ...base, assTopArea: Number.NaN })).toBe(inherited);

  // 原始选项字节中 400 位 9 会让 parse_f64_bytes 累加溢出为 +Inf，须与 Full 回退一致
  const assExporter = jsLite.liteAllExporters.find((e) => e.id === "dan_any.adapter.generic-ass")!;
  const rawOpts = (key: string, value: string) =>
    enc.encode(`${new TextDecoder().decode(encodeLiteExportOptions(base))}\n${key}=${value}`);
  const infTop = new TextDecoder().decode(
    assExporter.exportRecords(records, rawOpts("ass_top_area", "9".repeat(400))),
  );
  expect(infTop).toBe(inherited);
  const gc = await wasmLite.exportLiteText(records, "generic-ass", {
    ...base,
    assTopArea: Number("1e400"),
    target: "wasm-gc",
  });
  expect(gc).toBe(inherited);

  const comments = records.map((r, i) => ({
    cid: i + 1,
    p: "1.00,5,16777215,u",
    m: r.text,
  }));
  const fullBundle = await fullClient.importBytes(
    JSON.stringify({ count: comments.length, comments }),
    "ddplay-json",
    { seed: 1n },
  );
  const full = new TextDecoder().decode(
    await fullClient.export(fullBundle, "generic-ass", undefined, {
      config: toBinary(
        AssOptionsSchema,
        create(AssOptionsSchema, {
          playResX: 1920,
          playResY: 1080,
          baseFontSize: 40,
          fontSizeMode: 1,
          outline: 2,
          lineGap: 2,
          bottomReservePx: 60,
          scrollArea: 0.4,
          topArea: Number.POSITIVE_INFINITY,
          maxDelayMs: 0,
          dropOverflow: true,
          includeRaw: false,
        }),
      ),
    }),
  );
  expect(full).toBe(infTop);
});
