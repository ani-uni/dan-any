const CURATION_PLUGIN_ID : String = "dan_any.plugin.curation"

const CURATION_ALGO_ID : String = "dan_any.curation"

const CURATION_ALGO_VERSION : String = "1"

///| 两条记录是否同一来源身份（同一 batch 不算跨来源对）
fn same_batch(a : @v3.CurationSourceRef, b : @v3.CurationSourceRef) -> Bool {
  a.batch_id == b.batch_id
}

///| 精确来源匹配：同一 OriginRecord.id 或同平台 + 同 source_danmaku_id
fn exact_origin_match(
  a : @v3.CurationSourceRef,
  b : @v3.CurationSourceRef,
) -> @v3.CrossSourceMatchKind? {
  if a.origin_id != "" && a.origin_id == b.origin_id {
    return Some(@v3.CrossSourceMatchKind::CROSS_SOURCE_MATCH_EXACT_ORIGIN)
  }
  if a.source_danmaku_id != "" && a.platform != "" &&
    a.source_danmaku_id == b.source_danmaku_id && a.platform == b.platform {
    return Some(@v3.CrossSourceMatchKind::CROSS_SOURCE_MATCH_EXACT_ORIGIN)
  }
  None
}

///| 媒体 + 原始弹幕 ID 匹配
fn media_danmaku_match(
  a : @v3.CurationSourceRef,
  b : @v3.CurationSourceRef,
) -> @v3.CrossSourceMatchKind? {
  if a.media_id != "" && a.media_id == b.media_id &&
    a.source_danmaku_id != "" && a.source_danmaku_id == b.source_danmaku_id {
    return Some(@v3.CrossSourceMatchKind::CROSS_SOURCE_MATCH_MEDIA_DANMAKU)
  }
  None
}

///| 时间差（毫秒，UInt 饱和）
fn time_gap(a : UInt, b : UInt) -> UInt where {
  proof_require: 0U <= a && a <= 4294967295U && 0U <= b && b <= 4294967295U,
  proof_ensure: r => 0U <= r && r <= 4294967295U,
  proof_ensure: r => a + r == b || b + r == a,
} {
  if a > b { a - b } else { b - a }
}

///| digest + 时间容差匹配
fn digest_time_match(
  a : @v3.CurationSourceRef,
  b : @v3.CurationSourceRef,
  tolerance_ms : UInt,
) -> @v3.CrossSourceMatchKind? {
  if a.content_digest.length() > 0 && a.content_digest == b.content_digest &&
    time_gap(a.position_ms, b.position_ms) <= tolerance_ms {
    return Some(@v3.CrossSourceMatchKind::CROSS_SOURCE_MATCH_DIGEST_TIME)
  }
  None
}

///| 文本 + 时间容差匹配
fn text_time_match(
  a : @v3.CurationSourceRef,
  b : @v3.CurationSourceRef,
  tolerance_ms : UInt,
) -> @v3.CrossSourceMatchKind? {
  if a.content_text != "" && a.content_text == b.content_text &&
    time_gap(a.position_ms, b.position_ms) <= tolerance_ms {
    return Some(@v3.CrossSourceMatchKind::CROSS_SOURCE_MATCH_TEXT_TIME)
  }
  None
}

///| 选择两条记录的匹配类型（强证据优先）
pub fn match_kind(
  a : @v3.CurationSourceRef,
  b : @v3.CurationSourceRef,
  config : @v3.CrossSourceMatchConfig,
) -> @v3.CrossSourceMatchKind? {
  if same_batch(a, b) { return None }
  match exact_origin_match(a, b) {
    Some(k) => return Some(k)
    None => ()
  }
  match media_danmaku_match(a, b) {
    Some(k) => return Some(k)
    None => ()
  }
  if config.allow_digest_match {
    match digest_time_match(a, b, config.time_tolerance_ms) {
      Some(k) => return Some(k)
      None => ()
    }
  }
  if config.allow_text_match {
    match text_time_match(a, b, config.time_tolerance_ms) {
      Some(k) => return Some(k)
      None => ()
    }
  }
  None
}

///| 平移对齐（UInt32 饱和）
fn align_shift_ms(pos : Int64, offset : Int64) -> Int64 where {
  proof_require: 0L <= pos && pos <= 4294967295L &&
    -2147483648L <= offset && offset <= 2147483647L,
  proof_ensure: r => align_shift_ok(pos, offset, r),
} {
  let new_ms = pos + offset
  if new_ms < 0L {
    0L
  } else if new_ms > 4294967295L {
    4294967295L
  } else {
    new_ms
  }
}

///| 比例缩放对齐：展开 pos * (duration + offset) / duration 避免 Int64 乘法回绕（UInt32 饱和）
fn align_scale_ms(pos : Int64, duration : Int64, offset : Int64) -> Int64 where {
  proof_require: 0L <= pos && pos <= 4294967295L &&
    1L <= duration && duration <= 4294967295L &&
    -2147483648L <= offset && offset <= 2147483647L,
  proof_ensure: r => align_scale_ok(pos, duration, offset, r),
} {
  if duration + offset <= 0L {
    0L
  } else if offset >= 0L {
    let a = pos * offset
    let q = a / duration
    proof_assert 0L <= a && a <= 4294967295L * 2147483647L
    proof_assert 0L <= q && q <= a
    proof_assert q * duration <= a && a < (q + 1L) * duration
    let total = pos + q
    if total > 4294967295L {
      4294967295L
    } else {
      total
    }
  } else {
    let neg_o = -offset
    let a = pos * neg_o
    let q = a / duration
    let rem = a % duration
    proof_assert 1L <= neg_o && neg_o < duration
    proof_assert 0L <= a && a <= 4294967295L * 2147483648L
    proof_assert a == q * duration + rem && 0L <= rem && rem < duration
    if rem == 0L {
      pos - q
    } else {
      pos - q - 1L
    }
  }
}

