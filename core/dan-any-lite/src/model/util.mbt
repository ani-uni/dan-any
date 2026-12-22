// Low-overhead ASCII/UTF-8 parsing, color conversion, and escaping utilities.

///|
pub fn hex_nibble(c : Int32) -> Int32 {
  if c >= 48 && c <= 57 {
    c - 48
  } else if c >= 65 && c <= 70 {
    c - 55
  } else if c >= 97 && c <= 102 {
    c - 87
  } else {
    -1
  }
}

///|
pub fn parse_hex_rgb_bytes(b : Bytes, start : Int32, end : Int32) -> Int32 {
  let mut s = start
  let mut e = end
  while s < e && (b[s] == b' ' || b[s] == b'\t') {
    s += 1
  }
  while e > s && (b[e - 1] == b' ' || b[e - 1] == b'\t') {
    e -= 1
  }
  if s < e && b[s] == b'#' {
    s += 1
  } else if s + 1 < e && b[s] == b'0' && (b[s + 1] == b'x' || b[s + 1] == b'X') {
    s += 2
  }
  let len = e - s
  if len == 6 {
    let mut acc = 0
    for k in 0..<6 {
      let v = hex_nibble(b[s + k].to_int())
      if v < 0 {
        return -1
      }
      acc = (acc << 4) | v
    }
    acc
  } else if len == 8 {
    // AARRGGBB -> RRGGBB
    let mut acc = 0
    for k in 2..<8 {
      let v = hex_nibble(b[s + k].to_int())
      if v < 0 {
        return -1
      }
      acc = (acc << 4) | v
    }
    acc
  } else if len == 3 {
    let r = hex_nibble(b[s].to_int())
    let g = hex_nibble(b[s + 1].to_int())
    let bl = hex_nibble(b[s + 2].to_int())
    if r < 0 || g < 0 || bl < 0 {
      return -1
    }
    ((r * 17) << 16) | ((g * 17) << 8) | (bl * 17)
  } else {
    -1
  }
}

///|
pub fn parse_hex_rgb_str(s : String) -> Int32 {
  if s.length() == 0 {
    return -1
  }
  let b = @utf8.encode(s)
  parse_hex_rgb_bytes(b, 0, b.length())
}

///|
pub fn parse_color_str(s : String) -> UInt32 {
  let trimmed = s.trim()
  let len = trimmed.length()
  if len == 0 {
    return COLOR_WHITE
  }
  let b = @utf8.encode(trimmed.to_owned())
  let bn = b.length()
  // #RRGGBB / 0xRRGGBB
  if b[0] == b'#' || (bn >= 2 && b[0] == b'0' && (b[1] == b'x' || b[1] == b'X')) {
    let h = parse_hex_rgb_bytes(b, 0, bn)
    return if h >= 0 { h.reinterpret_as_uint() } else { COLOR_WHITE }
  }
  // rgb(r,g,b) or rgba(r,g,b,a)
  if bn >= 4 &&
    (b[0] == b'r' || b[0] == b'R') &&
    (b[1] == b'g' || b[1] == b'G') &&
    (b[2] == b'b' || b[2] == b'B') {
    let mut i = 3
    while i < bn && b[i] != b'(' {
      i += 1
    }
    if i < bn {
      i += 1
      let comps : FixedArray[Int32] = FixedArray::make(3, 255)
      let mut ci = 0
      while i < bn && ci < 3 {
        while i < bn && (b[i] < b'0' || b[i] > b'9') {
          i += 1
        }
        let mut val = 0
        while i < bn && b[i] >= b'0' && b[i] <= b'9' {
          val = val * 10 + (b[i].to_int() - 48)
          i += 1
        }
        comps[ci] = if val > 255 { 255 } else { val }
        ci += 1
      }
      if ci == 3 {
        return ((comps[0] << 16) | (comps[1] << 8) | comps[2]).reinterpret_as_uint()
      }
    }
    return COLOR_WHITE
  }
  // Check if contains hex alpha a-f/A-F
  let mut has_hex_alpha = false
  let mut all_digit = true
  for i in 0..<bn {
    let c = b[i].to_int()
    if (c >= 65 && c <= 70) || (c >= 97 && c <= 102) {
      has_hex_alpha = true
      all_digit = false
    } else if c < 48 || c > 57 {
      all_digit = false
    }
  }
  if has_hex_alpha {
    let h = parse_hex_rgb_bytes(b, 0, bn)
    return if h >= 0 { h.reinterpret_as_uint() } else { COLOR_WHITE }
  }
  if all_digit {
    // 6-digit string with leading 0 (e.g. "00ff00" already handled, "001234" could be hex or decimal; decimal if > 0xFFFFFF clamp)
    let v = parse_i64_bytes(b, 0, bn)
    if v >= 0L {
      return v.to_int().reinterpret_as_uint() & 0xFFFFFFU
    }
  }
  COLOR_WHITE
}

