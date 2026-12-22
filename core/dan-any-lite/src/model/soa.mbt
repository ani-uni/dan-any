// Columnar SoA Binary Wire Format (DLT2)
//
// All integer fields are little-endian, 4-byte aligned so JS can construct
// zero-copy Uint32Array / Int32Array views directly over the returned buffer.
//
// Header (28 bytes):
//   0..4   : magic "DLT2"
//   4..8   : count (u32)
//   8..12  : text_pool_bytes (u32)
//   12..16 : id_pool_bytes (u32)
//   16..20 : author_pool_bytes (u32)
//   20..24 : source_pool_bytes (u32)
//   24..28 : reserved (u32, 0)
//
// Columns (12 * count * 4 bytes):
//   0: pos_ms[N]             : u32
//   1: packed_color_mode[N]  : u32 (low 24b = RGB, high 8b = unified placement)
//   2: grad_end_rgb[N]       : i32 (-1 if none, else 24b RGB)
//   3: like_count[N]         : i32 (-1 if none, else >= 0)
//   4: font_size_opacity[N]  : u32 (low 16b = font_size, high 16b = opacity+1; 0=none)
//   5: send_time_lo[N]       : u32
//   6: send_time_hi[N]       : i32
//   7: flags[N]              : u32
//   8: text_end[N]           : u32 (cumulative byte offset into text_pool)
//   9: id_end[N]             : u32 (cumulative byte offset into id_pool)
//   10: author_end[N]        : u32 (cumulative byte offset into author_pool)
//   11: source_end[N]        : u32 (cumulative byte offset into source_pool)
//
// Pools:
//   text_pool[text_pool_bytes]
//   id_pool[id_pool_bytes]
//   author_pool[author_pool_bytes]
//   source_pool[source_pool_bytes]

///|
pub const SOA_HEADER_BYTES : Int32 = 28

///|
pub const SOA_COL_COUNT : Int32 = 12

///|
fn write_u32_le(buf : Buffer, v : UInt32) -> Unit {
  buf.write_byte((v & 0xFFU).to_byte())
  buf.write_byte(((v >> 8) & 0xFFU).to_byte())
  buf.write_byte(((v >> 16) & 0xFFU).to_byte())
  buf.write_byte(((v >> 24) & 0xFFU).to_byte())
}

///|
fn read_u32_le(b : Bytes, off : Int32) -> UInt32 {
  let v0 = b[off].to_int().reinterpret_as_uint()
  let v1 = b[off + 1].to_int().reinterpret_as_uint()
  let v2 = b[off + 2].to_int().reinterpret_as_uint()
  let v3 = b[off + 3].to_int().reinterpret_as_uint()
  v0 | (v1 << 8) | (v2 << 16) | (v3 << 24)
}

