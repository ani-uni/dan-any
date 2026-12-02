// 原生输入归一化回归：client.detect/importBatch/convert 必须接受
// string / JSON / Uint8Array / ArrayBuffer / BufferLike / File，且 File.name 进入 sourceHint。
// 用 mock transport 捕获 Request，验证归一化与 filename 透传，不依赖 MoonBit 产物。
import { test, expect, vi } from "vite-plus/test";
import { create, toBinary, fromBinary } from "@bufbuild/protobuf";
import {
  createDanAnyClient,
} from "../bindings/npm-shared/src/client.js";
import {
  RequestSchema,
  ResponseSchema,
  Op,
} from "../bindings/npm-shared/src/gen/dan_any/abi/v1/abi_pb.js";
import {
  DetectResultSchema,
  SourceHintSchema,
  DetectOptionsSchema,
} from "../bindings/npm-shared/src/gen/dan_any/parser/v1/parser_pb.js";
import { ImportBatchSchema } from "../bindings/npm-shared/src/gen/dan_any/v3/bundle_pb.js";
import { normalizeInput, normalizeInputSync } from "../bindings/npm-shared/src/io.js";

const xml = '<i><d p="9.021,1,25,16777215,1516810212,0,f5b70f3d,4210753616,10">hi</d></i>';
const textEncoder = new TextEncoder();

function makeTransport(response: Uint8Array) {
  const process = vi.fn((_req: Uint8Array) => response);
  return {
    transport: {
      abiVersion: () => 1,
      process,
      registerComponent: () => {},
    },
    process,
  };
}

function responseWith(overrides: Parameters<typeof create<typeof ResponseSchema>>[1] = {}) {
  return toBinary(ResponseSchema, create(ResponseSchema, { status: 0, ...overrides }));
}

// 解码 captured Request 的 sourceHint.filename
function filenameOf(requestBytes: Uint8Array): string | undefined {
  const req = fromBinary(RequestSchema, requestBytes);
  return req.detectOptions?.sourceHint?.filename;
}

test("normalizeInput: string / JSON / Uint8Array / ArrayBuffer / BufferLike / File", async () => {
  const json = { a: 1 };
  const s = await normalizeInput(xml);
  expect(new TextDecoder().decode(s.bytes)).toBe(xml);

  const j = await normalizeInput(json);
  expect(JSON.parse(new TextDecoder().decode(j.bytes))).toEqual(json);

  const u = await normalizeInput(textEncoder.encode(xml));
  expect(new TextDecoder().decode(u.bytes)).toBe(xml);

  const ab = await normalizeInput(textEncoder.encode(xml).buffer);
  expect(new TextDecoder().decode(ab.bytes)).toBe(xml);

  const view = textEncoder.encode(xml);
  const dv = new DataView(view.buffer, view.byteOffset, view.byteLength);
  const bv = await normalizeInput(dv);
  expect(new TextDecoder().decode(bv.bytes)).toBe(xml);

  const file = new File([xml], "sample.xml", { type: "application/xml" });
  const f = await normalizeInput(file);
  expect(new TextDecoder().decode(f.bytes)).toBe(xml);
  expect(f.filename).toBe("sample.xml");
});

test("normalizeInputSync 仍然拒绝 File/Blob（唯一理由是异步读取）", () => {
  const file = new File([xml], "sample.xml");
  expect(() => normalizeInputSync(file)).toThrow();
});

test("client.detect(File) 接受 File 并把 filename 透传到 sourceHint", async () => {
  const detectResult = toBinary(DetectResultSchema, create(DetectResultSchema, {}));
  const { transport, process } = makeTransport(responseWith({ detect: detectResult }));
  const client = createDanAnyClient(transport);
  const file = new File([xml], "sample.xml", { type: "application/xml" });

  const result = await client.detect(file);
  expect(result).toBeDefined();
  const req = fromBinary(RequestSchema, process.mock.calls[0][0]);
  expect(req.op).toBe(Op.DETECT);
  expect(filenameOf(process.mock.calls[0][0])).toBe("sample.xml");
  expect(new TextDecoder().decode(req.inputBytes)).toBe(xml);
});

test("client.importBatch(File) 接受 File 并透传 filename", async () => {
  const batch = toBinary(ImportBatchSchema, create(ImportBatchSchema, {}));
  const { transport, process } = makeTransport(responseWith({ batch }));
  const client = createDanAnyClient(transport);
  const file = new File([xml], "sample.xml");

  const result = await client.importBatch(file, "dan_any.adapter.bili-xml");
  expect(result).toBeDefined();
  const req = fromBinary(RequestSchema, process.mock.calls[0][0]);
  expect(req.op).toBe(Op.PARSE_IMPORT);
  expect(req.adapterId).toBe("dan_any.adapter.bili-xml");
  expect(filenameOf(process.mock.calls[0][0])).toBe("sample.xml");
  expect(new TextDecoder().decode(req.inputBytes)).toBe(xml);
});

test("client.convert(File) 接受 File 并透传 filename", async () => {
  const { transport, process } = makeTransport(responseWith({}));
  const client = createDanAnyClient(transport);
  const file = new File([xml], "sample.xml");

  await client.convert(file, { to: "dan_any.transformer.bili-xml" });
  const req = fromBinary(RequestSchema, process.mock.calls[0][0]);
  expect(req.op).toBe(Op.CONVERT);
  expect(filenameOf(process.mock.calls[0][0])).toBe("sample.xml");
  expect(new TextDecoder().decode(req.inputBytes)).toBe(xml);
});

test("client 的 string / JSON / ArrayBuffer 原生输入仍可用", async () => {
  const detectResult = toBinary(DetectResultSchema, create(DetectResultSchema, {}));
  const { transport, process } = makeTransport(responseWith({ detect: detectResult }));
  const client = createDanAnyClient(transport);

  await client.detect(xml);
  expect(new TextDecoder().decode(fromBinary(RequestSchema, process.mock.calls[0][0]).inputBytes)).toBe(xml);
  await client.detect({ a: 1 });
  expect(JSON.parse(new TextDecoder().decode(fromBinary(RequestSchema, process.mock.calls[1][0]).inputBytes))).toEqual({ a: 1 });
  await client.detect(textEncoder.encode(xml).buffer);
  expect(new TextDecoder().decode(fromBinary(RequestSchema, process.mock.calls[2][0]).inputBytes)).toBe(xml);
});
