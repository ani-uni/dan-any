// `@dan-uni/dan-any/lite` — Zero-protobuf lightweight JS entry point with host JSON FFI.

import * as liteMbt from "../../moonbit-dist/lite/api.js";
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
  encodeLiteProcessOptions,
  encodeLiteSoa,
  encodeLiteTranscodeOptions,
  packLiteBatches,
  parseLiteWatermarkReport,
};

const textDecoder = new TextDecoder();

export function readyLite(): Promise<void> {
  return Promise.resolve();
}

export function detectLiteSync(input: LiteInput, options?: LiteImportOptions): string | null {
  const id = liteMbt.js_lite_detect(
    toLiteBytes(input),
    options?.filename ?? "",
    options?.contentType ?? "",
  );
  return id.length > 0 ? id : null;
}

export async function detectLite(
  input: LiteInput,
  options?: LiteImportOptions,
): Promise<string | null> {
  return detectLiteSync(input, options);
}

function allowLossy(options?: LiteImportOptions): boolean {
  return options?.allowLossyReimport === true;
}

export function importLiteColumnsSync(
  input: LiteInput,
  adapterId: string,
  options?: LiteImportOptions,
): LiteColumns {
  const soaBytes = liteMbt.js_lite_import_soa(toLiteBytes(input), adapterId, allowLossy(options));
  return decodeLiteSoa(soaBytes);
}

export async function importLiteColumns(
  input: LiteInput,
  adapterId: string,
  options?: LiteImportOptions,
): Promise<LiteColumns> {
  return importLiteColumnsSync(input, adapterId, options);
}

export function importLiteSync(
  input: LiteInput,
  adapterId: string,
  options?: LiteImportOptions,
): LiteRecord[] {
  return liteMbt.js_lite_import_bytes(
    toLiteBytes(input),
    adapterId,
    allowLossy(options),
  ) as LiteRecord[];
}

export async function importLite(
  input: LiteInput,
  adapterId: string,
  options?: LiteImportOptions,
): Promise<LiteRecord[]> {
  return importLiteSync(input, adapterId, options);
}

/** Direct host JS object ingestion for JSON adapters (skips JSON.stringify + re-parse). */
export function importLiteObjectSync(
  parsed: unknown,
  adapterId: string,
  options?: LiteImportOptions,
): LiteRecord[] {
  if (parsed === null || parsed === undefined) return [];
  if (typeof parsed === "string") return importLiteSync(parsed, adapterId, options);
  return liteMbt.js_lite_import_object(parsed, adapterId, allowLossy(options)) as LiteRecord[];
}

export async function importLiteObject(
  parsed: unknown,
  adapterId: string,
  options?: LiteImportOptions,
): Promise<LiteRecord[]> {
  return importLiteObjectSync(parsed, adapterId, options);
}

/** Chunked streaming import (slices parsed JSON arrays directly for <2ms TTFB, or chunks SoA materialization). */
export async function importLiteChunked(
  input: LiteInput | Record<string, unknown> | unknown[],
  adapterId: string,
  options: LiteChunkedOptions,
): Promise<number> {
  const chunkSize = Math.max(1, Math.trunc(options.chunkSize ?? 1000));
  if (typeof input === "object" && input !== null && !(input instanceof Uint8Array)) {
    const obj = input as Record<string, unknown>;
    const topArrKey = Array.isArray(input)
      ? null
      : Array.isArray(obj.barrage_list)
        ? "barrage_list"
        : Array.isArray(obj.comments)
          ? "comments"
          : Array.isArray(obj.danmus)
            ? "danmus"
            : Array.isArray(obj.danmuku) && !("danum" in obj) && !adapterId.includes("vod")
              ? "danmuku"
              : Array.isArray(obj.danmakuList)
                ? "danmakuList"
                : null;
    if (Array.isArray(input)) {
      const total = input.length;
      let emitted = 0;
      for (let off = 0; off < total; off += chunkSize) {
        const recs = importLiteObjectSync(input.slice(off, off + chunkSize), adapterId, options);
        emitted += recs.length;
        await options.onChunk(recs, { processed: Math.min(off + chunkSize, total), total });
      }
      return emitted;
    }
    if (topArrKey) {
      const list = obj[topArrKey] as unknown[];
      const total = list.length;
      let emitted = 0;
      for (let off = 0; off < total; off += chunkSize) {
        const recs = importLiteObjectSync(
          { ...obj, [topArrKey]: list.slice(off, off + chunkSize) },
          adapterId,
          options,
        );
        emitted += recs.length;
        await options.onChunk(recs, { processed: Math.min(off + chunkSize, total), total });
      }
      return emitted;
    }
    const all = importLiteObjectSync(input, adapterId, options);
    const total = all.length;
    for (let off = 0; off < total; off += chunkSize) {
      const slice = all.slice(off, off + chunkSize);
      await options.onChunk(slice, { processed: Math.min(off + chunkSize, total), total });
    }
    return total;
  }
  const cols = importLiteColumnsSync(input as LiteInput, adapterId, options);
  const total = cols.count;
  for (let off = 0; off < total; off += chunkSize) {
    const end = Math.min(off + chunkSize, total);
    await options.onChunk(cols.sliceRecords(off, end), { processed: end, total });
  }
  return total;
}

export function exportLiteSync(
  input: readonly LiteRecord[] | LiteColumns,
  targetAdapterId: string,
  options?: LiteExportOptions,
): Uint8Array {
  const optsBytes = encodeLiteExportOptions(options);
  if (isLiteColumns(input)) {
    return liteMbt.js_lite_export_soa(input.raw, targetAdapterId, optsBytes);
  }
  return liteMbt.js_lite_export_records(input, targetAdapterId, optsBytes);
}

