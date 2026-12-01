// P2/P5 conformance：TS 侧独立实现（interop/lib/canonical.ts）与 MoonBit 固定向量交叉验证。
// 规范向量同时发布在 conformance/vectors/（vectors.test.ts 直接读取）。
// 运行: cd interop && vp test conformance.test.ts
import { test, expect } from "vite-plus/test";
import { semanticDigestV1, originIdV1 } from "./lib/canonical.js";

test("Semantic Digest v1：最小弹幕跨语言一致", () => {
  const digest = semanticDigestV1({
    positionMs: 1000,
    placement: 0,
    tags: [],
    content: { kind: "text", text: "hi" },
  });
  expect(digest).toBe("b53616f9e9d58f57b8df62e2174ce11dbef213d38f0ea318ad63ec4682a34489");
});

test("Semantic Digest v1：全字段（中文/tags 排序/send_time）跨语言一致", () => {
  const digest = semanticDigestV1({
    positionMs: 123456,
    durationMs: 4000,
    author: { domain: "bili", id: "midhash-x" },
    placement: 2,
    fontSizePx: 25,
    fontColorArgb: 16777215,
    fontOpacity: 80,
    fontBold: true,
    tags: [2, 1],
    content: { kind: "text", text: "你好弹幕" },
    sendTime: { seconds: 1764312000n, nanos: 0 },
  });
  expect(digest).toBe("95cee39c461d7f108d6815d1c2c8c0013c9e1e4a2edba98b9ae0d8303cee549c");
});

test("Semantic Digest v1：渐变色参与摘要（固定向量）", () => {
  const digest = semanticDigestV1({
    positionMs: 1000,
    placement: 1,
    fontColorArgb: 0xffff0000,
    gradient: {
      stops: [{ colorArgb: 0xffff0000 }, { colorArgb: 0xff0000ff }],
    },
    tags: [],
    content: { kind: "text", text: "hi" },
  });
  expect(digest).toBe("b70b87a9d9348b5d66cf2a88c6a7ff41bb52195b6d5cd82181471d3e6d19e43f");
});

test("Semantic Digest v1：tags 排序去重后不变", () => {
  const a = semanticDigestV1({
    positionMs: 1,
    placement: 0,
    tags: [4, 1, 1, 4],
    content: { kind: "text", text: "x" },
  });
  const b = semanticDigestV1({
    positionMs: 1,
    placement: 0,
    tags: [1, 4],
    content: { kind: "text", text: "x" },
  });
  expect(a).toBe(b);
});

test("Semantic Digest v1：native 内容分支与文本分支不同", () => {
  const text = semanticDigestV1({
    positionMs: 1,
    placement: 0,
    tags: [],
    content: { kind: "text", text: "abc" },
  });
  const native = semanticDigestV1({
    positionMs: 1,
    placement: 0,
    tags: [],
    content: { kind: "native", data: new TextEncoder().encode("abc") },
  });
  expect(text).not.toBe(native);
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
