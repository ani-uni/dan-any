// Shared Lite engine TypeScript types and zero-copy DLT1 columnar SoA codec.
// Zero dependencies on @bufbuild/protobuf or full DanmakuBundle runtime.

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
}

export interface LiteColumns {
  readonly count: number;
  readonly positionMs: Uint32Array;
  /** Low 24 bits = RGB color, high 8 bits = placement mode */
  readonly colorMode: Uint32Array;
  /** -1 if no gradient, else 24-bit RGB */
  readonly gradEndRgb: Int32Array;
  /** -1 if no like signal, else >= 0 */
  readonly likeCount: Int32Array;
  /** Low 16 bits = fontSize, high 16 bits = opacity + 1 (0 means unspecified) */
  readonly fontSizeOpacity: Uint32Array;
  readonly sendTimeLo: Uint32Array;
  readonly sendTimeHi: Int32Array;
  readonly textEnds: Uint32Array;
  readonly idEnds: Uint32Array;
  readonly authorEnds: Uint32Array;
  readonly textPool: Uint8Array;
  readonly idPool: Uint8Array;
  readonly authorPool: Uint8Array;
  /** Backing DLT1 buffer (can be passed directly to exportLite without re-encoding). */
  readonly raw: Uint8Array;
  textAt(index: number): string;
  idAt(index: number): string;
  authorAt(index: number): string;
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
}

