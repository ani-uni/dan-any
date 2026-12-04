// 会话式 ABI + 宿主编排的 interop 测试：JS 与 WASM 绑定同时覆盖。
import { test, expect } from "vite-plus/test";
import { create, toBinary, fromBinary } from "@bufbuild/protobuf";
import {
  RequestSchema,
  ResponseSchema,
  StreamConfigSchema,
  Op,
} from "./gen/dan_any/abi/v1/abi_pb.js";
import { runJobsParallel, concatOutputs } from "../bindings/npm-shared/src/parallel.js";
import { readFileSync } from "node:fs";

const js = await import("../bindings/js/moonbit-dist/api.js");
const { loadDanAnyFromFile } = await import("../bindings/wasm/loader.mjs");
const wasm = await loadDanAnyFromFile(
  new URL("../bindings/wasm/moonbit-dist/dan-any.wasm", import.meta.url).pathname,
);

function req(init: Record<string, unknown>) {
  return toBinary(RequestSchema, create(RequestSchema, init));
}
function resp(bytes: Uint8Array) {
  return fromBinary(ResponseSchema, bytes);
}

for (const [name, process] of [
  ["js", (b: Uint8Array) => js.dan_any_js_process(b) as Uint8Array],
  ["wasm", (b: Uint8Array) => wasm.process(b) as Uint8Array],
] as const) {
  test(`${name}: stream ABI session lifecycle`, () => {
    const opened = resp(process(req({
      op: Op.STREAM_OPEN,
      streamConfig: create(StreamConfigSchema, { adapterId: "unknown.adapter" }),
    })));
    expect(opened.status).toBe(0);
    expect(opened.streamHandle).toBeGreaterThan(0);

    const pushed = resp(process(req({
      op: Op.STREAM_PUSH,
      streamHandle: opened.streamHandle,
      streamChunk: new TextEncoder().encode("hello"),
    })));
    expect(pushed.status).toBe(0);

    const finished = resp(process(req({
      op: Op.STREAM_FINISH,
      streamHandle: opened.streamHandle,
    })));
    expect(finished.status).toBeLessThan(0); // 未注册 adapter → 结构化错误

    const closed = resp(process(req({
      op: Op.STREAM_CLOSE,
      streamHandle: opened.streamHandle,
    })));
    expect(closed.status).toBe(0);
  });
}

test("host orchestration: sequential mode is deterministic", async () => {
  const jobs = [2, 0, 1].map((index) => ({ index, payload: index }));
  const results = await runJobsParallel(
    jobs,
    (job) => new Uint8Array([job.payload]),
    { mode: "sequential" },
  );
  expect(results.map((r) => r.index)).toEqual([0, 1, 2]);
  expect(Array.from(concatOutputs(results))).toEqual([0, 1, 2]);
});

test("host orchestration: errors isolated", async () => {
  const jobs = [0, 1].map((index) => ({ index, payload: index }));
  const results = await runJobsParallel(
    jobs,
    (job) => {
      if (job.payload === 0) throw new Error("boom");
      return new Uint8Array([9]);
    },
    { mode: "sequential" },
  );
  expect(results[0].error).toBe("boom");
  expect(results[1].error).toBeUndefined();
  expect(Array.from(concatOutputs(results))).toEqual([9]);
});

test("WASM multi-instance pool runs isolated sessions deterministically", async () => {
  const { createWasmInstancePool, runOnWasmPool } = await import(
    "../bindings/wasm/src/ts/instance-pool.js"
  );
  const { loadDanAnyFromFile } = await import("../bindings/wasm/loader.mjs");
  const wasmUrl = new URL("../bindings/wasm/moonbit-dist/dan-any.wasm", import.meta.url).pathname;
  const pool = await createWasmInstancePool({
    size: 2,
    factory: async () => {
      const inst = await loadDanAnyFromFile(wasmUrl);
      return { process: inst.process, release: inst.release };
    },
  });
  const jobs = [2, 0, 1].map((index) => ({ index, payload: index }));
  const results = await runOnWasmPool(
    jobs,
    pool,
    (job) => req({
      op: Op.STREAM_OPEN,
      streamConfig: create(StreamConfigSchema, { adapterId: `adapter.${job.payload}` }),
    }),
    (bytes) => bytes,
  );
  expect(results.map((r) => r.index)).toEqual([0, 1, 2]);
  for (const r of results) expect(r.output.length).toBeGreaterThan(0);
  for (const inst of pool) inst.release();
});

