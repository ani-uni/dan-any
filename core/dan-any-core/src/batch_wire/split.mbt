// DanmakuBundle 字节级分片：recordsOnly（只复制 records）与 fullMetadata（按引用过滤）。
// 全程 wire 层扫描与字节拷贝，不 Decode 成对象。

///|
/// 分片模式。
pub(all) enum SplitMode {
  RecordsOnly
  FullMetadata
}

///|
fn field_key(source : Bytes, range : (Int32, Int32)) -> Bytes {
  source[range.0:range.1].to_owned()
}

///|
/// 读 [start,end) 内字段号 number 的所有 wire-type-2 值区间。
fn all_bytes_fields(
  source : Bytes,
  start : Int32,
  end : Int32,
  number : Int32,
) -> Array[(Int32, Int32)] {
  let out : Array[(Int32, Int32)] = []
  let mut i = start
  while i < end {
    match @wire.next_field(source, i, end) {
      Ok((field, next)) => {
        if field.number == number && field.wire_type == 2 {
          out.push((field.value_start, field.value_end))
        }
        i = next
      }
      Err(_) => break
    }
  }
  out
}

///|
/// 从一条 DanmakuRecord 的字节区间取 id（字段 1）的相等 key。
fn record_id_key(source : Bytes, start : Int32, end : Int32) -> Bytes? {
  match first_bytes_field(source, start, end, 1) {
    Some(range) => Some(field_key(source, range))
    None => None
  }
}

///|
/// message 的 [start,end) 内是否有一个字符串字段落在 ids 集合里。
fn message_matches(
  source : Bytes,
  start : Int32,
  end : Int32,
  primary : Int32,
  secondary : Int32,
  ids : Map[Bytes, Bool],
) -> Bool {
  let mut i = start
  while i < end {
    match @wire.next_field(source, i, end) {
      Ok((field, next)) => {
        if field.wire_type == 2 &&
          (field.number == primary || field.number == secondary) &&
          ids.contains(field_key(source, (field.value_start, field.value_end))) {
          return true
        }
        i = next
      }
      Err(_) => break
    }
  }
  false
}

///| 从一条保留的 OriginLink 收集被引用的 origin_id 与 raw.sha256。

///|
/// 返回 true 表示存在无法映射到 sha256 的 locator-only 附件（此时附件应整体保留）。
fn collect_link_refs(
  source : Bytes,
  start : Int32,
  end : Int32,
  origin_ids : Map[Bytes, Bool],
  sha256s : Map[Bytes, Bool],
) -> Bool {
  let mut locator_only = false
  for attachment in all_bytes_fields(source, start, end, 2) {
    match first_bytes_field(source, attachment.0, attachment.1, 1) {
      Some(range) => origin_ids[field_key(source, range)] = true
      None => locator_only = true
    }
    match first_bytes_field(source, attachment.0, attachment.1, 3) {
      Some((raw_start, raw_end)) =>
        match first_bytes_field(source, raw_start, raw_end, 1) {
          Some(range) => sha256s[field_key(source, range)] = true
          None => locator_only = true
        }
      None => locator_only = true
    }
  }
  locator_only
}

///|
fn chunk_count_for(
  total_records : Int32,
  records_per_chunk : Int32,
) -> Int32 where {
  proof_require: 0 <= total_records && 0 < records_per_chunk,
  proof_ensure: count => chunk_count_valid(
    total_records,
    records_per_chunk,
    count,
  ),
} {
  if total_records == 0 {
    0
  } else {
    (total_records - 1) / records_per_chunk + 1
  }
}

///|
fn chunk_range(
  total_records : Int32,
  records_per_chunk : Int32,
  chunk_index : Int32,
) -> (Int32, Int32) where {
  proof_require: 0 < total_records &&
    0 < records_per_chunk &&
    0 <= chunk_index &&
    chunk_index * records_per_chunk < total_records,
  proof_ensure: range => chunk_range_valid(
    total_records,
    records_per_chunk,
    chunk_index,
    range,
  ),
} {
  let lo = chunk_index * records_per_chunk
  let rem = total_records - lo
  let hi = if rem > records_per_chunk {
    lo + records_per_chunk
  } else {
    total_records
  }
  (lo, hi)
}

///|
fn record_chunk_index(
  record_index : Int32,
  records_per_chunk : Int32,
) -> Int32 where {
  proof_require: 0 <= record_index && 0 < records_per_chunk,
  proof_ensure: ci => record_chunk_valid(record_index, records_per_chunk, ci),
} {
  record_index / records_per_chunk
}

