import { defineConfig } from "vite-plus";

export default defineConfig({
  pack: {
    deps: {
      // tsdown <0.23 compatibility: resolve external dependency subpaths.
      // Remove to preserve subpath imports as written (the new default).
      // https://tsdown.dev/options/dependencies#deps-resolvedepsubpath
      resolveDepSubpath: true,
    },
    entry: [
      "src/ts/index.ts",
      "src/ts/lite.ts",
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
  test: {
    // Vitest v4 compatibility: preserve mock call history.
    // Remove after tests no longer rely on calls from setup or earlier tests.
    // https://viteplus.dev/guide/vitest-v5#remove-unneeded-compatibility-settings
    // https://vitest.dev/guide/migration/#clearmocks-is-enabled-by-default
    clearMocks: false,
    environment: "edge-runtime",
  },
});
