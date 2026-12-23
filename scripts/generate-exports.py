#!/usr/bin/env python3
"""Generate MoonBit foreign_library wrappers for npm subpaths from packages-manifest.json.

Core/plugin/adapter wrappers expose a small binary component ABI. The `full`
bundle links every wrapper into one module and dispatches abi.Request binary
in / abi.Response binary out.

Contracts:
  * Exchange container is DanmakuBundle (v3/bundle_pb).
  * ProgressState lives in dan_any/v3/progress_pb.
  * component handlers receive (payload, seed) without a binary component frame.
  * export/import jobs use the 0/1/2 frame expected by bindings/abi dispatch.
"""

import json
import re
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
MANIFEST = ROOT / "scripts" / "packages-manifest.json"
WRAPPERS = ROOT / "bindings" / "exports"

# full 包辅助表 key 前缀（与 generate-export-ts.py / client 一致）。
NPM_KEY_PREFIX = "npm:"
PROCESSING_IDS = {
    "extract_dedupe_keys_wrap": "dan_any.core.processing.extract_dedupe_keys",
    "filter_by_keys_wrap": "dan_any.core.processing.filter_by_keys",
}
DIGEST_IDS = {
    "semantic_digest_wrap": "dan_any.core.digest.semantic_digest",
    "fill_bundle_digests_wrap": "dan_any.core.digest.fill_bundle_digests",
}

CORE_FUNCS = {
    "core/parser": [
        ("sniff_codec", "fn(b: Bytes) -> Int32", "@p.sniff_codec(b).to_int()"),
        (
            "decompress",
            "fn(b: Bytes, codec: Int32) -> Bytes",
            "match @p.decompress(b, @v1.Codec::from_int(codec)) { Ok(v) => v, Err(_) => Bytes::make(0, b'\\x00') }",
        ),
    ],
}

# 插件 method 清单由 cli 的编译产物给出（唯一真源），避免手写字典漂移。
# 返回 {plugin_id: [ {name, input_type, config_type, report_type, returns_bundle, resumable}, ... ]}
PLUGIN_METHODS = {}


def load_manifest():
    data = json.loads(MANIFEST.read_text(encoding="utf-8"))
    if not data.get("core") or not data.get("plugins") or not data.get("adapters"):
        raise ValueError("packages-manifest.json 缺少 core/plugins/adapters")
    if not data.get("adaptersAll"):
        raise ValueError("packages-manifest.json 缺少 adaptersAll")
    rows = []
    for section in ("core", "plugins"):
        for entry in data[section]:
            rows.append((entry["npmPath"], entry["moonbitPkg"]))
    rows.append((data["adaptersAll"]["npmPath"], data["adaptersAll"]["moonbitPkg"]))
    for entry in data["adapters"]:
        rows.append((entry["npmPath"], entry["moonbitPkg"]))
    return data, rows


def load_plugin_methods():
    out = subprocess.check_output(
        ["moon", "run", "cli/src/main", "--", "plugin", "--list"],
        cwd=ROOT,
        text=True,
    )
    result = {}
    for item in json.loads(out):
        result[item["plugin_id"]] = item["methods"]
    return result


def mbti_path(pkg_path: str):
    return ROOT / pkg_path.replace("ani-uni/dan-any/v3/", "") / "pkg.generated.mbti"


def mbti_types(pkg_path: str):
    """Return (adapter_type, transformer_type) constructor names from pkg.generated.mbti."""
    mbti = mbti_path(pkg_path)
    if not mbti.exists():
        return None, None
    text = mbti.read_text(encoding="utf-8")
    a = re.search(r"pub impl @adapter_api\.DanmakuAdapter for (\w+)", text)
    t = re.search(r"pub impl @adapter_api\.DanmakuTransformer for (\w+)", text)
    adapter = a.group(1) if a else None
    transformer = t.group(1) if t else None
    if adapter and f"pub fn {adapter}::new() -> Self" not in text:
        adapter = None
    if transformer and f"pub fn {transformer}::new() -> Self" not in text:
        transformer = None
    return adapter, transformer


def wrapper_has(npm_path: str, name: str) -> bool:
    mbt = WRAPPERS / npm_path / "src" / "api" / "api.mbt"
    return mbt.exists() and f'#export_name("{name}")' in mbt.read_text(encoding="utf-8")


def has_export_session(pkg_path: str, transformer: str | None) -> bool:
    if not transformer:
        return False
    mbti = mbti_path(pkg_path)
    if not mbti.exists():
        return False
    stem = transformer.removesuffix("Transformer").removesuffix("Adapter")
    text = mbti.read_text(encoding="utf-8")
    return (
        f"pub struct {stem}ExportSession" in text
        and f"pub fn {stem}ExportSession::step(" in text
    )


def has_export_session_with_config(pkg_path: str, transformer: str | None) -> bool:
    if not transformer:
        return False
    mbti = mbti_path(pkg_path)
    if not mbti.exists():
        return False
    stem = transformer.removesuffix("Transformer").removesuffix("Adapter")
    text = mbti.read_text(encoding="utf-8")
    return f"pub fn {stem}ExportSession::new_with_config(" in text


def has_plugin_session(pkg_path: str) -> bool:
    mbti = mbti_path(pkg_path)
    if not mbti.exists():
        return False
    text = mbti.read_text(encoding="utf-8")
    return "PluginSession" in text and "PluginSession::step(" in text


def has_downgrade_native(pkg_path: str) -> bool:
    mbti = mbti_path(pkg_path)
    if not mbti.exists():
        return False
    return "pub fn downgrade_native(" in mbti.read_text(encoding="utf-8")


def has_register_downgrade_bytes(pkg_path: str) -> bool:
    mbti = mbti_path(pkg_path)
    if not mbti.exists():
        return False
    return "pub fn register_downgrade_bytes(" in mbti.read_text(encoding="utf-8")


def has_weight_formula_profile(pkg_path: str) -> bool:
    mbti = mbti_path(pkg_path)
    if not mbti.exists():
        return False
    return "pub fn weight_formula_profile(" in mbti.read_text(encoding="utf-8")


def has_register_weight_formula_bytes(pkg_path: str) -> bool:
    mbti = mbti_path(pkg_path)
    if not mbti.exists():
        return False
    return "pub fn register_weight_formula_bytes(" in mbti.read_text(encoding="utf-8")


def plugin_stem(pkg_path: str) -> str:
    mbti = mbti_path(pkg_path)
    m = re.search(r"pub struct (\w+)PluginSession", mbti.read_text(encoding="utf-8"))
    return m.group(1) if m else ""


def plugin_id(npm_path: str) -> str:
    return "dan_any.plugin." + npm_path[len("plugins/"):]


