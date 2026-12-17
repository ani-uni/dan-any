// 一类作业：jobStart / jobStep / jobAbort 经新 oneof ABI 直接驱动。
// 覆盖 Merge / ComponentCall 作业的进度状态、让出步、abort 后句柄失效。
import { test, expect } from "vite-plus/test";
import { create, toBinary, fromBinary } from "@bufbuild/protobuf";
import { AbiStatus } from "../bindings/js/dist/index.js";
import { ProgressPhase } from "../bindings/js/dist/gen/dan_any/v3/progress_pb.js";
import {
  componentCallRequest,
  jobStart,
  jobStep,
  jobAbort,
  mkBundle,
  mkRecord,
  decodeResponse,
  bytesPayload,
} from "./lib/abi.js";
import { DanmakuBundleSchema } from "./gen/dan_any/v3/bundle_pb.js";

const jsPkg = await import("../bindings/js/dist/index.js");
const js = await import("../bindings/js/moonbit-dist/api.js");

const EXPORT_ID = "dan_any.transformer.dplayer-json";

// JS 主包里注册一个可分片导出组件（begin/step/abort）。
// step 帧：0=running，1+payload=done。
function registerJobExport() {
  (js as any).dan_any_register_component(EXPORT_ID, (payload: Uint8Array) => payload);
  (js as any).dan_any_register_component_job(
    EXPORT_ID,
    (_payload: Uint8Array) => {
      const out = new Uint8Array(4);
      new DataView(out.buffer).setUint32(0, 10, false);
      return out;
    },
    (budget: number) => {
      // 简单模拟：第一次返回 running，之后返回 done。
      (registerJobExport as any).steps = ((registerJobExport as any).steps ?? 0) + 1;
      if ((registerJobExport as any).steps < 2) return new Uint8Array([0]);
      const payload = new TextEncoder().encode("exported");
      const out = new Uint8Array(1 + payload.length);
      out[0] = 1;
      out.set(payload, 1);
      return out;
    },
    () => {},
  );
  (registerJobExport as any).steps = 0;
}

test("jobStart(componentCall) + jobStep 完成作业并逐字节返回产物", () => {
  registerJobExport();
  const start = decodeResponse(js.dan_any_js_process(
    jobStart({ case: "componentCall", value: componentCallRequest(EXPORT_ID, new Uint8Array([1, 2, 3])) }, 1)));
  expect(start.status).toBe(AbiStatus.IN_PROGRESS);
  expect(start.payload.case).toBe("jobProgress");
  if (start.payload.case !== "jobProgress") return;
  const handle = start.payload.value.jobHandle;
  expect(handle).toBeGreaterThan(0);

  const done = decodeResponse(js.dan_any_js_process(jobStep(handle, 100)));
  expect(done.status).toBe(AbiStatus.OK);
  expect(new TextDecoder().decode(bytesPayload(done))).toBe("exported");
});

test("jobAbort 之后同一句柄不可再用（INTERNAL_ERROR）", () => {
  registerJobExport();
  const start = decodeResponse(js.dan_any_js_process(
    jobStart({ case: "componentCall", value: componentCallRequest(EXPORT_ID, new Uint8Array([1])) }, 1)));
  expect(start.status).toBe(AbiStatus.IN_PROGRESS);
  if (start.payload.case !== "jobProgress") return;
  const handle = start.payload.value.jobHandle;

  const abort = decodeResponse(js.dan_any_js_process(jobAbort(handle)));
  expect(abort.status).toBe(AbiStatus.OK);
  const again = decodeResponse(js.dan_any_js_process(jobStep(handle, 1)));
  expect(again.status).toBe(AbiStatus.INTERNAL_ERROR);
});

test("jobStart(merge) 分片执行，结果与一次性 merge 逐字节一致", () => {
  const a = toBinary(DanmakuBundleSchema, mkBundle([mkRecord("a1", "a", 1)]));
  const b = toBinary(DanmakuBundleSchema, mkBundle([mkRecord("b1", "b", 2)]));
  const oneShot = decodeResponse(js.dan_any_js_process(
    jobStart({ case: "merge", value: { bundles: [a, b], dedupe: false } }, 0)));
  expect(oneShot.status).toBe(AbiStatus.OK);

  const started = decodeResponse(js.dan_any_js_process(
    jobStart({ case: "merge", value: { bundles: [a, b], dedupe: false } }, 1)));
  let resp = started;
  let steps = 0;
  while (resp.status === AbiStatus.IN_PROGRESS) {
    if (resp.payload.case !== "jobProgress") break;
    resp = decodeResponse(js.dan_any_js_process(jobStep(resp.payload.value.jobHandle, 1)));
    steps++;
    expect(steps).toBeLessThan(100);
  }
  expect(resp.status).toBe(AbiStatus.OK);
  expect(Buffer.from(bytesPayload(resp)).equals(Buffer.from(bytesPayload(oneShot)))).toBe(true);
});

test("budget=0 一次跑完：无 IN_PROGRESS，直接拿到状态与进度快照", () => {
  const a = toBinary(DanmakuBundleSchema, mkBundle([mkRecord("a1", "a", 1)]));
  const resp = decodeResponse(js.dan_any_js_process(
    jobStart({ case: "merge", value: { bundles: [a], dedupe: false } }, 0)));
  expect(resp.status).toBe(AbiStatus.OK);
  expect(resp.progressState).toBeDefined();
  expect(resp.progressState?.phase).toBe(ProgressPhase.DONE);
});
