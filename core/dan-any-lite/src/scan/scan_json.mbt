// Single-pass zero-DOM UTF-8 JSON scanner.

pub fn skip_ws(b : Bytes, pos : Int, n : Int) -> Int {
  let mut i = pos
  while i < n {
    let c = b[i]
    if c == b' ' || c == b'\n' || c == b'\r' || c == b'\t' {
      i += 1
    } else {
      break
    }
  }
  i
}

pub fn scan_str_end(b : Bytes, quote_pos : Int, n : Int) -> (Int, Bool) {
  let mut i = quote_pos + 1
  let mut has_esc = false
  while i < n {
    let c = b[i]
    if c == b'"' {
      return (i, has_esc)
    }
    if c == b'\\' {
      has_esc = true
      i += 2
    } else {
      i += 1
    }
  }
  (n, has_esc)
}

fn parse_u4(b : Bytes, pos : Int, end : Int) -> Int {
  if pos + 4 > end {
    return -1
  }
  let mut acc = 0
  for k in 0..<4 {
    let v = @model.hex_nibble(b[pos + k].to_int())
    if v < 0 {
      return -1
    }
    acc = (acc << 4) | v
  }
  acc
}

pub fn decode_json_str(b : Bytes, s : Int, e : Int, has_esc : Bool) -> String {
  if !has_esc {
    return @utf8.decode(b[s:e]) catch { _ => "" }
  }
  let buf = Buffer(capacity=e - s)
  let mut i = s
  while i < e {
    let c = b[i]
    if c == b'\\' && i + 1 < e {
      let nx = b[i + 1]
      if nx == b'"' {
        buf.write_byte(b'"')
        i += 2
      } else if nx == b'\\' {
        buf.write_byte(b'\\')
        i += 2
      } else if nx == b'/' {
        buf.write_byte(b'/')
        i += 2
      } else if nx == b'n' {
        buf.write_byte(b'\n')
        i += 2
      } else if nx == b'r' {
        buf.write_byte(b'\r')
        i += 2
      } else if nx == b't' {
        buf.write_byte(b'\t')
        i += 2
      } else if nx == b'b' {
        buf.write_byte(b'\x08')
        i += 2
      } else if nx == b'f' {
        buf.write_byte(b'\x0C')
        i += 2
      } else if nx == b'u' {
        let u1 = parse_u4(b, i + 2, e)
        if u1 >= 0 {
          i += 6
          if u1 >= 0xD800 && u1 <= 0xDBFF && i + 6 <= e && b[i] == b'\\' && b[i + 1] == b'u' {
            let u2 = parse_u4(b, i + 2, e)
            if u2 >= 0xDC00 && u2 <= 0xDFFF {
              let cp = 0x10000 + ((u1 - 0xD800) << 10) + (u2 - 0xDC00)
              @model.write_utf8_codepoint(buf, cp)
              i += 6
            } else {
              @model.write_utf8_codepoint(buf, 0xFFFD)
            }
          } else if u1 >= 0xD800 && u1 <= 0xDFFF {
            @model.write_utf8_codepoint(buf, 0xFFFD)
          } else {
            @model.write_utf8_codepoint(buf, u1)
          }
        } else {
          buf.write_byte(nx)
          i += 2
        }
      } else {
        buf.write_byte(nx)
        i += 2
      }
    } else {
      buf.write_byte(c)
      i += 1
    }
  }
  let out = buf.to_bytes()
  @model.decode_utf8_lossy(out, 0, out.length())
}