def write_wrapper(npm_path: str, pkg_path: str, adapter: str, transformer: str):
    d = WRAPPERS / npm_path / "src" / "api"
    d.mkdir(parents=True, exist_ok=True)
    imports = [f'  "{pkg_path}" @target,']
    is_plugin = npm_path.startswith("plugins/")
    if npm_path in CORE_FUNCS:
        imports += ['  "moonbitlang/protobuf" @lib,']
    if adapter or transformer or is_plugin:
        imports += [
            '  "ani-uni/dan-any/v3/generated/dan-any-proto/src/dan_any/v3" @v3,',
            '  "moonbitlang/protobuf" @lib,',
            '  "moonbitlang/core/buffer" @buffer,',
        ]
    if adapter or transformer or is_plugin or npm_path == "core/processing":
        imports.append('  "ani-uni/dan-any/v3/core/dan-any-core/src/progress" @progress,')
    if (adapter or transformer) or (is_plugin and has_plugin_session(pkg_path)):
        imports += [
            '  "ani-uni/dan-any/v3/core/dan-any-core/src/adapter_api" @adapter_api,',
            '  "ani-uni/dan-any/v3/core/dan-any-core/src/dan_any" @dan_any,',
            '  "ani-uni/dan-any/v3/core/dan-any-core/src/identity" @identity,',
            '  "moonbitlang/core/encoding/utf8" @utf8,',
        ]
    elif is_plugin and has_register_downgrade_bytes(pkg_path):
        imports += [
            '  "ani-uni/dan-any/v3/core/dan-any-core/src/adapter_api" @adapter_api,',
            '  "moonbitlang/core/encoding/utf8" @utf8,',
        ]
    elif npm_path == "adapters/all":
        imports.append('  "moonbitlang/core/encoding/utf8" @utf8,')
    if is_plugin:
        imports.append('  "ani-uni/dan-any/v3/core/dan-any-core/src/env" @env,')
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
            '  @progress.begin_processing("extract_dedupe_keys")',
            "  let out = @target.extract_dedupe_keys_bytes(bytes)",
            "  @progress.finish_run()",
            "  out",
            "}",
            "",
            '#export_name("filter_by_keys")',
            "pub fn filter_by_keys_wrap(bytes : Bytes) -> Bytes {",
            '  @progress.begin_processing("filter_by_keys")',
            "  let out = @target.filter_by_keys_bytes(bytes)",
            "  @progress.finish_run()",
            "  out",
            "}",
            "",
            "pub fn available() -> Int32 { 1 }",
            "",
        ]
    elif npm_path == "core/digest":
        lines += [
            '#export_name("semantic_digest")',
            "pub fn semantic_digest_wrap(bytes : Bytes) -> Bytes {",
            "  @target.semantic_digest_bytes(bytes)",
            "}",
            "",
            '#export_name("fill_bundle_digests")',
            "pub fn fill_bundle_digests_wrap(bytes : Bytes) -> Bytes {",
            "  @target.fill_bundle_digests_bytes(bytes)",
            "}",
            "",
            '#export_name("available")',
            "pub fn available() -> Int32 { 1 }",
            "",
        ]
    if adapter or transformer:
        lines += [
            "fn encode_bundle(b : @v3.DanmakuBundle) -> Bytes {",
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
                '#export_name("component_info")',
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
                "pub fn component_import(bytes : Bytes, seed_ms : UInt64) -> Bytes {",
                "  component_import_with_config(bytes, seed_ms, Bytes::make(0, b'\\x00'))",
                "}",
                "",
                '#export_name("component_import_with_config")',
                "pub fn component_import_with_config(bytes : Bytes, seed_ms : UInt64, config : Bytes) -> Bytes {",
                f"  let a : &@adapter_api.DanmakuAdapter = @target.{adapter}::new()",
                "  let nested = @progress.begin_import(a.info().id, 0U)",
                "  let idp = @identity.DeterministicRecordIdProvider::new(seed_ms.reinterpret_as_int64())",
                "  let allow = @adapter_api.decode_allow_lossy_reimport(config)",
                "  let r : Result[@v3.DanmakuBundle, Error] = try {",
                "    let (raw_b, bare_hits) = @dan_any.run_with_lossy_reimport_scope(allow, fn() { a.import_bytes_with_config(bytes, idp, config) })",
                "    Ok(@dan_any.guard_lossy_reimport(raw_b, allow, bare_lossy_hits=bare_hits))",
                "  } catch { e => Err(e) }",
                "  match r {",
                "    Ok(b) => {",
                "      @progress.set_records_total(b.records.length())",
                "      if !nested {\n        @progress.finish_run()\n      }",
                "      encode_bundle(b)",
                "    }",
                "    Err(e) => {",
                '      @progress.abort_run(e.to_string())',
                "      let msg = @utf8.encode(e.to_string())",
                "      let err_buf : @buffer.Buffer = Buffer()",
                "      err_buf.write_byte(b'\\xFF')",
                "      err_buf.write_byte(b'\\x00')",
                "      err_buf.write_byte(b'\\xFF')",
                "      err_buf.write_byte(b'\\x00')",
                "      err_buf.write_bytesview(msg[:])",
                "      err_buf.to_bytes()",
                "    }",
                "  }",
                "}",
                "",
            ]
        if transformer:
            lines += export_base_wrappers(transformer)
            if has_export_session(pkg_path, transformer):
                stem = transformer.removesuffix("Transformer").removesuffix("Adapter")
                lines += export_job_wrappers(
                    stem,
                    transformer,
                    has_export_session_with_config(pkg_path, transformer),
                )
        if adapter and has_downgrade_native(pkg_path):
            lines += [
                '#export_name("component_downgrade_platform")',
                "pub fn component_downgrade_platform() -> Bytes {",
                "  @utf8.encode(@target.DOWNGRADE_PLATFORM)",
                "}",
                "",
                '#export_name("component_downgrade")',
                "pub fn component_downgrade(bytes : Bytes) -> Bytes {",
                "  @adapter_api.call_downgrade_batch_bytes(@target.downgrade_native, bytes)",
                "}",
                "",
            ]
        if adapter and has_weight_formula_profile(pkg_path):
            lines += [
                '#export_name("component_weight_formula_platform")',
                "pub fn component_weight_formula_platform() -> Bytes {",
                "  @utf8.encode(@target.WEIGHT_FORMULA_PLATFORM)",
                "}",
                "",
                '#export_name("component_weight_formula")',
                "pub fn component_weight_formula() -> Bytes {",
                "  @adapter_api.encode_weight_formula_profile(@target.weight_formula_profile())",
                "}",
                "",
            ]
    if is_plugin:
        lines += plugin_wrappers(pkg_path)
    elif npm_path == "adapters/all":
        lines += [
            "// 总打包的平台降级表与权重公式表（仅引用各适配器降级/公式声明，不构造完整解析器以利 DCE）。",
            '#export_name("component_downgrade_platforms")',
            "pub fn component_downgrade_platforms() -> Bytes {",
            '  @utf8.encode(@target.native_downgrade_platforms().join("\\n"))',
            "}",
            "",
            '#export_name("component_downgrade_call")',
            "pub fn component_downgrade_call(platform_bytes : Bytes, input_bytes : Bytes) -> Bytes {",
            "  let platform = try @utf8.decode(platform_bytes.clamped_view()) catch {",
            "    _ => return Bytes::make(0, b'\\x00')",
            "  }",
            "  @target.native_downgrade_call_bytes(platform, input_bytes)",
            "}",
            "",
            '#export_name("component_weight_formula_platforms")',
            "pub fn component_weight_formula_platforms() -> Bytes {",
            '  @utf8.encode(@target.weight_formula_platforms().join("\\n"))',
            "}",
            "",
            '#export_name("component_weight_formula_profile")',
            "pub fn component_weight_formula_profile(platform_bytes : Bytes) -> Bytes {",
            "  let platform = try @utf8.decode(platform_bytes.clamped_view()) catch {",
            "    _ => return Bytes::make(0, b'\\x00')",
            "  }",
            "  @target.weight_formula_profile_bytes(platform)",
            "}",
            "",
            '#export_name("available")',
            "pub fn available() -> Int32 { 1 }",
            "",
        ]
    elif not adapter and not transformer and npm_path not in ("core/processing", "core/digest"):
        lines += [
            "// 该子包无组件 ABI；通过主入口 DanAnyClient 的对应 ABI op 使用。",
            '#export_name("available")',
            "pub fn available() -> Int32 { 1 }",
            "",
        ]
    (d / "api.mbt").write_text("\n".join(lines), encoding="utf-8")