///|
pub fn encode_soa(records : Array[LiteRecord]) -> Bytes {
  let n = records.length()
  let text_pool = Buffer(capacity=n * 32)
  let id_pool = Buffer(capacity=n * 16)
  let author_pool = Buffer(capacity=n * 10)
  let source_pool = Buffer(capacity=n * 10)
  let text_ends : FixedArray[UInt32] = FixedArray::make(n, 0U)
  let id_ends : FixedArray[UInt32] = FixedArray::make(n, 0U)
  let author_ends : FixedArray[UInt32] = FixedArray::make(n, 0U)
  let source_ends : FixedArray[UInt32] = FixedArray::make(n, 0U)
  let mut t_off = 0U
  let mut id_off = 0U
  let mut a_off = 0U
  let mut s_off = 0U
  for i in 0..<n {
    let r = records[i]
    let tb = @utf8.encode(r.text)
    text_pool.write_bytesview(tb[:])
    t_off += tb.length().reinterpret_as_uint()
    text_ends[i] = t_off
    let ib = @utf8.encode(r.id)
    id_pool.write_bytesview(ib[:])
    id_off += ib.length().reinterpret_as_uint()
    id_ends[i] = id_off
    let ab = @utf8.encode(r.author)
    author_pool.write_bytesview(ab[:])
    a_off += ab.length().reinterpret_as_uint()
    author_ends[i] = a_off
    let sb = @utf8.encode(r.source_tag)
    source_pool.write_bytesview(sb[:])
    s_off += sb.length().reinterpret_as_uint()
    source_ends[i] = s_off
  }
  let t_bytes = text_pool.to_bytes()
  let id_bytes = id_pool.to_bytes()
  let a_bytes = author_pool.to_bytes()
  let s_bytes = source_pool.to_bytes()
  let total_hint = SOA_HEADER_BYTES +
    n * SOA_COL_COUNT * 4 +
    t_bytes.length() +
    id_bytes.length() +
    a_bytes.length() +
    s_bytes.length()
  let out = Buffer(capacity=total_hint)
  out.write_string_utf8("DLT2")
  write_u32_le(out, n.reinterpret_as_uint())
  write_u32_le(out, t_bytes.length().reinterpret_as_uint())
  write_u32_le(out, id_bytes.length().reinterpret_as_uint())
  write_u32_le(out, a_bytes.length().reinterpret_as_uint())
  write_u32_le(out, s_bytes.length().reinterpret_as_uint())
  write_u32_le(out, 0U)
  // Col 0: pos_ms
  for i in 0..<n {
    write_u32_le(out, records[i].position_ms)
  }
  // Col 1: packed_color_mode
  for i in 0..<n {
    let r = records[i]
    let packed = (r.color_rgb & 0xFFFFFFU) |
      ((r.placement & 0xFF).reinterpret_as_uint() << 24)
    write_u32_le(out, packed)
  }
  // Col 2: grad_end_rgb
  for i in 0..<n {
    write_u32_le(out, records[i].grad_end_rgb.reinterpret_as_uint())
  }
  // Col 3: like_count
  for i in 0..<n {
    write_u32_le(out, records[i].like_count.reinterpret_as_uint())
  }
  // Col 4: font_size_opacity
  for i in 0..<n {
    let r = records[i]
    let fs = if r.font_size < 0 {
      0
    } else if r.font_size > 65535 {
      65535
    } else {
      r.font_size
    }
    let op = if r.opacity < 0 { 0 } else { (r.opacity + 1) & 0xFFFF }
    let packed = fs.reinterpret_as_uint() | (op.reinterpret_as_uint() << 16)
    write_u32_le(out, packed)
  }
  // Col 5: send_time_lo
  for i in 0..<n {
    let st = records[i].send_time.reinterpret_as_uint64()
    write_u32_le(out, (st & 0xFFFFFFFFUL).to_uint())
  }
  // Col 6: send_time_hi
  for i in 0..<n {
    let st = records[i].send_time.reinterpret_as_uint64()
    write_u32_le(out, ((st >> 32) & 0xFFFFFFFFUL).to_uint())
  }
  // Col 7: flags
  for i in 0..<n {
    let r = records[i]
    let flags = if r.grad_end_rgb >= 0 {
      r.flags | FLAG_HAS_GRADIENT
    } else {
      r.flags & (0xFFFFFFFFU ^ FLAG_HAS_GRADIENT)
    }
    write_u32_le(out, flags)
  }
  // Col 8..11: string pool end offsets
  for i in 0..<n {
    write_u32_le(out, text_ends[i])
  }
  for i in 0..<n {
    write_u32_le(out, id_ends[i])
  }
  for i in 0..<n {
    write_u32_le(out, author_ends[i])
  }
  for i in 0..<n {
    write_u32_le(out, source_ends[i])
  }
  out.write_bytesview(t_bytes[:])
  out.write_bytesview(id_bytes[:])
  out.write_bytesview(a_bytes[:])
  out.write_bytesview(s_bytes[:])
  out.to_bytes()
}

///|
fn pools_fit(
  size : Int64,
  start : Int64,
  text : Int64,
  ids : Int64,
  authors : Int64,
  sources : Int64,
) -> Bool where {
  proof_require: 0L <= size &&
  size <= 2147483647L &&
  0L <= start &&
  start <= 2147483647L,
  proof_require: 0L <= text &&
  text <= 4294967295L &&
  0L <= ids &&
  ids <= 4294967295L,
  proof_require: 0L <= authors &&
  authors <= 4294967295L &&
  0L <= sources &&
  sources <= 4294967295L,
  proof_ensure: ok => ok == (text + ids + authors + sources <= size - start),
  proof_ensure: ok => {
    !ok ||
    (
      start + text <= size &&
      start + text + ids <= size &&
      start + text + ids + authors <= size &&
      start + text + ids + authors + sources <= size
    )
  },
} {
  let total = start + text + ids + authors + sources
  proof_assert start <= total && total <= 9223372036854775807L
  total <= size
}

