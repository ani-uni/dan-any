// 统一进度状态：JS / wasm-gc / 线性内存三个宿主读同一份定义。
// 覆盖：导入（流式阶段）、导出、插件、convert 转发；OP_PROGRESS_QUERY；裸 ABI 不带快照。
import { test, expect } from "vite-plus/test";
import { create, toBinary, fromBinary } from "@bufbuild/protobuf";
import { Op, RequestSchema, ResponseSchema } from "./gen/dan_any/abi/v1/abi_pb.js";
import {
  ProgressOperation,
  ProgressPhase,
  ProgressUnit,
} from "../bindings/js/dist/gen/dan_any/abi/v1/progress_pb.js";
import { HeatmapConfigSchema } from "../bindings/js/dist/gen/dan_any/v3/analytics_pb.js";

const jsPkg = await import("../bindings/js/dist/index.js");
const wasmPkg = await import("../bindings/wasm/dist/index.js");

const A = "dan_any.adapter.bili-xml";
const T = "dan_any.transformer.bili-xml";
const XML = new TextEncoder().encode(
  '<i><chatid>42</chatid><d p="9.021,1,25,16777215,1516810212,0,f5b70f3d,4210753616,10">progress a</d>' +
    '<d p="12.5,4,25,16777215,1516810213,0,f5b70f3d,4210753617,10">progress b</d></i>',
);
const REGS = [
  {
    id: A,
    platform: "bili",
    carrier: "xml",
    canDetect: true,
    canImport: true,
    canExport: true,
    detectComponentId: A,
    exportComponentId: T,
  },
];

/** 只比较跨宿主应当一致的部分（elapsed_ms / revision 每次运行都不同）。 */
function stable(state: any) {
  return {
    operation: state.operation,
    phase: state.phase,
    // phaseIndex 取决于该运行声明的 phasePlan 长度（JS 子路径与 WASM 全包计划不同），
    // DONE 语义一致即可；不把计划索引纳入跨宿主一致性断言。
    unit: state.unit,
    processed: state.processed,
    total: state.total,
    componentId: state.componentId,
    pluginId: state.pluginId,
    method: state.method,
  };
}

async function makeClients() {
  const js = jsPkg.createClient();
  const bili = await import("../bindings/js/dist/exports/adapters/bili/xml/index.js");
  js.registerComponentModule(A, bili.component);
  const { allPluginComponents } = await import("../bindings/js/dist/exports/plugins/all/index.js");
  for (const [id, component] of Object.entries(allPluginComponents)) {
    js.registerPluginModule(id, component);
  }
  const gc = await wasmPkg.createClient({ target: "wasm-gc" });
  const linear = await wasmPkg.createClient({ target: "wasm" });
  return { js, gc, linear };
}

async function runFlow(client: any) {
  const states: any[] = [];
  const batch = await client.import(XML, A, {
    adapters: REGS,
    codecHint: "none",
    onProgress: (p: any) => p.state && states.push(p.state),
  });
  const importState = client.progress();
  const out = client.export(batch, T, REGS, {
    onProgress: (p: any) => p.state && states.push(p.state),
  });
  const exportState = client.progress();
  const config = toBinary(HeatmapConfigSchema, create(HeatmapConfigSchema, {}));
  const batchBytes = toBinary(jsPkg.v3.ImportBatchSchema, batch);
  client.plugin("dan_any.plugin.analytics", "heatmap", config, batchBytes, {
    onProgress: (p: any) => p.state && states.push(p.state),
  });
  const pluginState = client.progress();
  return { batch, out, states, importState, exportState, pluginState };
}

