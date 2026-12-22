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
  encodeLiteAnalyticsOptions,
  encodeLiteExportOptions,
  encodeLiteForceRules,
  encodeLiteImportOptions,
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
import {
  LITE_OP_ALIGN_BATCHES_SOA,
  LITE_OP_ALIGN_MERGE_SOA,
  LITE_OP_ANALYTICS,
  LITE_OP_CONVERT_SCRIPT_SOA,
  LITE_OP_CURATE_BATCHES_SOA,
  LITE_OP_DETECT,
  LITE_OP_EXPORT_FROM_SOA,
  LITE_OP_IMPORT_SOA,
  LITE_OP_PROCESS_SOA,
  LITE_OP_PROCESS_SOA_WITH_REPORT,
  LITE_OP_STRIP_WATERMARK,
  LITE_OP_TRANSCODE,
  LITE_OP_VERIFY_WATERMARK,
  loadLiteWasm,
  packLiteFrame,
  type LiteWasmTargetOption,
} from "./lite-loader.js";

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
  encodeLiteAnalyticsOptions,
  encodeLiteExportOptions,
  encodeLiteForceRules,
  encodeLiteImportOptions,
  encodeLiteProcessOptions,
  encodeLiteScriptConvertCustom,
  encodeLiteScriptConvertOptions,
  encodeLiteSoa,
  encodeLiteTimelineSegments,
  encodeLiteTranscodeOptions,
  packLiteBatches,
  parseLiteAnalyticsReport,
  parseLiteContentStatsReport,
  parseLiteCurateReport,
  parseLiteDailyHeatmapReport,
  parseLiteFieldStatsReport,
  parseLiteFindPeakReport,
  parseLiteHeatmapReport,
  parseLiteWatermarkReport,
  unpackLiteAlignBatches,
  unpackLiteCurateBatches,
  unpackLitePackedBatches,
  unpackLiteProcessWithReport,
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

export async function processLiteColumnsWithReport(
  input: readonly LiteRecord[] | LiteColumns,
  options?: LiteProcessOptions & LiteWasmOptions,
): Promise<{ columns: LiteColumns; report: LiteProcessReport }> {
  const abi = await loadLiteWasm(options?.target ?? "auto");
  const soaBytes = isLiteColumns(input) ? input.raw : encodeLiteSoa(input);
  const optsBytes = encodeLiteProcessOptions(options);
  const frame = packLiteFrame("", "", optsBytes, soaBytes);
  return unpackLiteProcessWithReport(abi.call(LITE_OP_PROCESS_SOA_WITH_REPORT, frame));
}