///|
pub fn decode_soa(b : Bytes) -> Array[LiteRecord] {
  let out : Array[LiteRecord] = []
  if b.length() < SOA_HEADER_BYTES {
    return out
  }
  if b[0] != b'D' || b[1] != b'L' || b[2] != b'T' || b[3] != b'2' {
    return out
  }
  let n64 = read_u32_le(b, 4).to_int64()
  let t_len64 = read_u32_le(b, 8).to_int64()
  let id_len64 = read_u32_le(b, 12).to_int64()
  let a_len64 = read_u32_le(b, 16).to_int64()
  let s_len64 = read_u32_le(b, 20).to_int64()
  if n64 <= 0L || n64 > 20000000L {
    return out
  }
  let col_bytes64 = n64 * 4L
  let pools_off64 = SOA_HEADER_BYTES.to_int64() +
    col_bytes64 * SOA_COL_COUNT.to_int64()
  if !pools_fit(
      b.length().to_int64(),
      pools_off64,
      t_len64,
      id_len64,
      a_len64,
      s_len64,
    ) {
    return out
  }
  let n = n64.to_int()
  let t_len = t_len64.to_int()
  let id_len = id_len64.to_int()
  let a_len = a_len64.to_int()
  let col_bytes = col_bytes64.to_int()
  let pools_off = pools_off64.to_int()
  let c0 = SOA_HEADER_BYTES
  let c1 = c0 + col_bytes
  let c2 = c1 + col_bytes
  let c3 = c2 + col_bytes
  let c4 = c3 + col_bytes
  let c5 = c4 + col_bytes
  let c6 = c5 + col_bytes
  let c7 = c6 + col_bytes
  let c8 = c7 + col_bytes
  let c9 = c8 + col_bytes
  let c10 = c9 + col_bytes
  let c11 = c10 + col_bytes
  let t_base = pools_off
  let id_base = t_base + t_len
  let a_base = id_base + id_len
  let s_base = a_base + a_len
  let mut t_prev = 0
  let mut id_prev = 0
  let mut a_prev = 0
  let mut s_prev = 0
  for i in 0..<n {
    let off = i * 4
    let pos_ms = read_u32_le(b, c0 + off)
    let cm = read_u32_le(b, c1 + off)
    let color_rgb = cm & 0xFFFFFFU
    let placement = (cm >> 24).reinterpret_as_int()
    let grad_end_rgb = read_u32_le(b, c2 + off).reinterpret_as_int()
    let like_count = read_u32_le(b, c3 + off).reinterpret_as_int()
    let fso = read_u32_le(b, c4 + off)
    let font_size = (fso & 0xFFFFU).reinterpret_as_int()
    let op_raw = (fso >> 16).reinterpret_as_int()
    let opacity = if op_raw == 0 { -1 } else { op_raw - 1 }
    let st_lo = read_u32_le(b, c5 + off).to_uint64()
    let st_hi = read_u32_le(b, c6 + off).to_uint64()
    let send_time = (st_lo | (st_hi << 32)).reinterpret_as_int64()
    let raw_flags = read_u32_le(b, c7 + off)
    let flags = if grad_end_rgb >= 0 {
      raw_flags | FLAG_HAS_GRADIENT
    } else {
      raw_flags & (0xFFFFFFFFU ^ FLAG_HAS_GRADIENT)
    }
    let t_end64 = read_u32_le(b, c8 + off).to_int64()
    let id_end64 = read_u32_le(b, c9 + off).to_int64()
    let a_end64 = read_u32_le(b, c10 + off).to_int64()
    let s_end64 = read_u32_le(b, c11 + off).to_int64()
    if t_end64 < t_prev.to_int64() ||
      t_end64 > t_len64 ||
      id_end64 < id_prev.to_int64() ||
      id_end64 > id_len64 ||
      a_end64 < a_prev.to_int64() ||
      a_end64 > a_len64 ||
      s_end64 < s_prev.to_int64() ||
      s_end64 > s_len64 {
      return []
    }
    let t_end = t_end64.to_int()
    let id_end = id_end64.to_int()
    let a_end = a_end64.to_int()
    let s_end = s_end64.to_int()
    let text = decode_utf8_lossy(b, t_base + t_prev, t_base + t_end)
    let id = decode_utf8_lossy(b, id_base + id_prev, id_base + id_end)
    let author = decode_utf8_lossy(b, a_base + a_prev, a_base + a_end)
    let source_tag = decode_utf8_lossy(b, s_base + s_prev, s_base + s_end)
    t_prev = t_end
    id_prev = id_end
    a_prev = a_end
    s_prev = s_end
    out.push({
      id,
      position_ms: pos_ms,
      placement,
      color_rgb,
      grad_end_rgb,
      like_count,
      font_size,
      opacity,
      send_time,
      author,
      text,
      source_tag,
      flags,
    })
  }
  out
}
