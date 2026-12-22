// Lite WASM loader: intentionally isolated from full-loader.ts and @bufbuild/protobuf.
// Both `new URL(..., import.meta.url)` literals stay at dist/ root so Vite emits
// dan-any-lite.gc.wasm and dan-any-lite.wasm as separate lazy assets.

import { loadWasmFrom, resolveTarget, type WasmSource, type WasmTarget } from "./wasm-source.js";

export type LiteWasmTargetOption = "auto" | WasmTarget;

export interface LiteWasmAbi {
  call(op: number, frame: Uint8Array): Uint8Array;
  release(): void;
}

export const LITE_OP_IMPORT_SOA = 1;
export const LITE_OP_EXPORT_FROM_SOA = 2;
export const LITE_OP_TRANSCODE = 3;
export const LITE_OP_DETECT = 4;
export const LITE_OP_PROCESS_SOA = 5;
export const LITE_OP_ALIGN_MERGE_SOA = 6;
export const LITE_OP_VERIFY_WATERMARK = 7;
export const LITE_OP_STRIP_WATERMARK = 8;
export const LITE_OP_PROCESS_SOA_WITH_REPORT = 9;
export const LITE_OP_ANALYTICS = 10;
export const LITE_OP_CONVERT_SCRIPT_SOA = 11;
export const LITE_OP_ALIGN_BATCHES_SOA = 12;
export const LITE_OP_CURATE_BATCHES_SOA = 13;

export const LITE_ABI_VERSION = 2;
const REQUIRED_EXPORTS = [
  "lite_abi_version",
  "lite_alloc",
  "lite_write_byte",
  "lite_process",
  "lite_out_len",
  "lite_read_byte",
  "lite_release",
];

function liteWasmUrl(target: WasmTarget): URL {
  return target === "wasm-gc"
    ? new URL("../moonbit-dist/lite/dan-any-lite.gc.wasm", import.meta.url)
    : new URL("../moonbit-dist/lite/dan-any-lite.wasm", import.meta.url);
}

const textDecoder = new TextDecoder();
const textEncoder = new TextEncoder();

export async function instantiateLiteWasm(source: WasmSource): Promise<LiteWasmAbi> {
  const resolved = await source;
  const bufferSource =
    typeof Response !== "undefined" && resolved instanceof Response
      ? await resolved.arrayBuffer()
      : (resolved as BufferSource);
  const { instance } = await WebAssembly.instantiate(bufferSource, {});
  const e = instance.exports as Record<string, (...args: number[]) => number | void>;
  for (const name of REQUIRED_EXPORTS) {
    if (typeof e[name] !== "function") {
      throw new Error(`dan-any lite WASM 模块缺少导出函数 ${name}`);
    }
  }
  const version = e.lite_abi_version!() as number;
  if (version !== LITE_ABI_VERSION) {
    throw new Error(`dan-any lite ABI 版本不匹配：期望 ${LITE_ABI_VERSION}，模块=${version}`);
  }
  const writeU32 = typeof e.lite_write_u32 === "function" ? e.lite_write_u32 : undefined;
  const writeU32x8 = typeof e.lite_write_u32x8 === "function" ? e.lite_write_u32x8 : undefined;
  const readU32 = typeof e.lite_read_u32 === "function" ? e.lite_read_u32 : undefined;

  return {
    call(op, frame) {
      const len = frame.byteLength;
      const cap = e.lite_alloc!(len) as number;
      if (cap !== len) {
        throw new Error(`dan-any lite alloc 失败：期望 ${len}，得到 ${cap}`);
      }
      if (writeU32 && len >= 4) {
        const aligned = len & ~3;
        let i = 0;
        if ((frame.byteOffset & 3) === 0) {
          const i32 = new Int32Array(frame.buffer, frame.byteOffset, aligned >> 2);
          if (writeU32x8) {
            const aligned32 = len & ~31;
            for (; i < aligned32; i += 32) {
              const w = i >> 2;
              writeU32x8(
                i,
                i32[w],
                i32[w + 1],
                i32[w + 2],
                i32[w + 3],
                i32[w + 4],
                i32[w + 5],
                i32[w + 6],
                i32[w + 7],
              );
            }
          }
          for (; i < aligned; i += 4) {
            writeU32(i, i32[i >> 2]);
          }
        } else {
          const dv = new DataView(frame.buffer, frame.byteOffset, len);
          if (writeU32x8) {
            const aligned32 = len & ~31;
            for (; i < aligned32; i += 32) {
              writeU32x8(
                i,
                dv.getInt32(i, true),
                dv.getInt32(i + 4, true),
                dv.getInt32(i + 8, true),
                dv.getInt32(i + 12, true),
                dv.getInt32(i + 16, true),
                dv.getInt32(i + 20, true),
                dv.getInt32(i + 24, true),
                dv.getInt32(i + 28, true),
              );
            }
          }
          for (; i < aligned; i += 4) {
            writeU32(i, dv.getInt32(i, true));
          }
        }
        for (; i < len; i++) {
          e.lite_write_byte!(i, frame[i]);
        }
      } else {
        for (let i = 0; i < len; i++) {
          e.lite_write_byte!(i, frame[i]);
        }
      }
      const status = e.lite_process!(op, len) as number;
      const outLen = e.lite_out_len!() as number;
      const out = new Uint8Array(outLen);
      if (readU32 && outLen >= 4) {
        const aligned = outLen & ~3;
        const i32 = new Int32Array(out.buffer, 0, aligned >> 2);
        for (let w = 0, i = 0; i < aligned; i += 4, w++) {
          i32[w] = readU32(i) as number;
        }
        for (let i = aligned; i < outLen; i++) {
          out[i] = e.lite_read_byte!(i) as number;
        }
      } else {
        for (let i = 0; i < outLen; i++) {
          out[i] = e.lite_read_byte!(i) as number;
        }
      }
      e.lite_release!();
      if (status !== 0) {
        const msg = outLen > 0 ? textDecoder.decode(out) : `lite status=${status}`;
        throw new Error(`dan-any lite 调用失败：${msg}`);
      }
      return out;
    },
    release() {
      e.lite_release!();
    },
  };
}