///|
pub fn parse_i64_bytes(b : Bytes, start : Int32, end : Int32) -> Int64 {
  let mut i = start
  while i < end && (b[i] == b' ' || b[i] == b'\t') {
    i += 1
  }
  if i >= end {
    return 0L
  }
  let mut neg = false
  if b[i] == b'-' {
    neg = true
    i += 1
  } else if b[i] == b'+' {
    i += 1
  }
  let mut acc = 0L
  while i < end {
    let c = b[i].to_int()
    if c >= 48 && c <= 57 {
      acc = acc * 10L + (c - 48).to_int64()
      i += 1
    } else {
      break
    }
  }
  if neg {
    -acc
  } else {
    acc
  }
}

///|
pub fn parse_i64_str(s : String) -> Int64 {
  let len = s.length()
  if len == 0 {
    return 0L
  }
  let mut i = 0
  while i < len && (s[i].to_int() == 32 || s[i].to_int() == 9) {
    i += 1
  }
  if i >= len {
    return 0L
  }
  let mut neg = false
  if s[i].to_int() == 45 {
    neg = true
    i += 1
  } else if s[i].to_int() == 43 {
    i += 1
  }
  let mut acc = 0L
  while i < len {
    let c = s[i].to_int()
    if c >= 48 && c <= 57 {
      acc = acc * 10L + (c - 48).to_int64()
      i += 1
    } else {
      break
    }
  }
  if neg {
    -acc
  } else {
    acc
  }
}

///|
pub fn parse_sec_bytes_to_ms(b : Bytes, start : Int32, end : Int32) -> UInt32 {
  let mut i = start
  while i < end && (b[i] == b' ' || b[i] == b'\t') {
    i += 1
  }
  if i >= end || b[i] == b'-' {
    return 0U
  }
  let mut whole = 0L
  while i < end && b[i] != b'.' {
    let c = b[i].to_int()
    if c >= 48 && c <= 57 {
      whole = whole * 10L + (c - 48).to_int64()
      if whole > 4294967L {
        return 0U
      }
    } else {
      break
    }
    i += 1
  }
  let mut frac = 0L
  if i < end && b[i] == b'.' {
    i += 1
    let mut mult = 100L
    while i < end {
      let c = b[i].to_int()
      if c >= 48 && c <= 57 {
        if mult > 0L {
          frac += (c - 48).to_int64() * mult
          mult = mult / 10L
        } else if mult == 0L {
          // round 4th decimal digit
          if c >= 53 {
            frac += 1L
          }
          mult = -1L
        }
        i += 1
      } else {
        break
      }
    }
  }
  let total = whole * 1000L + frac
  if total > 4294967295L {
    0U
  } else {
    total.to_uint()
  }
}

///|
pub fn parse_sec_str_to_ms(s : String) -> UInt32 {
  if s.length() == 0 {
    return 0U
  }
  let b = @utf8.encode(s)
  parse_sec_bytes_to_ms(b, 0, b.length())
}

///|
pub fn parse_f64_bytes(b : Bytes, start : Int32, end : Int32) -> Double {
  let mut i = start
  while i < end && (b[i] == b' ' || b[i] == b'\t') {
    i += 1
  }
  if i >= end {
    return 0.0
  }
  let mut neg = false
  if b[i] == b'-' {
    neg = true
    i += 1
  } else if b[i] == b'+' {
    i += 1
  }
  let mut acc = 0.0
  while i < end && b[i] >= b'0' && b[i] <= b'9' {
    acc = acc * 10.0 + (b[i].to_int() - 48).to_double()
    i += 1
  }
  if i < end && b[i] == b'.' {
    i += 1
    let mut scale = 0.1
    while i < end && b[i] >= b'0' && b[i] <= b'9' {
      acc += (b[i].to_int() - 48).to_double() * scale
      scale *= 0.1
      i += 1
    }
  }
  if neg {
    -acc
  } else {
    acc
  }
}

///|
pub fn parse_hms_to_ms(s : String) -> UInt32 {
  // Parses H:MM:SS.cc or MM:SS.sss
  let b = @utf8.encode(s)
  let n = b.length()
  let mut colons = 0
  for i in 0..<n {
    if b[i] == b':' {
      colons += 1
    }
  }
  if colons == 0 {
    return parse_sec_bytes_to_ms(b, 0, n)
  }
  let mut i = 0
  let mut parts0 = 0L
  let mut parts1 = 0L
  let mut sec_ms = 0U
  let mut idx = 0
  let mut fs = 0
  while i <= n {
    if i == n || b[i] == b':' {
      if idx == colons {
        sec_ms = parse_sec_bytes_to_ms(b, fs, i)
      } else if idx == 0 {
        parts0 = parse_i64_bytes(b, fs, i)
      } else if idx == 1 {
        parts1 = parse_i64_bytes(b, fs, i)
      }
      idx += 1
      fs = i + 1
    }
    i += 1
  }
  let base_secs = if colons == 2 {
    parts0 * 3600L + parts1 * 60L
  } else {
    parts0 * 60L
  }
  (base_secs * 1000L + sec_ms.to_int64()).to_int().reinterpret_as_uint()
}

