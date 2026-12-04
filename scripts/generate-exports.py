#!/usr/bin/env python3
"""Generate MoonBit foreign_library wrappers + TS subpath entries for npm exports.

Reads scripts/exports-manifest.tsv. For adapters, wraps the 4-function component ABI
(info/detect/import/export). For core/plugins, wraps pub functions that have a safe
binary/scalar signature via a small hand-written mapping in CORE_FUNCS.
"""

import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
MANIFEST = ROOT / "scripts" / "exports-manifest.tsv"
WRAPPERS = ROOT / "bindings" / "exports"

# Core/plugin subs are exposed through their protobuf-shaped entry points (binary in/out).
# name -> (moonbit call expression template, param types)
CORE_FUNCS = {
    "core/parser": [
        ("sniff_codec", "fn(b: Bytes) -> Int32", "@p.sniff_codec(b).to_int()"),
        ("decompress", "fn(b: Bytes, codec: Int32) -> Bytes", "match @p.decompress(b, @v1.Codec::from_int(codec)) { Ok(v) => v, Err(_) => Bytes::make(0, b'\\x00') }"),
    ],
}


def parse_manifest():
    rows = []
    for line in MANIFEST.read_text(encoding="utf-8").splitlines():
        line = line.strip()
        if not line or line.startswith("#"):
            continue
        parts = line.split("\t")
        if len(parts) != 2:
            raise ValueError(f"bad manifest line: {line}")
        rows.append((parts[0].strip(), parts[1].strip()))
    return rows


def mbti_types(pkg_path: str):
    """Return (adapter_type, transformer_type) constructor names from pkg.generated.mbti."""
    mbti = ROOT / pkg_path.replace("ani-uni/dan-any/", "") / "pkg.generated.mbti"
    if not mbti.exists():
        return None, None
    text = mbti.read_text(encoding="utf-8")
    adapter_impl = re.search(r"pub impl @adapter_api\.DanmakuAdapter for (\w+)", text)
    transformer_impl = re.search(r"pub impl @adapter_api\.DanmakuTransformer for (\w+)", text)
    a = adapter_impl.group(1) if adapter_impl else None
    t = transformer_impl.group(1) if transformer_impl else None
    # Validate both have ::new constructors
    if a and f"pub fn {a}::new() -> Self" not in text:
        a = None
    if t and f"pub fn {t}::new() -> Self" not in text:
        t = None
    return a, t


def identifier(npm_path: str) -> str:
    return "".join(part.capitalize() for part in re.split(r"[-/]", npm_path))


