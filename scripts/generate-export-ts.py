#!/usr/bin/env python3
"""Generate TS subpath entries for npm packages from scripts/packages-manifest.json.

JS package (@dan-uni/dan-any): every subpath wraps its own MoonBit JS artifact.
WASM package (@ani-uni/dan-any): every subpath is a thin wrapper over the `full`
bundle through a ComponentCall abi.Request, exporting the same names as JS.
Also synchronizes the `exports` map of both package.json files from the manifest.

Plugin method specs come from `moon run cli/src/main -- plugin --list`, the
compiled plugin_manifest() ground truth (no hand-written dictionary).
"""

import json
import subprocess
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
MANIFEST = ROOT / "scripts" / "packages-manifest.json"
NPM_KEY_PREFIX = "npm:"
PROCESSING_IDS = {
    "extractDedupeKeys": "dan_any.core.processing.extract_dedupe_keys",
    "filterByKeys": "dan_any.core.processing.filter_by_keys",
}
DIGEST_IDS = {
    "semanticDigest": "dan_any.core.digest.semantic_digest",
    "fillBundleDigests": "dan_any.core.digest.fill_bundle_digests",
}

# plugin_id → { method → spec }，由 cli 编译产物提供。
PLUGIN_METHODS = {}


def load_manifest():
    data = json.loads(MANIFEST.read_text(encoding="utf-8"))
    core = [e["npmPath"] for e in data["core"]]
    plugins = [e["npmPath"] for e in data["plugins"]]
    adapters = [e["npmPath"] for e in data["adapters"]]
    all_entry = data["adaptersAll"]["npmPath"]
    return data, core, plugins, adapters, all_entry


def load_plugin_methods():
    out = subprocess.check_output(
        ["moon", "run", "cli/src/main", "--", "plugin", "--list"],
        cwd=ROOT,
        text=True,
    )
    result = {}
    for item in json.loads(out):
        result[item["plugin_id"]] = {m["name"]: m for m in item["methods"]}
    return result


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
    return "dan_any.plugin." + npm_path[len("plugins/"):]


def pkg_up(npm_path):
    """从子路径入口文件到包目录（bindings/js 或 bindings/wasm）。"""
    return "../" * (3 + len(npm_path.split("/")))


def ts_up(npm_path):
    """从 WASM 包子路径入口文件到 bindings/wasm/src/ts/。"""
    return "../" * (1 + len(npm_path.split("/")))


def lower_camel(name):
    parts = "".join(w.capitalize() for w in name.split("-"))
    return parts[:1].lower() + parts[1:]


def type_short(type_name):
    """dan_any.v3.HeatmapConfig → HeatmapConfig；空字符串保持空。"""
    return type_name.rsplit(".", 1)[-1] if type_name else ""


def plugin_catalog_ts(npm_path):
    pid = plugin_id(npm_path)
    catalog = PLUGIN_METHODS[pid]
    lines = []
    for method, spec in catalog.items():
        lines.append(
            "    " + json.dumps(method) + ": { "
            + "input: " + json.dumps(type_short(spec["input_type"])) + ", "
            + "config: " + json.dumps(type_short(spec["config_type"])) + ", "
            + "report: " + json.dumps(type_short(spec["report_type"])) + ", "
            + "returnsBundle: " + json.dumps(spec["returns_bundle"]) + ", "
            + "resumable: " + json.dumps(spec["resumable"]) + ", "
            + "},"
        )
    return pid, "\n".join(lines)


def adapter_ts(npm_path, has_export_cap):
    """JS 包：直接包装逐包 MoonBit JS 产物。"""
    up = pkg_up(npm_path)
    is_ass = npm_path == "adapters/generic/ass"
    if is_ass:
        opt_imports = (
            f'import {{ create, toBinary, type MessageInitShape }} from "@bufbuild/protobuf";\n'
            f'import {{\n'
            f'  AssOptionsSchema,\n'
            f'  AssFontSizeMode,\n'
            f'  type AssOptions,\n'
            f'}} from "{up}../npm-shared/src/gen/dan_any/v3/ass_pb.js";\n'
        )
        opt_exports = (
            'export { AssOptionsSchema, AssFontSizeMode, type AssOptions };\n'
            'export type AssOptionsInit = MessageInitShape<typeof AssOptionsSchema>;\n\n'
            '/** 将 AssOptions 对象或已编码字节归一为 protobuf 二进制。 */\n'
            'export function encodeAssOptions(options?: Uint8Array | AssOptionsInit): Uint8Array {\n'
            '  if (!options) return new Uint8Array(0);\n'
            '  if (options instanceof Uint8Array) return options;\n'
            '  return toBinary(AssOptionsSchema, create(AssOptionsSchema, options));\n'
            '}\n\n'
        )
        import_sig = "config?: Uint8Array"
        import_cfg_expr = "config ?? new Uint8Array(0)"
    else:
        opt_imports = (
            f'import {{ create, toBinary, type MessageInitShape }} from "@bufbuild/protobuf";\n'
            f'import {{\n'
            f'  AdapterImportOptionsSchema,\n'
            f'  AdapterExportOptionsSchema,\n'
            f'  ExportEmbedMode,\n'
            f'  type AdapterImportOptions,\n'
            f'  type AdapterExportOptions,\n'
            f'}} from "{up}../npm-shared/src/gen/dan_any/v3/adapter_options_pb.js";\n'
        )
        opt_exports = (
            'export {\n'
            '  AdapterImportOptionsSchema,\n'
            '  AdapterExportOptionsSchema,\n'
            '  ExportEmbedMode,\n'
            '  type AdapterImportOptions,\n'
            '  type AdapterExportOptions,\n'
            '};\n'
            'export type AdapterImportOptionsInit = MessageInitShape<typeof AdapterImportOptionsSchema>;\n'
            'export type AdapterExportOptionsInit = MessageInitShape<typeof AdapterExportOptionsSchema>;\n\n'
            '/** 将 AdapterImportOptions 对象或已编码字节归一为 protobuf 二进制。 */\n'
            'export function encodeImportOptions(options?: Uint8Array | AdapterImportOptionsInit): Uint8Array {\n'
            '  if (!options) return new Uint8Array(0);\n'
            '  if (options instanceof Uint8Array) return options;\n'
            '  return toBinary(AdapterImportOptionsSchema, create(AdapterImportOptionsSchema, options));\n'
            '}\n\n'
            '/** 将 AdapterExportOptions 对象或已编码字节归一为 protobuf 二进制。 */\n'
            'export function encodeExportOptions(options?: Uint8Array | AdapterExportOptionsInit): Uint8Array {\n'
            '  if (!options) return new Uint8Array(0);\n'
            '  if (options instanceof Uint8Array) return options;\n'
            '  return toBinary(AdapterExportOptionsSchema, create(AdapterExportOptionsSchema, options));\n'
            '}\n\n'
        )
        import_sig = "config?: Uint8Array | AdapterImportOptionsInit"
        import_cfg_expr = "encodeImportOptions(config)"
    if is_ass and has_export_cap:
        export_fn = (
            '/** 导出：DanmakuBundle protobuf 二进制 → ASS 文本字节。可传编码后的 AssOptions 或选项对象。 */\n'
            'export function exportBytes(\n'
            '  bundle: Uint8Array | ArrayBuffer,\n'
            '  config?: Uint8Array | AssOptionsInit,\n'
            '): Uint8Array {\n'
            '  const bytes = bundle instanceof ArrayBuffer ? new Uint8Array(bundle) : bundle;\n'
            '  return callExportStatus(bytes, encodeAssOptions(config));\n'
            '}\n\n'
        )
    elif has_export_cap:
        export_fn = (
            '/** 导出：DanmakuBundle protobuf 二进制 → 目标格式字节。可传编码后的 AdapterExportOptions 或选项对象。 */\n'
            'export function exportBytes(\n'
            '  bundle: Uint8Array | ArrayBuffer,\n'
            '  config?: Uint8Array | AdapterExportOptionsInit,\n'
            '): Uint8Array {\n'
            '  const bytes = bundle instanceof ArrayBuffer ? new Uint8Array(bundle) : bundle;\n'
            '  return callExportStatus(bytes, encodeExportOptions(config));\n'
            '}\n\n'
        )
    else:
        export_fn = ""
    export_status_helper = (
        'const exportStatusModule = mb as typeof mb & {\n'
        '  component_export_status?: (b: Uint8Array, config: Uint8Array) => Uint8Array;\n'
        '};\n\n'
        '/** 解包导出状态帧：0x01 + payload = 成功，0x00 + utf8 = 失败。 */\n'
        'function unpackExportStatus(frame: Uint8Array): Uint8Array {\n'
        '  if (frame.length > 0 && frame[0] === 1) return frame.slice(1);\n'
        '  if (frame.length > 0 && frame[0] === 0) {\n'
        '    throw new Error(new TextDecoder().decode(frame.subarray(1)) || "dan-any: export failed");\n'
        '  }\n'
        '  return frame;\n'
        '}\n\n'
        'function callExportStatus(bytes: Uint8Array, config: Uint8Array): Uint8Array {\n'
        '  if (exportStatusModule.component_export_status) {\n'
        '    return unpackExportStatus(exportStatusModule.component_export_status(bytes, config));\n'
        '  }\n'
        '  return mb.component_export_with_config(bytes, config) as Uint8Array;\n'
        '}\n\n'
    ) if has_export_cap else ""
    progress_fn = (
        '/** 设置导出进度回调（计算过程中同步调用）。 */\n'
        'export function setProgressCallback(cb: (p: { processed: number; total: number }) => void): void {\n'
        '  (mb as typeof mb & { set_progress_callback?: (cb: (processed: number, total: number) => void) => void })'
        '.set_progress_callback?.((processed, total) => cb({ processed, total }));\n'
        '}\n\n'
    ) if has_export_cap else ""
    component_export = (
        "  component_export: (b: Uint8Array, config?: Uint8Array) => "
        "callExportStatus(b, config ?? new Uint8Array(0)),\n"
    ) if has_export_cap else ""
    component_export_job = (
        "  component_export_job: (mb as typeof mb & { component_export_job_with_config?: (b: Uint8Array, config: Uint8Array) => Uint8Array }).component_export_job_with_config\n"
        "    ? (b: Uint8Array, config?: Uint8Array) => (mb as typeof mb & { component_export_job_with_config: (b: Uint8Array, config: Uint8Array) => Uint8Array }).component_export_job_with_config(b, config ?? new Uint8Array(0))\n"
        "    : undefined,\n"
    ) if has_export_cap else ""
    component_progress = (
        "  set_progress_callback: mb.set_progress_callback as "
        "(cb: (processed: number, total: number) => void) => void,\n"
    ) if has_export_cap else ""
    has_downgrade = wrapper_has(npm_path, "component_downgrade")
    downgrade_fn = (
        "/** 平台 native 降级函数（NativeDowngradeCallRequest -> NativeDowngradeCallResponse）。 */\n"
        "export function downgradeNative(input: Uint8Array): Uint8Array {\n"
        "  return (mb as typeof mb & { component_downgrade: (b: Uint8Array) => Uint8Array }).component_downgrade(input);\n"
        "}\n\n"
        "/** 本适配器降级对应的平台名。 */\n"
        "export function downgradePlatform(): string {\n"
        "  return new TextDecoder().decode(\n"
        "    (mb as typeof mb & { component_downgrade_platform: () => Uint8Array }).component_downgrade_platform(),\n"
        "  );\n"
        "}\n\n"
    ) if has_downgrade else ""
    component_downgrade = (
        "  component_downgrade: (mb as typeof mb & { component_downgrade?: (b: Uint8Array) => Uint8Array }).component_downgrade,\n"
        "  component_downgrade_platform: (mb as typeof mb & { component_downgrade_platform?: () => Uint8Array }).component_downgrade_platform,\n"
    ) if has_downgrade else ""
    has_weight_formula = wrapper_has(npm_path, "component_weight_formula")
    weight_formula_fn = (
        "/** 平台默认权重公式与点赞计数字段（PlatformWeightSpec 编码字节）。 */\n"
        "export function weightFormulaProfile(): Uint8Array {\n"
        "  return (mb as typeof mb & { component_weight_formula: () => Uint8Array }).component_weight_formula();\n"
        "}\n\n"
        "/** 本适配器权重公式对应的平台名。 */\n"
        "export function weightFormulaPlatform(): string {\n"
        "  return new TextDecoder().decode(\n"
        "    (mb as typeof mb & { component_weight_formula_platform: () => Uint8Array }).component_weight_formula_platform(),\n"
        "  );\n"
        "}\n\n"
    ) if has_weight_formula else ""
    component_weight_formula = (
        "  component_weight_formula: (mb as typeof mb & { component_weight_formula?: () => Uint8Array }).component_weight_formula,\n"
        "  component_weight_formula_platform: (mb as typeof mb & { component_weight_formula_platform?: () => Uint8Array }).component_weight_formula_platform,\n"
    ) if has_weight_formula else ""
    return f'''// 自动生成的适配器子路径：{npm_path}
{opt_imports}import * as mb from "{up}moonbit-dist/exports/{npm_path}/api.js";
import type {{ ComponentModule, BinaryInput }} from "{up}../npm-shared/src/types.js";
import {{ normalizeInput }} from "{up}../npm-shared/src/io.js";

export {{ ready }} from "{up}../npm-shared/src/ready.js";
export {{ normalizeInput, normalizeInputSync }} from "{up}../npm-shared/src/io.js";
{opt_exports}{export_status_helper}/** AdapterInfo（id|platform|carrier）。 */
export function info(): string {{
  return new TextDecoder().decode(mb.component_info() as Uint8Array);
}}

/** 检测：接受任一原生输入（string / JSON / Uint8Array / ArrayBuffer / BufferLike / File）。 */
export async function detect(input: BinaryInput): Promise<boolean> {{
  const {{ bytes }} = await normalizeInput(input);
  return (mb.component_detect(bytes) as number) !== 0;
}}

/** 导入：原生输入 → DanmakuBundle protobuf 二进制（File.name 可用作 detect 提示）。seed 为确定性 ID 种子。 */
export async function importBytes(
  input: BinaryInput,
  seed: bigint = 0n,
  {import_sig},
): Promise<Uint8Array> {{
  const {{ bytes }} = await normalizeInput(input);
  const out = mb.component_import_with_config(bytes, seed as never, {import_cfg_expr}) as Uint8Array;
  if (out.length >= 4 && out[0] === 0xff && out[1] === 0x00 && out[2] === 0xff && out[3] === 0x00) {{
    throw new Error(new TextDecoder().decode(out.subarray(4)) || "dan-any: import failed");
  }}
  return out;
}}

{export_fn}{progress_fn}{downgrade_fn}{weight_formula_fn}/** 作为 ComponentModule 传给主入口 DanAnyClient.registerComponentModule（同步底层 ABI）。 */
export const component: ComponentModule = {{
  component_info: mb.component_info as () => Uint8Array,
  component_detect: mb.component_detect as (b: Uint8Array) => number,
  component_import: (b: Uint8Array, seed?: bigint, config?: Uint8Array) =>
    mb.component_import_with_config(b, (seed ?? 0n) as never, config ?? new Uint8Array(0)) as Uint8Array,
{component_export}{component_downgrade}{component_weight_formula}{component_progress}  progress_snapshot: (mb as typeof mb & {{ progress_snapshot?: () => Uint8Array }}).progress_snapshot,
{component_export_job}  component_export_step: (mb as typeof mb & {{ component_export_step?: (n: number) => Uint8Array }}).component_export_step,
  component_export_abort: (mb as typeof mb & {{ component_export_abort?: () => void }}).component_export_abort,
}};
'''