/** Pack `[a_len:u16][a][b_len:u16][b][opts_len:u32][opts][payload]` into one contiguous frame. */
export function packLiteFrame(
  strA: string,
  strB: string,
  opts: Uint8Array,
  payload: Uint8Array,
): Uint8Array {
  const aBytes = strA ? textEncoder.encode(strA) : new Uint8Array(0);
  const bBytes = strB ? textEncoder.encode(strB) : new Uint8Array(0);
  if (aBytes.byteLength > 0xffff || bBytes.byteLength > 0xffff) {
    throw new RangeError("dan-any lite frame string header exceeds 65535 bytes");
  }
  const total =
    2 + aBytes.byteLength + 2 + bBytes.byteLength + 4 + opts.byteLength + payload.byteLength;
  const out = new Uint8Array(total);
  const dv = new DataView(out.buffer);
  let off = 0;
  dv.setUint16(off, aBytes.byteLength, true);
  off += 2;
  if (aBytes.byteLength > 0) out.set(aBytes, off);
  off += aBytes.byteLength;
  dv.setUint16(off, bBytes.byteLength, true);
  off += 2;
  if (bBytes.byteLength > 0) out.set(bBytes, off);
  off += bBytes.byteLength;
  dv.setUint32(off, opts.byteLength, true);
  off += 4;
  if (opts.byteLength > 0) out.set(opts, off);
  off += opts.byteLength;
  if (payload.byteLength > 0) out.set(payload, off);
  return out;
}

const loading = new Map<WasmTarget, Promise<LiteWasmAbi>>();
const settled = new Map<WasmTarget, LiteWasmAbi>();
let autoTarget: WasmTarget | undefined;

export function defaultLiteTarget(): WasmTarget {
  return (autoTarget ??= resolveTarget("auto"));
}

export function loadLiteWasm(target: LiteWasmTargetOption = "auto"): Promise<LiteWasmAbi> {
  const resolved = target === "auto" ? defaultLiteTarget() : target;
  const cached = settled.get(resolved);
  if (cached) return Promise.resolve(cached);
  let p = loading.get(resolved);
  if (!p) {
    p = loadWasmFrom(liteWasmUrl(resolved))
      .then(instantiateLiteWasm)
      .then((abi) => {
        settled.set(resolved, abi);
        return abi;
      });
    loading.set(resolved, p);
  }
  return p;
}
