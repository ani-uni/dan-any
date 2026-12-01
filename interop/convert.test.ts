// OP_CONVERT / OP_EXPORT：组件桥接 Registry → core converter/transformer（JS 绑定）。
import { test, expect } from "vite-plus/test";
import { create, toBinary, fromBinary } from "@bufbuild/protobuf";
import {
  RequestSchema,
  ResponseSchema,
  Op,
  InputSelectionSchema,
  AdapterRegistrationSchema,
} from "./gen/dan_any/abi/v1/abi_pb.js";
import { Codec, DetectOptionsSchema } from "./gen/dan_any/parser/v1/parser_pb.js";

const main = await import("../bindings/js/moonbit-dist/api.js");
const bili = await import("../bindings/js/moonbit-dist/exports/adapters/bili/xml/api.js");

const ADAPTER_ID = "dan_any.adapter.bili-xml";
const TRANSFORMER_ID = "dan_any.transformer.bili-xml";

function registerBili() {
  (main as any).dan_any_register_component(ADAPTER_ID, (payload: Uint8Array) => {
    const view = new DataView(payload.buffer, payload.byteOffset, payload.byteLength);
    const idLen = view.getUint32(0, false);
    const input = payload.subarray(4 + idLen);
    // 同一回调承担 detect/import/export：按载荷是否为 ImportBatch 判定。
    // convert 链路中 detect/import 收到的是源文件字节；export 收到 ImportBatch。
    return bili.component_import(input);
  });
  (main as any).dan_any_register_component(TRANSFORMER_ID, (payload: Uint8Array) => {
    const view = new DataView(payload.buffer, payload.byteOffset, payload.byteLength);
    const idLen = view.getUint32(0, false);
    return bili.component_export(payload.subarray(4 + idLen));
  });
}

function registration() {
  return create(AdapterRegistrationSchema, {
    id: ADAPTER_ID,
    componentId: ADAPTER_ID,
    version: "3",
    platform: "bili",
    carrier: "xml",
    canDetect: true,
    canImport: true,
    canExport: true,
    detectComponentId: ADAPTER_ID,
    exportComponentId: TRANSFORMER_ID,
  });
}

test("OP_CONVERT：auto 经组件 detect/import → core converter → export", () => {
  registerBili();
  const xml = new TextEncoder().encode(
    '<i><chatid>42</chatid><d p="9.021,1,25,16777215,1516810212,0,f5b70f3d,4210753616,10">convert test</d></i>',
  );
  const request = toBinary(
    RequestSchema,
    create(RequestSchema, {
      op: Op.CONVERT,
      inputBytes: xml,
      inputSelection: create(InputSelectionSchema, { kind: { case: "auto", value: true } }),
      detectOptions: create(DetectOptionsSchema, { codecHint: Codec.NONE }),
      outputAdapterId: TRANSFORMER_ID,
      adapterRegistrations: [registration()],
    }),
  );
  const resp = fromBinary(ResponseSchema, (main as any).dan_any_js_process(request));
  expect(resp.status).toBe(0);
  expect(resp.convertResult).toBeDefined();
  expect(resp.convertResult!.inputAdapterId).toBe(ADAPTER_ID);
  const text = new TextDecoder().decode(resp.convertResult!.bytes);
  expect(text).toContain("convert test");
});

test("OP_EXPORT：组件 transformer 导出 ImportBatch", () => {
  registerBili();
  const xml = new TextEncoder().encode(
    '<i><chatid>42</chatid><d p="9.021,1,25,16777215,1516810212,0,f5b70f3d,4210753616,10">export test</d></i>',
  );
  const importResp = fromBinary(
    ResponseSchema,
    (main as any).dan_any_import(xml, ADAPTER_ID, Codec.NONE),
  );
  expect(importResp.status).toBe(0);

  const request = toBinary(
    RequestSchema,
    create(RequestSchema, {
      op: Op.EXPORT,
      batch: importResp.batch!,
      outputAdapterId: TRANSFORMER_ID,
      adapterRegistrations: [registration()],
    }),
  );
  const resp = fromBinary(ResponseSchema, (main as any).dan_any_js_process(request));
  expect(resp.status).toBe(0);
  expect(resp.exportedBytes).toBeDefined();
  const text = new TextDecoder().decode(resp.exportedBytes!);
  expect(text).toContain("export test");
});
