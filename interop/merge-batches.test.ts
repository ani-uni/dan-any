// Task 5：OP_MERGE_BATCHES 分发（复用 core api.merge_batches）。
// 公共 client 尚无 merge 方法（Task 8），这里直接用编码后的 Request 调用 ABI。
import { test, expect } from "vite-plus/test";
import { create, toBinary, fromBinary } from "@bufbuild/protobuf";
import { RequestSchema, ResponseSchema, Op } from "./gen/dan_any/abi/v1/abi_pb.js";
import { ImportBatchSchema } from "./gen/dan_any/v3/bundle_pb.js";
import {
  DanmakuRecordSchema,
  DanmakuSchema,
  DanmakuTimeSchema,
} from "./gen/dan_any/v3/danmaku_pb.js";
import { DanmakuContentSchema } from "./gen/dan_any/v3/content_pb.js";

const main = await import("../bindings/js/moonbit-dist/api.js");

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

function merge(batches: Uint8Array[], dedupe = false) {
  const request = toBinary(
    RequestSchema,
    create(RequestSchema, {
      op: Op.MERGE_BATCHES,
      mergeBatchBytes: batches,
      mergeDedupe: dedupe,
    }),
  );
  return fromBinary(ResponseSchema, (main as any).dan_any_js_process(request));
}

test("OP_MERGE_BATCHES：不同 id 的两批按输入顺序合并", () => {
  const a = mkBatch([mkRecord("r1", "one", 1), mkRecord("r2", "two", 2)]);
  const b = mkBatch([mkRecord("r3", "three", 3)]);
  const resp = merge([a, b]);
  expect(resp.status).toBe(0);
  const merged = fromBinary(ImportBatchSchema, resp.batch!);
  expect(merged.records.map((r) => r.id)).toEqual(["r1", "r2", "r3"]);
});

test("OP_MERGE_BATCHES：同 id 同 digest 去重保留一条", () => {
  const a = mkBatch([mkRecord("dup", "same", 9)]);
  const b = mkBatch([mkRecord("dup", "same", 9)]);
  const resp = merge([a, b]);
  expect(resp.status).toBe(0);
  const merged = fromBinary(ImportBatchSchema, resp.batch!);
  expect(merged.records.length).toBe(1);
});

test("OP_MERGE_BATCHES：同 id 不同 digest → status -5 且带冲突 id", () => {
  const a = mkBatch([mkRecord("clash", "a", 1)]);
  const b = mkBatch([mkRecord("clash", "b", 2)]);
  const resp = merge([a, b]);
  expect(resp.status).toBe(-5);
  expect(resp.error ?? "").toContain("clash");
});

test("OP_MERGE_BATCHES：畸形 batch → status -2", () => {
  const bad = Uint8Array.from([0x4f]); // 非法 wire type
  const resp = merge([bad]);
  expect(resp.status).toBe(-2);
  expect(resp.error).toBeDefined();
});