export async function exportLite(
  input: readonly LiteRecord[] | LiteColumns,
  targetAdapterId: string,
  options?: LiteExportOptions,
): Promise<Uint8Array> {
  return exportLiteSync(input, targetAdapterId, options);
}

export function exportLiteTextSync(
  input: readonly LiteRecord[] | LiteColumns,
  targetAdapterId: string,
  options?: LiteExportOptions,
): string {
  return textDecoder.decode(exportLiteSync(input, targetAdapterId, options));
}

export async function exportLiteText(
  input: readonly LiteRecord[] | LiteColumns,
  targetAdapterId: string,
  options?: LiteExportOptions,
): Promise<string> {
  return exportLiteTextSync(input, targetAdapterId, options);
}

export function transcodeLiteSync(
  input: LiteInput,
  srcAdapterId: string,
  dstAdapterId: string,
  options?: LiteTranscodeOptions,
): Uint8Array {
  const optsBytes = encodeLiteTranscodeOptions(options);
  return liteMbt.js_lite_transcode(toLiteBytes(input), srcAdapterId, dstAdapterId, optsBytes);
}

export async function transcodeLite(
  input: LiteInput,
  srcAdapterId: string,
  dstAdapterId: string,
  options?: LiteTranscodeOptions,
): Promise<Uint8Array> {
  return transcodeLiteSync(input, srcAdapterId, dstAdapterId, options);
}

export function transcodeLiteTextSync(
  input: LiteInput,
  srcAdapterId: string,
  dstAdapterId: string,
  options?: LiteTranscodeOptions,
): string {
  return textDecoder.decode(transcodeLiteSync(input, srcAdapterId, dstAdapterId, options));
}

export async function transcodeLiteText(
  input: LiteInput,
  srcAdapterId: string,
  dstAdapterId: string,
  options?: LiteTranscodeOptions,
): Promise<string> {
  return transcodeLiteTextSync(input, srcAdapterId, dstAdapterId, options);
}

export function processLiteSync(
  input: readonly LiteRecord[] | LiteColumns,
  options?: LiteProcessOptions,
): LiteRecord[] {
  const optsBytes = encodeLiteProcessOptions(options);
  if (isLiteColumns(input)) {
    return decodeLiteSoa(liteMbt.js_lite_process_soa(input.raw, optsBytes)).toRecords();
  }
  return liteMbt.js_lite_process_records(input, optsBytes) as LiteRecord[];
}

export async function processLite(
  input: readonly LiteRecord[] | LiteColumns,
  options?: LiteProcessOptions,
): Promise<LiteRecord[]> {
  return processLiteSync(input, options);
}

export function processLiteColumnsSync(
  input: readonly LiteRecord[] | LiteColumns,
  options?: LiteProcessOptions,
): LiteColumns {
  const soaBytes = isLiteColumns(input) ? input.raw : encodeLiteSoa(input);
  const optsBytes = encodeLiteProcessOptions(options);
  return decodeLiteSoa(liteMbt.js_lite_process_soa(soaBytes, optsBytes));
}

export async function processLiteColumns(
  input: readonly LiteRecord[] | LiteColumns,
  options?: LiteProcessOptions,
): Promise<LiteColumns> {
  return processLiteColumnsSync(input, options);
}

export function alignAndMergeLiteSync(
  batches: readonly (readonly LiteRecord[] | LiteColumns)[],
  options?: LiteAlignOptions,
): LiteRecord[] {
  const packed = packLiteBatches(batches);
  const optsBytes = encodeLiteAlignOptions(options);
  return decodeLiteSoa(liteMbt.js_lite_align_merge_soa(packed, optsBytes)).toRecords();
}

export async function alignAndMergeLite(
  batches: readonly (readonly LiteRecord[] | LiteColumns)[],
  options?: LiteAlignOptions,
): Promise<LiteRecord[]> {
  return alignAndMergeLiteSync(batches, options);
}

export function alignAndMergeLiteColumnsSync(
  batches: readonly (readonly LiteRecord[] | LiteColumns)[],
  options?: LiteAlignOptions,
): LiteColumns {
  const packed = packLiteBatches(batches);
  const optsBytes = encodeLiteAlignOptions(options);
  return decodeLiteSoa(liteMbt.js_lite_align_merge_soa(packed, optsBytes));
}

export async function alignAndMergeLiteColumns(
  batches: readonly (readonly LiteRecord[] | LiteColumns)[],
  options?: LiteAlignOptions,
): Promise<LiteColumns> {
  return alignAndMergeLiteColumnsSync(batches, options);
}

export function verifyWatermarkLiteSync(
  input: readonly LiteRecord[] | LiteColumns,
  secret: string,
  expectedResourceKey?: string,
): LiteWatermarkVerifyReport {
  const soaBytes = isLiteColumns(input) ? input.raw : encodeLiteSoa(input);
  const raw = liteMbt.js_lite_verify_watermark_soa(soaBytes, secret, expectedResourceKey ?? "");
  return parseLiteWatermarkReport(raw);
}

export async function verifyWatermarkLite(
  input: readonly LiteRecord[] | LiteColumns,
  secret: string,
  expectedResourceKey?: string,
): Promise<LiteWatermarkVerifyReport> {
  return verifyWatermarkLiteSync(input, secret, expectedResourceKey);
}

export function stripWatermarkLiteSync(input: readonly LiteRecord[] | LiteColumns): LiteRecord[] {
  const soaBytes = isLiteColumns(input) ? input.raw : encodeLiteSoa(input);
  return decodeLiteSoa(liteMbt.js_lite_strip_watermark_soa(soaBytes)).toRecords();
}

export async function stripWatermarkLite(
  input: readonly LiteRecord[] | LiteColumns,
): Promise<LiteRecord[]> {
  return stripWatermarkLiteSync(input);
}
