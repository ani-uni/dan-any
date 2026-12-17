// 组件测试：加载真实组件 JS，注册到主包，完成 detect/import/export 链路。
// 组件回调直接收到 (payload, seed)（无二进制分帧）。
import { test, expect } from "vite-plus/test";
import { fromBinary } from "@bufbuild/protobuf";
import { AbiStatus } from "./gen/dan_any/abi/v1/abi_pb.js";
import { DanmakuBundleSchema } from "./gen/dan_any/v3/bundle_pb.js";
import { componentCall, importOpen, importPush, importFinish, importPull, importClose, decodeResponse, bytesPayload } from "./lib/abi.js";

const main = await import("../bindings/js/moonbit-dist/api.js");
const bili = await import("../bindings/js/moonbit-dist/exports/adapters/bili/xml/api.js");

const A = "dan_any.adapter.bili-xml";
const AE = `${A}:export`;

test("组件导出面完整（info/detect/import/export）", () => {
  expect(typeof bili.component_info).toBe("function");
  expect(typeof bili.component_detect).toBe("function");
  expect(typeof bili.component_import).toBe("function");
  expect(typeof bili.component_export).toBe("function");
  const info = new TextDecoder().decode(bili.component_info());
  expect(info).toContain(A);
});

test("真实组件 + 主包：detect → import（BATCH）→ export", () => {
  const xml = '<i><chatid>42</chatid><d p="9.021,1,25,16777215,1516810212,0,f5b70f3d,4210753616,10">hello component</d></i>';
  const xmlBytes = new TextEncoder().encode(xml);

  (main as any).dan_any_register_component(A, (payload: Uint8Array, seed: bigint) =>
    bili.component_import(payload, seed as never));
  (main as any).dan_any_register_component(`${A}:detect`, (payload: Uint8Array) =>
    new Uint8Array([bili.component_detect(payload) ? 1 : 0]));
  (main as any).dan_any_register_component(AE, (payload: Uint8Array) =>
    bili.component_export(payload));

  const detectResp = decodeResponse(main.dan_any_js_process(componentCall(`${A}:detect`, xmlBytes)));
  expect(detectResp.status).toBe(AbiStatus.OK);
  expect(bytesPayload(detectResp)[0]).toBe(1);

  const opened = decodeResponse(main.dan_any_js_process(importOpen({ adapterId: A, totalBytes: BigInt(xmlBytes.length) })));
  const handle = opened.payload.case === "sessionOpen" ? opened.payload.value.handle : 0;
  expect(handle).toBeGreaterThan(0);
  main.dan_any_js_process(importPush(handle, xmlBytes));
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
  const bundle = fromBinary(DanmakuBundleSchema, out);
  expect(bundle.records.length).toBe(1);

  const exportResp = decodeResponse(main.dan_any_js_process(componentCall(AE, out)));
  expect(exportResp.status).toBe(AbiStatus.OK);
  expect(new TextDecoder().decode(bytesPayload(exportResp))).toContain("<i>");
});
