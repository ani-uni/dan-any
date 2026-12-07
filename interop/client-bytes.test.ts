// 字节路径与合并进度：JS / WASM 两个 npm 包同形验证。
import { test, expect } from "vite-plus/test";
import { create, toBinary, fromBinary } from "@bufbuild/protobuf";
import { ImportBatchSchema, BlobAttachmentSchema } from "./gen/dan_any/v3/bundle_pb.js";
import {
  DanmakuRecordSchema,
  DanmakuSchema,
  DanmakuTimeSchema,
} from "./gen/dan_any/v3/danmaku_pb.js";
import { DanmakuContentSchema } from "./gen/dan_any/v3/content_pb.js";
import { OriginRecordSchema, OriginLinkSchema, OriginAttachmentSchema, RawBlobRefSchema } from "./gen/dan_any/v3/provenance_pb.js";

const jsPkg = await import("../bindings/js/dist/index.js");
const wasmPkg = await import("../bindings/wasm/dist/index.js");
const bili = await import("../bindings/js/moonbit-dist/exports/adapters/bili/xml/api.js");

const jsClient = jsPkg.createClient();
const wasmClient = await wasmPkg.createClient();
const clients = [jsClient, wasmClient] as const;

const A = "dan_any.adapter.bili-xml";

function registerBili(client: any) {
  client.registerAdapterComponent(A, (payload: Uint8Array) => {
    const view = new DataView(payload.buffer, payload.byteOffset, payload.byteLength);
    const idLen = view.getUint32(0, false);
    return bili.component_import(
      payload.subarray(4 + idLen + 8),
      view.getBigUint64(4 + idLen, false) as never,
    );
  });
}
registerBili(jsClient);
registerBili(wasmClient);

const xml = (text: string) =>
  `<i><chatid>42</chatid><d p="9.021,1,25,16777215,1516810212,0,f5b70f3d,0,10">${text}</d></i>`;

function mkRecord(id: string, text: string, digestFill: number) {
  return create(DanmakuRecordSchema, {
    id,
    data: create(DanmakuSchema, {
      time: create(DanmakuTimeSchema, { positionMs: 1000 }),
      content: create(DanmakuContentSchema, {
        body: { case: "text", value: text },
      }),
    }),
    contentDigest: { algorithm: "sha256", value: new Uint8Array(32).fill(digestFill) },
  });
}

function mkBatch(records: ReturnType<typeof mkRecord>[]) {
  return toBinary(ImportBatchSchema, create(ImportBatchSchema, { records }));
}

test("client.importBytes：与 import 解码再编码逐字节一致", async () => {
  for (const client of clients) {
    const bytes = await client.importBytes(xml("same content"), A, { codecHint: "none", seed: 5n });
    const batch = await client.import(xml("same content"), A, { codecHint: "none", seed: 5n });
    expect(Array.from(bytes)).toEqual(Array.from(toBinary(ImportBatchSchema, batch)));
  }
});

test("client.batchSummary：计数与 position 范围与解码对象一致", async () => {
  for (const client of clients) {
    const input = xml("same content");
    const bytes = await client.importBytes(input, A, { codecHint: "none", seed: 5n });
    const batch = await client.import(input, A, { codecHint: "none", seed: 5n });
    const summary = client.batchSummary(bytes);
    expect(summary.records).toBe(batch.records.length);
    expect(summary.origins).toBe(batch.origins.length);
    expect(summary.links).toBe(batch.originLinks.length);
    expect(summary.attachments).toBe(batch.attachments.length);
    // 默认快速路径不扫 position。
    expect(summary.minPositionMs).toBeUndefined();
    expect(summary.maxPositionMs).toBeUndefined();
    const ranged = client.batchSummary(bytes, { include: ["position"] });
    expect(ranged.recordsWithoutPosition).toBe(0);
    const positions = batch.records.map((r) => r.data?.time?.positionMs ?? 0);
    const min = Math.min(...positions);
    const max = Math.max(...positions);
    expect(ranged.minPositionMs).toBe(min);
    expect(ranged.maxPositionMs).toBe(max);
  }
});

