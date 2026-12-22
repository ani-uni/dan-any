// 导入期无重复约束（作为显式步骤调用；默认导入不再自动去重）。
//
// 三层去重中的「同一 adapter 内」两层，namespace = OriginRecord.adapter_id
// （它编码 platform+format+source；bili-pb / bili-json-up / bili-xml 天然隔离）。
//
// ① platform_id 严格去重：键 (adapter_id, platform, dan_any.platform_id)。
// ② 内容主键兜底：键 (adapter_id, content_digest)，只作用于「没有可靠 platform_id」的记录。
//    有 platform_id 的记录不参与内容层，也绝不因 digest 相同而折叠（不同 dmid 同文本必须保留）。
// 同一键的重复记录合并为一条：信息最完整者胜出，缺失字段由其余记录互补；并列时以最后一条提交为准。
// 保留记录沿用胜出记录的 id，来源关联与权重信号一并指向该 id。
// 两层互不交叉；无可靠平台 ID / 无合法 digest 的记录跳过对应层。
//
// 不记 FieldLoss、不写 relation/merge_group——这是无重复约束，不是有损处理。

const DEDUPE_ALGO_ID : String = "dan_any.processing.import_dedupe"
const DEDUPE_ALGO_VERSION : String = "1"

///| 去重统计（诊断用；同步写入 DanmakuBundle.dedupe_report）。
pub(all) struct ImportDedupeStats {
  mut input_records : Int
  mut output_records : Int
  mut platform_id_removed : Int
  mut content_key_removed : Int
  mut origin_merged : Int
  mut link_merged : Int
}

