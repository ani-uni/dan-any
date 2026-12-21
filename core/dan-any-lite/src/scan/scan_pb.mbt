// Single-pass zero-allocation Protobuf wire scanner and encoder helpers.

pub fn pb_read_varint(b : Bytes, pos : Int, end : Int) -> (UInt64, Int) {
  let mut i = pos
  let mut acc = 0UL
  let mut shift = 0
  while i < end {
    let byte = b[i].to_int().to_uint64()
    i += 1
    acc = acc | ((byte & 0x7FUL) << shift)
    if (byte & 0x80UL) == 0UL {
      break
    }
    shift += 7
    if shift >= 64 {
      break
    }
  }
  (acc, i)
}

pub fn pb_read_fixed32(b : Bytes, pos : Int, end : Int) -> (UInt, Int) {
  if pos + 4 > end {
    return (0U, end)
  }
  let v = b[pos].to_int().reinterpret_as_uint() |
    (b[pos + 1].to_int().reinterpret_as_uint() << 8) |
    (b[pos + 2].to_int().reinterpret_as_uint() << 16) |
    (b[pos + 3].to_int().reinterpret_as_uint() << 24)
  (v, pos + 4)
}

pub fn pb_read_fixed64(b : Bytes, pos : Int, end : Int) -> (UInt64, Int) {
  if pos + 8 > end {
    return (0UL, end)
  }
  let (lo, p1) = pb_read_fixed32(b, pos, end)
  let (hi, p2) = pb_read_fixed32(b, p1, end)
  (lo.to_uint64() | (hi.to_uint64() << 32), p2)
}

pub fn pb_skip_field(b : Bytes, wire_type : Int, pos : Int, end : Int) -> Int {
  match wire_type {
    0 => {
      let (_, ni) = pb_read_varint(b, pos, end)
      ni
    }
    1 => if pos + 8 <= end { pos + 8 } else { end }
    2 => {
      let (len, ni) = pb_read_varint(b, pos, end)
      let next = ni + len.to_int()
      if next <= end && next >= ni { next } else { end }
    }
    5 => if pos + 4 <= end { pos + 4 } else { end }
    _ => end
  }
}

pub fn pb_write_varint(buf : Buffer, val : UInt64) -> Unit {
  let mut v = val
  while v >= 0x80UL {
    buf.write_byte(((v & 0x7FUL) | 0x80UL).to_byte())
    v = v >> 7
  }
  buf.write_byte(v.to_byte())
}

pub fn pb_write_tag(buf : Buffer, field : Int, wire_type : Int) -> Unit {
  pb_write_varint(buf, ((field << 3) | wire_type).to_uint64())
}

pub fn pb_write_str(buf : Buffer, field : Int, s : String) -> Unit {
  if s.length() == 0 {
    return
  }
  let bytes = @utf8.encode(s)
  pb_write_tag(buf, field, 2)
  pb_write_varint(buf, bytes.length().to_uint64())
  buf.write_bytesview(bytes[:])
}

pub fn pb_write_bytes(buf : Buffer, field : Int, bytes : Bytes) -> Unit {
  if bytes.length() == 0 {
    return
  }
  pb_write_tag(buf, field, 2)
  pb_write_varint(buf, bytes.length().to_uint64())
  buf.write_bytesview(bytes[:])
}

pub fn pb_write_u64(buf : Buffer, field : Int, val : UInt64) -> Unit {
  pb_write_tag(buf, field, 0)
  pb_write_varint(buf, val)
}

pub fn pb_write_i32(buf : Buffer, field : Int, val : Int) -> Unit {
  pb_write_tag(buf, field, 0)
  pb_write_varint(buf, val.to_int64().reinterpret_as_uint64())
}
