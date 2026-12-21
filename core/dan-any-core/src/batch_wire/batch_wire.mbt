// DanmakuBundle 字节级摘要与投影：只在 wire 层扫描/拷贝，不 Decode 成对象。
//
// DanmakuBundle 字段号（proto/dan_any/v3/bundle.proto）：
//   1 records, 2 origins, 3 origin_links, 4 attachments, 5 weight_signals,
//   6 relations, 7 merge_groups, 8 header, 9 preservation, 10 dedupe_report
// position_ms 路径：records(1) → DanmakuRecord.data(2) → Danmaku.time(1)
//                   → DanmakuTime.position_ms(1, varint)

///|
/// 摘要要额外扫描的段；默认只做顶层计数。
pub(all) struct SummaryInclude {
  position : Bool
  advanced : Bool
  authors : Bool
}

///|
pub fn SummaryInclude::default() -> Self {
  { position: false, advanced: false, authors: false, }
}

///|
/// 字节级摘要（不进入 proto；dispatch 映射成 abi.BatchSummary）。
pub(all) struct BatchStats {
  total_bytes : Int32
  records : Int32
  origins : Int32
  origin_links : Int32
  attachments : Int32
  weight_signals : Int32
  relations : Int32
  merge_groups : Int32
  has_header : Bool
  has_preservation : Bool
  has_dedupe_report : Bool
  min_position_ms : UInt32?
  max_position_ms : UInt32?
  records_without_position : Int32
  /// 以下三项仅当 include 请求时扫描，否则为 0。
  advanced_records : Int32
  records_with_author : Int32
  distinct_authors : Int32
}

///|
fn contains_field(fields : Array[UInt32], number : Int32) -> Bool {
  for f in fields {
    if f == number.reinterpret_as_uint() {
      return true
    }
  }
  false
}

///|
/// 读 [start,end) 内第一个 wire-type-2 字段的裸值区间；不存在返回 None。
fn first_bytes_field(
  source : Bytes,
  start : Int32,
  end : Int32,
  number : Int32,
) -> (Int32, Int32)? {
  match find_message_field(source, start, end, number) {
    Ok(v) => v
    Err(_) => None
  }
}

///|
/// 作者去重 key：domain 与 id 长度前缀拼接，避免 ("ab","c") 与 ("a","bc") 碰撞。
fn author_key(source : Bytes, id_start : Int32, id_end : Int32) -> Bytes {
  let buf : Buffer = Buffer()
  match first_bytes_field(source, id_start, id_end, 1) {
    Some((s, e)) => {
      @wire.write_varint(buf, (e - s).to_uint64())
      buf.write_bytesview(source[s:e])
    }
    None => @wire.write_varint(buf, 0UL)
  }
  match first_bytes_field(source, id_start, id_end, 2) {
    Some((s, e)) => {
      @wire.write_varint(buf, (e - s).to_uint64())
      buf.write_bytesview(source[s:e])
    }
    None => @wire.write_varint(buf, 0UL)
  }
  buf.to_bytes()
}

///| 单条 DanmakuRecord 的一次遍历：position / advanced / author。