pub fn skip_json_val(b : Bytes, pos : Int, n : Int) -> Int {
  let i0 = skip_ws(b, pos, n)
  if i0 >= n {
    return n
  }
  let c = b[i0]
  if c == b'"' {
    let (eq, _) = scan_str_end(b, i0, n)
    return if eq < n { eq + 1 } else { n }
  }
  if c == b'{' || c == b'[' {
    let mut depth = 1
    let mut i = i0 + 1
    while i < n && depth > 0 {
      let ch = b[i]
      if ch == b'"' {
        let (eq, _) = scan_str_end(b, i, n)
        i = if eq < n { eq + 1 } else { n }
        continue
      }
      if ch == b'{' || ch == b'[' {
        depth += 1
      } else if ch == b'}' || ch == b']' {
        depth -= 1
      }
      i += 1
    }
    return i
  }
  let mut i = i0
  while i < n {
    let ch = b[i]
    if ch == b',' || ch == b'}' || ch == b']' || ch == b' ' || ch == b'\n' || ch == b'\r' || ch == b'\t' {
      break
    }
    i += 1
  }
  i
}

pub fn key_eq(b : Bytes, s : Int, e : Int, target : String) -> Bool {
  let tlen = target.length()
  if e - s != tlen {
    return false
  }
  for k in 0..<tlen {
    if b[s + k].to_int() != target[k].to_int() {
      return false
    }
  }
  true
}

pub fn read_json_str_or_num(b : Bytes, pos : Int, n : Int) -> (String, Int) {
  let i = skip_ws(b, pos, n)
  if i >= n {
    return ("", n)
  }
  if b[i] == b'"' {
    let (ve, esc) = scan_str_end(b, i, n)
    let s = decode_json_str(b, i + 1, ve, esc)
    return (s, if ve < n { ve + 1 } else { n })
  }
  if b[i] == b'n' && i + 4 <= n && b[i + 1] == b'u' && b[i + 2] == b'l' && b[i + 3] == b'l' {
    return ("", i + 4)
  }
  if b[i] == b'{' || b[i] == b'[' {
    return ("", skip_json_val(b, i, n))
  }
  let end = skip_json_val(b, i, n)
  (@model.decode_utf8_lossy(b, i, end), end)
}

pub fn read_json_i64(b : Bytes, pos : Int, n : Int) -> (Int64, Int) {
  let i0 = skip_ws(b, pos, n)
  if i0 >= n {
    return (0L, n)
  }
  let c = b[i0]
  if c == b'"' {
    let (ve, _) = scan_str_end(b, i0, n)
    let v = @model.parse_i64_bytes(b, i0 + 1, ve)
    return (v, if ve < n { ve + 1 } else { n })
  }
  if c == b'{' || c == b'[' {
    return (0L, skip_json_val(b, i0, n))
  }
  let end = skip_json_val(b, i0, n)
  (@model.parse_i64_bytes(b, i0, end), end)
}

pub fn read_json_f64(b : Bytes, pos : Int, n : Int) -> (Double, Int) {
  let i0 = skip_ws(b, pos, n)
  if i0 >= n {
    return (0.0, n)
  }
  let c = b[i0]
  if c == b'"' {
    let (ve, _) = scan_str_end(b, i0, n)
    let v = @model.parse_f64_bytes(b, i0 + 1, ve)
    return (v, if ve < n { ve + 1 } else { n })
  }
  if c == b'{' || c == b'[' {
    return (0.0, skip_json_val(b, i0, n))
  }
  let end = skip_json_val(b, i0, n)
  (@model.parse_f64_bytes(b, i0, end), end)
}

pub fn read_json_sec_ms(b : Bytes, pos : Int, n : Int) -> (UInt, Int) {
  let i0 = skip_ws(b, pos, n)
  if i0 >= n {
    return (0U, n)
  }
  let c = b[i0]
  if c == b'"' {
    let (ve, _) = scan_str_end(b, i0, n)
    let v = @model.parse_sec_bytes_to_ms(b, i0 + 1, ve)
    return (v, if ve < n { ve + 1 } else { n })
  }
  if c == b'{' || c == b'[' {
    return (0U, skip_json_val(b, i0, n))
  }
  let end = skip_json_val(b, i0, n)
  (@model.parse_sec_bytes_to_ms(b, i0, end), end)
}

