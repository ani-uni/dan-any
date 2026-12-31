// Shared Lite engine TypeScript types and zero-copy DLT2 columnar SoA codec.
// Zero dependencies on @bufbuild/protobuf or full DanmakuBundle runtime.

export const LITE_PLACEMENT_UNSPECIFIED = 0;
export const LITE_PLACEMENT_SCROLL_RTL = 1;
export const LITE_PLACEMENT_SCROLL_LTR = 2;
export const LITE_PLACEMENT_TOP = 3;
export const LITE_PLACEMENT_BOTTOM = 4;

export const LITE_FLAG_HAS_GRADIENT = 1;
export const LITE_FLAG_DOWNGRADED = 2;
export const LITE_FLAG_PROTECTED = 4;
export const LITE_FLAG_FROM_LIVE = 8;
export const LITE_FLAG_LOSSY_REIMPORT = 16;
/** Raw Bilibili native mode, not inferred from the text content. */
export const LITE_FLAG_BILI_NATIVE_MODE7 = 32;
export const LITE_FLAG_BILI_NATIVE_MODE8 = 64;
export const LITE_FLAG_BILI_NATIVE_MODE9 = 128;
export const LITE_FLAG_BILI_NATIVE_MASK = 224;

export interface LiteRecord {
  id: string;
  positionMs: number;
  /** Standard danmaku mode: 1=scroll, 4=bottom, 5=top, 6=reverse */
  placement: number;
  /** 24-bit RGB color (0x000000 - 0xFFFFFF) */
  colorRgb: number;
  /** 24-bit gradient end RGB, or -1 if no gradient */
  gradEndRgb: number;
  /** Platform like/upvote count, or -1 if platform has no like signal */
  likeCount: number;
  /** Font size in px (default 25) */
  fontSize: number;
  /** Opacity 0-100, or -1 if unspecified */
  opacity: number;
  /** Unix send timestamp in seconds (0 if absent) */
  sendTime: number;
  /** Author id or hash */
  author: string;
  /** Danmaku text body */
  text: string;
  /** Origin adapter/source tag (optional on input, always present on decode) */
  sourceTag?: string;
  /** Record flags bitmask (optional on input, always present on decode) */
  flags?: number;
}

export interface LiteColumns {
  readonly count: number;
  readonly positionMs: Uint32Array;
  /** Alias of positionMs. */
  readonly posMs: Uint32Array;
  /** Low 24 bits = RGB color, high 8 bits = placement */
  readonly colorMode: Uint32Array;
  /** -1 if no gradient, else 24-bit RGB */
  readonly gradEndRgb: Int32Array;
  /** -1 if no like signal, else >= 0 */
  readonly likeCount: Int32Array;
  /** Low 16 bits = fontSize, high 16 bits = opacity + 1 (0 means unspecified) */
  readonly fontSizeOpacity: Uint32Array;
  readonly sendTimeLo: Uint32Array;
  readonly sendTimeHi: Int32Array;
  readonly flags: Uint32Array;
  readonly textEnds: Uint32Array;
  readonly idEnds: Uint32Array;
  readonly authorEnds: Uint32Array;
  readonly sourceEnds: Uint32Array;
  readonly textPool: Uint8Array;
  readonly idPool: Uint8Array;
  readonly authorPool: Uint8Array;
  readonly sourcePool: Uint8Array;
  /** Backing DLT2 buffer (can be passed directly to exportLite without re-encoding). */
  readonly raw: Uint8Array;
  textAt(index: number): string;
  idAt(index: number): string;
  authorAt(index: number): string;
  sourceAt(index: number): string;
  sendTimeAt(index: number): number;
  sliceRecords(start: number, end: number): LiteRecord[];
  toRecords(): LiteRecord[];
}

export interface LiteChunkInfo {
  readonly processed: number;
  readonly total: number;
}

export interface LiteChunkedOptions extends LiteImportOptions {
  /** Number of records per chunk callback (default 1000). */
  chunkSize?: number;
  onChunk: (records: LiteRecord[], info: LiteChunkInfo) => void | Promise<void>;
}

export interface LiteImportOptions {
  /** Optional hint for detectLite */
  filename?: string;
  contentType?: string;
  /** Accept inputs whose dan-any export marker fails verification (default: reject) */
  allowLossyReimport?: boolean;
}

export type LiteEmbedMode = "embed" | "lossy" | "none";

export interface LiteExportOptions {
  biliXmlLegacyP8?: boolean;
  ddplayEmitColorV2?: boolean;
  /** Inject the dan-any lossy export marker record (default: true). Ignored when `embedMode` is specified. */
  lossyMarker?: boolean;
  /** Export embedding mode matching Full `ExportEmbedMode`: `"lossy"` injects Lite marker, `"none"` omits marker, `"embed"` throws in Lite. */
  embedMode?: LiteEmbedMode;
  assPlayResX?: number;
  assPlayResY?: number;
  assReferenceHeight?: number;
  assFontName?: string;
  assBaseFontSize?: number;
  assBold?: boolean;
  assOutline?: number;
  assOpacity?: number;
  assBottomReservePx?: number;
  assScrollArea?: number;
  assTopArea?: number;
  assBottomIgnoreReserve?: boolean;
  assScrollTimeMs?: number;
  assFixTimeMs?: number;
  assLineGap?: number;
  assSideMargin?: number;
  assDropOverflow?: boolean;
}

export interface LiteTimelineSegment {
  clipStartMs: number | bigint;
  clipEndMs?: number | bigint;
  offsetMs: number | bigint;
  scaleRatio?: number;
}

export interface LiteScriptConvertCustomEntry {
  from: string;
  to: string;
}

export interface LiteForceRule {
  pattern: string;
  replacement: string;
  isRegex?: boolean;
  flags?: string;
}

export interface LiteProcessOptions {
  clipStartMs?: number;
  clipEndMs?: number;
  offsetMs?: number | bigint;
  scaleRatio?: number;
  sourceDurationMs?: number | bigint;
  targetDurationMs?: number | bigint;
  negativePolicy?: string;
  timelineSegments?: LiteTimelineSegment[];
  blockedWords?: string;
  whitelist?: string;
  keepWhitelistUntouched?: boolean;
  forceRules?: LiteForceRule[];
  minLikes?: number;
  scriptConvert?: "simplified" | "traditional";
  scriptConvertCustom?: LiteScriptConvertCustomEntry[];
  scriptConvertRegional?: boolean;
  groupBucketMs?: number;
  timePointToleranceMs?: number;
  timeWindowMs?: number;
  maxEditDistance?: number;
  maxCosine?: number;
  trimEnding?: boolean;
  trimSpace?: boolean;
  trimWidth?: boolean;
  /** Explicit dedupe switch; unset preserves legacy auto-detection from bucket/tolerance. */
  dedupe?: boolean;
  sortByPosition?: boolean;
  blacklistSampleLimit?: number;
  crossMode?: boolean;
  stripCountSuffix?: boolean;
  appendCountSuffix?: boolean;
  countSuffixFormat?: string;
  normalizeByDistinctSources?: boolean;
  aggregateLikes?: boolean;
  inheritGradient?: boolean;
  likeBadgeEnabled?: boolean;
  likeMinDisplay?: number;
  likeHotThreshold?: number;
  likePlatformHotThresholds?: Record<string, number>;
  likeNormalIcon?: string;
  likeHotIcon?: string;
  likeSeparator?: string;
  likeCompact?: boolean;
  maxRecords?: number;
  foldTopBottom?: boolean;
  foldReverse?: boolean;
  colorMode?: string;
  resetColorRgb?: number;
  colorPool?: readonly number[];
  preserveGradient?: boolean;
  onlyRecolorWhite?: boolean;
  forceRecolorPlatforms?: readonly string[];
  gradientSkin?: string;
  gradientColors?: readonly number[];
  gradientChance?: number;
  gradientCycleMs?: number;
  randomSeed?: number | bigint;
  watermarkText?: string;
  watermarkSecret?: string;
  watermarkResourceKey?: string;
  watermarkIntervalSec?: number;
  watermarkFirstSec?: number;
  watermarkMax?: number;
  watermarkTimestampMs?: number | bigint;
  watermarkNonce?: number;
  watermarkSeed?: number | bigint;
}

export interface LiteBlacklistRuleStats {
  pattern: string;
  hitCount: number;
  samples: string[];
}

export interface LiteProcessReport {
  inputCount: number;
  timelineKeptCount: number;
  scriptConverted: number;
  filteredCount: number;
  groupedCount: number;
  outputCount: number;
  sampledDropped: number;
  placementFolded: number;
  colorChanged: number;
  gradientChanged: number;
  likeBadgesApplied: number;
  watermarksInjected: number;
  blacklistHits: LiteBlacklistRuleStats[];
  invalidPatterns: string[];
}

export interface LiteProcessResult<T = LiteRecord[]> {
  records: T;
  report: LiteProcessReport;
}

export interface LiteAlignOptions {
  referenceIndex?: number;
  /** Alias of referenceIndex. */
  referenceBatchIndex?: number;
  minMatchRatio?: number;
  minEffectiveRatio?: number;
  minConsensusRatio?: number;
  offsetThresholdMs?: number;
  bucketMs?: number;
}

export interface LiteWatermarkMatch {
  recordId: string;
  deploymentTag: string;
  resourceHash: string;
  resourceMatched: boolean | null;
  timestampMinutes: number;
}

export interface LiteWatermarkVerifyReport {
  scannedCount: number;
  validCount: number;
  invalidSignatureCount: number;
  matches: LiteWatermarkMatch[];
  algorithmId: string;
  algorithmVersion: string;
}

export interface LiteTranscodeOptions extends LiteImportOptions, LiteExportOptions {
  process?: LiteProcessOptions;
}

export type LiteInput = Uint8Array | string;

const SOA_HEADER_BYTES = 28;
const SOA_COL_COUNT = 12;
const textDecoder = /*@__PURE__*/ new TextDecoder();
const textEncoder = /*@__PURE__*/ new TextEncoder();

export function toLiteBytes(input: LiteInput): Uint8Array {
  return typeof input === "string" ? textEncoder.encode(input) : input;
}

export function isLiteColumns(value: unknown): value is LiteColumns {
  return (
    value !== null &&
    typeof value === "object" &&
    "raw" in value &&
    (value as LiteColumns).raw instanceof Uint8Array &&
    "positionMs" in value &&
    (value as LiteColumns).positionMs instanceof Uint32Array
  );
}

