// curation：跨来源 ID 匹配 + 时间轴对齐建议。
// 仅产出 CurationReport（对应关系与调整建议），不修改 ImportBatch、不合并/过滤/去重。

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
fn time_gap(a : UInt, b : UInt) -> UInt {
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
  let new_ms : Int64 =
    if rule.scale {
      let duration = match record.duration_ms {
        Some(d) if d > 0U => d.to_int64()
        _ => return record.position_ms
      }
      record.position_ms.to_int64() * (duration + rule.offset_ms.to_int64()) / duration
    } else {
      record.position_ms.to_int64() + rule.offset_ms.to_int64()
    }
  if new_ms < 0L {
    0U
  } else if new_ms > 4294967295L {
    4294967295U
  } else {
    new_ms.to_uint()
  }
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
