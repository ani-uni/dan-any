// adapters/catalog：生成表自洽，id 与 manifest 格式包一一对应。
import { test, expect } from "vite-plus/test";

const jsCat = await import("../bindings/js/dist/exports/adapters/catalog/index.js");
const wasmCat = await import("../bindings/wasm/dist/exports/adapters/catalog/index.js");

test("adapters/catalog：JS/WASM 一致且含全部 33 个 adapter", async () => {
  expect(wasmCat.adapterCatalog).toEqual(jsCat.adapterCatalog);
  const rows = jsCat.adapterCatalog;
  expect(rows.length).toBe(33);
  expect(new Set(rows.map((r: any) => r.adapterId)).size).toBe(33);
  expect(new Set(rows.map((r: any) => r.npmPath)).size).toBe(33);
  for (const r of rows) {
    expect(r.adapterId.startsWith("dan_any.adapter.")).toBe(true);
    expect(r.npmPath.startsWith("adapters/")).toBe(true);
    expect(typeof r.displayName).toBe("string");
    expect(Array.isArray(r.extensions)).toBe(true);
    expect(Array.isArray(r.mimes)).toBe(true);
    expect(typeof r.canExport).toBe("boolean");
  }
  expect(jsCat.ready instanceof Promise).toBe(true);
});