/** Zero-copy DLT2 columnar view decoder. */
export function decodeLiteSoa(bytes: Uint8Array): LiteColumns {
  const aligned =
    bytes.byteOffset % 4 === 0 ? bytes : new Uint8Array(bytes.slice());
  if (
    aligned.byteLength < SOA_HEADER_BYTES ||
    aligned[0] !== 0x44 ||
    aligned[1] !== 0x4c ||
    aligned[2] !== 0x54 ||
    aligned[3] !== 0x32
  ) {
    return emptyLiteColumns();
  }
  const dv = new DataView(aligned.buffer, aligned.byteOffset, aligned.byteLength);
  const count = dv.getUint32(4, true);
  const textPoolLen = dv.getUint32(8, true);
  const idPoolLen = dv.getUint32(12, true);
  const authorPoolLen = dv.getUint32(16, true);
  const sourcePoolLen = dv.getUint32(20, true);
  if (count > 20000000) {
    return emptyLiteColumns();
  }
  const colBytes = count * 4;
  const poolsOff = SOA_HEADER_BYTES + colBytes * SOA_COL_COUNT;
  if (
    poolsOff + textPoolLen + idPoolLen + authorPoolLen + sourcePoolLen >
    aligned.byteLength
  ) {
    return emptyLiteColumns();
  }
  const base = aligned.byteOffset + SOA_HEADER_BYTES;
  const buf = aligned.buffer;
  const positionMs = new Uint32Array(buf, base, count);
  const colorMode = new Uint32Array(buf, base + colBytes, count);
  const gradEndRgb = new Int32Array(buf, base + colBytes * 2, count);
  const likeCount = new Int32Array(buf, base + colBytes * 3, count);
  const fontSizeOpacity = new Uint32Array(buf, base + colBytes * 4, count);
  const sendTimeLo = new Uint32Array(buf, base + colBytes * 5, count);
  const sendTimeHi = new Int32Array(buf, base + colBytes * 6, count);
  const flags = new Uint32Array(buf, base + colBytes * 7, count);
  const textEnds = new Uint32Array(buf, base + colBytes * 8, count);
  const idEnds = new Uint32Array(buf, base + colBytes * 9, count);
  const authorEnds = new Uint32Array(buf, base + colBytes * 10, count);
  const sourceEnds = new Uint32Array(buf, base + colBytes * 11, count);

  let tPrev = 0;
  let idPrev = 0;
  let aPrev = 0;
  let sPrev = 0;
  for (let i = 0; i < count; i++) {
    const tEnd = textEnds[i]!;
    const idEnd = idEnds[i]!;
    const aEnd = authorEnds[i]!;
    const sEnd = sourceEnds[i]!;
    if (
      tEnd < tPrev ||
      tEnd > textPoolLen ||
      idEnd < idPrev ||
      idEnd > idPoolLen ||
      aEnd < aPrev ||
      aEnd > authorPoolLen ||
      sEnd < sPrev ||
      sEnd > sourcePoolLen
    ) {
      return emptyLiteColumns();
    }
    tPrev = tEnd;
    idPrev = idEnd;
    aPrev = aEnd;
    sPrev = sEnd;
  }

  const textPool = aligned.subarray(poolsOff, poolsOff + textPoolLen);
  const idPool = aligned.subarray(poolsOff + textPoolLen, poolsOff + textPoolLen + idPoolLen);
  const authorPool = aligned.subarray(
    poolsOff + textPoolLen + idPoolLen,
    poolsOff + textPoolLen + idPoolLen + authorPoolLen,
  );
  const sourcePool = aligned.subarray(
    poolsOff + textPoolLen + idPoolLen + authorPoolLen,
    poolsOff + textPoolLen + idPoolLen + authorPoolLen + sourcePoolLen,
  );

  const textAt = (i: number): string => {
    const start = i === 0 ? 0 : textEnds[i - 1]!;
    const end = textEnds[i]!;
    return start === end ? "" : textDecoder.decode(textPool.subarray(start, end));
  };
  const idAt = (i: number): string => {
    const start = i === 0 ? 0 : idEnds[i - 1]!;
    const end = idEnds[i]!;
    return start === end ? "" : textDecoder.decode(idPool.subarray(start, end));
  };
  const authorAt = (i: number): string => {
    const start = i === 0 ? 0 : authorEnds[i - 1]!;
    const end = authorEnds[i]!;
    return start === end ? "" : textDecoder.decode(authorPool.subarray(start, end));
  };
  const sourceAt = (i: number): string => {
    const start = i === 0 ? 0 : sourceEnds[i - 1]!;
    const end = sourceEnds[i]!;
    return start === end ? "" : textDecoder.decode(sourcePool.subarray(start, end));
  };
  const sendTimeAt = (i: number): number => sendTimeHi[i]! * 4294967296 + sendTimeLo[i]!;

  const sliceRecords = (start: number, end: number): LiteRecord[] => {
    const s = Math.max(0, Math.min(count, start));
    const e = Math.max(s, Math.min(count, end));
    const len = e - s;
    const out = new Array<LiteRecord>(len);
    let tPrev = s === 0 ? 0 : textEnds[s - 1]!;
    let idPrev = s === 0 ? 0 : idEnds[s - 1]!;
    let aPrev = s === 0 ? 0 : authorEnds[s - 1]!;
    let sPrev = s === 0 ? 0 : sourceEnds[s - 1]!;
    for (let i = s; i < e; i++) {
      const tEnd = textEnds[i]!;
      const idEnd = idEnds[i]!;
      const aEnd = authorEnds[i]!;
      const sEnd = sourceEnds[i]!;
      const cm = colorMode[i]!;
      const fso = fontSizeOpacity[i]!;
      const opRaw = fso >>> 16;
      const grad = gradEndRgb[i]!;
      const rawFlags = flags[i]!;
      const effectiveFlags =
        grad >= 0
          ? (rawFlags | LITE_FLAG_HAS_GRADIENT) >>> 0
          : (rawFlags & ~LITE_FLAG_HAS_GRADIENT) >>> 0;
      out[i - s] = {
        id: idEnd === idPrev ? "" : textDecoder.decode(idPool.subarray(idPrev, idEnd)),
        positionMs: positionMs[i]!,
        placement: cm >>> 24,
        colorRgb: cm & 0xffffff,
        gradEndRgb: grad,
        likeCount: likeCount[i]!,
        fontSize: fso & 0xffff,
        opacity: opRaw === 0 ? -1 : opRaw - 1,
        sendTime: sendTimeHi[i]! * 4294967296 + sendTimeLo[i]!,
        author: aEnd === aPrev ? "" : textDecoder.decode(authorPool.subarray(aPrev, aEnd)),
        text: tEnd === tPrev ? "" : textDecoder.decode(textPool.subarray(tPrev, tEnd)),
        sourceTag: sEnd === sPrev ? "" : textDecoder.decode(sourcePool.subarray(sPrev, sEnd)),
        flags: effectiveFlags,
      };
      tPrev = tEnd;
      idPrev = idEnd;
      aPrev = aEnd;
      sPrev = sEnd;
    }
    return out;
  };

  return {
    count,
    positionMs,
    posMs: positionMs,
    colorMode,
    gradEndRgb,
    likeCount,
    fontSizeOpacity,
    sendTimeLo,
    sendTimeHi,
    flags,
    textEnds,
    idEnds,
    authorEnds,
    sourceEnds,
    textPool,
    idPool,
    authorPool,
    sourcePool,
    raw: aligned,
    textAt,
    idAt,
    authorAt,
    sourceAt,
    sendTimeAt,
    sliceRecords,
    toRecords: () => sliceRecords(0, count),
  };
}

export function emptyLiteColumns(): LiteColumns {
  const empty = new Uint8Array(SOA_HEADER_BYTES);
  empty[0] = 0x44;
  empty[1] = 0x4c;
  empty[2] = 0x54;
  empty[3] = 0x32;
  const zeroU32 = new Uint32Array(0);
  const zeroI32 = new Int32Array(0);
  const zeroU8 = new Uint8Array(0);
  return {
    count: 0,
    positionMs: zeroU32,
    posMs: zeroU32,
    colorMode: zeroU32,
    gradEndRgb: zeroI32,
    likeCount: zeroI32,
    fontSizeOpacity: zeroU32,
    sendTimeLo: zeroU32,
    sendTimeHi: zeroI32,
    flags: zeroU32,
    textEnds: zeroU32,
    idEnds: zeroU32,
    authorEnds: zeroU32,
    sourceEnds: zeroU32,
    textPool: zeroU8,
    idPool: zeroU8,
    authorPool: zeroU8,
    sourcePool: zeroU8,
    raw: empty,
    textAt: () => "",
    idAt: () => "",
    authorAt: () => "",
    sourceAt: () => "",
    sendTimeAt: () => 0,
    sliceRecords: () => [],
    toRecords: () => [],
  };
}

/** Encode LiteRecord[] into DLT2 binary buffer (used when exporting records via WASM). */
export function encodeLiteSoa(records: readonly LiteRecord[]): Uint8Array {
  const n = records.length;
  if (n === 0) return emptyLiteColumns().raw;
  const textChunks = new Array<Uint8Array>(n);
  const idChunks = new Array<Uint8Array>(n);
  const authorChunks = new Array<Uint8Array>(n);
  const sourceChunks = new Array<Uint8Array>(n);
  let textLen = 0;
  let idLen = 0;
  let authorLen = 0;
  let sourceLen = 0;
  for (let i = 0; i < n; i++) {
    const r = records[i]!;
    const tb = r.text ? textEncoder.encode(r.text) : new Uint8Array(0);
    const ib = r.id ? textEncoder.encode(r.id) : new Uint8Array(0);
    const ab = r.author ? textEncoder.encode(r.author) : new Uint8Array(0);
    const sb = r.sourceTag ? textEncoder.encode(r.sourceTag) : new Uint8Array(0);
    textChunks[i] = tb;
    idChunks[i] = ib;
    authorChunks[i] = ab;
    sourceChunks[i] = sb;
    textLen += tb.byteLength;
    idLen += ib.byteLength;
    authorLen += ab.byteLength;
    sourceLen += sb.byteLength;
  }
  const colBytes = n * 4;
  const poolsOff = SOA_HEADER_BYTES + colBytes * SOA_COL_COUNT;
  const total = poolsOff + textLen + idLen + authorLen + sourceLen;
  const out = new Uint8Array(total);
  const dv = new DataView(out.buffer);
  out[0] = 0x44;
  out[1] = 0x4c;
  out[2] = 0x54;
  out[3] = 0x32;
  dv.setUint32(4, n, true);
  dv.setUint32(8, textLen, true);
  dv.setUint32(12, idLen, true);
  dv.setUint32(16, authorLen, true);
  dv.setUint32(20, sourceLen, true);
  dv.setUint32(24, 0, true);

  const positionMs = new Uint32Array(out.buffer, SOA_HEADER_BYTES, n);
  const colorMode = new Uint32Array(out.buffer, SOA_HEADER_BYTES + colBytes, n);
  const gradEndRgb = new Int32Array(out.buffer, SOA_HEADER_BYTES + colBytes * 2, n);
  const likeCount = new Int32Array(out.buffer, SOA_HEADER_BYTES + colBytes * 3, n);
  const fontSizeOpacity = new Uint32Array(out.buffer, SOA_HEADER_BYTES + colBytes * 4, n);
  const sendTimeLo = new Uint32Array(out.buffer, SOA_HEADER_BYTES + colBytes * 5, n);
  const sendTimeHi = new Int32Array(out.buffer, SOA_HEADER_BYTES + colBytes * 6, n);
  const flags = new Uint32Array(out.buffer, SOA_HEADER_BYTES + colBytes * 7, n);
  const textEnds = new Uint32Array(out.buffer, SOA_HEADER_BYTES + colBytes * 8, n);
  const idEnds = new Uint32Array(out.buffer, SOA_HEADER_BYTES + colBytes * 9, n);
  const authorEnds = new Uint32Array(out.buffer, SOA_HEADER_BYTES + colBytes * 10, n);
  const sourceEnds = new Uint32Array(out.buffer, SOA_HEADER_BYTES + colBytes * 11, n);

  let tOff = 0;
  let idOff = 0;
  let aOff = 0;
  let sOff = 0;
  const tBase = poolsOff;
  const idBase = tBase + textLen;
  const aBase = idBase + idLen;
  const sBase = aBase + authorLen;

  for (let i = 0; i < n; i++) {
    const r = records[i]!;
    positionMs[i] = (r.positionMs ?? 0) >>> 0;
    const mode = (r.placement ?? LITE_PLACEMENT_SCROLL_RTL) & 0xff;
    const rgb = (r.colorRgb ?? 0xffffff) & 0xffffff;
    colorMode[i] = rgb | (mode << 24);
    const grad = r.gradEndRgb ?? -1;
    gradEndRgb[i] = grad;
    likeCount[i] = r.likeCount ?? -1;
    const fs = Math.max(0, Math.min(65535, r.fontSize ?? 25));
    const op = r.opacity == null || r.opacity < 0 ? 0 : (r.opacity + 1) & 0xffff;
    fontSizeOpacity[i] = fs | (op << 16);
    const st = Math.trunc(r.sendTime ?? 0);
    sendTimeLo[i] = st >>> 0;
    sendTimeHi[i] = Math.floor(st / 4294967296);
    const rawFlags = r.flags ?? (grad >= 0 ? LITE_FLAG_HAS_GRADIENT : 0);
    flags[i] =
      grad >= 0
        ? (rawFlags | LITE_FLAG_HAS_GRADIENT) >>> 0
        : (rawFlags & ~LITE_FLAG_HAS_GRADIENT) >>> 0;

    const tb = textChunks[i]!;
    if (tb.byteLength > 0) out.set(tb, tBase + tOff);
    tOff += tb.byteLength;
    textEnds[i] = tOff;

    const ib = idChunks[i]!;
    if (ib.byteLength > 0) out.set(ib, idBase + idOff);
    idOff += ib.byteLength;
    idEnds[i] = idOff;

    const ab = authorChunks[i]!;
    if (ab.byteLength > 0) out.set(ab, aBase + aOff);
    aOff += ab.byteLength;
    authorEnds[i] = aOff;

    const sb = sourceChunks[i]!;
    if (sb.byteLength > 0) out.set(sb, sBase + sOff);
    sOff += sb.byteLength;
    sourceEnds[i] = sOff;
  }
  return out;
}

