// 精确去重（计划 §6.5 P4）：
// - Origin Duplicate：Origin ID 相同 → 合并来源关联（扩展并集、保守保真），不抹除证据；
// - Exact Semantic Duplicate：Content Digest 相同 → 标注 RELATION_DUPLICATE 候选，不删除记录；
// - 不误合并来源身份不同的记录：同内容不同来源只建立关系，不合并记录本体；
// - 额外数据完整性信号：同一 Origin 被指向内容不同的记录时报告冲突。

///|
const DEDUPE_ALGO_ID : String = "dan_any.processing.dedupe.exact"

///|
const DEDUPE_ALGO_VERSION : String = "1"

///|
/// 同一 Origin ID 的重复组
#derive(Eq, Debug)
pub(all) struct OriginDuplicateGroup {
  origin_id : String
  occurrences : Int32
}

///|
/// 同一 Content Digest 的精确语义重复组
#derive(Eq, Debug)
pub(all) struct SemanticDuplicateGroup {
  digest_hex : String
  record_ids : Array[String] // 已按 record id 排序（确定性）
}

///|
#derive(Eq, Debug)
pub(all) struct DedupeStats {
  total_records : Int32
  total_origins : Int32
  unique_origin_groups : Int32
  duplicate_origin_groups : Int32
  semantic_duplicate_groups : Int32
  relations_added : Int32
  records_without_digest : Int32 // 缺 digest 或形态非法，不参与语义去重
  origin_conflicts : Int32 // 同一 origin 指向不同内容 digest 的次数
}

///|
#derive(Eq, Debug)
pub(all) struct DedupeResult {
  relations : Array[@v3.DanmakuRelation]
  origin_duplicates : Array[OriginDuplicateGroup]
  semantic_duplicates : Array[SemanticDuplicateGroup]
  deduped_origins : Array[@v3.OriginRecord] // 每 id 一条（扩展并集 + 保守保真）
  conflicting_origin_ids : Array[String]
  stats : DedupeStats
}

///|
/// 保真等级排序：0 最好 → 3 最差；UNSPECIFIED/Unknown 为 4（不参与合并）
fn fidelity_rank(f : @v3.Fidelity) -> Int32 {
  match f {
    @v3.FIDELITY_EXACT_BYTE => 0
    @v3.FIDELITY_EXACT_SEMANTIC => 1
    @v3.FIDELITY_PARTIAL => 2
    @v3.FIDELITY_UNKNOWN => 3
    _ => 4
  }
}

///|
fn fidelity_of_rank(rank : Int32) -> @v3.Fidelity {
  match rank {
    0 => @v3.FIDELITY_EXACT_BYTE
    1 => @v3.FIDELITY_EXACT_SEMANTIC
    2 => @v3.FIDELITY_PARTIAL
    3 => @v3.FIDELITY_UNKNOWN
    _ => @v3.FIDELITY_UNSPECIFIED
  }
}

///|
fn ext_equal(a : @v3.ExtensionPayload, b : @v3.ExtensionPayload) -> Bool {
  a.platform == b.platform &&
  a.payload_type == b.payload_type &&
  a.version == b.version &&
  a.data == b.data
}

///|
/// 合并保真：字节取最好（证据存在即可恢复）、语义取最差（保守），备注去重合并。
fn merge_fidelity(group : Array[@v3.OriginRecord]) -> @v3.FidelitySummary? {
  let mut byte_rank = 4
  let mut sem_rank = -1
  let mut has_any = false
  let notes : Array[String] = []
  let adapter_ids : Array[String] = []
  for o in group {
    if !adapter_ids.contains(o.adapter_id) {
      adapter_ids.push(o.adapter_id)
    }
    match o.fidelity {
      Some(f) => {
        has_any = true
        let br = fidelity_rank(f.byte_fidelity)
        if br < 4 && br < byte_rank {
          byte_rank = br
        }
        let sr = fidelity_rank(f.semantic_fidelity)
        if sr < 4 && sr > sem_rank {
          sem_rank = sr
        }
        match f.note {
          Some(n) => if !n.is_empty() && !notes.contains(n) { notes.push(n) }
          None => ()
        }
      }
      None => ()
    }
  }
  if !has_any {
    return None
  }
  if adapter_ids.length() > 1 {
    notes.push("merged adapters: \{adapter_ids.join(", ")}")
  }
  let note = if notes.length() > 0 { Some(notes.join("; ")) } else { None }
  Some({
    byte_fidelity: fidelity_of_rank(byte_rank),
    semantic_fidelity: fidelity_of_rank(sem_rank),
    note,
  })
}

