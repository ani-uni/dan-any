// P6 组件测试：加载真实组件 JS，注册到主包，完成 detect/import/export 链路。
import { test, expect } from "vite-plus/test";
import { fromBinary } from "@bufbuild/protobuf";
import { ResponseSchema } from "./gen/dan_any/abi/v1/abi_pb.js";
import { ImportBatchSchema } from "./gen/dan_any/v3/bundle_pb.js";

const main = await import("../bindings/js/moonbit-dist/api.js");
const bili = await import("../bindings/js/moonbit-dist/exports/adapters/bili/xml/api.js");

test("组件导出面完整（info/detect/import/export）", () => {
  expect(typeof bili.component_info).toBe("function");
  expect(typeof bili.component_detect).toBe("function");
  expect(typeof bili.component_import).toBe("function");
  expect(typeof bili.component_export).toBe("function");
  const info = new TextDecoder().decode(bili.component_info());
  expect(info).toContain("dan_any.adapter.bili-xml");
});

test("真实组件 + 主包：detect → import（原始字节附件）→ export", () => {
  const xml = '<i><chatid>42</chatid><d p="9.021,1,25,16777215,1516810212,0,f5b70f3d,4210753616,10">hello component</d></i>';
  const xmlBytes = new TextEncoder().encode(xml);

  (main as any).dan_any_register_component("dan_any.adapter.bili-xml", (payload: Uint8Array) => {
    const view = new DataView(payload.buffer, payload.byteOffset, payload.byteLength);
    const idLen = view.getUint32(0, false);
    return bili.component_import(payload.subarray(4 + idLen));
  });

  const detectResp = fromBinary(
    ResponseSchema,
    (main as any).dan_any_detect(xmlBytes, undefined, 1),
  );
  expect(detectResp.status).toBe(0);

  const importResp = fromBinary(
    ResponseSchema,
    (main as any).dan_any_import(xmlBytes, "dan_any.adapter.bili-xml", 1),
  );
  expect(importResp.status).toBe(0);
  const batch = fromBinary(ImportBatchSchema, importResp.batch!);
  expect(batch.records.length).toBe(1);
  expect(batch.attachments.length).toBeGreaterThanOrEqual(1);

  const exported = bili.component_export(importResp.batch!);
  expect(exported.length).toBeGreaterThan(0);
  const text = new TextDecoder().decode(exported);
  expect(text).toContain("<i>");
  expect(text).toContain("hello component");
});