def write_wrapper(npm_path: str, pkg_path: str, adapter: str, transformer: str):
    d = WRAPPERS / npm_path / "src" / "api"
    d.mkdir(parents=True, exist_ok=True)
    imports = [f'  "{pkg_path}" @target,']
    is_plugin = npm_path.startswith("plugins/")
    if npm_path in CORE_FUNCS:
        imports += ['  "moonbitlang/protobuf" @lib,']
    if adapter or transformer or is_plugin:
        imports += [
            '  "ani-uni/dan-any/generated/dan-any-proto/src/dan_any/v3" @v3,',
            '  "moonbitlang/protobuf" @lib,',
            '  "moonbitlang/core/buffer" @buffer,',
        ]
    if is_plugin or transformer:
        # transformer 包装层需要 set_progress_callback + begin_batch（按记录增量上报）。
        imports.append('  "ani-uni/dan-any/core/dan-any-core/src/progress" @progress,')
    if adapter or transformer:
        imports += [
            '  "ani-uni/dan-any/core/dan-any-core/src/adapter_api" @adapter_api,',
            '  "ani-uni/dan-any/core/dan-any-core/src/identity" @identity,',
            '  "moonbitlang/core/encoding/utf8" @utf8,',
        ]
    (d / "moon.pkg").write_text(
        'pkgtype(kind: "foreign_library")\n\nimport {\n' + "\n".join(imports) + "\n}\n"
        + 'warnings = "-deprecated_syntax-unused_package-unused_package"\n',
        encoding="utf-8",
    )

    lines = [f"// dan-any npm 子路径 {npm_path} 的薄包装（自动生成）。", ""]
    if npm_path == "core/processing":
        lines += [
            '#export_name("extract_dedupe_keys")',
            "pub fn extract_dedupe_keys_wrap(bytes : Bytes) -> Bytes {",
            "  @target.extract_dedupe_keys_bytes(bytes)",
            "}",
            "",
            '#export_name("filter_by_keys")',
            "pub fn filter_by_keys_wrap(bytes : Bytes) -> Bytes {",
            "  @target.filter_by_keys_bytes(bytes)",
            "}",
            "",
            "pub fn available() -> Int32 { 1 }",
            "",
        ]
    if adapter or transformer:
        lines += [
            "fn encode_batch(b : @v3.ImportBatch) -> Bytes {",
            "  let buf : @buffer.Buffer = Buffer()",
            "  let r : Result[Unit, Error] = try Ok(b.write(buf)) catch { e => Err(e) }",
            "  match r {",
            "    Ok(_) => buf.to_bytes()",
            "    Err(_) => Bytes::make(0, b'\\x00')",
            "  }",
            "}",
            "",
        ]
        if adapter:
            lines += [
                f'#export_name("component_info")',
                "pub fn component_info() -> Bytes {",
                f"  let a : &@adapter_api.DanmakuAdapter = @target.{adapter}::new()",
                "  let i = a.info()",
                '  @utf8.encode("\\{i.id}|\\{i.platform}|\\{i.carrier}")',
                "}",
                "",
                '#export_name("component_detect")',
                "pub fn component_detect(bytes : Bytes) -> Int32 {",
                f"  let a : &@adapter_api.DanmakuAdapter = @target.{adapter}::new()",
                "  if a.detect(bytes) { 1 } else { 0 }",
                "}",
                "",
                '#export_name("component_import")',
                "pub fn component_import(bytes : Bytes) -> Bytes {",
                f"  let a : &@adapter_api.DanmakuAdapter = @target.{adapter}::new()",
                "  let idp = @identity.DeterministicRecordIdProvider::new(0L)",
                "  let r : Result[@v3.ImportBatch, Error] = try Ok(a.import_bytes(bytes, idp)) catch { e => Err(e) }",
                "  match r {",
                "    Ok(b) => {",
                "      let attachments = b.attachments",
                "      attachments.push({ sha256: Bytes::make(32, b'\\x00'), data: bytes })",
                "      encode_batch({ ..b, attachments })",
                "    }",
                "    Err(_) => Bytes::make(0, b'\\x00')",
                "  }",
                "}",
                "",
            ]
        if transformer:
            lines += [
                '#export_name("component_export")',
                "pub fn component_export(bytes : Bytes) -> Bytes {",
                f"  let t : &@adapter_api.DanmakuTransformer = @target.{transformer}::new()",
                "  let b = try @v3.ImportBatch::read(@lib.BytesReader::from_bytes(bytes)) catch { _ => return Bytes::make(0, b'\\x00') }",
                "  @progress.begin_batch(b.records.length())",
                "  let r : Result[Bytes, Error] = try Ok(t.export_bytes(b)) catch { e => Err(e) }",
                "  @progress.finish_batch()",
                "  match r {",
                "    Ok(v) => v",
                "    Err(_) => Bytes::make(0, b'\\x00')",
                "  }",
                "}",
                "",
                '#export_name("set_progress_callback")',
                "pub fn set_progress_callback(cb : (Int, Int) -> Unit) -> Unit {",
                '  @progress.set_wildcard_sink(cb)',
                "}",
                "",
            ]
    elif is_plugin:
        # 插件统一入口：PluginRequest 二进制 → run_plugin → PluginResponse 二进制。
        # 解码/编码失败返回合法的 PluginResponse{status: BAD_INPUT/INTERNAL}，不是裸字节。
        lines += [
            "fn plugin_error(status : Int32, message : String) -> Bytes {",
            "  let resp : @v3.PluginResponse = {",
            "    ..Default::default(),",
            "    status,",
            "    batch: Bytes::make(0, b'\\x00'),",
            "    report: Bytes::make(0, b'\\x00'),",
            "    error: message,",
            "  }",
            "  let buf : @buffer.Buffer = Buffer()",
            "  ignore(try { resp.write(buf); Ok(()) } catch { e => Err(e) })",
            "  buf.to_bytes()",
            "}",
            "",
            '#export_name("component_call")',
            "pub fn component_call(bytes : Bytes) -> Bytes {",
            "  let req = try @v3.PluginRequest::read(@lib.BytesReader::from_bytes(bytes)) catch {",
            "    _ => return plugin_error(3, \"PluginRequest decode failed\")",
            "  }",
            "  let resp = @target.run_plugin(req)",
            "  let buf : @buffer.Buffer = Buffer()",
            "  let r : Result[Unit, Error] = try Ok(resp.write(buf)) catch { e => Err(e) }",
            "  match r {",
            "    Ok(_) => buf.to_bytes()",
            "    Err(_) => plugin_error(4, \"PluginResponse encode failed\")",
            "  }",
            "}",
            "",
            '#export_name("set_progress_callback")',
            "pub fn set_progress_callback(cb : (Int, Int) -> Unit) -> Unit {",
            '  @progress.set_wildcard_sink(cb)',
            "}",
            "",
            '#export_name("available")',
            "pub fn available() -> Int32 { 1 }",
            "",
        ]
    elif not adapter and not transformer and npm_path != "core/processing":
        lines += [
            "// 该子包无组件 ABI；通过主入口 DanAnyClient 的对应 ABI op 使用。",
            '#export_name("available")',
            "pub fn available() -> Int32 { 1 }",
            "",
        ]
    (d / "api.mbt").write_text("\n".join(lines), encoding="utf-8")


def main():
    rows = parse_manifest()
    target_pkgs = []
    for npm_path, pkg_path in rows:
        a, t = mbti_types(pkg_path)
        write_wrapper(npm_path, pkg_path, a, t)
        target_pkgs.append((npm_path, pkg_path, a, t))
    print(f"generated {len(target_pkgs)} wrappers")
    for npm_path, _, a, t in target_pkgs:
        print(f"  {npm_path}: adapter={a} transformer={t}")


if __name__ == "__main__":
    main()
