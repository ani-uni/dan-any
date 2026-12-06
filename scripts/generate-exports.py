#!/usr/bin/env python3
"""Generate MoonBit foreign_library wrappers + TS subpath entries for npm exports.

Reads scripts/exports-manifest.tsv. For adapters, wraps the 4-function component ABI
(info/detect/import/export). For core/plugins, wraps pub functions that have a safe
binary/scalar signature via a small hand-written mapping in CORE_FUNCS.
Also generates the `full` bundle: ABI dispatch + every component wrapper linked into
one module, exporting the same 7 scalar functions as the core-only wasm.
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

# full 组合包：ABI 分发 + 全部组件包装链成一个模块。
FULL_PKG_DIR = WRAPPERS / "full" / "src" / "api"
# 辅助表里按 npm 路径注册的 key 前缀（TS 子路径封装用；见 generate-export-ts.py 的同名常量）。
NPM_KEY_PREFIX = "npm:"
# core/processing 两个工具在辅助表里的 key。
PROCESSING_IDS = {
    "extract_dedupe_keys_wrap": "dan_any.core.processing.extract_dedupe_keys",
    "filter_by_keys_wrap": "dan_any.core.processing.filter_by_keys",
}
# 具备逐 item 单遍解析能力的适配器（npm 路径）。full 包会直接链接其源码并注册 streaming。
STREAMING_NPM_PATHS = {
    "adapters/bili/xml",
    "adapters/danuni/v2-json",
    "adapters/ddplay/json",
    "adapters/dplayer/json",
    "adapters/aiyifan/json",
    "adapters/animeko/json",
    "adapters/artplayer/json",
    "adapters/baha/json",
    "adapters/bili/json-up",
    "adapters/hanjutv/json",
    "adapters/hongguo/json",
    "adapters/leshi/json",
    "adapters/maiduidui/json",
    "adapters/mgtv/json",
    "adapters/migu/json",
    "adapters/renren/json",
    "adapters/sohu/json",
    "adapters/tencent/json",
    "adapters/vod/json",
    "adapters/xigua/json",
    "adapters/generic/ass",
    "adapters/bili/pb",
    "adapters/bili/pb-bstar",
    "adapters/bili/pb-command",
    "adapters/iqiyi/pb",
    "adapters/tencent/pb",
    "adapters/danuni/v2-pb",
    "adapters/xigua/pb",
}

FULL_API = r'''// dan-any full 组合包（自动生成）：ABI 分发 + 全部内置适配器、插件与 processing 工具。
// 对外是与纯核心 wasm 相同的标量 ABI，不改 ABI 协议；输入输出是 Request / Response 二进制。

///| 传输失败（模块内部异常；业务错误在 Response.status）
const ERR_TRANSPORT : Int32 = -1

///| 模块内输入缓冲：宿主经 alloc + input_write_byte 填充
let input_buf : Ref[FixedArray[Byte]] = Ref(FixedArray::make(0, b'\x00'))

///| 模块内输出缓冲：process 的 Response 编码
let output_buf : Ref[Bytes] = Ref(Bytes::make(0, b'\x00'))

///| 辅助组件表：npm 路径 key、<id>:info 与 processing 工具。
///| 分发的组件表只放 JS 宿主注册全部子路径 component 后会得到的那套 key——分发会把组件表里的
///| 每个 key 当成适配器自动注册，info 这类 key 放进去会成为对任何输入都命中的假适配器。
let aux_components : Ref[Map[String, (Bytes) -> Bytes?]] = Ref(Map([]))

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
  input_buf.val = FixedArray::make(len, b'\x00')
  len
}

///| 写入输入缓冲：offset 处写一个字节（0-255）；越界忽略
#export_name("dan_any_input_write_byte")
pub fn dan_any_input_write_byte(offset : Int32, byte : Int32) -> Unit {
  if offset >= 0 && offset < input_buf.val.length() {
    input_buf.val[offset] = byte.to_byte()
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

///| 释放：清空输入与输出缓冲；释放后宿主不得再读取结果
#export_name("dan_any_release")
pub fn dan_any_release() -> Unit {
  input_buf.val = FixedArray::make(0, b'\x00')
  output_buf.val = Bytes::make(0, b'\x00')
}

///| 辅助 key 的组件调用由本包应答，其余请求原样交给 ABI 分发。
///| Request 只有几个字段、bytes 字段是拷贝，这里多解码一次的代价可以忽略。
fn handle(input : Bytes) -> Bytes {
  let decoded : Result[@abiv1.Request, Error] = try Ok(
    @abiv1.Request::read(@lib.BytesReader::from_bytes(input)),
  ) catch {
    e => Err(e)
  }
  let req = match decoded {
    Ok(req) => req
    Err(_) => return @abidispatch.handle_request(input)
  }
  match req.op {
    @abiv1.OP_COMPONENT_CALL => ()
    _ => return @abidispatch.handle_request(input)
  }
  match aux_components.val.get(req.component_id.unwrap_or("")) {
    Some(handler) =>
      match handler(req.component_payload) {
        Some(result) => {
          let resp : @abiv1.Response = {
            ..@abiv1.Response::default(),
            status: 0,
            component_result: Some(result),
            progress_state: Some(@progress.snapshot()),
          }
          let buf : @buffer.Buffer = Buffer()
          let written : Result[Unit, Error] = try Ok(resp.write(buf)) catch {
            e => Err(e)
          }
          match written {
            Ok(_) => buf.to_bytes()
            Err(_) => @abidispatch.handle_request(input)
          }
        }
        None => @abidispatch.handle_request(input)
      }
    None => @abidispatch.handle_request(input)
  }
}

///| ABI 组件帧：u32_be(id_len) + id + payload；取出 payload。
fn unframe(payload : Bytes) -> Bytes {
  if payload.length() < 4 {
    return Bytes::make(0, b'\x00')
  }
  let id_len =
    (payload[0].to_int() << 24) |
    (payload[1].to_int() << 16) |
    (payload[2].to_int() << 8) |
    payload[3].to_int()
  if id_len < 0 || 4 + id_len > payload.length() {
    return Bytes::make(0, b'\x00')
  }
  Bytes::from_iter(payload[4 + id_len:].to_array().iter())
}

///| 注册一个适配器。分发表用适配器 id 与 transformer id（同 JS 宿主注册子路径 component）；
///| 辅助表用 npm 路径 key 与 <id>:info（同 TS 子路径封装发出的调用）。
fn register_adapter(
  npm_key : String,
  info : () -> Bytes,
  imp : (Bytes) -> Bytes,
  det : ((Bytes) -> Int32)?,
  exp : ((Bytes) -> Bytes)?,
  job : ((Bytes) -> Bytes, (Int32) -> Bytes, () -> Unit)?,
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
  let slug = if id.has_prefix("dan_any.adapter.") {
    id[16:].to_owned()
  } else {
    id
  }
  let import_handler : (Bytes) -> Bytes? = fn(payload) { Some(imp(unframe(payload))) }
  let info_handler : (Bytes) -> Bytes? = fn(_payload) { Some(info()) }
  @abidispatch.register_component(id, import_handler)
  aux_components.val[npm_key] = import_handler
  aux_components.val[npm_key + ":info"] = info_handler
  aux_components.val[id + ":info"] = info_handler
  match det {
    Some(det) => {
      let detect_handler : (Bytes) -> Bytes? = fn(payload) {
        Some(
          Bytes::from_array([
            if det(unframe(payload)) != 0 {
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
      let export_handler : (Bytes) -> Bytes? = fn(payload) {
        Some(exp(unframe(payload)))
      }
      @abidispatch.register_component("dan_any.transformer." + slug, export_handler)
      aux_components.val[npm_key + ":export"] = export_handler
      match job {
        Some((begin, step, abort)) =>
          @abidispatch.register_component_job(
            "dan_any.transformer." + slug, begin, step, abort,
          )
        None => ()
      }
    }
    None => ()
  }
}

///| 注册一个插件：插件 id 进分发表（同 JS 宿主 registerPluginModule），npm 路径 key 进辅助表。
///| payload 是 PluginRequest 二进制，原样透传。
fn register_plugin(
  npm_key : String,
  plugin_id : String,
  call : (Bytes) -> Bytes,
  job : ((Bytes) -> Bytes, (Int32) -> Bytes, () -> Unit)?,
) -> Unit {
  let handler : (Bytes) -> Bytes? = fn(payload) { Some(call(payload)) }
  @abidispatch.register_component(plugin_id, handler)
  aux_components.val[npm_key] = handler
  match job {
    Some((begin, step, abort)) =>
      @abidispatch.register_component_job(plugin_id, begin, step, abort)
    None => ()
  }
}

///| 注册 core/processing 的工具函数：只进辅助表（JS 包不把它们注册进核心）。
fn register_processing(
  extract : (Bytes) -> Bytes,
  filter : (Bytes) -> Bytes,
) -> Unit {
  let extract_handler : (Bytes) -> Bytes? = fn(payload) { Some(extract(payload)) }
  let filter_handler : (Bytes) -> Bytes? = fn(payload) { Some(filter(payload)) }
  aux_components.val["__EXTRACT_ID__"] = extract_handler
  aux_components.val["__FILTER_ID__"] = filter_handler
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


def wrapper_has(npm_path: str, name: str) -> bool:
    mbt = WRAPPERS / npm_path / "src" / "api" / "api.mbt"
    return mbt.exists() and f'#export_name("{name}")' in mbt.read_text(encoding="utf-8")


def has_export_session(pkg_path: str, transformer: str | None) -> bool:
    """适配器包是否提供 <Transformer>ExportSession（可分片导出）。"""
    if not transformer:
        return False
    mbti = ROOT / pkg_path.replace("ani-uni/dan-any/", "") / "pkg.generated.mbti"
    if not mbti.exists():
        return False
    stem = transformer.removesuffix("Transformer").removesuffix("Adapter")
    text = mbti.read_text(encoding="utf-8")
    return (
        f"pub struct {stem}ExportSession" in text
        and f"pub fn {stem}ExportSession::step(" in text
    )


def has_plugin_session(pkg_path: str) -> bool:
    """插件包是否提供 <Stem>PluginSession（可分片插件调用）。"""
    mbti = ROOT / pkg_path.replace("ani-uni/dan-any/", "") / "pkg.generated.mbti"
    if not mbti.exists():
        return False
    text = mbti.read_text(encoding="utf-8")
    return "PluginSession" in text and "PluginSession::step(" in text


def plugin_stem(pkg_path: str) -> str:
    """从 .mbti 里取 <Stem>PluginSession 的 Stem。"""
    mbti = ROOT / pkg_path.replace("ani-uni/dan-any/", "") / "pkg.generated.mbti"
    text = mbti.read_text(encoding="utf-8")
    import re as _re

    m = _re.search(r"pub struct (\w+)PluginSession", text)
    return m.group(1) if m else ""


def plugin_id(npm_path: str) -> str:
    """插件 npm 子路径 → 插件 id（plugins/<name> → dan_any.plugin.<name>）。"""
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
            '  "ani-uni/dan-any/generated/dan-any-proto/src/dan_any/v3" @v3,',
            '  "moonbitlang/protobuf" @lib,',
            '  "moonbitlang/core/buffer" @buffer,',
        ]
    if adapter or transformer or is_plugin or npm_path == "core/processing":
        # 包装层统一上报进度状态（begin_run / 阶段 / 计数）。
        imports.append('  "ani-uni/dan-any/core/dan-any-core/src/progress" @progress,')
    if (adapter or transformer) or (is_plugin and has_plugin_session(pkg_path)):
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
                "pub fn component_import(bytes : Bytes) -> Bytes {",
                f"  let a : &@adapter_api.DanmakuAdapter = @target.{adapter}::new()",
                "  let nested = @progress.begin_import(a.info().id, 0U)",
                "  let idp = @identity.DeterministicRecordIdProvider::new(0L)",
                "  let r : Result[@v3.ImportBatch, Error] = try Ok(a.import_bytes(bytes, idp)) catch { e => Err(e) }",
                "  match r {",
                "    Ok(b) => {",
                "      @progress.set_records_total(b.records.length())",
                "      if !nested {",
                "        @progress.finish_run()",
                "      }",
                "      let attachments = b.attachments",
                "      attachments.push({ sha256: Bytes::make(32, b'\\x00'), data: bytes })",
                "      encode_batch({ ..b, attachments })",
                "    }",
                '    Err(_) => {',
                '      @progress.abort_run("import failed")',
                "      Bytes::make(0, b'\\x00')",
                "    }",
                "  }",
                "}",
                "",
            ]
        if transformer and has_export_session(pkg_path, transformer):
            stem = transformer.removesuffix("Transformer").removesuffix("Adapter")
            lines += [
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
                "  let b = try @v3.ImportBatch::read(@lib.BytesReader::from_bytes(bytes)) catch {",
                "    _ => return Bytes::make(0, b'\\x00')",
                "  }",
                "  @progress.begin_export("
                "@adapter_api.DanmakuTransformer::info(@target."
                + transformer
                + "::new()).id, b.records.length(), true)",
                "  @progress.begin_batch(b.records.length())",
                "  let session = try @target."
                + stem
                + "ExportSession::new(@target."
                + transformer
                + "::new(), b) catch {",
                "    _ => return Bytes::make(0, b'\\x00')",
                "  }",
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
        if transformer:
            lines += [
                '#export_name("component_export")',
                "pub fn component_export(bytes : Bytes) -> Bytes {",
                f"  let t : &@adapter_api.DanmakuTransformer = @target.{transformer}::new()",
                "  let b = try @v3.ImportBatch::read(@lib.BytesReader::from_bytes(bytes)) catch { _ => return Bytes::make(0, b'\\x00') }",
                "  @progress.begin_export(t.info().id, b.records.length(), false)",
                "  @progress.begin_batch(b.records.length())",
                "  let r : Result[Bytes, Error] = try Ok(t.export_bytes(b)) catch { e => Err(e) }",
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
            '    _ => return plugin_error(3, "PluginRequest decode failed")',
            "  }",
            "  @progress.begin_plugin(req.plugin_id, req.method_, 0)",
            "  let resp = @target.run_plugin(req)",
            "  @progress.finish_run()",
            "  let buf : @buffer.Buffer = Buffer()",
            "  let r : Result[Unit, Error] = try Ok(resp.write(buf)) catch { e => Err(e) }",
            "  match r {",
            "    Ok(_) => buf.to_bytes()",
            '    Err(_) => plugin_error(4, "PluginResponse encode failed")',
            "  }",
            "}",
            "",
            '#export_name("set_progress_callback")',
            "pub fn set_progress_callback(cb : (Int, Int) -> Unit) -> Unit {",
            '  @progress.set_wildcard_sink(cb)',
            "}",
            "",
            *(
                [
                    "let plugin_session : Ref[@target."
                    + plugin_stem(pkg_path)
                    + "PluginSession?] = Ref(None)",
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
                    '#export_name("component_call_job")',
                    "pub fn component_call_job(bytes : Bytes) -> Bytes {",
                    "  let req = try @v3.PluginRequest::read(@lib.BytesReader::from_bytes(bytes)) catch {",
                    "    _ => return Bytes::make(0, b'\\x00')",
                    "  }",
                    "  @progress.begin_plugin(req.plugin_id, req.method_, 0)",
                    "  let session = try @target."
                    + plugin_stem(pkg_path)
                    + "PluginSession::new(req) catch {",
                    "    _ => return Bytes::make(0, b'\\x00')",
                    "  }",
                    "  plugin_session.val = Some(session)",
                    "  be_u32(req.batch.length())",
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
                ]
                if has_plugin_session(pkg_path)
                else []
            ),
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
    elif not adapter and not transformer and npm_path != "core/processing":
        lines += [
            "// 该子包无组件 ABI；通过主入口 DanAnyClient 的对应 ABI op 使用。",
            '#export_name("available")',
            "pub fn available() -> Int32 { 1 }",
            "",
        ]
    (d / "api.mbt").write_text("\n".join(lines), encoding="utf-8")


def alias(npm_path: str) -> str:
    return "c_" + re.sub(r"[-/]", "_", npm_path)


def write_full(target_pkgs):
    """生成 full 组合包：ABI 分发 + 全部组件包装链成一个模块。"""
    adapters, plugins, processing = [], [], None
    for npm_path, _, adapter, transformer in target_pkgs:
        if adapter:
            adapters.append((npm_path, transformer is not None))
        elif wrapper_has(npm_path, "component_call"):
            plugins.append(npm_path)
        elif npm_path == "core/processing":
            processing = npm_path
    if processing is None:
        raise ValueError("full 组合包需要 core/processing 包装")
    # 具备 streaming 能力的适配器：直接链接源码并注册（包装层无法跨 JS/WASM 边界传闭包）。
    streaming = [
        (npm_path, pkg_path, adapter)
        for npm_path, pkg_path, adapter, _ in target_pkgs
        if npm_path in STREAMING_NPM_PATHS and adapter
    ]
    imports = [
        '  "ani-uni/dan-any/bindings/abi/src/dispatch" @abidispatch,',
        '  "ani-uni/dan-any/core/dan-any-core/src/progress" @progress,',
        '  "ani-uni/dan-any/generated/dan-any-proto/src/dan_any/abi/v1" @abiv1,',
        '  "moonbitlang/protobuf" @lib,',
        '  "moonbitlang/core/buffer" @buffer,',
        '  "moonbitlang/core/encoding/utf8" @utf8,',
    ]
    linked = adapters + [(p, False) for p in plugins] + [(processing, False)]
    imports += [
        f'  "ani-uni/dan-any/bindings/exports/{p}/src/api" @{alias(p)},' for p, _ in linked
    ]
    imports += [
        f'  "{pkg_path}" @raw_{alias(npm_path)},' for npm_path, pkg_path, _ in streaming
    ]
    regs = []
    for npm_path, has_export in adapters:
        a = f"@{alias(npm_path)}"
        det = f"Some({a}.component_detect)" if wrapper_has(npm_path, "component_detect") else "None"
        exp = f"Some({a}.component_export)" if has_export else "None"
        job = (
            f"Some(({a}.component_export_job, {a}.component_export_step, {a}.component_export_abort))"
            if has_export and wrapper_has(npm_path, "component_export_job")
            else "None"
        )
        regs.append(
            f'  register_adapter("{NPM_KEY_PREFIX}{npm_path}", {a}.component_info, '
            f"{a}.component_import, {det}, {exp}, {job})"
        )
    for npm_path, _, adapter in streaming:
        aid = "dan_any.adapter." + npm_path.removeprefix("adapters/").replace("/", "-")
        regs.append(
            f'  @abidispatch.register_streaming("{aid}", '
            f"@raw_{alias(npm_path)}.{adapter}::new().streaming())"
        )
    for npm_path in plugins:
        a = f"@{alias(npm_path)}"
        job = (
            f"Some(({a}.component_call_job, {a}.component_call_step, {a}.component_call_abort))"
            if wrapper_has(npm_path, "component_call_job")
            else "None"
        )
        regs.append(
            f'  register_plugin("{NPM_KEY_PREFIX}{npm_path}", "{plugin_id(npm_path)}", '
            f"{a}.component_call, {job})"
        )
    p = f"@{alias(processing)}"
    regs.append(f"  register_processing({p}.extract_dedupe_keys_wrap, {p}.filter_by_keys_wrap)")
    FULL_PKG_DIR.mkdir(parents=True, exist_ok=True)
    (FULL_PKG_DIR / "moon.pkg").write_text(
        'pkgtype(kind: "foreign_library")\n\nimport {\n' + "\n".join(imports) + "\n}\n"
        'warnings = "-deprecated_syntax-unused_package-unused_package"\n',
        encoding="utf-8",
    )
    api = FULL_API.replace("/*REGS*/", "\n".join(regs))
    api = api.replace("__EXTRACT_ID__", PROCESSING_IDS["extract_dedupe_keys_wrap"])
    api = api.replace("__FILTER_ID__", PROCESSING_IDS["filter_by_keys_wrap"])
    (FULL_PKG_DIR / "api.mbt").write_text(api, encoding="utf-8")


ALL_PKG_DIR = WRAPPERS / "all" / "src" / "api"

# 组件包装的导出：(导出名, 包装包里的函数名, 返回类型, 参数表, 调用实参表)。只转发实际导出的那些。
COMPONENT_FNS = [
    ("component_info", "component_info", "Bytes", "()", ""),
    ("component_detect", "component_detect", "Int32", "(bytes : Bytes)", "bytes"),
    ("component_import", "component_import", "Bytes", "(bytes : Bytes)", "bytes"),
    ("component_export", "component_export", "Bytes", "(bytes : Bytes)", "bytes"),
    ("component_call", "component_call", "Bytes", "(bytes : Bytes)", "bytes"),
    ("set_progress_callback", "set_progress_callback", "Unit", "(cb : (Int, Int) -> Unit)", "cb"),
    ("available", "available", "Int32", "()", ""),
    ("extract_dedupe_keys", "extract_dedupe_keys_wrap", "Bytes", "(bytes : Bytes)", "bytes"),
    ("filter_by_keys", "filter_by_keys_wrap", "Bytes", "(bytes : Bytes)", "bytes"),
]

# main 的入口原样转发（签名照抄 bindings/js/src/api）。
ALL_MAIN_API = '''#export_name("dan_any_js_abi_version")
pub fn dan_any_js_abi_version() -> Int32 {
  @main.dan_any_js_abi_version()
}

#export_name("dan_any_js_process")
pub fn dan_any_js_process(request : Bytes) -> Bytes {
  @main.dan_any_js_process(request)
}

#export_name("dan_any_detect")
pub fn dan_any_detect(
  input : Bytes,
  platform_hint : String?,
  codec_hint : @parserproto.Codec?,
) -> Bytes {
  @main.dan_any_detect(input, platform_hint, codec_hint)
}

#export_name("dan_any_import")
pub fn dan_any_import(
  input : Bytes,
  adapter_id : String,
  codec_hint : @parserproto.Codec?,
) -> Bytes {
  @main.dan_any_import(input, adapter_id, codec_hint)
}

#export_name("dan_any_call_component")
pub fn dan_any_call_component(component_id : String, payload : Bytes) -> Bytes {
  @main.dan_any_call_component(component_id, payload)
}

#export_name("dan_any_register_component")
pub fn dan_any_register_component(
  id : String,
  handler : (Bytes) -> Bytes?,
) -> Unit {
  @main.dan_any_register_component(id, handler)
}
'''


def write_all(target_pkgs):
    """生成 all 整程序 JS 包：main 入口 + 全部含组件能力的包装链成一份 JS。

    只为 JS npm 包的构建期切分服务（顶层名字在整程序里全局唯一，逐包单独编译时则不一致）。
    main 的入口原样导出；组件函数加 `<alias>__` 前缀。
    """
    linked = [
        (npm_path, alias(npm_path)[2:])
        for npm_path, _, adapter, _ in target_pkgs
        if adapter
        or wrapper_has(npm_path, "component_call")
        or npm_path == "core/processing"
    ]
    imports = [
        '  "ani-uni/dan-any/bindings/js/src/api" @main,',
        '  "ani-uni/dan-any/generated/dan-any-proto/src/dan_any/parser/v1" @parserproto,',
    ]
    imports += [f'  "ani-uni/dan-any/bindings/exports/{p}/src/api" @c_{a},' for p, a in linked]
    forwards = [
        f"#export_name(\"{a}__{name}\")\npub fn {a}__{name}{params} -> {ret} {{\n  @c_{a}.{fn}({args})\n}}\n"
        for p, a in linked
        for name, fn, ret, params, args in COMPONENT_FNS
        if wrapper_has(p, name)
    ]
    ALL_PKG_DIR.mkdir(parents=True, exist_ok=True)
    (ALL_PKG_DIR / "moon.pkg").write_text(
        'pkgtype(kind: "foreign_library")\n\nimport {\n' + "\n".join(imports) + "\n}\n"
        'warnings = "-deprecated_syntax-unused_package-unused_package"\n',
        encoding="utf-8",
    )
    (ALL_PKG_DIR / "api.mbt").write_text(
        "// dan-any 整程序 JS 包（自动生成）：main 入口 + 全部含组件能力的包装链成一份 JS。\n"
        "// 供 JS npm 包在构建期切分运行时；组件函数带 `<alias>__` 前缀，alias 由 npm 路径生成。\n\n"
        + ALL_MAIN_API
        + "\n"
        + "\n".join(forwards),
        encoding="utf-8",
    )
    return len(linked)


def main():
    rows = parse_manifest()
    target_pkgs = []
    for npm_path, pkg_path in rows:
        a, t = mbti_types(pkg_path)
        write_wrapper(npm_path, pkg_path, a, t)
        target_pkgs.append((npm_path, pkg_path, a, t))
    write_full(target_pkgs)
    linked = write_all(target_pkgs)
    print(f"generated {len(target_pkgs)} wrappers + full bundle + all bundle ({linked} components)")
    for npm_path, _, a, t in target_pkgs:
        print(f"  {npm_path}: adapter={a} transformer={t}")


if __name__ == "__main__":
    main()
