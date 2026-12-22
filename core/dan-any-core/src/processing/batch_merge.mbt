// 多 DanmakuBundle 字段级合并（core 唯一实现）。
//
// 语义（用户 2026-12-07 定案）：
// - 默认保留全部记录、不重映射 id；输出顺序 = 批次输入顺序 + 批内顺序。
// - 同一 record.id：content_digest 不同 → MergeError::RecordIdCollision；相同 → 保留一条并合并 links/origins。
// - origins 按 id 分组调 merge_origin_group（溯源最丰富者作底、身份字段互补、扩展取并集、保真保守合并）。
// - origin_links 按 (record_id, origin_id) 去重；attachments 按 sha256 去重。
// - preservation.field_losses 拼接去重；relations 走 add_relation（(source,target,kind) 去重）。
// - weight_signals / merge_groups 拼接。
// - dedupe=true 时依次调 import_dedupe（adapter 内）与 merge_same_platform_origins（跨 adapter
//   同 (platform, platform_id)），合并报告写入结果 batch。
//
// OriginRecord.id 内容寻址，绝不前缀化；DanmakuRecord.id 是批内句柄，不做重映射。

///| 合并失败原因。
#derive(Eq, Debug)
pub(all) suberror MergeError {
  RecordIdCollision(String) // 同一 record.id 出现不同 content_digest（参数为冲突的 id）
}

///| 合并诊断报告（不进入 proto；供上层观测与测试）。
pub(all) struct MergeReport {
  mut input_batches : Int
  mut input_records : Int
  mut output_records : Int
  mut duplicate_records_dropped : Int
  mut origins_merged : Int
  mut origin_links_merged : Int
  mut attachments_deduped : Int
  mut field_losses : Int
  mut relations_added : Int
  mut dedupe_applied : Bool
}

///| digest 归一化键：None 与 Some 分开表示；不同 (algorithm, value) ⇒ 不同键。
fn digest_key(d : @v3.Digest?) -> String {
  match d {
    None => "none"
    Some(dg) =>
      "some:" + dg.algorithm + ":" + @crypto.bytes_to_hex_string(dg.value)
  }
}

///| 合并累加器：唯一实现。同步合并与分片 job 都走这里，保证输出一致。
struct MergeAccumulator {
  records_out : Array[@v3.DanmakuRecord]
  seen_digest : Map[String, String]
  origin_metas_out : Array[@v3.OriginMeta]
  origins_all : Array[@v3.OriginRecord]
  link_map : Map[String, Array[@v3.OriginAttachment]]
  link_order : Array[String]
  attachments_out : Array[@v3.BlobAttachment]
  attach_seen : Map[String, Bool]
  losses_out : Array[@v3.FieldLoss]
  loss_seen : Map[String, Bool]
  notes_out : Array[String]
  relations_out : Array[@v3.DanmakuRelation]
  weights_out : Array[@v3.WeightSignal]
  groups_out : Array[@v3.MergeGroup]
  mut input_batches : Int
  mut input_records : Int
  mut duplicate_records_dropped : Int
  mut attachments_deduped : Int
  mut origin_links_merged : Int
  mut relations_added : Int
}

///|
fn MergeAccumulator::new() -> MergeAccumulator {
  {
    records_out: [],
    seen_digest: Map([]),
    origin_metas_out: [],
    origins_all: [],
    link_map: Map([]),
    link_order: [],
    attachments_out: [],
    attach_seen: Map([]),
    losses_out: [],
    loss_seen: Map([]),
    notes_out: [],
    relations_out: [],
    weights_out: [],
    groups_out: [],
    input_batches: 0,
    input_records: 0,
    duplicate_records_dropped: 0,
    attachments_deduped: 0,
    origin_links_merged: 0,
    relations_added: 0,
  }
}

///| 并入一个批次（顺序敏感：必须在 finish 前按输入顺序调用）。
fn MergeAccumulator::add_batch(
  self : MergeAccumulator,
  batch : @v3.DanmakuBundle,
) -> Unit raise MergeError {
  self.input_batches += 1
  // ---- records：顺序拼接 + id→digest 对撞检测 ----
  for r in batch.records {
    self.input_records += 1
    let key = digest_key(r.content_digest)
    match self.seen_digest.get(r.id) {
      Some(prev) =>
        if prev != key {
          // same id 但 digest 不同（含 None vs Some）视为冲突，不在此处静默丢弃。
          raise MergeError::RecordIdCollision(r.id)
        } else {
          // 仅统计 same id + same digest 的合并；内容去重统计见 dedupe_report。
          self.duplicate_records_dropped += 1
        }
      None => {
        self.seen_digest[r.id] = key
        self.records_out.push(r)
      }
    }
  }
  // ---- origin_metas 去重合并并构造本批 meta_index 映射表 ----
  let meta_remap : Array[UInt] = Array(capacity=batch.origin_metas.length())
  for m in batch.origin_metas {
    meta_remap.push(@json_ext.intern_origin_meta(self.origin_metas_out, m))
  }
  // ---- origins：重映射 meta_index 后全量收集，末尾按 id 分组合并 ----
  for o in batch.origins {
    let old_idx = o.meta_index.reinterpret_as_int()
    let new_idx = if old_idx >= 0 && old_idx < meta_remap.length() {
      meta_remap[old_idx]
    } else {
      o.meta_index
    }
    self.origins_all.push(
      if new_idx == o.meta_index { o } else { { ..o, meta_index: new_idx } },
    )
  }
  // ---- origin_links：按 (record_id, origin_id) 去重 ----
  for l in batch.origin_links {
    let arr = match self.link_map.get(l.record_id) {
      Some(a) => a
      None => {
        let a : Array[@v3.OriginAttachment] = []
        self.link_map[l.record_id] = a
        self.link_order.push(l.record_id)
        a
      }
    }
    for att in l.origins {
      let mut found = false
      for x in arr {
        if x.origin_id == att.origin_id {
          found = true
          break
        }
      }
      if found {
        self.origin_links_merged += 1
      } else {
        arr.push(att)
      }
    }
  }
  // ---- attachments：按 sha256 去重 ----
  for a in batch.attachments {
    let key = @crypto.bytes_to_hex_string(a.sha256)
    if self.attach_seen.contains(key) {
      self.attachments_deduped += 1
    } else {
      self.attach_seen[key] = true
      self.attachments_out.push(a)
    }
  }
  // ---- preservation：field_losses 拼接去重、note 去重合并 ----
  match batch.preservation {
    Some(p) => {
      for fl in p.field_losses {
        let k = fl.field_path + "||" + fl.reason
        if !self.loss_seen.contains(k) {
          self.loss_seen[k] = true
          self.losses_out.push(fl)
        }
      }
      match p.note {
        Some(n) => if !n.is_empty() && !self.notes_out.contains(n) {
          self.notes_out.push(n)
        }
        None => ()
      }
    }
    None => ()
  }
  // ---- relations：add_relation 去重（(source,target,kind)） ----
  for rel in batch.relations {
    if add_relation(self.relations_out, rel) {
      self.relations_added += 1
    }
  }
  // ---- weights / merge_groups：拼接 ----
  for w in batch.weight_signals {
    self.weights_out.push(w)
  }
  for g in batch.merge_groups {
    self.groups_out.push(g)
  }
}