///|
/// 合并同 id 的来源组：保留首条元数据，扩展载荷取并集，保真按规则合并。
fn merge_origin_group(group : Array[@v3.OriginRecord]) -> @v3.OriginRecord {
  let base = group[0]
  let extensions : Array[@v3.ExtensionPayload] = []
  for o in group {
    for e in o.extensions {
      let mut exists = false
      for x in extensions {
        if ext_equal(x, e) {
          exists = true
          break
        }
      }
      if !exists {
        extensions.push(e)
      }
    }
  }
  {
    id: base.id,
    platform: base.platform,
    format: base.format,
    source_media: base.source_media,
    source_danmaku: base.source_danmaku,
    source_author: base.source_author,
    adapter_id: base.adapter_id,
    adapter_version: base.adapter_version,
    fidelity: merge_fidelity(group),
    imported_at_ms: base.imported_at_ms,
    extensions,
  }
}

///|
/// 精确去重主入口。不修改输入；不删除记录/来源（仅产出合并视图与关系标注）。
pub fn exact_dedupe(
  records : Array[@v3.DanmakuRecord],
  origins : Array[@v3.OriginRecord],
  origin_links : Array[@v3.OriginLink],
  created_at_ms : UInt64?,
) -> DedupeResult {
  // ---- 1. Origin 分组与合并 ----
  let origin_groups : Map[String, Array[@v3.OriginRecord]] = Map::new()
  let origin_order : Array[String] = []
  for o in origins {
    match origin_groups.get(o.id) {
      Some(arr) => arr.push(o)
      None => {
        origin_groups[o.id] = [o]
        origin_order.push(o.id)
      }
    }
  }
  let deduped_origins : Array[@v3.OriginRecord] = []
  let origin_duplicates : Array[OriginDuplicateGroup] = []
  for oid in origin_order {
    let group = origin_groups[oid]
    deduped_origins.push(merge_origin_group(group))
    if group.length() > 1 {
      origin_duplicates.push({ origin_id: oid, occurrences: group.length(), })
    }
  }
  // ---- 2. 语义重复分组（仅接受形态合法的 sha256）----
  let digest_by_record : Map[String, String] = Map::new()
  let digest_groups : Map[String, Array[String]] = Map::new()
  let digest_order : Array[String] = []
  let mut without_digest = 0
  for r in records {
    match r.content_digest {
      Some(d) =>
        if d.algorithm == "sha256" && d.value.length() == 32 {
          let hex = @crypto.bytes_to_hex_string(d.value)
          digest_by_record[r.id] = hex
          match digest_groups.get(hex) {
            Some(arr) => arr.push(r.id)
            None => {
              digest_groups[hex] = [r.id]
              digest_order.push(hex)
            }
          }
        } else {
          without_digest += 1
        }
      None => without_digest += 1
    }
  }
  let relations : Array[@v3.DanmakuRelation] = []
  let semantic_duplicates : Array[SemanticDuplicateGroup] = []
  for hex in digest_order {
    let ids = digest_groups[hex]
    if ids.length() > 1 {
      ids.sort()
      semantic_duplicates.push({ digest_hex: hex, record_ids: ids, })
      // 星形标注：字典序首条为 source，其余为 target（与输入顺序无关，跨节点一致）
      let head = ids[0]
      let mut i = 1
      while i < ids.length() {
        add_relation(
          relations,
          make_relation(
            head,
            ids[i],
            @v3.RELATION_DUPLICATE,
            DEDUPE_ALGO_ID,
            DEDUPE_ALGO_VERSION,
            Some(1.0),
            created_at_ms,
          ),
        )
        |> ignore
        i += 1
      }
    }
  }
  // ---- 3. Origin 冲突：同一 origin 指向不同 content digest ----
  let digest_by_origin : Map[String, String] = Map::new()
  let conflicting_origin_ids : Array[String] = []
  let mut origin_conflicts = 0
  for link in origin_links {
    match digest_by_record.get(link.record_id) {
      Some(d) =>
        for att in link.origins {
          match digest_by_origin.get(att.origin_id) {
            Some(existing) =>
              if existing != d {
                origin_conflicts += 1
                if !conflicting_origin_ids.contains(att.origin_id) {
                  conflicting_origin_ids.push(att.origin_id)
                }
              }
            None => digest_by_origin[att.origin_id] = d
          }
        }
      None => ()
    }
  }
  {
    relations,
    origin_duplicates,
    semantic_duplicates,
    deduped_origins,
    conflicting_origin_ids,
    stats: {
      total_records: records.length(),
      total_origins: origins.length(),
      unique_origin_groups: origin_order.length(),
      duplicate_origin_groups: origin_duplicates.length(),
      semantic_duplicate_groups: semantic_duplicates.length(),
      relations_added: relations.length(),
      records_without_digest: without_digest,
      origin_conflicts,
    },
  }
}
