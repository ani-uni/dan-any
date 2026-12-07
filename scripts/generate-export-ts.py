#!/usr/bin/env python3
"""Generate TS subpath entry files for npm packages from exports-manifest.tsv.

JS package (@dan-uni/dan-any): every subpath wraps its own MoonBit JS artifact.
WASM package (@ani-uni/dan-any): every subpath is a thin wrapper over the `full`
bundle through OP_COMPONENT_CALL, exporting the same names as the JS subpath.
Both packages export `ready` from the root and from every subpath.
"""

import json
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
MANIFEST = ROOT / "scripts" / "exports-manifest.tsv"
CATALOG = ROOT / "scripts" / "adapter-catalog.tsv"
# WASM 子路径按 npm 路径调用 full 的辅助表（与 generate-exports.py 的 NPM_KEY_PREFIX 一致）。
NPM_KEY_PREFIX = "npm:"
PROCESSING_IDS = {
    "extractDedupeKeys": "dan_any.core.processing.extract_dedupe_keys",
    "filterByKeys": "dan_any.core.processing.filter_by_keys",
}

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


def plugin_id(npm_path):
    """插件 npm 子路径 → 插件 id（plugins/<name> → dan_any.plugin.<name>）。"""
    pid = "dan_any.plugin." + npm_path[len("plugins/"):]
    if pid not in PLUGIN_METHODS:
        raise ValueError(f"{npm_path}: PLUGIN_METHODS 缺少 {pid}")
    return pid


def pkg_up(npm_path):
    """从子路径入口文件到包目录（bindings/js 或 bindings/wasm）。"""
    return "../" * (3 + len(npm_path.split("/")))


def ts_up(npm_path):
    """从 WASM 包子路径入口文件到 bindings/wasm/src/ts/。"""
    return "../" * (1 + len(npm_path.split("/")))


def lower_camel(name):
    parts = "".join(w.capitalize() for w in name.split("-"))
    return parts[:1].lower() + parts[1:]


def adapter_ts(npm_path, has_export_cap):
    """JS 包：直接包装逐包 MoonBit JS 产物。"""
    up = pkg_up(npm_path)
    export_fn = (
        '/** 导出：ImportBatch protobuf 二进制 → 目标格式字节。 */\n'
        'export function exportBytes(batch: Uint8Array | ArrayBuffer): Uint8Array {\n'
        '  const bytes = batch instanceof ArrayBuffer ? new Uint8Array(batch) : batch;\n'
        '  return mb.component_export(bytes) as Uint8Array;\n'
        '}\n\n'
    ) if has_export_cap else ""
    # 真实增量进度：transformer 包装层导出 set_progress_callback，
    # exportBytes 经此注入回调（与计算在同一 MoonBit 模块实例）。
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

export {{ ready }} from "{up}../npm-shared/src/ready.js";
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

/** 导入：原生输入 → ImportBatch protobuf 二进制（File.name 可用作 detect 提示）。seed 为确定性 ID 种子。 */
export async function importBytes(input: BinaryInput, seed: bigint = 0n): Promise<Uint8Array> {{
  const {{ bytes }} = await normalizeInput(input);
  return mb.component_import(bytes, seed as never) as Uint8Array;
}}

{export_fn}{progress_fn}/** 作为 ComponentModule 传给主入口 DanAnyClient.registerComponentModule（同步底层 ABI）。 */
export const component: ComponentModule = {{
  component_info: mb.component_info as () => Uint8Array,
  component_detect: mb.component_detect as (b: Uint8Array) => number,
  component_import: (b: Uint8Array, seed?: bigint) => mb.component_import(b, (seed ?? 0n) as never) as Uint8Array,
{component_export}{component_progress}  progress_snapshot: (mb as typeof mb & {{ progress_snapshot?: () => Uint8Array }}).progress_snapshot,
  component_export_job: (mb as typeof mb & {{ component_export_job?: (b: Uint8Array) => Uint8Array }}).component_export_job,
  component_export_step: (mb as typeof mb & {{ component_export_step?: (n: number) => Uint8Array }}).component_export_step,
  component_export_abort: (mb as typeof mb & {{ component_export_abort?: () => void }}).component_export_abort,
}};
'''


def wasm_adapter_ts(npm_path, has_export_cap):
    """WASM 包：经 full 组合包的 OP_COMPONENT_CALL 调用内置适配器，导出名与 JS 包一致。"""
    up = pkg_up(npm_path)
    key = NPM_KEY_PREFIX + npm_path
    export_fn = (
        '/** 导出：ImportBatch protobuf 二进制 → 目标格式字节。须先 await ready。 */\n'
        'export function exportBytes(batch: Uint8Array | ArrayBuffer): Uint8Array {\n'
        '  const bytes = batch instanceof ArrayBuffer ? new Uint8Array(batch) : batch;\n'
        '  return callComponentSync(`${KEY}:export`, componentFrame(KEY, bytes));\n'
        '}\n\n'
    ) if has_export_cap else ""
    progress_fn = (
        '/** 设置导出进度回调。WASM 执行中不能回调宿主，这里是空函数（保留签名以对齐 JS 包）。 */\n'
        'export function setProgressCallback(_cb: (p: { processed: number; total: number }) => void): void {}\n\n'
    ) if has_export_cap else ""
    component_export = (
        "  component_export: (b) => callComponentSync(`${KEY}:export`, componentFrame(KEY, b)),\n"
    ) if has_export_cap else ""
    return f'''// 自动生成的 WASM 适配器子路径：{npm_path}