///| 跨批次去重键：strict = (adapter_id, platform, platform_id)，content = (adapter_id, digest_hex)。
///| 由宿主持久化为唯一索引；长度前缀拼接避免分隔符歧义。
pub(all) struct DedupeKeys {
  strict : Array[String]
  content : Array[String]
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

///| 长度前缀拼接（消除分隔符歧义）。
fn length_key(s : String) -> String {
  "\{s.length()}:\{s}"
}

///| 严格键：(adapter_id, platform, platform_id)。无可靠 ID → None。
fn strict_key(
  record_id : String,
  links : Map[String, Array[@v3.OriginAttachment]],
  by_id : Map[String, @v3.OriginRecord],
  metas : Array[@v3.OriginMeta],
) -> String? {
  match primary_origin(record_id, links, by_id) {
    Some(o) =>
      if o.platform_id.is_empty() {
        None
      } else {
        let aid = @json_ext.origin_adapter_id(metas, o)
        let plat = @json_ext.origin_platform(metas, o)
        Some(length_key(aid) + length_key(plat) + length_key(o.platform_id))
      }
    None => None
  }
}

///| 内容键：(adapter_id, digest_hex)。无合法 digest → None。
fn content_key(
  record_id : String,
  record : @v3.DanmakuRecord,
  links : Map[String, Array[@v3.OriginAttachment]],
  by_id : Map[String, @v3.OriginRecord],
  metas : Array[@v3.OriginMeta],
) -> String? {
  match primary_origin(record_id, links, by_id) {
    Some(o) =>
      match digest_hex(record) {
        Some(hex) => Some(length_key(@json_ext.origin_adapter_id(metas, o)) + length_key(hex))
        None => None
      }
    None => None
  }
}

///| 提取批次全部去重键（按记录顺序，重复键只出现一次）。供宿主持久化到外部索引。
///| 有可靠 platform_id 的记录只吐严格键；content 键只给无严格键的记录兜底。
pub fn extract_dedupe_keys(batch : @v3.DanmakuBundle) -> DedupeKeys {
  let by_id = origins_by_id(batch.origins)
  let links = links_by_record(batch.origin_links)
  let metas = batch.origin_metas
  let strict : Array[String] = []
  let content : Array[String] = []
  let seen_strict : Map[String, Bool] = Map([])
  let seen_content : Map[String, Bool] = Map([])
  for r in batch.records {
    match strict_key(r.id, links, by_id, metas) {
      Some(k) =>
        if !seen_strict.contains(k) {
          seen_strict[k] = true
          strict.push(k)
        }
      None =>
        match content_key(r.id, r, links, by_id, metas) {
          Some(k) =>
            if !seen_content.contains(k) {
              seen_content[k] = true
              content.push(k)
            }
          None => ()
        }
    }
  }
  { strict, content }
}

///| 统计 → proto 报告。
fn make_report(stats : ImportDedupeStats) -> @v3.ImportDedupeReport {
  {
    input_count: stats.input_records.reinterpret_as_uint(),
    output_count: stats.output_records.reinterpret_as_uint(),
    platform_id_removed: stats.platform_id_removed.reinterpret_as_uint(),
    content_key_removed: stats.content_key_removed.reinterpret_as_uint(),
    origin_merged: stats.origin_merged.reinterpret_as_uint(),
    link_merged: stats.link_merged.reinterpret_as_uint(),
    algorithm_id: DEDUPE_ALGO_ID,
    algorithm_version: DEDUPE_ALGO_VERSION,
  }
}

const STRICT_KEY_PREFIX : String = "strict\u{0}"

const CONTENT_KEY_PREFIX : String = "content\u{0}"

///| 公共去重核心：seen_strict/seen_content 为外部已存键（空集合 = 单批次去重）。
///| 返回 (约束后 batch, 新键, 统计)。同键记录合并为最完整的一条，并列时以最后一条提交为准。
fn dedupe_core(
  batch : @v3.DanmakuBundle,
  seen_strict : Map[String, Bool],
  seen_content : Map[String, Bool],
) -> (@v3.DanmakuBundle, DedupeKeys, ImportDedupeStats) {
  let by_id = origins_by_id(batch.origins)
  let links = links_by_record(batch.origin_links)
  let metas = batch.origin_metas
  let keys : Array[String?] = []
  let drop : Map[String, Bool] = Map([])
  for r in batch.records {
    match strict_key(r.id, links, by_id, metas) {
      Some(k) => {
        keys.push(Some(STRICT_KEY_PREFIX + k))
        if seen_strict.contains(k) {
          drop[STRICT_KEY_PREFIX + k] = true
        }
      }
      None =>
        match content_key(r.id, r, links, by_id, metas) {
          Some(k) => {
            keys.push(Some(CONTENT_KEY_PREFIX + k))
            if seen_content.contains(k) {
              drop[CONTENT_KEY_PREFIX + k] = true
            }
          }
          None => keys.push(None)
        }
    }
  }
  let collapsed = collapse_record_groups(
    batch.records,
    links,
    by_id,
    metas,
    keys,
    drop,
    prefer_later_on_tie=true,
  )
  let stats = ImportDedupeStats::{
    input_records: batch.records.length(),
    output_records: collapsed.records.length(),
    platform_id_removed: 0,
    content_key_removed: 0,
    origin_merged: 0,
    link_merged: 0,
  }
  let new_strict : Array[String] = []
  let new_content : Array[String] = []
  for i in 0..<collapsed.out_indices.length() {
    let key = keys[collapsed.out_indices[i]].unwrap()
    if key.has_prefix(STRICT_KEY_PREFIX) {
      let k = strip_key_prefix(key, STRICT_KEY_PREFIX)
      if !seen_strict.contains(k) {
        new_strict.push(k)
      }
    } else {
      let k = strip_key_prefix(key, CONTENT_KEY_PREFIX)
      if !seen_content.contains(k) {
        new_content.push(k)
      }
    }
  }
  for key in collapsed.removed {
    if key.has_prefix(STRICT_KEY_PREFIX) {
      stats.platform_id_removed += 1
    } else {
      stats.content_key_removed += 1
    }
  }

  // ---- 重建 origin_links / origins / weight_signals ----
  let origin_links = links_for_survivors(collapsed.survivors, links)
  let weight_signals = rebind_weight_signals(batch.weight_signals, collapsed.id_remap)
  let (origins, origin_merged) = merge_origins(batch.origins, metas)
  stats.origin_merged = origin_merged
  stats.link_merged = stats.platform_id_removed + stats.content_key_removed
  let report = make_report(stats)
  (
    {
      ..batch,
      records: collapsed.records,
      origin_links,
      origins,
      weight_signals,
      dedupe_report: Some(report),
    },
    { strict: new_strict, content: new_content },
    stats,
  )
}

///| 跨 adapter 同 (platform, platform_id) 合并：完整度最高者胜出（并列取先出现），
///| 来源关联与权重信号并到保留记录。
pub fn merge_same_platform_origins(
  batch : @v3.DanmakuBundle,
) -> (@v3.DanmakuBundle, ImportDedupeStats) {
  let by_id = origins_by_id(batch.origins)
  let links = links_by_record(batch.origin_links)
  let metas = batch.origin_metas
  let keys : Array[String?] = []
  for r in batch.records {
    keys.push(platform_identity_key(r.id, links, by_id, metas))
  }
  let collapsed = collapse_record_groups(
    batch.records,
    links,
    by_id,
    metas,
    keys,
    Map([]),
    prefer_later_on_tie=false,
  )
  let origin_links = links_for_survivors(collapsed.survivors, links)
  let weight_signals = rebind_weight_signals(batch.weight_signals, collapsed.id_remap)
  let (origins, origin_merged) = merge_origins(batch.origins, metas)
  let removed = collapsed.removed.length()
  let stats : ImportDedupeStats = {
    input_records: batch.records.length(),
    output_records: collapsed.records.length(),
    platform_id_removed: removed,
    content_key_removed: 0,
    origin_merged,
    link_merged: removed,
  }
  (
    {
      ..batch,
      records: collapsed.records,
      origin_links,
      origins,
      weight_signals,
      dedupe_report: Some(make_report(stats)),
    },
    stats,
  )
}

///| 去掉键的层前缀。
fn strip_key_prefix(key : String, prefix : String) -> String {
  key[prefix.length():key.length()].to_owned()
}

///| 保留记录的来源关联（保持保留顺序）。
fn links_for_survivors(
  survivors : Array[String],
  links : Map[String, Array[@v3.OriginAttachment]],
) -> Array[@v3.OriginLink] {
  let origin_links : Array[@v3.OriginLink] = []
  for sid in survivors {
    match links.get(sid) {
      Some(arr) =>
        if arr.length() > 0 {
          origin_links.push({ record_id: sid, origins: copy_array(arr) })
        }
      None => ()
    }
  }
  origin_links
}

///| 记录的平台来源身份键：(platform, platform_id)，取首个带 platform_id 的关联来源；无 → None。
fn platform_identity_key(
  record_id : String,
  links : Map[String, Array[@v3.OriginAttachment]],
  by_id : Map[String, @v3.OriginRecord],
  metas : Array[@v3.OriginMeta],
) -> String? {
  let mut key : String? = None
  match links.get(record_id) {
    Some(atts) =>
      for att in atts {
        if key is None {
          match by_id.get(att.origin_id) {
            Some(o) =>
              if !o.platform_id.is_empty() {
                key = Some(
                  length_key(@json_ext.origin_platform(metas, o)) +
                  length_key(o.platform_id),
                )
              }
            None => ()
          }
        }
      }
    None => ()
  }
  key
}

///| 导入期去重主入口。输入 adapter.import_bytes 的产物，输出约束后的 batch。
pub fn import_dedupe(batch : @v3.DanmakuBundle) -> (@v3.DanmakuBundle, ImportDedupeStats) {
  let (out, _, stats) = dedupe_core(batch, Map([]), Map([]))
  (out, stats)
}

///| 跨批次过滤：seen_strict/seen_content 为宿主已持久化的键映射（true = 已存在）。
///| 已存在的键在本批次中的所有记录都会被过滤；返回的 DedupeKeys 只含新键。
pub fn filter_by_keys(
  batch : @v3.DanmakuBundle,
  seen_strict : Map[String, Bool],
  seen_content : Map[String, Bool],
) -> (@v3.DanmakuBundle, DedupeKeys, ImportDedupeStats) {
  dedupe_core(batch, seen_strict, seen_content)
}

///| proto 桥：DanmakuBundle bytes → DedupeKeys bytes（供 core/processing 子路径）。
pub fn extract_dedupe_keys_bytes(batch_bytes : Bytes) -> Bytes {
  let batch = try @v3.DanmakuBundle::read(@lib.BytesReader::from_bytes(batch_bytes)) catch {
    _ => return Bytes::make(0, b'\x00')
  }
  let keys = extract_dedupe_keys(batch)
  let msg : @v3.DedupeKeys = { strict: keys.strict, content: keys.content, }
  encode_or_empty(msg)
}

///| proto 桥：FilterByKeysInput bytes → FilterByKeysResult bytes。
pub fn filter_by_keys_bytes(input_bytes : Bytes) -> Bytes {
  let input = try @v3.FilterByKeysInput::read(@lib.BytesReader::from_bytes(input_bytes)) catch {
    _ => return Bytes::make(0, b'\x00')
  }
  let batch = match input.bundle {
    Some(b) => b
    None => return Bytes::make(0, b'\x00')
  }
  let seen = match input.seen {
    Some(s) => s
    None => @v3.DedupeKeys::default()
  }
  let seen_strict : Map[String, Bool] = Map([])
  let seen_content : Map[String, Bool] = Map([])
  for k in seen.strict { seen_strict[k] = true }
  for k in seen.content { seen_content[k] = true }
  let (out, new_keys, _) = filter_by_keys(batch, seen_strict, seen_content)
  let result : @v3.FilterByKeysResult = {
    bundle: Some(out),
    new_keys: Some({ strict: new_keys.strict, content: new_keys.content, }),
    report: out.dedupe_report,
  }
  encode_or_empty(result)
}

fn[T : @lib.Write] encode_or_empty(msg : T) -> Bytes {
  let buf : @buffer.Buffer = Buffer()
  let r : Result[Unit, Error] = try Ok(msg.write(buf)) catch { e => Err(e) }
  match r {
    Ok(_) => buf.to_bytes()
    Err(_) => Bytes::make(0, b'\x00')
  }
}

///| 同 id 来源合并：单条零拷贝直通，多条按扩展并集与保守保真合并。
fn merge_origins(
  origins : Array[@v3.OriginRecord],
  metas : Array[@v3.OriginMeta],
) -> (Array[@v3.OriginRecord], Int) {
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
  let out : Array[@v3.OriginRecord] = Array(capacity=order.length())
  let mut merged = 0
  for id in order {
    let group = groups[id]
    if group.length() == 1 {
      out.push(group[0])
    } else {
      out.push(merge_origin_group(group, metas))
      merged += @ranks.group_merged_count(group.length())
    }
  }
  (out, merged)
}
