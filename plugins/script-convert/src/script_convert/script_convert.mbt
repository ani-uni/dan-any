///| 简繁字形转换插件（独立可选）。

pub const PLUGIN_ID : String = "dan_any.plugin.script-convert"

const SCRIPT_CONVERT_ALGO_ID : String = "dan_any.plugin.script-convert"

const SCRIPT_CONVERT_ALGO_VERSION : String = "1"

///| 输出：转换后的批次 + 统计报告
pub(all) struct ScriptConvertOutcome {
  batch : @v3.DanmakuBundle
  report : @v3.ScriptConvertReport
}

///| 构建字符映射；主表与变体表均跳过已有键。
fn insert_pairs(
  map : Map[Char, Char],
  left : String,
  right : String,
) -> Unit {
  let lefts = left.to_array()
  let rights = right.to_array()
  let n = if lefts.length() < rights.length() {
    lefts.length()
  } else {
    rights.length()
  }
  for i in 0..<n {
    if !map.contains(lefts[i]) {
      map[lefts[i]] = rights[i]
    }
  }
}

fn build_trad_to_simp() -> Map[Char, Char] {
  let map : Map[Char, Char] = Map([])
  insert_pairs(map, TRAD, SIMP)
  insert_pairs(map, TRAD_VARIANTS, SIMP_VARIANTS)
  map
}

fn build_simp_to_trad() -> Map[Char, Char] {
  let map : Map[Char, Char] = Map([])
  insert_pairs(map, SIMP, TRAD)
  map
}

let trad_to_simp_map : Map[Char, Char] = build_trad_to_simp()

let simp_to_trad_map : Map[Char, Char] = build_simp_to_trad()

///| 单次全文替换（不重扫替换结果）。
fn replace_all(text : String, from : String, to : String) -> String {
  if from.length() == 0 || from == to {
    return text
  }
  let src = text.to_array()
  let pat = from.to_array()
  let n = src.length()
  let m = pat.length()
  if m == 0 || m > n {
    return text
  }
  let out = StringBuilder()
  let mut i = 0
  let mut changed = false
  while i < n {
    let mut matched = false
    if i + m <= n {
      let mut j = 0
      while j < m && src[i + j] == pat[j] {
        j += 1
      }
      if j == m {
        matched = true
      }
    }
    if matched {
      out.write_string(to)
      i += m
      changed = true
    } else {
      out.write_char(src[i])
      i += 1
    }
  }
  if changed {
    out.to_string()
  } else {
    text
  }
}

///| 按列表顺序应用宿主自定义词条。
fn apply_custom_entries(
  text : String,
  entries : Array[@v3.ScriptConvertEntry],
) -> String {
  let mut out = text
  for entry in entries {
    if entry.from.length() > 0 && entry.from != entry.to {
      out = replace_all(out, entry.from, entry.to)
    }
  }
  out
}

///| 逐字符映射（未命中原样保留）。
fn map_chars(text : String, map : Map[Char, Char]) -> String {
  let out = StringBuilder()
  let mut changed = false
  for c in text {
    match map.get(c) {
      Some(mapped) => {
        if mapped != c {
          changed = true
        }
        out.write_char(mapped)
      }
      None => out.write_char(c)
    }
  }
  if changed {
    out.to_string()
  } else {
    text
  }
}

///| 转换纯文本：未指定方向原样返回；否则先应用 custom_entries，再做逐字映射。
pub fn convert_text(text : String, config : @v3.ScriptConvertConfig) -> String {
  match config.direction {
    @v3.ScriptConvertDirection::SCRIPT_CONVERT_UNSPECIFIED => text
    @v3.ScriptConvertDirection::SCRIPT_CONVERT_TO_SIMPLIFIED => {
      let replaced = apply_custom_entries(text, config.custom_entries)
      map_chars(replaced, trad_to_simp_map)
    }
    @v3.ScriptConvertDirection::SCRIPT_CONVERT_TO_TRADITIONAL => {
      let replaced = apply_custom_entries(text, config.custom_entries)
      map_chars(replaced, simp_to_trad_map)
    }
    _ => text
  }
}

///| 转换单条内容体：仅 Text 与 RichText 文本块参与，Native 原样保留。
fn convert_body(
  body : @v3.DanmakuContent_Body,
  config : @v3.ScriptConvertConfig,
) -> (@v3.DanmakuContent_Body, Bool) {
  match body {
    @v3.DanmakuContent_Body::Text(text) => {
      let converted = convert_text(text, config)
      if converted != text {
        (@v3.DanmakuContent_Body::Text(converted), true)
      } else {
        (@v3.DanmakuContent_Body::Text(text), false)
      }
    }
    @v3.DanmakuContent_Body::RichText(rich) => {
      let blocks : Array[@v3.RichTextBlock] = []
      let mut any_changed = false
      for block in rich.blocks {
        match block.block {
          @v3.RichTextBlock_Block::Text(text) => {
            let converted = convert_text(text, config)
            if converted != text {
              blocks.push({
                block: @v3.RichTextBlock_Block::Text(converted),
              })
              any_changed = true
            } else {
              blocks.push(block)
            }
          }
          _ => blocks.push(block)
        }
      }
      if any_changed {
        let new_rich : @v3.RichText = @v3.RichText::{ blocks }
        (@v3.DanmakuContent_Body::RichText(new_rich), true)
      } else {
        (@v3.DanmakuContent_Body::RichText(rich), false)
      }
    }
    @v3.DanmakuContent_Body::Native(data) =>
      (@v3.DanmakuContent_Body::Native(data), false)
    @v3.DanmakuContent_Body::NotSet =>
      (@v3.DanmakuContent_Body::NotSet, false)
  }
}

