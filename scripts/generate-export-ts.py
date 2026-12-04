#!/usr/bin/env python3
"""Generate TS subpath entry files for npm packages from exports-manifest.tsv.

Each adapter subpath gets a TS wrapper exposing component_info/detect/import/export
with native TS IO (string / Uint8Array / ArrayBuffer / Buffer / JSON / File; File.name
is forwarded as a detect hint via dan-any's main API where relevant).
Core/plugin subpaths get an `available()` marker plus the shared client re-exports.
"""

from pathlib import Path
import re

ROOT = Path(__file__).resolve().parent.parent
MANIFEST = ROOT / "scripts" / "exports-manifest.tsv"

# plugin_id → method → (config proto message, report proto message, proto file)
# 供生成的子路径导出 PLUGIN_METHODS 目录，宿主无需读 MoonBit 源码即可知道如何编码。
PLUGIN_METHODS = {
    "dan_any.plugin.curation": {"curate": ("CurationInput", "CurationReport", "curation")},
    "dan_any.plugin.ad-offset": {"apply": ("AdOffsetConfig", "AdOffsetReport", "ad_offset")},
    "dan_any.plugin.detaolu": {
        "run": ("DetaoluConfig", "DetaoluReport", "detaolu"),
        "strict_deduplicate": ("DetaoluConfig", "DetaoluReport", "detaolu"),
        # dedupe/merge/similar 只产出 batch，不产出 report（见 plugins/detaolu run_plugin）。
        # report 为空字符串表示该方法无 report，调用方应用 pluginCall 取 response.batch。
        "dedupe": ("DetaoluConfig", "", "detaolu"),
        "merge": ("DetaoluConfig", "", "detaolu"),
        "similar": ("DetaoluConfig", "", "detaolu"),
    },
    "dan_any.plugin.weight-formula": {"apply": ("WeightFormulaConfig", "WeightFormulaReport", "weight_formula")},
    "dan_any.plugin.analytics": {
        "heatmap": ("HeatmapConfig", "HeatmapReport", "analytics"),
        "content_stats": ("ContentStatsConfig", "ContentStatsReport", "analytics"),
        "field_stats": ("FieldStatsConfig", "FieldStatsReport", "analytics"),
        "find_peak": ("HeatmapConfig", "HeatmapPoint", "analytics"),
        "daily_heatmap": ("DailyHeatmapConfig", "DailyHeatmapReport", "analytics"),
    },
    "dan_any.plugin.federation-dedupe": {"dedupe": ("FederationDedupeConfig", "FederationDedupeReport", "federation_dedupe")},
}

PLUGIN_ID_BY_PATH = {
    "plugins/curation": "dan_any.plugin.curation",
    "plugins/ad-offset": "dan_any.plugin.ad-offset",
    "plugins/detaolu": "dan_any.plugin.detaolu",
    "plugins/weight-formula": "dan_any.plugin.weight-formula",
    "plugins/analytics": "dan_any.plugin.analytics",
    "plugins/federation-dedupe": "dan_any.plugin.federation-dedupe",
}


def parse_manifest():
    rows = []
    for line in MANIFEST.read_text(encoding="utf-8").splitlines():
        line = line.strip()
        if not line or line.startswith("#"):
            continue
        npm_path, _ = line.split("\t")
        rows.append(npm_path.strip())
    return rows


def wrapper_has(npm_path, name):
    mbt = ROOT / "bindings" / "exports" / npm_path / "src" / "api" / "api.mbt"
    return mbt.exists() and f'#export_name("{name}")' in mbt.read_text(encoding="utf-8")


def has_component(npm_path):
    return wrapper_has(npm_path, "component_detect") or wrapper_has(npm_path, "component_call")


def has_plugin_call(npm_path):
    return wrapper_has(npm_path, "component_call")


def has_export(npm_path):
    return wrapper_has(npm_path, "component_export")


