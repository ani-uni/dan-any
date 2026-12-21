// `@ani-uni/dan-any/lite` — Zero-protobuf, zero-DOM lightweight WASM entry point.

import {
  decodeLiteSoa,
  encodeLiteExportOptions,
  encodeLiteSoa,
  isLiteColumns,
  toLiteBytes,
  type LiteChunkInfo,
  type LiteChunkedOptions,
  type LiteColumns,
  type LiteExportOptions,
  type LiteImportOptions,
  type LiteInput,
  type LiteRecord,
  type LiteTranscodeOptions,
} from "../../../npm-shared/src/lite.js";
import {
  LITE_OP_DETECT,
  LITE_OP_EXPORT_FROM_SOA,
  LITE_OP_IMPORT_SOA,
  LITE_OP_TRANSCODE,
  loadLiteWasm,
  packLiteFrame,
  type LiteWasmTargetOption,
} from "./lite-loader.js";

export type {
  LiteChunkInfo,
  LiteChunkedOptions,
  LiteColumns,
  LiteExportOptions,
  LiteImportOptions,
  LiteInput,
  LiteRecord,
  LiteTranscodeOptions,
  LiteWasmTargetOption,
};
export { decodeLiteSoa, encodeLiteSoa };

const EMPTY = new Uint8Array(0);
const textDecoder = new TextDecoder();

export interface LiteWasmOptions {
  target?: LiteWasmTargetOption;
}

export async function readyLite(options?: LiteWasmOptions): Promise<void> {
  await loadLiteWasm(options?.target ?? "auto");
}

export async function detectLite(
  input: LiteInput,
  options?: LiteImportOptions & LiteWasmOptions,
): Promise<string | null> {
  const abi = await loadLiteWasm(options?.target ?? "auto");
  const frame = packLiteFrame(
    options?.filename ?? "",
    options?.contentType ?? "",
    EMPTY,
    toLiteBytes(input),
  );
  const out = abi.call(LITE_OP_DETECT, frame);
  if (out.byteLength === 0) return null;
  const id = textDecoder.decode(out);
  return id.length > 0 ? id : null;
}

export async function importLiteColumns(
  input: LiteInput,
  adapterId: string,
  options?: LiteImportOptions & LiteWasmOptions,
): Promise<LiteColumns> {
  const abi = await loadLiteWasm(options?.target ?? "auto");
  const frame = packLiteFrame(adapterId, "", EMPTY, toLiteBytes(input));
  const soaBytes = abi.call(LITE_OP_IMPORT_SOA, frame);
  return decodeLiteSoa(soaBytes);
}

export async function importLite(
  input: LiteInput,
  adapterId: string,
  options?: LiteImportOptions & LiteWasmOptions,
): Promise<LiteRecord[]> {
  const cols = await importLiteColumns(input, adapterId, options);
  return cols.toRecords();
}

export async function importLiteObject(
  parsed: unknown,
  adapterId: string,
  options?: LiteImportOptions & LiteWasmOptions,
): Promise<LiteRecord[]> {
  if (parsed === null || parsed === undefined) return [];
  const jsonText = typeof parsed === "string" ? parsed : JSON.stringify(parsed);
  return importLite(jsonText, adapterId, options);
}

/** Chunked streaming materialization over zero-copy DLT1 columns (accepts bytes, string, or parsed JSON object/array). */
export async function importLiteChunked(
  input: LiteInput | Record<string, unknown> | unknown[],
  adapterId: string,
  options: LiteChunkedOptions & LiteWasmOptions,
): Promise<number> {
  const chunkSize = Math.max(1, Math.trunc(options.chunkSize ?? 1000));
  const rawInput: LiteInput =
    typeof input === "object" && input !== null && !(input instanceof Uint8Array)
      ? JSON.stringify(input)
      : (input as LiteInput);
  const cols = await importLiteColumns(rawInput, adapterId, options);
  const total = cols.count;
  for (let off = 0; off < total; off += chunkSize) {
    const end = Math.min(off + chunkSize, total);
    await options.onChunk(cols.sliceRecords(off, end), { processed: end, total });
  }
  return total;
}

export async function exportLite(
  input: readonly LiteRecord[] | LiteColumns,
  targetAdapterId: string,
  options?: LiteExportOptions & LiteWasmOptions,
): Promise<Uint8Array> {
  const abi = await loadLiteWasm(options?.target ?? "auto");
  const soaBytes = isLiteColumns(input) ? input.raw : encodeLiteSoa(input);
  const optsBytes = encodeLiteExportOptions(options);
  const frame = packLiteFrame("", targetAdapterId, optsBytes, soaBytes);
  return abi.call(LITE_OP_EXPORT_FROM_SOA, frame);
}

export async function exportLiteText(
  input: readonly LiteRecord[] | LiteColumns,
  targetAdapterId: string,
  options?: LiteExportOptions & LiteWasmOptions,
): Promise<string> {
  return textDecoder.decode(await exportLite(input, targetAdapterId, options));
}

export async function transcodeLite(
  input: LiteInput,
  srcAdapterId: string,
  dstAdapterId: string,
  options?: LiteTranscodeOptions & LiteWasmOptions,
): Promise<Uint8Array> {
  const abi = await loadLiteWasm(options?.target ?? "auto");
  const optsBytes = encodeLiteExportOptions(options);
  const frame = packLiteFrame(srcAdapterId, dstAdapterId, optsBytes, toLiteBytes(input));
  return abi.call(LITE_OP_TRANSCODE, frame);
}

export async function transcodeLiteText(
  input: LiteInput,
  srcAdapterId: string,
  dstAdapterId: string,
  options?: LiteTranscodeOptions & LiteWasmOptions,
): Promise<string> {
  return textDecoder.decode(await transcodeLite(input, srcAdapterId, dstAdapterId, options));
}