// 薄封装：全部经 full 组合包的 OP_COMPONENT_CALL 调用内置适配器，导出名与 JS 包一致。
import type {{ ComponentModule, BinaryInput }} from "{up}../npm-shared/src/types.js";
import {{ normalizeInput }} from "{up}../npm-shared/src/io.js";
import {{
  callComponent,
  callComponentSync,
  componentFrame,
  ready,
}} from "{ts_up(npm_path)}full-loader.js";

export {{ ready }};
export {{ normalizeInput, normalizeInputSync }} from "{up}../npm-shared/src/io.js";

/** full 辅助表里这个适配器的 npm 路径 key。 */
const KEY = "{key}";

/** AdapterInfo（id|platform|carrier）。须先 await ready。 */
export function info(): string {{
  return new TextDecoder().decode(callComponentSync(`${{KEY}}:info`, new Uint8Array(0)));
}}

/** 检测：接受任一原生输入（string / JSON / Uint8Array / ArrayBuffer / BufferLike / File）。 */
export async function detect(input: BinaryInput): Promise<boolean> {{
  const {{ bytes }} = await normalizeInput(input);
  return (await callComponent(`${{KEY}}:detect`, componentFrame(KEY, bytes)))[0] === 1;
}}

/** 导入：原生输入 → ImportBatch protobuf 二进制（File.name 可用作 detect 提示）。seed 为确定性 ID 种子。 */
export async function importBytes(input: BinaryInput, seed: bigint = 0n): Promise<Uint8Array> {{
  const {{ bytes }} = await normalizeInput(input);
  return callComponent(KEY, componentFrame(KEY, bytes, seed));
}}

{export_fn}{progress_fn}/**
 * 作为 ComponentModule 传给 DanAnyClient.registerComponentModule。
 * 注册到本包的 client 是空操作（组件已内置）；注册到 JS 包的 client 时由 JS 核心编排、wasm 执行组件计算。
 * 须先 await ready。
 */
export const component: ComponentModule = {{
  component_info: () => callComponentSync(`${{KEY}}:info`, new Uint8Array(0)),
  component_detect: (b) => callComponentSync(`${{KEY}}:detect`, componentFrame(KEY, b))[0] ?? 0,
  component_import: (b, seed) => callComponentSync(KEY, componentFrame(KEY, b, seed)),
{component_export}}};
'''


def plugin_catalog_ts(npm_path):
    plugin_id_ = plugin_id(npm_path)
    catalog = PLUGIN_METHODS[plugin_id_]
    catalog_lines = "\n".join(
        f"    {method!r}: {{ config: {cfg!r}, report: {rep!r}, proto: {proto!r} }},"
        for method, (cfg, rep, proto) in catalog.items()
    )
    return plugin_id_, catalog_lines


def plugin_ts(npm_path):
    """JS 包的插件子路径：直接调用 component_call，不经过主入口 client。"""
    up = pkg_up(npm_path)
    pid, catalog_lines = plugin_catalog_ts(npm_path)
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

export {{ ready }} from "{up}../npm-shared/src/ready.js";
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

/** 该插件 id 与 method → config/report proto 消息名目录。 */
export const PLUGIN_ID = "{pid}";
export const PLUGIN_METHODS: Record<string, {{ config: string; report: string; proto: string }}> = {{
{catalog_lines}
}};

/** 作为 ComponentModule 传给主入口 DanAnyClient.registerPluginModule（client 式通道）。 */
export const component: ComponentModule = {{
  component_call: (bytes) => runPlugin(bytes),
  set_progress_callback: (cb) => pluginModule.set_progress_callback?.(cb),
  progress_snapshot: (mb as typeof mb & {{ progress_snapshot?: () => Uint8Array }}).progress_snapshot,
  component_call_job: (mb as typeof mb & {{ component_call_job?: (b: Uint8Array) => Uint8Array }}).component_call_job,
  component_call_step: (mb as typeof mb & {{ component_call_step?: (n: number) => Uint8Array }}).component_call_step,
  component_call_abort: (mb as typeof mb & {{ component_call_abort?: () => void }}).component_call_abort,
}};
'''