/// Locate a top-level or nested key value inside a JSON object starting at `obj_start` (pointing at '{').
/// Returns the byte offset of the value (after ':'), or -1 if not found.
pub fn find_obj_field(b : Bytes, obj_start : Int, n : Int, target : String) -> Int {
  let mut i = skip_ws(b, obj_start, n)
  if i >= n || b[i] != b'{' {
    return -1
  }
  i += 1
  while i < n {
    i = skip_ws(b, i, n)
    if i >= n || b[i] == b'}' {
      return -1
    }
    if b[i] == b',' {
      i += 1
      continue
    }
    if b[i] != b'"' {
      return -1
    }
    let ks = i + 1
    let (ke, _) = scan_str_end(b, i, n)
    i = skip_ws(b, ke + 1, n)
    if i >= n || b[i] != b':' {
      return -1
    }
    i = skip_ws(b, i + 1, n)
    if key_eq(b, ks, ke, target) {
      return i
    }
    i = skip_json_val(b, i, n)
  }
  -1
}

/// Locate a JSON array by traversing nested object keys (empty path = root array).
/// Returns byte offset right after '[' or -1 if not found.
pub fn locate_array_path(b : Bytes, path : Array[String]) -> Int {
  let n = b.length()
  let mut pos = skip_ws(b, 0, n)
  // Skip UTF-8 BOM if present
  if pos + 3 <= n && b[pos] == b'\xEF' && b[pos + 1] == b'\xBB' && b[pos + 2] == b'\xBF' {
    pos = skip_ws(b, pos + 3, n)
  }
  for key in path {
    pos = find_obj_field(b, pos, n, key)
    if pos < 0 {
      return -1
    }
  }
  pos = skip_ws(b, pos, n)
  if pos < n && b[pos] == b'[' {
    pos + 1
  } else {
    -1
  }
}

/// Iterate over each element in a JSON array starting right after '['.
/// Calls `on_elem(elem_start)` and expects the callback to return the next offset after the element.
pub fn for_each_array_elem(
  b : Bytes,
  arr_body_start : Int,
  on_elem : (Int) -> Int,
) -> Unit {
  let n = b.length()
  let mut i = arr_body_start
  while i < n {
    i = skip_ws(b, i, n)
    if i >= n || b[i] == b']' {
      break
    }
    if b[i] == b',' {
      i += 1
      continue
    }
    let next = on_elem(i)
    if next <= i {
      let skipped = skip_json_val(b, i, n)
      if skipped <= i {
        break
      }
      i = skipped
    } else {
      i = next
    }
  }
}

/// Iterate over each key/value field in a JSON object starting at '{'.
/// Returns the byte offset right after the closing '}'.
pub fn for_each_obj_field(
  b : Bytes,
  obj_start : Int,
  on_field : (Int, Int, Int) -> Int,
) -> Int {
  let n = b.length()
  let mut i = skip_ws(b, obj_start, n)
  if i >= n || b[i] != b'{' {
    let skipped = skip_json_val(b, i, n)
    return if skipped > i { skipped } else if i < n { i + 1 } else { n }
  }
  i += 1
  while i < n {
    i = skip_ws(b, i, n)
    if i >= n {
      return n
    }
    if b[i] == b'}' {
      return i + 1
    }
    if b[i] == b',' {
      i += 1
      continue
    }
    if b[i] != b'"' {
      let skipped = skip_json_val(b, i, n)
      i = if skipped > i { skipped } else { i + 1 }
      continue
    }
    let ks = i + 1
    let (ke, _) = scan_str_end(b, i, n)
    i = skip_ws(b, ke + 1, n)
    if i < n && b[i] == b':' {
      i += 1
    }
    i = skip_ws(b, i, n)
    let next = on_field(ks, ke, i)
    if next <= i {
      let skipped = skip_json_val(b, i, n)
      i = if skipped > i { skipped } else { i + 1 }
    } else {
      i = next
    }
  }
  n
}