/** Serialize LiteExportOptions into compact key=value UTF-8 bytes (zero protobuf). */
export function encodeLiteExportOptions(options?: LiteExportOptions): Uint8Array {
  if (!options) return new Uint8Array(0);
  const pairs: string[] = [];
  if (options.biliXmlLegacyP8) pairs.push("bili_xml_legacy_p8=1");
  if (options.ddplayEmitColorV2) pairs.push("ddplay_emit_color_v2=1");
  if (options.assPlayResX != null) pairs.push(`ass_play_res_x=${Math.trunc(options.assPlayResX)}`);
  if (options.assPlayResY != null) pairs.push(`ass_play_res_y=${Math.trunc(options.assPlayResY)}`);
  if (options.assReferenceHeight != null) {
    pairs.push(`ass_reference_height=${Math.trunc(options.assReferenceHeight)}`);
  }
  if (options.assFontName != null) pairs.push(`ass_font_name=${singleLine(options.assFontName)}`);
  if (options.assBaseFontSize != null) pairs.push(`ass_base_font_size=${Math.trunc(options.assBaseFontSize)}`);
  if (options.assBold != null) pairs.push(`ass_bold=${options.assBold ? 1 : 0}`);
  if (options.assOutline != null) pairs.push(`ass_outline=${options.assOutline}`);
  if (options.assOpacity != null) pairs.push(`ass_opacity=${Math.trunc(options.assOpacity)}`);
  if (options.assBottomReservePx != null) pairs.push(`ass_bottom_reserve_px=${Math.trunc(options.assBottomReservePx)}`);
  if (options.assScrollArea != null) pairs.push(`ass_scroll_area=${options.assScrollArea}`);
  if (options.assTopArea != null) pairs.push(`ass_top_area=${options.assTopArea}`);
  if (options.assBottomIgnoreReserve != null) {
    pairs.push(`ass_bottom_ignore_reserve=${options.assBottomIgnoreReserve ? 1 : 0}`);
  }
  if (options.assScrollTimeMs != null) pairs.push(`ass_scroll_time_ms=${Math.trunc(options.assScrollTimeMs)}`);
  if (options.assFixTimeMs != null) pairs.push(`ass_fix_time_ms=${Math.trunc(options.assFixTimeMs)}`);
  if (options.assLineGap != null) pairs.push(`ass_line_gap=${options.assLineGap}`);
  if (options.assSideMargin != null) pairs.push(`ass_side_margin=${options.assSideMargin}`);
  if (options.assDropOverflow != null) pairs.push(`ass_drop_overflow=${options.assDropOverflow ? 1 : 0}`);
  if (options.lossyMarker != null) pairs.push(`lossy_marker=${options.lossyMarker ? 1 : 0}`);
  if (options.embedMode != null) pairs.push(`embed_mode=${options.embedMode}`);
  return pairs.length === 0 ? new Uint8Array(0) : textEncoder.encode(pairs.join("\n"));
}

/** Serialize LiteImportOptions into compact key=value UTF-8 bytes. */
export function encodeLiteImportOptions(options?: LiteImportOptions): Uint8Array {
  if (!options || options.allowLossyReimport == null) return new Uint8Array(0);
  return textEncoder.encode(`allow_lossy_reimport=${options.allowLossyReimport ? 1 : 0}`);
}

function singleLine(value: string): string {
  return value.replace(/[\r\n]+/g, " ");
}

function formatIntLike(value: number | bigint): string {
  return typeof value === "bigint" ? value.toString() : String(Math.trunc(value));
}

function formatColor(value: number): string {
  return String(Math.trunc(value));
}

/** Serialize LiteProcessOptions into compact key=value UTF-8 bytes matching parse_process_options. */
export function encodeLiteProcessOptions(options?: LiteProcessOptions): Uint8Array {
  if (!options) return new Uint8Array(0);
  const pairs: string[] = [];
  const addInt = (key: string, value: number | bigint | null | undefined): void => {
    if (value !== undefined && value !== null) {
      pairs.push(`${key}=${formatIntLike(value)}`);
    }
  };
  const addDouble = (key: string, value: number | null | undefined): void => {
    if (value !== undefined && value !== null) {
      pairs.push(`${key}=${String(value)}`);
    }
  };
  const addBool = (key: string, value: boolean | null | undefined): void => {
    if (value !== undefined && value !== null) {
      pairs.push(`${key}=${value ? "1" : "0"}`);
    }
  };
  const addStr = (key: string, value: string | null | undefined): void => {
    if (value !== undefined && value !== null) {
      pairs.push(`${key}=${singleLine(value)}`);
    }
  };
  const addColor = (key: string, value: number | null | undefined): void => {
    if (value !== undefined && value !== null) {
      pairs.push(`${key}=${formatColor(value)}`);
    }
  };
  const addColorList = (
    key: string,
    value: readonly number[] | null | undefined,
  ): void => {
    if (value !== undefined && value !== null) {
      pairs.push(`${key}=${value.map(formatColor).join(",")}`);
    }
  };
  const addStrList = (
    key: string,
    value: readonly string[] | null | undefined,
  ): void => {
    if (value !== undefined && value !== null) {
      pairs.push(`${key}=${value.map(singleLine).join(",")}`);
    }
  };

  addInt("clip_start_ms", options.clipStartMs);
  addInt("clip_end_ms", options.clipEndMs);
  addInt("offset_ms", options.offsetMs);
  addDouble("scale_ratio", options.scaleRatio);
  addInt("source_duration_ms", options.sourceDurationMs);
  addInt("target_duration_ms", options.targetDurationMs);
  addStr("negative_policy", options.negativePolicy);
  if (options.timelineSegments !== undefined && options.timelineSegments !== null) {
    const segments = options.timelineSegments.map((s) => {
      const end = s.clipEndMs != null ? formatIntLike(s.clipEndMs) : "";
      const scale = s.scaleRatio != null ? `:${s.scaleRatio}` : "";
      return `${formatIntLike(s.clipStartMs)}-${end}:${formatIntLike(s.offsetMs)}${scale}`;
    });
    pairs.push(`timeline_segments=${segments.join(",")}`);
  }
  addStr("blocked_words", options.blockedWords);
  addStr("whitelist", options.whitelist);
  addBool("keep_whitelist_untouched", options.keepWhitelistUntouched);
  if (options.forceRules !== undefined && options.forceRules !== null) {
    pairs.push(`force_rules=${encodeLiteForceRules(options.forceRules)}`);
  }
  addInt("min_likes", options.minLikes);
  addStr("script_convert", options.scriptConvert);
  if (options.scriptConvertCustom !== undefined && options.scriptConvertCustom !== null) {
    pairs.push(`script_convert_custom=${encodeLiteScriptConvertCustom(options.scriptConvertCustom)}`);
  }
  addBool("script_convert_regional", options.scriptConvertRegional);
  addInt("group_bucket_ms", options.groupBucketMs);
  addInt("time_point_tolerance_ms", options.timePointToleranceMs);
  addInt("time_window_ms", options.timeWindowMs);
  addInt("max_edit_distance", options.maxEditDistance);
  addInt("max_cosine", options.maxCosine);
  addBool("trim_ending", options.trimEnding);
  addBool("trim_space", options.trimSpace);
  addBool("trim_width", options.trimWidth);
  addBool("dedupe", options.dedupe);
  addBool("sort_by_position", options.sortByPosition);
  addInt("blacklist_sample_limit", options.blacklistSampleLimit);
  addBool("cross_mode", options.crossMode);
  addBool("strip_count_suffix", options.stripCountSuffix);
  addBool("append_count_suffix", options.appendCountSuffix);
  addStr("count_suffix_format", options.countSuffixFormat);
  addBool("normalize_by_distinct_sources", options.normalizeByDistinctSources);
  addBool("aggregate_likes", options.aggregateLikes);
  addBool("inherit_gradient", options.inheritGradient);
  addBool("like_badge_enabled", options.likeBadgeEnabled);
  addInt("like_min_display", options.likeMinDisplay);
  addInt("like_hot_threshold", options.likeHotThreshold);
  if (options.likePlatformHotThresholds !== undefined && options.likePlatformHotThresholds !== null) {
    const entries = Object.entries(options.likePlatformHotThresholds).map(
      ([key, value]) => `${singleLine(key).replace(/[=,]/g, " ")}=${formatIntLike(value)}`,
    );
    pairs.push(`like_platform_hot_thresholds=${entries.join(",")}`);
  }
  addStr("like_normal_icon", options.likeNormalIcon);
  addStr("like_hot_icon", options.likeHotIcon);
  addStr("like_separator", options.likeSeparator);
  addBool("like_compact", options.likeCompact);
  addInt("max_records", options.maxRecords);
  addBool("fold_top_bottom", options.foldTopBottom);
  addBool("fold_reverse", options.foldReverse);
  addStr("color_mode", options.colorMode);
  addColor("reset_color_rgb", options.resetColorRgb);
  addColorList("color_pool", options.colorPool);
  addBool("preserve_gradient", options.preserveGradient);
  addBool("only_recolor_white", options.onlyRecolorWhite);
  addStrList("force_recolor_platforms", options.forceRecolorPlatforms);
  addStr("gradient_skin", options.gradientSkin);
  addColorList("gradient_colors", options.gradientColors);
  addDouble("gradient_chance", options.gradientChance);
  addInt("gradient_cycle_ms", options.gradientCycleMs);
  addInt("random_seed", options.randomSeed);
  addStr("watermark_text", options.watermarkText);
  addStr("watermark_secret", options.watermarkSecret);
  addStr("watermark_resource_key", options.watermarkResourceKey);
  addInt("watermark_interval_sec", options.watermarkIntervalSec);
  addInt("watermark_first_sec", options.watermarkFirstSec);
  addInt("watermark_max", options.watermarkMax);
  addInt("watermark_timestamp_ms", options.watermarkTimestampMs);
  addInt("watermark_nonce", options.watermarkNonce);
  addInt("watermark_seed", options.watermarkSeed);

  return pairs.length === 0 ? new Uint8Array(0) : textEncoder.encode(pairs.join("\n"));
}

/** Serialize LiteTranscodeOptions combining export keys and optional proc.-prefixed process keys. */
export function encodeLiteTranscodeOptions(options?: LiteTranscodeOptions): Uint8Array {
  if (!options) return new Uint8Array(0);
  const exportText = textDecoder.decode(encodeLiteExportOptions(options));
  const importText = textDecoder.decode(encodeLiteImportOptions(options));
  const processBytes = encodeLiteProcessOptions(options.process);
  if (processBytes.byteLength === 0) {
    return textEncoder.encode([exportText, importText].filter((line) => line.length > 0).join("\n"));
  }
  const processText = textDecoder
    .decode(processBytes)
    .split("\n")
    .filter((line) => line.length > 0)
    .map((line) => `proc.${line}`)
    .join("\n");
  const plainText = [exportText, importText].filter((line) => line.length > 0).join("\n");
  return textEncoder.encode(plainText.length === 0 ? processText : `${plainText}\n${processText}`);
}

