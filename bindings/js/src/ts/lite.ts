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
  LITE_PLUGIN_IDS,
  canonicalLiteAdapterId,
  canonicalLitePluginId,
  createEmptyLiteClient,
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
  parseLiteAlignEstimates,
  parseLiteAnalyticsReport,
  parseLiteContentStatsReport,
  parseLiteCurateReport,
  parseLiteDailyHeatmapReport,
  parseLiteFieldStatsReport,
  parseLiteFindPeakReport,
  parseLiteHeatmapReport,
  parseLiteProcessReport,
  parseLiteWatermarkReport,
  toLiteBytes,
  unpackLiteAlignBatches,
  unpackLiteCurateBatches,
  unpackLitePackedBatches,
  unpackLiteProcessWithReport,
  type LiteAdapterModule,
  type LiteAlignBatchesResult,
  type LiteAlignEstimate,
  type LiteAlignOptions,
  type LiteAnalyticsMethod,
  type LiteAnalyticsOptions,
  type LiteAnalyticsReportFor,
  type LiteBlacklistRuleStats,
  type LiteChunkInfo,
  type LiteChunkedOptions,
  type LiteClient,
  type LiteColumns,
  type LiteContentStatsEntry,
  type LiteContentStatsReport,
  type LiteConvertOptions,
  type LiteConvertResult,
  type LiteCrossMatch,
  type LiteCurateOptions,
  type LiteCurateReport,
  type LiteCurateResult,
  type LiteDailyCount,
  type LiteDailyHeatmapReport,
  type LiteDetectorModule,
  type LiteEmbedMode,
  type LiteExportOptions,
  type LiteExporterModule,
  type LiteFieldStatsReport,
  type LiteForceRule,
  type LiteHeatmapPoint,
  type LiteHeatmapReport,
  type LiteImportOptions,
  type LiteInput,
  type LiteNoopModule,
  type LiteNumericFieldCount,
  type LitePipelineResult,
  type LitePipelineStep,
  type LitePipelineStepReport,
  type LitePluginCallResult,
  type LitePluginId,
  type LitePluginInput,
  type LitePluginModule,
  type LiteProcessModule,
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
  type LiteUseModule,
  type LiteWatermarkInjectOptions,
  type LiteWatermarkMatch,
  type LiteWatermarkVerifyOptions,
  type LiteWatermarkVerifyReport,
} from "../../../npm-shared/src/lite.js";

export type {
  LiteAdapterModule,
  LiteAlignBatchesResult,
  LiteAlignEstimate,
  LiteAlignOptions,
  LiteAnalyticsMethod,
  LiteAnalyticsOptions,
  LiteAnalyticsReportFor,
  LiteBlacklistRuleStats,
  LiteChunkInfo,
  LiteChunkedOptions,
  LiteClient,
  LiteColumns,
  LiteContentStatsEntry,
  LiteContentStatsReport,
  LiteConvertOptions,
  LiteConvertResult,
  LiteCrossMatch,
  LiteCurateOptions,
  LiteCurateReport,
  LiteCurateResult,
  LiteDailyCount,
  LiteDailyHeatmapReport,
  LiteDetectorModule,
  LiteEmbedMode,
  LiteExportOptions,
  LiteExporterModule,
  LiteFieldStatsReport,
  LiteForceRule,
  LiteHeatmapPoint,
  LiteHeatmapReport,
  LiteImportOptions,
  LiteInput,
  LiteNoopModule,
  LiteNumericFieldCount,
  LitePipelineResult,
  LitePipelineStep,
  LitePipelineStepReport,
  LitePluginCallResult,
  LitePluginId,
  LitePluginInput,
  LitePluginModule,
  LiteProcessModule,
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
  LiteUseModule,
  LiteWatermarkInjectOptions,
  LiteWatermarkMatch,
  LiteWatermarkVerifyOptions,
  LiteWatermarkVerifyReport,
};
export * from "./lite-modules.js";
export {
  supportsWasmGc,
  detectWasmCapability,
  detectRuntimeProfile,
  isMemoryUnderPressure,
  selectRecommendedBackend,
  type WasmCapability,
  type HostTier,
  type RuntimeKind,
  type RuntimeProfile,
  type RuntimeProfileOptions,
  type BackendSelectionInput,
} from "../../../npm-shared/src/runtime.js";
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
  LITE_PLUGIN_IDS,
  canonicalLiteAdapterId,
  canonicalLitePluginId,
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
  parseLiteAlignEstimates,
  parseLiteAnalyticsReport,
  parseLiteContentStatsReport,
  parseLiteCurateReport,
  parseLiteDailyHeatmapReport,
  parseLiteFieldStatsReport,
  parseLiteFindPeakReport,
  parseLiteHeatmapReport,
  parseLiteProcessReport,
  parseLiteWatermarkReport,
  unpackLiteAlignBatches,
  unpackLiteCurateBatches,
  unpackLitePackedBatches,
  unpackLiteProcessWithReport,
};

