// 导入期无重复约束（core/parser.parse_for / import_parsed 自动调用）。
//
// 三层去重中的「同一 adapter 内」两层，namespace = OriginRecord.adapter_id
// （它编码 platform+format+source；bili-pb / bili-json-up / bili-xml 天然隔离）。
//
// ① platform_id 严格去重：键 (adapter_id, platform, dan_any.platform_id)。
//    同组删后到记录，来源关联合并到保留记录。无标准扩展的记录不参与。
// ② 内容主键 upsert：记录 PK (adapter_id, content_digest)、来源 PK origin_id、
//    关联 PK (adapter_id, content_digest, origin_id)。同 namespace 同内容只留一条
//    记录并挂 multi-origin；同来源只留一条 OriginRecord（扩展取并集、保守保真）。
//
// 不记 FieldLoss、不写 relation/merge_group——这是无重复约束，不是有损处理。

///| 去重统计（诊断用，不写进 ImportBatch）。
pub(all) struct ImportDedupeStats {
  mut input_records : Int
  mut output_records : Int
  mut platform_id_removed : Int
  mut content_key_removed : Int
  mut origin_merged : Int
  mut link_merged : Int
}

///| 记录 → 其来源关联（经 origin_links），保留原始顺序。
fn links_by_record(links : Array[@v3.OriginLink]) -> Map[String, Array[@v3.OriginAttachment]] {
  let out : Map[String, Array[@v3.OriginAttachment]] = Map([])
  for l in links {
    match out.get(l.record_id) {
      Some(arr) =>
        for a in l.origins {
          arr.push(a)
        }
      None => out[l.record_id] = copy_array(l.origins)
    }
  }
  out
}

///|
fn copy_array(a : Array[@v3.OriginAttachment]) -> Array[@v3.OriginAttachment] {
  let out = []
  for x in a {
    out.push(x)
  }
  out
}

///| origin_id → OriginRecord
fn origins_by_id(origins : Array[@v3.OriginRecord]) -> Map[String, @v3.OriginRecord] {
  let out : Map[String, @v3.OriginRecord] = Map([])
  for o in origins {
    out[o.id] = o
  }
  out
}

///| 关联追加：同 origin_id 只留一条（关联 PK 的 origin 维）。
fn append_attachment(arr : Array[@v3.OriginAttachment], a : @v3.OriginAttachment) -> Unit {
  let mut found = false
  for x in arr {
    if x.origin_id == a.origin_id {
      found = true
    }
  }
  if !found {
    arr.push(a)
  }
}

///| 合法 digest（sha256 + 32 字节）→ hex 字符串；否则 None。
fn digest_hex(r : @v3.DanmakuRecord) -> String? {
  match r.content_digest {
    Some(d) =>
      if d.algorithm == "sha256" && d.value.length() == 32 {
        Some(@crypto.bytes_to_hex_string(d.value))
      } else {
        None
      }
    None => None
  }
}

///| 记录的主来源（首个 link 的首个 attachment 对应的 OriginRecord）。
fn primary_origin(
  record_id : String,
  links : Map[String, Array[@v3.OriginAttachment]],
  by_id : Map[String, @v3.OriginRecord],
) -> @v3.OriginRecord? {
  match links.get(record_id) {
    Some(arr) =>
      if arr.length() > 0 {
        by_id.get(arr[0].origin_id)
      } else {
        None
      }
    None => None
  }
}