/** Serialize LiteAlignOptions into compact key=value UTF-8 bytes matching parse_align_options. */
export function encodeLiteAlignOptions(options?: LiteAlignOptions): Uint8Array {
  if (!options) return new Uint8Array(0);
  const pairs: string[] = [];
  const referenceIndex = options.referenceIndex ?? options.referenceBatchIndex;
  if (referenceIndex != null) {
    pairs.push(`reference_index=${Math.trunc(referenceIndex)}`);
  }
  if (options.minMatchRatio != null) pairs.push(`min_match_ratio=${options.minMatchRatio}`);
  if (options.minEffectiveRatio != null) {
    pairs.push(`min_effective_ratio=${options.minEffectiveRatio}`);
  }
  if (options.minConsensusRatio != null) {
    pairs.push(`min_consensus_ratio=${options.minConsensusRatio}`);
  }
  if (options.offsetThresholdMs != null) {
    pairs.push(`offset_threshold_ms=${Math.trunc(options.offsetThresholdMs)}`);
  }
  if (options.bucketMs != null) pairs.push(`bucket_ms=${Math.trunc(options.bucketMs)}`);
  return pairs.length === 0 ? new Uint8Array(0) : textEncoder.encode(pairs.join("\n"));
}

/** Pack batches as `[count:u32][len0:u32][dlt2_0]...` for align_merge_packed. */
export function packLiteBatches(
  batches: readonly (readonly LiteRecord[] | LiteColumns)[],
): Uint8Array {
  const encoded = batches.map((batch) =>
    isLiteColumns(batch) ? batch.raw : encodeLiteSoa(batch),
  );
  let total = 4;
  for (const batch of encoded) {
    total += 4 + batch.byteLength;
  }
  const out = new Uint8Array(total);
  const dv = new DataView(out.buffer);
  dv.setUint32(0, encoded.length, true);
  let off = 4;
  for (const batch of encoded) {
    dv.setUint32(off, batch.byteLength, true);
    off += 4;
    out.set(batch, off);
    off += batch.byteLength;
  }
  return out;
}

interface RawLiteWatermarkMatch {
  record_id?: unknown;
  deployment_tag?: unknown;
  resource_hash?: unknown;
  resource_matched?: unknown;
  timestamp_minutes?: unknown;
}

interface RawLiteWatermarkVerifyReport {
  scanned_count?: unknown;
  valid_count?: unknown;
  invalid_signature_count?: unknown;
  matches?: unknown;
  algorithm_id?: unknown;
  algorithm_version?: unknown;
}

/** Convert verify_watermark_lite JSON into the typed report. */
export function parseLiteWatermarkReport(jsonText: string): LiteWatermarkVerifyReport {
  const raw = JSON.parse(jsonText) as RawLiteWatermarkVerifyReport;
  const rawMatches = Array.isArray(raw.matches)
    ? (raw.matches as RawLiteWatermarkMatch[])
    : [];
  return {
    scannedCount: Number(raw.scanned_count ?? 0),
    validCount: Number(raw.valid_count ?? 0),
    invalidSignatureCount: Number(raw.invalid_signature_count ?? 0),
    matches: rawMatches.map((m) => ({
      recordId: String(m.record_id ?? ""),
      deploymentTag: String(m.deployment_tag ?? ""),
      resourceHash: String(m.resource_hash ?? ""),
      resourceMatched:
        m.resource_matched === true ? true : m.resource_matched === false ? false : null,
      timestampMinutes: Number(m.timestamp_minutes ?? 0),
    })),
    algorithmId: String(raw.algorithm_id ?? ""),
    algorithmVersion: String(raw.algorithm_version ?? ""),
  };
}

interface RawLiteBlacklistRuleStats {
  pattern?: unknown;
  hit_count?: unknown;
  samples?: unknown;
}

interface RawLiteProcessReport {
  input_count?: unknown;
  timeline_kept_count?: unknown;
  script_converted?: unknown;
  filtered_count?: unknown;
  grouped_count?: unknown;
  output_count?: unknown;
  sampled_dropped?: unknown;
  placement_folded?: unknown;
  color_changed?: unknown;
  gradient_changed?: unknown;
  like_badges_applied?: unknown;
  watermarks_injected?: unknown;
  blacklist_hits?: unknown;
  invalid_patterns?: unknown;
}

export function parseLiteProcessReport(jsonText: string): LiteProcessReport {
  const raw = JSON.parse(jsonText) as RawLiteProcessReport;
  const rawHits = Array.isArray(raw.blacklist_hits)
    ? (raw.blacklist_hits as RawLiteBlacklistRuleStats[])
    : [];
  const rawInvalid = Array.isArray(raw.invalid_patterns) ? raw.invalid_patterns : [];
  return {
    inputCount: Number(raw.input_count ?? 0),
    timelineKeptCount: Number(raw.timeline_kept_count ?? 0),
    scriptConverted: Number(raw.script_converted ?? 0),
    filteredCount: Number(raw.filtered_count ?? 0),
    groupedCount: Number(raw.grouped_count ?? 0),
    outputCount: Number(raw.output_count ?? 0),
    sampledDropped: Number(raw.sampled_dropped ?? 0),
    placementFolded: Number(raw.placement_folded ?? 0),
    colorChanged: Number(raw.color_changed ?? 0),
    gradientChanged: Number(raw.gradient_changed ?? 0),
    likeBadgesApplied: Number(raw.like_badges_applied ?? 0),
    watermarksInjected: Number(raw.watermarks_injected ?? 0),
    blacklistHits: rawHits.map((h) => ({
      pattern: String(h.pattern ?? ""),
      hitCount: Number(h.hit_count ?? 0),
      samples: Array.isArray(h.samples) ? h.samples.map((s) => String(s)) : [],
    })),
    invalidPatterns: rawInvalid.map((p) => String(p)),
  };
}

/** Unpack `[soa_len:u32][soa][report_json]` returned by op 9 / process_soa_with_report. */
export function unpackLiteProcessWithReport(
  frame: Uint8Array,
): { columns: LiteColumns; report: LiteProcessReport } {
  const emptyReport = parseLiteProcessReport("{}");
  if (frame.byteLength < 4) {
    return { columns: emptyLiteColumns(), report: emptyReport };
  }
  const dv = new DataView(frame.buffer, frame.byteOffset, frame.byteLength);
  const soaLen = dv.getUint32(0, true);
  if (soaLen > frame.byteLength - 4) {
    return { columns: emptyLiteColumns(), report: emptyReport };
  }
  const columns = decodeLiteSoa(frame.subarray(4, 4 + soaLen));
  const reportJson = textDecoder.decode(frame.subarray(4 + soaLen));
  const report = reportJson.length > 0 ? parseLiteProcessReport(reportJson) : emptyReport;
  return { columns, report };
}

/** Encode `from=>to` custom script entries joined by `||`. */
export function encodeLiteScriptConvertCustom(
  entries: readonly LiteScriptConvertCustomEntry[],
): string {
  return entries
    .map((e) => `${singleLine(e.from)}=>${singleLine(e.to)}`)
    .join("||");
}

/** Encode force rules as `/pat/flags=>rep` (regex) or `pat=>rep`, joined by `||`. */
export function encodeLiteForceRules(rules: readonly LiteForceRule[]): string {
  return rules
    .map((r) => {
      const pattern = singleLine(r.pattern);
      const pat = r.isRegex
        ? `/${pattern}/${(r.flags ?? "").replace(/[^a-z]/g, "")}`
        : pattern;
      return `${pat}=>${singleLine(r.replacement)}`;
    })
    .join("||");
}

/** Encode timeline segments as `start-end:offset[:scale],...`. */
export function encodeLiteTimelineSegments(
  segments: readonly LiteTimelineSegment[],
): string {
  return segments
    .map((s) => {
      const end = s.clipEndMs != null ? formatIntLike(s.clipEndMs) : "";
      const scale = s.scaleRatio != null ? `:${s.scaleRatio}` : "";
      return `${formatIntLike(s.clipStartMs)}-${end}:${formatIntLike(s.offsetMs)}${scale}`;
    })
    .join(",");
}

export type LiteAnalyticsMethod =
  | "heatmap"
  | "find_peak"
  | "content_stats"
  | "field_stats"
  | "daily_heatmap";

export interface LiteStatsFilter {
  minPositionMs?: number;
  maxPositionMs?: number;
  minSendTimeSec?: number | bigint;
  maxSendTimeSec?: number | bigint;
  placements?: readonly number[];
}

export interface LiteAnalyticsOptions {
  filter?: LiteStatsFilter;
  granularityMs?: number;
  videoDurationMs?: number;
  maxBuckets?: number;
  targetBuckets?: number;
  topN?: number;
  minCount?: number;
  startDate?: string;
  endDate?: string;
  tzOffsetSeconds?: number;
}

export interface LiteHeatmapPoint {
  timeMs: number;
  count: number;
}

export interface LiteHeatmapReport {
  granularityMs: number;
  totalRecords: number;
  filteredRecords: number;
  points: LiteHeatmapPoint[];
  algorithmId: string;
  algorithmVersion: string;
}

export interface LiteContentStatsEntry {
  text: string;
  count: number;
}

export interface LiteContentStatsReport {
  totalRecords: number;
  filteredRecords: number;
  uniqueContents: number;
  entries: LiteContentStatsEntry[];
  algorithmId: string;
  algorithmVersion: string;
}

export interface LiteNumericFieldCount {
  key: number;
  count: number;
}

export interface LiteStringFieldCount {
  key: string;
  count: number;
}

export interface LiteFieldStatsReport {
  totalRecords: number;
  filteredRecords: number;
  placements: LiteNumericFieldCount[];
  colors: LiteStringFieldCount[];
  fontSizes: LiteNumericFieldCount[];
  authors: LiteStringFieldCount[];
  sources: LiteStringFieldCount[];
  algorithmId: string;
  algorithmVersion: string;
}

export interface LiteDailyCount {
  date: string;
  count: number;
}

export interface LiteDailyHeatmapReport {
  totalRecords: number;
  filteredRecords: number;
  recordsWithoutSendTime: number;
  tzOffsetSeconds: number;
  days: LiteDailyCount[];
  algorithmId: string;
  algorithmVersion: string;
}

export type LiteAnalyticsReport =
  | LiteHeatmapReport
  | LiteHeatmapPoint
  | LiteContentStatsReport
  | LiteFieldStatsReport
  | LiteDailyHeatmapReport;

export type LiteAnalyticsReportFor<M extends LiteAnalyticsMethod> =
  M extends "heatmap" ? LiteHeatmapReport
    : M extends "find_peak" ? LiteHeatmapPoint
    : M extends "content_stats" ? LiteContentStatsReport
    : M extends "field_stats" ? LiteFieldStatsReport
    : M extends "daily_heatmap" ? LiteDailyHeatmapReport
    : never;

export interface LiteScriptConvertOptions {
  direction: "simplified" | "traditional";
  customEntries?: LiteScriptConvertCustomEntry[];
  regional?: boolean;
}

export interface LiteAlignEstimate {
  batchIndex: number;
  estimatedOffsetMs: number;
  votes: number;
  matchCount: number;
  matchRatio: number;
  effectiveRatio: number;
  consensusRatio: number;
  applied: boolean;
}

export interface LiteAlignBatchesResult<T = LiteColumns[]> {
  batches: T;
  estimates: LiteAlignEstimate[];
}

export interface LiteCrossMatch {
  leftBatchIndex: number;
  leftRecordIndex: number;
  leftId: string;
  rightBatchIndex: number;
  rightRecordIndex: number;
  rightId: string;
  confidence: number;
}

export interface LiteCurateOptions extends LiteAlignOptions {
  timeToleranceMs?: number;
  applyAlignment?: boolean;
}