test("三宿主：导入/导出/插件的进度状态字段一致，阶段落到 DONE", async () => {
  const { js, gc, linear } = await makeClients();
  const j = await runFlow(js);
  const g = await runFlow(gc);
  const l = await runFlow(linear);

  expect(stable(g.importState)).toEqual(stable(j.importState));
  expect(stable(l.importState)).toEqual(stable(j.importState));
  expect(stable(g.exportState)).toEqual(stable(j.exportState));
  expect(stable(g.pluginState)).toEqual(stable(j.pluginState));

  // 导入走统一 Import Session：操作 IMPORT、最终 DONE、身份是 adapter id。
  expect(j.importState.operation).toBe(ProgressOperation.IMPORT);
  expect(j.importState.phase).toBe(ProgressPhase.DONE);
  expect(j.importState.componentId).toBe(A);
  expect(j.importState.unit).toBe(ProgressUnit.RECORDS);
  expect(j.importState.total).toBe(2n);
  expect(j.importState.phasePlan.length).toBeGreaterThan(3);

  // 导出：操作 EXPORT、记录口径、transformer 身份、N/N。
  expect(j.exportState.operation).toBe(ProgressOperation.EXPORT);
  expect(j.exportState.phase).toBe(ProgressPhase.DONE);
  expect(j.exportState.componentId).toBe(T);
  expect(j.exportState.unit).toBe(ProgressUnit.RECORDS);
  expect(j.exportState.processed).toBe(2n);
  expect(j.exportState.total).toBe(2n);

  // 插件：操作 PLUGIN、plugin_id + method。
  expect(j.pluginState.operation).toBe(ProgressOperation.PLUGIN);
  expect(j.pluginState.pluginId).toBe("dan_any.plugin.analytics");
  expect(j.pluginState.method).toBe("heatmap");
  expect(j.pluginState.phase).toBe(ProgressPhase.DONE);

  // WASM 上没有同步回调，但每次调用带回的快照仍能让宿主看到阶段。
  expect(g.states.length).toBeGreaterThan(0);
  expect(l.states.length).toBeGreaterThan(0);
  for (const s of [...g.states, ...l.states]) {
    expect(s.phasePlan.length).toBeGreaterThan(0);
  }
});

test("三宿主：convert 把进度同时传给导入与导出阶段", async () => {
  const { js, gc, linear } = await makeClients();
  const ops = new Set<number>();
  for (const client of [js, gc, linear]) {
    ops.clear();
    const result = await client.convert(XML, {
      from: "auto",
      to: T,
      adapters: REGS,
      detectOptions: { codecHint: "none" },
      onProgress: (p: any) => p.state && ops.add(p.state.operation),
    });
    expect(result.bytes.length).toBeGreaterThan(0);
    // 至少覆盖导入（流式）与导出两个操作。
    expect(ops.has(ProgressOperation.STREAM) || ops.has(ProgressOperation.IMPORT)).toBe(true);
    expect(ops.has(ProgressOperation.EXPORT)).toBe(true);
  }
});

test("OP_PROGRESS_QUERY 返回当前快照；裸 ABI 响应不带 progress_state", async () => {
  const { js } = await makeClients();
  await js.import(XML, A, { adapters: REGS, codecHint: "none" });
  const query = toBinary(
    RequestSchema,
    create(RequestSchema, { op: Op.PROGRESS_QUERY, wantProgress: false }),
  );
  const resp = fromBinary(ResponseSchema, js.process(query));
  expect(resp.status).toBe(0);
  expect(resp.progressState?.operation).toBe(ProgressOperation.IMPORT);
  expect(resp.progressState?.phase).toBe(ProgressPhase.DONE);
  // JS 子路径组件的 PARSE 计数在独立 MoonBit 实例中；client.progress() 已桥接该
  // 快照，原始 OP_PROGRESS_QUERY 仍是主实例的字节口径。两者都必须是 DONE。
  expect(js.progress()?.total).toBe(2n);
  // debug

  // 不设 want_progress 的普通请求保持原有字节形态（逐字节比较的宿主不受影响）。
  const echo = toBinary(
    RequestSchema,
    create(RequestSchema, {
      op: Op.ECHO,
      batch: toBinary(jsPkg.v3.ImportBatchSchema, create(jsPkg.v3.ImportBatchSchema, {})),
      wantProgress: false,
    }),
  );
  expect(fromBinary(ResponseSchema, js.process(echo)).progressState).toBeUndefined();
});
