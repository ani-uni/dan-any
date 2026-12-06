// ASS 行载体：client.importBatch(BATCH) 走逐行单遍解析，与 Whole 兜底逐字段一致。
import { test, expect } from "vite-plus/test";
import { create, toBinary, fromBinary } from "@bufbuild/protobuf";
import { ImportBatchSchema } from "./gen/dan_any/v3/bundle_pb.js";
import { ProgressPhase } from "../bindings/js/dist/gen/dan_any/abi/v1/progress_pb.js";

const jsPkg = await import("../bindings/js/dist/index.js");
const wasmPkg = await import("../bindings/wasm/dist/index.js");
const assSub = await import("../bindings/js/dist/exports/adapters/generic/ass/index.js");

const A = "dan_any.adapter.generic-ass";
const REG = { id: A, platform: "generic", carrier: "ass", canDetect: true, canImport: true, componentId: A };
const ASS = new TextEncoder().encode(
  "[Script Info]\nPlayResX: 1920\nPlayResY: 1080\n\n[V4+ Styles]\n" +
    "Format: Name, Fontname, Fontsize, PrimaryColour, SecondaryColour, OutlineColour, BackColour, Bold, Italic, Underline, StrikeOut, ScaleX, ScaleY, Spacing, Angle, BorderStyle, Outline, Shadow, Alignment, MarginL, MarginR, MarginV, Encoding\n" +
    "Style: Default,SimHei,25,&H00FFFFFF,&H00FFFFFF,&H00000000,&H00000000,0,0,0,0,100,100,0,0,1,2,0,7,0,0,0,0\n\n" +
    "[Events]\nFormat: Layer, Start, End, Style, Name, MarginL, MarginR, MarginV, Effect, Text\n" +
    "Dialogue: 0,0:00:01.00,0:00:09.00,Default,,0,0,0,,{\\an7}hello\n" +
    "Dialogue: 1,0:00:02.00,0:00:06.00,Default,alice,0,0,0,,{\\an8\\pos(960,50)}top\n" +
    "Dialogue: 1,0:00:03.00,0:00:07.00,Default,,0,0,0,,{\\an2\\pos(960,1000)}bottom\n",
);

function wholeReference(bytes: Uint8Array): Uint8Array {
  const ref = fromBinary(ImportBatchSchema, assSub.component.component_import!(bytes));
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
  test(`ASS ${backend} client.importBatch(BATCH) 与 Whole 兜底逐字段一致`, async () => {
    const client = backend === "js" ? jsPkg.createClient() : await wasmPkg.createClient();
    const phases: number[] = [];
    const batch = await client.importBatch(ASS, A, {
      adapters: [REG],
      codecHint: "none",
      chunkSize: 5,
      createdAtMs: 0n,
      onProgress: (p: any) => {
        if (p.state) phases.push(p.state.phase);
      },
    });
    const got = toBinary(ImportBatchSchema, batch);
    const expected = wholeReference(ASS);
    expect(Buffer.from(got).equals(Buffer.from(expected))).toBe(true);
    expect(phases).toContain(ProgressPhase.PARSE);
  });
}
