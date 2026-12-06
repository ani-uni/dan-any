// 回归测试：exportBatch 的 onProgress 必须收到逐记录增量进度（而非只在返回时补一个 N/N）。
import { test, expect } from "vite-plus/test";
import { ProgressOperation, ProgressPhase } from "../bindings/js/dist/gen/dan_any/abi/v1/progress_pb.js";

const jsPkg = await import("../bindings/js/dist/index.js");
const biliSub = await import("../bindings/js/dist/exports/adapters/bili/xml/index.js");

const A = "dan_any.adapter.bili-xml";
const T = "dan_any.transformer.bili-xml";

function makeXml(n: number): string {
  // 时间戳逐条递增，避免严格去重键把相同文本折叠成 1 条。
  const rows = Array.from({ length: n }, (_, i) =>
    `<d p="9.021,1,25,16777215,${1516810212 + i},0,f5b70f3d,${4210753616 + i},10">msg ${i}</d>`
  ).join("");
  return `<i><chatid>42</chatid>${rows}</i>`;
}

test("exportBatch onProgress 收到逐记录增量事件", async () => {
  const client = jsPkg.createClient();
  const reg = client.registerComponentModule(A, biliSub.component);
  const batch = await client.importBatch(makeXml(250), A, { adapters: [reg], codecHint: "none" });
  expect(batch.records.length).toBe(250);

  const events: Array<{ processed: number; total: number; operation?: number; phase?: number }> = [];
  const out = client.exportBatch(batch, T, [reg], {
    onProgress: (p) =>
      events.push({
        processed: p.processed,
        total: p.total,
        operation: p.state?.operation,
        phase: p.state?.phase,
      }),
  });
  expect(out.length).toBeGreaterThan(0);
  // 每 100 条上报一次，末条强制上报：100 / 200 / 250。
  expect(events.length).toBeGreaterThan(1);
  expect(events[0]!.total).toBe(250);
  expect(events[events.length - 1]!.processed).toBe(250);
  for (let i = 1; i < events.length; i++) {
    expect(events[i]!.processed).toBeGreaterThan(events[i - 1]!.processed);
  }
  // 统一进度：事件带操作与阶段；记录循环阶段是 SERIALIZE，收尾是 DONE。
  for (const event of events) {
    expect(event.operation).toBe(ProgressOperation.EXPORT);
    expect(event.phase).toBeDefined();
  }
  expect(events.some((e) => e.phase === ProgressPhase.SERIALIZE)).toBe(true);
  expect(events[events.length - 1]!.phase).toBe(ProgressPhase.DONE);
});

test("exportBatch 未传 onProgress 时不触发遗留回调", async () => {
  const client = jsPkg.createClient();
  const reg = client.registerComponentModule(A, biliSub.component);
  const batch = await client.importBatch(makeXml(120), A, { adapters: [reg], codecHint: "none" });

  let calls = 0;
  client.exportBatch(batch, T, [reg], { onProgress: () => { calls++; } });
  expect(calls).toBeGreaterThan(0);
  const before = calls;
  client.exportBatch(batch, T, [reg]); // 无 onProgress
  expect(calls).toBe(before);
});
