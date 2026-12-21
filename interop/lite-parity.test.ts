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
    opacity: i, colorRgb: 0x1122aa + i, placement: [1, 5, 4][i % 3]!,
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
      return 1;
    case "dan_any.adapter.hanjutv-json":
    case "dan_any.adapter.tencent-json":
    case "dan_any.adapter.tencent-pb":
      return mode === 5 ? 5 : 1;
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
    const encoded = id === "sohu-json"
      ? json.info.comments.map((r: { v: number }) => r.v)
      : json.data.danmu.map((r: { time: number }) => r.time);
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
