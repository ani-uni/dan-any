import { defineConfig } from "vite-plus";

export default defineConfig({
  pack: {
    entry: [
      "src/ts/index.ts",
      "src/ts/full-loader.ts",
      "src/ts/lite.ts",
      "src/ts/lite-loader.ts",
      "src/ts/runtime.ts",
      "src/ts/exports/**/index.ts",
      "src/ts/gen/**/*.ts",
    ],
    platform: "neutral",
    dts: true,
    sourcemap: false,
    minify: true,
    attw: { profile: "esm-only" },
  },
  lint: {
    options: { typeAware: true, typeCheck: true },
    ignorePatterns: [
      "moonbit-dist/**",
      "dist/**",
      "node_modules/**",
      "src/ts/gen/**",
      "src/ts/lite-modules.ts",
    ],
  },
  fmt: {
    ignorePatterns: [
      "moonbit-dist/**",
      "dist/**",
      "node_modules/**",
      "src/ts/gen/**",
      "src/ts/lite-modules.ts",
    ],
  },
  test: { environment: "edge-runtime" },
});