def adapter_ts(npm_path, up, has_export_cap):
    export_fn = (
        '/** 导出：ImportBatch protobuf 二进制 → 目标格式字节。 */\n'
        'export function exportBatch(batch: Uint8Array | ArrayBuffer): Uint8Array {\n'
        '  const bytes = batch instanceof ArrayBuffer ? new Uint8Array(batch) : batch;\n'
        '  return mb.component_export(bytes) as Uint8Array;\n'
        '}\n\n'
    ) if has_export_cap else ""
    # 真实增量进度：transformer 包装层导出 set_progress_callback，
    # exportBatch 经此注入回调（与计算在同一 MoonBit 模块实例）。
    progress_fn = (
        '/** 设置导出进度回调（计算过程中同步调用）。 */\n'
        'export function setProgressCallback(cb: (p: { processed: number; total: number }) => void): void {\n'
        '  (mb as typeof mb & { set_progress_callback?: (cb: (processed: number, total: number) => void) => void })'
        '.set_progress_callback?.((processed, total) => cb({ processed, total }));\n'
        '}\n\n'
    ) if has_export_cap else ""
    component_export = "  component_export: mb.component_export as (b: Uint8Array) => Uint8Array,\n" if has_export_cap else ""
    component_progress = (
        "  set_progress_callback: mb.set_progress_callback as "
        "(cb: (processed: number, total: number) => void) => void,\n"
    ) if has_export_cap else ""
    return f'''// 自动生成的适配器子路径：{npm_path}
import * as mb from "{up}moonbit-dist/exports/{npm_path}/api.js";
import type {{ ComponentModule, BinaryInput }} from "{up}../npm-shared/src/types.js";
import {{ normalizeInput }} from "{up}../npm-shared/src/io.js";

export {{ normalizeInput, normalizeInputSync }} from "{up}../npm-shared/src/io.js";

/** AdapterInfo（id|platform|carrier）。 */
export function info(): string {{
  return new TextDecoder().decode(mb.component_info() as Uint8Array);
}}

/** 检测：接受任一原生输入（string / JSON / Uint8Array / ArrayBuffer / BufferLike / File）。 */
export async function detect(input: BinaryInput): Promise<boolean> {{
  const {{ bytes }} = await normalizeInput(input);
  return (mb.component_detect(bytes) as number) !== 0;
}}

/** 导入：原生输入 → ImportBatch protobuf 二进制（File.name 可用作 detect 提示）。 */
export async function importBatch(input: BinaryInput): Promise<Uint8Array> {{
  const {{ bytes }} = await normalizeInput(input);
  return mb.component_import(bytes) as Uint8Array;
}}

{export_fn}{progress_fn}/** 作为 ComponentModule 传给主入口 DanAnyClient.registerComponentModule（同步底层 ABI）。 */
export const component: ComponentModule = {{
  component_info: mb.component_info as () => Uint8Array,
  component_detect: mb.component_detect as (b: Uint8Array) => number,
  component_import: mb.component_import as (b: Uint8Array) => Uint8Array,
{component_export}{component_progress}}};
'''

