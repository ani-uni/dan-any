// P2 client parity：平台 JSON（dplayer / ddplay / danuni v2）的 BATCH 导入走逐 item 单遍，且与 Whole 兜底一致。
import { test, expect } from "vite-plus/test";
import { create, toBinary, fromBinary } from "@bufbuild/protobuf";
import { ImportBatchSchema } from "./gen/dan_any/v3/bundle_pb.js";
import { ProgressPhase } from "../bindings/js/dist/gen/dan_any/abi/v1/progress_pb.js";

const jsPkg = await import("../bindings/js/dist/index.js");
const wasmPkg = await import("../bindings/wasm/dist/index.js");
const dplayerSub = await import("../bindings/js/dist/exports/adapters/dplayer/json/index.js");
const ddplaySub = await import("../bindings/js/dist/exports/adapters/ddplay/json/index.js");
const danuniV2Sub = await import("../bindings/js/dist/exports/adapters/danuni/v2-json/index.js");

const DPLAYER = "dan_any.adapter.dplayer-json";
const DDPLAY = "dan_any.adapter.ddplay-json";
const DANUNI_V2 = "dan_any.adapter.danuni-v2-json";

const DPLAYER_JSON = new TextEncoder().encode(
  '{"code":0,"dan_any":{},"danuni":{"meassage":"m","version":"v","data":"d"},"data":[' +
    '[1.0,0,16777215,"a","one"],' +
    '[2.5,1,16711680,"b","two"],' +
    '[3.0,2,255,"c","three"],' +
    '[4.0,3,16777215,"d","unknown type"],' +
    '[5.0,0,16777215,"e",""],' +
    '[6.0,0,16777215,"f","six","","EXTRA"],' +
    '["bad"]' +
    ']}',
);
const DDPLAY_JSON = new TextEncoder().encode(
  '{"count":6,"dan_any":{},"danuni":{"meassage":"m","version":"v","data":"d"},"comments":[' +
    '{"cid":1,"p":"1.00,1,16777215,uid1","m":"one"},' +
    '{"cid":2,"p":"2.00,4,16711680,uid2","m":"two"},' +
    '{"cid":3,"p":"3.00,5,255,uid3","m":"three"},' +
    '{"cid":"","p":"4.00,6,16777215,uid4","m":"four"},' +
    '{"cid":5,"p":"bad","m":"bad"},' +
    '{"cid":6,"p":"5.00,1,16777215,uid6,e1,e2","m":"extra"}' +
    ']}',
);
const DANUNI_V2_JSON = new TextEncoder().encode(
  '[' +
    '{"SOID":"100@bili","progress":65000,"mode":0,"fontsize":25,"color":16777215,"senderID":"u1@bili","content":"one","ctime":"2023-01-01T12:00:00.000Z","weight":8,"pool":1,"attr":["Protect"],"platform":"bili","extra":{"danuni":{"merge":{"count":2}}},"DMID":"d1"},' +
    '{"SOID":"100@bili","progress":120000,"mode":4,"fontsize":25,"color":255,"senderID":"u2@bili","content":"two","DMID":"d2"},' +
    '{"SOID":"100@bili","progress":180000,"mode":1,"fontsize":25,"color":16711680,"senderID":"u3@bili","content":"three"}' +
    ']',
);

function reg(id: string): any {
  const platform = id.includes("dplayer") ? "dplayer" : id.includes("ddplay") ? "ddplay" : "danuni";
  return { id, platform, carrier: "json", canDetect: true, canImport: true, componentId: id };
}

function wholeReference(sub: any, bytes: Uint8Array): Uint8Array {
  const ref = fromBinary(ImportBatchSchema, sub.component.component_import!(bytes));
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

for (const [name, adapterId, bytes, sub] of [
  ["dplayer", DPLAYER, DPLAYER_JSON, dplayerSub],
  ["ddplay", DDPLAY, DDPLAY_JSON, ddplaySub],
  ["danuni-v2", DANUNI_V2, DANUNI_V2_JSON, danuniV2Sub],
] as const) {
  for (const backend of ["js", "wasm"] as const) {
    test(`${name} ${backend} client.importBatch(BATCH) 与 Whole 兜底逐字段一致`, async () => {
      const client = backend === "js"
        ? jsPkg.createClient()
        : await wasmPkg.createClient();
      const phases: number[] = [];
      const batch = await client.importBatch(bytes, adapterId, {
        adapters: [reg(adapterId)],
        codecHint: "none",
        chunkSize: 32,
        createdAtMs: 0n,
        onProgress: (p: any) => {
          if (p.state) phases.push(p.state.phase);
        },
      });
      const got = toBinary(ImportBatchSchema, batch);
      const expected = wholeReference(sub, bytes);
      expect(Buffer.from(got).equals(Buffer.from(expected))).toBe(true);
      expect(phases).toContain(ProgressPhase.PARSE);
      expect(client.progress()?.phase).toBe(ProgressPhase.DONE);
    });
  }
}
