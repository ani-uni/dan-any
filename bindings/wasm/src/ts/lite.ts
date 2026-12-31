// `@ani-uni/dan-any/lite` — Zero-protobuf, zero-DOM lightweight WASM entry point.

import {
  LITE_FLAG_BILI_NATIVE_MODE7,
  LITE_FLAG_BILI_NATIVE_MODE8,
  LITE_FLAG_BILI_NATIVE_MODE9,
  LITE_FLAG_BILI_NATIVE_MASK,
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
  buildLiteClient,
  canonicalLiteAdapterId,
  canonicalLitePluginId,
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
  LiteWasmTargetOption,
};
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
  LITE_FLAG_BILI_NATIVE_MODE7,
  LITE_FLAG_BILI_NATIVE_MODE8,
  LITE_FLAG_BILI_NATIVE_MODE9,
  LITE_FLAG_BILI_NATIVE_MASK,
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
  encodeLiteImportOptions,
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

const EMPTY = /*@__PURE__*/ new Uint8Array(0);
const textDecoder = /*@__PURE__*/ new TextDecoder();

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

export async function timelineLite(
  input: readonly LiteRecord[] | LiteColumns,
  options?: LiteProcessOptions & LiteWasmOptions,
): Promise<LiteProcessResult<LiteRecord[]>> {
  return processLiteWithReport(input, options);
}

export async function detaoluLite(
  input: readonly LiteRecord[] | LiteColumns,
  options?: LiteProcessOptions & LiteWasmOptions,
): Promise<LiteProcessResult<LiteRecord[]>> {
  return processLiteWithReport(input, options);
}

export async function transformLite(
  input: readonly LiteRecord[] | LiteColumns,
  options?: LiteProcessOptions & LiteWasmOptions,
): Promise<LiteProcessResult<LiteRecord[]>> {
  return processLiteWithReport(input, options);
}