///|
/// 字节级分片：recordsPerChunk<=0 返回 Err；空输入返回空数组。
pub fn split(
  bytes : Bytes,
  records_per_chunk : Int32,
  mode : SplitMode,
) -> Result[Array[Bytes], String] {
  if records_per_chunk <= 0 {
    return Err("splitBatch: records_per_chunk 必须 > 0")
  }
  let full = match mode {
    SplitMode::RecordsOnly => false
    SplitMode::FullMetadata => true
  }
  let all_records : Array[(Int32, Int32)] = []
  let chunks_ids : Array[Map[Bytes, Bool]] = []
  let record_chunk : Map[Bytes, Int32] = Map([])
  let meta : Array[@wire.WireField] = []
  let mut i = 0
  while i < bytes.length() {
    let (field, next) = match @wire.next_field(bytes, i, bytes.length()) {
      Ok(v) => v
      Err(e) => return Err(e)
    }
    if field.wire_type == 2 && field.number == 1 {
      let ci = record_chunk_index(all_records.length(), records_per_chunk)
      if ci >= chunks_ids.length() {
        chunks_ids.push(Map([]))
      }
      all_records.push((field.tag_start, field.field_end))
      match record_id_key(bytes, field.value_start, field.value_end) {
        Some(key) => {
          chunks_ids[ci][key] = true
          record_chunk[key] = ci
        }
        None => ()
      }
    } else if full {
      meta.push(field)
    }
    i = next
  }
  let out : Array[Bytes] = []
  let total_records = all_records.length()
  let chunk_count = chunk_count_for(total_records, records_per_chunk)
  // fullMetadata：先按 record_id → chunk 收集每片被引用的 origin_id / sha256。
  let chunks_origins : Array[Map[Bytes, Bool]] = []
  let chunks_sha256 : Array[Map[Bytes, Bool]] = []
  let chunks_locator_only : Array[Bool] = []
  let chunks_has_links : Array[Bool] = []
  if full {
    for _ in 0..<chunk_count {
      chunks_origins.push(Map([]))
      chunks_sha256.push(Map([]))
      chunks_locator_only.push(false)
      chunks_has_links.push(false)
    }
    for m in meta {
      if m.wire_type == 2 && m.number == 3 {
        // 一条 OriginLink：按其 record_id 找到所属分片。
        match first_bytes_field(bytes, m.value_start, m.value_end, 1) {
          Some(range) =>
            match record_chunk.get(field_key(bytes, range)) {
              Some(ci) => {
                chunks_has_links[ci] = true
                let locator_only = collect_link_refs(
                  bytes,
                  m.value_start,
                  m.value_end,
                  chunks_origins[ci],
                  chunks_sha256[ci],
                )
                if locator_only {
                  chunks_locator_only[ci] = true
                }
              }
              None => ()
            }
          None => ()
        }
      }
    }
  }
  for ci in 0..<chunk_count {
    let buf : Buffer = Buffer()
    let (lo, hi) = chunk_range(total_records, records_per_chunk, ci)
    for ri in lo..<hi {
      let r = all_records[ri]
      buf.write_bytesview(bytes[r.0:r.1])
    }
    if full {
      for m in meta {
        if m.number == 2 {
          // OriginRecord：无 link 信息时原样保留；否则只保留被该片 OriginLink 引用的 origin。
          if !chunks_has_links[ci] {
            buf.write_bytesview(bytes[m.tag_start:m.field_end])
          } else {
            match first_bytes_field(bytes, m.value_start, m.value_end, 1) {
              Some(range) =>
                if chunks_origins[ci].contains(field_key(bytes, range)) {
                  buf.write_bytesview(bytes[m.tag_start:m.field_end])
                }
              None => ()
            }
          }
        } else if m.number == 4 {
          // BlobAttachment：无 link 或存在 locator-only 附件时整体保留；
          // 否则按 raw.sha256 引用过滤。
          if !chunks_has_links[ci] || chunks_locator_only[ci] {
            buf.write_bytesview(bytes[m.tag_start:m.field_end])
          } else {
            match first_bytes_field(bytes, m.value_start, m.value_end, 1) {
              Some(range) =>
                if chunks_sha256[ci].contains(field_key(bytes, range)) {
                  buf.write_bytesview(bytes[m.tag_start:m.field_end])
                }
              None => ()
            }
          }
        } else if m.number == 8 || m.number == 9 || m.number == 10 || m.number == 11 {
          // header / preservation / dedupe_report / origin_metas：整段保留到每片。
          buf.write_bytesview(bytes[m.tag_start:m.field_end])
        } else if m.number == 3 {
          // OriginLink：按 record_id 过滤。
          if message_matches(
              bytes,
              m.value_start,
              m.value_end,
              1,
              1,
              chunks_ids[ci],
            ) {
            buf.write_bytesview(bytes[m.tag_start:m.field_end])
          }
        } else if m.number == 5 {
          // WeightSignal：按 target_record_id 过滤。
          if message_matches(
              bytes,
              m.value_start,
              m.value_end,
              1,
              1,
              chunks_ids[ci],
            ) {
            buf.write_bytesview(bytes[m.tag_start:m.field_end])
          }
        } else if m.number == 6 {
          // DanmakuRelation：按 source_id / target_id 过滤。
          if message_matches(
              bytes,
              m.value_start,
              m.value_end,
              1,
              2,
              chunks_ids[ci],
            ) {
            buf.write_bytesview(bytes[m.tag_start:m.field_end])
          }
        } else if m.number == 7 {
          // MergeGroup：按 merged_record_id / member_ids 过滤。
          if message_matches(
              bytes,
              m.value_start,
              m.value_end,
              1,
              2,
              chunks_ids[ci],
            ) {
            buf.write_bytesview(bytes[m.tag_start:m.field_end])
          }
        }
      }
    }
    out.push(buf.to_bytes())
  }
  Ok(out)
}