///| 导入期去重主入口。输入 adapter.import_bytes 的产物，输出约束后的 batch。
pub fn import_dedupe(batch : @v3.ImportBatch) -> (@v3.ImportBatch, ImportDedupeStats) {
  let stats = ImportDedupeStats::{
    input_records: batch.records.length(),
    output_records: 0,
    platform_id_removed: 0,
    content_key_removed: 0,
    origin_merged: 0,
    link_merged: 0,
  }
  let by_id = origins_by_id(batch.origins)
  let links = links_by_record(batch.origin_links)

  // ---- ① platform_id 严格去重（namespace = adapter_id）----
  let pid_groups : Map[String, Array[String]] = Map([]) // key → record ids
  let pid_of : Map[String, String] = Map([]) // record id → key
  let pid_order : Array[String] = []
  for r in batch.records {
    match primary_origin(r.id, links, by_id) {
      Some(o) =>
        match @json_ext.read_platform_id(o) {
          Some(pid) =>
            if !pid.is_empty() {
              let key = length_key(o.adapter_id) + length_key(o.platform) + length_key(pid)
              pid_of[r.id] = key
              match pid_groups.get(key) {
                Some(arr) => arr.push(r.id)
                None => {
                  pid_groups[key] = [r.id]
                  pid_order.push(key)
                }
              }
            }
          None => ()
        }
      None => ()
    }
  }
  let pid_keep : Map[String, String] = Map([]) // key → 保留的 record id
  let pid_drop : Map[String, Bool] = Map([]) // 被删记录 id
  for key in pid_order {
    let ids = pid_groups[key]
    let head = ids[0]
    pid_keep[key] = head
    let mut i = 1
    while i < ids.length() {
      let dropped = ids[i]
      // 来源关联并入同组保留记录，避免平台 ID 严格去重丢失来源证据
      merge_links(head, dropped, links)
      pid_drop[dropped] = true
      stats.platform_id_removed += 1
      i += 1
    }
  }

  // ---- ② 内容主键 upsert（记录 PK = (adapter_id, content_digest)）----
  let record_keep : Array[String] = [] // 保留的 record id（按输入顺序）
  let key_head : Map[String, String] = Map([]) // PK → 保留的 record id
  let record_of : Map[String, @v3.DanmakuRecord] = Map([])
  for r in batch.records {
    record_of[r.id] = r
  }
  for r in batch.records {
    if pid_drop.contains(r.id) {
      continue
    }
    let o = primary_origin(r.id, links, by_id)
    let dhex = digest_hex(r)
    match (o, dhex) {
      (Some(origin), Some(hex)) => {
        let key = length_key(origin.adapter_id) + length_key(hex)
        match key_head.get(key) {
          Some(head) => {
            // 同内容同 namespace：来源关联并入保留记录
            merge_links(head, r.id, links)
            stats.content_key_removed += 1
          }
          None => {
            key_head[key] = r.id
            record_keep.push(r.id)
          }
        }
      }
      _ => record_keep.push(r.id)
    }
  }

  // ---- 重建 records / origin_links / origins ----
  let records : Array[@v3.DanmakuRecord] = []
  for id in record_keep {
    records.push(record_of[id])
  }
  let origin_links : Array[@v3.OriginLink] = []
  for id in record_keep {
    match links.get(id) {
      Some(arr) =>
        if arr.length() > 0 {
          origin_links.push({ record_id: id, origins: copy_array(arr) })
        }
      None => ()
    }
  }
  let (origins, origin_merged) = merge_origins(batch.origins)
  stats.origin_merged = origin_merged
  stats.link_merged = stats.content_key_removed + stats.platform_id_removed
  stats.output_records = records.length()
  ({ ..batch, records, origin_links, origins }, stats)
}

///| 长度前缀拼接（消除分隔符歧义）。
fn length_key(s : String) -> String {
  "\{s.length()}:\{s}"
}

///| 把 dup_id 的来源关联并入 keep_id（去重后 keep_id 才保留）。
fn merge_links(
  keep_id : String,
  dup_id : String,
  links : Map[String, Array[@v3.OriginAttachment]],
) -> Unit {
  match (links.get(keep_id), links.get(dup_id)) {
    (Some(dst), Some(src)) =>
      for a in src {
        append_attachment(dst, a)
      }
    _ => ()
  }
}

///| 同 id 来源合并：扩展并集、保守保真（复用 origin_merge）。
fn merge_origins(origins : Array[@v3.OriginRecord]) -> (Array[@v3.OriginRecord], Int) {
  let groups : Map[String, Array[@v3.OriginRecord]] = Map([])
  let order : Array[String] = []
  for o in origins {
    match groups.get(o.id) {
      Some(arr) => arr.push(o)
      None => {
        groups[o.id] = [o]
        order.push(o.id)
      }
    }
  }
  let out : Array[@v3.OriginRecord] = []
  let mut merged = 0
  for id in order {
    let group = groups[id]
    out.push(merge_origin_group(group))
    if group.length() > 1 {
      merged += group.length() - 1
    }
  }
  (out, merged)
}
