// Single-pass zero-DOM XML scanner with unescaped '<' body tolerance.

pub fn xml_find_tag_close(b : Bytes, pos : Int, end : Int, tag : String) -> Int {
  // Finds `</tag>` starting from `pos`.
  let tlen = tag.length()
  let need = tlen + 3
  let mut i = pos
  while i + need <= end {
    if b[i] == b'<' && b[i + 1] == b'/' && b[i + 2 + tlen] == b'>' {
      let mut ok = true
      for k in 0..<tlen {
        if b[i + 2 + k].to_int() != tag[k].to_int() {
          ok = false
          break
        }
      }
      if ok {
        return i
      }
    }
    i += 1
  }
  -1
}

/// Extract text inside `<tag>...</tag>` within `[start, end)`. Returns `""` if not found.
pub fn xml_child_text(b : Bytes, start : Int, end : Int, tag : String) -> String {
  let tlen = tag.length()
  let mut i = start
  while i + tlen + 2 < end {
    if b[i] == b'<' {
      let mut ok = true
      for k in 0..<tlen {
        if b[i + 1 + k].to_int() != tag[k].to_int() {
          ok = false
          break
        }
      }
      if ok {
        let after = i + 1 + tlen
        if after < end && (b[after] == b'>' || b[after] == b' ' || b[after] == b'\t' || b[after] == b'/') {
          let mut gt = after
          while gt < end && b[gt] != b'>' {
            gt += 1
          }
          if gt >= end {
            return ""
          }
          if gt > after && b[gt - 1] == b'/' {
            return ""
          }
          let body_s = gt + 1
          let body_e = xml_find_tag_close(b, body_s, end, tag)
          if body_e >= body_s {
            return @model.unescape_xml_bytes(b, body_s, body_e)
          }
          return ""
        }
      }
    }
    i += 1
  }
  ""
}

/// Extract attribute `attr_name="..."` or `attr_name='...'` within `<tag ...>` range `[start, gt_pos)`.
/// Returns `(val_start, val_end)` or `(-1, -1)`.
pub fn xml_find_attr(b : Bytes, start : Int, gt_pos : Int, attr_name : String) -> (Int, Int) {
  let alen = attr_name.length()
  let mut i = start
  while i + alen + 2 < gt_pos {
    let prev_ws = i == start || b[i - 1] == b' ' || b[i - 1] == b'\t' || b[i - 1] == b'\n' || b[i - 1] == b'\r'
    if prev_ws {
      let mut ok = true
      for k in 0..<alen {
        if b[i + k].to_int() != attr_name[k].to_int() {
          ok = false
          break
        }
      }
      if ok {
        let mut j = i + alen
        while j < gt_pos && (b[j] == b' ' || b[j] == b'\t') {
          j += 1
        }
        if j < gt_pos && b[j] == b'=' {
          j += 1
          while j < gt_pos && (b[j] == b' ' || b[j] == b'\t') {
            j += 1
          }
          if j < gt_pos && (b[j] == b'"' || b[j] == b'\'') {
            let q = b[j]
            let vs = j + 1
            let mut ve = vs
            while ve < gt_pos && b[ve] != q {
              ve += 1
            }
            return (vs, ve)
          }
        }
      }
    }
    i += 1
  }
  (-1, -1)
}
