// WASM 线性内存 ABI PoC 宿主驱动（计划 §7 P0 验收）。
// 用法: bun scripts/wasm-abi-driver.mjs [path/to/abi.wasm]
// 验证：分配→写入→执行→读取→释放 完整生命周期、结构化错误码、释放后不可读。
import { readFile } from "node:fs/promises";
import assert from "node:assert/strict";

const wasmPath =
  process.argv[2] ?? "_build/wasm/debug/build/ani-uni/dan-any-wasm/abi/abi.wasm";

// ---- protobuf bytes 手工编码（TestRecord，与 .proto 一致）----
function varint(n) {
  const out = [];
  do {
    let b = n & 0x7f;
    n = Math.floor(n / 128);
    if (n > 0) b |= 0x80;
    out.push(b);
  } while (n > 0);
  return out;
}
const tag = (field, wire) => varint((field << 3) | wire);
const str = (field, s) => {
  const b = Buffer.from(s, "utf8");
  return [...tag(field, 2), b.length, ...b];
};

// id="wasm-host" + position_ms=123456 + duration_ms=65000 + content.Text="你好wasm"（UTF-8 多字节）
const record = [
  ...str(1, "wasm-host"),
  ...tag(2, 0),
  ...varint(123456),
  ...tag(3, 0),
  ...varint(65000),
  ...str(4, "你好wasm"),
];

// ---- 加载 wasm ----
const { instance } = await WebAssembly.instantiate(await readFile(wasmPath), {});
const e = instance.exports;

// ---- 1. ABI 版本 ----
assert.equal(e.dan_any_abi_version(), 1, "abi version");
console.log("✓ abi_version =", e.dan_any_abi_version());

// ---- 2. 分配 → 写入 ----
const cap = e.dan_any_alloc(record.length);
assert.equal(cap, record.length, "alloc capacity");
for (let i = 0; i < record.length; i++) {
  e.dan_any_input_write_byte(i, record[i]);
}
console.log("✓ alloc + write", record.length, "bytes");

// ---- 3. 执行 ----
const status = e.dan_any_process(record.length);
assert.equal(status, 0, "process status ok");
console.log("✓ process status =", status);

// ---- 4. 读取：结果 == 输入（字段序一致的重编码）----
const outLen = e.dan_any_result_len();
assert.equal(outLen, record.length, "result length");
const out = new Uint8Array(outLen);
for (let i = 0; i < outLen; i++) out[i] = e.dan_any_result_read_byte(i);
assert.ok(Buffer.from(out).equals(Buffer.from(record)), "roundtrip bytes equal");
console.log("✓ result read", outLen, "bytes, matches input");

// ---- 5. 释放：释放后宿主不得再读取 ----
e.dan_any_release();
assert.equal(e.dan_any_result_len(), 0, "released: result_len == 0");
assert.equal(e.dan_any_result_read_byte(0), -1, "released: read returns -1");
console.log("✓ release clears state");

// ---- 6. 结构化错误：畸形输入（length 前缀超过剩余字节）----
const bad = [...tag(1, 2), 100, 0x61, 0x62]; // 声明 100 字节，实际 2
e.dan_any_alloc(bad.length);
for (let i = 0; i < bad.length; i++) e.dan_any_input_write_byte(i, bad[i]);
const badStatus = e.dan_any_process(bad.length);
assert.equal(badStatus, -1, "malformed input -> structured ERR_DECODE(-1)");
console.log("✓ malformed input returns structured error code", badStatus);

// ---- 7. 释放后可重新使用（复用生命周期）----
e.dan_any_release();
e.dan_any_alloc(record.length);
for (let i = 0; i < record.length; i++) e.dan_any_input_write_byte(i, record[i]);
assert.equal(e.dan_any_process(record.length), 0, "reuse after release");
console.log("✓ module reusable after release");

console.log("\nWASM ABI lifecycle: ALL CHECKS PASSED");
