// P2 conformance：TS 侧独立实现 Semantic Digest v1 与 OriginID v1（规范见
// core/dan-any-core/src/digest/semantic.mbt 头注释），与 MoonBit 固定向量交叉验证。
// 运行: cd interop && bun test conformance.test.ts
import { test, expect } from "bun:test";
import { createHash } from "node:crypto";

// ---------- 通用编码原语（独立实现，不引用任何 MoonBit 产物） ----------

class CanonicalWriter {
  private chunks: number[] = [];

  utf8(s: string): this {
    this.chunks.push(...Buffer.from(s, "utf8"));
    return this;
  }
  byte(b: number): this {
    this.chunks.push(b & 0xff);
    return this;
  }
  u32be(v: number): this {
    // uint32 大端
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

const sha256hex = (b: Uint8Array) => createHash("sha256").update(b).digest("hex");

// ---------- Semantic Digest v1 独立实现 ----------

// 与 MoonBit 测试样例一一对应的语义输入
interface SemanticDanmaku {
  positionMs: number;
  durationMs?: number;
  author?: { domain: string; id: string };
  placement: number;
  fontSizePx?: number;
  fontColorArgb?: number;
  fontOpacity?: number;
  fontBold?: boolean;
  // 2026-12-01 D9：渐变色标；仅设置时写出 0x0C 段
  gradient?: {
    stops: { colorArgb: number; positionPermille?: number }[];
    angleDeg?: number;
  };
  tags: number[]; // 枚举数值
  content:
    | { kind: "text"; text: string }
    | { kind: "native"; data: Uint8Array };
  sendTime?: { seconds: bigint; nanos: number };
}

function semanticDigestV1(d: SemanticDanmaku): string {
  const w = new CanonicalWriter();
  w.utf8("dan-any:content:v1").byte(0x00);
  // 0x01 time.position_ms
  w.byte(0x01).u32be(d.positionMs);
  // 0x02 time.duration_ms
  w.byte(0x02).presence(d.durationMs !== undefined);
  if (d.durationMs !== undefined) w.u32be(d.durationMs);
  // 0x03 author
  w.byte(0x03).presence(d.author !== undefined);
  if (d.author) {
    w.strField(d.author.domain).strField(d.author.id);
  }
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
    w.utf8(""); // 占位：binary 分支单独处理
  }
  // 修正：上面 binary 编码写法不便，重写（见下方 contentNative 辅助）
  // 0x0B send_time
  w.byte(0x0b).presence(d.sendTime !== undefined);
  if (d.sendTime) {
    w.i64be(d.sendTime.seconds).i32be(d.sendTime.nanos);
  }
  w.byte(0x00).byte(0xff);
  return sha256hex(w.bytes());
}

// text/native 两分支统一入口（避免上面 writer 复用问题，重新完整编码）
function semanticDigestV1Text(d: Omit<SemanticDanmaku, "content"> & { content: { kind: "text"; text: string } }): string {
  const w = new CanonicalWriter();
  w.utf8("dan-any:content:v1").byte(0x00);
  w.byte(0x01).u32be(d.positionMs);
  w.byte(0x02).presence(d.durationMs !== undefined);
  if (d.durationMs !== undefined) w.u32be(d.durationMs);
  w.byte(0x03).presence(d.author !== undefined);
  if (d.author) w.strField(d.author.domain).strField(d.author.id);
  w.byte(0x04).u32be(d.placement);
  w.byte(0x05).presence(d.fontSizePx !== undefined);
  if (d.fontSizePx !== undefined) w.u32be(d.fontSizePx);
  w.byte(0x06).presence(d.fontColorArgb !== undefined);
  if (d.fontColorArgb !== undefined) w.u32be(d.fontColorArgb);
  w.byte(0x07).presence(d.fontOpacity !== undefined);
  if (d.fontOpacity !== undefined) w.u32be(d.fontOpacity);
  w.byte(0x08).presence(d.fontBold !== undefined);
  if (d.fontBold !== undefined) w.byte(d.fontBold ? 0x01 : 0x00);
  const tags = [...new Set(d.tags)].sort((a, b) => a - b);
  w.byte(0x09).u32be(tags.length);
  for (const t of tags) w.u32be(t);
  w.byte(0x0a).u32be(1);
  w.strField(d.content.text);
  w.byte(0x0b).presence(d.sendTime !== undefined);
  if (d.sendTime) w.i64be(d.sendTime.seconds).i32be(d.sendTime.nanos);
  // 0x0C gradient（与其他 optional 字段同构：总是写 tag + presence）
  w.byte(0x0c).presence(d.gradient !== undefined);
  if (d.gradient !== undefined) {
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

// ---------- OriginID v1 独立实现 ----------

function originIdV1(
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

// ---------- 测试：与 MoonBit 固定向量比对 ----------

test("Semantic Digest v1：最小弹幕跨语言一致", () => {
  const digest = semanticDigestV1Text({
    positionMs: 1000,
    placement: 0,
    tags: [],
    content: { kind: "text", text: "hi" },
  });
  expect(digest).toBe("b53616f9e9d58f57b8df62e2174ce11dbef213d38f0ea318ad63ec4682a34489");
});

test("Semantic Digest v1：全字段（中文/tags 排序/send_time）跨语言一致", () => {
  const digest = semanticDigestV1Text({
    positionMs: 123456,
    durationMs: 4000,
    author: { domain: "bili", id: "midhash-x" },
    placement: 2, // PLACEMENT_SCROLL_LTR
    fontSizePx: 25,
    fontColorArgb: 16777215,
    fontOpacity: 80,
    fontBold: true,
    tags: [2, 1], // 乱序输入，spec 要求排序去重 → [1,2]
    content: { kind: "text", text: "你好弹幕" },
    sendTime: { seconds: 1764312000n, nanos: 0 },
  });
  expect(digest).toBe("95cee39c461d7f108d6815d1c2c8c0013c9e1e4a2edba98b9ae0d8303cee549c");
});

test("Semantic Digest v1：tags 排序去重后不变", () => {
  const a = semanticDigestV1Text({
    positionMs: 1,
    placement: 0,
    tags: [4, 1, 1, 4],
    content: { kind: "text", text: "x" },
  });
  const b = semanticDigestV1Text({
    positionMs: 1,
    placement: 0,
    tags: [1, 4],
    content: { kind: "text", text: "x" },
  });
  expect(a).toBe(b);
});

test("OriginID v1：跨语言一致", () => {
  expect(
    originIdV1("bilibili", {
      mediaId: "BV1xx411c7mD",
      danmakuId: "123456789",
      authorId: "midhash-abc",
    }),
  ).toBe("6fb82b6cac5cd81a827d7166ace885912f7bbea47974c43c4d2b4548ff53e148");
});

test("OriginID v1：平台规范化一致 + 不同 domain 不冲突", () => {
  expect(originIdV1(" Bilibili ", { danmakuId: "123" })).toBe(
    originIdV1("bilibili", { danmakuId: "123" }),
  );
  expect(originIdV1("bilibili", { danmakuId: "123" })).not.toBe(
    originIdV1("youku", { danmakuId: "123" }),
  );
});


test("Semantic Digest v1：渐变色跨语言一致（0x0C 段）", () => {
  const digest = semanticDigestV1Text({
    positionMs: 1000,
    placement: 1,
    fontColorArgb: 0xffff0000,
    gradient: {
      stops: [
        { colorArgb: 0xffff0000 },
        { colorArgb: 0xff0000ff },
      ],
    },
    tags: [],
    content: { kind: "text", text: "hi" },
  });
  // 与 core/dan-any-core/src/digest/semantic_test.mbt 的 with_grad 向量一致
  expect(digest).toBe("b70b87a9d9348b5d66cf2a88c6a7ff41bb52195b6d5cd82181471d3e6d19e43f");
});