export async function injectWatermarkLite(
  input: readonly LiteRecord[] | LiteColumns,
  options?: LiteProcessOptions & LiteWasmOptions,
): Promise<LiteProcessResult<LiteRecord[]>> {
  return processLiteWithReport(input, options);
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

function makeSingleTextSoa(text: string): Uint8Array {
  return encodeLiteSoa([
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
}

export async function convertScriptTextLite(
  text: string,
  options: LiteScriptConvertOptions & LiteWasmOptions,
): Promise<string> {
  const abi = await loadLiteWasm(options.target ?? "auto");
  const frame = packLiteFrame(
    "",
    "",
    encodeLiteScriptConvertOptions(options),
    makeSingleTextSoa(text),
  );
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

/** Initialize Lite WASM and return a symmetric synchronous LiteClient sharing Full's adapter & plugin IDs. */
export async function createLiteClient(options?: LiteWasmOptions): Promise<LiteClient> {
  const target = options?.target ?? "auto";
  const abi = await loadLiteWasm(target);
  const importCols = (
    input: LiteInput,
    adapterId: string,
    opts?: LiteImportOptions,
  ): LiteColumns => {
    const frame = packLiteFrame(adapterId, "", encodeLiteImportOptions(opts), toLiteBytes(input));
    return decodeLiteSoa(abi.call(LITE_OP_IMPORT_SOA, frame));
  };
  return buildLiteClient({
    detect: (input, opts) => {
      const frame = packLiteFrame(
        opts?.filename ?? "",
        opts?.contentType ?? "",
        EMPTY,
        toLiteBytes(input),
      );
      const out = abi.call(LITE_OP_DETECT, frame);
      if (out.byteLength === 0) return null;
      const id = textDecoder.decode(out);
      return id.length > 0 ? id : null;
    },
    import: (input, adapterId, opts) => importCols(input, adapterId, opts).toRecords(),
    importObject: (parsed, adapterId, opts) => {
      if (parsed === null || parsed === undefined) return [];
      const jsonText = typeof parsed === "string" ? parsed : JSON.stringify(parsed);
      return importCols(jsonText, adapterId, opts).toRecords();
    },
    importColumns: importCols,
    importChunked: (input, adapterId, opts) =>
      importLiteChunked(input, adapterId, { ...opts, target }),
    export: (input, targetAdapterId, opts) => {
      const frame = packLiteFrame(
        "",
        targetAdapterId,
        encodeLiteExportOptions(opts),
        toLiteSoa(input),
      );
      return abi.call(LITE_OP_EXPORT_FROM_SOA, frame);
    },
    transcode: (input, srcAdapterId, dstAdapterId, opts) => {
      const frame = packLiteFrame(
        srcAdapterId,
        dstAdapterId,
        encodeLiteTranscodeOptions(opts),
        toLiteBytes(input),
      );
      return abi.call(LITE_OP_TRANSCODE, frame);
    },
    processWithReport: (input, opts) => {
      const frame = packLiteFrame("", "", encodeLiteProcessOptions(opts), toLiteSoa(input));
      const { columns, report } = unpackLiteProcessWithReport(
        abi.call(LITE_OP_PROCESS_SOA_WITH_REPORT, frame),
      );
      return { records: columns.toRecords(), report };
    },
    analytics: (input, method, opts) => {
      const frame = packLiteFrame(method, "", encodeLiteAnalyticsOptions(opts), toLiteSoa(input));
      return parseLiteAnalyticsReport(
        method,
        textDecoder.decode(abi.call(LITE_OP_ANALYTICS, frame)),
      );
    },
    convertScript: (input, opts) => {
      const frame = packLiteFrame("", "", encodeLiteScriptConvertOptions(opts), toLiteSoa(input));
      return decodeLiteSoa(abi.call(LITE_OP_CONVERT_SCRIPT_SOA, frame)).toRecords();
    },
    convertScriptText: (text, opts) => {
      const frame = packLiteFrame(
        "",
        "",
        encodeLiteScriptConvertOptions(opts),
        makeSingleTextSoa(text),
      );
      return decodeLiteSoa(abi.call(LITE_OP_CONVERT_SCRIPT_SOA, frame)).textAt(0);
    },
    alignBatches: (batches, opts) => {
      const frame = packLiteFrame("", "", encodeLiteAlignOptions(opts), packLiteBatches(batches));
      const result = unpackLiteAlignBatches(abi.call(LITE_OP_ALIGN_BATCHES_SOA, frame));
      return { batches: result.batches.map((c) => c.toRecords()), estimates: result.estimates };
    },
    alignAndMerge: (batches, opts) => {
      const frame = packLiteFrame("", "", encodeLiteAlignOptions(opts), packLiteBatches(batches));
      return decodeLiteSoa(abi.call(LITE_OP_ALIGN_MERGE_SOA, frame)).toRecords();
    },
    curate: (batches, opts) => {
      const tolerance =
        Math.max(0, Math.min(0xffffffff, Math.trunc(opts?.timeToleranceMs ?? 0))) >>> 0;
      const frame = packLiteFrame(
        String(tolerance),
        opts?.applyAlignment === true ? "1" : "0",
        encodeLiteAlignOptions(opts),
        packLiteBatches(batches),
      );
      const result = unpackLiteCurateBatches(abi.call(LITE_OP_CURATE_BATCHES_SOA, frame));
      return { batches: result.batches.map((c) => c.toRecords()), report: result.report };
    },
    verifyWatermark: (input, secret, expectedResourceKey) => {
      const frame = packLiteFrame(secret, expectedResourceKey ?? "", EMPTY, toLiteSoa(input));
      return parseLiteWatermarkReport(
        textDecoder.decode(abi.call(LITE_OP_VERIFY_WATERMARK, frame)),
      );
    },
    stripWatermark: (input) => {
      const frame = packLiteFrame("", "", EMPTY, toLiteSoa(input));
      return decodeLiteSoa(abi.call(LITE_OP_STRIP_WATERMARK, frame)).toRecords();
    },
  });
}
