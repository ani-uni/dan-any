// 协同让出：可分片导出在单次调用内把进度交回宿主（WASM 与 JS 同一客户端循环）。
import { test, expect } from "vite-plus/test";
import { create, toBinary, fromBinary } from "@bufbuild/protobuf";
import { Op, RequestSchema, ResponseSchema } from "./gen/dan_any/abi/v1/abi_pb.js";
import { ProgressOperation, ProgressPhase } from "../bindings/js/dist/gen/dan_any/abi/v1/progress_pb.js";
import { HeatmapConfigSchema } from "../bindings/js/dist/gen/dan_any/v3/analytics_pb.js";
import { DetaoluConfigSchema } from "../bindings/js/dist/gen/dan_any/v3/detaolu_pb.js";

const jsPkg = await import("../bindings/js/dist/index.js");
const wasmPkg = await import("../bindings/wasm/dist/index.js");

const A = "dan_any.adapter.dplayer-json";
const T = "dan_any.transformer.dplayer-json";
const REGS = [
  {
    id: A,
    platform: "dplayer",
    carrier: "json",
    canDetect: true,
    canImport: true,
    canExport: true,
    detectComponentId: A,
    exportComponentId: T,
  },
];

function sample(n: number): Uint8Array {
  const rows = Array.from({ length: n }, (_, i) => [1 + i / 100, 0, 16777215, "a", `m${i}`]);
  return new TextEncoder().encode(JSON.stringify({ code: 0, data: rows }));
}

async function makeClient(kind: "js" | "gc" | "linear") {
  if (kind === "js") {
    const client = jsPkg.createClient();
    const sub = await import("../bindings/js/dist/exports/adapters/dplayer/json/index.js");
    client.registerComponentModule(A, sub.component);
    const { allPluginComponents } = await import("../bindings/js/dist/exports/plugins/all/index.js");
    for (const [id, component] of Object.entries(allPluginComponents)) {
      client.registerPluginModule(id, component);
    }
    return client;
  }
  return wasmPkg.createClient({ target: kind === "gc" ? "wasm-gc" : "wasm" });
}

for (const kind of ["js", "gc", "linear"] as const) {
  test(`${kind}：可分片导出按预算让出，中间进度单调且产物逐字节不变`, async () => {
    const client = await makeClient(kind);
    const batch = await client.import(sample(1000), A, { adapters: REGS, codecHint: "none" });
    const plain = client.export(batch, T, REGS);
    const events: Array<{ processed: number; total: number; phase?: number }> = [];
    const out = client.export(batch, T, REGS, {
      progressStepUnits: 100,
      onProgress: (p: any) =>
        events.push({ processed: p.processed, total: p.total, phase: p.state?.phase }),
    });
    expect(Buffer.from(out).equals(Buffer.from(plain))).toBe(true);
    expect(events.length).toBeGreaterThanOrEqual(3);
    expect(events[events.length - 1]!.processed).toBe(1000);
    for (let i = 1; i < events.length; i++) {
      expect(events[i]!.processed).toBeGreaterThan(events[i - 1]!.processed);
    }
    // 让出发生在记录循环里：阶段是 SERIALIZE（导出操作）。
    expect(events[0]!.phase).toBe(ProgressPhase.SERIALIZE);
  });
}

test("不传 onProgress 时不分片：没有进度事件，产物与分片路径一致", async () => {
  const client = await wasmPkg.createClient({ target: "wasm-gc" });
  const batch = await client.import(sample(300), A, { adapters: REGS, codecHint: "none" });
  const events: unknown[] = [];
  const out = client.export(batch, T, REGS);
  expect(out.length).toBeGreaterThan(0);
  expect(events.length).toBe(0);
  const job = client.export(batch, T, REGS, {
    progressStepUnits: 50,
    onProgress: (p: any) => events.push(p),
  });
  expect(Buffer.from(out).equals(Buffer.from(job))).toBe(true);
});