def export_job_wrappers(
    stem: str,
    transformer: str,
    supports_config: bool,
) -> list[str]:
    """导出分片作业的 begin/step/abort：0x00 running / 0x01+payload done / 0x02+utf8 error。"""
    if supports_config:
        create_session = [
            "  let session = try @target."
            + stem
            + "ExportSession::new_with_config(@target."
            + transformer
            + "::new(), b, config) catch {",
            "    _ => return Bytes::make(0, b'\\x00')",
            "  }",
        ]
    else:
        create_session = [
            "  if config.length() > 0 {",
            "    return Bytes::make(0, b'\\x00')",
            "  }",
            "  let session = try @target."
            + stem
            + "ExportSession::new(@target."
            + transformer
            + "::new(), b) catch {",
            "    _ => return Bytes::make(0, b'\\x00')",
            "  }",
        ]
    return [
        "let export_session : Ref[@target." + stem + "ExportSession?] = Ref(None)",
        "",
        "fn be_u32(v : Int) -> Bytes {",
        "  let x = v.reinterpret_as_uint()",
        "  Bytes::from_array([",
        "    ((x >> 24) & 0xFFU).reinterpret_as_int().to_byte(),",
        "    ((x >> 16) & 0xFFU).reinterpret_as_int().to_byte(),",
        "    ((x >> 8) & 0xFFU).reinterpret_as_int().to_byte(),",
        "    (x & 0xFFU).reinterpret_as_int().to_byte(),",
        "  ])",
        "}",
        "",
        '#export_name("component_export_job")',
        "pub fn component_export_job(bytes : Bytes) -> Bytes {",
        "  component_export_job_with_config(bytes, Bytes::make(0, b'\\x00'))",
        "}",
        "",
        '#export_name("component_export_job_with_config")',
        "pub fn component_export_job_with_config(bytes : Bytes, config : Bytes) -> Bytes {",
        f"  let t : &@adapter_api.DanmakuTransformer = @target.{transformer}::new()",
        "  let b_raw = try @v3.DanmakuBundle::read(@lib.BytesReader::from_bytes(bytes)) catch {",
        "    _ => return Bytes::make(0, b'\\x00')",
        "  }",
        "  let b = @dan_any.attach_lossy_marker_if_needed(b_raw, t.info(), config)",
        "  @progress.begin_export(t.info().id, b.records.length(), true)",
        "  @progress.begin_batch(b.records.length())",
        *create_session,
        "  export_session.val = Some(session)",
        "  be_u32(b.records.length())",
        "}",
        "",
        '#export_name("component_export_step")',
        "pub fn component_export_step(budget : Int32) -> Bytes {",
        "  let session = match export_session.val {",
        "    Some(s) => s",
        "    None => return Bytes::make(0, b'\\x00')",
        "  }",
        "  let r = try session.step(budget) catch {",
        "    _ => {",
        "      export_session.val = None",
        '      @progress.abort_run("export failed")',
        "      return Bytes::make(0, b'\\x00')",
        "    }",
        "  }",
        "  match r {",
        "    @adapter_api.ExportStep::Running(_, _) => Bytes::from_array([b'\\x00'])",
        "    @adapter_api.ExportStep::Done(bytes) => {",
        "      export_session.val = None",
        "      @progress.finish_batch()",
        "      @progress.finish_run()",
        "      let buf : @buffer.Buffer = Buffer()",
        "      buf.write_byte(b'\\x01')",
        "      buf.write_bytesview(bytes[:])",
        "      buf.to_bytes()",
        "    }",
        "  }",
        "}",
        "",
        '#export_name("component_export_abort")',
        "pub fn component_export_abort() -> Unit {",
        "  export_session.val = None",
        '  @progress.abort_run("aborted")',
        "}",
        "",
    ]


def export_base_wrappers(transformer: str) -> list[str]:
    """transformer 必备包装：component_export / component_export_status / progress。"""
    return [
        '#export_name("component_export")',
        "pub fn component_export(bytes : Bytes) -> Bytes {",
        "  component_export_with_config(bytes, Bytes::make(0, b'\\x00'))",
        "}",
        "",
        '#export_name("component_export_with_config")',
        "pub fn component_export_with_config(bytes : Bytes, config : Bytes) -> Bytes {",
        f"  let t : &@adapter_api.DanmakuTransformer = @target.{transformer}::new()",
        "  let b_raw = try @v3.DanmakuBundle::read(@lib.BytesReader::from_bytes(bytes)) catch { _ => return Bytes::make(0, b'\\x00') }",
        "  let b = @dan_any.attach_lossy_marker_if_needed(b_raw, t.info(), config)",
        "  @progress.begin_export(t.info().id, b.records.length(), false)",
        "  @progress.begin_batch(b.records.length())",
        "  let r : Result[Bytes, Error] = try Ok(t.export_bytes_with_config(b, config)) catch { e => Err(e) }",
        "  @progress.finish_batch()",
        "  match r {",
        '    Ok(v) => {',
        "      @progress.finish_run()",
        "      v",
        "    }",
        '    Err(_) => {',
        '      @progress.abort_run("export failed")',
        "      Bytes::make(0, b'\\x00')",
        "    }",
        "  }",
        "}",
        "",
        "fn export_ok_frame(v : Bytes) -> Bytes {",
        "  let buf : @buffer.Buffer = Buffer()",
        "  buf.write_byte(b'\\x01')",
        "  buf.write_bytesview(v[:])",
        "  buf.to_bytes()",
        "}",
        "",
        "fn export_err_frame(msg : String) -> Bytes {",
        "  let buf : @buffer.Buffer = Buffer()",
        "  buf.write_byte(b'\\x00')",
        "  let e = @utf8.encode(msg)",
        "  buf.write_bytesview(e[:])",
        "  buf.to_bytes()",
        "}",
        "",
        '#export_name("component_export_status")',
        "pub fn component_export_status(bytes : Bytes, config : Bytes) -> Bytes {",
        f"  let t : &@adapter_api.DanmakuTransformer = @target.{transformer}::new()",
        "  let b_raw = try @v3.DanmakuBundle::read(@lib.BytesReader::from_bytes(bytes)) catch {",
        '    _ => return export_err_frame("bundle decode failed")',
        "  }",
        "  let b = @dan_any.attach_lossy_marker_if_needed(b_raw, t.info(), config)",
        "  @progress.begin_export(t.info().id, b.records.length(), false)",
        "  @progress.begin_batch(b.records.length())",
        "  let r : Result[Bytes, Error] = try Ok(t.export_bytes_with_config(b, config)) catch { e => Err(e) }",
        "  @progress.finish_batch()",
        "  match r {",
        '    Ok(v) => {',
        "      @progress.finish_run()",
        "      export_ok_frame(v)",
        "    }",
        "    Err(e) => {",
        '      @progress.abort_run("export failed")',
        "      export_err_frame(e.to_string())",
        "    }",
        "  }",
        "}",
        "",
        '#export_name("set_progress_callback")',
        "pub fn set_progress_callback(cb : (Int, Int) -> Unit) -> Unit {",
        '  @progress.set_wildcard_sink(cb)',
        "}",
        "",
        '#export_name("progress_snapshot")',
        "pub fn progress_snapshot() -> Bytes {",
        "  let s = @progress.snapshot()",
        "  let buf : @buffer.Buffer = Buffer()",
        "  ignore(try { s.write(buf); Ok(()) } catch { e => Err(e) })",
        "  buf.to_bytes()",
        "}",
        "",
    ]


