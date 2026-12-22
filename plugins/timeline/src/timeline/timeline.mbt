///| 时间轴插件：偏移、缩放、区间裁剪、分段拼接与负值策略。
pub const PLUGIN_ID : String = "dan_any.plugin.timeline"

pub const ALGORITHM_VERSION : String = "1"

const INVALID_CONFIG : String = "INVALID_TIMELINE_CONFIG"

///| 插件结果：变换后的批次 + 决策报告
pub(all) struct TimelineOutcome {
  batch : @v3.DanmakuBundle
  report : @v3.TimelineReport
}

priv enum ShiftResult {
  ShiftDropped
  ShiftKept(Int64, Bool)
}

///| 位置毫秒（缺失视为 0）
fn position_of(r : @v3.DanmakuRecord) -> UInt {
  match r.data {
    Some(d) =>
      match d.time {
        Some(t) => t.position_ms
        None => 0U
      }
    None => 0U
  }
}

///| 合法倍率：有限正数。
fn is_valid_ratio(ratio : Double) -> Bool {
  !ratio.is_nan() && !ratio.is_inf() && ratio > 0.0
}

///| 源/目标时长推导倍率；任一时长非正或缺失回退 1.0。
fn ratio_from_durations(source_ms : UInt64?, target_ms : UInt64?) -> Double {
  match source_ms {
    Some(src) =>
      match target_ms {
        Some(dst) => if src > 0UL && dst > 0UL {
          dst.to_double() / src.to_double()
        } else {
          1.0
        }
        None => 1.0
      }
    None => 1.0
  }
}

///| 全局倍率：合法显式值优先，否则时长比例，最后 1.0。
fn effective_scale_ratio(config : @v3.TimelineConfig) -> Double {
  match config.scale_ratio {
    Some(ratio) =>
      if is_valid_ratio(ratio) {
        ratio
      } else {
        ratio_from_durations(config.source_duration_ms, config.target_duration_ms)
      }
    None => ratio_from_durations(config.source_duration_ms, config.target_duration_ms)
  }
}

///| 分段倍率：缺省或非法回退 1.0。
fn segment_scale_ratio(segment : @v3.TimelineSegment) -> Double {
  match segment.scale_ratio {
    Some(ratio) => if is_valid_ratio(ratio) { ratio } else { 1.0 }
    None => 1.0
  }
}

///| 负值策略编码：0=丢弃，1=夹到 0。
fn negative_policy_code(policy : @v3.TimelineNegativePolicy) -> Int {
  match policy {
    @v3.TimelineNegativePolicy::TIMELINE_NEGATIVE_CLAMP_ZERO => 1
    _ => 0
  }
}

///| 缩放后的位置与偏移合成；返回丢弃或（位置, 是否夹取）。
fn shift_scaled(scaled_f : Double, offset_ms : Int64, policy : Int) -> ShiftResult {
  if scaled_f >= 9223372036854775808.0 {
    if offset_ms >= 0L || scaled_f.is_inf() {
      return ShiftKept(4294967295L, true)
    }
    let excess_f = scaled_f - 9223372036854775808.0
    if excess_f > 4294967295.0 {
      return ShiftKept(4294967295L, true)
    }
    let excess = excess_f.to_int64()
    let adjusted = @bounds.combine_high_offset(excess, offset_ms)
    let delta = offset_ms - (-9223372036854775807L - 1L)
    let clamped = delta > 4294967295L - excess
    ShiftKept(adjusted, clamped)
  } else {
    let base = scaled_f.to_int64()
    if offset_ms >= 0L {
      let clamped = base > 4294967295L || offset_ms > 4294967295L - base
      match @bounds.combine_scaled_offset(base, offset_ms) {
        Some(adjusted) => ShiftKept(adjusted, clamped)
        None => ShiftDropped
      }
    } else {
      let raw = base + offset_ms
      match @bounds.apply_negative_policy(raw, policy) {
        None => ShiftDropped
        Some(value) => {
          let clamped = raw < 0L || value > 4294967295L
          let adjusted = match @bounds.combine_scaled_offset(value, 0L) {
            Some(v) => v
            None => 0L
          }
          ShiftKept(adjusted, clamped)
        }
      }
    }
  }
}

///| 首个匹配分段：起点 <= pos 且（无终点或 pos <= 终点）。
fn match_segment(
  segments : Array[@v3.TimelineSegment],
  position_ms : UInt,
) -> @v3.TimelineSegment? {
  for segment in segments {
    let end = segment.clip_end_ms.unwrap_or(4294967295U)
    if @bounds.in_clip_window(position_ms, segment.clip_start_ms, end) {
      return Some(segment)
    }
  }
  None
}

