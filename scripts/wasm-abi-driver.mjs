// WASM ABI v1 冒烟驱动（bun / node 均可）。
// 用法: bun scripts/wasm-abi-driver.mjs [path/to/dan-any.wasm]
// 覆盖：版本、生命周期、ECHO 往返、release 后可复用。
// 完整语义/错误码测试见 interop/abi.test.ts（TS + @bufbuild/protobuf）。
import { readFile } from "node:fs/promises";
import assert from "node:assert/strict";
import { loadDanAny } from "../bindings/wasm/loader.mjs";

const wasmPath = process.argv[2] ?? "bindings/wasm/dist/dan-any.wasm";
const abi = await loadDanAny(await readFile(wasmPath));

// 1. 版本
assert.equal(abi.abiVersion(), 1);
console.log("✓ abi_version =", abi.abiVersion());

// 2. Request{op=OP_ECHO(1), batch=空} → Response{batch=空 ImportBatch}
//    Request: field 1 varint = [0x08, 0x01]
//    Response: status=0 省略，batch=Some(empty) → field 2 length 0 = [0x12, 0x00]
const response = abi.process(Uint8Array.from([0x08, 0x01]));
assert.deepEqual(Array.from(response), [0x12, 0x00]);
console.log("✓ ECHO 往返:", response.length, "bytes");

// 3. 释放后不可读
const e = abi.exports;
abi.release();
assert.equal(e.dan_any_result_len(), 0);
assert.equal(e.dan_any_result_read_byte(0), -1);
console.log("✓ release 清空结果");

// 4. 释放后可复用
const again = abi.process(Uint8Array.from([0x08, 0x01]));
assert.deepEqual(Array.from(again), [0x12, 0x00]);
console.log("✓ release 后可复用");

console.log("\nWASM ABI v1 smoke: ALL CHECKS PASSED");