test("client.projectBatch：空 mask 逐字节不变，records-only 去掉来源/附件", async () => {
  for (const client of clients) {
    const bytes = await client.importBytes(xml("same content"), A, { codecHint: "none", seed: 5n });
    const same = client.projectBatch(bytes, {});
    expect(Array.from(same)).toEqual(Array.from(bytes));
    const recordsOnly = client.projectBatch(bytes, { topLevelFields: [1] });
    const summary = client.batchSummary(recordsOnly);
    const original = client.batchSummary(bytes);
    expect(summary.records).toBe(original.records);
    expect(summary.origins).toBe(0);
    expect(summary.attachments).toBe(0);
    const idsOnly = client.projectBatch(bytes, { topLevelFields: [1], recordFields: [1] });
    const idSummary = client.batchSummary(idsOnly, { include: ["position"] });
    expect(idSummary.records).toBe(original.records);
    expect(idSummary.recordsWithoutPosition).toBe(original.records);
  }
});

test("client.merge：onProgress 按输入批次报真实百分比，结果不变", () => {
  const batches = [
    mkBatch([mkRecord("p1", "one", 1)]),
    mkBatch([mkRecord("p2", "two", 2)]),
    mkBatch([mkRecord("p3", "three", 3)]),
  ];
  for (const client of clients) {
    const expected = client.merge(batches);
    const events: Array<{ processed: number; total: number }> = [];
    const merged = client.merge(batches, {
      progressStepUnits: 1,
      onProgress: (p) => events.push({ processed: p.processed, total: p.total }),
    });
    expect(merged.records.map((r) => r.id)).toEqual(expected.records.map((r) => r.id));
    expect(events.length).toBeGreaterThanOrEqual(2);
    expect(events[events.length - 1]).toEqual({ processed: 3, total: 3 });
    for (let i = 1; i < events.length; i++) {
      expect(events[i].processed).toBeGreaterThanOrEqual(events[i - 1].processed);
    }
  }
});

test("client.detect：filename 提示把更可能的 adapter 排前", async () => {
  const client = jsPkg.createClient();
  const mk = (id: string, platform: string, carrier: string) => ({
    component_info: () => new TextEncoder().encode(`${id}|${platform}|${carrier}`),
    component_detect: () => 1,
    component_import: () => new Uint8Array(0),
  });
  const aaa = client.registerComponentModule(
    "dan_any.adapter.aaa-json",
    mk("dan_any.adapter.aaa-json", "aaa", "json"),
  );
  const zzz = client.registerComponentModule(
    "dan_any.adapter.zzz-json",
    mk("dan_any.adapter.zzz-json", "zzz", "json"),
  );
  // 注册/传入顺序 aaa 在前；文件名 zzz.json 应让 zzz 先试并命中。
  const result = await client.detect("{}", {
    adapters: [aaa, zzz],
    filename: "zzz.json",
    codecHint: "none",
  });
  expect(result.candidates[0]?.adapterId).toBe("dan_any.adapter.zzz-json");
});

test("client.merge：分片路径的 id 冲突同样抛错并带 id", () => {
  const a = mkBatch([mkRecord("clash", "a", 1)]);
  const b = mkBatch([mkRecord("clash", "b", 2)]);
  for (const client of clients) {
    expect(() =>
      client.merge([a, b], { progressStepUnits: 1, onProgress: () => {} }),
    ).toThrow(/clash/);
  }
});

test("client.mergeBytes：与 merge 解码再编码逐字节一致", () => {
  const batches = [
    mkBatch([mkRecord("m1", "one", 1)]),
    mkBatch([mkRecord("m2", "two", 2)]),
  ];
  for (const client of clients) {
    const bytes = client.mergeBytes(batches);
    expect(Array.from(bytes)).toEqual(
      Array.from(toBinary(ImportBatchSchema, client.merge(batches))),
    );
  }
});

