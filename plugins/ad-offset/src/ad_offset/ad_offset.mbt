// ad-offset：平台前置广告/片头时长补偿。
// 语义对齐 danmu_api 的 renren 处理：原时间 < ad_duration 的弹幕剔除；
// 其余弹幕时间整体前移 ad_duration。插件只消费调用方给出的 ad_duration_ms，
// 不请求平台详情，不解析 startingLength/openingLength。

const AD_OFFSET_ALGO_ID : String = "dan_any.plugin.ad-offset"

const AD_OFFSET_ALGO_VERSION : String = "1"

///| 插件结果：补偿后的批次 + 决策报告
pub(all) struct AdOffsetOutcome {
  batch : @v3.ImportBatch
  report : @v3.AdOffsetReport
}

///| 应用前置广告时长补偿。
///| platform 仅写入报告；是否对某条记录生效由 should_apply 决定（例如按来源平台过滤）。
pub fn apply_ad_offset(
  batch : @v3.ImportBatch,
  platform : String,
  ad_duration_ms : UInt,
  should_apply : (String) -> Bool,
) -> AdOffsetOutcome {
  let records : Array[@v3.DanmakuRecord] = []
  let decisions : Array[@v3.AdOffsetDecision] = []
  let platform_by_origin : Map[String, String] = Map([])
  for o in batch.origins {
    platform_by_origin[o.id] = o.platform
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
    if original < ad_duration_ms {
      dropped[r.id] = true
      dropped_count += 1U
      decisions.push(@v3.AdOffsetDecision::{
        record_id: r.id,
        original_position_ms: original,
        decision: @v3.AdOffsetDecision_Decision::DROPPED,
        adjusted_position_ms: None,
      })
    } else {
      kept_count += 1U
      let adjusted = original - ad_duration_ms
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
  let out_batch : @v3.ImportBatch = {
    ..batch,
    records,
    origin_links: links,
    weight_signals: signals,
    relations,
    merge_groups,
  }
  let report : @v3.AdOffsetReport = @v3.AdOffsetReport::AdOffsetReport(
    platform,
    ad_duration_ms,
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
  batch : @v3.ImportBatch,
  platform : String,
  ad_duration_ms : UInt,
) -> AdOffsetOutcome {
  apply_ad_offset(batch, platform, ad_duration_ms, fn(p) { p == platform })
}