///| 时间对齐计算：按规则返回调整后的 position_ms（UInt32 饱和）
pub fn align_position(
  record : @v3.CurationSourceRef,
  rule : @v3.TimelineAlignment,
) -> UInt {
  match rule.position_min_ms {
    Some(min) =>
      if record.position_ms < min {
        return record.position_ms
      }
    None => ()
  }
  match rule.position_max_ms {
    Some(max) =>
      if record.position_ms > max {
        return record.position_ms
      }
    None => ()
  }
  let new_ms =
    if rule.scale {
      let duration = match record.duration_ms {
        Some(d) if d > 0U => d.to_int64()
        _ => return record.position_ms
      }
      align_scale_ms(
        record.position_ms.to_int64(),
        duration,
        rule.offset_ms.to_int64(),
      )
    } else {
      align_shift_ms(record.position_ms.to_int64(), rule.offset_ms.to_int64())
    }
  new_ms.to_uint()
}

///| 执行 curation：产出匹配与调整建议报告。
pub fn curate(input : @v3.CurationInput) -> @v3.CurationReport {
  let reports : Array[@v3.CrossSourceMatch] = []
  let adjustments : Array[@v3.TimelineAdjustment] = []
  let config = match input.match_config {
    Some(c) => c
    None => @v3.CrossSourceMatchConfig::{
      enabled: true,
      time_tolerance_ms: 0U,
      allow_digest_match: false,
      allow_text_match: false,
    }
  }
  if config.enabled {
    for i in 0..<input.records.length() {
      for j in (i + 1)..<input.records.length() {
        match match_kind(input.records[i], input.records[j], config) {
          Some(kind) => {
            let confidence = match kind {
              @v3.CrossSourceMatchKind::CROSS_SOURCE_MATCH_EXACT_ORIGIN => 1.0
              @v3.CrossSourceMatchKind::CROSS_SOURCE_MATCH_MEDIA_DANMAKU => 0.95
              @v3.CrossSourceMatchKind::CROSS_SOURCE_MATCH_DIGEST_TIME => 0.85
              @v3.CrossSourceMatchKind::CROSS_SOURCE_MATCH_TEXT_TIME => 0.6
              _ => 0.0
            }
            reports.push(@v3.CrossSourceMatch::CrossSourceMatch(
              input.records[i].batch_id,
              input.records[i].record_id,
              input.records[j].batch_id,
              input.records[j].record_id,
              kind,
              confidence,
            ))
          }
          None => ()
        }
      }
    }
  }
  for record in input.records {
    for rule in input.alignments {
      if rule.batch_id != "" && rule.batch_id != record.batch_id { continue }
      let adjusted = align_position(record, rule)
      if adjusted != record.position_ms {
        adjustments.push(@v3.TimelineAdjustment::TimelineAdjustment(
          record.batch_id,
          record.record_id,
          record.position_ms,
          adjusted,
          "\{record.batch_id}:\{rule.offset_ms}:\{rule.scale}",
        ))
      }
    }
  }
  let group_count = reports.length()
  @v3.CurationReport::CurationReport(
    reports,
    adjustments,
    input.records.length().reinterpret_as_uint(),
    group_count.reinterpret_as_uint(),
    CURATION_ALGO_ID,
    CURATION_ALGO_VERSION,
  )
}

///| 构造错误响应（其余字段用默认值）。
fn error_response(status : @v3.PluginStatus, message : String) -> @v3.PluginResponse {
  @v3.PluginResponse::{ ..Default::default(), status, error: message }
}

///| 解包 protobuf 字节 → 消息（解码错误包装成 Result）。
fn[T : @lib.Read] decode_message(bytes : Bytes) -> Result[T, Error] {
  try Ok(@lib.Read::read(@lib.BytesReader::from_bytes(bytes))) catch { e => Err(e) }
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
  @v3.PluginManifest::PluginManifest(CURATION_PLUGIN_ID, "0.1.0", [
    @v3.PluginMethodSpec::PluginMethodSpec(
      "curate",
      "dan_any.v3.CurationInput",
      "",
      "dan_any.v3.CurationReport",
      false,
      false,
    ),
  ])
}

///| 统一插件入口：method="curate"，req.payload 是 CurationInput 的 proto 编码。
pub fn run_plugin(req : @v3.PluginRequest) -> @v3.PluginResponse {
  if req.plugin_id != CURATION_PLUGIN_ID {
    return error_response(
      @v3.PluginStatus::PLUGIN_STATUS_UNKNOWN_PLUGIN,
      "unknown plugin_id: \{req.plugin_id}",
    )
  }
  if req.method_ != "curate" {
    return error_response(
      @v3.PluginStatus::PLUGIN_STATUS_UNKNOWN_METHOD,
      "unknown method: \{req.method_}",
    )
  }
  let input_res : Result[@v3.CurationInput, Error] = decode_message(req.payload)
  let input = match input_res {
    Ok(v) => v
    Err(_) => return error_response(@v3.PluginStatus::PLUGIN_STATUS_BAD_INPUT, "input decode failed")
  }
  let report = curate(input)
  let bytes = match encode_message(report) {
    Some(v) => v
    None => return error_response(@v3.PluginStatus::PLUGIN_STATUS_INTERNAL, "report encode failed")
  }
  @v3.PluginResponse::{
    ..Default::default(),
    status: @v3.PluginStatus::PLUGIN_STATUS_OK,
    report: bytes,
  }
}
