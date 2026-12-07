// detect 的统一进度：processed/total（已测试/待尝试）+ componentId（当前适配器），命中即停。
import { test, expect } from "vite-plus/test";
import {
  ProgressOperation,
  ProgressPhase,
  ProgressUnit,
} from "../bindings/js/dist/gen/dan_any/abi/v1/progress_pb.js";

const jsPkg = await import("../bindings/js/dist/index.js");
const wasmPkg = await import("../bindings/wasm/dist/index.js");

const XML = new TextEncoder().encode(
  '<i><chatid>42</chatid><d p="9.021,1,25,16777215,1516810212,0,f5b70f3d,4210753616,10">detect</d></i>',
);

// 第一个适配器选对 XML 会明确失败的（sqlite 打开非 DB 输入报错），用于验证进度推进与命中即停。
const ORDER = [
  { id: "dan_any.adapter.dplayer-json", platform: "dplayer", carrier: "json" },
  { id: "dan_any.adapter.bili-xml", platform: "bili", carrier: "xml" },
  { id: "dan_any.adapter.danuni-v2-json", platform: "danuni", carrier: "json" },
] as const;

const JS_SUBPATHS: Record<string, () => Promise<any>> = {
  "dan_any.adapter.dplayer-json": () =>
    import("../bindings/js/dist/exports/adapters/dplayer/json/index.js"),
  "dan_any.adapter.bili-xml": () => import("../bindings/js/dist/exports/adapters/bili/xml/index.js"),
  "dan_any.adapter.danuni-v2-json": () =>
    import("../bindings/js/dist/exports/adapters/danuni/v2-json/index.js"),
};

async function makeCase(kind: "js" | "wasm") {
  if (kind === "js") {
    const client = jsPkg.createClient();
    const regs = [] as any[];
    for (const item of ORDER) {
      const sub = await JS_SUBPATHS[item.id]!();
      regs.push(client.registerComponentModule(item.id, sub.component));
    }
    return { client, regs };
  }
  const client = await wasmPkg.createClient({ target: "wasm-gc" });
  const regs = ORDER.map((item) => ({
    id: item.id,
    platform: item.platform,
    carrier: item.carrier,
    canDetect: true,
    canImport: true,
    detectComponentId: `${item.id}:detect`,
    componentId: item.id,
  }));
  return { client, regs };
}

for (const kind of ["js", "wasm"] as const) {
  test(`${kind} detect 进度：0/3 当前=dplayer → 1/3 → 命中 bili 后停在 2/3 DONE`, async () => {
    const { client, regs } = await makeCase(kind);
    const events: Array<{ processed: number; total: number; id: string; phase: number }> = [];
    const globalSeen: number[] = [];
    client.onProgress((state: any) => {
      if (state.operation === ProgressOperation.DETECT) globalSeen.push(Number(state.processed));
    });
    const result = await client.detect(XML, {
      adapters: regs,
      codecHint: "none",
      onProgress: (p: any) =>
        events.push({
          processed: p.processed,
          total: p.total,
          id: p.state?.componentId ?? "",
          phase: p.state?.phase ?? -1,
        }),
    });
    expect(result.candidates.length).toBe(1);
    expect(result.candidates[0].adapterId).toBe("dan_any.adapter.bili-xml");

    // 第一个事件：还没测完，当前正在测 dplayer。
    expect(events[0]).toEqual({
      processed: 0,
      total: 3,
      id: "dan_any.adapter.dplayer-json",
      phase: ProgressPhase.DETECT,
    });
    // 进入 bili 时进度是 1/3。
    expect(
      events.some(
        (e) =>
          e.processed === 1 && e.id === "dan_any.adapter.bili-xml" && e.phase === ProgressPhase.DETECT,
      ),
    ).toBe(true);
    // 命中即停：最后停在 2/3 DONE，第三个适配器从未被测试。
    const last = events[events.length - 1]!;
    expect(last).toEqual({
      processed: 2,
      total: 3,
      id: "dan_any.adapter.bili-xml",
      phase: ProgressPhase.DONE,
    });
    expect(events.some((e) => e.id === "dan_any.adapter.danuni-v2-json")).toBe(false);

    // client.progress() 与全局 onProgress 也是同一份状态。
    const snap = client.progress()!;
    expect(snap.operation).toBe(ProgressOperation.DETECT);
    expect(snap.unit).toBe(ProgressUnit.STEPS);
    expect(snap.phase).toBe(ProgressPhase.DONE);
    expect(snap.processed).toBe(2n);
    expect(snap.total).toBe(3n);
    expect(snap.componentId).toBe("dan_any.adapter.bili-xml");
    expect(globalSeen.length).toBeGreaterThan(0);
    expect(globalSeen[globalSeen.length - 1]).toBe(2);
  });
}

test("detect 没有适配器时：0/0 DONE，不抛错", async () => {
  const client = jsPkg.createClient();
  const events: Array<{ processed: number; total: number; phase: number }> = [];
  const result = await client.detect(XML, {
    adapters: [],
    onProgress: (p: any) => events.push({ processed: p.processed, total: p.total, phase: p.state?.phase }),
  });
  expect(result.candidates.length).toBe(0);
  expect(events[events.length - 1]).toEqual({ processed: 0, total: 0, phase: ProgressPhase.DONE });
});

test("detect 组件缺失时由上层调用方回退试导入（适配器自身不伪装 detect）", async () => {
  const client = jsPkg.createClient();
  // 只注册导入组件，不注册 <id>:detect：detect 组件不可用。
  const mod = await import("../bindings/js/moonbit-dist/exports/adapters/bili/xml/api.js");
  const parse = (p: Uint8Array) => {
    const v = new DataView(p.buffer, p.byteOffset, p.byteLength);
    const idLen = v.getUint32(0, false);
    return { seed: v.getBigUint64(4 + idLen, false), body: p.subarray(4 + idLen + 8) };
  };
  client.registerAdapterComponent("dan_any.adapter.bili-xml", (p: Uint8Array) => {
    const f = parse(p);
    return mod.component_import(f.body, f.seed as never);
  });
  const reg = {
    id: "dan_any.adapter.bili-xml",
    platform: "bili",
    carrier: "xml",
    canDetect: false,
    canImport: true,
  };
  const events: any[] = [];
  const result = await client.detect(XML, {
    adapters: [reg],
    codecHint: "none",
    onProgress: (p: any) => events.push(p),
  });
  expect(result.candidates.length).toBe(1);
  expect(result.candidates[0].adapterId).toBe("dan_any.adapter.bili-xml");
  expect(result.candidates[0].evidence).toBe("stream import fallback");
  expect(events[events.length - 1].processed).toBe(1);
  expect(client.progress()!.phase).toBe(ProgressPhase.DONE);
});