const textDecoder = /*@__PURE__*/ new TextDecoder();

function toRecordsArray(input: readonly LiteRecord[] | LiteColumns): readonly LiteRecord[] {
  return isLiteColumns(input) ? input.toRecords() : input;
}

function toBatchArrays(
  batches: readonly (readonly LiteRecord[] | LiteColumns)[],
): (readonly LiteRecord[])[] {
  return batches.map((b) => (isLiteColumns(b) ? b.toRecords() : b));
}

function toLiteSoa(input: readonly LiteRecord[] | LiteColumns): Uint8Array {
  return isLiteColumns(input) ? input.raw : encodeLiteSoa(input);
}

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
  return liteMbt.js_lite_process_records(toRecordsArray(input), options ?? null) as LiteRecord[];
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
  const optsBytes = encodeLiteProcessOptions(options);
  return decodeLiteSoa(liteMbt.js_lite_process_soa(toLiteSoa(input), optsBytes));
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
  const optsBytes = encodeLiteProcessOptions(options);
  return unpackLiteProcessWithReport(
    liteMbt.js_lite_process_soa_with_report(toLiteSoa(input), optsBytes),
  );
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
  const [records, reportJson] = liteMbt.js_lite_process_records_with_report(
    toRecordsArray(input),
    options ?? null,
  ) as [LiteRecord[], string];
  return { records, report: parseLiteProcessReport(reportJson) };
}

export async function processLiteWithReport(
  input: readonly LiteRecord[] | LiteColumns,
  options?: LiteProcessOptions,
): Promise<LiteProcessResult<LiteRecord[]>> {
  return processLiteWithReportSync(input, options);
}

export function timelineLiteSync(
  input: readonly LiteRecord[] | LiteColumns,
  options?: LiteProcessOptions,
): LiteProcessResult<LiteRecord[]> {
  const [records, reportJson] = liteMbt.js_lite_timeline_records(
    toRecordsArray(input),
    options ?? null,
  ) as [LiteRecord[], string];
  return { records, report: parseLiteProcessReport(reportJson) };
}

export async function timelineLite(
  input: readonly LiteRecord[] | LiteColumns,
  options?: LiteProcessOptions,
): Promise<LiteProcessResult<LiteRecord[]>> {
  return timelineLiteSync(input, options);
}

export function detaoluLiteSync(
  input: readonly LiteRecord[] | LiteColumns,
  options?: LiteProcessOptions,
): LiteProcessResult<LiteRecord[]> {
  const [records, reportJson] = liteMbt.js_lite_detaolu_records(
    toRecordsArray(input),
    options ?? null,
  ) as [LiteRecord[], string];
  return { records, report: parseLiteProcessReport(reportJson) };
}

export async function detaoluLite(
  input: readonly LiteRecord[] | LiteColumns,
  options?: LiteProcessOptions,
): Promise<LiteProcessResult<LiteRecord[]>> {
  return detaoluLiteSync(input, options);
}

