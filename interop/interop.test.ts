// P0 跨语言互验：TS（@bufbuild/protobuf）↔ MoonBit JS / WASM ABI v1。
// 验证 Request/Response oneof 编码、ECHO 往返、状态码与跨宿主逐字节一致。
import { test, expect } from "vite-plus/test";
import { readFile } from "node:fs/promises";
import { create, toBinary, fromBinary } from "@bufbuild/protobuf";
import {
  AbiStatus,
  RequestSchema,
  ResponseSchema,
} from "./gen/dan_any/abi/v1/abi_pb.js";
import { DanmakuBundleSchema } from "./gen/dan_any/v3/bundle_pb.js";
import { DanmakuRecordSchema } from "./gen/dan_any/v3/danmaku_pb.js";
import { echo, decodeResponse, bytesPayload } from "./lib/abi.js";

const js = await import("../bindings/js/moonbit-dist/api.js");
const { loadDanAnyFromFile } = await import("../bindings/wasm/loader.mjs");
const wasm = await loadDanAnyFromFile(
  new URL("../bindings/wasm/moonbit-dist/dan-any.wasm", import.meta.url).pathname,
);

function bundleWith(id: string, positionMs: number) {
  return toBinary(DanmakuBundleSchema, create(DanmakuBundleSchema, {
    records: [create(DanmakuRecordSchema, {
      id,
      data: { time: { positionMs } },
      contentDigest: { algorithm: "sha256", value: new Uint8Array(32).fill(1) },
    })],
  }));
}

test("P0：TS 编码的 ECHO Request 经 JS / WASM 得到一致 Response 并还原 bundle", () => {
  const bundle = bundleWith("cross-language", 12345);
  const request = echo(bundle);
  const jsResp = js.dan_any_js_process(request);
  const wasmResp = wasm.process(request);
  expect(Buffer.from(wasmResp).equals(Buffer.from(jsResp))).toBe(true);

  const resp = decodeResponse(jsResp);
  expect(resp.status).toBe(AbiStatus.OK);
  const back = fromBinary(DanmakuBundleSchema, bytesPayload(resp));
  expect(back.records).toHaveLength(1);
  expect(back.records[0].id).toBe("cross-language");
  expect(back.records[0].data?.time?.positionMs).toBe(12345);
});

test("P0：畸形 Request 由 MoonBit 返回 REQUEST_DECODE_ERROR", () => {
  const resp = decodeResponse(js.dan_any_js_process(Uint8Array.from([0x4f])));
  expect(resp.status).toBe(AbiStatus.REQUEST_DECODE_ERROR);
});