export interface LiteCurateReport {
  estimates: LiteAlignEstimate[];
  matches: LiteCrossMatch[];
  inputRecordCount: number;
  matchedGroupCount: number;
}

export interface LiteCurateResult<T = LiteRecord[][]> {
  batches: T;
  report: LiteCurateReport;
}

/** Serialize LiteAnalyticsOptions into `key=value\n` bytes matching parse_analytics_options. */
export function encodeLiteAnalyticsOptions(options?: LiteAnalyticsOptions): Uint8Array {
  if (!options) return new Uint8Array(0);
  const pairs: string[] = [];
  const add = (
    key: string,
    value: number | bigint | string | null | undefined,
  ): void => {
    if (value !== undefined && value !== null) {
      pairs.push(`${key}=${typeof value === "string" ? singleLine(value) : formatIntLike(value)}`);
    }
  };
  const f = options.filter;
  if (f) {
    add("min_position_ms", f.minPositionMs);
    add("max_position_ms", f.maxPositionMs);
    add("min_send_time_sec", f.minSendTimeSec);
    add("max_send_time_sec", f.maxSendTimeSec);
    if (f.placements != null) {
      add("placements", f.placements.map((p) => Math.trunc(p)).join(","));
    }
  }
  add("granularity_ms", options.granularityMs);
  add("video_duration_ms", options.videoDurationMs);
  add("max_buckets", options.maxBuckets);
  add("target_buckets", options.targetBuckets);
  add("top_n", options.topN);
  add("min_count", options.minCount);
  add("start_date", options.startDate);
  add("end_date", options.endDate);
  add("tz_offset_seconds", options.tzOffsetSeconds);
  return pairs.length === 0 ? new Uint8Array(0) : textEncoder.encode(pairs.join("\n"));
}

/** Serialize LiteScriptConvertOptions into `key=value\n` bytes matching parse_process_options. */
export function encodeLiteScriptConvertOptions(
  options: LiteScriptConvertOptions,
): Uint8Array {
  const pairs = [`script_convert=${options.direction}`];
  if (options.customEntries && options.customEntries.length > 0) {
    pairs.push(`script_convert_custom=${encodeLiteScriptConvertCustom(options.customEntries)}`);
  }
  if (options.regional) {
    pairs.push("script_convert_regional=1");
  }
  return textEncoder.encode(pairs.join("\n"));
}

interface RawLitePoint {
  time_ms?: unknown;
  count?: unknown;
}

interface RawLiteCount {
  key?: unknown;
  count?: unknown;
  text?: unknown;
  date?: unknown;
}

interface RawLiteAnalyticsReport {
  granularity_ms?: unknown;
  total_records?: unknown;
  filtered_records?: unknown;
  points?: unknown;
  unique_contents?: unknown;
  entries?: unknown;
  placements?: unknown;
  colors?: unknown;
  font_sizes?: unknown;
  authors?: unknown;
  sources?: unknown;
  records_without_send_time?: unknown;
  tz_offset_seconds?: unknown;
  days?: unknown;
  algorithm_id?: unknown;
  algorithm_version?: unknown;
}

function rawNumber(v: unknown): number {
  return Number(v ?? 0);
}

function rawString(v: unknown): string {
  return String(v ?? "");
}

function parseLitePoints(raw: unknown): LiteHeatmapPoint[] {
  return Array.isArray(raw)
    ? raw.map((p) => {
        const o = p as RawLitePoint;
        return { timeMs: rawNumber(o.time_ms), count: rawNumber(o.count) };
      })
    : [];
}

function parseLiteNumericCounts(raw: unknown): LiteNumericFieldCount[] {
  return Array.isArray(raw)
    ? raw.map((e) => {
        const o = e as RawLiteCount;
        return { key: rawNumber(o.key), count: rawNumber(o.count) };
      })
    : [];
}

function parseLiteStringCounts(raw: unknown): LiteStringFieldCount[] {
  return Array.isArray(raw)
    ? raw.map((e) => {
        const o = e as RawLiteCount;
        return { key: rawString(o.key), count: rawNumber(o.count) };
      })
    : [];
}

export function parseLiteHeatmapReport(jsonText: string): LiteHeatmapReport {
  const raw = JSON.parse(jsonText) as RawLiteAnalyticsReport;
  return {
    granularityMs: rawNumber(raw.granularity_ms),
    totalRecords: rawNumber(raw.total_records),
    filteredRecords: rawNumber(raw.filtered_records),
    points: parseLitePoints(raw.points),
    algorithmId: rawString(raw.algorithm_id),
    algorithmVersion: rawString(raw.algorithm_version),
  };
}

export function parseLiteFindPeakReport(jsonText: string): LiteHeatmapPoint {
  const raw = JSON.parse(jsonText) as RawLitePoint;
  return { timeMs: rawNumber(raw.time_ms), count: rawNumber(raw.count) };
}

export function parseLiteContentStatsReport(jsonText: string): LiteContentStatsReport {
  const raw = JSON.parse(jsonText) as RawLiteAnalyticsReport;
  const entries = Array.isArray(raw.entries)
    ? raw.entries.map((e) => {
        const o = e as RawLiteCount;
        return { text: rawString(o.text), count: rawNumber(o.count) };
      })
    : [];
  return {
    totalRecords: rawNumber(raw.total_records),
    filteredRecords: rawNumber(raw.filtered_records),
    uniqueContents: rawNumber(raw.unique_contents),
    entries,
    algorithmId: rawString(raw.algorithm_id),
    algorithmVersion: rawString(raw.algorithm_version),
  };
}

export function parseLiteFieldStatsReport(jsonText: string): LiteFieldStatsReport {
  const raw = JSON.parse(jsonText) as RawLiteAnalyticsReport;
  return {
    totalRecords: rawNumber(raw.total_records),
    filteredRecords: rawNumber(raw.filtered_records),
    placements: parseLiteNumericCounts(raw.placements),
    colors: parseLiteStringCounts(raw.colors),
    fontSizes: parseLiteNumericCounts(raw.font_sizes),
    authors: parseLiteStringCounts(raw.authors),
    sources: parseLiteStringCounts(raw.sources),
    algorithmId: rawString(raw.algorithm_id),
    algorithmVersion: rawString(raw.algorithm_version),
  };
}

export function parseLiteDailyHeatmapReport(jsonText: string): LiteDailyHeatmapReport {
  const raw = JSON.parse(jsonText) as RawLiteAnalyticsReport;
  const days = Array.isArray(raw.days)
    ? raw.days.map((d) => {
        const o = d as RawLiteCount;
        return { date: rawString(o.date), count: rawNumber(o.count) };
      })
    : [];
  return {
    totalRecords: rawNumber(raw.total_records),
    filteredRecords: rawNumber(raw.filtered_records),
    recordsWithoutSendTime: rawNumber(raw.records_without_send_time),
    tzOffsetSeconds: rawNumber(raw.tz_offset_seconds),
    days,
    algorithmId: rawString(raw.algorithm_id),
    algorithmVersion: rawString(raw.algorithm_version),
  };
}

export function parseLiteAnalyticsReport<M extends LiteAnalyticsMethod>(
  method: M,
  jsonText: string,
): LiteAnalyticsReportFor<M> {
  switch (method) {
    case "heatmap":
      return parseLiteHeatmapReport(jsonText) as LiteAnalyticsReportFor<M>;
    case "find_peak":
      return parseLiteFindPeakReport(jsonText) as LiteAnalyticsReportFor<M>;
    case "content_stats":
      return parseLiteContentStatsReport(jsonText) as LiteAnalyticsReportFor<M>;
    case "field_stats":
      return parseLiteFieldStatsReport(jsonText) as LiteAnalyticsReportFor<M>;
    case "daily_heatmap":
      return parseLiteDailyHeatmapReport(jsonText) as LiteAnalyticsReportFor<M>;
    default:
      throw new Error(`dan-any lite: unknown analytics method ${method}`);
  }
}

interface RawLiteAlignEstimate {
  batch_index?: unknown;
  estimated_offset_ms?: unknown;
  votes?: unknown;
  match_count?: unknown;
  match_ratio?: unknown;
  effective_ratio?: unknown;
  consensus_ratio?: unknown;
  applied?: unknown;
}

interface RawLiteCrossMatch {
  left_batch_index?: unknown;
  left_record_index?: unknown;
  left_id?: unknown;
  right_batch_index?: unknown;
  right_record_index?: unknown;
  right_id?: unknown;
  confidence?: unknown;
}

interface RawLiteCurateReport {
  estimates?: unknown;
  matches?: unknown;
  input_record_count?: unknown;
  matched_group_count?: unknown;
}

export function parseLiteAlignEstimates(jsonText: string): LiteAlignEstimate[] {
  const raw = JSON.parse(jsonText) as unknown;
  if (!Array.isArray(raw)) return [];
  return raw.map((e) => {
    const o = e as RawLiteAlignEstimate;
    return {
      batchIndex: rawNumber(o.batch_index),
      estimatedOffsetMs: rawNumber(o.estimated_offset_ms),
      votes: rawNumber(o.votes),
      matchCount: rawNumber(o.match_count),
      matchRatio: rawNumber(o.match_ratio),
      effectiveRatio: rawNumber(o.effective_ratio),
      consensusRatio: rawNumber(o.consensus_ratio),
      applied: o.applied === true,
    };
  });
}

export function parseLiteCurateReport(jsonText: string): LiteCurateReport {
  const raw = JSON.parse(jsonText) as RawLiteCurateReport;
  const estimates = Array.isArray(raw.estimates)
    ? parseLiteAlignEstimates(JSON.stringify(raw.estimates))
    : [];
  const matches = Array.isArray(raw.matches)
    ? raw.matches.map((m) => {
        const o = m as RawLiteCrossMatch;
        return {
          leftBatchIndex: rawNumber(o.left_batch_index),
          leftRecordIndex: rawNumber(o.left_record_index),
          leftId: rawString(o.left_id),
          rightBatchIndex: rawNumber(o.right_batch_index),
          rightRecordIndex: rawNumber(o.right_record_index),
          rightId: rawString(o.right_id),
          confidence: rawNumber(o.confidence),
        };
      })
    : [];
  return {
    estimates,
    matches,
    inputRecordCount: rawNumber(raw.input_record_count),
    matchedGroupCount: rawNumber(raw.matched_group_count),
  };
}

/** Unpack `[count:u32][len0:u32][dlt2_0]...` into columnar batches. */
export function unpackLitePackedBatches(bytes: Uint8Array): LiteColumns[] {
  if (bytes.byteLength < 4) return [];
  const dv = new DataView(bytes.buffer, bytes.byteOffset, bytes.byteLength);
  const count = dv.getUint32(0, true);
  const out: LiteColumns[] = [];
  let off = 4;
  for (let i = 0; i < count; i++) {
    if (off + 4 > bytes.byteLength) break;
    const len = dv.getUint32(off, true);
    off += 4;
    if (off + len > bytes.byteLength) break;
    out.push(decodeLiteSoa(bytes.subarray(off, off + len)));
    off += len;
  }
  return out;
}

function splitLitePackedFrame(frame: Uint8Array): { packed: Uint8Array; json: string } | null {
  if (frame.byteLength < 4) return null;
  const dv = new DataView(frame.buffer, frame.byteOffset, frame.byteLength);
  const packedLen = dv.getUint32(0, true);
  if (packedLen > frame.byteLength - 4) return null;
  return {
    packed: frame.subarray(4, 4 + packedLen),
    json: textDecoder.decode(frame.subarray(4 + packedLen)),
  };
}

/** Unpack `[packed_len:u32][packed_aligned_dlt2_batches][estimates_json_utf8]` from op 12. */
export function unpackLiteAlignBatches(frame: Uint8Array): LiteAlignBatchesResult {
  const parts = splitLitePackedFrame(frame);
  if (!parts) return { batches: [], estimates: [] };
  return {
    batches: unpackLitePackedBatches(parts.packed),
    estimates: parts.json.length > 0 ? parseLiteAlignEstimates(parts.json) : [],
  };
}

