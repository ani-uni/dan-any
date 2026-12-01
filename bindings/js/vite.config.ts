import { defineConfig } from "vite-plus";

export default defineConfig({
  pack: {
    entry: ["src/ts/index.ts", "src/ts/exports/**/index.ts"],
    platform: "neutral",
    dts: true,
    // exports map is hand-written in package.json
    minify: true,
    attw: { profile: "esm-only" },
  },
  lint: {
    options: { typeAware: true, typeCheck: true },
    ignorePatterns: ["moonbit-dist/**", "dist/**", "node_modules/**"],
  },
  fmt: { ignorePatterns: ["moonbit-dist/**", "dist/**", "node_modules/**"] },
  test: { environment: "edge-runtime" },
});
