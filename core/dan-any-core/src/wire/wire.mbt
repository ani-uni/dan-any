// 通用 protobuf wire 扫描：只读 tag/长度/边界，不 Decode 成对象。
// 供 batch_wire（摘要/投影）与 stream 的通用 repeated 切分共用。

///| 一个 wire 字段的原始位置。tag/value 偏移都指向输入字节，

///|
/// 调用方可以按 tag_start..field_end 原样拷贝，避免重新编码。
pub(all) struct WireField {
  number : Int32
  wire_type : Int32
  tag_start : Int32
  tag_end : Int32
  value_start : Int32
  value_end : Int32
  field_end : Int32
}

///|
fn scan_varint_end_step(
  bytes : Bytes,
  offset : Int32,
  limit : Int32,
  i : Int32,
  remaining : Int32,
) -> Int32? where {
  proof_require: 0 <= offset &&
    offset <= i &&
    i <= limit &&
    limit <= bytes.length() &&
    0 <= remaining &&
    remaining <= 10 &&
    i - offset == 10 - remaining &&
    (i == offset || bytes[offset].to_int() >= 128),
  proof_ensure: res => varint_end_valid(bytes, offset, limit, res),
  proof_decrease: remaining,
} {
  if i >= limit || remaining <= 0 {
    None
  } else {
    let b = bytes[i].to_int()
    if remaining == 1 {
      if b <= 1 {
        Some(i + 1)
      } else {
        None
      }
    } else if b < 128 {
      Some(i + 1)
    } else {
      scan_varint_end_step(bytes, offset, limit, i + 1, remaining - 1)
    }
  }
}

///|
fn scan_varint_end(
  bytes : Bytes,
  offset : Int32,
  limit : Int32,
) -> Int32? where {
  proof_require: 0 <= offset && offset <= limit && limit <= bytes.length(),
  proof_ensure: res => varint_end_valid(bytes, offset, limit, res),
} {
  scan_varint_end_step(bytes, offset, limit, offset, 10)
}

///|
fn advance_fixed(
  tag_end : Int32,
  limit : Int32,
  width : Int32,
) -> Int32? where {
  proof_require: 0 <= tag_end && tag_end <= limit && width > 0,
  proof_ensure: res => fixed_end_valid(tag_end, limit, width, res),
} {
  if limit - tag_end < width {
    None
  } else {
    Some(tag_end + width)
  }
}

///|
fn advance_length_delimited(
  start : Int32,
  limit : Int32,
  len : Int32,
) -> Int32? where {
  proof_require: 0 <= start && start <= limit,
  proof_ensure: res => len_delimited_end_valid(start, limit, len, res),
} {
  if len < 0 {
    None
  } else if len > limit - start {
    None
  } else {
    Some(start + len)
  }
}

///|
fn make_wire_field(
  number : Int32,
  wire_type : Int32,
  tag_start : Int32,
  tag_end : Int32,
  value_start : Int32,
  value_end : Int32,
) -> WireField where {
  proof_require: 0 <= tag_start &&
    tag_start < tag_end &&
    tag_end <= value_start &&
    value_start <= value_end &&
    (wire_type == 0 || wire_type == 1 || wire_type == 2 || wire_type == 5),
  proof_ensure: f => wire_field_bounds_ok(f),
} {
  {
    number,
    wire_type,
    tag_start,
    tag_end,
    value_start,
    value_end,
    field_end: value_end,
  }
}

///|
fn read_varint_bounded(
  bytes : Bytes,
  at : Int32,
  limit : Int32,
) -> (UInt64, Int32)? {
  if at < 0 || limit > bytes.length() || at >= limit {
    return None
  }
  let mut value = 0UL
  let mut shift = 0
  let mut i = at
  while i < limit && shift < 70 {
    let b = bytes[i]
    if shift == 63 && b > 0x01 {
      return None
    }
    value = value | ((b & 0x7F).to_uint().to_uint64() << shift)
    i += 1
    if b < 0x80 {
      return Some((value, i))
    }
    shift += 7
  }
  None
}

///|
/// 读取 varint，返回 (值, 结束位置)；失败返回 None。
pub fn read_varint(bytes : Bytes, at : Int32) -> (UInt64, Int32)? {
  read_varint_bounded(bytes, at, bytes.length())
}

///|
/// 写 varint（wire 长度/值）。交给调用方的 Buffer，不自建缓冲。
pub fn write_varint(buf : Buffer, v0 : UInt64) -> Unit {
  let mut v = v0
  while v >= 0x80UL {
    buf.write_byte(((v & 0x7FUL).to_int() | 0x80).to_byte())
    v = v >> 7
  }
  buf.write_byte(v.to_int().to_byte())
}

///|
/// 写一帧：varint 长度 + 已编码消息字节。Whole 导入与 FRAMES 流式共用。
pub fn encode_length_delimited_frame(buf : Buffer, msg_bytes : Bytes) -> Unit {
  write_varint(buf, msg_bytes.length().to_uint64())
  buf.write_bytesview(msg_bytes[:])
}

///| 解析 `at` 处的下一个字段，返回字段位置与下一个字段起点。

///| `limit` 是当前消息的结束位置（嵌套消息用父字段的 value_end，避免越界到下层）。

///|
/// 只接受 wire type 0/1/2/5；3/4（group）视为损坏。
pub fn next_field(
  bytes : Bytes,
  at : Int32,
  limit : Int32,
) -> Result[(WireField, Int32), String] {
  if at < 0 || at >= limit {
    return Err("wire: 读取位置越界")
  }
  if limit > bytes.length() {
    return Err("wire: 消息边界越界")
  }
  let tag_start = at
  let (tag, tag_end) = match read_varint_bounded(bytes, at, limit) {
    Some(v) => v
    None => return Err("wire: tag varint 损坏")
  }
  let raw_number = tag >> 3
  if raw_number == 0UL {
    return Err("wire: 非法字段号 0")
  }
  if raw_number > 0x1FFFFFFFUL {
    return Err("wire: 非法字段号")
  }
  let number = raw_number.to_int()
  let wire_type = (tag & 0x7UL).to_int()
  let (value_start, value_end) = match wire_type {
    0 =>
      match scan_varint_end(bytes, tag_end, limit) {
        Some(end) => (tag_end, end)
        None => return Err("wire: varint 字段损坏")
      }
    1 =>
      match advance_fixed(tag_end, limit, 8) {
        Some(end) => (tag_end, end)
        None => return Err("wire: fixed64 越界")
      }
    2 =>
      match read_varint_bounded(bytes, tag_end, limit) {
        Some((len, start)) => {
          if len > 0x7FFFFFFFUL {
            return Err("wire: length-delimited 越界")
          }
          match advance_length_delimited(start, limit, len.to_int()) {
            Some(end) => (start, end)
            None => return Err("wire: length-delimited 越界")
          }
        }
        None => return Err("wire: 长度 varint 损坏")
      }
    5 =>
      match advance_fixed(tag_end, limit, 4) {
        Some(end) => (tag_end, end)
        None => return Err("wire: fixed32 越界")
      }
    _ => return Err("wire: 不支持的 wire type \{wire_type}")
  }
  let field = make_wire_field(
    number,
    wire_type,
    tag_start,
    tag_end,
    value_start,
    value_end,
  )
  Ok((field, value_end))
}