def wasm_plugin_ts(npm_path):
    """WASM 包的插件子路径：经 full 调用内置插件，导出名与 JS 包一致。"""
    up = pkg_up(npm_path)
    pid, catalog_lines = plugin_catalog_ts(npm_path)
    return f'''// 自动生成的 WASM 插件子路径：{npm_path}
// 薄封装：经 full 组合包的 OP_COMPONENT_CALL 调用内置插件，导出名与 JS 包一致。
import {{ create, toBinary, fromBinary, type Message, type Schema }} from "@bufbuild/protobuf";
import {{
  PluginRequestSchema,
  PluginResponseSchema,
  PluginStatus,
  type PluginResponse,
}} from "{up}../npm-shared/src/gen/dan_any/v3/plugin_pb.js";
import type {{ ComponentModule }} from "{up}../npm-shared/src/types.js";
import {{ callComponent, callComponentSync, ready }} from "{ts_up(npm_path)}full-loader.js";

export {{ ready }};
export {{ normalizeInput, normalizeInputSync }} from "{up}../npm-shared/src/io.js";
export type {{ DanAnyClient, BinaryInput }} from "{up}../npm-shared/src/types.js";
export {{ PluginStatus, type PluginResponse }} from "{up}../npm-shared/src/gen/dan_any/v3/plugin_pb.js";

/** 设置进度回调。WASM 执行中不能回调宿主，这里是空函数（保留签名以对齐 JS 包）。 */
export function setProgressCallback(_cb: (p: {{ processed: number; total: number }}) => void): void {{}}

export function available(): boolean {{ return true; }}

/** 底层函数式调用：PluginRequest protobuf 二进制 → PluginResponse protobuf 二进制。须先 await ready。 */
export function runPlugin(request: Uint8Array): Uint8Array {{
  return callComponentSync(PLUGIN_ID, request);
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

/** 该插件 id 与 method → config/report proto 消息名目录。 */
export const PLUGIN_ID = "{pid}";
export const PLUGIN_METHODS: Record<string, {{ config: string; report: string; proto: string }}> = {{
{catalog_lines}
}};

/**
 * 作为 ComponentModule 传给 DanAnyClient.registerPluginModule。
 * 注册到本包的 client 是空操作（插件已内置）；注册到 JS 包的 client 时由 JS 核心编排、wasm 执行插件计算。
 * 须先 await ready。
 */
export const component: ComponentModule = {{
  component_call: (bytes) => callComponentSync(PLUGIN_ID, bytes),
}};
'''


def core_processing_ts(npm_path):
    """JS 包的 core/processing 子路径：跨批次去重键 API。"""
    up = pkg_up(npm_path)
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

export {{ ready }} from "{up}../npm-shared/src/ready.js";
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
  // FilterByKeysInput.batch 是 message 字段：塞入 Uint8Array 会被 protobuf-es 当作空消息，
  // 导致 core 收到零条记录、结果为空批次。须先解码成真正的 ImportBatch。
  const input = toBinary(FilterByKeysInputSchema, create(FilterByKeysInputSchema, {{
    batch: fromBinary(ImportBatchSchema, bytes),
    seen,
  }}));
  return fromBinary(FilterByKeysResultSchema, mb.filter_by_keys(input) as Uint8Array) as FilterByKeysResult;
}}
'''


def wasm_core_processing_ts(npm_path):
    """WASM 包的 core/processing 子路径：经 full 辅助表里的 processing 工具。"""
    up = pkg_up(npm_path)
    extract_id = PROCESSING_IDS["extractDedupeKeys"]
    filter_id = PROCESSING_IDS["filterByKeys"]
    return f'''// 自动生成的 WASM 包 core/processing 子路径：跨批次去重键 API（经 full 组合包的内置 processing 工具）。