///| 转换单条记录；仅文本确实变化时重算 content_digest，不修改输入对象。
fn convert_record(
  r : @v3.DanmakuRecord,
  config : @v3.ScriptConvertConfig,
) -> (@v3.DanmakuRecord, Bool) {
  let data = match r.data {
    Some(d) => d
    None => return (r, false)
  }
  let content = match data.content {
    Some(c) => c
    None => return (r, false)
  }
  let (new_body, changed) = convert_body(content.body, config)
  if !changed {
    return (r, false)
  }
  let new_content : @v3.DanmakuContent = { body: new_body }
  let new_data : @v3.Danmaku = { ..data, content: Some(new_content) }
  let digest = @digest.semantic_digest(new_data)
  let new_record : @v3.DanmakuRecord = {
    ..r,
    data: Some(new_data),
    content_digest: Some(digest),
  }
  (new_record, true)
}

///| 执行简繁转换；输入批次与记录保持不变。
pub fn apply_script_convert(
  batch : @v3.DanmakuBundle,
  config : @v3.ScriptConvertConfig,
) -> ScriptConvertOutcome {
  let input_count = batch.records.length()
  let active = match config.direction {
    @v3.ScriptConvertDirection::SCRIPT_CONVERT_TO_SIMPLIFIED => true
    @v3.ScriptConvertDirection::SCRIPT_CONVERT_TO_TRADITIONAL => true
    _ => false
  }
  let mut converted_count : UInt = 0U
  let out_batch = if !active {
    batch
  } else {
    let records : Array[@v3.DanmakuRecord] = []
    for r in batch.records {
      let (new_r, changed) = convert_record(r, config)
      records.push(new_r)
      if changed {
        converted_count += 1U
      }
    }
    if converted_count == 0U {
      batch
    } else {
      let updated : @v3.DanmakuBundle = { ..batch, records }
      updated
    }
  }
  let report : @v3.ScriptConvertReport = {
    input_count: input_count.reinterpret_as_uint(),
    converted_count,
    algorithm_id: SCRIPT_CONVERT_ALGO_ID,
    algorithm_version: SCRIPT_CONVERT_ALGO_VERSION,
  }
  { batch: out_batch, report }
}

///| 构造错误响应（其余字段用默认值）。
fn error_response(status : @v3.PluginStatus, message : String) -> @v3.PluginResponse {
  @v3.PluginResponse::{ ..Default::default(), status, error: message }
}

///| 解包 protobuf 字节 → 消息（解码错误包装成 Result）。
fn[T : @lib.Read] decode_message(bytes : Bytes) -> Result[T, Error] {
  try Ok(@lib.Read::read(@lib.BytesReader::from_bytes(bytes))) catch {
    e => Err(e)
  }
}

///| 消息 → protobuf 字节（编码失败返回 None）。
fn[T : @lib.Write] encode_message(msg : T) -> Bytes? {
  let buf : @buffer.Buffer = Buffer()
  let r : Result[Unit, Error] = try Ok(msg.write(buf)) catch { e => Err(e) }
  match r {
    Ok(_) => Some(buf.to_bytes())
    Err(_) => None
  }
}

///| 插件能力声明。
pub fn plugin_manifest() -> @v3.PluginManifest {
  @v3.PluginManifest::PluginManifest(PLUGIN_ID, "0.1.0", [
    @v3.PluginMethodSpec::PluginMethodSpec(
      "apply",
      "dan_any.v3.DanmakuBundle",
      "dan_any.v3.ScriptConvertConfig",
      "dan_any.v3.ScriptConvertReport",
      true,
      false,
    ),
  ])
}

///| 统一插件入口：method="apply"，req.payload = DanmakuBundle，req.config = ScriptConvertConfig。
pub fn run_plugin(req : @v3.PluginRequest) -> @v3.PluginResponse {
  if req.plugin_id != PLUGIN_ID {
    return error_response(
      @v3.PluginStatus::PLUGIN_STATUS_UNKNOWN_PLUGIN,
      "unknown plugin_id: \{req.plugin_id}",
    )
  }
  if req.method_ != "apply" {
    return error_response(
      @v3.PluginStatus::PLUGIN_STATUS_UNKNOWN_METHOD,
      "unknown method: \{req.method_}",
    )
  }
  let batch_res : Result[@v3.DanmakuBundle, Error] = decode_message(req.payload)
  let batch = match batch_res {
    Ok(v) => v
    Err(_) =>
      return error_response(
        @v3.PluginStatus::PLUGIN_STATUS_BAD_INPUT,
        "batch decode failed",
      )
  }
  let config : @v3.ScriptConvertConfig = if req.config.length() == 0 {
    Default::default()
  } else {
    let r : Result[@v3.ScriptConvertConfig, Error] = decode_message(req.config)
    match r {
      Ok(v) => v
      Err(_) =>
        return error_response(
          @v3.PluginStatus::PLUGIN_STATUS_BAD_INPUT,
          "config decode failed",
        )
    }
  }
  let outcome = apply_script_convert(batch, config)
  let batch_bytes = match encode_message(outcome.batch) {
    Some(v) => v
    None =>
      return error_response(
        @v3.PluginStatus::PLUGIN_STATUS_INTERNAL,
        "batch encode failed",
      )
  }
  let report_bytes = match encode_message(outcome.report) {
    Some(v) => v
    None =>
      return error_response(
        @v3.PluginStatus::PLUGIN_STATUS_INTERNAL,
        "report encode failed",
      )
  }
  @v3.PluginResponse::{
    ..Default::default(),
    status: @v3.PluginStatus::PLUGIN_STATUS_OK,
    output_bundle: batch_bytes,
    report: report_bytes,
  }
}