def plugin_ts(npm_path, up):
    """函数式插件子路径：直接调用 component_call，不经过主入口 client。"""
    plugin_id = PLUGIN_ID_BY_PATH.get(npm_path, "")
    catalog = PLUGIN_METHODS.get(plugin_id, {})
    catalog_lines = "\n".join(
        f"    {method!r}: {{ config: {cfg!r}, report: {rep!r}, proto: {proto!r} }},"
        for method, (cfg, rep, proto) in catalog.items()
    )
    return f'''// 自动生成的插件子路径：{npm_path}
// 函数式通道：直接调用 MoonBit 导出的 component_call（PluginRequest bytes → PluginResponse bytes）。
import {{ create, toBinary, fromBinary, type Message, type Schema }} from "@bufbuild/protobuf";
import * as mb from "{up}moonbit-dist/exports/{npm_path}/api.js";
import {{
  PluginRequestSchema,
  PluginResponseSchema,
  PluginStatus,
  type PluginResponse,
}} from "{up}../npm-shared/src/gen/dan_any/v3/plugin_pb.js";
import type {{ ComponentModule }} from "{up}../npm-shared/src/types.js";

export {{ normalizeInput, normalizeInputSync }} from "{up}../npm-shared/src/io.js";
export type {{ DanAnyClient, BinaryInput }} from "{up}../npm-shared/src/types.js";
export {{ PluginStatus, type PluginResponse }} from "{up}../npm-shared/src/gen/dan_any/v3/plugin_pb.js";

const pluginModule = mb as typeof mb & {{
  component_call?: (bytes: Uint8Array) => Uint8Array;
  set_progress_callback?: (cb: (processed: number, total: number) => void) => void;
}};

/** 设置真实增量进度回调（计算过程中同步调用）。 */
export function setProgressCallback(cb: (p: {{ processed: number; total: number }}) => void): void {{
  pluginModule.set_progress_callback?.((processed, total) => cb({{ processed, total }}));
}}

export function available(): boolean {{ return (mb.available?.() as number ?? 0) !== 0; }}

/** 底层函数式调用：PluginRequest protobuf 二进制 → PluginResponse protobuf 二进制。 */
export function runPlugin(request: Uint8Array): Uint8Array {{
  if (!pluginModule.component_call) {{
    throw new Error("dan-any: 插件模块 {npm_path} 未导出 component_call（请先构建 MoonBit 产物）");
  }}
  return pluginModule.component_call(request);
}}

/** 高层函数式调用：构造 PluginRequest → 调用插件 → 解出 PluginResponse（status 非 OK 抛错）。 */
export function pluginCall(
  pluginId: string,
  method: string,
  configBytes: Uint8Array,
  batchBytes: Uint8Array,
  createdAtMs?: bigint,
): PluginResponse {{
  const request = toBinary(
    PluginRequestSchema,
    create(PluginRequestSchema, {{
      pluginId,
      method,
      config: configBytes,
      batch: batchBytes,
      createdAtMs: createdAtMs ?? 0n,
    }}),
  );
  const response = fromBinary(PluginResponseSchema, runPlugin(request)) as PluginResponse;
  if (response.status !== PluginStatus.OK) {{
    throw new Error(`dan-any 插件 ${{pluginId}}.${{method}} 错误 ${{response.status}}: ${{response.error || "unknown"}}`);
  }}
  return response;
}}

/** 强类型调用：传入 config/report 的 protobuf schema 与普通对象，返回解码后的 report。 */
export function callPlugin<C extends Message, R extends Message>(
  pluginId: string,
  method: string,
  configSchema: Schema<C>,
  config: Partial<C>,
  batch: Uint8Array,
  reportSchema: Schema<R>,
  createdAtMs?: bigint,
): R {{
  const response = pluginCall(
    pluginId,
    method,
    toBinary(configSchema, create(configSchema, config)),
    batch,
    createdAtMs,
  );
  // 该 method 不产出 report 时（如 detaolu 的 dedupe/merge/similar）显式报错，
  // 避免 fromBinary 把空字节解成全零 report 造成"处理成功"的假象；
  // 这类方法应使用 pluginCall 读取 response.batch。
  if (response.report.length === 0) {{
    throw new Error(
      `dan-any 插件 ${{pluginId}}.${{method}} 未产出 report；请改用 pluginCall 读取 response.batch`,
    );
  }}
  return fromBinary(reportSchema, response.report) as R;
}}

/** 该插件 method → config/report proto 消息名目录。 */
export const PLUGIN_ID = "{plugin_id}";
export const PLUGIN_METHODS: Record<string, {{ config: string; report: string; proto: string }}> = {{
{catalog_lines}
}};

/** 作为 ComponentModule 传给主入口 DanAnyClient.registerPluginModule（client 式通道）。 */
export const component: ComponentModule = {{
  component_call: (bytes) => runPlugin(bytes),
  set_progress_callback: (cb) => pluginModule.set_progress_callback?.(cb),
}};
'''


