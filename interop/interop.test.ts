// P0 跨语言互验（计划 §10 第 7/8 项）：TS（@bufbuild/protobuf, proto-es）↔ MoonBit wasm ABI。
// 运行: cd interop && vp test
import { test, expect } from "vite-plus/test";
import { readFile } from "node:fs/promises";
import {
  create,
  toBinary,
  fromBinary,
  type MessageShape,
} from "@bufbuild/protobuf";
import {
  TestRecordSchema,
  TestKind,
} from "./gen/dan_any/v3/poc_pb.js";

// ---- 加载 MoonBit wasm ABI ----
const wasmBytes = await readFile(
  new URL("../_build/wasm/debug/build/bindings/wasm/src/abi/abi.wasm", import.meta.url),
);
const { instance } = await WebAssembly.instantiate(await wasmBytes, {});
const e = instance.exports as Record<string, (...args: number[]) => number>;

/** 喂给 wasm ABI：释放→分配→写入→执行→读取结果 */
function feedWasm(bytes: Uint8Array): { status: number; result: Uint8Array } {
  e.dan_any_release();
  e.dan_any_alloc(bytes.length);
  for (let i = 0; i < bytes.length; i++) e.dan_any_input_write_byte(i, bytes[i]);
  const status = e.dan_any_poc_process(bytes.length);
  const len = e.dan_any_result_len();
  const result = new Uint8Array(len);
  for (let i = 0; i < len; i++) result[i] = e.dan_any_result_read_byte(i);
  return { status, result };
}

function varint(n: number): number[] {
  const out: number[] = [];
  do {
    let b = n & 0x7f;
    n = Math.floor(n / 128);
    if (n > 0) b |= 0x80;
    out.push(b);
  } while (n > 0);
  return out;
}
const tag = (field: number, wire: number) => varint((field << 3) | wire);
const str = (field: number, s: string) => {
  const b = Buffer.from(s, "utf8");
  return [...tag(field, 2), b.length, ...b];
};

// ---- 1. TS → MoonBit → TS：全字段往返 ----
test("TS→MB→TS 全字段往返（含 map/tags/Timestamp/oneof）", () => {
  const rec = create(TestRecordSchema, {
    id: "ts-interop",
    positionMs: 123456,
    durationMs: 65000,
    tags: ["a", "b", "字幕"],
    labels: { lang: "zh", src: "bili" },
    kind: TestKind.TEXT,
    createdAt: { seconds: 1764312000n, nanos: 0 },
    content: { case: "text", value: "你好互验" },
  });
  const bin = toBinary(TestRecordSchema, rec);
  const { status, result } = feedWasm(bin);
  expect(status).toBe(0);

  const back = fromBinary(TestRecordSchema, result);
  expect(back.id).toBe("ts-interop");
  expect(back.positionMs).toBe(123456);
  expect(back.durationMs).toBe(65000);
  expect(back.tags).toEqual(["a", "b", "字幕"]);
  expect(back.labels).toEqual({ lang: "zh", src: "bili" });
  expect(back.kind).toBe(TestKind.TEXT);
  expect(back.createdAt?.seconds).toBe(1764312000n);
  expect(back.content.case).toBe("text");
  expect(back.content.value).toBe("你好互验");
});

// ---- 2. MoonBit encode → TS decode（规范编码跨实现可读）----
test("MB 重编码产物被 TS 正确解码（逐字段）", () => {
  const rec = create(TestRecordSchema, {
    id: "canon",
    positionMs: 42,
    durationMs: 0, // optional 零值：presence 必须跨语言保持
    tags: [],
    content: { case: "text", value: "ok" },
  });
  const bin = toBinary(TestRecordSchema, rec);
  const { status, result } = feedWasm(bin);
  expect(status).toBe(0);
  // MoonBit 对这些规范字段的重编码与 proto-es 逐字节一致
  expect(Buffer.from(result).equals(Buffer.from(bin))).toBe(true);

  const back = fromBinary(TestRecordSchema, result);
  expect(back.id).toBe("canon");
  expect(back.positionMs).toBe(42);
  expect(back.durationMs).toBe(0);
});

// ---- 3. 未知枚举值跨语言保留 ----
test("未知枚举值 99：MoonBit Unknown 变体保留，TS 侧可读回", () => {
  const manual = Uint8Array.from([...tag(8, 0), 99]); // field 8 varint 99
  const { status, result } = feedWasm(manual);
  expect(status).toBe(0);
  const back = fromBinary(TestRecordSchema, result);
  expect(back.kind).toBe(99);
});

// ---- 4. 未知字段：MoonBit decode 丢弃（Raw 兜底为既定策略），其余字段完好 ----
test("未知字段：MB 丢弃、其余字段完好，与 runtime 既定行为一致", () => {
  const raw = [
    ...str(1, "ok"),
    ...tag(15, 0),
    ...varint(777), // 未知 field 15
    ...tag(2, 0),
    ...varint(42),
  ];
  const { status, result } = feedWasm(Uint8Array.from(raw));
  expect(status).toBe(0);
  const back = fromBinary(TestRecordSchema, result);
  expect(back.id).toBe("ok");
  expect(back.positionMs).toBe(42);
  expect(result.length).toBeLessThan(raw.length); // 未知字段已不在重编码产物中
});

// ---- 5. 畸形输入：结构化错误码 ----
test("畸形输入：MB 返回结构化错误码 -1", () => {
  const bad = Uint8Array.from([...tag(1, 2), 100, 0x61]); // 声明 100 字节实际 1
  const { status } = feedWasm(bad);
  expect(status).toBe(-1);
});

// ---- 6. oneof bytes 分支跨语言 ----
test("oneof Native(bytes) 分支：TS↔MB 往返", () => {
  const payload = Uint8Array.from([0x00, 0xff, 0x10, 0x7f]);
  const rec = create(TestRecordSchema, {
    id: "bin",
    positionMs: 1,
    kind: TestKind.NATIVE,
    content: { case: "native", value: payload },
  });
  const bin = toBinary(TestRecordSchema, rec);
  const { status, result } = feedWasm(bin);
  expect(status).toBe(0);
  const back = fromBinary(TestRecordSchema, result);
  expect(back.content.case).toBe("native");
  expect(Buffer.from(back.content.value as Uint8Array).equals(Buffer.from(payload))).toBe(true);
});
