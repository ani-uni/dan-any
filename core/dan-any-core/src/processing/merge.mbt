// 合并（计划 §6.5 P4；v2 MergePlugin 的 v3 迁移）。
// 把「同文本/位置/tag 集/来源平台/媒体，且在 lifetime 窗口内」的重复弹幕合并为
// 一条派生记录（作者 merge[bot]，追加 TAG_PROTECTED），保留成员关系与 v2 兼容统计。
// 不修改输入、不删除成员记录；合并视图仅用于展示。

///|
const MERGE_ALGO_ID : String = "dan_any.processing.merge"

///|
const MERGE_ALGO_VERSION : String = "1"

///|
const MERGE_BOT_DOMAIN : String = "dan_any"

///|
const MERGE_BOT_ID : String = "merge[bot]"

///|
/// 合并配置：lifetime_ms = 0 表示不合并（仅按时间排序返回）
#derive(Eq, Debug)
pub(all) struct MergeConfig {
  lifetime_ms : UInt32
}

///|
pub fn MergeConfig::new(lifetime_ms : UInt32) -> Self {
  { lifetime_ms, }
}

///|
#derive(Eq, Debug)
pub(all) struct MergeStats {
  input_count : Int32
  output_count : Int32
  merged_group_count : Int32
  merged_record_count : Int32
}

///|
/// 合并结果：records 为展示视图（多成员组以合并记录替代，单成员原样）
#derive(Eq, Debug)
pub(all) struct MergeOutcome {
  records : Array[@v3.DanmakuRecord]
  merged_records : Array[@v3.DanmakuRecord]
  merge_groups : Array[@v3.MergeGroup]
  relations : Array[@v3.DanmakuRelation]
  stats : MergeStats
}

///|
/// 内部：合并组状态
priv struct MergeGroupState {
  base : @v3.DanmakuRecord
  mut last_position : UInt32
  members : Array[@v3.DanmakuRecord]
  senders : Array[String]
}

///|
/// 内部：输出槽位（保持排序后的首次出现顺序）
priv enum MergeSlot {
  Single(@v3.DanmakuRecord)
  Group(MergeGroupState)
}

///|
fn danmaku_position(d : @v3.Danmaku) -> UInt32 {
  match d.time {
    Some(t) => t.position_ms
    None => 0U
  }
}

///|
fn record_position(r : @v3.DanmakuRecord) -> UInt32 {
  match r.data {
    Some(d) => danmaku_position(d)
    None => 0U
  }
}

///|
/// 排序键：position → send_time(seconds, nanos) → record id
fn compare_records(a : @v3.DanmakuRecord, b : @v3.DanmakuRecord) -> Int32 {
  let pa = record_position(a)
  let pb = record_position(b)
  if pa < pb {
    return -1
  }
  if pa > pb {
    return 1
  }
  let (sa, na) = send_time_parts(a)
  let (sb, nb) = send_time_parts(b)
  if sa < sb {
    return -1
  }
  if sa > sb {
    return 1
  }
  if na < nb {
    return -1
  }
  if na > nb {
    return 1
  }
  if a.id < b.id {
    return -1
  }
  if a.id > b.id {
    return 1
  }
  0
}

///|
fn send_time_parts(r : @v3.DanmakuRecord) -> (Int64, Int32) {
  match r.data {
    Some(d) =>
      match d.send_time {
        Some(ts) => (ts.seconds, ts.nanos)
        None => (0L, 0)
      }
    None => (0L, 0)
  }
}

///|
/// 长度前缀拼接，消除分隔符歧义
fn key_part(s : String) -> String {
  "\{s.length()}:\{s}"
}