def wasm_adapter_ts(npm_path, has_export_cap):
    """WASM 包：经 full 的 ComponentCall 调用内置适配器，导出名与 JS 包一致。"""
    up = pkg_up(npm_path)
    key = NPM_KEY_PREFIX + npm_path
    is_ass = npm_path == "adapters/generic/ass"
    if is_ass:
        opt_imports = (
            f'import {{ create, toBinary, type MessageInitShape }} from "@bufbuild/protobuf";\n'
            f'import {{\n'
            f'  AssOptionsSchema,\n'
            f'  AssFontSizeMode,\n'
            f'  type AssOptions,\n'
            f'}} from "{up}../npm-shared/src/gen/dan_any/v3/ass_pb.js";\n'
        )
        opt_exports = (
            'export { AssOptionsSchema, AssFontSizeMode, type AssOptions };\n'
            'export type AssOptionsInit = MessageInitShape<typeof AssOptionsSchema>;\n\n'
            '/** 将 AssOptions 对象或已编码字节归一为 protobuf 二进制。 */\n'
            'export function encodeAssOptions(options?: Uint8Array | AssOptionsInit): Uint8Array {\n'
            '  if (!options) return new Uint8Array(0);\n'
            '  if (options instanceof Uint8Array) return options;\n'
            '  return toBinary(AssOptionsSchema, create(AssOptionsSchema, options));\n'
            '}\n\n'
        )
        import_sig = "config?: Uint8Array"
        import_cfg_expr = "config ?? new Uint8Array(0)"
    else:
        opt_imports = (
            f'import {{ create, toBinary, type MessageInitShape }} from "@bufbuild/protobuf";\n'
            f'import {{\n'
            f'  AdapterImportOptionsSchema,\n'
            f'  AdapterExportOptionsSchema,\n'
            f'  ExportEmbedMode,\n'
            f'  type AdapterImportOptions,\n'
            f'  type AdapterExportOptions,\n'
            f'}} from "{up}../npm-shared/src/gen/dan_any/v3/adapter_options_pb.js";\n'
        )
        opt_exports = (
            'export {\n'
            '  AdapterImportOptionsSchema,\n'
            '  AdapterExportOptionsSchema,\n'
            '  ExportEmbedMode,\n'
            '  type AdapterImportOptions,\n'
            '  type AdapterExportOptions,\n'
            '};\n'
            'export type AdapterImportOptionsInit = MessageInitShape<typeof AdapterImportOptionsSchema>;\n'
            'export type AdapterExportOptionsInit = MessageInitShape<typeof AdapterExportOptionsSchema>;\n\n'
            '/** 将 AdapterImportOptions 对象或已编码字节归一为 protobuf 二进制。 */\n'
            'export function encodeImportOptions(options?: Uint8Array | AdapterImportOptionsInit): Uint8Array {\n'
            '  if (!options) return new Uint8Array(0);\n'
            '  if (options instanceof Uint8Array) return options;\n'
            '  return toBinary(AdapterImportOptionsSchema, create(AdapterImportOptionsSchema, options));\n'
            '}\n\n'
            '/** 将 AdapterExportOptions 对象或已编码字节归一为 protobuf 二进制。 */\n'
            'export function encodeExportOptions(options?: Uint8Array | AdapterExportOptionsInit): Uint8Array {\n'
            '  if (!options) return new Uint8Array(0);\n'
            '  if (options instanceof Uint8Array) return options;\n'
            '  return toBinary(AdapterExportOptionsSchema, create(AdapterExportOptionsSchema, options));\n'
            '}\n\n'
        )
        import_sig = "config?: Uint8Array | AdapterImportOptionsInit"
        import_cfg_expr = "encodeImportOptions(config)"
    if is_ass and has_export_cap:
        export_fn = (
            '/** 导出：DanmakuBundle protobuf 二进制 → ASS 文本字节。须先 await ready。可传编码后的 AssOptions 或选项对象。 */\n'
            'export function exportBytes(\n'
            '  bundle: Uint8Array | ArrayBuffer,\n'
            '  config?: Uint8Array | AssOptionsInit,\n'
            '): Uint8Array {\n'
            '  const bytes = bundle instanceof ArrayBuffer ? new Uint8Array(bundle) : bundle;\n'
            '  return unpackExportStatus(callComponentSync(`${KEY}:export:checked`, bytes, 0n, encodeAssOptions(config)));\n'
            '}\n\n'
        )
    elif has_export_cap:
        export_fn = (
            '/** 导出：DanmakuBundle protobuf 二进制 → 目标格式字节。须先 await ready。可传编码后的 AdapterExportOptions 或选项对象。 */\n'
            'export function exportBytes(\n'
            '  bundle: Uint8Array | ArrayBuffer,\n'
            '  config?: Uint8Array | AdapterExportOptionsInit,\n'
            '): Uint8Array {\n'
            '  const bytes = bundle instanceof ArrayBuffer ? new Uint8Array(bundle) : bundle;\n'
            '  return unpackExportStatus(callComponentSync(`${KEY}:export:checked`, bytes, 0n, encodeExportOptions(config)));\n'
            '}\n\n'
        )
    else:
        export_fn = ""
    export_status_helper = (
        '/** 解包导出状态帧：0x01 + payload = 成功，0x00 + utf8 = 失败。 */\n'
        'function unpackExportStatus(frame: Uint8Array): Uint8Array {\n'
        '  if (frame.length > 0 && frame[0] === 1) return frame.slice(1);\n'
        '  if (frame.length > 0 && frame[0] === 0) {\n'
        '    throw new Error(new TextDecoder().decode(frame.subarray(1)) || "dan-any: export failed");\n'
        '  }\n'
        '  return frame;\n'
        '}\n\n'
    ) if has_export_cap else ""
    progress_fn = (
        '/** 设置导出进度回调。WASM 执行中不能回调宿主，这里是空函数（保留签名以对齐 JS 包）。 */\n'
        'export function setProgressCallback(_cb: (p: { processed: number; total: number }) => void): void {}\n\n'
    ) if has_export_cap else ""
    component_export = (
        "  component_export: (b, config) => unpackExportStatus(callComponentSync(`${KEY}:export:checked`, b, 0n, config ?? new Uint8Array(0))),\n"
    ) if has_export_cap else ""
    has_downgrade = wrapper_has(npm_path, "component_downgrade")
    downgrade_fn = (
        "/** 平台 native 降级函数（NativeDowngradeBatchRequest -> NativeDowngradeBatchResponse）。须先 await ready。 */\n"
        "export function downgradeNative(input: Uint8Array): Uint8Array {\n"
        "  return callComponentSync(`${KEY}:downgrade`, input);\n"
        "}\n\n"
        "/** 本适配器降级对应的平台名。须先 await ready。 */\n"
        "export function downgradePlatform(): string {\n"
        "  return new TextDecoder().decode(callComponentSync(`${KEY}:downgrade_platform`, new Uint8Array(0)));\n"
        "}\n\n"
    ) if has_downgrade else ""
    component_downgrade = (
        "  component_downgrade: (b) => callComponentSync(`${KEY}:downgrade`, b),\n"
        "  component_downgrade_platform: () => callComponentSync(`${KEY}:downgrade_platform`, new Uint8Array(0)),\n"
    ) if has_downgrade else ""
    has_weight_formula = wrapper_has(npm_path, "component_weight_formula")
    weight_formula_fn = (
        "/** 平台默认权重公式与点赞计数字段（PlatformWeightSpec 编码字节）。须先 await ready。 */\n"
        "export function weightFormulaProfile(): Uint8Array {\n"
        "  return callComponentSync(`${KEY}:weight_formula`, new Uint8Array(0));\n"
        "}\n\n"
        "/** 本适配器权重公式对应的平台名。须先 await ready。 */\n"
        "export function weightFormulaPlatform(): string {\n"
        "  return new TextDecoder().decode(callComponentSync(`${KEY}:weight_formula_platform`, new Uint8Array(0)));\n"
        "}\n\n"
    ) if has_weight_formula else ""
    component_weight_formula = (
        "  component_weight_formula: () => callComponentSync(`${KEY}:weight_formula`, new Uint8Array(0)),\n"
        "  component_weight_formula_platform: () => callComponentSync(`${KEY}:weight_formula_platform`, new Uint8Array(0)),\n"
    ) if has_weight_formula else ""
    return f'''// 自动生成的 WASM 适配器子路径：{npm_path}
// 薄封装：全部经 full 组合包的 ComponentCall 调用内置适配器，导出名与 JS 包一致。
{opt_imports}import type {{ ComponentModule, BinaryInput }} from "{up}../npm-shared/src/types.js";
import {{ normalizeInput }} from "{up}../npm-shared/src/io.js";
import {{
  callComponent,
  callComponentSync,
  ready,
}} from "{ts_up(npm_path)}full-loader.js";

export {{ ready }};
export {{ normalizeInput, normalizeInputSync }} from "{up}../npm-shared/src/io.js";
{opt_exports}{export_status_helper}/** full 辅助表里这个适配器的 npm 路径 key。 */
const KEY = "{key}";

/** AdapterInfo（id|platform|carrier）。须先 await ready。 */
export function info(): string {{
  return new TextDecoder().decode(callComponentSync(`${{KEY}}:info`, new Uint8Array(0)));
}}

/** 检测：接受任一原生输入（string / JSON / Uint8Array / ArrayBuffer / BufferLike / File）。 */
export async function detect(input: BinaryInput): Promise<boolean> {{
  const {{ bytes }} = await normalizeInput(input);
  return (await callComponent(`${{KEY}}:detect`, bytes))[0] === 1;
}}

/** 导入：原生输入 → DanmakuBundle protobuf 二进制（File.name 可用作 detect 提示）。seed 为确定性 ID 种子。 */
export async function importBytes(
  input: BinaryInput,
  seed: bigint = 0n,
  {import_sig},
): Promise<Uint8Array> {{
  const {{ bytes }} = await normalizeInput(input);
  const out = await callComponent(KEY, bytes, seed, {import_cfg_expr});
  if (out.length >= 4 && out[0] === 0xff && out[1] === 0x00 && out[2] === 0xff && out[3] === 0x00) {{
    throw new Error(new TextDecoder().decode(out.subarray(4)) || "dan-any: import failed");
  }}
  return out;
}}

{export_fn}{progress_fn}{downgrade_fn}{weight_formula_fn}/**
 * 作为 ComponentModule 传给 DanAnyClient.registerComponentModule。
 * 注册到本包的 client 是空操作（组件已内置）；注册到 JS 包的 client 时由 JS 核心编排、wasm 执行组件计算。
 * 须先 await ready。
 */
export const component: ComponentModule = {{
  component_info: () => callComponentSync(`${{KEY}}:info`, new Uint8Array(0)),
  component_detect: (b) => callComponentSync(`${{KEY}}:detect`, b)[0] ?? 0,
  component_import: (b, seed, config) => callComponentSync(KEY, b, seed ?? 0n, config ?? new Uint8Array(0)),
{component_export}{component_downgrade}{component_weight_formula}}};
'''


def plugin_ts(npm_path):
    """JS 包的插件子路径：直接调用 component_call，不经过主入口 client。"""
    up = pkg_up(npm_path)
    pid, catalog_lines = plugin_catalog_ts(npm_path)
    has_downgrade_reg = wrapper_has(npm_path, "component_register_downgrade")
    downgrade_exports = (
        """
type DowngradeHandler = (input: Uint8Array) => Uint8Array;
const downgradeModule = mb as typeof mb & {
  component_register_downgrade?: (platform: Uint8Array, handler: DowngradeHandler) => void;
  component_clear_downgrades?: () => void;
  component_call_with_lookup?: (
    bytes: Uint8Array,
    platforms: Uint8Array,
    dispatch: (platform: Uint8Array, input: Uint8Array) => Uint8Array,
  ) => Uint8Array;
};

/** 注入单个平台的降级函数（供函数式通道按需 tree-shake 组合）。 */
export function registerDowngrade(platform: string, handler: DowngradeHandler): void {
  if (!platform) return;
  downgradeModule.component_register_downgrade?.(new TextEncoder().encode(platform), handler);
}

/** 批量注入适配器降级函数：接受单个适配器 component、数组，或 adapters/all 导出的总表。 */
export function registerDowngraders(
  source: ComponentModule | ComponentModule[] | Record<string, DowngradeHandler>,
): void {
  const registerOne = (mod: ComponentModule) => {
    if (mod.component_downgrade) {
      const platform = mod.component_downgrade_platform
        ? new TextDecoder().decode(mod.component_downgrade_platform())
        : (mod.component_info ? (new TextDecoder().decode(mod.component_info()).split("|")[1] ?? "") : "");
      registerDowngrade(platform, mod.component_downgrade);
    }
    if (mod.component_downgrades) {
      for (const [p, h] of Object.entries(mod.component_downgrades)) {
        registerDowngrade(p, h);
      }
    }
  };
  if (Array.isArray(source)) {
    for (const item of source) registerOne(item);
    return;
  }
  if ("component_downgrade" in source || "component_downgrades" in source || "component_info" in source) {
    registerOne(source as ComponentModule);
    return;
  }
  for (const [p, h] of Object.entries(source as Record<string, DowngradeHandler>)) {
    if (typeof h === "function") registerDowngrade(p, h);
  }
}

/** 清空函数式通道已注入的平台降级函数。 */
export function clearDowngrades(): void {
  downgradeModule.component_clear_downgrades?.();
}

function callWithLookup(
  bytes: Uint8Array,
  handlers: ReadonlyMap<string, DowngradeHandler>,
): Uint8Array {
  if (!downgradeModule.component_call_with_lookup) {
    return runPlugin(bytes);
  }
  const platforms = new TextEncoder().encode(Array.from(handlers.keys()).join("\\n"));
  const dec = new TextDecoder();
  return downgradeModule.component_call_with_lookup(bytes, platforms, (pBytes, inBytes) => {
    const fn = handlers.get(dec.decode(pBytes));
    return fn ? fn(inBytes) : new Uint8Array(0);
  });
}
"""
    ) if has_downgrade_reg else ""
    downgrade_component_fields = (
        "\n  register_downgrade: (platform, handler) => registerDowngrade(platform, handler),"
        "\n  clear_downgrades: () => clearDowngrades(),"
        "\n  component_call_with_lookup: (bytes, handlers) => callWithLookup(bytes, handlers),"
    ) if has_downgrade_reg else ""
    has_wf_reg = wrapper_has(npm_path, "component_register_weight_formula")
    wf_exports = (
        """
type WeightProfileSource = Uint8Array | (() => Uint8Array);
const weightFormulaModule = mb as typeof mb & {
  component_register_weight_formula?: (profileBytes: Uint8Array) => void;
  component_clear_weight_formulas?: () => void;
  component_call_with_profiles?: (bytes: Uint8Array, profilesBytes: Uint8Array) => Uint8Array;
};

function encodeProfileListBytes(profiles: Iterable<Uint8Array>): Uint8Array {
  const chunks: Uint8Array[] = [];
  let total = 0;
  for (const spec of profiles) {
    if (!spec || spec.length === 0) continue;
    const header: number[] = [0x0a];
    let len = spec.length;
    while (len > 0x7f) {
      header.push((len & 0x7f) | 0x80);
      len >>>= 7;
    }
    header.push(len);
    const h = new Uint8Array(header);
    chunks.push(h, spec);
    total += h.length + spec.length;
  }
  const out = new Uint8Array(total);
  let off = 0;
  for (const c of chunks) {
    out.set(c, off);
    off += c.length;
  }
  return out;
}

/** 注入单个平台的权重公式与点赞配置（PlatformWeightSpec 字节，供函数式通道按需 tree-shake 组合）。 */
export function registerWeightFormula(profileBytes: Uint8Array): void {
  if (!profileBytes || profileBytes.length === 0) return;
  weightFormulaModule.component_register_weight_formula?.(profileBytes);
}

/** 批量注入适配器权重公式：接受单个适配器 component、数组，或 adapters/all 导出的总表/组件。 */
export function registerWeightFormulas(
  source: ComponentModule | ComponentModule[] | Record<string, WeightProfileSource>,
): void {
  const registerOne = (mod: ComponentModule) => {
    if (mod.component_weight_formula) {
      registerWeightFormula(mod.component_weight_formula());
    }
    if (mod.component_weight_formulas) {
      for (const entry of Object.values(mod.component_weight_formulas)) {
        const bytes = typeof entry === "function" ? entry() : entry;
        registerWeightFormula(bytes);
      }
    }
  };
  if (Array.isArray(source)) {
    for (const item of source) registerOne(item);
    return;
  }
  if ("component_weight_formula" in source || "component_weight_formulas" in source || "component_info" in source) {
    registerOne(source as ComponentModule);
    return;
  }
  for (const entry of Object.values(source as Record<string, WeightProfileSource>)) {
    const bytes = typeof entry === "function" ? entry() : entry;
    if (bytes instanceof Uint8Array) registerWeightFormula(bytes);
  }
}

/** 清空函数式通道已注入的平台权重公式表。 */
export function clearWeightFormulas(): void {
  weightFormulaModule.component_clear_weight_formulas?.();
}

let cachedProfilesMap: ReadonlyMap<string, Uint8Array> | null = null;
let cachedProfilesEntries: Array<[string, Uint8Array]> = [];
let cachedProfilesBytes = new Uint8Array(0);

function profilesMatchCache(profiles: ReadonlyMap<string, Uint8Array>): boolean {
  if (cachedProfilesMap !== profiles || cachedProfilesEntries.length !== profiles.size) {
    return false;
  }
  let i = 0;
  for (const [k, v] of profiles) {
    const prev = cachedProfilesEntries[i++];
    if (!prev || prev[0] !== k || prev[1] !== v) return false;
  }
  return true;
}

function callWithProfiles(
  bytes: Uint8Array,
  profiles: ReadonlyMap<string, Uint8Array>,
): Uint8Array {
  if (!weightFormulaModule.component_call_with_profiles) {
    return runPlugin(bytes);
  }
  if (!profilesMatchCache(profiles)) {
    cachedProfilesEntries = Array.from(profiles.entries());
    cachedProfilesBytes = encodeProfileListBytes(profiles.values());
    cachedProfilesMap = profiles;
  }
  return weightFormulaModule.component_call_with_profiles(bytes, cachedProfilesBytes);
}
"""
    ) if has_wf_reg else ""
    wf_component_fields = (
        "\n  register_weight_formula: (profileBytes) => registerWeightFormula(profileBytes),"
        "\n  clear_weight_formulas: () => clearWeightFormulas(),"
        "\n  component_call_with_profiles: (bytes, profiles) => callWithProfiles(bytes, profiles),"
    ) if has_wf_reg else ""
    extra_exports = downgrade_exports + wf_exports
    extra_component_fields = downgrade_component_fields + wf_component_fields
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
  component_manifest?: () => Uint8Array;
  set_progress_callback?: (cb: (processed: number, total: number) => void) => void;
}};