export interface LiteExportOptions {
  biliXmlLegacyP8?: boolean;
  ddplayEmitColorV2?: boolean;
  assPlayResX?: number;
  assPlayResY?: number;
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

export interface LiteTranscodeOptions extends LiteImportOptions, LiteExportOptions {}

export type LiteInput = Uint8Array | string;

const SOA_HEADER_BYTES = 24;
const SOA_COL_COUNT = 10;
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

/** Zero-copy DLT1 columnar view decoder. */
export function decodeLiteSoa(bytes: Uint8Array): LiteColumns {
  const aligned =
    bytes.byteOffset % 4 === 0 ? bytes : new Uint8Array(bytes.slice());
  if (
    aligned.byteLength < SOA_HEADER_BYTES ||
    aligned[0] !== 0x44 ||
    aligned[1] !== 0x4c ||
    aligned[2] !== 0x54 ||
    aligned[3] !== 0x31
  ) {
    return emptyLiteColumns();
  }
  const dv = new DataView(aligned.buffer, aligned.byteOffset, aligned.byteLength);
  const count = dv.getUint32(4, true);
  const textPoolLen = dv.getUint32(8, true);
  const idPoolLen = dv.getUint32(12, true);
  const authorPoolLen = dv.getUint32(16, true);
  const colBytes = count * 4;
  const poolsOff = SOA_HEADER_BYTES + colBytes * SOA_COL_COUNT;
  if (poolsOff + textPoolLen + idPoolLen + authorPoolLen > aligned.byteLength) {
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
  const textEnds = new Uint32Array(buf, base + colBytes * 7, count);
  const idEnds = new Uint32Array(buf, base + colBytes * 8, count);
  const authorEnds = new Uint32Array(buf, base + colBytes * 9, count);
  const textPool = aligned.subarray(poolsOff, poolsOff + textPoolLen);
  const idPool = aligned.subarray(poolsOff + textPoolLen, poolsOff + textPoolLen + idPoolLen);
  const authorPool = aligned.subarray(
    poolsOff + textPoolLen + idPoolLen,
    poolsOff + textPoolLen + idPoolLen + authorPoolLen,
  );

  const textAt = (i: number): string => {
    const start = i === 0 ? 0 : textEnds[i - 1];
    const end = textEnds[i];
    return start === end ? "" : textDecoder.decode(textPool.subarray(start, end));
  };
  const idAt = (i: number): string => {
    const start = i === 0 ? 0 : idEnds[i - 1];
    const end = idEnds[i];
    return start === end ? "" : textDecoder.decode(idPool.subarray(start, end));
  };
  const authorAt = (i: number): string => {
    const start = i === 0 ? 0 : authorEnds[i - 1];
    const end = authorEnds[i];
    return start === end ? "" : textDecoder.decode(authorPool.subarray(start, end));
  };
  const sendTimeAt = (i: number): number => sendTimeHi[i] * 4294967296 + sendTimeLo[i];

  const sliceRecords = (start: number, end: number): LiteRecord[] => {
    const s = Math.max(0, Math.min(count, start));
    const e = Math.max(s, Math.min(count, end));
    const len = e - s;
    const out = new Array<LiteRecord>(len);
    let tPrev = s === 0 ? 0 : textEnds[s - 1];
    let idPrev = s === 0 ? 0 : idEnds[s - 1];
    let aPrev = s === 0 ? 0 : authorEnds[s - 1];
    for (let i = s; i < e; i++) {
      const tEnd = textEnds[i];
      const idEnd = idEnds[i];
      const aEnd = authorEnds[i];
      const cm = colorMode[i];
      const fso = fontSizeOpacity[i];
      const opRaw = fso >>> 16;
      out[i - s] = {
        id: idEnd === idPrev ? "" : textDecoder.decode(idPool.subarray(idPrev, idEnd)),
        positionMs: positionMs[i],
        placement: cm >>> 24,
        colorRgb: cm & 0xffffff,
        gradEndRgb: gradEndRgb[i],
        likeCount: likeCount[i],
        fontSize: fso & 0xffff,
        opacity: opRaw === 0 ? -1 : opRaw - 1,
        sendTime: sendTimeHi[i] * 4294967296 + sendTimeLo[i],
        author: aEnd === aPrev ? "" : textDecoder.decode(authorPool.subarray(aPrev, aEnd)),
        text: tEnd === tPrev ? "" : textDecoder.decode(textPool.subarray(tPrev, tEnd)),
      };
      tPrev = tEnd;
      idPrev = idEnd;
      aPrev = aEnd;
    }
    return out;
  };

  return {
    count,
    positionMs,
    colorMode,
    gradEndRgb,
    likeCount,
    fontSizeOpacity,
    sendTimeLo,
    sendTimeHi,
    textEnds,
    idEnds,
    authorEnds,
    textPool,
    idPool,
    authorPool,
    raw: aligned,
    textAt,
    idAt,
    authorAt,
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
  empty[3] = 0x31;
  return {
    count: 0,
    positionMs: new Uint32Array(0),
    colorMode: new Uint32Array(0),
    gradEndRgb: new Int32Array(0),
    likeCount: new Int32Array(0),
    fontSizeOpacity: new Uint32Array(0),
    sendTimeLo: new Uint32Array(0),
    sendTimeHi: new Int32Array(0),
    textEnds: new Uint32Array(0),
    idEnds: new Uint32Array(0),
    authorEnds: new Uint32Array(0),
    textPool: new Uint8Array(0),
    idPool: new Uint8Array(0),
    authorPool: new Uint8Array(0),
    raw: empty,
    textAt: () => "",
    idAt: () => "",
    authorAt: () => "",
    sendTimeAt: () => 0,
    sliceRecords: () => [],
    toRecords: () => [],
  };
}

/** Encode LiteRecord[] into DLT1 binary buffer (used when exporting records via WASM). */
export function encodeLiteSoa(records: readonly LiteRecord[]): Uint8Array {
  const n = records.length;
  if (n === 0) return emptyLiteColumns().raw;
  const textChunks = new Array<Uint8Array>(n);
  const idChunks = new Array<Uint8Array>(n);
  const authorChunks = new Array<Uint8Array>(n);
  let textLen = 0;
  let idLen = 0;
  let authorLen = 0;
  for (let i = 0; i < n; i++) {
    const r = records[i];
    const tb = r.text ? textEncoder.encode(r.text) : new Uint8Array(0);
    const ib = r.id ? textEncoder.encode(r.id) : new Uint8Array(0);
    const ab = r.author ? textEncoder.encode(r.author) : new Uint8Array(0);
    textChunks[i] = tb;
    idChunks[i] = ib;
    authorChunks[i] = ab;
    textLen += tb.byteLength;
    idLen += ib.byteLength;
    authorLen += ab.byteLength;
  }
  const colBytes = n * 4;
  const poolsOff = SOA_HEADER_BYTES + colBytes * SOA_COL_COUNT;
  const total = poolsOff + textLen + idLen + authorLen;
  const out = new Uint8Array(total);
  const dv = new DataView(out.buffer);
  out[0] = 0x44;
  out[1] = 0x4c;
  out[2] = 0x54;
  out[3] = 0x31;
  dv.setUint32(4, n, true);
  dv.setUint32(8, textLen, true);
  dv.setUint32(12, idLen, true);
  dv.setUint32(16, authorLen, true);
  dv.setUint32(20, 0, true);

  const positionMs = new Uint32Array(out.buffer, SOA_HEADER_BYTES, n);
  const colorMode = new Uint32Array(out.buffer, SOA_HEADER_BYTES + colBytes, n);
  const gradEndRgb = new Int32Array(out.buffer, SOA_HEADER_BYTES + colBytes * 2, n);
  const likeCount = new Int32Array(out.buffer, SOA_HEADER_BYTES + colBytes * 3, n);
  const fontSizeOpacity = new Uint32Array(out.buffer, SOA_HEADER_BYTES + colBytes * 4, n);
  const sendTimeLo = new Uint32Array(out.buffer, SOA_HEADER_BYTES + colBytes * 5, n);
  const sendTimeHi = new Int32Array(out.buffer, SOA_HEADER_BYTES + colBytes * 6, n);
  const textEnds = new Uint32Array(out.buffer, SOA_HEADER_BYTES + colBytes * 7, n);
  const idEnds = new Uint32Array(out.buffer, SOA_HEADER_BYTES + colBytes * 8, n);
  const authorEnds = new Uint32Array(out.buffer, SOA_HEADER_BYTES + colBytes * 9, n);

  let tOff = 0;
  let idOff = 0;
  let aOff = 0;
  const tBase = poolsOff;
  const idBase = tBase + textLen;
  const aBase = idBase + idLen;

  for (let i = 0; i < n; i++) {
    const r = records[i];
    positionMs[i] = (r.positionMs ?? 0) >>> 0;
    const mode = (r.placement ?? 1) & 0xff;
    const rgb = (r.colorRgb ?? 0xffffff) & 0xffffff;
    colorMode[i] = rgb | (mode << 24);
    gradEndRgb[i] = r.gradEndRgb ?? -1;
    likeCount[i] = r.likeCount ?? -1;
    const fs = Math.max(0, Math.min(65535, r.fontSize ?? 25));
    const op = r.opacity == null || r.opacity < 0 ? 0 : (r.opacity + 1) & 0xffff;
    fontSizeOpacity[i] = fs | (op << 16);
    const st = Math.trunc(r.sendTime ?? 0);
    sendTimeLo[i] = st >>> 0;
    sendTimeHi[i] = Math.floor(st / 4294967296);

    const tb = textChunks[i];
    if (tb.byteLength > 0) out.set(tb, tBase + tOff);
    tOff += tb.byteLength;
    textEnds[i] = tOff;

    const ib = idChunks[i];
    if (ib.byteLength > 0) out.set(ib, idBase + idOff);
    idOff += ib.byteLength;
    idEnds[i] = idOff;

    const ab = authorChunks[i];
    if (ab.byteLength > 0) out.set(ab, aBase + aOff);
    aOff += ab.byteLength;
    authorEnds[i] = aOff;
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
  if (options.assFontName != null) pairs.push(`ass_font_name=${options.assFontName.replace(/\n/g, " ")}`);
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
  return pairs.length === 0 ? new Uint8Array(0) : textEncoder.encode(pairs.join("\n"));
}
