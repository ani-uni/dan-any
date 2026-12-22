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
  encodeLiteAnalyticsOptions,
  encodeLiteExportOptions,
  encodeLiteForceRules,
  encodeLiteProcessOptions,
  encodeLiteScriptConvertCustom,
  encodeLiteScriptConvertOptions,
  encodeLiteSoa,
  encodeLiteTimelineSegments,
  encodeLiteTranscodeOptions,
  isLiteColumns,
  packLiteBatches,
  parseLiteAnalyticsReport,
  parseLiteContentStatsReport,
  parseLiteCurateReport,
  parseLiteDailyHeatmapReport,
  parseLiteFieldStatsReport,
  parseLiteFindPeakReport,
  parseLiteHeatmapReport,
  parseLiteWatermarkReport,
  toLiteBytes,
  unpackLiteAlignBatches,
  unpackLiteCurateBatches,
  unpackLitePackedBatches,
  unpackLiteProcessWithReport,
  type LiteAlignBatchesResult,
  type LiteAlignEstimate,
  type LiteAlignOptions,
  type LiteAnalyticsMethod,
  type LiteAnalyticsOptions,
  type LiteAnalyticsReportFor,
  type LiteBlacklistRuleStats,
  type LiteChunkInfo,
  type LiteChunkedOptions,
  type LiteColumns,
  type LiteContentStatsEntry,
  type LiteContentStatsReport,
  type LiteCrossMatch,
  type LiteCurateOptions,
  type LiteCurateReport,
  type LiteCurateResult,
  type LiteDailyCount,
  type LiteDailyHeatmapReport,
  type LiteExportOptions,
  type LiteFieldStatsReport,
  type LiteForceRule,
  type LiteHeatmapPoint,
  type LiteHeatmapReport,
  type LiteImportOptions,
  type LiteInput,
  type LiteNumericFieldCount,
  type LiteProcessOptions,
  type LiteProcessReport,
  type LiteProcessResult,
  type LiteRecord,
  type LiteScriptConvertCustomEntry,
  type LiteScriptConvertOptions,
  type LiteStatsFilter,
  type LiteStringFieldCount,
  type LiteTimelineSegment,
  type LiteTranscodeOptions,
  type LiteWatermarkMatch,
  type LiteWatermarkVerifyReport,
} from "../../../npm-shared/src/lite.js";

