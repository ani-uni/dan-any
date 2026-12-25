// adapters/catalog：生成表自洽，id 与 manifest 格式包一一对应，且声明完整导入/导出配置能力。
import { test, expect } from "vite-plus/test";

const jsCat = await import("../bindings/js/dist/exports/adapters/catalog/index.js");
const wasmCat = await import("../bindings/wasm/dist/exports/adapters/catalog/index.js");

test("adapters/catalog：JS/WASM 一致且含全部 38 个 adapter 及配置能力", async () => {
  expect(wasmCat.adapterCatalog).toEqual(jsCat.adapterCatalog);
  const rows = jsCat.adapterCatalog;
  expect(rows.length).toBe(38);
  expect(new Set(rows.map((r: any) => r.adapterId)).size).toBe(38);
  expect(new Set(rows.map((r: any) => r.npmPath)).size).toBe(38);
  for (const r of rows) {
    expect(r.adapterId.startsWith("dan_any.adapter.")).toBe(true);
    expect(r.npmPath.startsWith("adapters/")).toBe(true);
    expect(typeof r.displayName).toBe("string");
    expect(Array.isArray(r.extensions)).toBe(true);
    expect(Array.isArray(r.mimes)).toBe(true);
    expect(typeof r.canExport).toBe("boolean");
    expect(typeof r.importOptions.schema).toBe("string");
    expect(Array.isArray(r.importOptions.fields)).toBe(true);
    expect(typeof r.exportOptions.schema).toBe("string");
    expect(Array.isArray(r.exportOptions.fields)).toBe(true);
    if (!r.canExport) {
      expect(r.exportOptions.fields).toEqual([]);
      expect(r.exportOptions.schema).toBe("");
    }
  }
  expect(jsCat.ready instanceof Promise).toBe(true);

  const byId = new Map(rows.map((r: any) => [r.adapterId, r]));

  const ddplay: any = byId.get("dan_any.adapter.ddplay-json");
  expect(ddplay.importOptions).toEqual({
    schema: "dan_any.v3.AdapterImportOptions",
    fields: ["media_id"],
    aliases: { media_id: ["episode_id", "epid"] },
  });
  expect(ddplay.exportOptions).toEqual({
    schema: "dan_any.v3.AdapterExportOptions",
    fields: ["embed_mode", "ddplay_emit_color_v2"],
    aliases: { embed_mode: ["embed"] },
  });

  const sqlite: any = byId.get("dan_any.adapter.animeko-sqlite");
  expect(sqlite.importOptions).toEqual({
    schema: "dan_any.v3.AdapterImportOptions",
    fields: ["wal", "row_offset", "row_limit"],
  });
  expect(sqlite.exportOptions).toEqual({ schema: "", fields: [] });

  const biliXml: any = byId.get("dan_any.adapter.bili-xml");
  expect(biliXml.importOptions).toEqual({ schema: "", fields: [] });
  expect(biliXml.exportOptions).toEqual({
    schema: "dan_any.v3.AdapterExportOptions",
    fields: ["embed_mode", "skip_command", "bili_xml_legacy_p8"],
    aliases: { embed_mode: ["embed"] },
  });

  const bstar: any = byId.get("dan_any.adapter.bili-pb-bstar");
  expect(bstar.importOptions.fields).toEqual(["media_id"]);
  expect(bstar.exportOptions.fields).toEqual(["embed_mode", "skip_command"]);

  const v3Bundle: any = byId.get("dan_any.adapter.danuni-v3-bundle");
  expect(v3Bundle.importOptions).toEqual({
    schema: "dan_any.v3.AdapterImportOptions",
    fields: ["validate", "instance_id"],
  });
  expect(v3Bundle.exportOptions).toEqual({
    schema: "dan_any.v3.AdapterExportOptions",
    fields: ["title"],
  });

  const ass: any = byId.get("dan_any.adapter.generic-ass");
  expect(ass.importOptions).toEqual({ schema: "", fields: [] });
  expect(ass.exportOptions.schema).toBe("dan_any.v3.AssOptions");
  expect(ass.exportOptions.fields).toContain("play_res_x");
  expect(ass.exportOptions.fields).toContain("font_size_mode");
  expect(ass.exportOptions.fields).toContain("override_opacity");
  expect(ass.exportOptions.fields).toContain("scroll_area");
  expect(ass.exportOptions.fields).toContain("top_area");
  expect(ass.exportOptions.fields).toContain("bottom_ignore_reserve");
  expect(ass.exportOptions.fields).toContain("reference_height");
  expect(ass.exportOptions.fields.length).toBe(24);

  const delimited: any = byId.get("dan_any.adapter.generic-delimited");
  expect(delimited.canExport).toBe(true);
  expect(delimited.importOptions).toEqual({
    schema: "dan_any.v3.AdapterImportOptions",
    fields: ["media_id"],
  });
  expect(delimited.exportOptions).toEqual({ schema: "", fields: [] });

  for (const id of [
    "dan_any.adapter.lanerc-json",
    "dan_any.adapter.5dm-json",
    "dan_any.adapter.jcy-json",
    "dan_any.adapter.dongmanguo-json",
  ]) {
    const entry: any = byId.get(id);
    expect(entry.canExport).toBe(true);
    expect(entry.importOptions).toEqual({
      schema: "dan_any.v3.AdapterImportOptions",
      fields: ["media_id"],
    });
    expect(entry.exportOptions).toEqual({
      schema: "dan_any.v3.AdapterExportOptions",
      fields: ["embed_mode"],
      aliases: { embed_mode: ["embed"] },
    });
  }
});
