// P1b：client.importBatch(BATCH) 走 ABI 注册的逐 item 单遍解析，与 Whole 兜底逐字段一致。
import { test, expect } from "vite-plus/test";
import { create, toBinary, fromBinary } from "@bufbuild/protobuf";
import { ImportBatchSchema } from "./gen/dan_any/v3/bundle_pb.js";
import { ProgressPhase } from "../bindings/js/dist/gen/dan_any/abi/v1/progress_pb.js";

const jsPkg = await import("../bindings/js/dist/index.js");
const wasmPkg = await import("../bindings/wasm/dist/index.js");
const bili = await import("../bindings/js/dist/exports/adapters/bili/xml/index.js");

const A = "dan_any.adapter.bili-xml";
const REG = {
  id: A,
  platform: "bili",
  carrier: "xml",
  canDetect: true,
  canImport: true,
  componentId: A,
};
const XML = new TextEncoder().encode(
  '<?xml version="1.0" encoding="UTF-8"?><i>' +
    "<chatserver>chat.bilibili.com</chatserver><chatid>42</chatid>" +
    '<dan_any client="dan-any" impl="mbt" version="0.1.0" transformer="t" transformer_version="1"/>' +
    '<d p="1.000,1,25,16777215,1700000000,0,user-1,1001,10">普通 &amp; 文本</d>' +
    '<d p="2.500,4,18,16711680,1700000001,1,user-2,1002">底部</d>' +
    '<d p="3.000,7,25,255,1700000002,2,user-3,1003">{"x":1}</d>' +
    '<d p="4.000,1,25,16777215,1700000003,0,">无 dmid</d>' +
    "</i>",
);

/** Whole 兜底参考：子路径 component_import 的整块解析结果（去掉源附件）。 */
function wholeReference(): Uint8Array {
  const ref = fromBinary(ImportBatchSchema, bili.component.component_import!(XML));
  return toBinary(
    ImportBatchSchema,
    create(ImportBatchSchema, {
      records: ref.records,
      origins: ref.origins,
      originLinks: ref.originLinks,
      attachments: [],
      preservation: ref.preservation,
      weightSignals: ref.weightSignals,
      relations: ref.relations,
      mergeGroups: ref.mergeGroups,
      dedupeReport: ref.dedupeReport,
    }),
  );
}

for (const backend of ["js", "wasm"] as const) {
  test(`${backend} client.importBatch(BATCH) 走逐 item 单遍，与 Whole 兜底逐字段一致`, async () => {
    const client = backend === "js"
      ? jsPkg.createClient()
      : await wasmPkg.createClient();
    const phases: number[] = [];
    const batch = await client.importBatch(XML, A, {
      adapters: [REG],
      codecHint: "none",
      chunkSize: 64,
      createdAtMs: 0n,
      onProgress: (p: any) => {
        if (p.state) phases.push(p.state.phase);
      },
    });
    const got = toBinary(ImportBatchSchema, batch);
    const expected = wholeReference();
    expect(Buffer.from(got).equals(Buffer.from(expected))).toBe(true);
    // 解析进度：push 阶段已进入 PARSE（不是 finish 后才有）。
    expect(phases).toContain(ProgressPhase.PARSE);
    expect(client.progress()?.phase).toBe(ProgressPhase.DONE);
  });
}

test("js / wasm 两个 client 的 streaming importBatch 逐字节一致", async () => {
  const js = jsPkg.createClient();
  const w = await wasmPkg.createClient();
  const opts = { codecHint: "none" as const, chunkSize: 64, createdAtMs: 0n };
  const jb = await js.importBatch(XML, A, { ...opts, adapters: [REG] });
  const wb = await w.importBatch(XML, A, { ...opts, adapters: [REG] });
  expect(
    Buffer.from(toBinary(ImportBatchSchema, jb)).equals(
      Buffer.from(toBinary(ImportBatchSchema, wb)),
    ),
  ).toBe(true);
});
