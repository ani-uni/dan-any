// WASM ABI v1 冒烟驱动。
// 用法: vpx scripts/wasm-abi-driver.mjs [path/to/dan-any.wasm]
// 覆盖：版本、生命周期、ECHO 往返、release 后可复用。
// 完整语义/错误码测试见 interop/abi.test.ts（TS + @bufbuild/protobuf）。
import { readFile } from "node:fs/promises";
import assert from "node:assert/strict";
import { loadDanAny } from "../bindings/wasm/loader.mjs";

const wasmPath = process.argv[2] ?? "bindings/wasm/moonbit-dist/dan-any.wasm";
const abi = await loadDanAny(await readFile(wasmPath));

// Request.payload 是 oneof：echo = field 2（tag 0x12），EchoRequest.bundle = field 1（tag 0x0a）。
// echo(空 bundle)：Request = [0x12, 0x02, 0x0a, 0x00]
// Response：status=0 省略，bytes payload = field 4（tag 0x22），BytesPayload.data = field 1（tag 0x0a，空）。
const echoEmpty = Uint8Array.from([0x12, 0x02, 0x0a, 0x00]);
const echoResponse = Uint8Array.from([0x22, 0x00]);

// 1. 版本
assert.equal(abi.abiVersion(), 1);
console.log("✓ abi_version =", abi.abiVersion());

// 2. ECHO 往返：空 bundle 原样返回
const response = abi.process(echoEmpty);
assert.deepEqual(Array.from(response), Array.from(echoResponse));
console.log("✓ ECHO 往返:", response.length, "bytes");

// 3. 释放后不可读
const e = abi.exports;
abi.release();
assert.equal(e.dan_any_result_len(), 0);
assert.equal(e.dan_any_result_read_byte(0), -1);
console.log("✓ release 清空结果");

// 4. 释放后可复用
const again = abi.process(echoEmpty);
assert.deepEqual(Array.from(again), Array.from(echoResponse));
console.log("✓ release 后可复用");

console.log("\nWASM ABI v1 smoke: ALL CHECKS PASSED");