def core_processing_ts(up):
    return f'''// 自动生成的 core/processing 子路径：跨批次去重键 API。
import {{ create, toBinary, fromBinary }} from "@bufbuild/protobuf";
import * as mb from "{up}moonbit-dist/exports/core/processing/api.js";
import {{
  ImportBatchSchema,
  DedupeKeysSchema,
  FilterByKeysInputSchema,
  FilterByKeysResultSchema,
  type ImportBatch,
  type DedupeKeys,
  type FilterByKeysResult,
}} from "{up}../npm-shared/src/gen/dan_any/v3/bundle_pb.js";

export {{ normalizeInput, normalizeInputSync }} from "{up}../npm-shared/src/io.js";
export type {{ DanAnyClient, BinaryInput }} from "{up}../npm-shared/src/types.js";

export function available(): boolean {{ return (mb.available?.() as number ?? 0) !== 0; }}

/** 提取批次去重键（严格键 + 内容键），供宿主持久化到唯一索引。 */
export function extractDedupeKeys(batch: ImportBatch | Uint8Array): DedupeKeys {{
  const bytes = batch instanceof Uint8Array ? batch : toBinary(ImportBatchSchema, batch);
  return fromBinary(DedupeKeysSchema, mb.extract_dedupe_keys(bytes) as Uint8Array) as DedupeKeys;
}}

/** 按已持久化键过滤批次：返回保留的 batch、新增键与报告。 */
export function filterByKeys(
  batch: ImportBatch | Uint8Array,
  seen: DedupeKeys,
): FilterByKeysResult {{
  const bytes = batch instanceof Uint8Array ? batch : toBinary(ImportBatchSchema, batch);
  const input = toBinary(FilterByKeysInputSchema, create(FilterByKeysInputSchema, {{ batch: bytes, seen }}));
  return fromBinary(FilterByKeysResultSchema, mb.filter_by_keys(input) as Uint8Array) as FilterByKeysResult;
}}
'''


def main():
    for npm_path in parse_manifest():
        depth = 3 + len(npm_path.split("/"))
        up = "../" * depth
        if npm_path == "core/processing":
            content = core_processing_ts(up)
        elif has_plugin_call(npm_path):
            content = plugin_ts(npm_path, up)
        elif has_component(npm_path):
            content = adapter_ts(npm_path, up, has_export(npm_path))
        else:
            content = f'''// 自动生成的子路径：{npm_path}
// 通过主入口 DanAnyClient 使用；此子路径标记该包在发行版本中可用。
import * as mb from "{up}moonbit-dist/exports/{npm_path}/api.js";
export function available(): boolean {{ return (mb.available?.() as number ?? 0) !== 0; }}
export {{ normalizeInput, normalizeInputSync }} from "{up}../npm-shared/src/io.js";
export type {{ DanAnyClient, BinaryInput }} from "{up}../npm-shared/src/types.js";
'''
        # JS 包：直接包装 MoonBit JS 产物。
        d = ROOT / "bindings" / "js" / "src" / "ts" / "exports" / npm_path
        d.mkdir(parents=True, exist_ok=True)
        (d / "index.ts").write_text(content, encoding="utf-8")
        # WASM 包：子路径复用同一 MoonBit JS 核心实现（API 与 JS 版等效）；
        # wasm 子路径产物随包发布供宿主高级用法直接使用。
        d = ROOT / "bindings" / "wasm" / "src" / "ts" / "exports" / npm_path
        d.mkdir(parents=True, exist_ok=True)
        # 从 wasm 包内到 js 包的 dist/exports 路径
        wasm_up = "../" * (3 + len(npm_path.split("/")))
        js_import = wasm_up + "../js/dist/exports/" + npm_path + "/index.js"
        (d / "index.ts").write_text(
            f"// 自动生成的 WASM 包子路径：{npm_path}（复用 MoonBit JS 核心，API 与 JS 版等效）\n"
            f'export * from "{js_import}";\n',
            encoding="utf-8",
        )
    print("generated TS subpath entries")


if __name__ == "__main__":
    main()