export function transformLiteSync(
  input: readonly LiteRecord[] | LiteColumns,
  options?: LiteProcessOptions,
): LiteProcessResult<LiteRecord[]> {
  const [records, reportJson] = liteMbt.js_lite_transform_records(
    toRecordsArray(input),
    options ?? null,
  ) as [LiteRecord[], string];
  return { records, report: parseLiteProcessReport(reportJson) };
}

export async function transformLite(
  input: readonly LiteRecord[] | LiteColumns,
  options?: LiteProcessOptions,
): Promise<LiteProcessResult<LiteRecord[]>> {
  return transformLiteSync(input, options);
}

export function injectWatermarkLiteSync(
  input: readonly LiteRecord[] | LiteColumns,
  options?: LiteProcessOptions,
): LiteProcessResult<LiteRecord[]> {
  const [records, reportJson] = liteMbt.js_lite_inject_watermark_records(
    toRecordsArray(input),
    options ?? null,
  ) as [LiteRecord[], string];
  return { records, report: parseLiteProcessReport(reportJson) };
}

export async function injectWatermarkLite(
  input: readonly LiteRecord[] | LiteColumns,
  options?: LiteProcessOptions,
): Promise<LiteProcessResult<LiteRecord[]>> {
  return injectWatermarkLiteSync(input, options);
}

export function alignAndMergeLiteSync(
  batches: readonly (readonly LiteRecord[] | LiteColumns)[],
  options?: LiteAlignOptions,
): LiteRecord[] {
  return liteMbt.js_lite_align_merge_records(
    toBatchArrays(batches),
    options ?? null,
  ) as LiteRecord[];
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
  const raw = liteMbt.js_lite_verify_watermark_records(
    toRecordsArray(input),
    secret,
    expectedResourceKey ?? "",
  );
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
  return liteMbt.js_lite_strip_watermark_records(toRecordsArray(input)) as LiteRecord[];
}

export async function stripWatermarkLite(
  input: readonly LiteRecord[] | LiteColumns,
): Promise<LiteRecord[]> {
  return stripWatermarkLiteSync(input);
}

function analyticsLiteJsonSync(
  input: readonly LiteRecord[] | LiteColumns,
  method: LiteAnalyticsMethod,
  options?: LiteAnalyticsOptions,
): string {
  return liteMbt.js_lite_analytics_records(
    toRecordsArray(input),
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
  return liteMbt.js_lite_convert_script_records(
    toRecordsArray(input),
    encodeLiteScriptConvertOptions(options),
  ) as LiteRecord[];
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
    options.regional === true,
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
  const [aligned, estimatesJson] = liteMbt.js_lite_align_batches_records(
    toBatchArrays(batches),
    options ?? null,
  ) as [LiteRecord[][], string];
  return {
    batches: aligned,
    estimates: estimatesJson.length > 0 ? parseLiteAlignEstimates(estimatesJson) : [],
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
  const tolerance =
    Math.max(0, Math.min(0xffffffff, Math.trunc(options?.timeToleranceMs ?? 0))) >>> 0;
  const [resultBatches, reportJson] = liteMbt.js_lite_curate_batches_records(
    toBatchArrays(batches),
    options ?? null,
    tolerance,
    options?.applyAlignment === true,
  ) as [LiteRecord[][], string];
  return {
    batches: resultBatches,
    report: parseLiteCurateReport(reportJson),
  };
}

export async function curateLite(
  batches: readonly (readonly LiteRecord[] | LiteColumns)[],
  options?: LiteCurateOptions,
): Promise<LiteCurateResult> {
  return curateLiteSync(batches, options);
}

/**
 * Create a tree-shakeable Lite client (mirroring Full JS `createClient()`).
 * Register only needed adapters/exporters/plugins via `client.use(...)`, or `client.use(liteAll)`.
 */
export function createLiteClient(): LiteClient {
  return createEmptyLiteClient();
}