def plugin_wrappers(pkg_path: str) -> list[str]:
    """插件包装：manifest + PluginRequest/Response 透传 + 可选分片作业。"""
    lines = [
        "fn[T : @lib.Write] encode_bytes(msg : T) -> Bytes {",
        "  let buf : @buffer.Buffer = Buffer()",
        "  ignore(try { msg.write(buf); Ok(()) } catch { e => Err(e) })",
        "  buf.to_bytes()",
        "}",
        "",
        '#export_name("component_manifest")',
        "pub fn component_manifest() -> Bytes {",
        "  encode_bytes(@target.plugin_manifest())",
        "}",
        "",
    ]
    lines += [
        '#export_name("component_call")',
        "pub fn component_call(bytes : Bytes) -> Bytes {",
        "  let req = try @v3.PluginRequest::read(@lib.BytesReader::from_bytes(bytes)) catch {",
        "    _ => return encode_bytes(@v3.PluginResponse::PluginResponse(",
        '      @v3.PluginStatus::PLUGIN_STATUS_BAD_INPUT, Bytes::make(0, b\'\\x00\'), Bytes::make(0, b\'\\x00\'), "request decode failed",',
        "    ))",
        "  }",
        "  for entry in req.env_entries {",
        "    @env.set_env(entry.key, entry.value)",
        "  }",
        "  @progress.begin_plugin(req.plugin_id, req.method_, 0)",
        "  let resp = @target.run_plugin(req)",
        "  @progress.finish_run()",
        "  encode_bytes(resp)",
        "}",
        "",
    ]
    if has_plugin_session(pkg_path):
        stem = plugin_stem(pkg_path)
        lines += [
            "let plugin_session : Ref[@target." + stem + "PluginSession?] = Ref(None)",
            "",
            '#export_name("component_call_job")',
            "pub fn component_call_job(bytes : Bytes) -> Bytes {",
            "  let req = try @v3.PluginRequest::read(@lib.BytesReader::from_bytes(bytes)) catch {",
            "    _ => return Bytes::make(0, b'\\x00')",
            "  }",
            "  for entry in req.env_entries {",
            "    @env.set_env(entry.key, entry.value)",
            "  }",
            "  @progress.begin_plugin(req.plugin_id, req.method_, 0)",
            "  let session = try @target."
            + stem
            + "PluginSession::new(req) catch {",
            "    _ => return Bytes::make(0, b'\\x00')",
            "  }",
            "  plugin_session.val = Some(session)",
            "  be_u32(0)",
            "}",
            "",
            '#export_name("component_call_step")',
            "pub fn component_call_step(budget : Int32) -> Bytes {",
            "  let session = match plugin_session.val {",
            "    Some(s) => s",
            "    None => return Bytes::make(0, b'\\x00')",
            "  }",
            "  let r = try session.step(budget) catch {",
            "    _ => {",
            "      plugin_session.val = None",
            '      @progress.abort_run("plugin failed")',
            "      return Bytes::make(0, b'\\x00')",
            "    }",
            "  }",
            "  match r {",
            "    @adapter_api.ExportStep::Running(_, _) => Bytes::from_array([b'\\x00'])",
            "    @adapter_api.ExportStep::Done(bytes) => {",
            "      plugin_session.val = None",
            "      @progress.finish_run()",
            "      let buf : @buffer.Buffer = Buffer()",
            "      buf.write_byte(b'\\x01')",
            "      buf.write_bytesview(bytes[:])",
            "      buf.to_bytes()",
            "    }",
            "  }",
            "}",
            "",
            '#export_name("component_call_abort")',
            "pub fn component_call_abort() -> Unit {",
            "  plugin_session.val = None",
            '  @progress.abort_run("aborted")',
            "}",
            "",
            "fn be_u32(v : Int) -> Bytes {",
            "  let x = v.reinterpret_as_uint()",
            "  Bytes::from_array([",
            "    ((x >> 24) & 0xFFU).reinterpret_as_int().to_byte(),",
            "    ((x >> 16) & 0xFFU).reinterpret_as_int().to_byte(),",
            "    ((x >> 8) & 0xFFU).reinterpret_as_int().to_byte(),",
            "    (x & 0xFFU).reinterpret_as_int().to_byte(),",
            "  ])",
            "}",
            "",
        ]
    if has_register_downgrade_bytes(pkg_path):
        lines += [
            '#export_name("component_call_with_lookup")',
            "pub fn component_call_with_lookup(",
            "  bytes : Bytes,",
            "  platforms_bytes : Bytes,",
            "  dispatch : (Bytes, Bytes) -> Bytes,",
            ") -> Bytes {",
            "  let req = try @v3.PluginRequest::read(@lib.BytesReader::from_bytes(bytes)) catch {",
            "    _ => return encode_bytes(@v3.PluginResponse::PluginResponse(",
            '      @v3.PluginStatus::PLUGIN_STATUS_BAD_INPUT, Bytes::make(0, b\'\\x00\'), Bytes::make(0, b\'\\x00\'), "request decode failed",',
            "    ))",
            "  }",
            "  for entry in req.env_entries {",
            "    @env.set_env(entry.key, entry.value)",
            "  }",
            '  let raw_platforms = try @utf8.decode(platforms_bytes.clamped_view()) catch { _ => "" }',
            "  let allowed : Map[String, Bool] = Map([])",
            '  for p in raw_platforms.split("\\n") {',
            "    let name = p.to_owned()",
            '    if name != "" { allowed[name] = true }',
            "  }",
            "  @progress.begin_plugin(req.plugin_id, req.method_, 0)",
            "  let resp = @target.run_plugin_with_batch_lookup(req, fn(platform) {",
            "    if !allowed.contains(platform) {",
            "      return None",
            "    }",
            "    let p_bytes = @utf8.encode(platform)",
            "    Some(@adapter_api.wrap_downgrade_batch_bytes_fn(fn(in_bytes) { dispatch(p_bytes, in_bytes) }))",
            "  })",
            "  @progress.finish_run()",
            "  encode_bytes(resp)",
            "}",
            "",
            '#export_name("component_register_downgrade")',
            "pub fn component_register_downgrade(platform_bytes : Bytes, handler : (Bytes) -> Bytes) -> Unit {",
            "  let platform = try @utf8.decode(platform_bytes.clamped_view()) catch { _ => return }",
            "  @target.register_downgrade_bytes(platform, handler)",
            "}",
            "",
            '#export_name("component_clear_downgrades")',
            "pub fn component_clear_downgrades() -> Unit {",
            "  @target.clear_downgrades()",
            "}",
            "",
        ]
    if has_register_weight_formula_bytes(pkg_path):
        lines += [
            '#export_name("component_call_with_profiles")',
            "pub fn component_call_with_profiles(",
            "  bytes : Bytes,",
            "  profiles_bytes : Bytes,",
            ") -> Bytes {",
            "  let req = try @v3.PluginRequest::read(@lib.BytesReader::from_bytes(bytes)) catch {",
            "    _ => return encode_bytes(@v3.PluginResponse::PluginResponse(",
            '      @v3.PluginStatus::PLUGIN_STATUS_BAD_INPUT, Bytes::make(0, b\'\\x00\'), Bytes::make(0, b\'\\x00\'), "request decode failed",',
            "    ))",
            "  }",
            "  for entry in req.env_entries {",
            "    @env.set_env(entry.key, entry.value)",
            "  }",
            "  @progress.begin_plugin(req.plugin_id, req.method_, 0)",
            "  let resp = @target.run_plugin_with_profiles_bytes(req, profiles_bytes)",
            "  @progress.finish_run()",
            "  encode_bytes(resp)",
            "}",
            "",
            '#export_name("component_register_weight_formula")',
            "pub fn component_register_weight_formula(profile_bytes : Bytes) -> Unit {",
            "  @target.register_weight_formula_bytes(profile_bytes)",
            "}",
            "",
            '#export_name("component_clear_weight_formulas")',
            "pub fn component_clear_weight_formulas() -> Unit {",
            "  @target.clear_weight_formulas()",
            "}",
            "",
        ]
    lines += [
        '#export_name("set_progress_callback")',
        "pub fn set_progress_callback(cb : (Int, Int) -> Unit) -> Unit {",
        '  @progress.set_wildcard_sink(cb)',
        "}",
        "",
        '#export_name("progress_snapshot")',
        "pub fn progress_snapshot() -> Bytes {",
        "  let s = @progress.snapshot()",
        "  let buf : @buffer.Buffer = Buffer()",
        "  ignore(try { s.write(buf); Ok(()) } catch { e => Err(e) })",
        "  buf.to_bytes()",
        "}",
        "",
        '#export_name("available")',
        "pub fn available() -> Int32 { 1 }",
        "",
    ]
    return lines