export async function processLiteWithReport(
  input: readonly LiteRecord[] | LiteColumns,
  options?: LiteProcessOptions & LiteWasmOptions,
): Promise<LiteProcessResult<LiteRecord[]>> {
  const { columns, report } = await processLiteColumnsWithReport(input, options);
  return { records: columns.toRecords(), report };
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

function toLiteSoa(input: readonly LiteRecord[] | LiteColumns): Uint8Array {
  return isLiteColumns(input) ? input.raw : encodeLiteSoa(input);
}

async function analyticsLiteJson(
  input: readonly LiteRecord[] | LiteColumns,
  method: LiteAnalyticsMethod,
  options?: LiteAnalyticsOptions & LiteWasmOptions,
): Promise<string> {
  const abi = await loadLiteWasm(options?.target ?? "auto");
  const frame = packLiteFrame(method, "", encodeLiteAnalyticsOptions(options), toLiteSoa(input));
  return textDecoder.decode(abi.call(LITE_OP_ANALYTICS, frame));
}

export async function analyticsLite<M extends LiteAnalyticsMethod>(
  input: readonly LiteRecord[] | LiteColumns,
  method: M,
  options?: LiteAnalyticsOptions & LiteWasmOptions,
): Promise<LiteAnalyticsReportFor<M>> {
  return parseLiteAnalyticsReport(method, await analyticsLiteJson(input, method, options));
}

export async function heatmapLite(
  input: readonly LiteRecord[] | LiteColumns,
  options?: LiteAnalyticsOptions & LiteWasmOptions,
): Promise<LiteHeatmapReport> {
  return parseLiteHeatmapReport(await analyticsLiteJson(input, "heatmap", options));
}

export async function findPeakLite(
  input: readonly LiteRecord[] | LiteColumns,
  options?: LiteAnalyticsOptions & LiteWasmOptions,
): Promise<LiteHeatmapPoint> {
  return parseLiteFindPeakReport(await analyticsLiteJson(input, "find_peak", options));
}

export async function contentStatsLite(
  input: readonly LiteRecord[] | LiteColumns,
  options?: LiteAnalyticsOptions & LiteWasmOptions,
): Promise<LiteContentStatsReport> {
  return parseLiteContentStatsReport(await analyticsLiteJson(input, "content_stats", options));
}

export async function fieldStatsLite(
  input: readonly LiteRecord[] | LiteColumns,
  options?: LiteAnalyticsOptions & LiteWasmOptions,
): Promise<LiteFieldStatsReport> {
  return parseLiteFieldStatsReport(await analyticsLiteJson(input, "field_stats", options));
}

export async function dailyHeatmapLite(
  input: readonly LiteRecord[] | LiteColumns,
  options?: LiteAnalyticsOptions & LiteWasmOptions,
): Promise<LiteDailyHeatmapReport> {
  return parseLiteDailyHeatmapReport(await analyticsLiteJson(input, "daily_heatmap", options));
}

export async function convertScriptLiteColumns(
  input: readonly LiteRecord[] | LiteColumns,
  options: LiteScriptConvertOptions & LiteWasmOptions,
): Promise<LiteColumns> {
  const abi = await loadLiteWasm(options.target ?? "auto");
  const frame = packLiteFrame("", "", encodeLiteScriptConvertOptions(options), toLiteSoa(input));
  return decodeLiteSoa(abi.call(LITE_OP_CONVERT_SCRIPT_SOA, frame));
}

export async function convertScriptLite(
  input: readonly LiteRecord[] | LiteColumns,
  options: LiteScriptConvertOptions & LiteWasmOptions,
): Promise<LiteRecord[]> {
  return (await convertScriptLiteColumns(input, options)).toRecords();
}

export async function convertScriptTextLite(
  text: string,
  options: LiteScriptConvertOptions & LiteWasmOptions,
): Promise<string> {
  const single = encodeLiteSoa([
    {
      id: "",
      positionMs: 0,
      placement: LITE_PLACEMENT_SCROLL_RTL,
      colorRgb: 0xffffff,
      gradEndRgb: -1,
      likeCount: -1,
      fontSize: 25,
      opacity: -1,
      sendTime: 0,
      author: "",
      text,
      sourceTag: "",
      flags: 0,
    },
  ]);
  const abi = await loadLiteWasm(options.target ?? "auto");
  const frame = packLiteFrame("", "", encodeLiteScriptConvertOptions(options), single);
  return decodeLiteSoa(abi.call(LITE_OP_CONVERT_SCRIPT_SOA, frame)).textAt(0);
}

export async function alignBatchesLiteColumns(
  batches: readonly (readonly LiteRecord[] | LiteColumns)[],
  options?: LiteAlignOptions & LiteWasmOptions,
): Promise<LiteAlignBatchesResult> {
  const abi = await loadLiteWasm(options?.target ?? "auto");
  const frame = packLiteFrame("", "", encodeLiteAlignOptions(options), packLiteBatches(batches));
  return unpackLiteAlignBatches(abi.call(LITE_OP_ALIGN_BATCHES_SOA, frame));
}

export async function alignBatchesLite(
  batches: readonly (readonly LiteRecord[] | LiteColumns)[],
  options?: LiteAlignOptions & LiteWasmOptions,
): Promise<LiteAlignBatchesResult<LiteRecord[][]>> {
  const result = await alignBatchesLiteColumns(batches, options);
  return {
    batches: result.batches.map((c) => c.toRecords()),
    estimates: result.estimates,
  };
}

export async function curateLiteColumns(
  batches: readonly (readonly LiteRecord[] | LiteColumns)[],
  options?: LiteCurateOptions & LiteWasmOptions,
): Promise<LiteCurateResult<LiteColumns[]>> {
  const abi = await loadLiteWasm(options?.target ?? "auto");
  const tolerance =
    Math.max(0, Math.min(0xffffffff, Math.trunc(options?.timeToleranceMs ?? 0))) >>> 0;
  const frame = packLiteFrame(
    String(tolerance),
    options?.applyAlignment === true ? "1" : "0",
    encodeLiteAlignOptions(options),
    packLiteBatches(batches),
  );
  return unpackLiteCurateBatches(abi.call(LITE_OP_CURATE_BATCHES_SOA, frame));
}

export async function curateLite(
  batches: readonly (readonly LiteRecord[] | LiteColumns)[],
  options?: LiteCurateOptions & LiteWasmOptions,
): Promise<LiteCurateResult> {
  const result = await curateLiteColumns(batches, options);
  return {
    batches: result.batches.map((c) => c.toRecords()),
    report: result.report,
  };
}
