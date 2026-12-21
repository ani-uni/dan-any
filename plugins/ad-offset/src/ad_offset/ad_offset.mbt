const AD_OFFSET_PLUGIN_ID : String = "dan_any.plugin.ad-offset"

const AD_OFFSET_ALGO_ID : String = "dan_any.plugin.ad-offset"

const AD_OFFSET_ALGO_VERSION : String = "1"

///| 插件结果：补偿后的批次 + 决策报告
pub(all) struct AdOffsetOutcome {
  batch : @v3.DanmakuBundle
  report : @v3.AdOffsetReport
}

///| 应用前置广告时长补偿。
///| platform 仅写入报告；是否对某条记录生效由 should_apply 决定（例如按来源平台过滤）。
pub fn apply_ad_offset(
  batch : @v3.DanmakuBundle,
  _platform : String,
  ad_duration_ms : UInt,
  should_apply : (String) -> Bool,
) -> AdOffsetOutcome {
  let records : Array[@v3.DanmakuRecord] = []
  let decisions : Array[@v3.AdOffsetDecision] = []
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
          Some(p) => {
            if !platform_by_record.contains(link.record_id) {
              platform_by_record[link.record_id] = p
            }
          }
          None => ()
        }
      }
    }
  }
  let dropped : Map[String, Bool] = Map([])
  let mut kept_count : UInt = 0U
  let mut dropped_count : UInt = 0U
  for r in batch.records {
    let origin_platform = match platform_by_record.get(r.id) {
      Some(p) => p
      None => ""
    }
    if !should_apply(origin_platform) {
      records.push(r)
      continue
    }
    let original = match r.data {
      Some(d) => match d.time {
        Some(t) => t.position_ms
        None => 0U
      }
      None => 0U
    }
    match @bounds.ad_offset_shift(original, ad_duration_ms) {
      None => {
        dropped[r.id] = true
        dropped_count += 1U
        decisions.push(@v3.AdOffsetDecision::{
          record_id: r.id,
          original_position_ms: original,
          decision: @v3.AdOffsetDecision_Decision::DROPPED,
          adjusted_position_ms: None,
        })
      }
      Some(adjusted) => {
        kept_count += 1U
        let data = match r.data {
          Some(d) => {
            let time = match d.time {
              Some(t) => Some({ ..t, position_ms: adjusted })
              None => None
            }
            Some({ ..d, time })
          }
          None => None
        }
        records.push({ ..r, data })
        decisions.push(@v3.AdOffsetDecision::{
          record_id: r.id,
          original_position_ms: original,
          decision: @v3.AdOffsetDecision_Decision::KEPT,
          adjusted_position_ms: Some(adjusted),
        })
      }
    }
  }
  // 丢弃记录后同步清理关联数组，避免孤儿 link/signal/relation。
  let links : Array[@v3.OriginLink] = []
  for link in batch.origin_links {
    if !dropped.contains(link.record_id) {
      links.push(link)
    }
  }
  let signals : Array[@v3.WeightSignal] = []
  for w in batch.weight_signals {
    if !dropped.contains(w.target_record_id) {
      signals.push(w)
    }
  }
  let relations : Array[@v3.DanmakuRelation] = []
  for rel in batch.relations {
    if !dropped.contains(rel.source_id) && !dropped.contains(rel.target_id) {
      relations.push(rel)
    }
  }
  let merge_groups : Array[@v3.MergeGroup] = []
  for g in batch.merge_groups {
    let members : Array[String] = []
    for m in g.member_ids {
      if !dropped.contains(m) { members.push(m) }
    }
    if !dropped.contains(g.merged_record_id) && members.length() > 0 {
      merge_groups.push({ ..g, member_ids: members })
    }
  }
  let out_batch : @v3.DanmakuBundle = {
    ..batch,
    records,
    origin_links: links,
    weight_signals: signals,
    relations,
    merge_groups,
  }
  let report : @v3.AdOffsetReport = @v3.AdOffsetReport::AdOffsetReport(
    batch.records.length().reinterpret_as_uint(),
    kept_count,
    dropped_count,
    decisions,
    AD_OFFSET_ALGO_ID,
    AD_OFFSET_ALGO_VERSION,
  )
  { batch: out_batch, report }
}

