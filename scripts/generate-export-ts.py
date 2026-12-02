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
        'export function exportBatch(batch: Uint8Array | ArrayBuffer): Uint8Array {{\n'
        '  const bytes = batch instanceof ArrayBuffer ? new Uint8Array(batch) : batch;\n'
        '  return mb.component_export(bytes) as Uint8Array;\n'
        '}}\n\n'
    ) if has_export_cap else ""
    component_export = "  component_export: mb.component_export as (b: Uint8Array) => Uint8Array,\n" if has_export_cap else ""
    return f'''// 自动生成的适配器子路径：{npm_path}
import * as mb from "{up}moonbit-dist/exports/{npm_path}/api.js";
import type {{ ComponentModule }} from "{up}../npm-shared/src/types.js";

export {{ normalizeInput, normalizeInputSync }} from "{up}../npm-shared/src/io.js";

/** AdapterInfo（id|platform|carrier）。 */
export function info(): string {{
  return new TextDecoder().decode(mb.component_info() as Uint8Array);
}}

/** 检测（需已解压字节）。 */
export function detect(input: Uint8Array | ArrayBuffer | string): boolean {{
  const bytes = typeof input === "string" ? new TextEncoder().encode(input)
    : input instanceof ArrayBuffer ? new Uint8Array(input) : input;
  return (mb.component_detect(bytes) as number) !== 0;
}}

/** 导入：原始字节 → ImportBatch protobuf 二进制。 */
export function importBatch(input: Uint8Array | ArrayBuffer | string): Uint8Array {{
  const bytes = typeof input === "string" ? new TextEncoder().encode(input)
    : input instanceof ArrayBuffer ? new Uint8Array(input) : input;
  return mb.component_import(bytes) as Uint8Array;
}}

{export_fn}/** 作为 ComponentModule 传给主入口 DanAnyClient.registerComponentModule。 */
export const component: ComponentModule = {{
  component_info: mb.component_info as () => Uint8Array,
  component_detect: mb.component_detect as (b: Uint8Array) => number,
  component_import: mb.component_import as (b: Uint8Array) => Uint8Array,
{component_export}}};
'''

def plugin_ts(npm_path, up):
    """函数式插件子路径：直接调用 component_call，不经过主入口 client。"""
    return f'''// 自动生成的插件子路径：{npm_path}
// 函数式通道：直接调用 MoonBit 导出的 component_call（PluginRequest bytes → PluginResponse bytes）。
import {{ create, toBinary, fromBinary }} from "@bufbuild/protobuf";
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
}};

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

/** 作为 ComponentModule 传给主入口 DanAnyClient.registerPluginModule（client 式通道）。 */
export const component: ComponentModule = {{
  component_call: (bytes) => runPlugin(bytes),
}};
'''


def main():
    for npm_path in parse_manifest():
        depth = 3 + len(npm_path.split("/"))
        up = "../" * depth
        if has_plugin_call(npm_path):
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