test("WASM pool isolates a failed job and recovers instance", async () => {
  const { createWasmInstancePool, runOnWasmPool } = await import(
    "../bindings/wasm/src/ts/instance-pool.js"
  );
  const { loadDanAnyFromFile } = await import("../bindings/wasm/loader.mjs");
  const wasmUrl = new URL("../bindings/wasm/moonbit-dist/dan-any.wasm", import.meta.url).pathname;
  let badJob = true;
  const pool = await createWasmInstancePool({
    size: 1,
    factory: async () => {
      const inst = await loadDanAnyFromFile(wasmUrl);
      return { process: inst.process, release: inst.release };
    },
  });
  const jobs = [0, 1].map((index) => ({ index, payload: index }));
  const results = await runOnWasmPool(
    jobs,
    pool,
    (job) => {
      if (badJob && job.payload === 0) {
        badJob = false;
        throw new Error("injected failure");
      }
      return req({
        op: Op.STREAM_OPEN,
        streamConfig: create(StreamConfigSchema, { adapterId: `adapter.${job.payload}` }),
      });
    },
    (bytes) => bytes,
    async () => {
      const inst = await loadDanAnyFromFile(wasmUrl);
      return { process: inst.process, release: inst.release };
    },
  );
  expect(results[0].error).toBe("injected failure");
  expect(results[1].error).toBeUndefined();
  expect(results[1].output.length).toBeGreaterThan(0);
  for (const inst of pool) inst.release();
});

for (const backend of ["js", "wasm"] as const) {
  test(`${backend} createStream byteStore → finish → pull 端到端（SET_STORE → STREAM_PUSH → byteStore.push → FINISH → PULL）`, async () => {
    // 自包含 fixture（node:sqlite，不依赖仓库外文件）。
    const { DatabaseSync } = await import("node:sqlite");
    const { mkdtempSync, readFileSync, rmSync } = await import("node:fs");
    const { tmpdir } = await import("node:os");
    const { join } = await import("node:path");
    const dir = mkdtempSync(join(tmpdir(), "dan-any-sqlite-"));
    const dbPath = join(dir, "test.db");
    const fixture = new DatabaseSync(dbPath);
    fixture.exec("CREATE TABLE danmaku (id TEXT NOT NULL, subjectId INTEGER NOT NULL, episodeId INTEGER NOT NULL, serviceId TEXT NOT NULL, presentationServiceId TEXT NOT NULL, senderId TEXT NOT NULL, content_playTimeMillis INTEGER NOT NULL, content_color INTEGER NOT NULL, content_text TEXT NOT NULL, content_location TEXT NOT NULL, PRIMARY KEY(id))");
    for (let i = 0; i < 20; i++) {
      fixture.prepare("INSERT INTO danmaku VALUES (?,?,?,?,?,?,?,?,?,?)").run(
        String(i), 1, 1, "Bilibili", "Bilibili", "user" + i, 1000 + i, -16777216, "message " + i, "NORMAL",
      );
    }
    fixture.close();
    const dbBytes = readFileSync(dbPath);
    try {
      const makeStore = () => {
        const parts: Uint8Array[] = [];
        let total = 0;
        return {
          push(chunk: Uint8Array) { parts.push(chunk); total += chunk.length; },
          byteLength() { return total; },
          readRange(offset: number, length: number) {
            const out = new Uint8Array(length);
            let pos = 0, skipped = 0;
            for (const part of parts) {
              if (skipped + part.length <= offset) { skipped += part.length; continue; }
              const from = Math.max(0, offset - skipped);
              const n = Math.min(part.length - from, length - pos);
              out.set(part.subarray(from, from + n), pos);
              pos += n; skipped += part.length;
              if (pos >= length) break;
            }
            return out;
          },
        };
      };
      const client = backend === "js"
        ? (await import("../bindings/js/dist/index.js")).createClient()
        : await (await import("../bindings/wasm/dist/index.js")).initDanAny(
            await Promise.resolve(readFileSync(new URL("../bindings/wasm/moonbit-dist/dan-any.wasm", import.meta.url))),
          );
      const stream = client.createStream("dan_any.adapter.animeko-sqlite", {
        byteStore: makeStore(),
      });
      // 真实覆盖 ABI Op.STREAM_PUSH：byteStore 模式下 client.push 不会发该 op，
      // 这里用裸 ABI 对同一 handle 发一个空 chunk；byteStore 仍提供范围读。
      const pushResp = resp(client.process(req({
        op: Op.STREAM_PUSH,
        streamHandle: stream.handle,
        streamChunk: new Uint8Array(0),
      })));
      expect(pushResp.status).toBe(0);
      stream.push(dbBytes);
      const n = stream.finish();
      expect(n).toBeGreaterThan(0);
      const frames = stream.pull();
      expect(frames.length).toBeGreaterThan(0);
      // 帧流可解码：按 varint 长度切帧，DanmakuRecord 解码并核对条数/正文。
      const { DanmakuRecordSchema } = await import("./gen/dan_any/v3/danmaku_pb.js");
      const decoded: any[] = [];
      let pos = 0;
      while (pos < frames.length) {
        let len = 0, shift = 0, p = pos;
        while (p < frames.length) {
          const b = frames[p++];
          len |= (b & 0x7f) << shift;
          if (b < 0x80) break;
          shift += 7;
          if (shift > 35) break;
        }
        if (p + len > frames.length) throw new Error("帧长度越界");
        decoded.push(fromBinary(DanmakuRecordSchema, frames.subarray(p, p + len)));
        pos = p + len;
      }
      expect(decoded.length).toBe(20);
      expect(decoded[0].data?.content?.body?.value).toContain("message 0");
      stream.close();
    } finally { rmSync(dir, { recursive: true, force: true }); }
  });
}