///|
pub fn format_hex6(rgb : UInt32) -> String {
  let digits = "0123456789abcdef"
  let sb = StringBuilder()
  for shift in [20, 16, 12, 8, 4, 0] {
    let idx = ((rgb >> shift) & 0xFU).reinterpret_as_int()
    sb.write_char(digits[idx].to_int().unsafe_to_char())
  }
  sb.to_string()
}

///|
pub fn write_xml_escaped(buf : Buffer, s : String) -> Unit {
  let bytes = @utf8.encode(s)
  let n = bytes.length()
  let mut start = 0
  for i in 0..<n {
    let c = bytes[i]
    if c == b'&' || c == b'<' || c == b'>' {
      if i > start {
        buf.write_bytesview(bytes[start:i])
      }
      if c == b'&' {
        buf.write_string_utf8("&amp;")
      } else if c == b'<' {
        buf.write_string_utf8("&lt;")
      } else {
        buf.write_string_utf8("&gt;")
      }
      start = i + 1
    }
  }
  if start < n {
    buf.write_bytesview(bytes[start:n])
  }
}

///|
pub fn write_xml_attr_escaped(buf : Buffer, s : String) -> Unit {
  let bytes = @utf8.encode(s)
  let n = bytes.length()
  let mut start = 0
  for i in 0..<n {
    let c = bytes[i]
    if c == b'&' || c == b'<' || c == b'>' || c == b'"' {
      if i > start {
        buf.write_bytesview(bytes[start:i])
      }
      if c == b'&' {
        buf.write_string_utf8("&amp;")
      } else if c == b'<' {
        buf.write_string_utf8("&lt;")
      } else if c == b'>' {
        buf.write_string_utf8("&gt;")
      } else {
        buf.write_string_utf8("&quot;")
      }
      start = i + 1
    }
  }
  if start < n {
    buf.write_bytesview(bytes[start:n])
  }
}

///|
pub fn write_json_escaped(buf : Buffer, s : String) -> Unit {
  buf.write_byte(b'"')
  let bytes = @utf8.encode(s)
  let n = bytes.length()
  let mut start = 0
  for i in 0..<n {
    let c = bytes[i]
    if c == b'"' || c == b'\\' || c.to_int() < 32 {
      if i > start {
        buf.write_bytesview(bytes[start:i])
      }
      if c == b'"' {
        buf.write_string_utf8("\\\"")
      } else if c == b'\\' {
        buf.write_string_utf8("\\\\")
      } else if c == b'\n' {
        buf.write_string_utf8("\\n")
      } else if c == b'\r' {
        buf.write_string_utf8("\\r")
      } else if c == b'\t' {
        buf.write_string_utf8("\\t")
      } else {
        let v = c.to_int()
        let digits = "0123456789abcdef"
        buf.write_string_utf8("\\u00")
        buf.write_byte(digits[(v >> 4) & 0xF].to_byte())
        buf.write_byte(digits[v & 0xF].to_byte())
      }
      start = i + 1
    }
  }
  if start < n {
    buf.write_bytesview(bytes[start:n])
  }
  buf.write_byte(b'"')
}

///|
pub fn write_utf8_codepoint(buf : Buffer, cp : Int32) -> Unit {
  if cp < 0 || cp > 0x10FFFF {
    return
  }
  if cp < 0x80 {
    buf.write_byte(cp.to_byte())
  } else if cp < 0x800 {
    buf.write_byte((0xC0 | (cp >> 6)).to_byte())
    buf.write_byte((0x80 | (cp & 0x3F)).to_byte())
  } else if cp < 0x10000 {
    buf.write_byte((0xE0 | (cp >> 12)).to_byte())
    buf.write_byte((0x80 | ((cp >> 6) & 0x3F)).to_byte())
    buf.write_byte((0x80 | (cp & 0x3F)).to_byte())
  } else {
    buf.write_byte((0xF0 | (cp >> 18)).to_byte())
    buf.write_byte((0x80 | ((cp >> 12) & 0x3F)).to_byte())
    buf.write_byte((0x80 | ((cp >> 6) & 0x3F)).to_byte())
    buf.write_byte((0x80 | (cp & 0x3F)).to_byte())
  }
}

