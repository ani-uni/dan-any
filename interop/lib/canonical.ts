// TS 侧规范实现（独立于 MoonBit 产物，供 conformance 向量复算）。
// 规范来源：
// - core/dan-any-core/src/digest/semantic.mbt 头注释（Semantic Digest v1）
// - core/dan-any-core/src/identity/identity.mbt（OriginID v1）
// - core/dan-any-core/src/time/time.mbt（十进制秒 → 毫秒）
import { createHash } from "node:crypto";

export class CanonicalWriter {
  private chunks: number[] = [];

  utf8(s: string): this {
    this.chunks.push(...Buffer.from(s, "utf8"));
    return this;
  }
  raw(b: Uint8Array): this {
    this.chunks.push(...b);
    return this;
  }
  byte(b: number): this {
    this.chunks.push(b & 0xff);
    return this;
  }
  u32be(v: number): this {
    const x = v >>> 0;
    this.chunks.push((x >>> 24) & 0xff, (x >>> 16) & 0xff, (x >>> 8) & 0xff, x & 0xff);
    return this;
  }
  i32be(v: number): this {
    const x = v | 0;
    this.chunks.push((x >>> 24) & 0xff, (x >>> 16) & 0xff, (x >>> 8) & 0xff, x & 0xff);
    return this;
  }
  i64be(v: bigint): this {
    const x = BigInt.asIntN(64, v);
    for (let shift = 56n; shift >= 0n; shift -= 8n) {
      this.chunks.push(Number((x >> shift) & 0xffn));
    }
    return this;
  }
  strField(s: string): this {
    const b = Buffer.from(s, "utf8");
    this.u32be(b.length);
    return this.utf8(s);
  }
  presence(yes: boolean): this {
    return this.byte(yes ? 0x01 : 0x00);
  }
  bytes(): Uint8Array {
    return Uint8Array.from(this.chunks);
  }
}

export const sha256hex = (b: Uint8Array) =>
  createHash("sha256").update(b).digest("hex");

export interface SemanticDanmaku {
  positionMs: number;
  durationMs?: number;
  author?: { domain: string; id: string };
  placement: number;
  fontSizePx?: number;
  fontColorArgb?: number;
  fontOpacity?: number;
  fontBold?: boolean;
  gradient?: {
    stops: { colorArgb: number; positionPermille?: number }[];
    angleDeg?: number;
  };
  tags: number[];
  content:
    | { kind: "text"; text: string }
    | { kind: "native"; data: Uint8Array };
  sendTime?: { seconds: bigint; nanos: number };
}

export function semanticDigestV1(d: SemanticDanmaku): string {
  const w = new CanonicalWriter();
  w.utf8("dan-any:content:v1").byte(0x00);
  // 0x01 time.position_ms
  w.byte(0x01).u32be(d.positionMs);
  // 0x02 time.duration_ms
  w.byte(0x02).presence(d.durationMs !== undefined);
  if (d.durationMs !== undefined) w.u32be(d.durationMs);
  // 0x03 author
  w.byte(0x03).presence(d.author !== undefined);
  if (d.author) w.strField(d.author.domain).strField(d.author.id);
  // 0x04 placement
  w.byte(0x04).u32be(d.placement);
  // 0x05-0x08 font
  w.byte(0x05).presence(d.fontSizePx !== undefined);
  if (d.fontSizePx !== undefined) w.u32be(d.fontSizePx);
  w.byte(0x06).presence(d.fontColorArgb !== undefined);
  if (d.fontColorArgb !== undefined) w.u32be(d.fontColorArgb);
  w.byte(0x07).presence(d.fontOpacity !== undefined);
  if (d.fontOpacity !== undefined) w.u32be(d.fontOpacity);
  w.byte(0x08).presence(d.fontBold !== undefined);
  if (d.fontBold !== undefined) w.byte(d.fontBold ? 0x01 : 0x00);
  // 0x09 tags：升序去重
  const tags = [...new Set(d.tags)].sort((a, b) => a - b);
  w.byte(0x09).u32be(tags.length);
  for (const t of tags) w.u32be(t);
  // 0x0A content
  w.byte(0x0a);
  if (d.content.kind === "text") {
    w.u32be(1);
    w.strField(d.content.text);
  } else {
    w.u32be(3);
    w.u32be(d.content.data.length);
    w.raw(d.content.data);
  }
  // 0x0B send_time
  w.byte(0x0b).presence(d.sendTime !== undefined);
  if (d.sendTime) {
    w.i64be(d.sendTime.seconds).i32be(d.sendTime.nanos);
  }
  // 0x0C gradient（与其他 optional 字段同构：总是写 tag + presence）
  w.byte(0x0c).presence(d.gradient !== undefined);
  if (d.gradient) {
    w.u32be(d.gradient.stops.length);
    for (const stop of d.gradient.stops) {
      w.u32be(stop.colorArgb);
      w.presence(stop.positionPermille !== undefined);
      if (stop.positionPermille !== undefined) w.u32be(stop.positionPermille);
    }
    w.presence(d.gradient.angleDeg !== undefined);
    if (d.gradient.angleDeg !== undefined) w.u32be(d.gradient.angleDeg);
  }
  w.byte(0x00).byte(0xff);
  return sha256hex(w.bytes());
}

export function originIdV1(
  platform: string,
  opts: { mediaId?: string; danmakuId?: string; authorId?: string } = {},
): string {
  const norm = (s: string) => s.trim().toLowerCase();
  const w = new CanonicalWriter();
  w.utf8("dan-any:origin:v1");
  for (const f of [
    norm(platform),
    (opts.danmakuId ?? "").trim(),
    (opts.mediaId ?? "").trim(),
    (opts.authorId ?? "").trim(),
  ]) {
    w.strField(f);
  }
  return sha256hex(w.bytes());
}

const I64_MAX = 9223372036854775807n;

/**
 * 十进制秒 → 毫秒（计划 §5.2）：精确十进制、最近毫秒、半值远离零。
 * 非法/负数/指数/空白/溢出返回 null。
 */
export function decimalSecondsToMs(s: string): bigint | null {
  const m = /^(\d+)(?:\.(\d+))?$/.exec(s);
  if (!m) return null;
  const intPart = BigInt(m[1]);
  if (intPart > I64_MAX / 1000n) return null;
  let ms = intPart * 1000n;
  const frac = m[2];
  if (frac !== undefined) {
    const digit = (i: number) => (i < frac.length ? Number(frac[i]) : 0);
    ms += BigInt(digit(0) * 100 + digit(1) * 10 + digit(2));
    if (digit(3) >= 5) ms += 1n;
  }
  return ms > I64_MAX ? null : ms;
}