FULL_API = r'''// dan-any full 组合包（自动生成）：ABI 分发 + 全部内置适配器、插件与 processing 工具。
// 对外是与纯核心 wasm 相同的标量 ABI；输入输出是 abi.Request / abi.Response 二进制。

///| 传输失败（模块内部异常；业务错误在 Response.status）
const ERR_TRANSPORT : Int32 = -1

///| 模块内输入缓冲：宿主经 alloc + input_write_byte 填充
let input_buf : Ref[FixedArray[Byte]] = Ref(FixedArray::make(0, b'\x00'))

///| 模块内输出缓冲：process 的 Response 编码
let output_buf : Ref[Bytes] = Ref(Bytes::make(0, b'\x00'))

///| 辅助组件表：npm 路径 key、<id>:info、插件 :manifest 与 processing 工具。
///| 分发的组件表只放真正的组件 key；info/manifest 这类 key 放进去会成为假适配器。
let aux_components : Ref[Map[String, (Bytes, UInt64, Bytes) -> Bytes?]] = Ref(Map([]))

let components_ready : Ref[Bool] = Ref(false)

///| ABI 版本（与 dan_any.abi.v1 协议同步演进）
#export_name("dan_any_abi_version")
pub fn dan_any_abi_version() -> Int32 {
  @abidispatch.ABI_VERSION
}

///| 分配输入缓冲：len 字节；返回容量（失败返回 0）
#export_name("dan_any_alloc")
pub fn dan_any_alloc(len : Int32) -> Int32 {
  if len < 0 {
    return 0
  }
  if len > input_buf.val.length() {
    input_buf.val = FixedArray::make(len, b'\x00')
  }
  len
}

///| 写入输入缓冲：offset 处写一个字节（0-255）；越界忽略
#export_name("dan_any_input_write_byte")
pub fn dan_any_input_write_byte(offset : Int32, byte : Int32) -> Unit {
  if offset >= 0 && offset < input_buf.val.length() {
    input_buf.val[offset] = byte.to_byte()
  }
}

fn write_u32_unchecked(buf : FixedArray[Byte], off : Int32, word : Int32) -> Unit {
  buf[off] = (word & 0xFF).to_byte()
  buf[off + 1] = ((word >> 8) & 0xFF).to_byte()
  buf[off + 2] = ((word >> 16) & 0xFF).to_byte()
  buf[off + 3] = ((word >> 24) & 0xFF).to_byte()
}

///| 批量写入输入缓冲：offset 处写 4 字节小端整数；越界忽略
#export_name("dan_any_input_write_u32")
pub fn dan_any_input_write_u32(offset : Int32, word : Int32) -> Unit {
  let buf = input_buf.val
  if offset >= 0 && buf.length() >= 4 && offset <= buf.length() - 4 {
    write_u32_unchecked(buf, offset, word)
  }
}

///| 批量写入输入缓冲：offset 处写 32 字节（8 个小端 u32）；越界忽略
#export_name("dan_any_input_write_u32x8")
pub fn dan_any_input_write_u32x8(
  offset : Int32,
  w0 : Int32,
  w1 : Int32,
  w2 : Int32,
  w3 : Int32,
  w4 : Int32,
  w5 : Int32,
  w6 : Int32,
  w7 : Int32,
) -> Unit {
  let buf = input_buf.val
  if offset >= 0 && buf.length() >= 32 && offset <= buf.length() - 32 {
    write_u32_unchecked(buf, offset, w0)
    write_u32_unchecked(buf, offset + 4, w1)
    write_u32_unchecked(buf, offset + 8, w2)
    write_u32_unchecked(buf, offset + 12, w3)
    write_u32_unchecked(buf, offset + 16, w4)
    write_u32_unchecked(buf, offset + 20, w5)
    write_u32_unchecked(buf, offset + 24, w6)
    write_u32_unchecked(buf, offset + 28, w7)
  }
}

///| 执行：input_len 字节的 Request → Response 写入输出缓冲。
///| 返回 0 表示传输成功（业务状态见 Response.status）；-1 为传输失败。
#export_name("dan_any_process")
pub fn dan_any_process(input_len : Int32) -> Int32 {
  if input_len < 0 || input_len > input_buf.val.length() {
    return ERR_TRANSPORT
  }
  let input = Bytes::from_array(input_buf.val[:input_len])
  ensure_components()
  // 空 Response 是合法编码（全默认字段不编码），不能视为传输失败
  output_buf.val = handle(input)
  0
}

///| 读取：输出结果的字节长度
#export_name("dan_any_result_len")
pub fn dan_any_result_len() -> Int32 {
  output_buf.val.length()
}

///| 读取：输出结果 offset 处的字节（0-255）；越界返回 -1
#export_name("dan_any_result_read_byte")
pub fn dan_any_result_read_byte(offset : Int32) -> Int32 {
  match output_buf.val.get(offset) {
    Some(b) => b.to_int()
    None => -1
  }
}

///| 批量读取：输出结果 offset 处的 4 字节小端整数；越界返回 0
#export_name("dan_any_result_read_u32")
pub fn dan_any_result_read_u32(offset : Int32) -> Int32 {
  let b = output_buf.val
  if offset >= 0 && b.length() >= 4 && offset <= b.length() - 4 {
    b[offset].to_int() |
    (b[offset + 1].to_int() << 8) |
    (b[offset + 2].to_int() << 16) |
    (b[offset + 3].to_int() << 24)
  } else {
    0
  }
}

///| 释放：清空输出缓冲（超大输入缓冲一并归零，常规输入缓冲复用避免反复 zero-fill）
#export_name("dan_any_release")
pub fn dan_any_release() -> Unit {
  if input_buf.val.length() > 8 * 1024 * 1024 {
    input_buf.val = FixedArray::make(0, b'\x00')
  }
  output_buf.val = Bytes::make(0, b'\x00')
}

///| 辅助 key 的组件调用由本包应答，其余已解码请求直接交给 ABI 分发，避免二次解码。
fn handle(input : Bytes) -> Bytes {
  let decoded : Result[@abiv1.Request, Error] = try Ok(
    @abiv1.Request::read(@lib.BytesReader::from_bytes(input)),
  ) catch {
    e => Err(e)
  }
  let req = match decoded {
    Ok(req) => req
    Err(_) => return @abidispatch.request_decode_error_response()
  }
  let call = match req.payload {
    @abiv1.Request_Payload::ComponentCall(c) => c
    _ => return @abidispatch.handle_request_decoded(req)
  }
  match aux_components.val.get(call.component_id) {
    Some(handler) =>
      match handler(call.payload, call.import_seed, call.config) {
        Some(result) => {
          let resp : @abiv1.Response = {
            ..@abiv1.Response::default(),
            status: @abiv1.AbiStatus::ABI_STATUS_OK,
            payload: @abiv1.Response_Payload::Bytes(@abiv1.BytesPayload::BytesPayload(result)),
          }
          let buf : @buffer.Buffer = Buffer()
          let written : Result[Unit, Error] = try Ok(resp.write(buf)) catch {
            e => Err(e)
          }
          match written {
            Ok(_) => buf.to_bytes()
            Err(_) => @abidispatch.handle_request_decoded(req)
          }
        }
        None => @abidispatch.handle_request_decoded(req)
      }
    None => @abidispatch.handle_request_decoded(req)
  }
}

///| 注册一个适配器。分发表用 id / <id>:detect / <id>:export / <id>:export:checked；辅助表用 npm key。
fn register_adapter(
  npm_key : String,
  info : () -> Bytes,
  imp : (Bytes, UInt64, Bytes) -> Bytes,
  det : ((Bytes) -> Int32)?,
  exp : ((Bytes, Bytes) -> Bytes)?,
  exp_checked : ((Bytes, Bytes) -> Bytes)?,
  job : ((Bytes, Bytes) -> Bytes, (Int32) -> Bytes, () -> Unit)?,
) -> Unit {
  let text = @utf8.decode_lossy(info())
  let sb = StringBuilder()
  for ch in text {
    if ch == '|' {
      break
    }
    sb.write_char(ch)
  }
  let id = sb.to_string()
  let import_handler : (Bytes, UInt64, Bytes) -> Bytes? = fn(payload, seed, config) { Some(imp(payload, seed, config)) }
  let info_handler : (Bytes, UInt64, Bytes) -> Bytes? = fn(_payload, _seed, _config) { Some(info()) }
  @abidispatch.register_component(id, import_handler)
  aux_components.val[npm_key] = import_handler
  aux_components.val[npm_key + ":info"] = info_handler
  aux_components.val[id + ":info"] = info_handler
  match det {
    Some(det) => {
      let detect_handler : (Bytes, UInt64, Bytes) -> Bytes? = fn(payload, _seed, _config) {
        Some(
          Bytes::from_array([
            if det(payload) != 0 {
              b'\x01'
            } else {
              b'\x00'
            },
          ]),
        )
      }
      @abidispatch.register_component(id + ":detect", detect_handler)
      aux_components.val[npm_key + ":detect"] = detect_handler
    }
    None => ()
  }
  match exp {
    Some(exp) => {
      let export_handler : (Bytes, UInt64, Bytes) -> Bytes? = fn(payload, _seed, config) { Some(exp(payload, config)) }
      @abidispatch.register_component(id + ":export", export_handler)
      aux_components.val[npm_key + ":export"] = export_handler
      match exp_checked {
        Some(exp_checked) => {
          let checked_handler : (Bytes, UInt64, Bytes) -> Bytes? = fn(payload, _seed, config) { Some(exp_checked(payload, config)) }
          @abidispatch.register_component(id + ":export:checked", checked_handler)
          aux_components.val[npm_key + ":export:checked"] = checked_handler
        }
        None => ()
      }
      match job {
        Some((begin, step, abort)) =>
          @abidispatch.register_component_job(id + ":export", begin, step, abort)
        None => ()
      }
    }
    None => ()
  }
}

///| 注册一个插件：插件 id 进分发表，npm 路径 key 与 :manifest 进辅助表。
fn register_plugin(
  npm_key : String,
  plugin_id : String,
  call : (Bytes) -> Bytes,
  manifest : (() -> Bytes)?,
  job : ((Bytes) -> Bytes, (Int32) -> Bytes, () -> Unit)?,
) -> Unit {
  let handler : (Bytes, UInt64, Bytes) -> Bytes? = fn(payload, _seed, _config) { Some(call(payload)) }
  @abidispatch.register_component(plugin_id, handler)
  aux_components.val[npm_key] = handler
  match manifest {
    Some(manifest) => {
      let manifest_handler : (Bytes, UInt64, Bytes) -> Bytes? = fn(_payload, _seed, _config) { Some(manifest()) }
      aux_components.val[npm_key + ":manifest"] = manifest_handler
      aux_components.val[plugin_id + ":manifest"] = manifest_handler
    }
    None => ()
  }
  match job {
    Some((begin, step, abort)) =>
      @abidispatch.register_component_job(plugin_id, fn(payload, _config) { begin(payload) }, step, abort)
    None => ()
  }
}

///| 注册 core/processing 的工具函数：只进辅助表。
fn register_processing(
  extract : (Bytes) -> Bytes,
  filter : (Bytes) -> Bytes,
) -> Unit {
  let extract_handler : (Bytes, UInt64, Bytes) -> Bytes? = fn(payload, _seed, _config) { Some(extract(payload)) }
  let filter_handler : (Bytes, UInt64, Bytes) -> Bytes? = fn(payload, _seed, _config) { Some(filter(payload)) }
  aux_components.val["__EXTRACT_ID__"] = extract_handler
  aux_components.val["__FILTER_ID__"] = filter_handler
}

///| 注册 core/digest 的工具函数：只进辅助表。
fn register_digest(
  semantic : (Bytes) -> Bytes,
  fill_bundle : (Bytes) -> Bytes,
) -> Unit {
  aux_components.val["__DIGEST_SEMANTIC_ID__"] = fn(payload, _seed, _config) { Some(semantic(payload)) }
  aux_components.val["__DIGEST_FILL_ID__"] = fn(payload, _seed, _config) { Some(fill_bundle(payload)) }
}

///| 组件注册是惰性的：首次 process 时执行一次。
fn ensure_components() -> Unit {
  if components_ready.val {
    return
  }
  components_ready.val = true
/*REGS*/
}
'''