///|
/// 合并键：不可合并的记录（非文本内容/无 data）返回 None
fn merge_key(r : @v3.DanmakuRecord, origin : @v3.OriginRecord?) -> String? {
  let d = match r.data {
    Some(d) => d
    None => return None
  }
  let text = match d.content {
    Some(c) =>
      match c.body {
        @v3.DanmakuContent_Body::Text(t) => t
        _ => return None
      }
    None => return None
  }
  let placement = match d.appearance {
    Some(a) => a.placement.to_enum().0
    None => 0U
  }
  let tag_nums : Array[UInt32] = []
  match d.classification {
    Some(c) =>
      for t in c.tags {
        tag_nums.push(t.to_enum().0)
      }
    None => ()
  }
  tag_nums.sort()
  let mut tag_str = ""
  let mut first = true
  for n in tag_nums {
    if first {
      tag_str = "\{n}"
      first = false
    } else {
      tag_str = "\{tag_str},\{n}"
    }
  }
  let (platform, media) = match origin {
    Some(o) =>
      (
        o.platform,
        match o.source_media {
          Some(m) => "\{m.platform}/\{m.media_id}"
          None => ""
        },
      )
    None => ("", "")
  }
  Some(
    key_part(media) +
    key_part(platform) +
    "\{placement}|" +
    key_part(tag_str) +
    key_part(text),
  )
}

///|
/// 记录 → 首个来源（用于平台/媒体归组）
fn first_origin_by_record(
  origins : Array[@v3.OriginRecord],
  origin_links : Array[@v3.OriginLink],
) -> Map[String, @v3.OriginRecord] {
  let by_id : Map[String, @v3.OriginRecord] = Map([])
  for o in origins {
    by_id[o.id] = o
  }
  let out : Map[String, @v3.OriginRecord] = Map([])
  for link in origin_links {
    for att in link.origins {
      match by_id.get(att.origin_id) {
        Some(o) => if !out.contains(link.record_id) { out[link.record_id] = o }
        None => ()
      }
    }
  }
  out
}

///|
fn sender_of(r : @v3.DanmakuRecord) -> String {
  match r.data {
    Some(d) =>
      match d.author {
        Some(a) =>
          match a.id {
            Some(id) => "\{id.id}@\{id.domain}"
            None => ""
          }
        None => ""
      }
    None => ""
  }
}

///|
/// 构造合并记录（派生记录）：作者 merge[bot]，追加 TAG_PROTECTED，重算 digest
fn build_merged(
  group : MergeGroupState,
  idp : &@identity.RecordIdProvider,
  created_at_ms : UInt64?,
) -> (@v3.DanmakuRecord, @v3.MergeGroup, Array[@v3.DanmakuRelation]) {
  let base_data = group.base.data.unwrap()
  let tags = match base_data.classification {
    Some(c) => c.tags.copy()
    None => []
  }
  if !tags.contains(@v3.Tag::TAG_PROTECTED) {
    tags.push(@v3.Tag::TAG_PROTECTED)
  }
  let data : @v3.Danmaku = {
    time: base_data.time,
    author: Some({ id: Some({ domain: MERGE_BOT_DOMAIN, id: MERGE_BOT_ID, }), }),
    classification: Some({ tags, }),
    appearance: base_data.appearance,
    content: base_data.content,
    send_time: base_data.send_time,
  }
  let digest = @digest.semantic_digest(data)
  let merged_id = idp.new_record_id()
  let record : @v3.DanmakuRecord = {
    id: merged_id,
    data: Some(data),
    content_digest: Some(digest),
  }
  let member_ids : Array[String] = []
  for m in group.members {
    member_ids.push(m.id)
  }
  let first_pos = record_position(group.members[0])
  let last_pos = record_position(group.members[group.members.length() - 1])
  let duration = last_pos.to_int64() - first_pos.to_int64()
  let merge_group : @v3.MergeGroup = {
    merged_record_id: merged_id,
    member_ids,
    senders: group.senders,
    member_count: group.members.length().reinterpret_as_uint(),
    duration_ms: duration.to_uint(),
    algorithm_id: MERGE_ALGO_ID,
    algorithm_version: MERGE_ALGO_VERSION,
  }
  let relations : Array[@v3.DanmakuRelation] = []
  for m in group.members {
    relations.push(
      make_relation(
        merged_id,
        m.id,
        @v3.RELATION_DERIVED,
        MERGE_ALGO_ID,
        MERGE_ALGO_VERSION,
        Some(1.0),
        created_at_ms,
      ),
    )
  }
  (record, merge_group, relations)
}