test("client.splitBatch：recordsOnly 只含 records；fullMetadata 按引用保留 links/origins/attachments", () => {
  const sha0 = new Uint8Array(32).fill(1);
  const sha1 = new Uint8Array(32).fill(2);
  const origin = (id: string) => create(OriginRecordSchema, {
    id, platform: "test", adapterId: "dan_any.adapter.test",
  });
  const link = (recordId: string, originId: string, sha: Uint8Array) => create(OriginLinkSchema, {
    recordId,
    origins: [create(OriginAttachmentSchema, {
      originId,
      raw: create(RawBlobRefSchema, { sha256: sha }),
    })],
  });
  const batch = create(ImportBatchSchema, {
    records: [mkRecord("r0", "zero", 10), mkRecord("r1", "one", 11)],
    origins: [origin("o0"), origin("o1")],
    originLinks: [link("r0", "o0", sha0), link("r1", "o1", sha1)],
    attachments: [
      create(BlobAttachmentSchema, { sha256: sha0, data: new Uint8Array([1]) }),
      create(BlobAttachmentSchema, { sha256: sha1, data: new Uint8Array([2]) }),
    ],
  });
  const bytes = toBinary(ImportBatchSchema, batch);
  for (const client of clients) {
    const only = client.splitBatch(bytes, { recordsPerChunk: 1 });
    expect(only.length).toBe(2);
    expect(client.batchSummary(only[0]!).records).toBe(1);
    expect(client.batchSummary(only[0]!).origins).toBe(0);
    const full = client.splitBatch(bytes, { recordsPerChunk: 1, mode: "fullMetadata" });
    expect(full.length).toBe(2);
    const c0 = fromBinary(ImportBatchSchema, full[0]!);
    const c1 = fromBinary(ImportBatchSchema, full[1]!);
    for (const [chunk, rid, oid, sha] of [
      [c0, "r0", "o0", sha0],
      [c1, "r1", "o1", sha1],
    ] as const) {
      expect(chunk.records.map((r) => r.id)).toEqual([rid]);
      expect(chunk.originLinks.map((l) => l.recordId)).toEqual([rid]);
      expect(chunk.origins.map((o) => o.id)).toEqual([oid]);
      expect(chunk.attachments.map((a) => Array.from(a.sha256))).toEqual([Array.from(sha)]);
    }
  }
});

test("client.projectBatch：linkFields 只保留 record_id", async () => {
  for (const client of clients) {
    const bytes = await client.importBytes(xml("same content"), A, { codecHint: "none", seed: 5n });
    const projected = client.projectBatch(bytes, { topLevelFields: [3], linkFields: [1] });
    const decoded = fromBinary(ImportBatchSchema, projected);
    for (const link of decoded.originLinks) {
      expect(link.origins.length).toBe(0);
    }
  }
});

test("client.batchSummary：include advanced/authors 只在请求时填充", async () => {
  for (const client of clients) {
    const bytes = await client.importBytes(xml("same content"), A, { codecHint: "none", seed: 5n });
    const plain = client.batchSummary(bytes);
    const full = client.batchSummary(bytes, { include: ["advanced", "authors"] });
    expect(plain.advancedRecords).toBe(0);
    expect(typeof full.advancedRecords).toBe("number");
    expect(typeof full.distinctAuthors).toBe("number");
  }
});

test("client.import：onProgress 走导入 job 框架，结果与无进度一致", async () => {
  const rows = Array.from({ length: 400 }, (_, i) => [1 + i / 10, 0, 16777215, "a", `m${i}`]);
  const input = new TextEncoder().encode(JSON.stringify({ code: 0, data: rows }));
  for (const client of clients) {
    const plain = await client.import(input, A, { codecHint: "none" });
    const bytes = await client.importBytes(input, A, {
      codecHint: "none",
      onProgress: () => {},
    });
    expect(Array.from(bytes)).toEqual(Array.from(toBinary(ImportBatchSchema, plain)));
  }
});