///|
/// data(2) 内同时取 time(1)、content(5)、author(2)，避免重复扫描。
fn scan_record(
  source : Bytes,
  start : Int32,
  end : Int32,
  want_position : Bool,
  want_advanced : Bool,
  want_authors : Bool,
  authors : Map[Bytes, Bool],
) -> Result[(UInt32?, Bool, Bool), String] {
  let data = match find_message_field(source, start, end, 2) {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  let (data_start, data_end) = match data {
    Some(v) => v
    None => return Ok((None, false, false))
  }
  let mut position : UInt32? = None
  let mut advanced = false
  let mut has_author = false
  let mut i = data_start
  while i < data_end {
    let (field, next) = match @wire.next_field(source, i, data_end) {
      Ok(v) => v
      Err(e) => return Err(e)
    }
    if field.wire_type == 2 {
      if field.number == 1 && want_position {
        match position {
          Some(_) => ()
          None => {
            let mut j = field.value_start
            while j < field.value_end {
              let (f2, n2) = match
                @wire.next_field(source, j, field.value_end) {
                Ok(v) => v
                Err(e) => return Err(e)
              }
              if f2.number == 1 && f2.wire_type == 0 {
                let value = match @wire.read_varint(source, f2.value_start) {
                  Some((v, _)) => v
                  None => return Err("wire: position_ms varint 损坏")
                }
                if value > 0xFFFFFFFFUL {
                  return Err("wire: position_ms 超出 uint32")
                }
                position = Some(value.to_int().reinterpret_as_uint())
                break
              }
              j = n2
            }
          }
        }
      } else if field.number == 5 && want_advanced && !advanced {
        let mut j = field.value_start
        while j < field.value_end {
          let (f2, n2) = match @wire.next_field(source, j, field.value_end) {
            Ok(v) => v
            Err(e) => return Err(e)
          }
          if f2.number == 3 && f2.wire_type == 2 {
            advanced = true
            break
          }
          j = n2
        }
      } else if field.number == 2 && want_authors && !has_author {
        let mut author_id : (Int32, Int32)? = None
        let mut j = field.value_start
        while j < field.value_end {
          let (f2, n2) = match @wire.next_field(source, j, field.value_end) {
            Ok(v) => v
            Err(e) => return Err(e)
          }
          if f2.number == 1 && f2.wire_type == 2 {
            author_id = Some((f2.value_start, f2.value_end))
            break
          }
          j = n2
        }
        match author_id {
          Some((id_start, id_end)) => {
            has_author = true
            authors[author_key(source, id_start, id_end)] = true
          }
          None => ()
        }
      }
    }
    i = next
  }
  Ok((position, advanced, has_author))
}

///|
/// 在 [start, end) 顶层找第一个满足 number + wire type 2 的字段值区间。
fn find_message_field(
  source : Bytes,
  start : Int32,
  end : Int32,
  number : Int32,
) -> Result[(Int32, Int32)?, String] {
  let mut i = start
  while i < end {
    let (field, next) = match @wire.next_field(source, i, end) {
      Ok(v) => v
      Err(e) => return Err(e)
    }
    if field.number == number && field.wire_type == 2 {
      return Ok(Some((field.value_start, field.value_end)))
    }
    i = next
  }
  Ok(None)
}

///|
fn update_position_bounds(
  min_pos : UInt32?,
  max_pos : UInt32?,
  p : UInt32,
) -> (UInt32?, UInt32?) where {
  proof_require: position_bounds_valid(min_pos, max_pos),
  proof_ensure: next => position_bounds_updated(min_pos, max_pos, p, next),
} {
  let next_min = match min_pos {
    Some(m) => if p < m { Some(p) } else { Some(m) }
    None => Some(p)
  }
  let next_max = match max_pos {
    Some(m) => if p > m { Some(p) } else { Some(m) }
    None => Some(p)
  }
  (next_min, next_max)
}

///|
/// 单次 O(n) 扫描 DanmakuBundle 字节；includes 全 false 时只做顶层计数（不做 record 内扫描）。
pub fn summarize(
  bytes : Bytes,
  includes : SummaryInclude,
) -> Result[BatchStats, String] {
  let scan_records = includes.position || includes.advanced || includes.authors
  let authors : Map[Bytes, Bool] = Map([])
  let mut advanced_records = 0
  let mut records_with_author = 0
  let mut records = 0
  let mut origins = 0
  let mut origin_links = 0
  let mut attachments = 0
  let mut weight_signals = 0
  let mut relations = 0
  let mut merge_groups = 0
  let mut has_header = false
  let mut has_preservation = false
  let mut has_dedupe_report = false
  let mut min_position : UInt32? = None
  let mut max_position : UInt32? = None
  let mut records_without_position = 0
  let mut i = 0
  while i < bytes.length() {
    let (field, next) = match @wire.next_field(bytes, i, bytes.length()) {
      Ok(v) => v
      Err(e) => return Err(e)
    }
    match field.number {
      1 =>
        if field.wire_type == 2 {
          records += 1
          if scan_records {
            match
              scan_record(
                bytes,
                field.value_start,
                field.value_end,
                includes.position,
                includes.advanced,
                includes.authors,
                authors,
              ) {
              Ok((position, advanced, has_author)) => {
                if includes.position {
                  match position {
                    Some(p) => {
                      let (next_min, next_max) = update_position_bounds(
                        min_position,
                        max_position,
                        p,
                      )
                      min_position = next_min
                      max_position = next_max
                    }
                    None => records_without_position += 1
                  }
                }
                if advanced {
                  advanced_records += 1
                }
                if has_author {
                  records_with_author += 1
                }
              }
              Err(e) => return Err(e)
            }
          }
        }
      2 => if field.wire_type == 2 { origins += 1 }
      3 => if field.wire_type == 2 { origin_links += 1 }
      4 => if field.wire_type == 2 { attachments += 1 }
      5 => if field.wire_type == 2 { weight_signals += 1 }
      6 => if field.wire_type == 2 { relations += 1 }
      7 => if field.wire_type == 2 { merge_groups += 1 }
      8 => if field.wire_type == 2 { has_header = true }
      9 => if field.wire_type == 2 { has_preservation = true }
      10 => if field.wire_type == 2 { has_dedupe_report = true }
      _ => ()
    }
    i = next
  }
  Ok({
    total_bytes: bytes.length(),
    records,
    origins,
    origin_links,
    attachments,
    weight_signals,
    relations,
    merge_groups,
    has_header,
    has_preservation,
    has_dedupe_report,
    min_position_ms: min_position,
    max_position_ms: max_position,
    records_without_position,
    advanced_records,
    records_with_author,
    distinct_authors: authors.length(),
  })
}

///|
/// 拷贝一个字段：payload=Some 时写 tag + 新长度 + payload；None 时原样拷贝。
fn copy_field(
  out : Buffer,
  source : Bytes,
  field : @wire.WireField,
  payload : Bytes?,
) -> Unit {
  match payload {
    Some(p) => {
      out.write_bytesview(source[field.tag_start:field.tag_end])
      @wire.write_varint(out, p.length().to_uint64())
      out.write_bytesview(p[:])
    }
    None => out.write_bytesview(source[field.tag_start:field.field_end])
  }
}

///|
/// 只保留 [start,end) 顶层列出的字段号，值字节原样拷贝。
fn project_message(
  source : Bytes,
  start : Int32,
  end : Int32,
  fields : Array[UInt32],
) -> Result[Bytes, String] {
  let out : Buffer = Buffer()
  let mut i = start
  while i < end {
    let (field, next) = match @wire.next_field(source, i, end) {
      Ok(v) => v
      Err(e) => return Err(e)
    }
    if contains_field(fields, field.number) {
      copy_field(out, source, field, None)
    }
    i = next
  }
  Ok(out.to_bytes())
}

///|
/// 字段投影：mask 为空表示该层全部保留（含未知字段）。
pub fn project(
  bytes : Bytes,
  top_level_fields : Array[UInt32],
  record_fields : Array[UInt32],
  origin_fields : Array[UInt32],
  link_fields : Array[UInt32],
) -> Result[Bytes, String] {
  let out : Buffer = Buffer()
  let keep_all = top_level_fields.length() == 0
  let mut i = 0
  while i < bytes.length() {
    let (field, next) = match @wire.next_field(bytes, i, bytes.length()) {
      Ok(v) => v
      Err(e) => return Err(e)
    }
    if keep_all || contains_field(top_level_fields, field.number) {
      if field.wire_type == 2 && field.number == 1 && record_fields.length() > 0 {
        let projected = match
          project_message(
            bytes,
            field.value_start,
            field.value_end,
            record_fields,
          ) {
          Ok(v) => v
          Err(e) => return Err(e)
        }
        copy_field(out, bytes, field, Some(projected))
      } else if field.wire_type == 2 &&
        field.number == 2 &&
        origin_fields.length() > 0 {
        let projected = match
          project_message(
            bytes,
            field.value_start,
            field.value_end,
            origin_fields,
          ) {
          Ok(v) => v
          Err(e) => return Err(e)
        }
        copy_field(out, bytes, field, Some(projected))
      } else if field.wire_type == 2 &&
        field.number == 3 &&
        link_fields.length() > 0 {
        // OriginLink: 1=record_id, 2=origins。只保留 record_id 时把 byte locator 丢掉。
        let projected = match
          project_message(
            bytes,
            field.value_start,
            field.value_end,
            link_fields,
          ) {
          Ok(v) => v
          Err(e) => return Err(e)
        }
        copy_field(out, bytes, field, Some(projected))
      } else {
        copy_field(out, bytes, field, None)
      }
    }
    i = next
  }
  Ok(out.to_bytes())
}
