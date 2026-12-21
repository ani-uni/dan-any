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
import { LikeCountReportSchema } from "./gen/dan_any/v3/weight_formula_pb.js";
import {
  DmSegMobileReplySchema,
  DmWebViewReplySchema,
} from "./gen/compat/bilibili/dm/v1/dm_pb.js";
import * as jsLite from "../bindings/js/dist/lite.js";
import * as wasmLite from "../bindings/wasm/dist/lite.js";
import * as wasmFull from "../bindings/wasm/dist/index.js";

const enc = new TextEncoder();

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
  switch (p) {
    case 4: // PLACEMENT_BOTTOM
      return 4;
    case 3: // PLACEMENT_TOP
      return 5;
    case 2: // PLACEMENT_SCROLL_LTR
      return 6;
    default:
      return 1;
  }
}

function extractFullProjection(bundleBytes: Uint8Array): {
  count: number;
  items: {
    positionMs: number;
    placement: number;
    colorRgb: number;
    gradEndRgb: number;
    fontSize: number;
    sendTime: number;
    author: string;
    text: string;
    likeCount: number;
  }[];
} {
  // Run weight-formula extract_like_counts on the full bundle to compare like counts
  let likeMap = new Map<string, number>();
  try {
    const res = fullClient.plugin(
      "dan_any.plugin.weight-formula",
      "extract_like_counts",
      new Uint8Array(0),
      bundleBytes,
    );
    if (res.report && res.report.byteLength > 0) {
      const report = fromBinary(LikeCountReportSchema, res.report);
      for (const entry of report.entries) {
        likeMap.set(entry.recordId, Number(entry.likeCount));
      }
    }
  } catch {
    // ignore if plugin returns empty
  }
  const bundle: DanmakuBundle = fromBinary(DanmakuBundleSchema, bundleBytes);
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
      sendTime,
      author,
      text,
      likeCount,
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
    },
    {
      id: "1002",
      positionMs: 4200,
      placement: 5,
      colorRgb: 0x00ff00,
      gradEndRgb: -1,
      likeCount: 3,
      fontSize: 25,
      opacity: -1,
      sendTime: 1700000100,
      author: "user99",
      text: "top comment",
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
      if (f.likeCount >= 0) {
        expect(l.likeCount, `${entry.id}[${i}].likeCount`).toBe(f.likeCount);
      }
    }
  });
}

test("全 35 个可导出格式：exportLite 与 transcodeLite 产物均可被对应 Full 适配器重导入", async () => {
  const seed = buildSeedRecords();
  const srcBytes = jsLite.exportLiteSync(seed, "tencent-json");
  for (const entry of manifest.adapters.filter((a) => a.canExport)) {
    const outJs = jsLite.exportLiteSync(seed, entry.id);
    const outWasm = await wasmLite.exportLite(seed, entry.id, { target: "wasm-gc" });
    expect(outJs.byteLength, `${entry.id} js export`).toBeGreaterThan(0);
    expect(outWasm.byteLength, `${entry.id} wasm export`).toBeGreaterThan(0);

    // Re-import via Full adapter
    const fullRe = await fullClient.importBytes(outWasm, entry.id, { seed: 1n });
    const proj = extractFullProjection(fullRe);
    expect(proj.count, `${entry.id} full reimport count`).toBe(seed.length);
    expect(proj.items[0]!.text, `${entry.id} full reimport text`).toBe(seed[0]!.text);

    // Direct transcodeLite (tencent-json -> target)
    const transcoded = await wasmLite.transcodeLite(srcBytes, "tencent-json", entry.id, {
      target: "wasm-gc",
    });
    const fullTrans = await fullClient.importBytes(transcoded, entry.id, { seed: 1n });
    expect(extractFullProjection(fullTrans).count, `${entry.id} transcode count`).toBe(seed.length);
  }
});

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