///| 记录 ID -> 来源平台映射（无来源记录为空串）。
fn record_platforms(batch : @v3.DanmakuBundle) -> Map[String, String] {
  let platform_by_origin : Map[String, String] = Map([])
  for o in batch.origins {
    let idx = o.meta_index.reinterpret_as_int()
    platform_by_origin[o.id] = if idx >= 0 && idx < batch.origin_metas.length() {
      batch.origin_metas[idx].platform
    } else {
      ""
    }
  }
  let platform_by_record : Map[String, String] = Map([])
  for link in batch.origin_links {
    if !platform_by_record.contains(link.record_id) {
      for att in link.origins {
        match platform_by_origin.get(att.origin_id) {
          Some(platform) =>
            if !platform_by_record.contains(link.record_id) {
              platform_by_record[link.record_id] = platform
            }
          None => ()
        }
      }
    }
  }
  platform_by_record
}

///| 校验区间配置：起点不得大于终点。
fn validate_config(config : @v3.TimelineConfig) -> Result[Unit, String] {
  if config.segments.length() == 0 {
    match (config.clip_start_ms, config.clip_end_ms) {
      (Some(start), Some(end)) => if start > end {
        return Err(INVALID_CONFIG)
      }
      _ => ()
    }
  }
  for segment in config.segments {
    match segment.clip_end_ms {
      Some(end) => if end < segment.clip_start_ms {
        return Err(INVALID_CONFIG)
      }
      None => ()
    }
  }
  Ok(())
}

///| 按时间位置重建记录；位置未变化时原样返回。
fn retimed_record(r : @v3.DanmakuRecord, adjusted : UInt) -> @v3.DanmakuRecord {
  match r.data {
    Some(data) => {
      let time = match data.time {
        Some(existing) => Some({ ..existing, position_ms: adjusted })
        None => Some({ position_ms: adjusted, duration_ms: None })
      }
      let new_data : @v3.Danmaku = { ..data, time }
      let digest = @digest.semantic_digest(new_data)
      { ..r, data: Some(new_data), content_digest: Some(digest) }
    }
    None => r
  }
}

///| 清理已丢弃记录在关联数组中的引用。
fn without_dropped(
  batch : @v3.DanmakuBundle,
  dropped : Map[String, Bool],
) -> @v3.DanmakuBundle {
  let links : Array[@v3.OriginLink] = []
  for link in batch.origin_links {
    if !dropped.contains(link.record_id) {
      links.push(link)
    }
  }
  let signals : Array[@v3.WeightSignal] = []
  for signal in batch.weight_signals {
    if !dropped.contains(signal.target_record_id) {
      signals.push(signal)
    }
  }
  let relations : Array[@v3.DanmakuRelation] = []
  for relation in batch.relations {
    if !dropped.contains(relation.source_id) && !dropped.contains(relation.target_id) {
      relations.push(relation)
    }
  }
  let merge_groups : Array[@v3.MergeGroup] = []
  for group in batch.merge_groups {
    let members : Array[String] = []
    for item in group.member_ids {
      if !dropped.contains(item) {
        members.push(item)
      }
    }
    if !dropped.contains(group.merged_record_id) && members.length() > 0 {
      merge_groups.push({ ..group, member_ids: members })
    }
  }
  {
    ..batch,
    origin_links: links,
    weight_signals: signals,
    relations,
    merge_groups,
  }
}