test("OP_JOB_ABORT 之后同一句柄不可再用", async () => {
  const client = await wasmPkg.createClient({ target: "wasm-gc" });
  const batch = await client.import(sample(500), A, { adapters: REGS, codecHint: "none" });
  const body = toBinary(jsPkg.v3.ImportBatchSchema, batch);
  const idBytes = new TextEncoder().encode(T);
  const frame = new Uint8Array(4 + idBytes.length + 8 + body.length);
  const view = new DataView(frame.buffer);
  view.setUint32(0, idBytes.length, false);
  frame.set(idBytes, 4);
  view.setBigUint64(4 + idBytes.length, 0n, false);
  frame.set(body, 4 + idBytes.length + 8);
  const start = fromBinary(
    ResponseSchema,
    client.process(
      toBinary(
        RequestSchema,
        create(RequestSchema, {
          wantProgress: true,
          op: Op.COMPONENT_CALL,
          componentId: T,
          componentPayload: frame,
          jobBudgetUnits: 50,
        }),
      ),
    ),
  );
  expect(start.status).toBe(2);
  expect(start.jobHandle).toBeGreaterThan(0);
  expect(start.progressState?.operation).toBe(ProgressOperation.EXPORT);
  expect(start.progressState?.resumable).toBe(true);

  const abort = fromBinary(
    ResponseSchema,
    client.process(
      toBinary(RequestSchema, create(RequestSchema, { op: Op.JOB_ABORT, jobHandle: start.jobHandle })),
    ),
  );
  expect(abort.status).toBe(0);

  const again = fromBinary(
    ResponseSchema,
    client.process(
      toBinary(
        RequestSchema,
        create(RequestSchema, {
          op: Op.JOB_STEP,
          jobHandle: start.jobHandle,
          jobBudgetUnits: 50,
        }),
      ),
    ),
  );
  expect(again.status).toBe(-4);
});

test("progressStepUnits 缺省为 auto：大批次自动放大步长", async () => {
  const client = await wasmPkg.createClient({ target: "wasm-gc" });
  const batch = await client.import(sample(24000), A, { adapters: REGS, codecHint: "none" });
  const auto: number[] = [];
  const fixed: number[] = [];
  client.export(batch, T, REGS, { onProgress: (p: any) => auto.push(p.processed) });
  client.export(batch, T, REGS, {
    progressStepUnits: 100,
    onProgress: (p: any) => fixed.push(p.processed),
  });
  expect(auto.length).toBeGreaterThan(2);
  expect(auto.length).toBeLessThan(fixed.length);
}, 20000);

test("插件分片：analytics heatmap 与 detaolu run 在 JS / wasm-gc 上都有中间进度且结果一致", async () => {
  const rows = Array.from({ length: 600 }, (_, i) => [1 + i / 100, 0, 16777215, "a", `m${i}`]);
  const json = new TextEncoder().encode(JSON.stringify({ code: 0, data: rows }));
  for (const kind of ["js", "gc"] as const) {
    const client = await makeClient(kind);
    const batch = await client.import(json, A, { adapters: REGS, codecHint: "none" });
    const batchBytes = toBinary(jsPkg.v3.ImportBatchSchema, batch);
    for (const [pluginId, method, configSchema] of [
      ["dan_any.plugin.analytics", "heatmap", HeatmapConfigSchema],
      ["dan_any.plugin.detaolu", "run", DetaoluConfigSchema],
    ] as const) {
      const config = toBinary(configSchema, create(configSchema, {}));
      const plain = client.plugin(pluginId, method, config, batchBytes);
      const events: number[] = [];
      const chunked = client.plugin(pluginId, method, config, batchBytes, {
        progressStepUnits: 50,
        onProgress: (p: any) => events.push(p.processed),
      });
      expect(Buffer.from(chunked.report).equals(Buffer.from(plain.report))).toBe(true);
      expect(Buffer.from(chunked.batch).equals(Buffer.from(plain.batch))).toBe(true);
      expect(events.length).toBeGreaterThanOrEqual(3);
      for (let i = 1; i < events.length; i++) {
        expect(events[i]!).toBeGreaterThanOrEqual(events[i - 1]!);
      }
    }
  }
});