///| 收尾：origins 分组、重建 links、preservation 汇总、可选 dedupe、编码前结构。
fn MergeAccumulator::finish(
  self : MergeAccumulator,
  dedupe : Bool,
) -> (@v3.DanmakuBundle, MergeReport) {
  // ---- origins 按 id 分组：单条保留原样，多条调 merge_origin_group ----
  let origin_groups : Map[String, Array[@v3.OriginRecord]] = Map([])
  let origin_order : Array[String] = []
  for o in self.origins_all {
    match origin_groups.get(o.id) {
      Some(arr) => arr.push(o)
      None => {
        origin_groups[o.id] = [o]
        origin_order.push(o.id)
      }
    }
  }
  let origins_out : Array[@v3.OriginRecord] = []
  let mut origins_merged = 0
  for id in origin_order {
    let grp = origin_groups[id]
    if grp.length() > 1 {
      origins_merged += @ranks.group_merged_count(grp.length())
      origins_out.push(merge_origin_group(grp, self.origin_metas_out))
    } else {
      origins_out.push(grp[0])
    }
  }

  // ---- 重建 origin_links（首次出现顺序） ----
  let origin_links_out : Array[@v3.OriginLink] = []
  for rid in self.link_order {
    match self.link_map.get(rid) {
      Some(arr) => if arr.length() > 0 {
        origin_links_out.push({ record_id: rid, origins: arr })
      }
      None => ()
    }
  }

  // ---- preservation 汇总 ----
  let note = if self.notes_out.length() > 0 {
    Some(self.notes_out.join("; "))
  } else {
    None
  }
  let preservation : @v3.PreservationReport? = if self.losses_out.length() > 0 ||
    self.notes_out.length() > 0 {
    Some({ field_losses: self.losses_out, note })
  } else {
    None
  }

  let merged : @v3.DanmakuBundle = {
    records: self.records_out,
    origins: origins_out,
    origin_links: origin_links_out,
    attachments: self.attachments_out,
    preservation,
    weight_signals: self.weights_out,
    relations: self.relations_out,
    merge_groups: self.groups_out,
    header: None,
    dedupe_report: None,
    origin_metas: self.origin_metas_out,
  }

  let mut out = merged
  let mut dedupe_applied = false
  if dedupe {
    let (within, within_stats) = import_dedupe(merged)
    let (crossed, cross_stats) = merge_same_platform_origins(within)
    let stats : ImportDedupeStats = {
      input_records: within_stats.input_records,
      output_records: cross_stats.output_records,
      platform_id_removed: within_stats.platform_id_removed +
        cross_stats.platform_id_removed,
      content_key_removed: within_stats.content_key_removed,
      origin_merged: within_stats.origin_merged + cross_stats.origin_merged,
      link_merged: within_stats.link_merged + cross_stats.link_merged,
    }
    out = { ..crossed, dedupe_report: Some(make_report(stats)) }
    dedupe_applied = true
  }

  let report : MergeReport = {
    input_batches: self.input_batches,
    input_records: self.input_records,
    output_records: out.records.length(),
    duplicate_records_dropped: self.duplicate_records_dropped,
    origins_merged,
    origin_links_merged: self.origin_links_merged,
    attachments_deduped: self.attachments_deduped,
    field_losses: self.losses_out.length(),
    relations_added: self.relations_added,
    dedupe_applied,
  }
  (out, report)
}

///| 合并任意多个 DanmakuBundle。见文件头语义说明。
pub fn merge_import_batches(
  batches : Array[@v3.DanmakuBundle],
  dedupe~ : Bool = false,
) -> (@v3.DanmakuBundle, MergeReport) raise MergeError {
  let acc = MergeAccumulator::new()
  for batch in batches {
    acc.add_batch(batch)
  }
  acc.finish(dedupe)
}
