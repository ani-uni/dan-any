// 文本编码归一：识别已知二进制魔数，剥离 BOM / 将 UTF-16 转成 UTF-8。

///|
fn is_binary_magic(bytes : Bytes) -> Bool {
  let n = bytes.length()
  if n == 0 {
    return true
  }
  // GZIP
  if n >= 2 && bytes[0] == 0x1f && bytes[1] == 0x8b {
    return true
  }
  // ZLIB: CMF=0x78，且 (CMF<<8|FLG) % 31 == 0
  if n >= 2 &&
    bytes[0] == 0x78 &&
    (0x7800 | bytes[1].to_int()) % 31 == 0 {
    return true
  }
  // ZSTD
  if n >= 4 &&
    bytes[0] == 0x28 &&
    bytes[1] == 0xb5 &&
    bytes[2] == 0x2f &&
    bytes[3] == 0xfd {
    return true
  }
  // SQLite
  if n >= 16 &&
    bytes[0] == b'S' &&
    bytes[1] == b'Q' &&
    bytes[2] == b'L' &&
    bytes[3] == b'i' &&
    bytes[4] == b't' &&
    bytes[5] == b'e' &&
    bytes[6] == b' ' &&
    bytes[7] == b'f' &&
    bytes[8] == b'o' &&
    bytes[9] == b'r' &&
    bytes[10] == b'm' &&
    bytes[11] == b'a' &&
    bytes[12] == b't' &&
    bytes[13] == b' ' &&
    bytes[14] == b'3' &&
    bytes[15] == 0 {
    return true
  }
  false
}

///|
fn read_u16(bytes : Bytes, i : Int, little_endian : Bool) -> Int {
  let a = bytes[i].to_int()
  let b = bytes[i + 1].to_int()
  if little_endian {
    a | (b << 8)
  } else {
    (a << 8) | b
  }
}

///|
fn push_utf8(out : Array[Byte], cp : Int) -> Unit {
  if cp <= 0x7F {
    out.push(cp.to_byte())
  } else if cp <= 0x7FF {
    out.push((0xC0 | (cp >> 6)).to_byte())
    out.push((0x80 | (cp & 0x3F)).to_byte())
  } else if cp <= 0xFFFF {
    out.push((0xE0 | (cp >> 12)).to_byte())
    out.push((0x80 | ((cp >> 6) & 0x3F)).to_byte())
    out.push((0x80 | (cp & 0x3F)).to_byte())
  } else {
    out.push((0xF0 | (cp >> 18)).to_byte())
    out.push((0x80 | ((cp >> 12) & 0x3F)).to_byte())
    out.push((0x80 | ((cp >> 6) & 0x3F)).to_byte())
    out.push((0x80 | (cp & 0x3F)).to_byte())
  }
}

///|
fn decode_utf16(bytes : Bytes, start : Int, little_endian : Bool) -> Bytes {
  let out : Array[Byte] = []
  let n = bytes.length()
  let mut i = start
  while i + 1 < n {
    let u1 = read_u16(bytes, i, little_endian)
    i += 2
    let cp = if u1 >= 0xD800 && u1 <= 0xDBFF {
      if i + 1 < n {
        let u2 = read_u16(bytes, i, little_endian)
        if u2 >= 0xDC00 && u2 <= 0xDFFF {
          i += 2
          0x10000 + ((u1 - 0xD800) << 10) + (u2 - 0xDC00)
        } else {
          0xFFFD
        }
      } else {
        0xFFFD
      }
    } else if u1 >= 0xDC00 && u1 <= 0xDFFF {
      0xFFFD
    } else {
      u1
    }
    push_utf8(out, cp)
  }
  Bytes::from_iter(out.iter())
}

///|
/// 是否为二进制载体（不应做文本编码归一）。
pub fn is_binary_carrier(carrier : String) -> Bool {
  carrier == "pb" ||
  carrier == "binpb" ||
  carrier == "sqlite" ||
  carrier == "bundle"
}

///|
/// 是否为内置二进制适配器 ID（供 ABI 自动注册未填 carrier 时兜底）。
pub fn is_binary_adapter_id(adapter_id : String) -> Bool {
  adapter_id == "dan_any.adapter.bili-pb" ||
  adapter_id == "dan_any.adapter.bili-pb-bstar" ||
  adapter_id == "dan_any.adapter.bili-pb-command" ||
  adapter_id == "dan_any.adapter.iqiyi-pb" ||
  adapter_id == "dan_any.adapter.tencent-pb" ||
  adapter_id == "dan_any.adapter.xigua-pb" ||
  adapter_id == "dan_any.adapter.danuni-v2-pb" ||
  adapter_id == "dan_any.adapter.danuni-v3-bundle" ||
  adapter_id == "dan_any.adapter.animeko-sqlite"
}

///|
/// 是否为二进制适配器（按 carrier 或内置 ID 判定）。
pub fn is_binary_adapter(info : @adapter_api.AdapterInfo) -> Bool {
  is_binary_carrier(info.carrier) || is_binary_adapter_id(info.id)
}

///|
fn looks_like_utf16(bytes : Bytes, little_endian : Bool) -> Bool {
  let n = bytes.length()
  if n < 4 || n % 2 != 0 {
    return false
  }
  let limit = if n < 512 { n } else { 512 }
  let pairs = limit / 2
  let mut ascii_text = 0
  let mut low_nul = 0
  let mut i = 0
  while i < limit {
    let u = read_u16(bytes, i, little_endian)
    if u == 0 || u == 0xFFFE || u == 0xFFFF {
      return false
    }
    if u < 0x20 && u != 0x09 && u != 0x0A && u != 0x0D {
      return false
    }
    if u >= 0xD800 && u <= 0xDBFF {
      if i + 2 < limit {
        let u2 = read_u16(bytes, i + 2, little_endian)
        if u2 < 0xDC00 || u2 > 0xDFFF {
          return false
        }
        i += 4
        continue
      } else if limit == n {
        return false
      }
    } else if u >= 0xDC00 && u <= 0xDFFF {
      return false
    }
    if u == 0x09 || u == 0x0A || u == 0x0D || (u >= 0x20 && u <= 0x7E) {
      ascii_text += 1
    } else if (u & 0xFF) == 0 {
      low_nul += 1
    }
    i += 2
  }
  ascii_text >= 4 && ascii_text * 4 >= pairs && ascii_text > low_nul * 2
}

///|
/// 归一化输入文本编码：二进制/空输入原样返回 "binary"；BOM 与 BOM-less UTF-16
/// 转成 UTF-8，否则返回原字节与 "utf-8"。
pub fn normalize_text_encoding(bytes : Bytes) -> (Bytes, String) {
  let n = bytes.length()
  if is_binary_magic(bytes) {
    return (bytes, "binary")
  }
  if n >= 3 && bytes[0] == 0xEF && bytes[1] == 0xBB && bytes[2] == 0xBF {
    return (Bytes::from_iter(bytes[3:].to_array().iter()), "utf-8-bom")
  }
  if n >= 2 && bytes[0] == 0xFF && bytes[1] == 0xFE {
    return (decode_utf16(bytes, 2, true), "utf-16le-bom")
  }
  if n >= 2 && bytes[0] == 0xFE && bytes[1] == 0xFF {
    return (decode_utf16(bytes, 2, false), "utf-16be-bom")
  }
  if looks_like_utf16(bytes, true) {
    return (decode_utf16(bytes, 0, true), "utf-16le")
  }
  if looks_like_utf16(bytes, false) {
    return (decode_utf16(bytes, 0, false), "utf-16be")
  }
  (bytes, "utf-8")
}
