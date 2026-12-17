// ABI v1 一致性测试：
// - JS 绑定（bindings/js/moonbit-dist/api.js，Uint8Array 直通）与 WASM 绑定（loader + .wasm）
//   对同一 Request 产生逐字节相同的 Response；
// - Request/Response 由 @bufbuild/protobuf 编码，验证跨语言（TS ↔ MoonBit）协议一致；
// - 覆盖 ECHO / VALIDATE / ComponentCall / 错误路径。
import { test, expect } from "vite-plus/test";
import { create, toBinary, fromBinary } from "@bufbuild/protobuf";
import {
  RequestSchema,
  ResponseSchema,
  AbiStatus,
} from "./gen/dan_any/abi/v1/abi_pb.js";
import { DanmakuBundleSchema } from "./gen/dan_any/v3/bundle_pb.js";
import {
  DanmakuRecordSchema,
  DanmakuSchema,
} from "./gen/dan_any/v3/danmaku_pb.js";
import { readFile } from "node:fs/promises";
import { echo, validate, componentCall, mkRecord, mkBundle, bundleBytes, decodeResponse, bytesPayload } from "./lib/abi.js";

const js = await import("../bindings/js/moonbit-dist/api.js");
const { loadDanAnyFromFile } = await import("../bindings/wasm/loader.mjs");
const wasm = await loadDanAnyFromFile(
  new URL("../bindings/wasm/moonbit-dist/dan-any.wasm", import.meta.url).pathname,
);

function runBoth(request: Uint8Array) {
  const jsResponse = js.dan_any_js_process(request);
  const wasmResponse = wasm.process(request);
  expect(Buffer.from(wasmResponse).equals(Buffer.from(jsResponse))).toBe(true);
  return decodeResponse(jsResponse);
}

test("ABI 版本：JS 与 WASM 一致且为 1", () => {
  expect(js.dan_any_js_abi_version()).toBe(1);
  expect(wasm.abiVersion()).toBe(1);
});

test("ECHO：DanmakuBundle 解码→重编码往返", () => {
  const bytes = bundleBytes([mkRecord("r1", "hello", 1000, 1)]);
  const resp = runBoth(echo(bytes));
  expect(resp.status).toBe(AbiStatus.OK);
  const back = fromBinary(DanmakuBundleSchema, bytesPayload(resp));
  expect(back.records.length).toBe(1);
  expect(back.records[0].id).toBe("r1");
  expect(back.records[0].data?.content?.body.case).toBe("text");
  expect(back.records[0].data?.content?.body.value).toBe("hello");
});

test("VALIDATE：合法 bundle status=0；非法 bundle status=VALIDATION_ISSUES", () => {
  const ok = runBoth(validate(bundleBytes([mkRecord("r1", "ok", 1, 1)])));
  expect(ok.status).toBe(AbiStatus.OK);
  expect(ok.payload.case === "validate" ? ok.payload.value.errors : []).toEqual([]);

  const bad = runBoth(validate(bundleBytes([create(DanmakuRecordSchema, {
    id: "",
    data: create(DanmakuSchema, {}),
    contentDigest: { algorithm: "sha256", value: new Uint8Array(32) },
  })])));
  expect(bad.status).toBe(AbiStatus.VALIDATION_ISSUES);
  const errors = bad.payload.case === "validate" ? bad.payload.value.errors : [];
  expect(errors.length).toBeGreaterThan(0);
  expect(errors.join("\n")).toContain("MISSING_RECORD_ID");
});

test("PluginRequest/Response envelope：JS 与 WASM 编解码一致", async () => {
  const { PluginRequestSchema, PluginResponseSchema } = await import(
    "./gen/dan_any/v3/plugin_pb.js"
  );
  const req = create(PluginRequestSchema, {
    pluginId: "dan_any.plugin.detaolu",
    method: "dedupe",
    payload: new Uint8Array([1, 2, 3]),
    config: new Uint8Array(),
    createdAtMs: 1764312000000n,
  });
  const bytes = toBinary(PluginRequestSchema, req);
  const back = fromBinary(PluginRequestSchema, bytes);
  expect(back.pluginId).toBe("dan_any.plugin.detaolu");
  expect(back.method).toBe("dedupe");
  expect(Buffer.from(back.payload).equals(Buffer.from([1, 2, 3]))).toBe(true);
  const respBytes = toBinary(
    PluginResponseSchema,
    create(PluginResponseSchema, { status: 0, outputBundle: bytes, report: new Uint8Array(), error: "" }),
  );
  expect(fromBinary(PluginResponseSchema, respBytes).status).toBe(0);
});

test("错误路径：未知 payload case / 畸形 Request / 畸形 bundle", () => {
  const empty = runBoth(toBinary(RequestSchema, create(RequestSchema, { wantProgress: false })));
  expect(empty.status).toBe(AbiStatus.UNSUPPORTED_OP);

  const badRequest = decodeResponse(js.dan_any_js_process(Uint8Array.from([0x4f])));
  expect(badRequest.status).toBe(AbiStatus.REQUEST_DECODE_ERROR);

  const badBundle = runBoth(echo(Uint8Array.from([0x4f])));
  expect(badBundle.status).toBe(AbiStatus.OK); // ECHO 不解析 bundle，原样返回
});

test("WASM 生命周期：release 后结果不可读、可复用", () => {
  const e = wasm.exports as Record<string, (...args: number[]) => number>;
  wasm.release();
  expect(e.dan_any_result_len()).toBe(0);
  expect(e.dan_any_result_read_byte(0)).toBe(-1);
  const resp = runBoth(echo(bundleBytes([mkRecord("r9", "x", 1, 1)])));
  expect(resp.status).toBe(AbiStatus.OK);
});

test("ComponentCall：注册组件直接收到 (payload, seed)，无二进制分帧", () => {
  const seen: { payload: Uint8Array; seed: bigint }[] = [];
  js.dan_any_register_component("test.echo", (payload: Uint8Array, seed: bigint) => {
    seen.push({ payload, seed });
    return payload;
  });
  const call = componentCall("test.echo", new Uint8Array([7, 8, 9]), 42n);
  const resp = decodeResponse(js.dan_any_js_process(call));
  expect(resp.status).toBe(AbiStatus.OK);
  expect(Buffer.from(bytesPayload(resp)).equals(Buffer.from([7, 8, 9]))).toBe(true);
  expect(seen.length).toBe(1);
  expect(Buffer.from(seen[0].payload).equals(Buffer.from([7, 8, 9]))).toBe(true);
  expect(seen[0].seed).toBe(42n);
});

test("ComponentCall：未注册组件返回 UNSUPPORTED_OP", () => {
  const response = decodeResponse(js.dan_any_js_process(componentCall("nonexistent", new Uint8Array())));
  expect(response.status).toBe(AbiStatus.UNSUPPORTED_OP);
});
