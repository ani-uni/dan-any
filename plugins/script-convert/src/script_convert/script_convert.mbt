///|
/// 简繁字形转换插件（独立可选）。
pub const PLUGIN_ID : String = "dan_any.plugin.script-convert"

///|
const SCRIPT_CONVERT_ALGO_ID : String = "dan_any.plugin.script-convert"

///|
const SCRIPT_CONVERT_ALGO_VERSION : String = "1"

///|
/// 输出：转换后的批次 + 统计报告
pub(all) struct ScriptConvertOutcome {
  batch : @v3.DanmakuBundle
  report : @v3.ScriptConvertReport
}

///|
pub const TRAD : String = @sc.TRAD

///|
pub const SIMP : String = @sc.SIMP

///|
pub const TRAD_VARIANTS : String = @sc.TRAD_VARIANTS

///|
pub const SIMP_VARIANTS : String = @sc.SIMP_VARIANTS

///|
pub let s2t_phrases : Array[(String, String)] = @sc.s2t_phrases

///|
pub let t2s_phrases : Array[(String, String)] = @sc.t2s_phrases

///|
/// 转换纯文本：未指定方向原样返回；其余委托共享纯文本引擎。
pub fn convert_text(text : String, config : @v3.ScriptConvertConfig) -> String {
  let direction = match config.direction {
    @v3.ScriptConvertDirection::SCRIPT_CONVERT_TO_SIMPLIFIED =>
      @sc.Direction::ToSimplified
    @v3.ScriptConvertDirection::SCRIPT_CONVERT_TO_TRADITIONAL =>
      @sc.Direction::ToTraditional
    _ => @sc.Direction::Unspecified
  }
  let custom_entries : Array[(String, String)] = []
  for entry in config.custom_entries {
    custom_entries.push((entry.from, entry.to))
  }
  @sc.convert_text(text, direction, custom_entries=custom_entries)
}

///|
/// 转换单条内容体：仅 Text 与 RichText 文本块参与，Native 原样保留。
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
              blocks.push({ block: @v3.RichTextBlock_Block::Text(converted), })
              any_changed = true
            } else {
              blocks.push(block)
            }
          }
          _ => blocks.push(block)
        }
      }
      if any_changed {
        let new_rich : @v3.RichText = @v3.RichText::{ blocks, }
        (@v3.DanmakuContent_Body::RichText(new_rich), true)
      } else {
        (@v3.DanmakuContent_Body::RichText(rich), false)
      }
    }
    @v3.DanmakuContent_Body::Native(data) =>
      (@v3.DanmakuContent_Body::Native(data), false)
    @v3.DanmakuContent_Body::NotSet => (@v3.DanmakuContent_Body::NotSet, false)
  }
}

///|
/// 转换单条记录；仅文本确实变化时重算 content_digest，不修改输入对象。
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
  let new_content : @v3.DanmakuContent = { body: new_body, }
  let new_data : @v3.Danmaku = { ..data, content: Some(new_content), }
  let digest = @digest.semantic_digest(new_data)
  let new_record : @v3.DanmakuRecord = {
    ..r,
    data: Some(new_data),
    content_digest: Some(digest),
  }
  (new_record, true)
}

///|
/// 执行简繁转换；输入批次与记录保持不变。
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
  let mut converted_count : UInt32 = 0U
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
      let updated : @v3.DanmakuBundle = { ..batch, records, }
      updated
    }
  }
  let report : @v3.ScriptConvertReport = {
    input_count: input_count.reinterpret_as_uint(),
    converted_count,
    algorithm_id: SCRIPT_CONVERT_ALGO_ID,
    algorithm_version: SCRIPT_CONVERT_ALGO_VERSION,
  }
  { batch: out_batch, report, }
}

///|
/// 构造错误响应（其余字段用默认值）。
fn error_response(
  status : @v3.PluginStatus,
  message : String,
) -> @v3.PluginResponse {
  @v3.PluginResponse::{ ..Default::default(), status, error: message, }
}

///|
/// 解包 protobuf 字节 → 消息（解码错误包装成 Result）。
fn[T : @lib.Read] decode_message(bytes : Bytes) -> Result[T, Error] {
  Ok(@lib.Read::read(@lib.BytesReader::from_bytes(bytes))) catch {
    e => Err(e)
  }
}

///|
/// 消息 → protobuf 字节（编码失败返回 None）。
fn[T : @lib.Write] encode_message(msg : T) -> Bytes? {
  let buf : @buffer.Buffer = Buffer()
  let r : Result[Unit, Error] = Ok(msg.write(buf)) catch { e => Err(e) }
  match r {
    Ok(_) => Some(buf.to_bytes())
    Err(_) => None
  }
}

///|
/// 插件能力声明。
pub fn plugin_manifest() -> @v3.PluginManifest {
  @v3.PluginManifest::PluginManifest(PLUGIN_ID, "0.1.0", [
    @v3.PluginMethodSpec::PluginMethodSpec(
      "apply", "dan_any.v3.DanmakuBundle", "dan_any.v3.ScriptConvertConfig", "dan_any.v3.ScriptConvertReport",
      true, false,
    ),
  ])
}

///|
/// 统一插件入口：method="apply"，req.payload = DanmakuBundle，req.config = ScriptConvertConfig。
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