/** 设置真实增量进度回调（计算过程中同步调用）。 */
export function setProgressCallback(cb: (p: {{ processed: number; total: number }}) => void): void {{
  pluginModule.set_progress_callback?.((processed, total) => cb({{ processed, total }}));
}}

/** 插件自描述清单（PluginManifest protobuf 二进制）。 */
export function manifest(): Uint8Array {{
  if (!pluginModule.component_manifest) {{
    throw new Error("dan-any: 插件模块 {npm_path} 未导出 component_manifest（请先构建 MoonBit 产物）");
  }}
  return pluginModule.component_manifest();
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
  payload: Uint8Array,
  createdAtMs?: bigint,
): PluginResponse {{
  const request = toBinary(
    PluginRequestSchema,
    create(PluginRequestSchema, {{
      pluginId,
      method,
      payload,
      config: configBytes,
      createdAtMs: createdAtMs ?? 0n,
      envEntries: [],
    }}),
  );
  const response = fromBinary(PluginResponseSchema, runPlugin(request)) as PluginResponse;
  if (response.status !== PluginStatus.OK) {{
    throw new Error(`dan-any 插件 ${{pluginId}}.${{method}} 错误 ${{response.status}}: ${{response.error || "unknown"}}`);
  }}
  return response;
}}

/** 强类型调用：传入 config/report 的 protobuf schema 与普通对象，返回 bundle 与解码后的 report。 */
export function callPlugin<C extends Message, R extends Message>(
  pluginId: string,
  method: string,
  configSchema: Schema<C>,
  config: Partial<C>,
  payload: Uint8Array,
  reportSchema?: Schema<R>,
  createdAtMs?: bigint,
): {{ bundle?: Uint8Array; report?: R }} {{
  const response = pluginCall(
    pluginId,
    method,
    toBinary(configSchema, create(configSchema, config)),
    payload,
    createdAtMs,
  );
  return {{
    ...(response.outputBundle.length > 0 ? {{ bundle: response.outputBundle }} : {{}}),
    ...(reportSchema && response.report.length > 0
      ? {{ report: fromBinary(reportSchema, response.report) as R }}
      : {{}}),
  }};
}}

/** 该插件 id 与 method → 自描述 method 目录。 */
export const PLUGIN_ID = "{pid}";
export const PLUGIN_METHODS: Record<string, {{
  input: string; config: string; report: string; returnsBundle: boolean; resumable: boolean;
}}> = {{
{catalog_lines}
}};
{extra_exports}
/** 作为 ComponentModule 传给主入口 DanAnyClient.registerPluginModule（client 式通道）。 */
export const component: ComponentModule = {{
  component_call: (bytes) => runPlugin(bytes),
  set_progress_callback: (cb) => pluginModule.set_progress_callback?.(cb),
  progress_snapshot: (mb as typeof mb & {{ progress_snapshot?: () => Uint8Array }}).progress_snapshot,
  component_call_job: (mb as typeof mb & {{ component_call_job?: (b: Uint8Array) => Uint8Array }}).component_call_job,
  component_call_step: (mb as typeof mb & {{ component_call_step?: (n: number) => Uint8Array }}).component_call_step,
  component_call_abort: (mb as typeof mb & {{ component_call_abort?: () => void }}).component_call_abort,{extra_component_fields}
}};
'''


def wasm_plugin_ts(npm_path):
    """WASM 包的插件子路径：经 full 调用内置插件，导出名与 JS 包一致。"""
    up = pkg_up(npm_path)
    pid, catalog_lines = plugin_catalog_ts(npm_path)
    has_downgrade_reg = wrapper_has(npm_path, "component_register_downgrade")
    downgrade_exports = (
        """
type DowngradeHandler = (input: Uint8Array) => Uint8Array;

/** WASM full 包已预注入全部内置适配器（no-op，保留同名导出以对齐 JS 包；按平台过滤请用 NativeDowngradeConfig.applyPlatforms）。 */
export function registerDowngrade(_platform: string, _handler: DowngradeHandler): void {}

/** WASM full 包已预注入全部内置适配器（no-op，保留同名导出以对齐 JS 包；按平台过滤请用 NativeDowngradeConfig.applyPlatforms）。 */
export function registerDowngraders(
  _source: ComponentModule | ComponentModule[] | Record<string, DowngradeHandler>,
): void {}

/** WASM full 包不清空内置预注入表（no-op，按平台过滤请用 NativeDowngradeConfig.applyPlatforms）。 */
export function clearDowngrades(): void {}
"""
    ) if has_downgrade_reg else ""
    has_wf_reg = wrapper_has(npm_path, "component_register_weight_formula")
    wf_exports = (
        """
type WeightProfileSource = Uint8Array | (() => Uint8Array);

/** WASM full 包已预注入全部内置适配器（no-op，保留同名导出以对齐 JS 包）。 */
export function registerWeightFormula(_profileBytes: Uint8Array): void {}

/** WASM full 包已预注入全部内置适配器（no-op，保留同名导出以对齐 JS 包）。 */
export function registerWeightFormulas(
  _source: ComponentModule | ComponentModule[] | Record<string, WeightProfileSource>,
): void {}

/** WASM full 包不清空内置预注入表（no-op，保留同名导出以对齐 JS 包）。 */
export function clearWeightFormulas(): void {}
"""
    ) if has_wf_reg else ""
    extra_wasm_exports = downgrade_exports + wf_exports
    return f'''// 自动生成的 WASM 插件子路径：{npm_path}
// 薄封装：经 full 组合包的 ComponentCall 调用内置插件，导出名与 JS 包一致。
import {{ create, toBinary, fromBinary, type Message, type Schema }} from "@bufbuild/protobuf";
import {{
  PluginRequestSchema,
  PluginResponseSchema,
  PluginStatus,
  PluginManifestSchema,
  type PluginResponse,
}} from "{up}../npm-shared/src/gen/dan_any/v3/plugin_pb.js";
import type {{ ComponentModule }} from "{up}../npm-shared/src/types.js";
import {{
  callComponent,
  callComponentSync,
  ready,
}} from "{ts_up(npm_path)}full-loader.js";

export {{ ready }};
export {{ normalizeInput, normalizeInputSync }} from "{up}../npm-shared/src/io.js";
export type {{ DanAnyClient, BinaryInput }} from "{up}../npm-shared/src/types.js";
export {{ PluginStatus, type PluginResponse }} from "{up}../npm-shared/src/gen/dan_any/v3/plugin_pb.js";

/** 设置进度回调。WASM 执行中不能回调宿主，这里是空函数（保留签名以对齐 JS 包）。 */
export function setProgressCallback(_cb: (p: {{ processed: number; total: number }}) => void): void {{}}

export function available(): boolean {{ return true; }}

/** 插件自描述清单：从 full 的 :manifest 组件读取并解码。须先 await ready。 */
export async function manifest() {{
  const bytes = await callComponent(`${{PLUGIN_ID}}:manifest`, new Uint8Array(0));
  return fromBinary(PluginManifestSchema, bytes);
}}

/** 底层函数式调用：PluginRequest protobuf 二进制 → PluginResponse protobuf 二进制。须先 await ready。 */
export function runPlugin(request: Uint8Array): Uint8Array {{
  return callComponentSync(PLUGIN_ID, request);
}}

/** 高层函数式调用：构造 PluginRequest → 调用插件 → 解出 PluginResponse（status 非 OK 抛错）。 */
export function pluginCall(
  pluginId: string,
  method: string,
  configBytes: Uint8Array,
  payload: Uint8Array,
  createdAtMs?: bigint,
): PluginResponse {{
  const request = toBinary(
    PluginRequestSchema,
    create(PluginRequestSchema, {{
      pluginId,
      method,
      payload,
      config: configBytes,
      createdAtMs: createdAtMs ?? 0n,
      envEntries: [],
    }}),
  );
  const response = fromBinary(PluginResponseSchema, runPlugin(request)) as PluginResponse;
  if (response.status !== PluginStatus.OK) {{
    throw new Error(`dan-any 插件 ${{pluginId}}.${{method}} 错误 ${{response.status}}: ${{response.error || "unknown"}}`);
  }}
  return response;
}}

/** 强类型调用：传入 config/report 的 protobuf schema 与普通对象，返回 bundle 与解码后的 report。 */
export function callPlugin<C extends Message, R extends Message>(
  pluginId: string,
  method: string,
  configSchema: Schema<C>,
  config: Partial<C>,
  payload: Uint8Array,
  reportSchema?: Schema<R>,
  createdAtMs?: bigint,
): {{ bundle?: Uint8Array; report?: R }} {{
  const response = pluginCall(
    pluginId,
    method,
    toBinary(configSchema, create(configSchema, config)),
    payload,
    createdAtMs,
  );
  return {{
    ...(response.outputBundle.length > 0 ? {{ bundle: response.outputBundle }} : {{}}),
    ...(reportSchema && response.report.length > 0
      ? {{ report: fromBinary(reportSchema, response.report) as R }}
      : {{}}),
  }};
}}

/** 该插件 id 与 method → 自描述 method 目录。 */
export const PLUGIN_ID = "{pid}";
export const PLUGIN_METHODS: Record<string, {{
  input: string; config: string; report: string; returnsBundle: boolean; resumable: boolean;
}}> = {{
{catalog_lines}
}};
{extra_wasm_exports}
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
  DanmakuBundleSchema,
  DedupeKeysSchema,
  FilterByKeysInputSchema,
  FilterByKeysResultSchema,
  type DanmakuBundle,
  type DedupeKeys,
  type FilterByKeysResult,
}} from "{up}../npm-shared/src/gen/dan_any/v3/bundle_pb.js";

export {{ ready }} from "{up}../npm-shared/src/ready.js";
export {{ normalizeInput, normalizeInputSync }} from "{up}../npm-shared/src/io.js";
export type {{ DanAnyClient, BinaryInput }} from "{up}../npm-shared/src/types.js";

export function available(): boolean {{ return (mb.available?.() as number ?? 0) !== 0; }}

/** 提取批次去重键（严格键 + 内容键），供宿主持久化到唯一索引。 */
export function extractDedupeKeys(bundle: DanmakuBundle | Uint8Array): DedupeKeys {{
  const bytes = bundle instanceof Uint8Array ? bundle : toBinary(DanmakuBundleSchema, bundle);
  return fromBinary(DedupeKeysSchema, mb.extract_dedupe_keys(bytes) as Uint8Array) as DedupeKeys;
}}

