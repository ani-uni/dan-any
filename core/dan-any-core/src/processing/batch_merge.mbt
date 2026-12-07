// 多 ImportBatch 字段级合并（core 唯一实现）。
//
// 语义（用户 2026-12-07 定案）：
// - 默认保留全部记录、不重映射 id；输出顺序 = 批次输入顺序 + 批内顺序。
// - 同一 record.id：content_digest 不同 → MergeError::RecordIdCollision；相同 → 保留一条并合并 links/origins。
// - origins 按 id 分组调 merge_origin_group（保留首条元数据、扩展取并集、保真保守合并）。
// - origin_links 按 (record_id, origin_id) 去重；attachments 按 sha256 去重。
// - preservation.field_losses 拼接去重；relations 走 add_relation（(source,target,kind) 去重）。
// - weight_signals / merge_groups 拼接。
// - dedupe=true 时最后调 import_dedupe 并把报告写入结果 batch。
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

///| 合并任意多个 ImportBatch。见文件头语义说明。
pub fn merge_import_batches(
  batches : Array[@v3.ImportBatch],
  dedupe~ : Bool = false,
) -> (@v3.ImportBatch, MergeReport) raise MergeError {
  let records_out : Array[@v3.DanmakuRecord] = []
  let seen_digest : Map[String, String] = Map([])
  let origins_all : Array[@v3.OriginRecord] = []
  let link_map : Map[String, Array[@v3.OriginAttachment]] = Map([])
  let link_order : Array[String] = []
  let attachments_out : Array[@v3.BlobAttachment] = []
  let attach_seen : Map[String, Bool] = Map([])
  let losses_out : Array[@v3.FieldLoss] = []
  let loss_seen : Map[String, Bool] = Map([])
  let notes_out : Array[String] = []
  let relations_out : Array[@v3.DanmakuRelation] = []
  let weights_out : Array[@v3.WeightSignal] = []
  let groups_out : Array[@v3.MergeGroup] = []
  let mut input_records = 0
  let mut duplicate_records_dropped = 0
  let mut attachments_deduped = 0
  let mut origin_links_merged = 0
  let mut relations_added = 0

  for batch in batches {
    // ---- records：顺序拼接 + id→digest 对撞检测 ----
    for r in batch.records {
      input_records += 1
      let key = digest_key(r.content_digest)
      match seen_digest.get(r.id) {
        Some(prev) =>
          if prev != key {
            // same id 但 digest 不同（含 None vs Some）视为冲突，不在此处静默丢弃。
            raise MergeError::RecordIdCollision(r.id)
          } else {
            // 仅统计 same id + same digest 的合并；内容去重统计见 dedupe_report。
            duplicate_records_dropped += 1
          }
        None => {
          seen_digest[r.id] = key
          records_out.push(r)
        }
      }
    }
    // ---- origins：先全量收集，末尾按 id 分组合并 ----
    for o in batch.origins {
      origins_all.push(o)
    }
    // ---- origin_links：按 (record_id, origin_id) 去重 ----
    for l in batch.origin_links {
      let arr = match link_map.get(l.record_id) {
        Some(a) => a
        None => {
          let a : Array[@v3.OriginAttachment] = []
          link_map[l.record_id] = a
          link_order.push(l.record_id)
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
          origin_links_merged += 1
        } else {
          arr.push(att)
        }
      }
    }
    // ---- attachments：按 sha256 去重 ----
    for a in batch.attachments {
      let key = @crypto.bytes_to_hex_string(a.sha256)
      if attach_seen.contains(key) {
        attachments_deduped += 1
      } else {
        attach_seen[key] = true
        attachments_out.push(a)
      }
    }
    // ---- preservation：field_losses 拼接去重、note 去重合并 ----
    match batch.preservation {
      Some(p) => {
        for fl in p.field_losses {
          let k = fl.field_path + "||" + fl.reason
          if !loss_seen.contains(k) {
            loss_seen[k] = true
            losses_out.push(fl)
          }
        }
        match p.note {
          Some(n) => if !n.is_empty() && !notes_out.contains(n) { notes_out.push(n) }
          None => ()
        }
      }
      None => ()
    }
    // ---- relations：add_relation 去重（(source,target,kind)） ----
    for rel in batch.relations {
      if add_relation(relations_out, rel) {
        relations_added += 1
      }
    }
    // ---- weights / merge_groups：拼接 ----
    for w in batch.weight_signals {
      weights_out.push(w)
    }
    for g in batch.merge_groups {
      groups_out.push(g)
    }
  }

  // ---- origins 按 id 分组：单条保留原样，多条调 merge_origin_group ----
  let origin_groups : Map[String, Array[@v3.OriginRecord]] = Map([])
  let origin_order : Array[String] = []
  for o in origins_all {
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
      origins_merged += grp.length() - 1
      origins_out.push(merge_origin_group(grp))
    } else {
      origins_out.push(grp[0])
    }
  }

  // ---- 重建 origin_links（首次出现顺序） ----
  let origin_links_out : Array[@v3.OriginLink] = []
  for rid in link_order {
    match link_map.get(rid) {
      Some(arr) => if arr.length() > 0 {
        origin_links_out.push({ record_id: rid, origins: arr })
      }
      None => ()
    }
  }

  // ---- preservation 汇总 ----
  let note = if notes_out.length() > 0 { Some(notes_out.join("; ")) } else { None }
  let preservation : @v3.PreservationReport? = if losses_out.length() > 0 || notes_out.length() > 0 {
    Some({ field_losses: losses_out, note })
  } else {
    None
  }

  let merged : @v3.ImportBatch = {
    records: records_out,
    origins: origins_out,
    origin_links: origin_links_out,
    attachments: attachments_out,
    preservation,
    weight_signals: weights_out,
    relations: relations_out,
    merge_groups: groups_out,
    dedupe_report: None,
  }

  let mut out = merged
  let mut dedupe_applied = false
  if dedupe {
    let (deduped, _) = import_dedupe(merged)
    out = deduped
    dedupe_applied = true
  }

  let report : MergeReport = {
    input_batches: batches.length(),
    input_records,
    output_records: out.records.length(),
    duplicate_records_dropped,
    origins_merged,
    origin_links_merged,
    attachments_deduped,
    field_losses: losses_out.length(),
    relations_added,
    dedupe_applied,
  }
  (out, report)
}