///| 默认：只处理指定平台（platform 参数）的记录。
pub fn apply_ad_offset_for_platform(
  batch : @v3.DanmakuBundle,
  platform : String,
  ad_duration_ms : UInt,
) -> AdOffsetOutcome {
  apply_ad_offset(batch, platform, ad_duration_ms, fn(p) { p == platform })
}

///| 从源/目标时长推导缩放倍率；缺失或非正时长回退 1.0。
fn ratio_from_durations(config : @v3.AdOffsetConfig) -> Double {
  match config.source_duration_ms {
    Some(src) =>
      match config.target_duration_ms {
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

///| 生效的缩放倍率。
fn effective_scale_ratio(config : @v3.AdOffsetConfig) -> Double {
  match config.scale_ratio {
    Some(s) => if !s.is_nan() && !s.is_inf() && s > 0.0 { s } else { ratio_from_durations(config) }
    None => ratio_from_durations(config)
  }
}

///| 生效的偏移毫秒。
fn effective_offset_ms(config : @v3.AdOffsetConfig) -> Int64 {
  match config.offset_ms {
    Some(off) => off
    None => 0L
  }
}

///| 时间轴变换：位置按倍率缩放后再加偏移；负位置丢弃并清理关联引用。
pub fn apply_timeline_transform(
  batch : @v3.DanmakuBundle,
  config : @v3.AdOffsetConfig,
) -> AdOffsetOutcome {
  let scale_ratio = effective_scale_ratio(config)
  let offset_ms = effective_offset_ms(config)
  let use_apply_list = config.apply_platforms.length() > 0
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
          Some(p) =>
            if !platform_by_record.contains(link.record_id) {
              platform_by_record[link.record_id] = p
            }
          None => ()
        }
      }
    }
  }
  let records : Array[@v3.DanmakuRecord] = []
  let decisions : Array[@v3.AdOffsetDecision] = []
  let dropped : Map[String, Bool] = Map([])
  let mut kept_count : UInt = 0U
  let mut dropped_count : UInt = 0U
  for r in batch.records {
    let origin_platform = match platform_by_record.get(r.id) {
      Some(p) => p
      None => ""
    }
    let apply = if use_apply_list {
      config.apply_platforms.contains(origin_platform)
    } else {
      true
    }
    if !apply {
      records.push(r)
      continue
    }
    let original = match r.data {
      Some(d) =>
        match d.time {
          Some(t) => t.position_ms
          None => 0U
        }
      None => 0U
    }
    let scaled_f = (original.to_double() * scale_ratio).round()
    let shifted : Int64? = if scaled_f >= 9223372036854775808.0 {
      if offset_ms >= 0L || scaled_f.is_inf() {
        Some(4294967295L)
      } else {
        let excess_f = scaled_f - 9223372036854775808.0
        if excess_f > 4294967295.0 {
          Some(4294967295L)
        } else {
          Some(@bounds.combine_high_offset(excess_f.to_int64(), offset_ms))
        }
      }
    } else {
      @bounds.combine_scaled_offset(scaled_f.to_int64(), offset_ms)
    }
    match shifted {
      None => {
        dropped[r.id] = true
        dropped_count += 1U
        decisions.push(@v3.AdOffsetDecision::{
          record_id: r.id,
          original_position_ms: original,
          decision: @v3.AdOffsetDecision_Decision::DROPPED,
          adjusted_position_ms: None,
        })
      }
      Some(clamped) => {
        kept_count += 1U
        let adjusted = clamped.to_uint()
        let new_record : @v3.DanmakuRecord = match r.data {
          Some(d) => {
            let time = match d.time {
              Some(t) => Some({ ..t, position_ms: adjusted })
              None => None
            }
            let new_data : @v3.Danmaku = { ..d, time }
            let digest = @digest.semantic_digest(new_data)
            { ..r, data: Some(new_data), content_digest: Some(digest) }
          }
          None => r
        }
        records.push(new_record)
        decisions.push(@v3.AdOffsetDecision::{
          record_id: r.id,
          original_position_ms: original,
          decision: @v3.AdOffsetDecision_Decision::KEPT,
          adjusted_position_ms: Some(adjusted),
        })
      }
    }
  }
  let links : Array[@v3.OriginLink] = []
  for link in batch.origin_links {
    if !dropped.contains(link.record_id) {
      links.push(link)
    }
  }
  let signals : Array[@v3.WeightSignal] = []
  for w in batch.weight_signals {
    if !dropped.contains(w.target_record_id) {
      signals.push(w)
    }
  }
  let relations : Array[@v3.DanmakuRelation] = []
  for rel in batch.relations {
    if !dropped.contains(rel.source_id) && !dropped.contains(rel.target_id) {
      relations.push(rel)
    }
  }
  let merge_groups : Array[@v3.MergeGroup] = []
  for g in batch.merge_groups {
    let members : Array[String] = []
    for m in g.member_ids {
      if !dropped.contains(m) { members.push(m) }
    }
    if !dropped.contains(g.merged_record_id) && members.length() > 0 {
      merge_groups.push({ ..g, member_ids: members })
    }
  }
  let out_batch : @v3.DanmakuBundle = {
    ..batch,
    records,
    origin_links: links,
    weight_signals: signals,
    relations,
    merge_groups,
  }
  let report : @v3.AdOffsetReport = @v3.AdOffsetReport::AdOffsetReport(
    batch.records.length().reinterpret_as_uint(),
    kept_count,
    dropped_count,
    decisions,
    AD_OFFSET_ALGO_ID,
    AD_OFFSET_ALGO_VERSION,
  )
  { batch: out_batch, report }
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
  @v3.PluginManifest::PluginManifest(AD_OFFSET_PLUGIN_ID, "0.1.0", [
    @v3.PluginMethodSpec::PluginMethodSpec(
      "apply",
      "dan_any.v3.DanmakuBundle",
      "dan_any.v3.AdOffsetConfig",
      "dan_any.v3.AdOffsetReport",
      true,
      false,
    ),
  ])
}

