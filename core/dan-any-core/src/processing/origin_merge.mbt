// 来源合并原语（导入期去重 / 插件联邦去重共用）。
//
// 同一来源身份（OriginRecord.id）的多次导入只保留一条合并视图：
// 保留首条元数据，扩展载荷按四字段全等取并集，保真按「字节取最好、语义取最差」保守合并。
// 不记 FieldLoss、不写 relation/merge_group——这是导入期的无重复约束，不是有损处理。

///| 保真等级排序：0 最好 → 3 最差；UNSPECIFIED/Unknown 为 4（不参与合并）
fn fidelity_rank(f : @v3.Fidelity) -> Int {
  match f {
    @v3.FIDELITY_EXACT_BYTE => 0
    @v3.FIDELITY_EXACT_SEMANTIC => 1
    @v3.FIDELITY_PARTIAL => 2
    @v3.FIDELITY_UNKNOWN => 3
    _ => @ranks.FIDELITY_RANK_UNSPECIFIED
  }
}

///|
fn fidelity_of_rank(rank : Int) -> @v3.Fidelity {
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
  a.payload_type == b.payload_type && a.data == b.data
}

///| 合并保真：字节取最好（证据存在即可恢复）、语义取最差（保守），备注去重合并。
pub fn merge_fidelity(
  group : Array[@v3.OriginRecord],
  metas : Array[@v3.OriginMeta],
) -> @v3.FidelitySummary? {
  let mut byte_rank = @ranks.FIDELITY_RANK_UNSPECIFIED
  let mut sem_rank = @ranks.FIDELITY_RANK_UNSPECIFIED
  let mut has_any = false
  let notes : Array[String] = []
  let adapter_ids : Array[String] = []
  for o in group {
    let aid = @json_ext.origin_adapter_id(metas, o)
    if !aid.is_empty() && !adapter_ids.contains(aid) {
      adapter_ids.push(aid)
    }
    match @json_ext.origin_fidelity(metas, o) {
      Some(f) => {
        has_any = true
        byte_rank = @ranks.merge_byte_rank(
          byte_rank,
          fidelity_rank(f.byte_fidelity),
        )
        sem_rank = @ranks.merge_semantic_rank(
          sem_rank,
          fidelity_rank(f.semantic_fidelity),
        )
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

///| 合并同 id 的来源组：保留首条 meta_index，扩展载荷取并集，保真按规则合并。
pub fn merge_origin_group(
  group : Array[@v3.OriginRecord],
  metas : Array[@v3.OriginMeta],
) -> @v3.OriginRecord {
  let base = group[0]
  let extensions : Array[@v3.ExtensionPayload] = []
  let mut platform_id = base.platform_id
  for o in group {
    if platform_id.is_empty() && !o.platform_id.is_empty() {
      platform_id = o.platform_id
    }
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
  let merged_fid = merge_fidelity(group, metas)
  let base_default_fid = match @json_ext.origin_meta(metas, base) {
    Some(m) => m.default_fidelity
    None => None
  }
  let fidelity = if merged_fid == base_default_fid { None } else { merged_fid }
  {
    id: base.id,
    meta_index: base.meta_index,
    source_danmaku: base.source_danmaku,
    source_author: base.source_author,
    fidelity,
    imported_at_ms: base.imported_at_ms,
    extensions,
    platform_id,
  }
}
