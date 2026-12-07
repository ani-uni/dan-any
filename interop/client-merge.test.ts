// 公共 client.merge + import 自动文件哈希种子：JS / WASM 两个 npm 包同形验证。
import { test, expect } from "vite-plus/test";
import { create, toBinary } from "@bufbuild/protobuf";
import { ImportBatchSchema } from "./gen/dan_any/v3/bundle_pb.js";
import {
  DanmakuRecordSchema,
  DanmakuSchema,
  DanmakuTimeSchema,
} from "./gen/dan_any/v3/danmaku_pb.js";
import { DanmakuContentSchema } from "./gen/dan_any/v3/content_pb.js";
import {
  OriginRecordSchema,
  OriginLinkSchema,
  OriginAttachmentSchema,
} from "./gen/dan_any/v3/provenance_pb.js";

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
// WASM 包内置全部组件，注册是空操作；保留调用以确认不报错。
registerBili(jsClient);
registerBili(wasmClient);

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

/** 带来源关联的单记录 batch：无平台 ID，供 import_dedupe 的内容键兜底去重。 */
function mkBatchWithOrigin(record: ReturnType<typeof mkRecord>) {
  const originId = `origin-${record.id}`;
  return toBinary(
    ImportBatchSchema,
    create(ImportBatchSchema, {
      records: [record],
      origins: [
        create(OriginRecordSchema, {
          id: originId,
          platform: "test",
          adapterId: "dan_any.adapter.test",
        }),
      ],
      originLinks: [
        create(OriginLinkSchema, {
          recordId: record.id,
          origins: [create(OriginAttachmentSchema, { originId })],
        }),
      ],
    }),
  );
}

// p[7] = "0" → 适配器改用注入的 id provider，record id 由 import seed 决定。
const xml = (text: string) =>
  `<i><chatid>42</chatid><d p="9.021,1,25,16777215,1516810212,0,f5b70f3d,0,10">${text}</d></i>`;
const xmlSame = xml("same content");
const xmlOther = xml("other content");

async function importIds(
  client: (typeof clients)[number],
  input: string,
  options?: { seed?: bigint },
): Promise<string[]> {
  const batch = await client.import(input, A, { codecHint: "none", ...options });
  return batch.records.map((r) => r.id);
}

test("client.merge：两批合并为各批 record 数之和且保持输入顺序", () => {
  const a = mkBatch([mkRecord("r1", "one", 1), mkRecord("r2", "two", 2)]);
  const b = mkBatch([mkRecord("r3", "three", 3)]);
  for (const client of clients) {
    const merged = client.merge([a, b]);
    expect(merged.records.length).toBe(3);
    expect(merged.records.map((r) => r.id)).toEqual(["r1", "r2", "r3"]);
  }
});

test("client.merge：同 id 不同 digest → 抛错并带冲突 id", () => {
  const a = mkBatch([mkRecord("clash", "a", 1)]);
  const b = mkBatch([mkRecord("clash", "b", 2)]);
  for (const client of clients) {
    expect(() => client.merge([a, b])).toThrow(/clash/);
  }
});

test("client.merge：dedupe=true 折叠同内容、不同 id 的重复记录", () => {
  const a = mkBatchWithOrigin(mkRecord("c1", "same", 9));
  const b = mkBatchWithOrigin(mkRecord("c2", "same", 9));
  for (const client of clients) {
    expect(client.merge([a, b]).records.length).toBe(2);
    expect(client.merge([a, b], { dedupe: true }).records.length).toBe(1);
  }
});

test("client.import：相同输入字节 → 相同 record id（自动种子）", async () => {
  for (const client of clients) {
    const a = await importIds(client, xmlSame);
    const b = await importIds(client, xmlSame);
    expect(a.length).toBeGreaterThan(0);
    expect(a).toEqual(b);
  }
});

test("client.import：不同文件内容 → 不同 record id（自动种子各异）", async () => {
  for (const client of clients) {
    const a = await importIds(client, xmlSame);
    const b = await importIds(client, xmlOther);
    expect(a.length).toBeGreaterThan(0);
    expect(a).not.toEqual(b);
  }
});

test("client.import：显式 seed 覆盖字节哈希种子", async () => {
  for (const client of clients) {
    const a = await importIds(client, xmlSame, { seed: 5n });
    // 内容不同但显式 seed 相同 → 同一 provider 序列 → 相同 id。
    const b = await importIds(client, xmlOther, { seed: 5n });
    expect(a.length).toBeGreaterThan(0);
    expect(a).toEqual(b);
    // 显式 seed 不同 → 不同 id，说明覆盖生效。
    const c = await importIds(client, xmlSame, { seed: 6n });
    expect(a).not.toEqual(c);
  }
});
