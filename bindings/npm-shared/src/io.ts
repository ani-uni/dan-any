// TS 原生类型 → 二进制 + 来源提示。JS/WASM 两个包共用。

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

function fromJson(value: Record<string, unknown>): Uint8Array {
  return fromString(JSON.stringify(value));
}

/** 归一化任意 TS 输入为字节 + 来源提示。 */
export async function normalizeInput(input: BinaryInput): Promise<NormalizedInput> {
  if (typeof input === "string") {
    return { bytes: fromString(input) };
  }
  if (input instanceof Uint8Array) {
    return { bytes: input };
  }
  if (input instanceof ArrayBuffer) {
    return { bytes: new Uint8Array(input) };
  }
  if (ArrayBuffer.isView(input)) {
    return { bytes: new Uint8Array(input.buffer, input.byteOffset, input.byteLength) };
  }
  // File / Blob（File 有 name，可参与 detect 收窄）
  if (typeof Blob !== "undefined" && input instanceof Blob) {
    const bytes = new Uint8Array(await input.arrayBuffer());
    if (typeof File !== "undefined" && input instanceof File) {
      return { bytes, filename: input.name };
    }
    return { bytes };
  }
  if (input && typeof input === "object") {
    return { bytes: fromJson(input) };
  }
  throw new TypeError("dan-any: 不支持的输入类型");
}

/** 同步归一化（不含 File/Blob；用于已知字节来源）。 */
export function normalizeInputSync(input: BinaryInput): NormalizedInput {
  if (typeof input === "string") return { bytes: fromString(input) };
  if (input instanceof Uint8Array) return { bytes: input };
  if (input instanceof ArrayBuffer) return { bytes: new Uint8Array(input) };
  if (ArrayBuffer.isView(input)) {
    return { bytes: new Uint8Array(input.buffer, input.byteOffset, input.byteLength) };
  }
  if (input && typeof input === "object" && !(input instanceof Blob)) {
    return { bytes: fromJson(input) };
  }
  throw new TypeError("dan-any: 不支持同步归一化的输入类型（File 请用 await normalizeInput）");
}