import {{ create, toBinary, fromBinary }} from "@bufbuild/protobuf";
import {{
  ImportBatchSchema,
  DedupeKeysSchema,
  FilterByKeysInputSchema,
  FilterByKeysResultSchema,
  type ImportBatch,
  type DedupeKeys,
  type FilterByKeysResult,
}} from "{up}../npm-shared/src/gen/dan_any/v3/bundle_pb.js";
import {{ callComponentSync, ready }} from "{ts_up(npm_path)}full-loader.js";

export {{ ready }};
export {{ normalizeInput, normalizeInputSync }} from "{up}../npm-shared/src/io.js";
export type {{ DanAnyClient, BinaryInput }} from "{up}../npm-shared/src/types.js";

export function available(): boolean {{ return true; }}

/** 提取批次去重键（严格键 + 内容键），供宿主持久化到唯一索引。须先 await ready。 */
export function extractDedupeKeys(batch: ImportBatch | Uint8Array): DedupeKeys {{
  const bytes = batch instanceof Uint8Array ? batch : toBinary(ImportBatchSchema, batch);
  return fromBinary(
    DedupeKeysSchema,
    callComponentSync("{extract_id}", bytes),
  ) as DedupeKeys;
}}

/** 按已持久化键过滤批次：返回保留的 batch、新增键与报告。须先 await ready。 */
export function filterByKeys(
  batch: ImportBatch | Uint8Array,
  seen: DedupeKeys,
): FilterByKeysResult {{
  const bytes = batch instanceof Uint8Array ? batch : toBinary(ImportBatchSchema, batch);
  // FilterByKeysInput.batch 是 message 字段：塞入 Uint8Array 会被 protobuf-es 当作空消息，
  // 导致 core 收到零条记录、结果为空批次。须先解码成真正的 ImportBatch。
  const input = toBinary(FilterByKeysInputSchema, create(FilterByKeysInputSchema, {{
    batch: fromBinary(ImportBatchSchema, bytes),
    seen,
  }}));
  return fromBinary(
    FilterByKeysResultSchema,
    callComponentSync("{filter_id}", input),
  ) as FilterByKeysResult;
}}
'''


def available_only_ts(npm_path, wasm):
    """只有 available() 标记的子路径（core/*、adapters/all）。"""
    up = pkg_up(npm_path)
    if wasm:
        return f'''// 自动生成的 WASM 包子路径：{npm_path}
// 该能力在 full 组合包里，经主入口 createClient() 使用；此子路径标记该包在发行版本中可用。
import {{ ready }} from "{ts_up(npm_path)}full-loader.js";

export {{ ready }};
export {{ normalizeInput, normalizeInputSync }} from "{up}../npm-shared/src/io.js";
export type {{ DanAnyClient, BinaryInput }} from "{up}../npm-shared/src/types.js";
export function available(): boolean {{ return true; }}
'''
    return f'''// 自动生成的子路径：{npm_path}
// 通过主入口 DanAnyClient 使用；此子路径标记该包在发行版本中可用。
import * as mb from "{up}moonbit-dist/exports/{npm_path}/api.js";
export function available(): boolean {{ return (mb.available?.() as number ?? 0) !== 0; }}
export {{ ready }} from "{up}../npm-shared/src/ready.js";
export {{ normalizeInput, normalizeInputSync }} from "{up}../npm-shared/src/io.js";
export type {{ DanAnyClient, BinaryInput }} from "{up}../npm-shared/src/types.js";
'''


def parse_catalog():
    """adapter-catalog.tsv → 行 dict；校验列数与 TSV 存在。"""
    if not CATALOG.exists():
        raise ValueError(f"缺少 {CATALOG}")
    rows = []
    for line in CATALOG.read_text(encoding="utf-8").splitlines():
        if not line or line.startswith("#"):
            continue
        parts = line.split("\t")
        if len(parts) != 6:
            raise ValueError(f"adapter-catalog.tsv 列数错误（应为 6）：{line}")
        npm_path, adapter_id, display_name, extensions, mimes, can_export = parts
        rows.append({
            "npm_path": npm_path.strip(),
            "adapter_id": adapter_id.strip(),
            "display_name": display_name.strip(),
            "extensions": extensions.split(),
            "mimes": mimes.split(),
            "can_export": can_export.strip() == "true",
        })
    return rows


def catalog_ts(rows, wasm):
    """adapters/catalog：结构化 adapter 展示元数据，宿主无需维护手写表。"""
    up = pkg_up("adapters/catalog")
    ready_import = (
        f'import {{ ready }} from "{ts_up("adapters/catalog")}full-loader.js";'
        if wasm
        else f'import {{ ready }} from "{up}../npm-shared/src/ready.js";'
    )
    entries = "\n".join(
        "  " + json.dumps({
            "npmPath": r["npm_path"],
            "adapterId": r["adapter_id"],
            "displayName": r["display_name"],
            "extensions": r["extensions"],
            "mimes": r["mimes"],
            "canExport": r["can_export"],
        }, ensure_ascii=False) + "," for r in rows
    )
    pkg = "WASM" if wasm else "JS"
    return f'''// 自动生成的 adapters/catalog 子路径（{pkg} 包）：adapter 展示元数据。
