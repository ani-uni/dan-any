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

export interface LiteExportOptions {
  biliXmlLegacyP8?: boolean;
  ddplayEmitColorV2?: boolean;
  /** Inject the dan-any lossy export marker record (default: true) */
  lossyMarker?: boolean;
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
  assScrollTimeMs?: number;
  assFixTimeMs?: number;
  assLineGap?: number;
  assSideMargin?: number;
  assDropOverflow?: boolean;
}

export interface LiteProcessOptions {
  clipStartMs?: number;
  clipEndMs?: number;
  offsetMs?: number | bigint;
  scaleRatio?: number;
  sourceDurationMs?: number | bigint;
  targetDurationMs?: number | bigint;
  negativePolicy?: string;
  blockedWords?: string;
  groupBucketMs?: number;
  timePointToleranceMs?: number;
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
const textDecoder = new TextDecoder();
const textEncoder = new TextEncoder();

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
  if (options.assScrollTimeMs != null) pairs.push(`ass_scroll_time_ms=${Math.trunc(options.assScrollTimeMs)}`);
  if (options.assFixTimeMs != null) pairs.push(`ass_fix_time_ms=${Math.trunc(options.assFixTimeMs)}`);
  if (options.assLineGap != null) pairs.push(`ass_line_gap=${options.assLineGap}`);
  if (options.assSideMargin != null) pairs.push(`ass_side_margin=${options.assSideMargin}`);
  if (options.assDropOverflow != null) pairs.push(`ass_drop_overflow=${options.assDropOverflow ? 1 : 0}`);
  if (options.lossyMarker != null) pairs.push(`lossy_marker=${options.lossyMarker ? 1 : 0}`);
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
  addStr("blocked_words", options.blockedWords);
  addInt("group_bucket_ms", options.groupBucketMs);
  addInt("time_point_tolerance_ms", options.timePointToleranceMs);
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