def alias(npm_path: str) -> str:
    return "c_" + re.sub(r"[-/]", "_", npm_path)


def write_full(data, target_pkgs):
    adapters, plugins, processing, digest = [], [], None, None
    for npm_path, _, adapter, transformer in target_pkgs:
        if adapter:
            adapters.append((npm_path, transformer is not None))
        elif wrapper_has(npm_path, "component_call"):
            plugins.append(npm_path)
        elif npm_path == "core/processing":
            processing = npm_path
        elif npm_path == "core/digest":
            digest = npm_path
    if processing is None:
        raise ValueError("full 组合包需要 core/processing 包装")
    if digest is None:
        raise ValueError("full 组合包需要 core/digest 包装")
    imports = [
        '  "ani-uni/dan-any/v3/bindings/abi/src/dispatch" @abidispatch,',
        '  "ani-uni/dan-any/v3/core/dan-any-core/src/progress" @progress,',
        '  "ani-uni/dan-any/v3/generated/dan-any-proto/src/dan_any/abi/v1" @abiv1,',
        '  "moonbitlang/protobuf" @lib,',
        '  "moonbitlang/core/buffer" @buffer,',
        '  "moonbitlang/core/encoding/utf8" @utf8,',
    ]
    linked = adapters + [(p, False) for p in plugins] + [(processing, False), (digest, False)]
    imports += [
        f'  "ani-uni/dan-any/v3/bindings/exports/{p}/src/api" @{alias(p)},' for p, _ in linked
    ]
    regs = []
    for npm_path, has_export in adapters:
        a = f"@{alias(npm_path)}"
        det = f"Some({a}.component_detect)" if wrapper_has(npm_path, "component_detect") else "None"
        exp = f"Some({a}.component_export_with_config)" if has_export else "None"
        exp_checked = (
            f"Some({a}.component_export_status)"
            if has_export and wrapper_has(npm_path, "component_export_status")
            else "None"
        )
        job = (
            f"Some(({a}.component_export_job_with_config, {a}.component_export_step, {a}.component_export_abort))"
            if has_export and wrapper_has(npm_path, "component_export_job")
            else "None"
        )
        regs.append(
            f'  register_adapter("{NPM_KEY_PREFIX}{npm_path}", {a}.component_info, '
            f"{a}.component_import_with_config, {det}, {exp}, {exp_checked}, {job})"
        )
    for npm_path in plugins:
        a = f"@{alias(npm_path)}"
        job = (
            f"Some(({a}.component_call_job, {a}.component_call_step, {a}.component_call_abort))"
            if wrapper_has(npm_path, "component_call_job")
            else "None"
        )
        manifest = f"Some({a}.component_manifest)" if wrapper_has(npm_path, "component_manifest") else "None"
        regs.append(
            f'  register_plugin("{NPM_KEY_PREFIX}{npm_path}", "{plugin_id(npm_path)}", '
            f"{a}.component_call, {manifest}, {job})"
        )
    if "plugins/native-downgrade" in plugins:
        nd = f"@{alias('plugins/native-downgrade')}"
        regs.append("  let downgrade_platforms : Array[String] = []")
        for npm_path, _ in adapters:
            if wrapper_has(npm_path, "component_downgrade"):
                a = f"@{alias(npm_path)}"
                regs.append(
                    f"  {{ let p_bytes = {a}.component_downgrade_platform(); "
                    f"let p = try @utf8.decode(p_bytes.clamped_view()) catch {{ _ => \"\" }}; "
                    f"{nd}.component_register_downgrade(p_bytes, {a}.component_downgrade); "
                    f'aux_components.val["{NPM_KEY_PREFIX}{npm_path}:downgrade"] = fn(payload, _seed, _config) {{ Some({a}.component_downgrade(payload)) }}; '
                    f'aux_components.val["{NPM_KEY_PREFIX}{npm_path}:downgrade_platform"] = fn(_payload, _seed, _config) {{ Some(p_bytes) }}; '
                    f'if p != "" {{ if !downgrade_platforms.contains(p) {{ downgrade_platforms.push(p) }}; '
                    f'aux_components.val["{NPM_KEY_PREFIX}adapters/all:downgrade:" + p] = fn(payload, _seed, _config) {{ Some({a}.component_downgrade(payload)) }} }} }}'
                )
        regs.append(
            f'  aux_components.val["{NPM_KEY_PREFIX}adapters/all:downgrade_platforms"] = fn(_payload, _seed, _config) {{ Some(@utf8.encode(downgrade_platforms.join("\\n"))) }}'
        )
    if "plugins/weight-formula" in plugins:
        wf = f"@{alias('plugins/weight-formula')}"
        regs.append("  let weight_formula_platforms : Array[String] = []")
        for npm_path, _ in adapters:
            if wrapper_has(npm_path, "component_weight_formula"):
                a = f"@{alias(npm_path)}"
                regs.append(
                    f"  {{ let p_bytes = {a}.component_weight_formula_platform(); "
                    f"let p = try @utf8.decode(p_bytes.clamped_view()) catch {{ _ => \"\" }}; "
                    f"let spec_bytes = {a}.component_weight_formula(); "
                    f"{wf}.component_register_weight_formula(spec_bytes); "
                    f'aux_components.val["{NPM_KEY_PREFIX}{npm_path}:weight_formula"] = fn(_payload, _seed, _config) {{ Some(spec_bytes) }}; '
                    f'aux_components.val["{NPM_KEY_PREFIX}{npm_path}:weight_formula_platform"] = fn(_payload, _seed, _config) {{ Some(p_bytes) }}; '
                    f'if p != "" {{ if !weight_formula_platforms.contains(p) {{ weight_formula_platforms.push(p) }}; '
                    f'aux_components.val["{NPM_KEY_PREFIX}adapters/all:weight_formula:" + p] = fn(_payload, _seed, _config) {{ Some(spec_bytes) }} }} }}'
                )
        regs.append(
            f'  aux_components.val["{NPM_KEY_PREFIX}adapters/all:weight_formula_platforms"] = fn(_payload, _seed, _config) {{ Some(@utf8.encode(weight_formula_platforms.join("\\n"))) }}'
        )
    p = f"@{alias(processing)}"
    regs.append(f"  register_processing({p}.extract_dedupe_keys_wrap, {p}.filter_by_keys_wrap)")
    dg = f"@{alias(digest)}"
    regs.append(f"  register_digest({dg}.semantic_digest_wrap, {dg}.fill_bundle_digests_wrap)")
    FULL_PKG_DIR = WRAPPERS / "full" / "src" / "api"
    FULL_PKG_DIR.mkdir(parents=True, exist_ok=True)
    (FULL_PKG_DIR / "moon.pkg").write_text(
        'pkgtype(kind: "foreign_library")\n\nimport {\n' + "\n".join(imports) + "\n}\n"
        'warnings = "-deprecated_syntax-unused_package-unused_package"\n',
        encoding="utf-8",
    )
    api = FULL_API.replace("/*REGS*/", "\n".join(regs))
    api = api.replace("__EXTRACT_ID__", PROCESSING_IDS["extract_dedupe_keys_wrap"])
    api = api.replace("__FILTER_ID__", PROCESSING_IDS["filter_by_keys_wrap"])
    api = api.replace("__DIGEST_SEMANTIC_ID__", DIGEST_IDS["semantic_digest_wrap"])
    api = api.replace("__DIGEST_FILL_ID__", DIGEST_IDS["fill_bundle_digests_wrap"])
    (FULL_PKG_DIR / "api.mbt").write_text(api, encoding="utf-8")
    return len(adapters), len(plugins)


