// 原生输入归一化回归：client.import/convert 只接受
// string / Uint8Array / ArrayBuffer / ArrayBufferView / File / Blob；File.name 进入 sourceFilename。
// 普通对象必须拒绝（INVALID_INPUT），不静默 JSON.stringify。
import { test, expect, vi } from "vite-plus/test";
import { create, toBinary, fromBinary } from "@bufbuild/protobuf";
import {
  createDanAnyClient,
} from "../bindings/npm-shared/src/client.js";
import {
  RequestSchema,
  ResponseSchema,
  AbiStatus,
  BytesPayloadSchema,
  SessionOpenPayloadSchema,
  SessionPullPayloadSchema,
} from "../bindings/npm-shared/src/gen/dan_any/abi/v1/abi_pb.js";
import { normalizeInput, normalizeInputSync } from "../bindings/npm-shared/src/io.js";
import { DanAnyError } from "../bindings/npm-shared/src/errors.js";

const xml = '<i><d p="9.021,1,25,16777215,1516810212,0,f5b70f3d,4210753616,10">hi</d></i>';
const textEncoder = new TextEncoder();

function responseWith(payload: Parameters<typeof create<typeof ResponseSchema>>[1]["payload"], status = AbiStatus.OK) {
  return toBinary(ResponseSchema, create(ResponseSchema, { status, payload }));
}

/** Whole Import Session mock：importOpen 返回句柄，importPull 返回最终 bundle 字节。 */
function makeImportTransport(finalBytes: Uint8Array = new Uint8Array(0)) {
  const process = vi.fn((reqBytes: Uint8Array) => {
    const req = fromBinary(RequestSchema, reqBytes);
    switch (req.payload.case) {
      case "importOpen":
        return responseWith({
          case: "sessionOpen",
          value: create(SessionOpenPayloadSchema, { handle: 1 }),
        });
      case "importPull":
        return responseWith({
          case: "sessionPull",
          value: create(SessionPullPayloadSchema, { output: finalBytes }),
        });
      default:
        return responseWith({ case: "bytes", value: create(BytesPayloadSchema, { data: new Uint8Array() }) });
    }
  });
  return {
    transport: { abiVersion: () => 1, process, registerComponent: () => {} },
    process,
  };
}

test("normalizeInput: string / Uint8Array / ArrayBuffer / ArrayBufferView / File", async () => {
  const s = await normalizeInput(xml);
  expect(new TextDecoder().decode(s.bytes)).toBe(xml);
  const u = await normalizeInput(textEncoder.encode(xml));
  expect(new TextDecoder().decode(u.bytes)).toBe(xml);
  const ab = await normalizeInput(textEncoder.encode(xml).buffer);
  expect(new TextDecoder().decode(ab.bytes)).toBe(xml);
  const dv = new DataView(textEncoder.encode(xml).buffer);
  const bv = await normalizeInput(dv);
  expect(new TextDecoder().decode(bv.bytes)).toBe(xml);
  const file = new File([xml], "sample.xml", { type: "application/xml" });
  const f = await normalizeInput(file);
  expect(new TextDecoder().decode(f.bytes)).toBe(xml);
  expect(f.filename).toBe("sample.xml");
});

test("normalizeInput 接受 Blob（无 filename）", async () => {
  const blob = new Blob([xml], { type: "text/plain" });
  const n = await normalizeInput(blob);
  expect(new TextDecoder().decode(n.bytes)).toBe(xml);
  expect(n.filename).toBeUndefined();
});

test("normalizeInput/normalizeInputSync 拒绝普通对象（INVALID_INPUT）", async () => {
  await expect(normalizeInput({ a: 1 } as never)).rejects.toMatchObject({
    name: "DanAnyError",
    code: "INVALID_INPUT",
  });
  expect(() => normalizeInputSync({ a: 1 } as never)).toThrow(DanAnyError);
});

test("normalizeInputSync 拒绝 File/Blob（异步读取）", () => {
  const file = new File([xml], "sample.xml");
  expect(() => normalizeInputSync(file)).toThrow(DanAnyError);
});

test("client.import(File) 经 Whole Import 透传 sourceFilename", async () => {
  const { transport, process } = makeImportTransport();
  const client = createDanAnyClient(transport, { autoEnv: false });
  const file = new File([xml], "sample.xml");
  await client.import(file, "dan_any.adapter.bili-xml");
  const req = fromBinary(RequestSchema, process.mock.calls[0][0]);
  expect(req.payload.case).toBe("importOpen");
  if (req.payload.case === "importOpen") {
    expect(req.payload.value.config?.adapterId).toBe("dan_any.adapter.bili-xml");
    expect(req.payload.value.config?.sourceFilename).toBe("sample.xml");
  }
});

test("client.import(string / ArrayBuffer) 原生输入仍可用", async () => {
  const { transport, process } = makeImportTransport();
  const client = createDanAnyClient(transport, { autoEnv: false });
  await client.import(xml, "dan_any.adapter.bili-xml");
  await client.import(textEncoder.encode(xml).buffer, "dan_any.adapter.bili-xml");
  const req = fromBinary(RequestSchema, process.mock.calls[0][0]);
  expect(req.payload.case).toBe("importOpen");
});

test("client.import(普通对象) 抛 DanAnyError(INVALID_INPUT)", async () => {
  const { transport } = makeImportTransport();
  const client = createDanAnyClient(transport, { autoEnv: false });
  await expect(client.import({ a: 1 } as never, "dan_any.adapter.bili-xml")).rejects.toMatchObject({
    name: "DanAnyError",
    code: "INVALID_INPUT",
  });
});