///| 合并主入口（v2 MergePlugin 语义迁移）。

///| 分组键：媒体 + 来源平台 + Placement + tag 集 + 文本；

///|
/// 窗口：当前记录 position 与候选组 last_position 之差 ≤ lifetime_ms。
pub fn merge_duplicates(
  records : Array[@v3.DanmakuRecord],
  origins : Array[@v3.OriginRecord],
  origin_links : Array[@v3.OriginLink],
  idp : &@identity.RecordIdProvider,
  config : MergeConfig,
  created_at_ms : UInt64?,
) -> MergeOutcome {
  let origin_map = first_origin_by_record(origins, origin_links)
  let sorted = records.copy()
  sorted.sort_by(compare_records)
  if config.lifetime_ms == 0U {
    return {
      records: sorted,
      merged_records: [],
      merge_groups: [],
      relations: [],
      stats: {
        input_count: records.length(),
        output_count: sorted.length(),
        merged_group_count: 0,
        merged_record_count: 0,
      },
    }
  }
  let buckets : Map[String, Array[MergeGroupState]] = Map([])
  let slots : Array[MergeSlot] = []
  for r in sorted {
    match merge_key(r, origin_map.get(r.id)) {
      None => slots.push(MergeSlot::Single(r))
      Some(k) => {
        let bucket = match buckets.get(k) {
          Some(b) => b
          None => {
            let b : Array[MergeGroupState] = []
            buckets[k] = b
            b
          }
        }
        let pos = record_position(r)
        // 与 v2 一致：只考察最近创建的组；超出窗口即新开组
        let mut current : MergeGroupState? = None
        if bucket.length() > 0 {
          let candidate = bucket[bucket.length() - 1]
          let delta = pos.to_int64() - candidate.last_position.to_int64()
          if delta <= config.lifetime_ms.to_int64() {
            current = Some(candidate)
          }
        }
        match current {
          Some(g) => {
            g.members.push(r)
            g.last_position = pos
            let sender = sender_of(r)
            if !sender.is_empty() && !g.senders.contains(sender) {
              g.senders.push(sender)
            }
          }
          None => {
            let sender = sender_of(r)
            let senders = if sender.is_empty() { [] } else { [sender] }
            let g : MergeGroupState = {
              base: r,
              last_position: pos,
              members: [r],
              senders,
            }
            bucket.push(g)
            slots.push(MergeSlot::Group(g))
          }
        }
      }
    }
  }
  let out_records : Array[@v3.DanmakuRecord] = []
  let merged_records : Array[@v3.DanmakuRecord] = []
  let merge_groups : Array[@v3.MergeGroup] = []
  let relations = []
  let mut merged_group_count = 0
  for slot in slots {
    match slot {
      MergeSlot::Single(r) => out_records.push(r)
      MergeSlot::Group(g) =>
        if g.members.length() == 1 {
          out_records.push(g.base)
        } else {
          let (record, mg, rels) = build_merged(g, idp, created_at_ms)
          out_records.push(record)
          merged_records.push(record)
          merge_groups.push(mg)
          for rel in rels {
            relations.push(rel)
          }
          merged_group_count += 1
        }
    }
  }
  {
    records: out_records,
    merged_records,
    merge_groups,
    relations,
    stats: {
      input_count: records.length(),
      output_count: out_records.length(),
      merged_group_count,
      merged_record_count: merged_records.length(),
    },
  }
}