/** Unpack `[packed_len:u32][packed_batches][report_json_utf8]` from op 13. */
export function unpackLiteCurateBatches(frame: Uint8Array): LiteCurateResult<LiteColumns[]> {
  const parts = splitLitePackedFrame(frame);
  const emptyReport: LiteCurateReport = {
    estimates: [],
    matches: [],
    inputRecordCount: 0,
    matchedGroupCount: 0,
  };
  if (!parts) return { batches: [], report: emptyReport };
  return {
    batches: unpackLitePackedBatches(parts.packed),
    report: parts.json.length > 0 ? parseLiteCurateReport(parts.json) : emptyReport,
  };
}

const LITE_ADAPTER_PREFIX = "dan_any.adapter.";
const LITE_TRANSFORMER_PREFIX = "dan_any.transformer.";
const LITE_PLUGIN_PREFIX = "dan_any.plugin.";

export const LITE_PLUGIN_IDS = [
  "dan_any.plugin.analytics",
  "dan_any.plugin.curation",
  "dan_any.plugin.detaolu",
  "dan_any.plugin.native-downgrade",
  "dan_any.plugin.script-convert",
  "dan_any.plugin.timeline",
  "dan_any.plugin.transform",
  "dan_any.plugin.watermark",
] as const;

export type LitePluginId = (typeof LITE_PLUGIN_IDS)[number];

/** Normalize an adapter ID or bare slug into canonical `dan_any.adapter.<slug>` form. */
export function canonicalLiteAdapterId(value: string): string {
  if (value.startsWith(LITE_ADAPTER_PREFIX)) return value;
  if (value.startsWith(LITE_TRANSFORMER_PREFIX)) {
    return LITE_ADAPTER_PREFIX + value.slice(LITE_TRANSFORMER_PREFIX.length);
  }
  return LITE_ADAPTER_PREFIX + value;
}

/** Normalize a plugin ID or bare slug into canonical `dan_any.plugin.<slug>` form. */
export function canonicalLitePluginId(value: string): string {
  if (value.startsWith(LITE_PLUGIN_PREFIX)) return value;
  return LITE_PLUGIN_PREFIX + value;
}

export interface LiteConvertOptions extends LiteTranscodeOptions {
  /** Source adapter ID or bare slug; omitted triggers auto-detection via `detect()`. */
  from?: string;
  /** Target adapter ID or bare slug. */
  to: string;
}

export interface LiteConvertResult {
  bytes: Uint8Array;
  inputAdapterId: string;
  outputAdapterId: string;
}

export interface LiteWatermarkInjectOptions {
  text?: string;
  secret?: string;
  resourceKey?: string;
  intervalSec?: number;
  firstSec?: number;
  max?: number;
  timestampMs?: number | bigint;
  nonce?: number;
  seed?: number | bigint;
  watermarkText?: string;
  watermarkSecret?: string;
  watermarkResourceKey?: string;
  watermarkIntervalSec?: number;
  watermarkFirstSec?: number;
  watermarkMax?: number;
  watermarkTimestampMs?: number | bigint;
  watermarkNonce?: number;
  watermarkSeed?: number | bigint;
}

export interface LiteWatermarkVerifyOptions {
  secret: string;
  expectedResourceKey?: string;
}

export type LitePluginInput =
  | readonly LiteRecord[]
  | LiteColumns
  | readonly (readonly LiteRecord[] | LiteColumns)[]
  | string;

export interface LitePluginCallResult {
  records?: LiteRecord[];
  batches?: LiteRecord[][];
  text?: string;
  report?: unknown;
}

export interface LitePipelineStep {
  pluginId: string;
  method?: string;
  config?: Record<string, unknown>;
}

export interface LitePipelineStepReport {
  pluginId: string;
  method: string;
  report?: unknown;
}

export interface LitePipelineResult {
  records: LiteRecord[];
  stepReports: LitePipelineStepReport[];
}

export interface LiteAdapterModule {
  readonly kind: "adapter";
  readonly id: string;
  readonly importBytes: (bytes: Uint8Array, allowLossy: boolean) => LiteRecord[];
  readonly importObject?: (parsed: unknown, allowLossy: boolean) => LiteRecord[];
  readonly importColumns?: (bytes: Uint8Array, allowLossy: boolean) => LiteColumns;
}

export interface LiteExporterModule {
  readonly kind: "exporter";
  readonly id: string;
  readonly exportRecords: (records: readonly LiteRecord[], optsBytes: Uint8Array) => Uint8Array;
}

export interface LitePluginModule {
  readonly kind: "plugin";
  readonly id: string;
  readonly invoke: (
    method: string,
    config: Record<string, unknown> | undefined,
    input: LitePluginInput,
  ) => LitePluginCallResult;
}

/** Lite cannot represent rich-text style blocks; it projects native text only. */
export interface LiteNativeDowngradeOptions {
  /** Default: drop. raw_text only retains printable non-structured mode 7 text. */
  onUnparseable?: "drop" | "raw_text" | 0 | 1 | 2;
  /** Explicitly keep native records intact (including raw payload). */
  policy?: "drop" | "raw_text" | "off";
  target?: "text" | 0 | 1;
  /** Lite retains Bili/BStar native modes as a shared family: either "bili" or "bstar" selects both. */
  applyPlatforms?: readonly string[];
}
export interface LiteNativeDowngradeReport {
  nativeCount: number;
  downgradedCount: number;
  droppedCount: number;
  rawTextCount: number;
  keptCount: number;
  /** Reserved for future native families. Ambiguous Bili mode flags count as dropped (not unsupported). */
  unsupportedCount: number;
}

function basText(text: string): string {
  const tokens = text.matchAll(/\/\/[^\r\n]*|\/\*[\s\S]*?\*\/|"(?:\\[\s\S]|[^"\\])*"|[A-Za-z_][\w]*|[^\s]/g);
  const texts: string[] = [];
  let state = 0, depth = 0, prop = 0;
  for (const [token] of tokens) {
    if (token.startsWith('//') || token.startsWith('/*')) continue;
    if (depth === 0) {
      if (state === 0) state = token === 'def' ? 1 : 0;
      else if (state === 1) state = token === 'text' ? 2 : token === 'def' ? 1 : 0;
      else if (state === 2) state = /^[A-Za-z_]\w*$/.test(token) ? 3 : 0;
      else {
        depth = token === '{' ? 1 : 0;
        state = 0;
        prop = 0;
      }
      continue;
    }
    if (token === '{') { depth++; prop = 0; continue; }
    if (token === '}') { depth--; prop = 0; continue; }
    if (depth !== 1) continue;
    if (prop === 0) prop = token === 'content' ? 1 : 0;
    else if (prop === 1) prop = token === '=' ? 2 : token === 'content' ? 1 : 0;
    else {
      if (token.startsWith('"')) {
        try {
          const body = JSON.parse(token);
          if (typeof body === 'string' && body.trim()) texts.push(body);
        } catch { /* 不可安全提取的字符串不展示脚本原文 */ }
      }
      prop = 0;
    }
  }
  return texts.join('\n');
}