def verify_discovery(data, target_pkgs):
    adapters = [(n, t) for n, _, a, t in target_pkgs if a]
    transformers = [n for n, _, a, t in target_pkgs if t]
    if len(adapters) != len(data["adapters"]):
        raise ValueError(
            f"adapter 发现数 {len(adapters)} != manifest 声明 {len(data['adapters'])}"
        )
    for entry in data["adapters"]:
        if not any(n == entry["npmPath"] for n, _ in adapters):
            raise ValueError(f"adapter {entry['npmPath']} 未从 .mbti 发现")
    print(
        f"discovered {len(adapters)} adapters, {len(transformers)} transformers, "
        f"{len(data['plugins'])} plugins"
    )


LITE_STANDALONE_PLUGINS = ("script-convert", "watermark")


def write_lite_subpath_wrappers(data):
    """Generate per-adapter/exporter modular exports in bindings/lite/src/api/api_js_modular.mbt
    plus standalone MoonBit JS wrappers for Node cold-start-sensitive watermark & script-convert."""
    lite_api_dir = ROOT / "bindings" / "lite" / "src" / "api"
    lines = [
        "// Auto-generated per-adapter & per-exporter Lite JS exports (tree-shakeable).",
        "",
        "fn throw_empty_arr(msg : String) -> @scan.JsVal {",
        "  @scan.js_throw_error(msg)",
        "  @scan.js_empty_array()",
        "}",
        "",
        "fn throw_empty_bytes(msg : String) -> Bytes {",
        "  @scan.js_throw_error(msg)",
        "  Bytes::make(0, b'\x00')",
        "}",
        "",
    ]
    opts_exporters = {"bili-xml", "ddplay-json", "generic-ass"}
    for entry in data["adapters"]:
        aid = entry["id"]
        slug = aid.removeprefix("dan_any.adapter.")
        snake = slug.replace("-", "_")
        is_json = slug.endswith("-json") or slug == "bili-json-up"
        if is_json:
            fn_js = f"parse_{snake}_js"
            lines += [
                f'#export_name("js_lite_adapter_{snake}")',
                f"pub fn js_lite_adapter_{snake}(bytes : Bytes, allow_lossy : Bool) -> @scan.JsVal {{",
                f"  match @adapters.import_single_json_bytes_js(bytes, @adapters.{fn_js}, allow_lossy_reimport=allow_lossy) {{",
                "    Ok(records) => @liteabi.records_to_js(records)",
                "    Err(msg) => throw_empty_arr(msg)",
                "  }",
                "}",
                "",
                f'#export_name("js_lite_adapter_{snake}_obj")',
                f"pub fn js_lite_adapter_{snake}_obj(parsed : @scan.JsVal, allow_lossy : Bool) -> @scan.JsVal {{",
                f"  match @adapters.import_single_json_object_js(parsed, @adapters.{fn_js}, allow_lossy_reimport=allow_lossy) {{",
                "    Ok(records) => @liteabi.records_to_js(records)",
                "    Err(msg) => throw_empty_arr(msg)",
                "  }",
                "}",
                "",
            ]
        else:
            parse_snake = "bili_pb" if slug == "bili-pb-bstar" else snake
            lines += [
                f'#export_name("js_lite_adapter_{snake}")',
                f"pub fn js_lite_adapter_{snake}(bytes : Bytes, allow_lossy : Bool) -> @scan.JsVal {{",
                f"  match @adapters.guard_lossy_reimport(@adapters.parse_{parse_snake}_bytes(bytes), allow_lossy) {{",
                "    Ok(records) => @liteabi.records_to_js(records)",
                "    Err(msg) => throw_empty_arr(msg)",
                "  }",
                "}",
                "",
            ]
        if entry.get("canExport"):
            exp_snake = "bili_pb" if slug == "bili-pb-bstar" else snake
            fmt_fn = (
                f"@exporters.export_{exp_snake}"
                if slug in opts_exporters
                else f"fn(recs, _opts) {{ @exporters.export_{exp_snake}(recs) }}"
            )
            lines += [
                f'#export_name("js_lite_exporter_{snake}")',
                f"pub fn js_lite_exporter_{snake}(records_js : @scan.JsVal, opts_bytes : Bytes) -> Bytes {{",
                "  let opts = @model.parse_export_options(opts_bytes)",
                f'  match @exporters.export_single_lite(@liteabi.js_to_records(records_js), "{aid}", opts, {fmt_fn}) {{',
                "    Ok(out) => out",
                "    Err(msg) => throw_empty_bytes(msg)",
                "  }",
                "}",
                "",
            ]
    (lite_api_dir / "api_js_modular.mbt").write_text("\n".join(lines), encoding="utf-8")

    # Standalone lightweight MoonBit JS packages for watermark & script-convert (zero full-lite preload on Node).
    standalone_specs = {
        "script-convert": (
            [
                '  "ani-uni/dan-any/v3/core/dan-any-lite/src/abi" @liteabi,',
                '  "ani-uni/dan-any/v3/core/dan-any-lite/src/process",',
                '  "ani-uni/dan-any/v3/core/dan-any-lite/src/scan",',
            ],
            [
                '#export_name("convert_script_text")',
                "pub fn convert_script_text(text : String, direction : String, custom_raw : String, regional : Bool) -> String {",
                "  @liteabi.convert_script_text(text, direction, custom_raw, regional~)",
                "}",
                "",
                '#export_name("convert_script_records")',
                "pub fn convert_script_records(records_js : @scan.JsVal, opts_js : @scan.JsVal) -> @scan.JsVal {",
                "  let records = @liteabi.js_to_records(records_js)",
                "  let opts = @liteabi.js_to_script_convert_options(opts_js)",
                "  let (out, report) = @process.run_script_convert_lite(records, opts)",
                "  @scan.js_pair_int(@liteabi.records_to_js(out), report.script_converted)",
                "}",
            ],
        ),
        "watermark": (
            [
                '  "ani-uni/dan-any/v3/core/dan-any-lite/src/abi" @liteabi,',
                '  "ani-uni/dan-any/v3/core/dan-any-lite/src/process",',
                '  "ani-uni/dan-any/v3/core/dan-any-lite/src/scan",',
            ],
            [
                '#export_name("inject_watermark_records")',
                "pub fn inject_watermark_records(records_js : @scan.JsVal, opts_js : @scan.JsVal) -> @scan.JsVal {",
                "  let records = @liteabi.js_to_records(records_js)",
                "  let opts = @liteabi.js_to_watermark_options(opts_js)",
                "  let (out, report) = @process.run_watermark_inject_lite(records, opts)",
                "  @scan.js_pair_int(@liteabi.records_to_js(out), report.watermarks_injected)",
                "}",
                "",
                '#export_name("verify_watermark_records")',
                "pub fn verify_watermark_records(records_js : @scan.JsVal, secret : String, expected_resource_key : String) -> String {",
                "  let records = @liteabi.js_to_records(records_js)",
                "  let expected = if expected_resource_key.length() > 0 { Some(expected_resource_key) } else { None }",
                "  @process.verify_watermark_lite(records, secret, expected)",
                "}",
                "",
                '#export_name("strip_watermark_records")',
                "pub fn strip_watermark_records(records_js : @scan.JsVal) -> @scan.JsVal {",
                "  let records = @liteabi.js_to_records(records_js)",
                "  @liteabi.records_to_js(@process.strip_watermark_lite(records))",
                "}",
            ],
        ),
    }
    for name in LITE_STANDALONE_PLUGINS:
        imports, body = standalone_specs[name]
        d = WRAPPERS / "lite" / "plugins" / name / "src" / "api"
        d.mkdir(parents=True, exist_ok=True)
        (d / "moon.pkg").write_text(
            'pkgtype(kind: "foreign_library")\n\nimport {\n'
            + "\n".join(imports)
            + '\n}\noptions(\n  targets: {\n    "api.mbt": [ "js" ],\n  },\n)\nwarnings = "-deprecated_syntax-unused_package"\n',
            encoding="utf-8",
        )
        (d / "api.mbt").write_text(
            "\n".join([f"// Auto-generated standalone Lite plugin JS wrapper: dan_any.plugin.{name}", ""] + body + [""]),
            encoding="utf-8",
        )


def main():
    if not MANIFEST.exists():
        raise ValueError(f"缺少 {MANIFEST}")
    data, rows = load_manifest()
    global PLUGIN_METHODS
    PLUGIN_METHODS = load_plugin_methods()
    target_pkgs = []
    for npm_path, pkg_path in rows:
        a, t = mbti_types(pkg_path)
        write_wrapper(npm_path, pkg_path, a, t)
        target_pkgs.append((npm_path, pkg_path, a, t))
    verify_discovery(data, target_pkgs)
    na, np = write_full(data, target_pkgs)
    write_lite_subpath_wrappers(data)
    print(f"generated {len(target_pkgs)} wrappers + full bundle ({na} adapters, {np} plugins) + lite modular & standalone wrappers")


if __name__ == "__main__":
    main()
