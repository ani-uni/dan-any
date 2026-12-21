// `@dan-uni/dan-any/lite` — Zero-protobuf lightweight JS entry point with host JSON FFI.

import * as liteMbt from "../../moonbit-dist/lite/api.js";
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

export type {
  LiteChunkInfo,
  LiteChunkedOptions,
  LiteColumns,
  LiteExportOptions,
  LiteImportOptions,
  LiteInput,
  LiteRecord,
  LiteTranscodeOptions,
};
export { decodeLiteSoa, encodeLiteSoa };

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

export function importLiteColumnsSync(input: LiteInput, adapterId: string): LiteColumns {
  const soaBytes = liteMbt.js_lite_import_soa(toLiteBytes(input), adapterId);
  return decodeLiteSoa(soaBytes);
}

export async function importLiteColumns(
  input: LiteInput,
  adapterId: string,
  _options?: LiteImportOptions,
): Promise<LiteColumns> {
  return importLiteColumnsSync(input, adapterId);
}

export function importLiteSync(input: LiteInput, adapterId: string): LiteRecord[] {
  return liteMbt.js_lite_import_bytes(toLiteBytes(input), adapterId) as LiteRecord[];
}

export async function importLite(
  input: LiteInput,
  adapterId: string,
  _options?: LiteImportOptions,
): Promise<LiteRecord[]> {
  return importLiteSync(input, adapterId);
}

/** Direct host JS object ingestion for JSON adapters (skips JSON.stringify + re-parse). */
export function importLiteObjectSync(parsed: unknown, adapterId: string): LiteRecord[] {
  if (parsed === null || parsed === undefined) return [];
  if (typeof parsed === "string") return importLiteSync(parsed, adapterId);
  return liteMbt.js_lite_import_object(parsed, adapterId) as LiteRecord[];
}

export async function importLiteObject(
  parsed: unknown,
  adapterId: string,
  _options?: LiteImportOptions,
): Promise<LiteRecord[]> {
  return importLiteObjectSync(parsed, adapterId);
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
        const recs = importLiteObjectSync(input.slice(off, off + chunkSize), adapterId);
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
        );
        emitted += recs.length;
        await options.onChunk(recs, { processed: Math.min(off + chunkSize, total), total });
      }
      return emitted;
    }
    const all = importLiteObjectSync(input, adapterId);
    const total = all.length;
    for (let off = 0; off < total; off += chunkSize) {
      const slice = all.slice(off, off + chunkSize);
      await options.onChunk(slice, { processed: Math.min(off + chunkSize, total), total });
    }
    return total;
  }
  const cols = importLiteColumnsSync(input as LiteInput, adapterId);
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
  const optsBytes = encodeLiteExportOptions(options);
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
