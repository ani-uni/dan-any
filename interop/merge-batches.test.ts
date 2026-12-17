// MergeBundles 分发（复用 core api.merge_bundles）。
// 直接编码 Request{mergeBundles} 调用 ABI，验证跨语言协议。
import { test, expect } from "vite-plus/test";
import { create, toBinary, fromBinary } from "@bufbuild/protobuf";
import { AbiStatus } from "./gen/dan_any/abi/v1/abi_pb.js";
import { DanmakuBundleSchema } from "./gen/dan_any/v3/bundle_pb.js";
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
import { mergeBundles, decodeResponse, bytesPayload } from "./lib/abi.js";

const main = await import("../bindings/js/moonbit-dist/api.js");

function mkRecord(id: string, text: string, digestFill: number) {
  return create(DanmakuRecordSchema, {
    id,
    data: create(DanmakuSchema, {
      time: create(DanmakuTimeSchema, { positionMs: 1000 }),
      content: create(DanmakuContentSchema, { body: { case: "text", value: text } }),
    }),
    contentDigest: { algorithm: "sha256", value: new Uint8Array(32).fill(digestFill) },
  });
}

function mkBundle(records: ReturnType<typeof mkRecord>[]) {
  return create(DanmakuBundleSchema, { records });
}

function mkBundleWithOrigin(record: ReturnType<typeof mkRecord>) {
  const originId = `origin-${record.id}`;
  return create(DanmakuBundleSchema, {
    records: [record],
    origins: [create(OriginRecordSchema, {
      id: originId, platform: "test", adapterId: "dan_any.adapter.test",
    })],
    originLinks: [create(OriginLinkSchema, {
      recordId: record.id,
      origins: [create(OriginAttachmentSchema, { originId })],
    })],
  });
}

function merge(bundles: Uint8Array[], dedupe = false) {
  return decodeResponse(main.dan_any_js_process(mergeBundles(bundles, dedupe)));
}

test("MergeBundles：不同 id 的两批按输入顺序合并", () => {
  const a = toBinary(DanmakuBundleSchema, mkBundle([mkRecord("r1", "one", 1), mkRecord("r2", "two", 2)]));
  const b = toBinary(DanmakuBundleSchema, mkBundle([mkRecord("r3", "three", 3)]));
  const resp = merge([a, b]);
  expect(resp.status).toBe(AbiStatus.OK);
  const merged = fromBinary(DanmakuBundleSchema, bytesPayload(resp));
  expect(merged.records.map((r) => r.id)).toEqual(["r1", "r2", "r3"]);
});

test("MergeBundles：同 id 同 digest 去重保留一条", () => {
  const a = toBinary(DanmakuBundleSchema, mkBundle([mkRecord("dup", "same", 9)]));
  const b = toBinary(DanmakuBundleSchema, mkBundle([mkRecord("dup", "same", 9)]));
  const merged = fromBinary(DanmakuBundleSchema, bytesPayload(merge([a, b])));
  expect(merged.records.length).toBe(1);
});

test("MergeBundles：同 id 不同 digest → CONVERT_ERROR 且带冲突 id", () => {
  const a = toBinary(DanmakuBundleSchema, mkBundle([mkRecord("clash", "a", 1)]));
  const b = toBinary(DanmakuBundleSchema, mkBundle([mkRecord("clash", "b", 2)]));
  const resp = merge([a, b]);
  expect(resp.status).toBe(AbiStatus.CONVERT_ERROR);
  expect(resp.error ?? "").toContain("clash");
});

test("MergeBundles：dedupe=true 转发 import_dedupe（内容键折叠一条）", () => {
  const a = toBinary(DanmakuBundleSchema, mkBundleWithOrigin(mkRecord("c1", "same", 9)));
  const b = toBinary(DanmakuBundleSchema, mkBundleWithOrigin(mkRecord("c2", "same", 9)));
  expect(fromBinary(DanmakuBundleSchema, bytesPayload(merge([a, b]))).records.length).toBe(2);
  expect(fromBinary(DanmakuBundleSchema, bytesPayload(merge([a, b], true))).records.length).toBe(1);
});

test("MergeBundles：畸形 bundle → BUNDLE_DECODE_ERROR", () => {
  const resp = merge([Uint8Array.from([0x4f])]);
  expect(resp.status).toBe(AbiStatus.BUNDLE_DECODE_ERROR);
  expect(resp.error).toBeDefined();
});
