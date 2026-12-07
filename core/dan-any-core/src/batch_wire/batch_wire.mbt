// ImportBatch 字节级摘要与投影：只在 wire 层扫描/拷贝，不 Decode 成对象。
//
// ImportBatch 字段号（proto/dan_any/v3/bundle.proto）：
//   1 records, 2 origins, 3 origin_links, 4 attachments, 5 preservation,
//   6 weight_signals, 7 relations, 8 merge_groups, 9 dedupe_report
// position_ms 路径：records(1) → DanmakuRecord.data(2) → Danmaku.time(1)
//                   → DanmakuTime.position_ms(1, varint)

///| 字节级摘要（不进入 proto；dispatch 映射成 abi.BatchSummary）。
pub(all) struct BatchStats {
  total_bytes : Int
  records : Int
  origins : Int
  origin_links : Int
  attachments : Int
  weight_signals : Int
  relations : Int
  merge_groups : Int
  has_preservation : Bool
  has_dedupe_report : Bool
  min_position_ms : UInt?
  max_position_ms : UInt?
  records_without_position : Int
}

fn contains_field(fields : Array[UInt], number : Int) -> Bool {
  for f in fields {
    if f == number.reinterpret_as_uint() {
      return true
    }
  }
  false
}

///| 在 [start, end) 顶层找第一个满足 number + wire type 2 的字段值区间。
fn find_message_field(
  source : Bytes,
  start : Int,
  end : Int,
  number : Int,
) -> Result[(Int, Int)?, String] {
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

///| 从一个 DanmakuRecord（原始字节的 [start,end) 区间）取 data.time.position_ms。
fn position_of_record(
  source : Bytes,
  start : Int,
  end : Int,
) -> Result[UInt?, String] {
  let data = match find_message_field(source, start, end, 2) {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  let (data_start, data_end) = match data {
    Some(v) => v
    None => return Ok(None)
  }
  let time = match find_message_field(source, data_start, data_end, 1) {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  let (time_start, time_end) = match time {
    Some(v) => v
    None => return Ok(None)
  }
  let mut i = time_start
  while i < time_end {
    let (field, next) = match @wire.next_field(source, i, time_end) {
      Ok(v) => v
      Err(e) => return Err(e)
    }
    if field.number == 1 && field.wire_type == 0 {
      let value = match @wire.read_varint(source, field.value_start) {
        Some((v, _)) => v
        None => return Err("wire: position_ms varint 损坏")
      }
      if value > 0xFFFFFFFFUL {
        return Err("wire: position_ms 超出 uint32")
      }
      return Ok(Some(value.to_int().reinterpret_as_uint()))
    }
    i = next
  }
  Ok(None)
}

///| 单次 O(n) 扫描 ImportBatch 字节。
pub fn summarize(bytes : Bytes) -> Result[BatchStats, String] {
  let mut records = 0
  let mut origins = 0
  let mut origin_links = 0
  let mut attachments = 0
  let mut weight_signals = 0
  let mut relations = 0
  let mut merge_groups = 0
  let mut has_preservation = false
  let mut has_dedupe_report = false
  let mut min_position : UInt? = None
  let mut max_position : UInt? = None
  let mut records_without_position = 0
  let mut i = 0
  while i < bytes.length() {
    let (field, next) = match @wire.next_field(bytes, i, bytes.length()) {
      Ok(v) => v
      Err(e) => return Err(e)
    }
    match field.number {
      1 => {
        if field.wire_type == 2 {
          records += 1
          match position_of_record(bytes, field.value_start, field.value_end) {
            Ok(Some(p)) => {
              match min_position {
                Some(m) => {
                  if p < m {
                    min_position = Some(p)
                  }
                }
                None => min_position = Some(p)
              }
              match max_position {
                Some(m) => {
                  if p > m {
                    max_position = Some(p)
                  }
                }
                None => max_position = Some(p)
              }
            }
            Ok(None) => records_without_position += 1
            Err(e) => return Err(e)
          }
        }
      }
      2 => {
        if field.wire_type == 2 {
          origins += 1
        }
      }
      3 => {
        if field.wire_type == 2 {
          origin_links += 1
        }
      }
      4 => {
        if field.wire_type == 2 {
          attachments += 1
        }
      }
      5 => {
        if field.wire_type == 2 {
          has_preservation = true
        }
      }
      6 => {
        if field.wire_type == 2 {
          weight_signals += 1
        }
      }
      7 => {
        if field.wire_type == 2 {
          relations += 1
        }
      }
      8 => {
        if field.wire_type == 2 {
          merge_groups += 1
        }
      }
      9 => {
        if field.wire_type == 2 {
          has_dedupe_report = true
        }
      }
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
    has_preservation,
    has_dedupe_report,
    min_position_ms: min_position,
    max_position_ms: max_position,
    records_without_position,
  })
}

///| 拷贝一个字段：payload=Some 时写 tag + 新长度 + payload；None 时原样拷贝。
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

///| 只保留 [start,end) 顶层列出的字段号，值字节原样拷贝。
fn project_message(
  source : Bytes,
  start : Int,
  end : Int,
  fields : Array[UInt],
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

///| 字段投影：mask 为空表示该层全部保留（含未知字段）。
pub fn project(
  bytes : Bytes,
  top_level_fields : Array[UInt],
  record_fields : Array[UInt],
  origin_fields : Array[UInt],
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
        let projected = match project_message(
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
        let projected = match project_message(
          bytes,
          field.value_start,
          field.value_end,
          origin_fields,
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
