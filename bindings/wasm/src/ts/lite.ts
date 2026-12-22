// `@ani-uni/dan-any/lite` — Zero-protobuf, zero-DOM lightweight WASM entry point.

import {
  LITE_FLAG_DOWNGRADED,
  LITE_FLAG_FROM_LIVE,
  LITE_FLAG_HAS_GRADIENT,
  LITE_FLAG_LOSSY_REIMPORT,
  LITE_FLAG_PROTECTED,
  LITE_PLACEMENT_BOTTOM,
  LITE_PLACEMENT_SCROLL_LTR,
  LITE_PLACEMENT_SCROLL_RTL,
  LITE_PLACEMENT_TOP,
  LITE_PLACEMENT_UNSPECIFIED,
  decodeLiteSoa,
  encodeLiteAlignOptions,
  encodeLiteExportOptions,
  encodeLiteImportOptions,
  encodeLiteProcessOptions,
  encodeLiteSoa,
  encodeLiteTranscodeOptions,
  isLiteColumns,
  packLiteBatches,
  parseLiteWatermarkReport,
  toLiteBytes,
  type LiteAlignOptions,
  type LiteChunkInfo,
  type LiteChunkedOptions,
  type LiteColumns,
  type LiteExportOptions,
  type LiteImportOptions,
  type LiteInput,
  type LiteProcessOptions,
  type LiteRecord,
  type LiteTranscodeOptions,
  type LiteWatermarkMatch,
  type LiteWatermarkVerifyReport,
} from "../../../npm-shared/src/lite.js";
import {
  LITE_OP_ALIGN_MERGE_SOA,
  LITE_OP_DETECT,
  LITE_OP_EXPORT_FROM_SOA,
  LITE_OP_IMPORT_SOA,
  LITE_OP_PROCESS_SOA,
  LITE_OP_STRIP_WATERMARK,
  LITE_OP_TRANSCODE,
  LITE_OP_VERIFY_WATERMARK,
  loadLiteWasm,
  packLiteFrame,
  type LiteWasmTargetOption,
} from "./lite-loader.js";

export type {
  LiteAlignOptions,
  LiteChunkInfo,
  LiteChunkedOptions,
  LiteColumns,
  LiteExportOptions,
  LiteImportOptions,
  LiteInput,
  LiteProcessOptions,
  LiteRecord,
  LiteTranscodeOptions,
  LiteWatermarkMatch,
  LiteWatermarkVerifyReport,
  LiteWasmTargetOption,
};
export {
  LITE_FLAG_DOWNGRADED,
  LITE_FLAG_FROM_LIVE,
  LITE_FLAG_HAS_GRADIENT,
  LITE_FLAG_LOSSY_REIMPORT,
  LITE_FLAG_PROTECTED,
  LITE_PLACEMENT_BOTTOM,
  LITE_PLACEMENT_SCROLL_LTR,
  LITE_PLACEMENT_SCROLL_RTL,
  LITE_PLACEMENT_TOP,
  LITE_PLACEMENT_UNSPECIFIED,
  decodeLiteSoa,
  encodeLiteAlignOptions,
  encodeLiteExportOptions,
  encodeLiteImportOptions,
  encodeLiteProcessOptions,
  encodeLiteSoa,
  encodeLiteTranscodeOptions,
  packLiteBatches,
  parseLiteWatermarkReport,
};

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
  const frame = packLiteFrame(adapterId, "", encodeLiteImportOptions(options), toLiteBytes(input));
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

/** Chunked streaming materialization over zero-copy DLT2 columns (accepts bytes, string, or parsed JSON object/array). */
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
  const optsBytes = encodeLiteTranscodeOptions(options);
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

export async function processLiteColumns(
  input: readonly LiteRecord[] | LiteColumns,
  options?: LiteProcessOptions & LiteWasmOptions,
): Promise<LiteColumns> {
  const abi = await loadLiteWasm(options?.target ?? "auto");
  const soaBytes = isLiteColumns(input) ? input.raw : encodeLiteSoa(input);
  const optsBytes = encodeLiteProcessOptions(options);
  const frame = packLiteFrame("", "", optsBytes, soaBytes);
  return decodeLiteSoa(abi.call(LITE_OP_PROCESS_SOA, frame));
}

export async function processLite(
  input: readonly LiteRecord[] | LiteColumns,
  options?: LiteProcessOptions & LiteWasmOptions,
): Promise<LiteRecord[]> {
  const cols = await processLiteColumns(input, options);
  return cols.toRecords();
}

export async function alignAndMergeLiteColumns(
  batches: readonly (readonly LiteRecord[] | LiteColumns)[],
  options?: LiteAlignOptions & LiteWasmOptions,
): Promise<LiteColumns> {
  const abi = await loadLiteWasm(options?.target ?? "auto");
  const packed = packLiteBatches(batches);
  const optsBytes = encodeLiteAlignOptions(options);
  const frame = packLiteFrame("", "", optsBytes, packed);
  return decodeLiteSoa(abi.call(LITE_OP_ALIGN_MERGE_SOA, frame));
}

export async function alignAndMergeLite(
  batches: readonly (readonly LiteRecord[] | LiteColumns)[],
  options?: LiteAlignOptions & LiteWasmOptions,
): Promise<LiteRecord[]> {
  const cols = await alignAndMergeLiteColumns(batches, options);
  return cols.toRecords();
}

export async function verifyWatermarkLite(
  input: readonly LiteRecord[] | LiteColumns,
  secret: string,
  expectedResourceKey?: string,
  options?: LiteWasmOptions,
): Promise<LiteWatermarkVerifyReport> {
  const abi = await loadLiteWasm(options?.target ?? "auto");
  const soaBytes = isLiteColumns(input) ? input.raw : encodeLiteSoa(input);
  const frame = packLiteFrame(secret, expectedResourceKey ?? "", EMPTY, soaBytes);
  const out = abi.call(LITE_OP_VERIFY_WATERMARK, frame);
  return parseLiteWatermarkReport(textDecoder.decode(out));
}

export async function stripWatermarkLite(
  input: readonly LiteRecord[] | LiteColumns,
  options?: LiteWasmOptions,
): Promise<LiteRecord[]> {
  const abi = await loadLiteWasm(options?.target ?? "auto");
  const soaBytes = isLiteColumns(input) ? input.raw : encodeLiteSoa(input);
  const frame = packLiteFrame("", "", EMPTY, soaBytes);
  return decodeLiteSoa(abi.call(LITE_OP_STRIP_WATERMARK, frame)).toRecords();
}