export type {
  LiteAlignBatchesResult,
  LiteAlignEstimate,
  LiteAlignOptions,
  LiteAnalyticsMethod,
  LiteAnalyticsOptions,
  LiteAnalyticsReportFor,
  LiteBlacklistRuleStats,
  LiteChunkInfo,
  LiteChunkedOptions,
  LiteColumns,
  LiteContentStatsEntry,
  LiteContentStatsReport,
  LiteCrossMatch,
  LiteCurateOptions,
  LiteCurateReport,
  LiteCurateResult,
  LiteDailyCount,
  LiteDailyHeatmapReport,
  LiteExportOptions,
  LiteFieldStatsReport,
  LiteForceRule,
  LiteHeatmapPoint,
  LiteHeatmapReport,
  LiteImportOptions,
  LiteInput,
  LiteNumericFieldCount,
  LiteProcessOptions,
  LiteProcessReport,
  LiteProcessResult,
  LiteRecord,
  LiteScriptConvertCustomEntry,
  LiteScriptConvertOptions,
  LiteStatsFilter,
  LiteStringFieldCount,
  LiteTimelineSegment,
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
  encodeLiteAnalyticsOptions,
  encodeLiteExportOptions,
  encodeLiteForceRules,
  encodeLiteProcessOptions,
  encodeLiteScriptConvertCustom,
  encodeLiteScriptConvertOptions,
  encodeLiteSoa,
  encodeLiteTimelineSegments,
  encodeLiteTranscodeOptions,
  packLiteBatches,
  parseLiteAnalyticsReport,
  parseLiteContentStatsReport,
  parseLiteDailyHeatmapReport,
  parseLiteFieldStatsReport,
  parseLiteFindPeakReport,
  parseLiteHeatmapReport,
  parseLiteCurateReport,
  parseLiteWatermarkReport,
  unpackLiteAlignBatches,
  unpackLiteCurateBatches,
  unpackLitePackedBatches,
  unpackLiteProcessWithReport,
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

export function processLiteColumnsWithReportSync(
  input: readonly LiteRecord[] | LiteColumns,
  options?: LiteProcessOptions,
): { columns: LiteColumns; report: LiteProcessReport } {
  const soaBytes = isLiteColumns(input) ? input.raw : encodeLiteSoa(input);
  const optsBytes = encodeLiteProcessOptions(options);
  return unpackLiteProcessWithReport(liteMbt.js_lite_process_soa_with_report(soaBytes, optsBytes));
}

export async function processLiteColumnsWithReport(
  input: readonly LiteRecord[] | LiteColumns,
  options?: LiteProcessOptions,
): Promise<{ columns: LiteColumns; report: LiteProcessReport }> {
  return processLiteColumnsWithReportSync(input, options);
}

export function processLiteWithReportSync(
  input: readonly LiteRecord[] | LiteColumns,
  options?: LiteProcessOptions,
): LiteProcessResult<LiteRecord[]> {
  const { columns, report } = processLiteColumnsWithReportSync(input, options);
  return { records: columns.toRecords(), report };
}

export async function processLiteWithReport(
  input: readonly LiteRecord[] | LiteColumns,
  options?: LiteProcessOptions,
): Promise<LiteProcessResult<LiteRecord[]>> {
  return processLiteWithReportSync(input, options);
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

function toLiteSoa(input: readonly LiteRecord[] | LiteColumns): Uint8Array {
  return isLiteColumns(input) ? input.raw : encodeLiteSoa(input);
}

function analyticsLiteJsonSync(
  input: readonly LiteRecord[] | LiteColumns,
  method: LiteAnalyticsMethod,
  options?: LiteAnalyticsOptions,
): string {
  return liteMbt.js_lite_analytics_soa(
    toLiteSoa(input),
    method,
    encodeLiteAnalyticsOptions(options),
  );
}

export function analyticsLiteSync<M extends LiteAnalyticsMethod>(
  input: readonly LiteRecord[] | LiteColumns,
  method: M,
  options?: LiteAnalyticsOptions,
): LiteAnalyticsReportFor<M> {
  return parseLiteAnalyticsReport(method, analyticsLiteJsonSync(input, method, options));
}

export async function analyticsLite<M extends LiteAnalyticsMethod>(
  input: readonly LiteRecord[] | LiteColumns,
  method: M,
  options?: LiteAnalyticsOptions,
): Promise<LiteAnalyticsReportFor<M>> {
  return analyticsLiteSync(input, method, options);
}

export function heatmapLiteSync(
  input: readonly LiteRecord[] | LiteColumns,
  options?: LiteAnalyticsOptions,
): LiteHeatmapReport {
  return parseLiteHeatmapReport(analyticsLiteJsonSync(input, "heatmap", options));
}

export async function heatmapLite(
  input: readonly LiteRecord[] | LiteColumns,
  options?: LiteAnalyticsOptions,
): Promise<LiteHeatmapReport> {
  return heatmapLiteSync(input, options);
}

export function findPeakLiteSync(
  input: readonly LiteRecord[] | LiteColumns,
  options?: LiteAnalyticsOptions,
): LiteHeatmapPoint {
  return parseLiteFindPeakReport(analyticsLiteJsonSync(input, "find_peak", options));
}

export async function findPeakLite(
  input: readonly LiteRecord[] | LiteColumns,
  options?: LiteAnalyticsOptions,
): Promise<LiteHeatmapPoint> {
  return findPeakLiteSync(input, options);
}

export function contentStatsLiteSync(
  input: readonly LiteRecord[] | LiteColumns,
  options?: LiteAnalyticsOptions,
): LiteContentStatsReport {
  return parseLiteContentStatsReport(analyticsLiteJsonSync(input, "content_stats", options));
}

export async function contentStatsLite(
  input: readonly LiteRecord[] | LiteColumns,
  options?: LiteAnalyticsOptions,
): Promise<LiteContentStatsReport> {
  return contentStatsLiteSync(input, options);
}

export function fieldStatsLiteSync(
  input: readonly LiteRecord[] | LiteColumns,
  options?: LiteAnalyticsOptions,
): LiteFieldStatsReport {
  return parseLiteFieldStatsReport(analyticsLiteJsonSync(input, "field_stats", options));
}

export async function fieldStatsLite(
  input: readonly LiteRecord[] | LiteColumns,
  options?: LiteAnalyticsOptions,
): Promise<LiteFieldStatsReport> {
  return fieldStatsLiteSync(input, options);
}

export function dailyHeatmapLiteSync(
  input: readonly LiteRecord[] | LiteColumns,
  options?: LiteAnalyticsOptions,
): LiteDailyHeatmapReport {
  return parseLiteDailyHeatmapReport(analyticsLiteJsonSync(input, "daily_heatmap", options));
}

export async function dailyHeatmapLite(
  input: readonly LiteRecord[] | LiteColumns,
  options?: LiteAnalyticsOptions,
): Promise<LiteDailyHeatmapReport> {
  return dailyHeatmapLiteSync(input, options);
}

export function convertScriptLiteColumnsSync(
  input: readonly LiteRecord[] | LiteColumns,
  options: LiteScriptConvertOptions,
): LiteColumns {
  return decodeLiteSoa(
    liteMbt.js_lite_convert_script_soa(toLiteSoa(input), encodeLiteScriptConvertOptions(options)),
  );
}

export async function convertScriptLiteColumns(
  input: readonly LiteRecord[] | LiteColumns,
  options: LiteScriptConvertOptions,
): Promise<LiteColumns> {
  return convertScriptLiteColumnsSync(input, options);
}

export function convertScriptLiteSync(
  input: readonly LiteRecord[] | LiteColumns,
  options: LiteScriptConvertOptions,
): LiteRecord[] {
  return convertScriptLiteColumnsSync(input, options).toRecords();
}

export async function convertScriptLite(
  input: readonly LiteRecord[] | LiteColumns,
  options: LiteScriptConvertOptions,
): Promise<LiteRecord[]> {
  return convertScriptLiteSync(input, options);
}

export function convertScriptTextLiteSync(text: string, options: LiteScriptConvertOptions): string {
  return liteMbt.js_lite_convert_script_text(
    text,
    options.direction,
    encodeLiteScriptConvertCustom(options.customEntries ?? []),
  );
}

export async function convertScriptTextLite(
  text: string,
  options: LiteScriptConvertOptions,
): Promise<string> {
  return convertScriptTextLiteSync(text, options);
}

export function alignBatchesLiteColumnsSync(
  batches: readonly (readonly LiteRecord[] | LiteColumns)[],
  options?: LiteAlignOptions,
): LiteAlignBatchesResult {
  return unpackLiteAlignBatches(
    liteMbt.js_lite_align_batches_soa(packLiteBatches(batches), encodeLiteAlignOptions(options)),
  );
}

export async function alignBatchesLiteColumns(
  batches: readonly (readonly LiteRecord[] | LiteColumns)[],
  options?: LiteAlignOptions,
): Promise<LiteAlignBatchesResult> {
  return alignBatchesLiteColumnsSync(batches, options);
}

export function alignBatchesLiteSync(
  batches: readonly (readonly LiteRecord[] | LiteColumns)[],
  options?: LiteAlignOptions,
): LiteAlignBatchesResult<LiteRecord[][]> {
  const result = alignBatchesLiteColumnsSync(batches, options);
  return {
    batches: result.batches.map((c) => c.toRecords()),
    estimates: result.estimates,
  };
}

export async function alignBatchesLite(
  batches: readonly (readonly LiteRecord[] | LiteColumns)[],
  options?: LiteAlignOptions,
): Promise<LiteAlignBatchesResult<LiteRecord[][]>> {
  return alignBatchesLiteSync(batches, options);
}

export function curateLiteColumnsSync(
  batches: readonly (readonly LiteRecord[] | LiteColumns)[],
  options?: LiteCurateOptions,
): LiteCurateResult<LiteColumns[]> {
  const tolerance =
    Math.max(0, Math.min(0xffffffff, Math.trunc(options?.timeToleranceMs ?? 0))) >>> 0;
  return unpackLiteCurateBatches(
    liteMbt.js_lite_curate_batches_soa(
      packLiteBatches(batches),
      encodeLiteAlignOptions(options),
      tolerance,
      options?.applyAlignment === true,
    ),
  );
}

export async function curateLiteColumns(
  batches: readonly (readonly LiteRecord[] | LiteColumns)[],
  options?: LiteCurateOptions,
): Promise<LiteCurateResult<LiteColumns[]>> {
  return curateLiteColumnsSync(batches, options);
}

export function curateLiteSync(
  batches: readonly (readonly LiteRecord[] | LiteColumns)[],
  options?: LiteCurateOptions,
): LiteCurateResult {
  const result = curateLiteColumnsSync(batches, options);
  return {
    batches: result.batches.map((c) => c.toRecords()),
    report: result.report,
  };
}

export async function curateLite(
  batches: readonly (readonly LiteRecord[] | LiteColumns)[],
  options?: LiteCurateOptions,
): Promise<LiteCurateResult> {
  return curateLiteSync(batches, options);
}