///| 统一插件入口：method="apply"，req.payload = DanmakuBundle，req.config = AdOffsetConfig。
///| apply_platforms 非空时只补偿来源平台在列表中的记录；否则只处理 config.platform。
pub fn run_plugin(req : @v3.PluginRequest) -> @v3.PluginResponse {
  if req.plugin_id != AD_OFFSET_PLUGIN_ID {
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
    Err(_) => return error_response(@v3.PluginStatus::PLUGIN_STATUS_BAD_INPUT, "batch decode failed")
  }
  let config : @v3.AdOffsetConfig = if req.config.length() == 0 {
    Default::default()
  } else {
    let r : Result[@v3.AdOffsetConfig, Error] = decode_message(req.config)
    match r {
      Ok(v) => v
      Err(_) => return error_response(@v3.PluginStatus::PLUGIN_STATUS_BAD_INPUT, "config decode failed")
    }
  }
  let outcome = apply_timeline_transform(batch, config)
  let batch_bytes = match encode_message(outcome.batch) {
    Some(v) => v
    None => return error_response(@v3.PluginStatus::PLUGIN_STATUS_INTERNAL, "batch encode failed")
  }
  let report_bytes = match encode_message(outcome.report) {
    Some(v) => v
    None => return error_response(@v3.PluginStatus::PLUGIN_STATUS_INTERNAL, "report encode failed")
  }
  @v3.PluginResponse::{
    ..Default::default(),
    status: @v3.PluginStatus::PLUGIN_STATUS_OK,
    output_bundle: batch_bytes,
    report: report_bytes,
  }
}