/** No native payload is evaluated; ordinary user text is never parsed. */
export function nativeDowngradeLiteSync(
  input: readonly LiteRecord[] | LiteColumns,
  options?: LiteNativeDowngradeOptions,
): { records: LiteRecord[]; report: LiteNativeDowngradeReport } {
  const recs = isLiteColumns(input) ? input.toRecords() : input;
  const requested = options?.policy ?? options?.onUnparseable ?? "drop";
  const policy = requested === 2 ? "raw_text" : requested === 0 || requested === 1 ? "drop" : requested;
  if (policy !== "drop" && policy !== "raw_text" && policy !== "off") {
    throw new Error("dan-any lite: unknown native-downgrade policy");
  }
  if (options?.target !== undefined && options.target !== "text" && options.target !== 0 && options.target !== 1) {
    throw new Error("dan-any lite: native-downgrade supports only text target");
  }
  const report: LiteNativeDowngradeReport = {
    nativeCount: 0, downgradedCount: 0, droppedCount: 0, rawTextCount: 0, keptCount: 0, unsupportedCount: 0,
  };
  const records: LiteRecord[] = [];
  const platforms = options?.applyPlatforms;
  const selected = !platforms?.length || platforms.includes("bili") || platforms.includes("bstar");
  for (const record of recs) {
    const flags = record.flags ?? 0;
    const mode = flags & LITE_FLAG_BILI_NATIVE_MASK;
    if (mode === 0) {
      records.push(record);
      continue;
    }
    report.nativeCount++;
    if (policy === "off" || !selected) {
      report.keptCount++;
      records.push(record);
      continue;
    }
    let body: string | null = null;
    let raw = false;
    if (mode === LITE_FLAG_BILI_NATIVE_MODE7) {
      try {
        const value: unknown = JSON.parse(record.text);
        if (Array.isArray(value) && typeof value[4] === "string" && value[4].trim()) body = value[4];
      } catch {
        if (policy === "raw_text" && record.text.trim() && !/^\s*[\[{"']/.test(record.text)
          && !/[\x00-\x08\x0b\x0c\x0e-\x1f\x7f-\x9f]/.test(record.text)) {
          body = record.text;
          raw = true;
        }
      }
    } else if (mode === LITE_FLAG_BILI_NATIVE_MODE9) {
      const text = basText(record.text);
      if (text.trim()) body = text;
    }
    if (body === null) {
      report.droppedCount++;
      continue;
    }
    if (raw) report.rawTextCount++;
    else report.downgradedCount++;
    records.push({
      ...record, text: body, placement: LITE_PLACEMENT_SCROLL_RTL,
      flags: ((flags & ~LITE_FLAG_BILI_NATIVE_MASK) | LITE_FLAG_DOWNGRADED) >>> 0,
    });
  }
  return { records, report };
}

export async function nativeDowngradeLite(
  input: readonly LiteRecord[] | LiteColumns,
  options?: LiteNativeDowngradeOptions,
): Promise<{ records: LiteRecord[]; report: LiteNativeDowngradeReport }> {
  return nativeDowngradeLiteSync(input, options);
}

export const liteNativeDowngradePlugin: LitePluginModule = /*@__PURE__*/ Object.freeze({
  kind: "plugin",
  id: "dan_any.plugin.native-downgrade",
  invoke(method, config, input) {
    if (method !== "apply") throw new Error(`dan-any lite: unknown native-downgrade method '${method}'`);
    if (typeof input === "string" || (!isLiteColumns(input) && input.some((r) => Array.isArray(r) || isLiteColumns(r)))) {
      throw new Error("dan-any lite: native-downgrade expects Lite records or columns");
    }
    return nativeDowngradeLiteSync(input as readonly LiteRecord[] | LiteColumns, config as LiteNativeDowngradeOptions);
  },
});

export interface LiteDetectorModule {
  readonly kind: "detector";
  readonly detect: (bytes: Uint8Array, filename: string, contentType: string) => string | null;
}

export interface LiteProcessModule {
  readonly kind: "process";
  readonly processWithReport: (
    input: readonly LiteRecord[] | LiteColumns,
    options?: LiteProcessOptions,
  ) => LiteProcessResult<LiteRecord[]>;
}

export interface LiteNoopModule {
  readonly kind: "noop";
  readonly id?: string;
}

export type LiteUseModule =
  | LiteAdapterModule
  | LiteExporterModule
  | LitePluginModule
  | LiteDetectorModule
  | LiteProcessModule
  | LiteNoopModule
  | readonly LiteUseModule[];

export interface LiteClient {
  use(modules: LiteUseModule): this;
  detect(input: LiteInput, options?: LiteImportOptions): string | null;
  import(input: LiteInput, adapterId: string, options?: LiteImportOptions): LiteRecord[];
  importObject(parsed: unknown, adapterId: string, options?: LiteImportOptions): LiteRecord[];
  importColumns(input: LiteInput, adapterId: string, options?: LiteImportOptions): LiteColumns;
  importChunked(
    input: LiteInput | Record<string, unknown> | unknown[],
    adapterId: string,
    options: LiteChunkedOptions,
  ): Promise<number>;
  export(
    input: readonly LiteRecord[] | LiteColumns,
    targetAdapterId: string,
    options?: LiteExportOptions,
  ): Uint8Array;
  exportText(
    input: readonly LiteRecord[] | LiteColumns,
    targetAdapterId: string,
    options?: LiteExportOptions,
  ): string;
  convert(input: LiteInput, options: LiteConvertOptions): LiteConvertResult;
  convertText(input: LiteInput, options: LiteConvertOptions): string;
  process(
    input: readonly LiteRecord[] | LiteColumns,
    options?: LiteProcessOptions,
  ): LiteProcessResult<LiteRecord[]>;
  plugin(
    pluginId: string,
    method: string,
    config: Record<string, unknown> | undefined,
    input: LitePluginInput,
  ): LitePluginCallResult;
  runPipeline(
    input: readonly LiteRecord[] | LiteColumns,
    steps: readonly LitePipelineStep[],
  ): LitePipelineResult;
}

export interface LiteClientRuntime {
  detect(input: LiteInput, options?: LiteImportOptions): string | null;
  import(input: LiteInput, adapterId: string, options?: LiteImportOptions): LiteRecord[];
  importObject(parsed: unknown, adapterId: string, options?: LiteImportOptions): LiteRecord[];
  importColumns(input: LiteInput, adapterId: string, options?: LiteImportOptions): LiteColumns;
  importChunked(
    input: LiteInput | Record<string, unknown> | unknown[],
    adapterId: string,
    options: LiteChunkedOptions,
  ): Promise<number>;
  export(
    input: readonly LiteRecord[] | LiteColumns,
    targetAdapterId: string,
    options?: LiteExportOptions,
  ): Uint8Array;
  transcode(
    input: LiteInput,
    srcAdapterId: string,
    dstAdapterId: string,
    options?: LiteTranscodeOptions,
  ): Uint8Array;
  processWithReport(
    input: readonly LiteRecord[] | LiteColumns,
    options?: LiteProcessOptions,
  ): LiteProcessResult<LiteRecord[]>;
  analytics<M extends LiteAnalyticsMethod>(
    input: readonly LiteRecord[] | LiteColumns,
    method: M,
    options?: LiteAnalyticsOptions,
  ): LiteAnalyticsReportFor<M>;
  convertScript(
    input: readonly LiteRecord[] | LiteColumns,
    options: LiteScriptConvertOptions,
  ): LiteRecord[];
  convertScriptText(text: string, options: LiteScriptConvertOptions): string;
  alignBatches(
    batches: readonly (readonly LiteRecord[] | LiteColumns)[],
    options?: LiteAlignOptions,
  ): LiteAlignBatchesResult<LiteRecord[][]>;
  alignAndMerge(
    batches: readonly (readonly LiteRecord[] | LiteColumns)[],
    options?: LiteAlignOptions,
  ): LiteRecord[];
  curate(
    batches: readonly (readonly LiteRecord[] | LiteColumns)[],
    options?: LiteCurateOptions,
  ): LiteCurateResult;
  verifyWatermark(
    input: readonly LiteRecord[] | LiteColumns,
    secret: string,
    expectedResourceKey?: string,
  ): LiteWatermarkVerifyReport;
  stripWatermark(input: readonly LiteRecord[] | LiteColumns): LiteRecord[];
}

export function normalizeWatermarkInjectConfig(cfg?: Record<string, unknown>): LiteProcessOptions {
  const w = (cfg ?? {}) as LiteWatermarkInjectOptions;
  return {
    watermarkText: w.watermarkText ?? w.text,
    watermarkSecret: w.watermarkSecret ?? w.secret,
    watermarkResourceKey: w.watermarkResourceKey ?? w.resourceKey,
    watermarkIntervalSec: w.watermarkIntervalSec ?? w.intervalSec,
    watermarkFirstSec: w.watermarkFirstSec ?? w.firstSec,
    watermarkMax: w.watermarkMax ?? w.max,
    watermarkTimestampMs: w.watermarkTimestampMs ?? w.timestampMs,
    watermarkNonce: w.watermarkNonce ?? w.nonce,
    watermarkSeed: w.watermarkSeed ?? w.seed,
  };
}

function defaultMethodForLitePlugin(pluginId: string): string {
  switch (pluginId) {
    case "dan_any.plugin.watermark":
      return "inject";
    case "dan_any.plugin.curation":
      return "curate";
    case "dan_any.plugin.analytics":
      return "heatmap";
    default:
      return "apply";
  }
}

/** Build a symmetric LiteClient façade over a JS or pre-initialized WASM runtime. */
export function buildLiteClient(rt: LiteClientRuntime): LiteClient {
  const convert = (input: LiteInput, options: LiteConvertOptions): LiteConvertResult => {
    const rawFrom = options.from ?? rt.detect(input, options);
    if (!rawFrom) {
      throw new Error("dan-any lite: could not detect source adapter format");
    }
    const inputAdapterId = canonicalLiteAdapterId(rawFrom);
    const outputAdapterId = canonicalLiteAdapterId(options.to);
    const bytes = rt.transcode(input, inputAdapterId, outputAdapterId, options);
    return { bytes, inputAdapterId, outputAdapterId };
  };

  const plugin = (
    pluginId: string,
    method: string,
    config: Record<string, unknown> | undefined,
    input: LitePluginInput,
  ): LitePluginCallResult => {
    const id = canonicalLitePluginId(pluginId);
    const m = (method || defaultMethodForLitePlugin(id)).trim().toLowerCase();
    switch (id) {
      case "dan_any.plugin.analytics": {
        if (
          m !== "heatmap" &&
          m !== "find_peak" &&
          m !== "content_stats" &&
          m !== "field_stats" &&
          m !== "daily_heatmap"
        ) {
          throw new Error(`dan-any lite: unknown analytics method '${method}'`);
        }
        const report = rt.analytics(
          input as readonly LiteRecord[] | LiteColumns,
          m,
          config as LiteAnalyticsOptions | undefined,
        );
        return { report };
      }
      case "dan_any.plugin.curation": {
        const batches = input as readonly (readonly LiteRecord[] | LiteColumns)[];
        if (m === "align" || m === "estimate_offset") {
          const res = rt.alignBatches(batches, config as LiteAlignOptions | undefined);
          return { batches: res.batches, report: res.estimates };
        }
        if (m === "align_and_merge") {
          const records = rt.alignAndMerge(batches, config as LiteAlignOptions | undefined);
          return { records };
        }
        if (m === "curate") {
          const res = rt.curate(batches, config as LiteCurateOptions | undefined);
          return { batches: res.batches, report: res.report };
        }
        throw new Error(`dan-any lite: unknown curation method '${method}'`);
      }
      case "dan_any.plugin.detaolu":
      case "dan_any.plugin.timeline":
      case "dan_any.plugin.transform": {
        if (m !== "apply") {
          throw new Error(`dan-any lite: unknown method '${method}' for ${id}`);
        }
        const res = rt.processWithReport(
          input as readonly LiteRecord[] | LiteColumns,
          config as LiteProcessOptions | undefined,
        );
        return { records: res.records, report: res.report };
      }
      case "dan_any.plugin.script-convert": {
        const opts = (config ?? { direction: "simplified" }) as unknown as LiteScriptConvertOptions;
        if (m === "convert_text" || typeof input === "string") {
          return { text: rt.convertScriptText(String(input), opts) };
        }
        if (m !== "apply") {
          throw new Error(`dan-any lite: unknown script-convert method '${method}'`);
        }
        return {
          records: rt.convertScript(input as readonly LiteRecord[] | LiteColumns, opts),
        };
      }
      case "dan_any.plugin.watermark": {
        const recs = input as readonly LiteRecord[] | LiteColumns;
        if (m === "inject" || m === "apply") {
          const res = rt.processWithReport(recs, normalizeWatermarkInjectConfig(config));
          return { records: res.records, report: res.report };
        }
        if (m === "verify") {
          const vc = (config ?? {}) as unknown as LiteWatermarkVerifyOptions;
          return { report: rt.verifyWatermark(recs, vc.secret ?? "", vc.expectedResourceKey) };
        }
        if (m === "strip") {
          return { records: rt.stripWatermark(recs) };
        }
        throw new Error(`dan-any lite: unknown watermark method '${method}'`);
      }
      case "dan_any.plugin.native-downgrade":
        return liteNativeDowngradePlugin.invoke(m, config, input);
      case "dan_any.plugin.federation-dedupe":
      case "dan_any.plugin.weight-formula":
        throw new Error(`dan-any lite: plugin '${id}' requires Full DanmakuBundle runtime`);
      default:
        throw new Error(`dan-any lite: unknown plugin '${pluginId}'`);
    }
  };

  const runPipeline = (
    input: readonly LiteRecord[] | LiteColumns,
    steps: readonly LitePipelineStep[],
  ): LitePipelineResult => {
    let current: LiteRecord[] = isLiteColumns(input) ? input.toRecords() : [...input];
    const stepReports: LitePipelineStepReport[] = [];
    for (const step of steps) {
      const id = canonicalLitePluginId(step.pluginId);
      const method = step.method ?? defaultMethodForLitePlugin(id);
      const out = plugin(id, method, step.config, current);
      if (out.records !== undefined) {
        current = out.records;
      }
      stepReports.push({ pluginId: id, method, report: out.report });
    }
    return { records: current, stepReports };
  };

  const client: LiteClient = {
    use(_modules: LiteUseModule) {
      return client;
    },
    detect: (input, options) => rt.detect(input, options),
    import: (input, adapterId, options) =>
      rt.import(input, canonicalLiteAdapterId(adapterId), options),
    importObject: (parsed, adapterId, options) =>
      rt.importObject(parsed, canonicalLiteAdapterId(adapterId), options),
    importColumns: (input, adapterId, options) =>
      rt.importColumns(input, canonicalLiteAdapterId(adapterId), options),
    importChunked: (input, adapterId, options) =>
      rt.importChunked(input, canonicalLiteAdapterId(adapterId), options),
    export: (input, targetAdapterId, options) =>
      rt.export(input, canonicalLiteAdapterId(targetAdapterId), options),
    exportText: (input, targetAdapterId, options) =>
      textDecoder.decode(rt.export(input, canonicalLiteAdapterId(targetAdapterId), options)),
    convert,
    convertText: (input, options) => textDecoder.decode(convert(input, options).bytes),
    process: (input, options) => rt.processWithReport(input, options),
    plugin,
    runPipeline,
  };
  return client;
}

/**
 * Create a tree-shakeable empty LiteClient (mirroring Full JS `createClient()`).
 * Register only needed adapters, exporters, and plugins via `client.use(...)`.
 */
export function createEmptyLiteClient(): LiteClient {
  const adapters = new Map<string, LiteAdapterModule>();
  const exporters = new Map<string, LiteExporterModule>();
  const plugins = new Map<string, LitePluginModule>();
  let detector: LiteDetectorModule | null = null;
  let processor: LiteProcessModule | null = null;

  const registerOne = (mod: LiteUseModule): void => {
    if (Array.isArray(mod)) {
      for (const item of mod) registerOne(item);
      return;
    }
    const single = mod as Exclude<LiteUseModule, readonly LiteUseModule[]>;
    switch (single.kind) {
      case "adapter":
        adapters.set(canonicalLiteAdapterId(single.id), single);
        break;
      case "exporter":
        exporters.set(canonicalLiteAdapterId(single.id), single);
        break;
      case "plugin":
        plugins.set(canonicalLitePluginId(single.id), single);
        break;
      case "detector":
        detector = single;
        break;
      case "process":
        processor = single;
        break;
      case "noop":
        break;
    }
  };

  const getAdapter = (adapterId: string): LiteAdapterModule => {
    const cid = canonicalLiteAdapterId(adapterId);
    const mod = adapters.get(cid);
    if (!mod) {
      throw new Error(
        `dan-any lite: adapter '${cid}' is not registered; call client.use(...) first`,
      );
    }
    return mod;
  };

  const getExporter = (adapterId: string): LiteExporterModule => {
    const cid = canonicalLiteAdapterId(adapterId);
    const mod = exporters.get(cid);
    if (!mod) {
      throw new Error(
        `dan-any lite: exporter '${cid}' is not registered; call client.use(...) first`,
      );
    }
    return mod;
  };

  const detect = (input: LiteInput, options?: LiteImportOptions): string | null => {
    if (!detector) {
      throw new Error(
        "dan-any lite: detector is not registered; pass liteDetector or liteAllAdapters to client.use(...)",
      );
    }
    return detector.detect(
      toLiteBytes(input),
      options?.filename ?? "",
      options?.contentType ?? "",
    );
  };

  const importRecords = (
    input: LiteInput,
    adapterId: string,
    options?: LiteImportOptions,
  ): LiteRecord[] => {
    return getAdapter(adapterId).importBytes(
      toLiteBytes(input),
      options?.allowLossyReimport === true,
    );
  };

  const importObj = (
    parsed: unknown,
    adapterId: string,
    options?: LiteImportOptions,
  ): LiteRecord[] => {
    if (parsed === null || parsed === undefined) return [];
    if (typeof parsed === "string") return importRecords(parsed, adapterId, options);
    const mod = getAdapter(adapterId);
    if (mod.importObject) {
      return mod.importObject(parsed, options?.allowLossyReimport === true);
    }
    return mod.importBytes(
      toLiteBytes(JSON.stringify(parsed)),
      options?.allowLossyReimport === true,
    );
  };

  const exportRecords = (
    input: readonly LiteRecord[] | LiteColumns,
    targetAdapterId: string,
    options?: LiteExportOptions,
  ): Uint8Array => {
    const recs = isLiteColumns(input) ? input.toRecords() : input;
    return getExporter(targetAdapterId).exportRecords(recs, encodeLiteExportOptions(options));
  };

  const processRecords = (
    input: readonly LiteRecord[] | LiteColumns,
    options?: LiteProcessOptions,
  ): LiteProcessResult<LiteRecord[]> => {
    if (processor) {
      return processor.processWithReport(input, options);
    }
    const opts = options ?? {};
    const initial: LiteRecord[] = isLiteColumns(input) ? input.toRecords() : [...input];
    const hasTimelineOpts =
      opts.clipStartMs != null ||
      opts.clipEndMs != null ||
      (opts.offsetMs != null && Number(opts.offsetMs) !== 0) ||
      opts.scaleRatio != null ||
      opts.sourceDurationMs != null ||
      opts.targetDurationMs != null ||
      (opts.timelineSegments != null && opts.timelineSegments.length > 0);
    const hasScriptOpts = opts.scriptConvert === "simplified" || opts.scriptConvert === "traditional";
    const hasDetaoluOpts =
      Boolean(opts.blockedWords) ||
      Boolean(opts.whitelist) ||
      (opts.forceRules != null && opts.forceRules.length > 0) ||
      (opts.minLikes != null && opts.minLikes > 0) ||
      opts.dedupe === true ||
      opts.sortByPosition === true ||
      (opts.groupBucketMs != null && opts.groupBucketMs > 0) ||
      (opts.timePointToleranceMs != null && opts.timePointToleranceMs > 0) ||
      (opts.timeWindowMs != null && opts.timeWindowMs > 0);
    const hasTransformOpts =
      opts.likeBadgeEnabled === true ||
      (opts.maxRecords != null && opts.maxRecords > 0) ||
      opts.foldTopBottom === true ||
      opts.foldReverse === true ||
      Boolean(opts.colorMode) ||
      (opts.gradientChance != null && opts.gradientChance > 0);
    const hasWatermarkOpts = Boolean(opts.watermarkText);

    const tlPlugin = plugins.get("dan_any.plugin.timeline");
    const scPlugin = plugins.get("dan_any.plugin.script-convert");
    const dtPlugin = plugins.get("dan_any.plugin.detaolu");
    const trPlugin = plugins.get("dan_any.plugin.transform");
    const wmPlugin = plugins.get("dan_any.plugin.watermark");

    if (!tlPlugin && !scPlugin && !dtPlugin && !trPlugin && !wmPlugin) {
      throw new Error(
        "dan-any lite: no process stage plugins registered; pass litePluginDetaolu / litePluginTransform / litePluginProcess to client.use(...)",
      );
    }
    if (hasTimelineOpts && !tlPlugin) {
      throw new Error(
        "dan-any lite: timeline options require litePluginTimeline; register it via client.use(...)",
      );
    }
    if (hasScriptOpts && !scPlugin) {
      throw new Error(
        "dan-any lite: scriptConvert options require litePluginScriptConvert; register it via client.use(...)",
      );
    }
    if (hasDetaoluOpts && !dtPlugin) {
      throw new Error(
        "dan-any lite: filter/dedupe options require litePluginDetaolu; register it via client.use(...)",
      );
    }
    if (hasTransformOpts && !trPlugin) {
      throw new Error(
        "dan-any lite: display/badge/limit options require litePluginTransform; register it via client.use(...)",
      );
    }
    if (hasWatermarkOpts && !wmPlugin) {
      throw new Error(
        "dan-any lite: watermark options require litePluginWatermark; register it via client.use(...)",
      );
    }

    let current = initial;
    let timelineKeptCount = current.length;
    let scriptConverted = 0;
    let filteredCount = current.length;
    let groupedCount = current.length;
    let sampledDropped = 0;
    let placementFolded = 0;
    let colorChanged = 0;
    let gradientChanged = 0;
    let likeBadgesApplied = 0;
    let watermarksInjected = 0;
    let blacklistHits: LiteBlacklistRuleStats[] = [];
    let invalidPatterns: string[] = [];

    if (hasTimelineOpts && tlPlugin) {
      const res = tlPlugin.invoke("apply", opts as Record<string, unknown>, current);
      if (res.records) current = res.records;
      const rep = res.report as LiteProcessReport | undefined;
      timelineKeptCount = rep?.timelineKeptCount ?? current.length;
      filteredCount = current.length;
      groupedCount = current.length;
    }
    if (hasScriptOpts && scPlugin) {
      const res = scPlugin.invoke(
        "apply",
        {
          direction: opts.scriptConvert,
          customEntries: opts.scriptConvertCustom,
          regional: opts.scriptConvertRegional,
        },
        current,
      );
      if (res.records) current = res.records;
      const rep = res.report as LiteProcessReport | undefined;
      scriptConverted = rep?.scriptConverted ?? 0;
    }
    if (hasDetaoluOpts && dtPlugin) {
      const res = dtPlugin.invoke("apply", opts as Record<string, unknown>, current);
      if (res.records) current = res.records;
      const rep = res.report as LiteProcessReport | undefined;
      filteredCount = rep?.filteredCount ?? current.length;
      groupedCount = rep?.groupedCount ?? current.length;
      blacklistHits = rep?.blacklistHits ?? [];
      invalidPatterns = rep?.invalidPatterns ?? [];
    }
    if (hasTransformOpts && trPlugin) {
      const res = trPlugin.invoke("apply", opts as Record<string, unknown>, current);
      if (res.records) current = res.records;
      const rep = res.report as LiteProcessReport | undefined;
      sampledDropped = rep?.sampledDropped ?? 0;
      placementFolded = rep?.placementFolded ?? 0;
      colorChanged = rep?.colorChanged ?? 0;
      gradientChanged = rep?.gradientChanged ?? 0;
      likeBadgesApplied = rep?.likeBadgesApplied ?? 0;
    }
    if (hasWatermarkOpts && wmPlugin) {
      const res = wmPlugin.invoke("inject", opts as Record<string, unknown>, current);
      if (res.records) current = res.records;
      const rep = res.report as LiteProcessReport | undefined;
      watermarksInjected = rep?.watermarksInjected ?? 0;
    }

    return {
      records: current,
      report: {
        inputCount: initial.length,
        timelineKeptCount,
        scriptConverted,
        filteredCount,
        groupedCount,
        outputCount: current.length,
        sampledDropped,
        placementFolded,
        colorChanged,
        gradientChanged,
        likeBadgesApplied,
        watermarksInjected,
        blacklistHits,
        invalidPatterns,
      },
    };
  };

  const convert = (input: LiteInput, options: LiteConvertOptions): LiteConvertResult => {
    const rawFrom = options.from ?? detect(input, options);
    if (!rawFrom) {
      throw new Error("dan-any lite: could not detect source adapter format");
    }
    const inputAdapterId = canonicalLiteAdapterId(rawFrom);
    const outputAdapterId = canonicalLiteAdapterId(options.to);
    let recs = importRecords(input, inputAdapterId, options);
    if (options.process) {
      recs = processRecords(recs, options.process).records;
    }
    const bytes = exportRecords(recs, outputAdapterId, options);
    return { bytes, inputAdapterId, outputAdapterId };
  };

  const callPlugin = (
    pluginId: string,
    method: string,
    config: Record<string, unknown> | undefined,
    input: LitePluginInput,
  ): LitePluginCallResult => {
    const id = canonicalLitePluginId(pluginId);
    if (
      id === "dan_any.plugin.federation-dedupe" ||
      id === "dan_any.plugin.weight-formula"
    ) {
      throw new Error(`dan-any lite: plugin '${id}' requires Full DanmakuBundle runtime`);
    }
    const mod = plugins.get(id);
    if (!mod) {
      throw new Error(
        `dan-any lite: plugin '${id}' is not registered; call client.use(...) first`,
      );
    }
    const m = (method || defaultMethodForLitePlugin(id)).trim().toLowerCase();
    return mod.invoke(m, config, input);
  };

  const runPipeline = (
    input: readonly LiteRecord[] | LiteColumns,
    steps: readonly LitePipelineStep[],
  ): LitePipelineResult => {
    let current: LiteRecord[] = isLiteColumns(input) ? input.toRecords() : [...input];
    const stepReports: LitePipelineStepReport[] = [];
    for (const step of steps) {
      const id = canonicalLitePluginId(step.pluginId);
      const method = step.method ?? defaultMethodForLitePlugin(id);
      const out = callPlugin(id, method, step.config, current);
      if (out.records !== undefined) {
        current = out.records;
      }
      stepReports.push({ pluginId: id, method, report: out.report });
    }
    return { records: current, stepReports };
  };

  const client: LiteClient = {
    use(modules: LiteUseModule) {
      registerOne(modules);
      return client;
    },
    detect,
    import: importRecords,
    importObject: importObj,
    importColumns: (input, adapterId, options) => {
      const mod = getAdapter(adapterId);
      if (mod.importColumns) {
        return mod.importColumns(toLiteBytes(input), options?.allowLossyReimport === true);
      }
      throw new Error(
        `dan-any lite: adapter '${canonicalLiteAdapterId(adapterId)}' does not expose DLT2 columns; use import() or register via ./lite/adapters/all`,
      );
    },
    importChunked: async (input, adapterId, options) => {
      const chunkSize = Math.max(1, Math.trunc(options.chunkSize ?? 1000));
      const all =
        typeof input === "object" && input !== null && !(input instanceof Uint8Array)
          ? importObj(input, adapterId, options)
          : importRecords(input as LiteInput, adapterId, options);
      const total = all.length;
      for (let off = 0; off < total; off += chunkSize) {
        const end = Math.min(off + chunkSize, total);
        await options.onChunk(all.slice(off, end), { processed: end, total });
      }
      return total;
    },
    export: exportRecords,
    exportText: (input, targetAdapterId, options) =>
      textDecoder.decode(exportRecords(input, targetAdapterId, options)),
    convert,
    convertText: (input, options) => textDecoder.decode(convert(input, options).bytes),
    process: processRecords,
    plugin: callPlugin,
    runPipeline,
  };
  return client;
}
