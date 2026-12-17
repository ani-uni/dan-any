// TS 原生类型 → 二进制 + 来源提示。JS/WASM 两个包共用。

import { DanAnyError } from "./errors.js";
import type { BinaryInput } from "./types.js";

export interface NormalizedInput {
  bytes: Uint8Array;
  filename?: string;
  url?: string;
  contentType?: string;
  contentEncoding?: string;
}

function fromString(value: string): Uint8Array {
  return new TextEncoder().encode(value);
}

function invalid(): never {
  throw new DanAnyError(
    "dan-any: 不支持的输入类型；只接受 string / Uint8Array / ArrayBuffer / ArrayBufferView / File / Blob",
    "INVALID_INPUT",
  );
}

/** 归一化原生二进制输入为字节 + 来源提示；普通对象不静默 JSON.stringify。 */
export async function normalizeInput(input: BinaryInput): Promise<NormalizedInput> {
  if (typeof input === "string") return { bytes: fromString(input) };
  if (input instanceof Uint8Array) return { bytes: input };
  if (input instanceof ArrayBuffer) return { bytes: new Uint8Array(input) };
  if (ArrayBuffer.isView(input)) {
    return { bytes: new Uint8Array(input.buffer, input.byteOffset, input.byteLength) };
  }
  if (typeof Blob !== "undefined" && input instanceof Blob) {
    const bytes = new Uint8Array(await input.arrayBuffer());
    if (typeof File !== "undefined" && input instanceof File) {
      return { bytes, filename: input.name };
    }
    return { bytes };
  }
  return invalid();
}

/** 同步归一化（不含 File/Blob；用于已知字节来源）。 */
export function normalizeInputSync(input: BinaryInput): NormalizedInput {
  if (typeof input === "string") return { bytes: fromString(input) };
  if (input instanceof Uint8Array) return { bytes: input };
  if (input instanceof ArrayBuffer) return { bytes: new Uint8Array(input) };
  if (ArrayBuffer.isView(input)) {
    return { bytes: new Uint8Array(input.buffer, input.byteOffset, input.byteLength) };
  }
  if (typeof Blob !== "undefined" && input instanceof Blob) {
    throw new DanAnyError(
      "dan-any: 同步归一化不接受 File/Blob，请用 await normalizeInput",
      "INVALID_INPUT",
    );
  }
  return invalid();
}