// 来源：scripts/adapter-catalog.tsv（人工维护）；canExport 需与 wrapper 能力一致。
{ready_import}

export {{ ready }};

export interface AdapterCatalogEntry {{
  /** npm 子路径（不含前导 ./），如 "adapters/bili/xml"。 */
  npmPath: string;
  /** 适配器 id，如 "dan_any.adapter.bili-xml"。 */
  adapterId: string;
  displayName: string;
  extensions: string[];
  mimes: string[];
  canExport: boolean;
}}

/** 全部 adapter 的展示元数据（与 exports-manifest 中的格式包一一对应）。 */
export const adapterCatalog: AdapterCatalogEntry[] = [
{entries}
];
'''


def plugins_all_ts(plugins, wasm):
    """plugins/all：一次取到全部内置插件的 ComponentModule。"""
    up = pkg_up("plugins/all")
    ready_import = (
        f'import {{ ready }} from "{ts_up("plugins/all")}full-loader.js";'
        if wasm
        else f'import {{ ready }} from "{up}../npm-shared/src/ready.js";'
    )
    imports = "\n".join(
        f'import {{ component as {lower_camel(p.rsplit("/", 1)[1])} }} from "../{p.rsplit("/", 1)[1]}/index.js";'
        for p in plugins
    )
    entries = "\n".join(
        f'  "{plugin_id(p)}": {lower_camel(p.rsplit("/", 1)[1])},' for p in plugins
    )
    pkg = "WASM" if wasm else "JS"
    return f'''// 自动生成的 plugins/all 子路径（{pkg} 包）：一次取到全部内置插件的 ComponentModule。
// 用法：for (const [id, component] of Object.entries(allPluginComponents)) client.registerPluginModule(id, component);
import type {{ ComponentModule }} from "{up}../npm-shared/src/types.js";
{ready_import}
{imports}

export {{ ready }};

/** 全部内置插件的 ComponentModule，键是插件 id。 */
export const allPluginComponents: Record<string, ComponentModule> = {{
{entries}
}};
'''


def write(pkg, npm_path, content):
    d = ROOT / "bindings" / pkg / "src" / "ts" / "exports" / npm_path
    d.mkdir(parents=True, exist_ok=True)
    (d / "index.ts").write_text(content, encoding="utf-8")


def main():
    rows = parse_manifest()
    plugins = [p for p in rows if has_plugin_call(p)]
    for npm_path in rows:
        if npm_path == "core/processing":
            js, wasm = core_processing_ts(npm_path), wasm_core_processing_ts(npm_path)
        elif has_plugin_call(npm_path):
            js, wasm = plugin_ts(npm_path), wasm_plugin_ts(npm_path)
        elif has_component(npm_path):
            cap = has_export(npm_path)
            js, wasm = adapter_ts(npm_path, cap), wasm_adapter_ts(npm_path, cap)
        else:
            js, wasm = available_only_ts(npm_path, False), available_only_ts(npm_path, True)
        write("js", npm_path, js)
        write("wasm", npm_path, wasm)
    write("js", "plugins/all", plugins_all_ts(plugins, False))
    write("wasm", "plugins/all", plugins_all_ts(plugins, True))
    catalog = parse_catalog()
    write("js", "adapters/catalog", catalog_ts(catalog, False))
    write("wasm", "adapters/catalog", catalog_ts(catalog, True))
    print(f"generated TS subpath entries for {len(rows)} paths + plugins/all + adapters/catalog")


if __name__ == "__main__":
    main()
