// Dependency isolation and bundle size guards for @dan-uni/dan-any/lite and @ani-uni/dan-any/lite.
import { test, expect } from "vite-plus/test";
import { readFile } from "node:fs/promises";
import { gzipSync } from "node:zlib";

const jsLitePath = new URL("../bindings/js/dist/lite.js", import.meta.url);
const wasmLiteJsPath = new URL("../bindings/wasm/dist/lite.js", import.meta.url);
const wasmLiteLoaderPath = new URL("../bindings/wasm/dist/lite-loader.js", import.meta.url);
const wasmLiteGcPath = new URL("../bindings/wasm/moonbit-dist/lite/dan-any-lite.gc.wasm", import.meta.url);
const wasmLiteLinearPath = new URL("../bindings/wasm/moonbit-dist/lite/dan-any-lite.wasm", import.meta.url);

test("@dan-uni/dan-any/lite：零 protobuf/full/MoonBit 轻量核心，独立水印/繁简子路径不拉全量 Lite", async () => {
  const buf = await readFile(jsLitePath);
  const code = buf.toString("utf8");
  expect(code).not.toContain("@bufbuild/protobuf");
  expect(code).not.toContain("DanmakuBundleSchema");
  expect(code).not.toContain("dan-any-full");
  expect(code).not.toContain("full-loader");
  expect(buf.byteLength, `bindings/js/dist/lite.js raw=${buf.byteLength}B`).toBeLessThanOrEqual(16 * 1024);

  const wmCode = await readFile(
    new URL("../bindings/js/dist/exports/lite/plugins/watermark/index.js", import.meta.url),
    "utf8",
  );
  expect(wmCode).not.toContain("@bufbuild/protobuf");
  expect(wmCode).not.toContain("dan-any-full");
  expect(wmCode).not.toContain("moonsqlite");

  const scCode = await readFile(
    new URL("../bindings/js/dist/exports/lite/plugins/script-convert/index.js", import.meta.url),
    "utf8",
  );
  expect(scCode).not.toContain("@bufbuild/protobuf");
  expect(scCode).not.toContain("dan-any-full");
});

test("@ani-uni/dan-any/lite：JS 包装层零 protobuf/full 依赖，双 WASM 均 ≤ 240 KB gzip", async () => {
  const liteCode = await readFile(wasmLiteJsPath, "utf8");
  const loaderCode = await readFile(wasmLiteLoaderPath, "utf8");
  for (const [label, code] of [
    ["lite.js", liteCode],
    ["lite-loader.js", loaderCode],
  ] as const) {
    expect(code, label).not.toContain("@bufbuild/protobuf");
    expect(code, label).not.toContain("DanmakuBundleSchema");
    expect(code, label).not.toContain("dan-any-full");
    expect(code, label).not.toContain("full-loader");
  }
  const gcBytes = await readFile(wasmLiteGcPath);
  const linearBytes = await readFile(wasmLiteLinearPath);
  expect([...gcBytes.subarray(0, 4)]).toEqual([0, 0x61, 0x73, 0x6d]);
  expect([...linearBytes.subarray(0, 4)]).toEqual([0, 0x61, 0x73, 0x6d]);
  const gcGz = gzipSync(gcBytes).byteLength;
  const linearGz = gzipSync(linearBytes).byteLength;
  expect(gcGz, `dan-any-lite.gc.wasm gzip=${gcGz}B`).toBeLessThanOrEqual(240 * 1024);
  expect(linearGz, `dan-any-lite.wasm gzip=${linearGz}B`).toBeLessThanOrEqual(240 * 1024);
});

test("双包 ./runtime 子路径零 Full/protobuf/MoonBit/WASM 依赖且体积 ≤ 8 KB", async () => {
  for (const rel of ["../bindings/js/dist/runtime.js", "../bindings/wasm/dist/runtime.js"]) {
    const code = await readFile(new URL(rel, import.meta.url), "utf8");
    expect(code, rel).not.toContain("@bufbuild/protobuf");
    expect(code, rel).not.toContain("dan-any-full");
    expect(code, rel).not.toContain("dan-any-lite");
    expect(code, rel).not.toContain("moonbit");
    expect(Buffer.byteLength(code, "utf8"), rel).toBeLessThanOrEqual(8 * 1024);
  }
});

test("Lite native-downgrade 子路径不加载 Full 或 MoonBit WASM", async () => {
  for (const target of ["js", "wasm"]) {
    const path = new URL(`../bindings/${target}/dist/exports/lite/plugins/native-downgrade/index.js`, import.meta.url);
    const code = await readFile(path, "utf8");
    expect(code, target).not.toContain("@bufbuild/protobuf");
    expect(code, target).not.toContain("dan-any-full");
    expect(code, target).not.toContain("full-loader");
    expect(code, target).not.toContain("lite-loader");
    expect(code, target).not.toContain("moonbit-dist");
  }
});
