// import_seed：同一输入不同 seed → 不同 record id；相同 seed → 相同 id。
// seed 经 WholeImportConfig.importSeed 直接传给组件回调（无二进制分帧）。
import { test, expect } from "vite-plus/test";
import { fromBinary } from "@bufbuild/protobuf";
import { DanmakuBundleSchema } from "./gen/dan_any/v3/bundle_pb.js";
import { importOpen, importPush, importFinish, importPull, importClose, decodeResponse } from "./lib/abi.js";

const main = await import("../bindings/js/moonbit-dist/api.js");
const bili = await import("../bindings/js/moonbit-dist/exports/adapters/bili/xml/api.js");

const A = "dan_any.adapter.bili-xml";
// dmid（第 8 字段）为 0 时适配器改用 idp 生成 record id，因此 seed 会影响结果。
const XML = new TextEncoder().encode(
  '<i><chatid>42</chatid><d p="9.021,1,25,16777215,1516810212,0,f5b70f3d,0,10">seed test</d></i>',
);

function register() {
  (main as any).dan_any_register_component(A, (payload: Uint8Array, seed: bigint) =>
    bili.component_import(payload, seed as never));
}

/** 导入同一份 XML，返回 record id 列表。 */
function importWithSeed(seed: bigint): string[] {
  const opened = decodeResponse(main.dan_any_js_process(
    importOpen({ adapterId: A, totalBytes: BigInt(XML.length), importSeed: seed })));
  const handle = opened.payload.case === "sessionOpen" ? opened.payload.value.handle : 0;
  expect(handle).toBeGreaterThan(0);
  main.dan_any_js_process(importPush(handle, XML));
  main.dan_any_js_process(importFinish(handle));
  const parts: Uint8Array[] = [];
  while (true) {
    const pulled = decodeResponse(main.dan_any_js_process(importPull(handle, 0)));
    const part = pulled.payload.case === "sessionPull" ? pulled.payload.value.output : new Uint8Array(0);
    if (part.length === 0) break;
    parts.push(part);
  }
  main.dan_any_js_process(importClose(handle));
  const total = parts.reduce((n, p) => n + p.length, 0);
  const out = new Uint8Array(total);
  let off = 0;
  for (const p of parts) { out.set(p, off); off += p.length; }
  return fromBinary(DanmakuBundleSchema, out).records.map((r) => r.id);
}

test("importSeed 1 与 seed 2 产出不同 record id", () => {
  register();
  const ids1 = importWithSeed(1n);
  const ids2 = importWithSeed(2n);
  expect(ids1.length).toBeGreaterThan(0);
  expect(ids1.length).toBe(ids2.length);
  expect(ids1).not.toEqual(ids2);
});

test("相同 importSeed 两次导入产出相同 record id", () => {
  register();
  const a = importWithSeed(7n);
  const b = importWithSeed(7n);
  expect(a.length).toBeGreaterThan(0);
  expect(a).toEqual(b);
});