///| 时间轴变换：偏移、缩放、裁剪、分段拼接与负值策略。
pub fn apply_timeline(
  batch : @v3.DanmakuBundle,
  config : @v3.TimelineConfig,
) -> Result[TimelineOutcome, String] {
  match validate_config(config) {
    Err(message) => return Err(message)
    Ok(_) => ()
  }
  let input_count = batch.records.length().reinterpret_as_uint()
  let policy = negative_policy_code(config.negative_policy)
  let include_decisions = config.include_decisions == Some(true)
  let use_apply_list = config.apply_platforms.length() > 0
  let platform_by_record = record_platforms(batch)
  let segments = config.segments
  let segment_mode = segments.length() > 0
  let scale_ratio = effective_scale_ratio(config)
  let offset_ms = config.offset_ms.unwrap_or(0L)
  let clip_start_ms = config.clip_start_ms.unwrap_or(0U)
  let clip_end_ms = config.clip_end_ms.unwrap_or(4294967295U)
  let records : Array[@v3.DanmakuRecord] = []
  let decisions : Array[@v3.TimelineDecision] = []
  let dropped : Map[String, Bool] = Map([])
  let mut kept_count : UInt = 0U
  let mut dropped_count : UInt = 0U
  let mut clamped_count : UInt = 0U
  for record in batch.records {
    let original = position_of(record)
    let platform = match platform_by_record.get(record.id) {
      Some(value) => value
      None => ""
    }
    let apply = if use_apply_list {
      config.apply_platforms.contains(platform)
    } else {
      true
    }
    if !apply {
      records.push(record)
      continue
    }
    let mut scaled_f : Double? = None
    let mut record_offset = offset_ms
    if segment_mode {
      match match_segment(segments, original) {
        Some(segment) => {
          let span = original - segment.clip_start_ms
          scaled_f = Some((span.to_double() * segment_scale_ratio(segment)).round())
          record_offset = segment.offset_ms
        }
        None => ()
      }
    } else if !@bounds.in_clip_window(original, clip_start_ms, clip_end_ms) {
      scaled_f = None
    } else {
      scaled_f = Some((original.to_double() * scale_ratio).round())
    }
    let outcome = match scaled_f {
      Some(value) => shift_scaled(value, record_offset, policy)
      None => ShiftDropped
    }
    match outcome {
      ShiftDropped => {
        dropped[record.id] = true
        dropped_count += 1U
        if include_decisions {
          decisions.push(@v3.TimelineDecision::{
            record_id: record.id,
            original_position_ms: original,
            decision: @v3.TimelineDecision_Decision::DROPPED,
            adjusted_position_ms: None,
          })
        }
      }
      ShiftKept(adjusted_i64, clamped) => {
        let adjusted = adjusted_i64.to_uint()
        kept_count += 1U
        if clamped {
          clamped_count += 1U
        }
        let new_record = if adjusted == original {
          record
        } else {
          retimed_record(record, adjusted)
        }
        records.push(new_record)
        if include_decisions {
          decisions.push(@v3.TimelineDecision::{
            record_id: record.id,
            original_position_ms: original,
            decision: if clamped {
              @v3.TimelineDecision_Decision::CLAMPED
            } else {
              @v3.TimelineDecision_Decision::KEPT
            },
            adjusted_position_ms: Some(adjusted),
          })
        }
      }
    }
  }
  let out_batch = if dropped_count > 0U {
    without_dropped({ ..batch, records }, dropped)
  } else {
    { ..batch, records }
  }
  let report = @v3.TimelineReport::TimelineReport(
    input_count,
    kept_count,
    dropped_count,
    clamped_count,
    decisions,
    PLUGIN_ID,
    ALGORITHM_VERSION,
  )
  Ok({ batch: out_batch, report })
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
  let result : Result[Unit, Error] = try Ok(msg.write(buf)) catch { e => Err(e) }
  match result {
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
      "dan_any.v3.TimelineConfig",
      "dan_any.v3.TimelineReport",
      true,
      false,
    ),
  ])
}

///| 统一插件入口：method="apply"，req.payload = DanmakuBundle，req.config = TimelineConfig。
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
  let batch = match decode_message(req.payload) {
    Ok(value) => (value : @v3.DanmakuBundle)
    Err(_) =>
      return error_response(
        @v3.PluginStatus::PLUGIN_STATUS_BAD_INPUT,
        "batch decode failed",
      )
  }
  let config : @v3.TimelineConfig = if req.config.length() == 0 {
    Default::default()
  } else {
    match decode_message(req.config) {
      Ok(value) => (value : @v3.TimelineConfig)
      Err(_) =>
        return error_response(
          @v3.PluginStatus::PLUGIN_STATUS_BAD_INPUT,
          "config decode failed",
        )
    }
  }
  let outcome = match apply_timeline(batch, config) {
    Ok(value) => value
    Err(message) => return error_response(@v3.PluginStatus::PLUGIN_STATUS_BAD_INPUT, message)
  }
  let batch_bytes = match encode_message(outcome.batch) {
    Some(value) => value
    None =>
      return error_response(
        @v3.PluginStatus::PLUGIN_STATUS_INTERNAL,
        "batch encode failed",
      )
  }
  let report_bytes = match encode_message(outcome.report) {
    Some(value) => value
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