///|
pub fn unescape_xml_bytes(b : Bytes, s : Int32, e : Int32) -> String {
  let mut has_amp = false
  for k in s..<e {
    if b[k] == b'&' {
      has_amp = true
      break
    }
  }
  if !has_amp {
    return @utf8.decode(b[s:e]) catch { _ => "" }
  }
  let buf = Buffer(capacity=e - s)
  let mut i = s
  while i < e {
    if b[i] == b'&' {
      let mut semi = i + 1
      let limit = if i + 12 < e { i + 12 } else { e }
      while semi < limit && b[semi] != b';' && b[semi] != b'&' {
        semi += 1
      }
      if semi < limit && b[semi] == b';' {
        let elen = semi - (i + 1)
        if elen == 3 && b[i + 1] == b'a' && b[i + 2] == b'm' && b[i + 3] == b'p' {
          buf.write_byte(b'&')
          i = semi + 1
          continue
        } else if elen == 2 && b[i + 1] == b'l' && b[i + 2] == b't' {
          buf.write_byte(b'<')
          i = semi + 1
          continue
        } else if elen == 2 && b[i + 1] == b'g' && b[i + 2] == b't' {
          buf.write_byte(b'>')
          i = semi + 1
          continue
        } else if elen == 4 &&
          b[i + 1] == b'q' &&
          b[i + 2] == b'u' &&
          b[i + 3] == b'o' &&
          b[i + 4] == b't' {
          buf.write_byte(b'"')
          i = semi + 1
          continue
        } else if elen == 4 &&
          b[i + 1] == b'a' &&
          b[i + 2] == b'p' &&
          b[i + 3] == b'o' &&
          b[i + 4] == b's' {
          buf.write_byte(b'\'')
          i = semi + 1
          continue
        } else if elen >= 2 && b[i + 1] == b'#' {
          let mut cp = 0
          let mut ok = true
          if b[i + 2] == b'x' || b[i + 2] == b'X' {
            if elen < 3 {
              ok = false
            } else {
              for k in (i + 3)..<semi {
                let v = hex_nibble(b[k].to_int())
                if v < 0 {
                  ok = false
                  break
                }
                cp = (cp << 4) | v
              }
            }
          } else {
            for k in (i + 2)..<semi {
              let c = b[k].to_int()
              if c < 48 || c > 57 {
                ok = false
                break
              }
              cp = cp * 10 + (c - 48)
            }
          }
          if ok && cp > 0 && cp <= 0x10FFFF {
            write_utf8_codepoint(buf, cp)
            i = semi + 1
            continue
          }
        }
      }
    }
    buf.write_byte(b[i])
    i += 1
  }
  @utf8.decode(buf.to_bytes()[:]) catch {
    _ => ""
  }
}

///|
pub fn decode_utf8_lossy(b : Bytes, s : Int32, e : Int32) -> String {
  if s < 0 || e <= s || e > b.length() {
    return ""
  }
  @utf8.decode(b[s:e]) catch {
    _ => @utf8.decode_lossy(b[s:e])
  }
}

///|
pub fn bytes_contains_ascii(b : Bytes, needle : String) -> Bool {
  let n = needle.length()
  let blen = b.length()
  if n == 0 || blen < n {
    return false
  }
  let first = needle[0].to_byte()
  let limit = blen - n + 1
  for i in 0..<limit {
    if b[i] == first {
      let mut ok = true
      for j in 1..<n {
        if b[i + j] != needle[j].to_byte() {
          ok = false
          break
        }
      }
      if ok {
        return true
      }
    }
  }
  false
}

///|
pub fn write_u64_ascii(buf : Buffer, val : UInt64) -> Unit {
  if val < 10UL {
    buf.write_byte((48UL + val).to_byte())
    return
  }
  let tmp : FixedArray[Byte] = FixedArray::make(20, b'0')
  let mut v = val
  let mut k = 0
  while v > 0UL {
    tmp[k] = (48UL + v % 10UL).to_byte()
    v = v / 10UL
    k += 1
  }
  while k > 0 {
    k -= 1
    buf.write_byte(tmp[k])
  }
}

///|
pub fn write_pos_sec_3(buf : Buffer, position_ms : UInt32) -> Unit {
  let sec = position_ms / 1000U
  let ms = position_ms % 1000U
  write_u64_ascii(buf, sec.to_uint64())
  buf.write_byte(b'.')
  buf.write_byte((48U + ms / 100U).to_byte())
  buf.write_byte((48U + ms / 10U % 10U).to_byte())
  buf.write_byte((48U + ms % 10U).to_byte())
}

///|
pub fn write_pos_sec_2(buf : Buffer, position_ms : UInt32) -> Unit {
  let centis = (position_ms + 5U) / 10U
  let sec = centis / 100U
  let rem = centis % 100U
  write_u64_ascii(buf, sec.to_uint64())
  buf.write_byte(b'.')
  buf.write_byte((48U + rem / 10U).to_byte())
  buf.write_byte((48U + rem % 10U).to_byte())
}
