// Task 5/6：组件帧携带 import_seed，同一输入不同 seed → 不同 record id；相同 seed → 相同 id。
// 走真实生成的适配器包装层 + ABI 分发（OP_IMPORT_* 会话）。
import { test, expect } from "vite-plus/test";
import { create, toBinary, fromBinary } from "@bufbuild/protobuf";
import {
  RequestSchema,
  ResponseSchema,
  Op,
  ImportConfigSchema,
  ImportOutput,
  AdapterRegistrationSchema,
} from "./gen/dan_any/abi/v1/abi_pb.js";
import { ImportBatchSchema } from "./gen/dan_any/v3/bundle_pb.js";

const main = await import("../bindings/js/moonbit-dist/api.js");
const bili = await import("../bindings/js/moonbit-dist/exports/adapters/bili/xml/api.js");

const A = "dan_any.adapter.bili-xml";
// dmid（第 8 字段）为 0 时适配器改用 idp 生成 record id，因此 seed 会影响结果。
const XML = new TextEncoder().encode(
  '<i><chatid>42</chatid><d p="9.021,1,25,16777215,1516810212,0,f5b70f3d,0,10">seed test</d></i>',
);

// 宿主回调：新帧 u32_be(id_len)+id+u64_be(seed)+payload，把 seed 传给生成包装层。
function register() {
  (main as any).dan_any_register_component(A, (payload: Uint8Array) => {
    const view = new DataView(payload.buffer, payload.byteOffset, payload.byteLength);
    const idLen = view.getUint32(0, false);
    const seed = view.getBigUint64(4 + idLen, false);
    return bili.component_import(payload.subarray(4 + idLen + 8), seed as never);
  });
}

function registration() {
  return create(AdapterRegistrationSchema, {
    id: A,
    componentId: A,
    version: "3",
    platform: "bili",
    carrier: "xml",
    canDetect: true,
    canImport: true,
    detectComponentId: A,
  });
}

function process(fields: Record<string, unknown>) {
  return fromBinary(
    ResponseSchema,
    (main as any).dan_any_js_process(
      toBinary(RequestSchema, create(RequestSchema, fields as never)),
    ),
  );
}

/** 导入同一份 XML（BATCH 输出），返回 record id 列表。 */
function importWithSeed(seed: bigint): string[] {
  const reg = registration();
  const cfg = create(ImportConfigSchema, {
    adapterId: A,
    output: ImportOutput.BATCH,
    importSeed: seed,
  });
  const opened = process({
    op: Op.IMPORT_OPEN,
    importConfig: cfg,
    adapterRegistrations: [reg],
  });
  expect(opened.status).toBe(0);
  const handle = opened.importHandle!;
  expect(handle).toBeGreaterThan(0);

  const pushed = process({
    op: Op.IMPORT_PUSH,
    importHandle: handle,
    importChunk: XML,
  });
  expect(pushed.status).toBe(0);

  const finished = process({
    op: Op.IMPORT_FINISH,
    importHandle: handle,
    adapterRegistrations: [reg],
  });
  expect(finished.status).toBe(0);

  let out = new Uint8Array(0);
  while (true) {
    const pulled = process({
      op: Op.IMPORT_PULL,
      importHandle: handle,
      importMaxBytes: 0,
    });
    if (!pulled.importOutput || pulled.importOutput.length === 0) break;
    const part = pulled.importOutput;
    const merged = new Uint8Array(out.length + part.length);
    merged.set(out);
    merged.set(part, out.length);
    out = merged;
  }
  process({ op: Op.IMPORT_CLOSE, importHandle: handle });

  const batch = fromBinary(ImportBatchSchema, out);
  return batch.records.map((r) => r.id);
}

test("组件帧传 seed：seed 1 与 seed 2 产出不同 record id", () => {
  register();
  const ids1 = importWithSeed(1n);
  const ids2 = importWithSeed(2n);
  expect(ids1.length).toBeGreaterThan(0);
  expect(ids1.length).toBe(ids2.length);
  expect(ids1).not.toEqual(ids2);
});

test("组件帧传 seed：相同 seed 两次导入产出相同 record id", () => {
  register();
  const a = importWithSeed(7n);
  const b = importWithSeed(7n);
  expect(a.length).toBeGreaterThan(0);
  expect(a).toEqual(b);
});