for (const backend of ["js", "wasm"] as const) {
  test(`${backend} createStream onProgress 每块上报输入字节进度`, async () => {
    const jsPkg = await import("../bindings/js/dist/index.js");
    const client = backend === "js"
      ? jsPkg.createClient()
      : await (await import("../bindings/wasm/dist/index.js")).initDanAny(
          await Promise.resolve(readFileSync(new URL("../bindings/wasm/moonbit-dist/dan-any.wasm", import.meta.url))),
        );
    const events: Array<{ read: number; total: number; ratio?: number }> = [];
    const stream = client.createStream("dan_any.adapter.bili-xml", {
      totalBytes: 100,
      onProgress: (p) => events.push({ read: p.readBytes, total: p.totalBytes, ratio: p.ratio }),
    });
    stream.push(new Uint8Array(40));
    stream.push(new Uint8Array(60));
    expect(events.length).toBe(2);
    expect(events[0].read).toBe(40);
    expect(events[1].read).toBe(100);
    expect(events[1].total).toBe(100);
    expect(events[1].ratio).toBeCloseTo(1, 5);
    stream.close();
  });
}

test("analytics plugin reports incremental progress during computation", async () => {
  const { create, toBinary } = await import("@bufbuild/protobuf");
  const { ImportBatchSchema } = await import("./gen/dan_any/v3/bundle_pb.js");
  const { DanmakuRecordSchema, DanmakuSchema } = await import("./gen/dan_any/v3/danmaku_pb.js");
  const { HeatmapConfigSchema } = await import("./gen/dan_any/v3/analytics_pb.js");
  const { PluginRequestSchema } = await import("./gen/dan_any/v3/plugin_pb.js");
  const analytics = await import("../bindings/js/moonbit-dist/exports/plugins/analytics/api.js");
  const records = [];
  for (let i = 0; i < 250; i++) {
    records.push(create(DanmakuRecordSchema, { id: "r" + i, data: create(DanmakuSchema, { time: { positionMs: i * 100 } }) }));
  }
  const events: number[] = [];
  // 真实增量：通过插件模块自身的 progress 导出注册回调（与计算同一模块实例）。
  analytics.set_progress_callback((processed, total) => events.push(processed));
  const req = toBinary(PluginRequestSchema, create(PluginRequestSchema, {
    pluginId: "dan_any.plugin.analytics",
    method: "heatmap",
    config: toBinary(HeatmapConfigSchema, create(HeatmapConfigSchema, { granularityMs: 1000, videoDurationMs: 30000 })),
    batch: toBinary(ImportBatchSchema, create(ImportBatchSchema, { records })),
  }));
  analytics.component_call(req);
  expect(events.length).toBeGreaterThan(1);
  expect(events[0]).toBe(100);
  expect(events[events.length - 1]).toBe(250);

  // 公开 client.plugin 路径：注册同一模块后 onProgress 也应收到增量事件。
  const publicAnalytics = await import("../bindings/js/dist/exports/plugins/analytics/index.js");
  const jsPkg = await import("../bindings/js/dist/index.js");
  const client = jsPkg.createClient();
  client.registerPluginModule("dan_any.plugin.analytics", publicAnalytics.component);
  const events2: number[] = [];
  client.plugin("dan_any.plugin.analytics", "heatmap",
    toBinary(HeatmapConfigSchema, create(HeatmapConfigSchema, { granularityMs: 1000, videoDurationMs: 30000 })),
    toBinary(ImportBatchSchema, create(ImportBatchSchema, { records })),
    { onProgress: (p) => events2.push(p.processed) },
  );
  expect(events2.length).toBeGreaterThan(1);
  expect(events2[0]).toBe(100);
  expect(events2[events2.length - 1]).toBe(250);
});