/** 按已持久化键过滤批次：返回保留的 bundle、新增键与报告。 */
export function filterByKeys(
  bundle: DanmakuBundle | Uint8Array,
  seen: DedupeKeys,
): FilterByKeysResult {{
  const bytes = bundle instanceof Uint8Array ? bundle : toBinary(DanmakuBundleSchema, bundle);
  const input = toBinary(FilterByKeysInputSchema, create(FilterByKeysInputSchema, {{
    bundle: fromBinary(DanmakuBundleSchema, bytes),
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
  DanmakuBundleSchema,
  DedupeKeysSchema,
  FilterByKeysInputSchema,
  FilterByKeysResultSchema,
  type DanmakuBundle,
  type DedupeKeys,
  type FilterByKeysResult,
}} from "{up}../npm-shared/src/gen/dan_any/v3/bundle_pb.js";
import {{ callComponentSync, ready }} from "{ts_up(npm_path)}full-loader.js";

export {{ ready }};
export {{ normalizeInput, normalizeInputSync }} from "{up}../npm-shared/src/io.js";
export type {{ DanAnyClient, BinaryInput }} from "{up}../npm-shared/src/types.js";

export function available(): boolean {{ return true; }}

/** 提取批次去重键（严格键 + 内容键），供宿主持久化到唯一索引。须先 await ready。 */
export function extractDedupeKeys(bundle: DanmakuBundle | Uint8Array): DedupeKeys {{
  const bytes = bundle instanceof Uint8Array ? bundle : toBinary(DanmakuBundleSchema, bundle);
  return fromBinary(
    DedupeKeysSchema,
    callComponentSync("{extract_id}", bytes),
  ) as DedupeKeys;
}}

/** 按已持久化键过滤批次：返回保留的 bundle、新增键与报告。须先 await ready。 */
export function filterByKeys(
  bundle: DanmakuBundle | Uint8Array,
  seen: DedupeKeys,
): FilterByKeysResult {{
  const bytes = bundle instanceof Uint8Array ? bundle : toBinary(DanmakuBundleSchema, bundle);
  const input = toBinary(FilterByKeysInputSchema, create(FilterByKeysInputSchema, {{
    bundle: fromBinary(DanmakuBundleSchema, bytes),
    seen,
  }}));
  return fromBinary(
    FilterByKeysResultSchema,
    callComponentSync("{filter_id}", input),
  ) as FilterByKeysResult;
}}
'''


def core_digest_ts(npm_path):
    """JS 包的 core/digest 子路径：语义 SHA-256 content_digest API。"""
    up = pkg_up(npm_path)
    return f'''// 自动生成的 core/digest 子路径：语义 SHA-256 content_digest API。
import {{ toBinary, fromBinary }} from "@bufbuild/protobuf";
import * as mb from "{up}moonbit-dist/exports/core/digest/api.js";
import {{
  DanmakuBundleSchema,
  type DanmakuBundle,
}} from "{up}../npm-shared/src/gen/dan_any/v3/bundle_pb.js";
import {{
  DanmakuSchema,
  type Danmaku,
}} from "{up}../npm-shared/src/gen/dan_any/v3/danmaku_pb.js";
import {{
  DigestSchema,
  type Digest,
}} from "{up}../npm-shared/src/gen/dan_any/v3/common_pb.js";

export {{ ready }} from "{up}../npm-shared/src/ready.js";
export {{ normalizeInput, normalizeInputSync }} from "{up}../npm-shared/src/io.js";
export type {{ DanAnyClient, BinaryInput }} from "{up}../npm-shared/src/types.js";

export function available(): boolean {{ return (mb.available?.() as number ?? 0) !== 0; }}

/** 计算单条 Danmaku 的规范语义 SHA-256 content_digest（返回序列化 Digest 字节）。 */
export function computeContentDigestBytes(danmaku: Danmaku | Uint8Array): Uint8Array {{
  const bytes = danmaku instanceof Uint8Array ? danmaku : toBinary(DanmakuSchema, danmaku);
  return mb.semantic_digest(bytes) as Uint8Array;
}}

/** 计算单条 Danmaku 的规范语义 SHA-256 content_digest（返回解码后的 Digest）。 */
export function computeContentDigest(danmaku: Danmaku | Uint8Array): Digest {{
  return fromBinary(DigestSchema, computeContentDigestBytes(danmaku)) as Digest;
}}

/** 为 DanmakuBundle 每条含 data 的记录批量重算 content_digest（返回序列化 DanmakuBundle 字节）。 */
export function fillBundleDigestsBytes(bundle: DanmakuBundle | Uint8Array): Uint8Array {{
  const bytes = bundle instanceof Uint8Array ? bundle : toBinary(DanmakuBundleSchema, bundle);
  return mb.fill_bundle_digests(bytes) as Uint8Array;
}}

/** 为 DanmakuBundle 每条含 data 的记录批量重算 content_digest（返回解码后的 DanmakuBundle）。 */
export function fillBundleDigests(bundle: DanmakuBundle | Uint8Array): DanmakuBundle {{
  return fromBinary(DanmakuBundleSchema, fillBundleDigestsBytes(bundle)) as DanmakuBundle;
}}
'''


def wasm_core_digest_ts(npm_path):
    """WASM 包的 core/digest 子路径：经 full 辅助表里的 digest 工具。"""
    up = pkg_up(npm_path)
    semantic_id = DIGEST_IDS["semanticDigest"]
    fill_id = DIGEST_IDS["fillBundleDigests"]
    return f'''// 自动生成的 WASM 包 core/digest 子路径：语义 SHA-256 content_digest API（经 full 组合包）。
import {{ toBinary, fromBinary }} from "@bufbuild/protobuf";
import {{
  DanmakuBundleSchema,
  type DanmakuBundle,
}} from "{up}../npm-shared/src/gen/dan_any/v3/bundle_pb.js";
import {{
  DanmakuSchema,
  type Danmaku,
}} from "{up}../npm-shared/src/gen/dan_any/v3/danmaku_pb.js";
import {{
  DigestSchema,
  type Digest,
}} from "{up}../npm-shared/src/gen/dan_any/v3/common_pb.js";
import {{ callComponentSync, ready }} from "{ts_up(npm_path)}full-loader.js";

export {{ ready }};
export {{ normalizeInput, normalizeInputSync }} from "{up}../npm-shared/src/io.js";
export type {{ DanAnyClient, BinaryInput }} from "{up}../npm-shared/src/types.js";

export function available(): boolean {{ return true; }}

/** 计算单条 Danmaku 的规范语义 SHA-256 content_digest（返回序列化 Digest 字节）。须先 await ready。 */
export function computeContentDigestBytes(danmaku: Danmaku | Uint8Array): Uint8Array {{
  const bytes = danmaku instanceof Uint8Array ? danmaku : toBinary(DanmakuSchema, danmaku);
  return callComponentSync("{semantic_id}", bytes);
}}

/** 计算单条 Danmaku 的规范语义 SHA-256 content_digest（返回解码后的 Digest）。须先 await ready。 */
export function computeContentDigest(danmaku: Danmaku | Uint8Array): Digest {{
  return fromBinary(DigestSchema, computeContentDigestBytes(danmaku)) as Digest;
}}

/** 为 DanmakuBundle 每条含 data 的记录批量重算 content_digest（返回序列化 DanmakuBundle 字节）。须先 await ready。 */
export function fillBundleDigestsBytes(bundle: DanmakuBundle | Uint8Array): Uint8Array {{
  const bytes = bundle instanceof Uint8Array ? bundle : toBinary(DanmakuBundleSchema, bundle);
  return callComponentSync("{fill_id}", bytes);
}}

/** 为 DanmakuBundle 每条含 data 的记录批量重算 content_digest（返回解码后的 DanmakuBundle）。须先 await ready。 */
export function fillBundleDigests(bundle: DanmakuBundle | Uint8Array): DanmakuBundle {{
  return fromBinary(DanmakuBundleSchema, fillBundleDigestsBytes(bundle)) as DanmakuBundle;
}}
'''


def adapters_all_ts(npm_path, wasm):
    """adapters/all：总打包的平台降级表（仅保留各适配器降级函数，不打包完整解析器）与可用标记。"""
    up = pkg_up(npm_path)
    if wasm:
        return f'''// 自动生成的 WASM 包子路径：{npm_path}
// 总打包的平台降级表与可用标记；经 full 组合包调用，导出名与 JS 包一致。
import type {{ ComponentModule }} from "{up}../npm-shared/src/types.js";
import {{ callComponentSync, ready }} from "{ts_up(npm_path)}full-loader.js";

export {{ ready }};
export {{ normalizeInput, normalizeInputSync }} from "{up}../npm-shared/src/io.js";
export type {{ DanAnyClient, BinaryInput, ComponentModule }} from "{up}../npm-shared/src/types.js";
export function available(): boolean {{ return true; }}

/** 全部内置支持 native 降级的平台名。须先 await ready。 */
export function nativeDowngradePlatforms(): string[] {{
  const raw = new TextDecoder().decode(
    callComponentSync("npm:adapters/all:downgrade_platforms", new Uint8Array(0)),
  );
  return raw ? raw.split("\\n").filter(Boolean) : [];
}}

/** 返回全量平台降级函数表（platform -> handler）。须先 await ready。 */
export function nativeDowngradeTable(): Record<string, (input: Uint8Array) => Uint8Array> {{
  const table: Record<string, (input: Uint8Array) => Uint8Array> = {{}};
  for (const platform of nativeDowngradePlatforms()) {{
    table[platform] = (input: Uint8Array) =>
      callComponentSync(`npm:adapters/all:downgrade:${{platform}}`, input);
  }}
  return table;
}}

/** 可直接传给 client.use() 或 nativeDowngrade.registerDowngraders() 的总打包降级组件。须先 await ready。 */
export function downgradeComponent(): ComponentModule {{
  return {{ component_downgrades: nativeDowngradeTable() }};
}}

/** 全部内置支持默认权重公式/点赞提取的平台名。须先 await ready。 */
export function weightFormulaPlatforms(): string[] {{
  const raw = new TextDecoder().decode(
    callComponentSync("npm:adapters/all:weight_formula_platforms", new Uint8Array(0)),
  );
  return raw ? raw.split("\\n").filter(Boolean) : [];
}}

/** 返回全量平台权重公式与点赞配置表（platform -> PlatformWeightSpec 字节）。须先 await ready。 */
export function weightFormulaTable(): Record<string, Uint8Array> {{
  const table: Record<string, Uint8Array> = {{}};
  for (const platform of weightFormulaPlatforms()) {{
    table[platform] = callComponentSync(`npm:adapters/all:weight_formula:${{platform}}`, new Uint8Array(0));
  }}
  return table;
}}

/** 可直接传给 client.use() 或 weightFormula.registerWeightFormulas() 的总打包权重公式组件。须先 await ready。 */
export function weightFormulaComponent(): ComponentModule {{
  return {{ component_weight_formulas: weightFormulaTable() }};
}}
'''
    return f'''// 自动生成的子路径：{npm_path}
// 总打包的平台降级表与权重公式表（MoonBit DCE 仅保留声明与降级函数，不打包完整适配器解析器）与可用标记。
import * as mb from "{up}moonbit-dist/exports/{npm_path}/api.js";
import type {{ ComponentModule }} from "{up}../npm-shared/src/types.js";

export function available(): boolean {{ return (mb.available?.() as number ?? 0) !== 0; }}
export {{ ready }} from "{up}../npm-shared/src/ready.js";
export {{ normalizeInput, normalizeInputSync }} from "{up}../npm-shared/src/io.js";
export type {{ DanAnyClient, BinaryInput, ComponentModule }} from "{up}../npm-shared/src/types.js";

const allModule = mb as typeof mb & {{
  component_downgrade_platforms?: () => Uint8Array;
  component_downgrade_call?: (platform: Uint8Array, input: Uint8Array) => Uint8Array;
  component_weight_formula_platforms?: () => Uint8Array;
  component_weight_formula_profile?: (platform: Uint8Array) => Uint8Array;
}};

/** 全部内置支持 native 降级的平台名。 */
export function nativeDowngradePlatforms(): string[] {{
  if (!allModule.component_downgrade_platforms) return [];
  const raw = new TextDecoder().decode(allModule.component_downgrade_platforms());
  return raw ? raw.split("\\n").filter(Boolean) : [];
}}

/** 返回全量平台降级函数表（platform -> handler），可直接注入 native-downgrade 插件。 */
export function nativeDowngradeTable(): Record<string, (input: Uint8Array) => Uint8Array> {{
  const table: Record<string, (input: Uint8Array) => Uint8Array> = {{}};
  if (!allModule.component_downgrade_call) return table;
  const enc = new TextEncoder();
  for (const platform of nativeDowngradePlatforms()) {{
    const pBytes = enc.encode(platform);
    table[platform] = (input: Uint8Array) => allModule.component_downgrade_call!(pBytes, input);
  }}
  return table;
}}

/** 可直接传给 client.use() 或 nativeDowngrade.registerDowngraders() 的总打包降级组件。 */
export function downgradeComponent(): ComponentModule {{
  return {{ component_downgrades: nativeDowngradeTable() }};
}}

/** 全部内置支持默认权重公式/点赞提取的平台名。 */
export function weightFormulaPlatforms(): string[] {{
  if (!allModule.component_weight_formula_platforms) return [];
  const raw = new TextDecoder().decode(allModule.component_weight_formula_platforms());
  return raw ? raw.split("\\n").filter(Boolean) : [];
}}

/** 返回全量平台权重公式与点赞配置表（platform -> PlatformWeightSpec 字节），可直接注入 weight-formula 插件。 */
export function weightFormulaTable(): Record<string, Uint8Array> {{
  const table: Record<string, Uint8Array> = {{}};
  if (!allModule.component_weight_formula_profile) return table;
  const enc = new TextEncoder();
  for (const platform of weightFormulaPlatforms()) {{
    const bytes = allModule.component_weight_formula_profile!(enc.encode(platform));
    if (bytes.length > 0) table[platform] = bytes;
  }}
  return table;
}}

/** 可直接传给 client.use() 或 weightFormula.registerWeightFormulas() 的总打包权重公式组件。 */
export function weightFormulaComponent(): ComponentModule {{
  return {{ component_weight_formulas: weightFormulaTable() }};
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


SHORT_FORMAT_OVERRIDES = {
    "dan_any.adapter.bili-pb-bstar": "bili.pb.bstar",
    "dan_any.adapter.bili-json-up": "bili.json.up",
    "dan_any.adapter.bili-pb-command": "bili.pb.command",
    "dan_any.adapter.danuni-v2-json": "danuni.v2.json",
    "dan_any.adapter.danuni-v2-pb": "danuni.v2.binpb",
    "dan_any.adapter.danuni-v3-bundle": "danuni.v3.bundle",
}


def resolve_short_format(entry):
    return SHORT_FORMAT_OVERRIDES.get(
        entry["id"],
        entry["npmPath"].removeprefix("adapters/").replace("/", "."),
    )


def resolve_payload_kind(entry):
    mimes = entry.get("mimes", [])
    if "application/json" in mimes:
        return "json"
    if "application/xml" in mimes or "text/xml" in mimes:
        return "xml"
    if any(m.startswith("text/") for m in mimes):
        return "text"
    return "binary"


def catalog_ts(entries, plugins, wasm):
    """adapters/catalog：结构化 adapter 展示元数据、短格式名、载荷分类与配置能力。"""
    up = pkg_up("adapters/catalog")
    ready_import = (
        f'import {{ ready }} from "{ts_up("adapters/catalog")}full-loader.js";'
        if wasm
        else f'import {{ ready }} from "{up}../npm-shared/src/ready.js";'
    )
    lines = "\n".join(
        "  " + json.dumps({
            "npmPath": r["npmPath"],
            "adapterId": r["id"],
            "shortFormat": resolve_short_format(r),
            "payloadKind": resolve_payload_kind(r),
            "primaryExtension": (r["extensions"][0] if r.get("extensions") else ".bin"),
            "primaryMime": (r["mimes"][0] if r.get("mimes") else "application/octet-stream"),
            "displayName": r["displayName"],
            "extensions": r["extensions"],
            "mimes": r["mimes"],
            "canExport": r["canExport"],
            "importOptions": r["importOptions"],
            "exportOptions": r["exportOptions"],
        }, ensure_ascii=False) + "," for r in entries
    )
    plugin_lines = "\n".join(
        "  " + json.dumps({
            "npmPath": p,
            "pluginId": plugin_id(p),
            "slug": p.removeprefix("plugins/"),
        }, ensure_ascii=False) + "," for p in plugins
    )
    pkg = "WASM" if wasm else "JS"
    return f'''// 自动生成的 adapters/catalog 子路径（{pkg} 包）：adapter 与 plugin 展示元数据及配置能力。
// 来源：scripts/packages-manifest.json（与 CLI `adapter --list` 交叉校验一致）。
{ready_import}

export {{ ready }};

export type AdapterPayloadKind = "json" | "xml" | "text" | "binary";

export interface AdapterOptionCapability {{
  /** 对应 proto 消息全名（空字符串表示不支持配置），如 "dan_any.v3.AdapterImportOptions" / "dan_any.v3.AssOptions"。 */
  schema: string;
  /** 支持的规范字段名（snake_case，对齐 proto 与 CLI --param）。 */
  fields: string[];
  /** 可选平台别名：规范字段名 → 别名列表，如 {{ media_id: ["episode_id", "epid"] }}。 */
  aliases?: Record<string, string[]>;
}}

export interface AdapterCatalogEntry {{
  /** npm 子路径（不含前导 ./），如 "adapters/bili/xml"。 */
  npmPath: string;
  /** 适配器 id，如 "dan_any.adapter.bili-xml"。 */
  adapterId: string;
  /** 规范短格式名，如 "bili.xml"、"ddplay.json"、"danuni.v3.bundle"。 */
  shortFormat: string;
  /** 载荷大类（json / xml / text / binary）。 */
  payloadKind: AdapterPayloadKind;
  /** 主扩展名，如 ".xml"、".json"、".pb"。 */
  primaryExtension: string;
  /** 主 MIME 类型。 */
  primaryMime: string;
  displayName: string;
  extensions: string[];
  mimes: string[];
  canExport: boolean;
  importOptions: AdapterOptionCapability;
  exportOptions: AdapterOptionCapability;
}}

export interface PluginCatalogEntry {{
  npmPath: string;
  pluginId: string;
  slug: string;
}}

/** 历史短格式别名 → 规范 shortFormat。 */
export const FORMAT_ALIASES: Readonly<Record<string, string>> = {{
  "danuni.json": "danuni.v2.json",
  "danuni.binpb": "danuni.v2.binpb",
  "ass": "generic.ass",
  "xml": "bili.xml",
}};

/** 全部 adapter 的展示元数据与配置能力（与 manifest 一一对应）。 */
export const adapterCatalog: AdapterCatalogEntry[] = [
{lines}
];

/** 全部内置插件元数据。 */
export const pluginCatalog: PluginCatalogEntry[] = [
{plugin_lines}
];

const BY_KEY = new Map<string, AdapterCatalogEntry>();
for (const entry of adapterCatalog) {{
  BY_KEY.set(entry.adapterId, entry);
  BY_KEY.set(entry.shortFormat, entry);
  BY_KEY.set(entry.npmPath, entry);
  const slug = entry.adapterId.replace(/^dan_any\\.adapter\\./, "");
  BY_KEY.set(slug, entry);
}}

/** 按完整 adapterId、slug、shortFormat、别名或 npmPath 解析目录条目。 */
export function resolveAdapterEntry(idOrFormat: string): AdapterCatalogEntry | undefined {{
  const key = idOrFormat.trim().toLowerCase();
  const canonical = FORMAT_ALIASES[key] ?? key;
  return BY_KEY.get(canonical);
}}
'''


def lazy_ts(entries, plugins, wasm):
    """lazy：按需动态加载适配器与插件子路径（静态可分析 dynamic import，保留 tree-shaking）。"""
    up = pkg_up("lazy")
    ready_import = (
        f'import {{ ready }} from "{ts_up("lazy")}full-loader.js";'
        if wasm
        else f'import {{ ready }} from "{up}../npm-shared/src/ready.js";'
    )
    adapter_entries = "\n".join(
        f'  "{r["id"]}": () => import("../{r["npmPath"]}/index.js") as Promise<LazyAdapterModule>,'
        for r in entries
    )
    plugin_entries = "\n".join(
        f'  "{plugin_id(p)}": () => import("../{p}/index.js") as Promise<LazyPluginModule>,'
        for p in plugins
    )
    pkg = "WASM" if wasm else "JS"
    return f'''// 自动生成的 lazy 子路径（{pkg} 包）：按需动态加载适配器与插件，避免下游手写加载表。
import type {{ ComponentModule }} from "{up}../npm-shared/src/types.js";
import {{ adapterCatalog, resolveAdapterEntry }} from "../adapters/catalog/index.js";
{ready_import}

export {{ ready }};

export interface LazyAdapterModule {{
  readonly component: ComponentModule;
  readonly ready: Promise<void>;
}}

export interface LazyPluginModule {{
  readonly PLUGIN_ID: string;
  readonly component: ComponentModule;
  readonly ready: Promise<void>;
}}

export const ADAPTER_LOADERS: Readonly<Record<string, () => Promise<LazyAdapterModule>>> = {{
{adapter_entries}
}};

export const PLUGIN_LOADERS: Readonly<Record<string, () => Promise<LazyPluginModule>>> = {{
{plugin_entries}
}};

/** 按 adapterId / slug / shortFormat 按需加载单个适配器模块。 */
export async function loadAdapter(idOrFormat: string): Promise<LazyAdapterModule> {{
  const entry = resolveAdapterEntry(idOrFormat);
  const id = entry?.adapterId ?? (idOrFormat.startsWith("dan_any.adapter.") ? idOrFormat : `dan_any.adapter.${{idOrFormat}}`);
  const loader = ADAPTER_LOADERS[id];
  if (!loader) throw new Error(`dan-any: unknown adapter: ${{idOrFormat}}`);
  const mod = await loader();
  await mod.ready;
  return mod;
}}

/** 按 pluginId / slug 按需加载单个插件模块。 */
export async function loadPlugin(idOrSlug: string): Promise<LazyPluginModule> {{
  const id = idOrSlug.startsWith("dan_any.plugin.") ? idOrSlug : `dan_any.plugin.${{idOrSlug}}`;
  const loader = PLUGIN_LOADERS[id];
  if (!loader) throw new Error(`dan-any: unknown plugin: ${{idOrSlug}}`);
  const mod = await loader();
  await mod.ready;
  return mod;
}}

/** 按文件名扩展名筛选需要预加载检测的适配器 ID 列表（无匹配时返回全部）。 */
export function selectAdapterIdsForFilename(filename = ""): string[] {{
  const clean = filename.toLowerCase().replace(/\\.(?:gz|zz|z|br)$/, "");
  const matched = adapterCatalog.filter((entry) =>
    entry.extensions.some((ext) => ext && clean.endsWith(ext.toLowerCase())),
  );
  return (matched.length > 0 ? matched : adapterCatalog).map((e) => e.adapterId);
}}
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


LITE_PLUGIN_NAMES = load_manifest()[0]["litePlugins"]


def sync_package_exports(core, plugins, adapters, all_entry):
    """由 manifest 确定性更新两个 package.json 的 exports 字段。"""
    paths = list(core) + list(plugins) + [all_entry] + list(adapters)
    for target in ("js", "wasm"):
        path = ROOT / "bindings" / target / "package.json"
        pkg = json.loads(path.read_text(encoding="utf-8"))
        exports = {
            ".": "./dist/index.js",
            "./lite": "./dist/lite.js",
            "./runtime": "./dist/runtime.js",
            "./package.json": "./package.json",
            "./gen/*": "./dist/gen/*",
        }
        if target == "wasm":
            exports["./init"] = "./dist/index.js"
        exports["./plugins/all"] = "./dist/exports/plugins/all/index.js"
        exports["./adapters/catalog"] = "./dist/exports/adapters/catalog/index.js"
        exports["./lazy"] = "./dist/exports/lazy/index.js"
        exports["./lite/all"] = "./dist/exports/lite/all/index.js"
        exports["./lite/adapters/all"] = "./dist/exports/lite/adapters/all/index.js"
        exports["./lite/plugins/all"] = "./dist/exports/lite/plugins/all/index.js"
        for item in paths:
            exports["./" + item] = "./dist/exports/" + item + "/index.js"
        for item in adapters:
            lp = "lite/" + item
            exports["./" + lp] = "./dist/exports/" + lp + "/index.js"
        for name in LITE_PLUGIN_NAMES:
            lp = "lite/plugins/" + name
            exports["./" + lp] = "./dist/exports/" + lp + "/index.js"
        if pkg["exports"] != exports:
            pkg["exports"] = exports
            path.write_text(json.dumps(pkg, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")


def write(pkg, npm_path, content):
    d = ROOT / "bindings" / pkg / "src" / "ts" / "exports" / npm_path
    d.mkdir(parents=True, exist_ok=True)
    (d / "index.ts").write_text(content, encoding="utf-8")


def lite_adapter_js_ts(entry):
    npm_path = "lite/" + entry["npmPath"]
    aid = entry["id"]
    slug = aid.removeprefix("dan_any.adapter.")
    snake = slug.replace("-", "_")
    is_json = slug.endswith("-json") or slug == "bili-json-up"
    can_export = bool(entry.get("canExport"))
    up = pkg_up(npm_path)
    lines = [
        f"// Auto-generated JS Lite adapter subpath: {aid}",
        f'import * as mb from "{up}moonbit-dist/lite/api.js";',
        "import {",
        "  encodeLiteExportOptions,",
        "  isLiteColumns,",
        "  toLiteBytes,",
        "  type LiteAdapterModule,",
        "  type LiteColumns,",
        "  type LiteExportOptions,",
        "  type LiteExporterModule,",
        "  type LiteImportOptions,",
        "  type LiteInput,",
        "  type LiteRecord,",
        "  type LiteUseModule,",
        f'}} from "{up}../npm-shared/src/lite.js";',
        "",
        f'export const ADAPTER_ID = "{aid}";',
        "export function readyLite(): Promise<void> { return Promise.resolve(); }",
        "",
        "export function importLiteSync(input: LiteInput, options?: LiteImportOptions): LiteRecord[] {",
        f"  return mb.js_lite_adapter_{snake}(toLiteBytes(input), options?.allowLossyReimport === true) as LiteRecord[];",
        "}",
        "export async function importLite(input: LiteInput, options?: LiteImportOptions): Promise<LiteRecord[]> {",
        "  return importLiteSync(input, options);",
        "}",
    ]
    if is_json:
        lines += [
            "export function importLiteObjectSync(parsed: unknown, options?: LiteImportOptions): LiteRecord[] {",
            "  if (parsed === null || parsed === undefined) return [];",
            '  if (typeof parsed === "string") return importLiteSync(parsed, options);',
            f"  return mb.js_lite_adapter_{snake}_obj(parsed, options?.allowLossyReimport === true) as LiteRecord[];",
            "}",
            "export async function importLiteObject(parsed: unknown, options?: LiteImportOptions): Promise<LiteRecord[]> {",
            "  return importLiteObjectSync(parsed, options);",
            "}",
        ]
    lines += [
        "export const adapter: LiteAdapterModule = /*@__PURE__*/ Object.freeze({",
        '  kind: "adapter",',
        "  id: ADAPTER_ID,",
        f"  importBytes: (bytes, allowLossy) => mb.js_lite_adapter_{snake}(bytes, allowLossy) as LiteRecord[],",
        *([f"  importObject: (parsed, allowLossy) => mb.js_lite_adapter_{snake}_obj(parsed, allowLossy) as LiteRecord[],"] if is_json else []),
        "});",
    ]
    if can_export:
        lines += [
            "const textDecoder = /*@__PURE__*/ new TextDecoder();",
            "export function exportLiteSync(input: readonly LiteRecord[] | LiteColumns, options?: LiteExportOptions): Uint8Array {",
            "  const recs = isLiteColumns(input) ? input.toRecords() : input;",
            f"  return mb.js_lite_exporter_{snake}(recs, encodeLiteExportOptions(options)) as Uint8Array;",
            "}",
            "export async function exportLite(input: readonly LiteRecord[] | LiteColumns, options?: LiteExportOptions): Promise<Uint8Array> {",
            "  return exportLiteSync(input, options);",
            "}",
            "export function exportLiteTextSync(input: readonly LiteRecord[] | LiteColumns, options?: LiteExportOptions): string {",
            "  return textDecoder.decode(exportLiteSync(input, options));",
            "}",
            "export async function exportLiteText(input: readonly LiteRecord[] | LiteColumns, options?: LiteExportOptions): Promise<string> {",
            "  return exportLiteTextSync(input, options);",
            "}",
            "export const exporter: LiteExporterModule = /*@__PURE__*/ Object.freeze({",
            '  kind: "exporter",',
            "  id: ADAPTER_ID,",
            f"  exportRecords: (records, optsBytes) => mb.js_lite_exporter_{snake}(records, optsBytes) as Uint8Array,",
            "});",
            "export const component: readonly LiteUseModule[] = /*@__PURE__*/ Object.freeze([adapter, exporter]);",
        ]
    else:
        lines += [
            "export const component: LiteAdapterModule = adapter;",
        ]
    lines.append("")
    return "\n".join(lines)


def lite_adapter_wasm_ts(entry):
    npm_path = "lite/" + entry["npmPath"]
    aid = entry["id"]
    slug = aid.removeprefix("dan_any.adapter.")
    is_json = slug.endswith("-json") or slug == "bili-json-up"
    can_export = bool(entry.get("canExport"))
    up = pkg_up(npm_path)
    tup = ts_up(npm_path)
    lines = [
        f"// Auto-generated WASM Lite adapter subpath: {aid}",
        "import {",
        "  exportLite as exportLiteAll,",
        "  exportLiteText as exportLiteTextAll,",
        "  importLite as importLiteAll,",
        "  importLiteObject as importLiteObjectAll,",
        "  readyLite,",
        "  type LiteWasmOptions,",
        f'}} from "{tup}lite.js";',
        "import type {",
        "  LiteColumns,",
        "  LiteExportOptions,",
        "  LiteImportOptions,",
        "  LiteInput,",
        "  LiteNoopModule,",
        "  LiteRecord,",
        "  LiteUseModule,",
        f'}} from "{up}../npm-shared/src/lite.js";',
        "",
        f'export const ADAPTER_ID = "{aid}";',
        "export { readyLite };",
        "export function importLite(input: LiteInput, options?: LiteImportOptions & LiteWasmOptions): Promise<LiteRecord[]> {",
        "  return importLiteAll(input, ADAPTER_ID, options);",
        "}",
    ]
    if is_json:
        lines += [
            "export function importLiteObject(parsed: unknown, options?: LiteImportOptions & LiteWasmOptions): Promise<LiteRecord[]> {",
            "  return importLiteObjectAll(parsed, ADAPTER_ID, options);",
            "}",
        ]
    lines += [
        'export const adapter: LiteNoopModule = /*@__PURE__*/ Object.freeze({ kind: "noop", id: ADAPTER_ID });',
    ]
    if can_export:
        lines += [
            "export function exportLite(input: readonly LiteRecord[] | LiteColumns, options?: LiteExportOptions & LiteWasmOptions): Promise<Uint8Array> {",
            "  return exportLiteAll(input, ADAPTER_ID, options);",
            "}",
            "export function exportLiteText(input: readonly LiteRecord[] | LiteColumns, options?: LiteExportOptions & LiteWasmOptions): Promise<string> {",
            "  return exportLiteTextAll(input, ADAPTER_ID, options);",
            "}",
            'export const exporter: LiteNoopModule = /*@__PURE__*/ Object.freeze({ kind: "noop", id: `${ADAPTER_ID}:export` });',
            "export const component: readonly LiteUseModule[] = /*@__PURE__*/ Object.freeze([adapter, exporter]);",
        ]
    else:
        lines += [
            "export const component: LiteNoopModule = adapter;",
        ]
    lines.append("")
    return "\n".join(lines)


def lite_native_downgrade_ts():
    up = pkg_up("lite/plugins/native-downgrade")
    return f"""// Auto-generated Lite native-downgrade plugin: shared, zero Full/MoonBit dependencies.
import {{ liteNativeDowngradePlugin }} from "{up}../npm-shared/src/lite.js";
export {{ nativeDowngradeLite, nativeDowngradeLiteSync, type LiteNativeDowngradeOptions, type LiteNativeDowngradeReport }} from "{up}../npm-shared/src/lite.js";
export const PLUGIN_ID = "dan_any.plugin.native-downgrade";
export const plugin = liteNativeDowngradePlugin;
export const component = plugin;
"""


def lite_plugin_js_ts(name):
    if name == "native-downgrade":
        return lite_native_downgrade_ts()
    npm_path = f"lite/plugins/{name}"
    pid = f"dan_any.plugin.{name}"
    up = pkg_up(npm_path)
    standalone = name in ("script-convert", "watermark")
    mb_import = f'{up}moonbit-dist/exports/{npm_path}/api.js' if standalone else f'{up}moonbit-dist/lite/api.js'
    header = [
        f"// Auto-generated JS Lite plugin subpath: {pid}",
        f'import * as mb from "{mb_import}";',
        "import {",
        "  encodeLiteAnalyticsOptions,",
        "  encodeLiteScriptConvertCustom,",
        "  isLiteColumns,",
        "  normalizeWatermarkInjectConfig,",
        "  parseLiteAlignEstimates,",
        "  parseLiteAnalyticsReport,",
        "  parseLiteContentStatsReport,",
        "  parseLiteCurateReport,",
        "  parseLiteDailyHeatmapReport,",
        "  parseLiteFieldStatsReport,",
        "  parseLiteFindPeakReport,",
        "  parseLiteHeatmapReport,",
        "  parseLiteProcessReport,",
        "  parseLiteWatermarkReport,",
        "  type LiteAlignBatchesResult,",
        "  type LiteAlignOptions,",
        "  type LiteAnalyticsMethod,",
        "  type LiteAnalyticsOptions,",
        "  type LiteAnalyticsReportFor,",
        "  type LiteColumns,",
        "  type LiteContentStatsReport,",
        "  type LiteCurateOptions,",
        "  type LiteCurateResult,",
        "  type LiteDailyHeatmapReport,",
        "  type LiteFieldStatsReport,",
        "  type LiteHeatmapPoint,",
        "  type LiteHeatmapReport,",
        "  type LitePluginModule,",
        "  type LiteProcessOptions,",
        "  type LiteProcessReport,",
        "  type LiteProcessResult,",
        "  type LiteRecord,",
        "  type LiteScriptConvertOptions,",
        "  type LiteWatermarkVerifyOptions,",
        "  type LiteWatermarkVerifyReport,",
        f'}} from "{up}../npm-shared/src/lite.js";',
        "",
        f'export const PLUGIN_ID = "{pid}";',
        "export function readyLite(): Promise<void> { return Promise.resolve(); }",
        "function toRecs(input: readonly LiteRecord[] | LiteColumns): readonly LiteRecord[] {",
        "  return isLiteColumns(input) ? input.toRecords() : input;",
        "}",
        "",
    ]
    if name == "analytics":
        body = [
            "function analyticsJson(input: readonly LiteRecord[] | LiteColumns, method: LiteAnalyticsMethod, options?: LiteAnalyticsOptions): string {",
            "  return mb.js_lite_analytics_records(toRecs(input), method, encodeLiteAnalyticsOptions(options));",
            "}",
            "export function analyticsLiteSync<M extends LiteAnalyticsMethod>(input: readonly LiteRecord[] | LiteColumns, method: M, options?: LiteAnalyticsOptions): LiteAnalyticsReportFor<M> {",
            "  return parseLiteAnalyticsReport(method, analyticsJson(input, method, options));",
            "}",
            "export async function analyticsLite<M extends LiteAnalyticsMethod>(input: readonly LiteRecord[] | LiteColumns, method: M, options?: LiteAnalyticsOptions): Promise<LiteAnalyticsReportFor<M>> {",
            "  return analyticsLiteSync(input, method, options);",
            "}",
            'export function heatmapLiteSync(input: readonly LiteRecord[] | LiteColumns, options?: LiteAnalyticsOptions): LiteHeatmapReport { return parseLiteHeatmapReport(analyticsJson(input, "heatmap", options)); }',
            "export async function heatmapLite(input: readonly LiteRecord[] | LiteColumns, options?: LiteAnalyticsOptions): Promise<LiteHeatmapReport> { return heatmapLiteSync(input, options); }",
            'export function findPeakLiteSync(input: readonly LiteRecord[] | LiteColumns, options?: LiteAnalyticsOptions): LiteHeatmapPoint { return parseLiteFindPeakReport(analyticsJson(input, "find_peak", options)); }',
            "export async function findPeakLite(input: readonly LiteRecord[] | LiteColumns, options?: LiteAnalyticsOptions): Promise<LiteHeatmapPoint> { return findPeakLiteSync(input, options); }",
            'export function contentStatsLiteSync(input: readonly LiteRecord[] | LiteColumns, options?: LiteAnalyticsOptions): LiteContentStatsReport { return parseLiteContentStatsReport(analyticsJson(input, "content_stats", options)); }',
            "export async function contentStatsLite(input: readonly LiteRecord[] | LiteColumns, options?: LiteAnalyticsOptions): Promise<LiteContentStatsReport> { return contentStatsLiteSync(input, options); }",
            'export function fieldStatsLiteSync(input: readonly LiteRecord[] | LiteColumns, options?: LiteAnalyticsOptions): LiteFieldStatsReport { return parseLiteFieldStatsReport(analyticsJson(input, "field_stats", options)); }',
            "export async function fieldStatsLite(input: readonly LiteRecord[] | LiteColumns, options?: LiteAnalyticsOptions): Promise<LiteFieldStatsReport> { return fieldStatsLiteSync(input, options); }",
            'export function dailyHeatmapLiteSync(input: readonly LiteRecord[] | LiteColumns, options?: LiteAnalyticsOptions): LiteDailyHeatmapReport { return parseLiteDailyHeatmapReport(analyticsJson(input, "daily_heatmap", options)); }',
            "export async function dailyHeatmapLite(input: readonly LiteRecord[] | LiteColumns, options?: LiteAnalyticsOptions): Promise<LiteDailyHeatmapReport> { return dailyHeatmapLiteSync(input, options); }",
            "export const plugin: LitePluginModule = /*@__PURE__*/ Object.freeze({",
            '  kind: "plugin",',
            "  id: PLUGIN_ID,",
            "  invoke: (method, config, input) => {",
            '    if (method !== "heatmap" && method !== "find_peak" && method !== "content_stats" && method !== "field_stats" && method !== "daily_heatmap") {',
            "      throw new Error(`dan-any lite: unknown analytics method '${method}'`);",
            "    }",
            "    return { report: analyticsLiteSync(input as readonly LiteRecord[] | LiteColumns, method as LiteAnalyticsMethod, config as LiteAnalyticsOptions | undefined) };",
            "  },",
            "});",
            "export const component: LitePluginModule = plugin;",
        ]
    elif name == "curation":
        body = [
            "function toBatches(batches: readonly (readonly LiteRecord[] | LiteColumns)[]): (readonly LiteRecord[])[] {",
            "  return batches.map((b) => (isLiteColumns(b) ? b.toRecords() : b));",
            "}",
            "export function alignBatchesLiteSync(batches: readonly (readonly LiteRecord[] | LiteColumns)[], options?: LiteAlignOptions): LiteAlignBatchesResult<LiteRecord[][]> {",
            "  const [aligned, json] = mb.js_lite_align_batches_records(toBatches(batches), options ?? null) as [LiteRecord[][], string];",
            "  return { batches: aligned, estimates: json.length > 0 ? parseLiteAlignEstimates(json) : [] };",
            "}",
            "export async function alignBatchesLite(batches: readonly (readonly LiteRecord[] | LiteColumns)[], options?: LiteAlignOptions): Promise<LiteAlignBatchesResult<LiteRecord[][]>> { return alignBatchesLiteSync(batches, options); }",
            "export function alignAndMergeLiteSync(batches: readonly (readonly LiteRecord[] | LiteColumns)[], options?: LiteAlignOptions): LiteRecord[] {",
            "  return mb.js_lite_align_merge_records(toBatches(batches), options ?? null) as LiteRecord[];",
            "}",
            "export async function alignAndMergeLite(batches: readonly (readonly LiteRecord[] | LiteColumns)[], options?: LiteAlignOptions): Promise<LiteRecord[]> { return alignAndMergeLiteSync(batches, options); }",
            "export function curateLiteSync(batches: readonly (readonly LiteRecord[] | LiteColumns)[], options?: LiteCurateOptions): LiteCurateResult {",
            "  const tol = Math.max(0, Math.min(0xffffffff, Math.trunc(options?.timeToleranceMs ?? 0))) >>> 0;",
            "  const [resBatches, json] = mb.js_lite_curate_batches_records(toBatches(batches), options ?? null, tol, options?.applyAlignment === true) as [LiteRecord[][], string];",
            "  return { batches: resBatches, report: parseLiteCurateReport(json) };",
            "}",
            "export async function curateLite(batches: readonly (readonly LiteRecord[] | LiteColumns)[], options?: LiteCurateOptions): Promise<LiteCurateResult> { return curateLiteSync(batches, options); }",
            "export const plugin: LitePluginModule = /*@__PURE__*/ Object.freeze({",
            '  kind: "plugin",',
            "  id: PLUGIN_ID,",
            "  invoke: (method, config, input) => {",
            "    const batches = input as readonly (readonly LiteRecord[] | LiteColumns)[];",
            '    if (method === "align" || method === "estimate_offset") {',
            "      const res = alignBatchesLiteSync(batches, config as LiteAlignOptions | undefined);",
            "      return { batches: res.batches, report: res.estimates };",
            "    }",
            '    if (method === "align_and_merge") return { records: alignAndMergeLiteSync(batches, config as LiteAlignOptions | undefined) };',
            '    if (method === "curate") {',
            "      const res = curateLiteSync(batches, config as LiteCurateOptions | undefined);",
            "      return { batches: res.batches, report: res.report };",
            "    }",
            "    throw new Error(`dan-any lite: unknown curation method '${method}'`);",
            "  },",
            "});",
            "export const component: LitePluginModule = plugin;",
        ]
    elif name == "detaolu":
        body = [
            "export function detaoluLiteSync(input: readonly LiteRecord[] | LiteColumns, options?: LiteProcessOptions): LiteProcessResult<LiteRecord[]> {",
            "  const [records, reportJson] = mb.js_lite_detaolu_records(toRecs(input), options ?? null) as [LiteRecord[], string];",
            "  return { records, report: parseLiteProcessReport(reportJson) };",
            "}",
            "export async function detaoluLite(input: readonly LiteRecord[] | LiteColumns, options?: LiteProcessOptions): Promise<LiteProcessResult<LiteRecord[]>> { return detaoluLiteSync(input, options); }",
            "export const plugin: LitePluginModule = /*@__PURE__*/ Object.freeze({",
            '  kind: "plugin",',
            "  id: PLUGIN_ID,",
            "  invoke: (method, config, input) => {",
            "    if (method !== \"apply\") throw new Error(`dan-any lite: unknown method '${method}' for ${PLUGIN_ID}`);",
            "    return detaoluLiteSync(input as readonly LiteRecord[] | LiteColumns, config as LiteProcessOptions | undefined);",
            "  },",
            "});",
            "export const component: LitePluginModule = plugin;",
        ]
    elif name == "timeline":
        body = [
            "export function timelineLiteSync(input: readonly LiteRecord[] | LiteColumns, options?: LiteProcessOptions): LiteProcessResult<LiteRecord[]> {",
            "  const [records, reportJson] = mb.js_lite_timeline_records(toRecs(input), options ?? null) as [LiteRecord[], string];",
            "  return { records, report: parseLiteProcessReport(reportJson) };",
            "}",
            "export async function timelineLite(input: readonly LiteRecord[] | LiteColumns, options?: LiteProcessOptions): Promise<LiteProcessResult<LiteRecord[]>> { return timelineLiteSync(input, options); }",
            "export const plugin: LitePluginModule = /*@__PURE__*/ Object.freeze({",
            '  kind: "plugin",',
            "  id: PLUGIN_ID,",
            "  invoke: (method, config, input) => {",
            "    if (method !== \"apply\") throw new Error(`dan-any lite: unknown method '${method}' for ${PLUGIN_ID}`);",
            "    return timelineLiteSync(input as readonly LiteRecord[] | LiteColumns, config as LiteProcessOptions | undefined);",
            "  },",
            "});",
            "export const component: LitePluginModule = plugin;",
        ]
    elif name == "transform":
        body = [
            "export function transformLiteSync(input: readonly LiteRecord[] | LiteColumns, options?: LiteProcessOptions): LiteProcessResult<LiteRecord[]> {",
            "  const [records, reportJson] = mb.js_lite_transform_records(toRecs(input), options ?? null) as [LiteRecord[], string];",
            "  return { records, report: parseLiteProcessReport(reportJson) };",
            "}",
            "export async function transformLite(input: readonly LiteRecord[] | LiteColumns, options?: LiteProcessOptions): Promise<LiteProcessResult<LiteRecord[]>> { return transformLiteSync(input, options); }",
            "export const plugin: LitePluginModule = /*@__PURE__*/ Object.freeze({",
            '  kind: "plugin",',
            "  id: PLUGIN_ID,",
            "  invoke: (method, config, input) => {",
            "    if (method !== \"apply\") throw new Error(`dan-any lite: unknown method '${method}' for ${PLUGIN_ID}`);",
            "    return transformLiteSync(input as readonly LiteRecord[] | LiteColumns, config as LiteProcessOptions | undefined);",
            "  },",
            "});",
            "export const component: LitePluginModule = plugin;",
        ]
    elif name == "script-convert":
        body = [
            "function mkScriptReport(inputCount: number, scriptConverted: number, outputCount: number): LiteProcessReport {",
            "  return { inputCount, timelineKeptCount: inputCount, scriptConverted, filteredCount: inputCount, groupedCount: inputCount, outputCount, sampledDropped: 0, placementFolded: 0, colorChanged: 0, gradientChanged: 0, likeBadgesApplied: 0, watermarksInjected: 0, blacklistHits: [], invalidPatterns: [] };",
            "}",
            "export function convertScriptTextLiteSync(text: string, options: LiteScriptConvertOptions): string {",
            "  return mb.convert_script_text(text, options.direction, encodeLiteScriptConvertCustom(options.customEntries ?? []), options.regional === true);",
            "}",
            "export async function convertScriptTextLite(text: string, options: LiteScriptConvertOptions): Promise<string> { return convertScriptTextLiteSync(text, options); }",
            "export function convertScriptLiteWithReportSync(input: readonly LiteRecord[] | LiteColumns, options: LiteScriptConvertOptions): LiteProcessResult<LiteRecord[]> {",
            "  const recs = toRecs(input);",
            "  const [records, converted] = mb.convert_script_records(recs, options) as [LiteRecord[], number];",
            "  return { records, report: mkScriptReport(recs.length, converted, records.length) };",
            "}",
            "export function convertScriptLiteSync(input: readonly LiteRecord[] | LiteColumns, options: LiteScriptConvertOptions): LiteRecord[] {",
            "  return convertScriptLiteWithReportSync(input, options).records;",
            "}",
            "export async function convertScriptLite(input: readonly LiteRecord[] | LiteColumns, options: LiteScriptConvertOptions): Promise<LiteRecord[]> { return convertScriptLiteSync(input, options); }",
            "export const plugin: LitePluginModule = /*@__PURE__*/ Object.freeze({",
            '  kind: "plugin",',
            "  id: PLUGIN_ID,",
            "  invoke: (method, config, input) => {",
            '    const opts = (config ?? { direction: "simplified" }) as unknown as LiteScriptConvertOptions;',
            '    if (method === "convert_text" || typeof input === "string") return { text: convertScriptTextLiteSync(String(input), opts) };',
            "    if (method !== \"apply\") throw new Error(`dan-any lite: unknown script-convert method '${method}'`);",
            "    return convertScriptLiteWithReportSync(input as readonly LiteRecord[] | LiteColumns, opts);",
            "  },",
            "});",
            "export const component: LitePluginModule = plugin;",
        ]
    elif name == "watermark":
        body = [
            "function mkWatermarkReport(inputCount: number, watermarksInjected: number, outputCount: number): LiteProcessReport {",
            "  return { inputCount, timelineKeptCount: inputCount, scriptConverted: 0, filteredCount: inputCount, groupedCount: inputCount, outputCount, sampledDropped: 0, placementFolded: 0, colorChanged: 0, gradientChanged: 0, likeBadgesApplied: 0, watermarksInjected, blacklistHits: [], invalidPatterns: [] };",
            "}",
            "export function injectWatermarkLiteSync(input: readonly LiteRecord[] | LiteColumns, options?: LiteProcessOptions): LiteProcessResult<LiteRecord[]> {",
            "  const recs = toRecs(input);",
            "  const [records, injected] = mb.inject_watermark_records(recs, options ?? null) as [LiteRecord[], number];",
            "  return { records, report: mkWatermarkReport(recs.length, injected, records.length) };",
            "}",
            "export async function injectWatermarkLite(input: readonly LiteRecord[] | LiteColumns, options?: LiteProcessOptions): Promise<LiteProcessResult<LiteRecord[]>> { return injectWatermarkLiteSync(input, options); }",
            "export function verifyWatermarkLiteSync(input: readonly LiteRecord[] | LiteColumns, secret: string, expectedResourceKey?: string): LiteWatermarkVerifyReport {",
            '  return parseLiteWatermarkReport(mb.verify_watermark_records(toRecs(input), secret, expectedResourceKey ?? ""));',
            "}",
            "export async function verifyWatermarkLite(input: readonly LiteRecord[] | LiteColumns, secret: string, expectedResourceKey?: string): Promise<LiteWatermarkVerifyReport> { return verifyWatermarkLiteSync(input, secret, expectedResourceKey); }",
            "export function stripWatermarkLiteSync(input: readonly LiteRecord[] | LiteColumns): LiteRecord[] {",
            "  return mb.strip_watermark_records(toRecs(input)) as LiteRecord[];",
            "}",
            "export async function stripWatermarkLite(input: readonly LiteRecord[] | LiteColumns): Promise<LiteRecord[]> { return stripWatermarkLiteSync(input); }",
            "export const plugin: LitePluginModule = /*@__PURE__*/ Object.freeze({",
            '  kind: "plugin",',
            "  id: PLUGIN_ID,",
            "  invoke: (method, config, input) => {",
            "    const recs = input as readonly LiteRecord[] | LiteColumns;",
            '    if (method === "inject" || method === "apply") return injectWatermarkLiteSync(recs, normalizeWatermarkInjectConfig(config));',
            '    if (method === "verify") {',
            "      const vc = (config ?? {}) as unknown as LiteWatermarkVerifyOptions;",
            '      return { report: verifyWatermarkLiteSync(recs, vc.secret ?? "", vc.expectedResourceKey) };',
            "    }",
            '    if (method === "strip") return { records: stripWatermarkLiteSync(recs) };',
            "    throw new Error(`dan-any lite: unknown watermark method '${method}'`);",
            "  },",
            "});",
            "export const component: LitePluginModule = plugin;",
        ]
    else:
        raise ValueError(f"unknown lite plugin: {name}")
    return "\n".join(header + body + [""])


def lite_plugin_wasm_ts(name):
    if name == "native-downgrade":
        return lite_native_downgrade_ts()
    npm_path = f"lite/plugins/{name}"
    pid = f"dan_any.plugin.{name}"
    up = pkg_up(npm_path)
    tup = ts_up(npm_path)
    reexports = {
        "analytics": "analyticsLite, heatmapLite, findPeakLite, contentStatsLite, fieldStatsLite, dailyHeatmapLite, readyLite",
        "curation": "alignBatchesLite, alignBatchesLiteColumns, alignAndMergeLite, alignAndMergeLiteColumns, curateLite, curateLiteColumns, readyLite",
        "detaolu": "detaoluLite, readyLite",
        "script-convert": "convertScriptLite, convertScriptLiteColumns, convertScriptTextLite, readyLite",
        "timeline": "timelineLite, readyLite",
        "transform": "transformLite, readyLite",
        "watermark": "injectWatermarkLite, verifyWatermarkLite, stripWatermarkLite, readyLite",
    }[name]
    return f"""// Auto-generated WASM Lite plugin subpath: {pid}
import type {{ LiteNoopModule }} from "{up}../npm-shared/src/lite.js";
export {{ {reexports} }} from "{tup}lite.js";

export const PLUGIN_ID = "{pid}";
export const plugin: LiteNoopModule = /*@__PURE__*/ Object.freeze({{ kind: "noop", id: PLUGIN_ID }});
export const component: LiteNoopModule = plugin;
"""


def write_lite_subpaths_ts(adapters_data):
    for entry in adapters_data:
        lp = "lite/" + entry["npmPath"]
        write("js", lp, lite_adapter_js_ts(entry))
        write("wasm", lp, lite_adapter_wasm_ts(entry))
    for name in LITE_PLUGIN_NAMES:
        lp = f"lite/plugins/{name}"
        write("js", lp, lite_plugin_js_ts(name))
        write("wasm", lp, lite_plugin_wasm_ts(name))

    # lite/adapters/all (JS & WASM)
    up_all = pkg_up("lite/adapters/all")
    adapter_ids = [e["id"] for e in adapters_data]
    export_ids = [e["id"] for e in adapters_data if e.get("canExport")]
    js_adapters_all = f"""// Auto-generated JS Lite adapters/all subpath (all 38 adapters + 35 exporters + detector).
import * as liteMbt from "{up_all}moonbit-dist/lite/api.js";
import {{
  decodeLiteSoa,
  encodeLiteExportOptions,
  encodeLiteTranscodeOptions,
  isLiteColumns,
  toLiteBytes,
  type LiteAdapterModule,
  type LiteChunkedOptions,
  type LiteColumns,
  type LiteDetectorModule,
  type LiteExportOptions,
  type LiteExporterModule,
  type LiteImportOptions,
  type LiteInput,
  type LiteRecord,
  type LiteTranscodeOptions,
  type LiteUseModule,
}} from "{up_all}../npm-shared/src/lite.js";

const textDecoder = /*@__PURE__*/ new TextDecoder();
const ADAPTER_IDS = {json.dumps(adapter_ids)} as const;
const EXPORT_IDS = {json.dumps(export_ids)} as const;
const JSON_IDS = new Set(ADAPTER_IDS.filter((id) => id.endsWith("-json") || id.endsWith("bili-json-up")));

function allowLossy(options?: LiteImportOptions): boolean {{
  return options?.allowLossyReimport === true;
}}

export function readyLite(): Promise<void> {{ return Promise.resolve(); }}

export function detectLiteSync(input: LiteInput, options?: LiteImportOptions): string | null {{
  const id = liteMbt.js_lite_detect(toLiteBytes(input), options?.filename ?? "", options?.contentType ?? "");
  return id.length > 0 ? id : null;
}}
export async function detectLite(input: LiteInput, options?: LiteImportOptions): Promise<string | null> {{
  return detectLiteSync(input, options);
}}

export function importLiteColumnsSync(input: LiteInput, adapterId: string, options?: LiteImportOptions): LiteColumns {{
  return decodeLiteSoa(liteMbt.js_lite_import_soa(toLiteBytes(input), adapterId, allowLossy(options)));
}}
export async function importLiteColumns(input: LiteInput, adapterId: string, options?: LiteImportOptions): Promise<LiteColumns> {{
  return importLiteColumnsSync(input, adapterId, options);
}}

export function importLiteSync(input: LiteInput, adapterId: string, options?: LiteImportOptions): LiteRecord[] {{
  return liteMbt.js_lite_import_bytes(toLiteBytes(input), adapterId, allowLossy(options)) as LiteRecord[];
}}
export async function importLite(input: LiteInput, adapterId: string, options?: LiteImportOptions): Promise<LiteRecord[]> {{
  return importLiteSync(input, adapterId, options);
}}

export function importLiteObjectSync(parsed: unknown, adapterId: string, options?: LiteImportOptions): LiteRecord[] {{
  if (parsed === null || parsed === undefined) return [];
  if (typeof parsed === "string") return importLiteSync(parsed, adapterId, options);
  return liteMbt.js_lite_import_object(parsed, adapterId, allowLossy(options)) as LiteRecord[];
}}
export async function importLiteObject(parsed: unknown, adapterId: string, options?: LiteImportOptions): Promise<LiteRecord[]> {{
  return importLiteObjectSync(parsed, adapterId, options);
}}

export async function importLiteChunked(
  input: LiteInput | Record<string, unknown> | unknown[],
  adapterId: string,
  options: LiteChunkedOptions,
): Promise<number> {{
  const chunkSize = Math.max(1, Math.trunc(options.chunkSize ?? 1000));
  if (typeof input === "object" && input !== null && !(input instanceof Uint8Array)) {{
    const obj = input as Record<string, unknown>;
    const topArrKey = Array.isArray(input)
      ? null
      : Array.isArray(obj.barrage_list)
        ? "barrage_list"
        : Array.isArray(obj.comments)
          ? "comments"
          : Array.isArray(obj.danmus)
            ? "danmus"
            : Array.isArray(obj.danmuku) && !("danum" in obj) && !adapterId.includes("vod")
              ? "danmuku"
              : Array.isArray(obj.danmakuList)
                ? "danmakuList"
                : null;
    if (Array.isArray(input)) {{
      const total = input.length;
      let emitted = 0;
      for (let off = 0; off < total; off += chunkSize) {{
        const recs = importLiteObjectSync(input.slice(off, off + chunkSize), adapterId, options);
        emitted += recs.length;
        await options.onChunk(recs, {{ processed: Math.min(off + chunkSize, total), total }});
      }}
      return emitted;
    }}
    if (topArrKey) {{
      const list = obj[topArrKey] as unknown[];
      const total = list.length;
      let emitted = 0;
      for (let off = 0; off < total; off += chunkSize) {{
        const recs = importLiteObjectSync({{ ...obj, [topArrKey]: list.slice(off, off + chunkSize) }}, adapterId, options);
        emitted += recs.length;
        await options.onChunk(recs, {{ processed: Math.min(off + chunkSize, total), total }});
      }}
      return emitted;
    }}
    const all = importLiteObjectSync(input, adapterId, options);
    const total = all.length;
    for (let off = 0; off < total; off += chunkSize) {{
      const slice = all.slice(off, off + chunkSize);
      await options.onChunk(slice, {{ processed: Math.min(off + chunkSize, total), total }});
    }}
    return total;
  }}
  const cols = importLiteColumnsSync(input as LiteInput, adapterId, options);
  const total = cols.count;
  for (let off = 0; off < total; off += chunkSize) {{
    const end = Math.min(off + chunkSize, total);
    await options.onChunk(cols.sliceRecords(off, end), {{ processed: end, total }});
  }}
  return total;
}}

export function exportLiteSync(input: readonly LiteRecord[] | LiteColumns, targetAdapterId: string, options?: LiteExportOptions): Uint8Array {{
  const optsBytes = encodeLiteExportOptions(options);
  if (isLiteColumns(input)) return liteMbt.js_lite_export_soa(input.raw, targetAdapterId, optsBytes);
  return liteMbt.js_lite_export_records(input, targetAdapterId, optsBytes);
}}
export async function exportLite(input: readonly LiteRecord[] | LiteColumns, targetAdapterId: string, options?: LiteExportOptions): Promise<Uint8Array> {{
  return exportLiteSync(input, targetAdapterId, options);
}}

export function exportLiteTextSync(input: readonly LiteRecord[] | LiteColumns, targetAdapterId: string, options?: LiteExportOptions): string {{
  return textDecoder.decode(exportLiteSync(input, targetAdapterId, options));
}}
export async function exportLiteText(input: readonly LiteRecord[] | LiteColumns, targetAdapterId: string, options?: LiteExportOptions): Promise<string> {{
  return exportLiteTextSync(input, targetAdapterId, options);
}}

export function transcodeLiteSync(input: LiteInput, srcAdapterId: string, dstAdapterId: string, options?: LiteTranscodeOptions): Uint8Array {{
  return liteMbt.js_lite_transcode(toLiteBytes(input), srcAdapterId, dstAdapterId, encodeLiteTranscodeOptions(options));
}}
export async function transcodeLite(input: LiteInput, srcAdapterId: string, dstAdapterId: string, options?: LiteTranscodeOptions): Promise<Uint8Array> {{
  return transcodeLiteSync(input, srcAdapterId, dstAdapterId, options);
}}

export function transcodeLiteTextSync(input: LiteInput, srcAdapterId: string, dstAdapterId: string, options?: LiteTranscodeOptions): string {{
  return textDecoder.decode(transcodeLiteSync(input, srcAdapterId, dstAdapterId, options));
}}
export async function transcodeLiteText(input: LiteInput, srcAdapterId: string, dstAdapterId: string, options?: LiteTranscodeOptions): Promise<string> {{
  return transcodeLiteTextSync(input, srcAdapterId, dstAdapterId, options);
}}

export const liteDetector: LiteDetectorModule = /*@__PURE__*/ Object.freeze({{
  kind: "detector",
  detect: (bytes, filename, contentType) => {{
    const id = liteMbt.js_lite_detect(bytes, filename, contentType);
    return id.length > 0 ? id : null;
  }},
}});

export const liteAllAdapters: readonly LiteUseModule[] = /*@__PURE__*/ Object.freeze([
  liteDetector,
  ...ADAPTER_IDS.map((id): LiteAdapterModule => ({{
    kind: "adapter",
    id,
    importBytes: (bytes, allow) => liteMbt.js_lite_import_bytes(bytes, id, allow) as LiteRecord[],
    importColumns: (bytes, allow) => decodeLiteSoa(liteMbt.js_lite_import_soa(bytes, id, allow)),
    ...(JSON_IDS.has(id)
      ? {{ importObject: (parsed: unknown, allow: boolean) => liteMbt.js_lite_import_object(parsed, id, allow) as LiteRecord[] }}
      : {{}}),
  }})),
]);

export const liteAllExporters: readonly LiteExporterModule[] = /*@__PURE__*/ Object.freeze(
  EXPORT_IDS.map((id): LiteExporterModule => ({{
    kind: "exporter",
    id,
    exportRecords: (records, optsBytes) => liteMbt.js_lite_export_records(records, id, optsBytes) as Uint8Array,
  }})),
);

export const component: readonly LiteUseModule[] = /*@__PURE__*/ Object.freeze([liteAllAdapters, liteAllExporters]);
"""
    tup_all = ts_up("lite/adapters/all")
    wasm_adapters_all = f"""// Auto-generated WASM Lite adapters/all subpath.
import type {{ LiteNoopModule, LiteUseModule }} from "{up_all}../npm-shared/src/lite.js";
export {{
  detectLite,
  importLite,
  importLiteObject,
  importLiteColumns,
  importLiteChunked,
  exportLite,
  exportLiteText,
  transcodeLite,
  transcodeLiteText,
  readyLite,
}} from "{tup_all}lite.js";

export const liteDetector: LiteNoopModule = /*@__PURE__*/ Object.freeze({{ kind: "noop", id: "dan_any.lite.detector" }});
export const liteAllAdapters: readonly LiteUseModule[] = /*@__PURE__*/ Object.freeze([liteDetector]);
export const liteAllExporters: readonly LiteUseModule[] = /*@__PURE__*/ Object.freeze([]);
export const component: readonly LiteUseModule[] = /*@__PURE__*/ Object.freeze([liteAllAdapters, liteAllExporters]);
"""
    write("js", "lite/adapters/all", js_adapters_all)
    write("wasm", "lite/adapters/all", wasm_adapters_all)

    # lite/plugins/all (JS & WASM)
    up_pa = pkg_up("lite/plugins/all")
    js_plugins_all = f"""// Auto-generated JS Lite plugins/all subpath (all 7 Lite plugins + processLite helpers).
import * as liteMbt from "{up_pa}moonbit-dist/lite/api.js";
import {{
  decodeLiteSoa,
  encodeLiteAlignOptions,
  encodeLiteProcessOptions,
  encodeLiteScriptConvertOptions,
  encodeLiteSoa,
  isLiteColumns,
  packLiteBatches,
  parseLiteProcessReport,
  unpackLiteAlignBatches,
  unpackLiteCurateBatches,
  unpackLiteProcessWithReport,
  type LiteAlignBatchesResult,
  type LiteAlignOptions,
  type LiteColumns,
  type LiteCurateOptions,
  type LiteCurateResult,
  type LiteProcessOptions,
  type LiteProcessReport,
  type LiteProcessResult,
  type LiteRecord,
  type LiteScriptConvertOptions,
  type LiteUseModule,
}} from "{up_pa}../npm-shared/src/lite.js";
import {{ plugin as analyticsPlugin }} from "../analytics/index.js";
import {{ plugin as curationPlugin }} from "../curation/index.js";
import {{ plugin as detaoluPlugin }} from "../detaolu/index.js";
import {{ plugin as nativeDowngradePlugin }} from "../native-downgrade/index.js";
import {{ plugin as scriptConvertPlugin }} from "../script-convert/index.js";
import {{ plugin as timelinePlugin }} from "../timeline/index.js";
import {{ plugin as transformPlugin }} from "../transform/index.js";
import {{ plugin as watermarkPlugin }} from "../watermark/index.js";

export * from "../analytics/index.js";
export {{ alignBatchesLite, alignBatchesLiteSync, alignAndMergeLite, alignAndMergeLiteSync, curateLite, curateLiteSync }} from "../curation/index.js";
export {{ detaoluLite, detaoluLiteSync }} from "../detaolu/index.js";
export {{ nativeDowngradeLite, nativeDowngradeLiteSync, type LiteNativeDowngradeOptions, type LiteNativeDowngradeReport }} from "../native-downgrade/index.js";
export {{ convertScriptLite, convertScriptLiteSync, convertScriptLiteWithReportSync, convertScriptTextLite, convertScriptTextLiteSync }} from "../script-convert/index.js";
export {{ timelineLite, timelineLiteSync }} from "../timeline/index.js";
export {{ transformLite, transformLiteSync }} from "../transform/index.js";
export {{ injectWatermarkLite, injectWatermarkLiteSync, verifyWatermarkLite, verifyWatermarkLiteSync, stripWatermarkLite, stripWatermarkLiteSync }} from "../watermark/index.js";

function toRecs(input: readonly LiteRecord[] | LiteColumns): readonly LiteRecord[] {{
  return isLiteColumns(input) ? input.toRecords() : input;
}}
function toSoa(input: readonly LiteRecord[] | LiteColumns): Uint8Array {{
  return isLiteColumns(input) ? input.raw : encodeLiteSoa(input);
}}

export function processLiteSync(input: readonly LiteRecord[] | LiteColumns, options?: LiteProcessOptions): LiteRecord[] {{
  return liteMbt.js_lite_process_records(toRecs(input), options ?? null) as LiteRecord[];
}}
export async function processLite(input: readonly LiteRecord[] | LiteColumns, options?: LiteProcessOptions): Promise<LiteRecord[]> {{
  return processLiteSync(input, options);
}}
export function processLiteColumnsSync(input: readonly LiteRecord[] | LiteColumns, options?: LiteProcessOptions): LiteColumns {{
  return decodeLiteSoa(liteMbt.js_lite_process_soa(toSoa(input), encodeLiteProcessOptions(options)));
}}
export async function processLiteColumns(input: readonly LiteRecord[] | LiteColumns, options?: LiteProcessOptions): Promise<LiteColumns> {{
  return processLiteColumnsSync(input, options);
}}
export function processLiteColumnsWithReportSync(input: readonly LiteRecord[] | LiteColumns, options?: LiteProcessOptions): {{ columns: LiteColumns; report: LiteProcessReport }} {{
  return unpackLiteProcessWithReport(liteMbt.js_lite_process_soa_with_report(toSoa(input), encodeLiteProcessOptions(options)));
}}
export async function processLiteColumnsWithReport(input: readonly LiteRecord[] | LiteColumns, options?: LiteProcessOptions): Promise<{{ columns: LiteColumns; report: LiteProcessReport }}> {{
  return processLiteColumnsWithReportSync(input, options);
}}
export function processLiteWithReportSync(input: readonly LiteRecord[] | LiteColumns, options?: LiteProcessOptions): LiteProcessResult<LiteRecord[]> {{
  const [records, reportJson] = liteMbt.js_lite_process_records_with_report(toRecs(input), options ?? null) as [LiteRecord[], string];
  return {{ records, report: parseLiteProcessReport(reportJson) }};
}}
export async function processLiteWithReport(input: readonly LiteRecord[] | LiteColumns, options?: LiteProcessOptions): Promise<LiteProcessResult<LiteRecord[]>> {{
  return processLiteWithReportSync(input, options);
}}
export function convertScriptLiteColumnsSync(input: readonly LiteRecord[] | LiteColumns, options: LiteScriptConvertOptions): LiteColumns {{
  return decodeLiteSoa(liteMbt.js_lite_convert_script_soa(toSoa(input), encodeLiteScriptConvertOptions(options)));
}}
export async function convertScriptLiteColumns(input: readonly LiteRecord[] | LiteColumns, options: LiteScriptConvertOptions): Promise<LiteColumns> {{
  return convertScriptLiteColumnsSync(input, options);
}}
export function alignAndMergeLiteColumnsSync(batches: readonly (readonly LiteRecord[] | LiteColumns)[], options?: LiteAlignOptions): LiteColumns {{
  return decodeLiteSoa(liteMbt.js_lite_align_merge_soa(packLiteBatches(batches), encodeLiteAlignOptions(options)));
}}
export async function alignAndMergeLiteColumns(batches: readonly (readonly LiteRecord[] | LiteColumns)[], options?: LiteAlignOptions): Promise<LiteColumns> {{
  return alignAndMergeLiteColumnsSync(batches, options);
}}
export function alignBatchesLiteColumnsSync(batches: readonly (readonly LiteRecord[] | LiteColumns)[], options?: LiteAlignOptions): LiteAlignBatchesResult {{
  return unpackLiteAlignBatches(liteMbt.js_lite_align_batches_soa(packLiteBatches(batches), encodeLiteAlignOptions(options)));
}}
export async function alignBatchesLiteColumns(batches: readonly (readonly LiteRecord[] | LiteColumns)[], options?: LiteAlignOptions): Promise<LiteAlignBatchesResult> {{
  return alignBatchesLiteColumnsSync(batches, options);
}}
export function curateLiteColumnsSync(batches: readonly (readonly LiteRecord[] | LiteColumns)[], options?: LiteCurateOptions): LiteCurateResult<LiteColumns[]> {{
  const tol = Math.max(0, Math.min(0xffffffff, Math.trunc(options?.timeToleranceMs ?? 0))) >>> 0;
  return unpackLiteCurateBatches(liteMbt.js_lite_curate_batches_soa(packLiteBatches(batches), encodeLiteAlignOptions(options), tol, options?.applyAlignment === true));
}}
export async function curateLiteColumns(batches: readonly (readonly LiteRecord[] | LiteColumns)[], options?: LiteCurateOptions): Promise<LiteCurateResult<LiteColumns[]>> {{
  return curateLiteColumnsSync(batches, options);
}}

export const litePluginProcess: readonly LiteUseModule[] = /*@__PURE__*/ Object.freeze([
  timelinePlugin,
  scriptConvertPlugin,
  detaoluPlugin,
  transformPlugin,
  watermarkPlugin,
]);

export const liteAllPlugins: readonly LiteUseModule[] = /*@__PURE__*/ Object.freeze([
  analyticsPlugin,
  curationPlugin,
  detaoluPlugin,
  nativeDowngradePlugin,
  scriptConvertPlugin,
  timelinePlugin,
  transformPlugin,
  watermarkPlugin,
]);

export const component: readonly LiteUseModule[] = liteAllPlugins;
"""
    tup_pa = ts_up("lite/plugins/all")
    wasm_plugins_all = f"""// Auto-generated WASM Lite plugins/all subpath.
import type {{ LiteUseModule }} from "{up_pa}../npm-shared/src/lite.js";
export {{
  processLite,
  processLiteColumns,
  processLiteWithReport,
  processLiteColumnsWithReport,
  timelineLite,
  detaoluLite,
  transformLite,
  injectWatermarkLite,
  verifyWatermarkLite,
  stripWatermarkLite,
  analyticsLite,
  heatmapLite,
  findPeakLite,
  contentStatsLite,
  fieldStatsLite,
  dailyHeatmapLite,
  convertScriptLite,
  convertScriptLiteColumns,
  convertScriptTextLite,
  alignBatchesLite,
  alignBatchesLiteColumns,
  alignAndMergeLite,
  alignAndMergeLiteColumns,
  curateLite,
  curateLiteColumns,
  readyLite,
}} from "{tup_pa}lite.js";

export {{ nativeDowngradeLite, nativeDowngradeLiteSync, type LiteNativeDowngradeOptions, type LiteNativeDowngradeReport }} from "../native-downgrade/index.js";

export const litePluginProcess: readonly LiteUseModule[] = /*@__PURE__*/ Object.freeze([]);
import {{ plugin as nativeDowngradePlugin }} from "../native-downgrade/index.js";
export const liteAllPlugins: readonly LiteUseModule[] = /*@__PURE__*/ Object.freeze([nativeDowngradePlugin]);
export const component: readonly LiteUseModule[] = liteAllPlugins;
"""
    write("js", "lite/plugins/all", js_plugins_all)
    write("wasm", "lite/plugins/all", wasm_plugins_all)

    # lite/all (JS & WASM)
    up_la = pkg_up("lite/all")
    tup_la = ts_up("lite/all")
    js_lite_all = f"""// Auto-generated JS Lite all-in-one subpath (core + all 38 adapters + all 7 plugins).
import type {{ LiteUseModule }} from "{up_la}../npm-shared/src/lite.js";
import {{ liteAllAdapters, liteAllExporters }} from "../adapters/all/index.js";
import {{ liteAllPlugins }} from "../plugins/all/index.js";

export * from "{tup_la}lite.js";
export {{
  detectLite,
  detectLiteSync,
  importLite,
  importLiteSync,
  importLiteObject,
  importLiteObjectSync,
  importLiteColumns,
  importLiteColumnsSync,
  importLiteChunked,
  exportLite,
  exportLiteSync,
  exportLiteText,
  exportLiteTextSync,
  transcodeLite,
  transcodeLiteSync,
  transcodeLiteText,
  transcodeLiteTextSync,
  liteDetector,
  liteAllAdapters,
  liteAllExporters,
}} from "../adapters/all/index.js";
export {{
  nativeDowngradeLite,
  nativeDowngradeLiteSync,
  type LiteNativeDowngradeOptions,
  type LiteNativeDowngradeReport,
  processLite,
  processLiteSync,
  processLiteColumns,
  processLiteColumnsSync,
  processLiteWithReport,
  processLiteWithReportSync,
  processLiteColumnsWithReport,
  processLiteColumnsWithReportSync,
  timelineLite,
  timelineLiteSync,
  detaoluLite,
  detaoluLiteSync,
  transformLite,
  transformLiteSync,
  injectWatermarkLite,
  injectWatermarkLiteSync,
  verifyWatermarkLite,
  verifyWatermarkLiteSync,
  stripWatermarkLite,
  stripWatermarkLiteSync,
  analyticsLite,
  analyticsLiteSync,
  heatmapLite,
  heatmapLiteSync,
  findPeakLite,
  findPeakLiteSync,
  contentStatsLite,
  contentStatsLiteSync,
  fieldStatsLite,
  fieldStatsLiteSync,
  dailyHeatmapLite,
  dailyHeatmapLiteSync,
  convertScriptLite,
  convertScriptLiteSync,
  convertScriptLiteColumns,
  convertScriptLiteColumnsSync,
  convertScriptLiteWithReportSync,
  convertScriptTextLite,
  convertScriptTextLiteSync,
  alignBatchesLite,
  alignBatchesLiteSync,
  alignBatchesLiteColumns,
  alignBatchesLiteColumnsSync,
  alignAndMergeLite,
  alignAndMergeLiteSync,
  alignAndMergeLiteColumns,
  alignAndMergeLiteColumnsSync,
  curateLite,
  curateLiteSync,
  curateLiteColumns,
  curateLiteColumnsSync,
  litePluginProcess,
  liteAllPlugins,
}} from "../plugins/all/index.js";

export const liteAll: readonly LiteUseModule[] = /*@__PURE__*/ Object.freeze([
  liteAllAdapters,
  liteAllExporters,
  liteAllPlugins,
]);
export const component: readonly LiteUseModule[] = liteAll;
"""
    wasm_lite_all = f"""// Auto-generated WASM Lite all-in-one subpath.
import type {{ LiteUseModule }} from "{up_la}../npm-shared/src/lite.js";
export * from "{tup_la}lite.js";
export {{ liteDetector, liteAllAdapters, liteAllExporters }} from "../adapters/all/index.js";
export {{ litePluginProcess, liteAllPlugins, nativeDowngradeLite, nativeDowngradeLiteSync, type LiteNativeDowngradeOptions, type LiteNativeDowngradeReport }} from "../plugins/all/index.js";

export const liteAll: readonly LiteUseModule[] = /*@__PURE__*/ Object.freeze([]);
export const component: readonly LiteUseModule[] = liteAll;
"""
    write("js", "lite/all", js_lite_all)
    write("wasm", "lite/all", wasm_lite_all)


def main():
    if not MANIFEST.exists():
        raise ValueError(f"缺少 {MANIFEST}")
    data, core, plugins, adapters, all_entry = load_manifest()
    global PLUGIN_METHODS
    PLUGIN_METHODS = load_plugin_methods()
    paths = core + plugins + [all_entry] + adapters
    plugin_paths = [p for p in paths if p.startswith("plugins/") and p in plugins]
    for npm_path in paths:
        if npm_path == "core/processing":
            js, wasm = core_processing_ts(npm_path), wasm_core_processing_ts(npm_path)
        elif npm_path == "core/digest":
            js, wasm = core_digest_ts(npm_path), wasm_core_digest_ts(npm_path)
        elif npm_path.startswith("plugins/"):
            js, wasm = plugin_ts(npm_path), wasm_plugin_ts(npm_path)
        elif npm_path == all_entry:
            js, wasm = adapters_all_ts(npm_path, False), adapters_all_ts(npm_path, True)
        elif npm_path.startswith("adapters/"):
            cap = has_export(npm_path)
            js, wasm = adapter_ts(npm_path, cap), wasm_adapter_ts(npm_path, cap)
        else:
            js, wasm = available_only_ts(npm_path, False), available_only_ts(npm_path, True)
        write("js", npm_path, js)
        write("wasm", npm_path, wasm)
    write("js", "plugins/all", plugins_all_ts(plugin_paths, False))
    write("wasm", "plugins/all", plugins_all_ts(plugin_paths, True))
    write("js", "adapters/catalog", catalog_ts(data["adapters"], plugin_paths, False))
    write("wasm", "adapters/catalog", catalog_ts(data["adapters"], plugin_paths, True))
    write("js", "lazy", lazy_ts(data["adapters"], plugin_paths, False))
    write("wasm", "lazy", lazy_ts(data["adapters"], plugin_paths, True))
    write_lite_subpaths_ts(data["adapters"])
    sync_package_exports(core, plugins, adapters, all_entry)
    print(f"generated TS subpath entries for {len(paths)} paths + lite subpaths ({len(adapters)} adapters + {len(LITE_PLUGIN_NAMES)} plugins + all); synced package exports")


if __name__ == "__main__":
    main()
