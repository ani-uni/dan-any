// P5 Conformance Suite：读取 conformance/vectors/*.json，用 TS 独立实现复算。
// MoonBit 侧测试断言同一组固定值（digest/origin/time），两边互为交叉验证。
// 运行：cd interop && vp test vectors.test.ts
import { test, expect } from "vite-plus/test";
import { readFile } from "node:fs/promises";
import {
  semanticDigestV1,
  originIdV1,
  decimalSecondsToMs,
  type SemanticDanmaku,
} from "./lib/canonical.js";

const vectorsDir = new URL("../conformance/vectors/", import.meta.url);
const load = async (name: string) =>
  JSON.parse(await readFile(new URL(name, vectorsDir), "utf8"));

// 向量 JSON → 规范输入结构
function toSemantic(input: any): SemanticDanmaku {
  return {
    positionMs: input.position_ms,
    durationMs: input.duration_ms ?? undefined,
    author: input.author ?? undefined,
    placement: input.placement,
    fontSizePx: input.font?.size_px ?? undefined,
    fontColorArgb: input.font?.color_argb ?? undefined,
    fontOpacity: input.font?.opacity ?? undefined,
    fontBold: input.font?.bold ?? undefined,
    gradient: input.gradient
      ? {
          stops: input.gradient.stops.map((s: any) => ({
            colorArgb: s.color_argb,
            positionPermille: s.position_permille ?? undefined,
          })),
          angleDeg: input.gradient.angle_deg ?? undefined,
        }
      : undefined,
    tags: input.tags,
    content:
      input.content.kind === "text"
        ? { kind: "text", text: input.content.text }
        : {
            kind: "native",
            data: Uint8Array.from(Buffer.from(input.content.native_hex, "hex")),
          },
    sendTime: input.send_time
      ? { seconds: BigInt(input.send_time.seconds), nanos: input.send_time.nanos }
      : undefined,
  };
}

test("conformance/digest.json：Semantic Digest v1 全部向量复算一致", async () => {
  const v = await load("digest.json");
  expect(v.spec).toBe("dan_any:content:v1");
  expect(v.cases.length).toBeGreaterThanOrEqual(3);
  for (const c of v.cases) {
    expect({ name: c.name, digest: semanticDigestV1(toSemantic(c.input)) }).toEqual({
      name: c.name,
      digest: c.sha256,
    });
  }
});

test("conformance/origin_id.json：OriginID v1 全部向量复算一致", async () => {
  const v = await load("origin_id.json");
  for (const c of v.cases) {
    const id = originIdV1(c.input.platform, {
      mediaId: c.input.media_id,
      danmakuId: c.input.danmaku_id,
      authorId: c.input.author_id,
    });
    expect({ name: c.name, id }).toEqual({ name: c.name, id: c.id });
  }
});

test("conformance/time.json：十进制秒 → 毫秒全部向量一致", async () => {
  const v = await load("time.json");
  for (const c of v.cases) {
    const got = decimalSecondsToMs(c.input);
    const expected = c.ms === null ? null : BigInt(c.ms);
    expect({ input: c.input, ms: got }).toEqual({ input: c.input, ms: expected });
  }
});

test("conformance/abi.json：版本与导出面与绑定一致", async () => {
  const v = await load("abi.json");
  expect(v.abi_version).toBe(1);
  // 导出面清单与 ABI.md 保持一致（WASM 侧校验由 abi.test.ts 完成）
  expect(v.exports).toContain("dan_any_process");
  expect(v.exports).toContain("dan_any_release");
});
