// Lightweight parsers for special carriers: generic/ass, generic/delimited, animeko/sqlite.

///|
fn ass_parse_bgr_color(s : String) -> (UInt32, Int32) {
  let t = s.trim().to_owned()
  let b = @utf8.encode(t)
  let n = b.length()
  let mut st = 0
  if st + 1 < n && b[st] == b'&' && (b[st + 1] == b'H' || b[st + 1] == b'h') {
    st += 2
  }
  let mut ed = n
  while ed > st && b[ed - 1] == b'&' {
    ed -= 1
  }
  let len = ed - st
  if len == 6 || len == 8 {
    let mut alpha = -1
    let mut rgb_s = st
    if len == 8 {
      let a1 = @model.hex_nibble(b[st].to_int())
      let a2 = @model.hex_nibble(b[st + 1].to_int())
      if a1 >= 0 && a2 >= 0 {
        let a = (a1 << 4) | a2
        alpha = 100 - (a * 100 + 127) / 255
      }
      rgb_s = st + 2
    }
    let b1 = @model.hex_nibble(b[rgb_s].to_int())
    let b2 = @model.hex_nibble(b[rgb_s + 1].to_int())
    let g1 = @model.hex_nibble(b[rgb_s + 2].to_int())
    let g2 = @model.hex_nibble(b[rgb_s + 3].to_int())
    let r1 = @model.hex_nibble(b[rgb_s + 4].to_int())
    let r2 = @model.hex_nibble(b[rgb_s + 5].to_int())
    if b1 >= 0 && b2 >= 0 && g1 >= 0 && g2 >= 0 && r1 >= 0 && r2 >= 0 {
      let bl = (b1 << 4) | b2
      let gr = (g1 << 4) | g2
      let rd = (r1 << 4) | r2
      return (((rd << 16) | (gr << 8) | bl).reinterpret_as_uint(), alpha)
    }
  }
  (@model.COLOR_WHITE, -1)
}

///|
fn ass_parse_alpha_hex(s : String) -> Int32 {
  let t = s.trim().to_owned()
  let b = @utf8.encode(t)
  let n = b.length()
  let mut st = 0
  if st + 1 < n && b[st] == b'&' && (b[st + 1] == b'H' || b[st + 1] == b'h') {
    st += 2
  }
  let mut ed = n
  while ed > st && b[ed - 1] == b'&' {
    ed -= 1
  }
  if ed - st >= 2 {
    let a1 = @model.hex_nibble(b[st].to_int())
    let a2 = @model.hex_nibble(b[st + 1].to_int())
    if a1 >= 0 && a2 >= 0 {
      let a = (a1 << 4) | a2
      return 100 - (a * 100 + 127) / 255
    }
  }
  -1
}

///|
fn ass_unescape_text(s : String, wrap_style : Int32) -> String {
  let sb = StringBuilder()
  let chars : Array[Char] = []
  for ch in s {
    chars.push(ch)
  }
  let n = chars.length()
  let mut i = 0
  while i < n {
    let ch = chars[i]
    if ch == '\u{200B}' {
      i += 1
      continue
    }
    if ch == '\\' && i + 1 < n {
      let nx = chars[i + 1]
      if nx == 'N' {
        sb.write_char('\n')
        i += 2
        continue
      } else if nx == 'n' {
        sb.write_char(if wrap_style == 2 { '\n' } else { ' ' })
        i += 2
        continue
      } else if nx == 'h' {
        sb.write_char(' ')
        i += 2
        continue
      } else if nx == '{' || nx == '}' || nx == '\\' {
        sb.write_char(nx)
        i += 2
        continue
      }
    }
    sb.write_char(ch)
    i += 1
  }
  sb.to_string()
}

///|
pub fn parse_generic_ass_bytes(raw : Bytes) -> Array[@model.LiteRecord] {
  let out : Array[@model.LiteRecord] = []
  let text_all = @model.decode_utf8_lossy(raw, 0, raw.length())
  let mut play_res_y = 1080.0
  let mut wrap_style = 2
  let mut section = ""
  let mut ev_start_idx = 1
  let mut ev_style_idx = 3
  let mut ev_name_idx = 4
  let mut ev_text_idx = 9
  let mut ev_field_count = 10

  // Style defaults keyed by style name: (font_size, color_rgb, opacity, alignment)
  let styles : Map[String, (Int32, UInt32, Int32, Int32)] = Map([])
  let mut st_name_idx = 0
  let mut st_fs_idx = 2
  let mut st_color_idx = 3
  let mut st_align_idx = 18

  let lines : Array[String] = []
  let mut ls = 0
  let b = @utf8.encode(text_all)
  let bn = b.length()
  for i in 0..<=bn {
    if i == bn || b[i] == b'\n' {
      let mut le = i
      if le > ls && b[le - 1] == b'\r' {
        le -= 1
      }
      lines.push(@model.decode_utf8_lossy(b, ls, le))
      ls = i + 1
    }
  }

  for line in lines {
    let trimmed = line.trim().to_owned()
    if trimmed.length() == 0 || trimmed.has_prefix(";") {
      continue
    }
    if trimmed.has_prefix("[") && trimmed.has_suffix("]") {
      section = trimmed.to_lower()
      continue
    }
    if section == "[script info]" {
      let low = trimmed.to_lower()
      if low.has_prefix("playresy:") {
        let v = @model.parse_i64_str(trimmed[9:].to_owned())
        if v > 0L {
          play_res_y = v.to_double()
        }
      } else if low.has_prefix("wrapstyle:") {
        wrap_style = @model.parse_i64_str(trimmed[10:].to_owned()).to_int()
      }
    } else if section == "[v4+ styles]" || section == "[v4 styles]" {
      let low = trimmed.to_lower()
      if low.has_prefix("format:") {
        let cols = trimmed[7:].to_owned().split(",").collect()
        for ci, c in cols {
          let cn = c.trim().to_lower()
          if cn == "name" {
            st_name_idx = ci
          } else if cn == "fontsize" {
            st_fs_idx = ci
          } else if cn == "primarycolour" {
            st_color_idx = ci
          } else if cn == "alignment" {
            st_align_idx = ci
          }
        }
      } else if low.has_prefix("style:") {
        let cols = trimmed[6:].to_owned().split(",").collect()
        if st_name_idx < cols.length() {
          let sname = cols[st_name_idx].trim().to_owned()
          let fs = if st_fs_idx < cols.length() {
            let v = @model.parse_i64_str(cols[st_fs_idx].trim().to_owned()).to_int()
            if v > 0 {
              v
            } else {
              @model.DEFAULT_FONT_SIZE
            }
          } else {
            @model.DEFAULT_FONT_SIZE
          }
          let (col, op) = if st_color_idx < cols.length() {
            ass_parse_bgr_color(cols[st_color_idx].trim().to_owned())
          } else {
            (@model.COLOR_WHITE, -1)
          }
          let align = if st_align_idx < cols.length() {
            @model.parse_i64_str(cols[st_align_idx].trim().to_owned()).to_int()
          } else {
            2
          }
          styles[sname] = (fs, col, op, align)
        }
      }
    } else if section == "[events]" {
      let low = trimmed.to_lower()
      if low.has_prefix("format:") {
        let cols = trimmed[7:].to_owned().split(",").collect()
        ev_field_count = cols.length()
        for ci, c in cols {
          let cn = c.trim().to_lower()
          if cn == "start" {
            ev_start_idx = ci
          } else if cn == "style" {
            ev_style_idx = ci
          } else if cn == "name" {
            ev_name_idx = ci
          } else if cn == "text" {
            ev_text_idx = ci
          }
        }
      } else if low.has_prefix("dialogue:") || low.has_prefix("comment:") {
        let prefix_len = if low.has_prefix("dialogue:") { 9 } else { 8 }
        let rest = trimmed[prefix_len:].to_owned()
        let rb = @utf8.encode(rest)
        let rn = rb.length()
        let fields : Array[String] = []
        let mut fstart = 0
        for i in 0..<rn {
          if rb[i] == b',' && fields.length() + 1 < ev_field_count {
            fields.push(
              @model.decode_utf8_lossy(rb, fstart, i).trim().to_owned(),
            )
            fstart = i + 1
          }
        }
        fields.push(@model.decode_utf8_lossy(rb, fstart, rn))
        if ev_text_idx >= fields.length() || ev_start_idx >= fields.length() {
          continue
        }
        let pos_ms = @model.parse_hms_to_ms(fields[ev_start_idx])
        let style_name = if ev_style_idx < fields.length() {
          fields[ev_style_idx]
        } else {
          "Default"
        }
        let author = if ev_name_idx < fields.length() {
          fields[ev_name_idx]
        } else {
          ""
        }
        let (st_fs, st_col, st_op, st_align) = match styles.get(style_name) {
          Some(v) => v
          None => (@model.DEFAULT_FONT_SIZE, @model.COLOR_WHITE, -1, 0)
        }
        let mut font_size = st_fs
        let mut color_rgb = st_col
        let mut opacity = st_op
        let mut has_move = false
        let mut move_x1 = 0.0
        let mut move_x2 = 0.0
        let mut has_pos = false
        let mut pos_y = 0.0
        let mut align_override = 0
        let mut is_drawing = false

        // Parse override blocks `{...}` and collect plain body
        let raw_text = fields[ev_text_idx]
        let tb = @utf8.encode(raw_text)
        let tn = tb.length()
        let body_buf = Buffer(capacity=tn)
        let mut ti = 0
        while ti < tn {
          if tb[ti] == b'{' && (ti == 0 || tb[ti - 1] != b'\\') {
            let mut close = ti + 1
            while close < tn && tb[close] != b'}' {
              close += 1
            }
            if close < tn {
              let block = @model.decode_utf8_lossy(tb, ti + 1, close)
              let bb = @utf8.encode(block)
              let blen = bb.length()
              let mut bi = 0
              while bi < blen {
                if bb[bi] == b'\\' {
                  bi += 1
                  let ts = bi
                  // Handle \move(...) / \pos(...) / \t(...)
                  while bi < blen && bb[bi] != b'\\' && bb[bi] != b'(' {
                    bi += 1
                  }
                  if bi < blen && bb[bi] == b'(' {
                    let tname = @model.decode_utf8_lossy(bb, ts, bi)
                    let mut depth = 1
                    let as_ = bi + 1
                    bi += 1
                    while bi < blen && depth > 0 {
                      if bb[bi] == b'(' {
                        depth += 1
                      } else if bb[bi] == b')' {
                        depth -= 1
                      }
                      bi += 1
                    }
                    let ae = bi - 1
                    let args = @model.decode_utf8_lossy(bb, as_, ae)
                    if tname == "move" {
                      let parts = args.split(",").collect()
                      if parts.length() >= 4 {
                        let p0 = @utf8.encode(parts[0].trim().to_owned())
                        let p2 = @utf8.encode(parts[2].trim().to_owned())
                        move_x1 = @model.parse_f64_bytes(p0, 0, p0.length())
                        move_x2 = @model.parse_f64_bytes(p2, 0, p2.length())
                        has_move = true
                      }
                    } else if tname == "pos" {
                      let parts = args.split(",").collect()
                      if parts.length() >= 2 {
                        let p1 = @utf8.encode(parts[1].trim().to_owned())
                        pos_y = @model.parse_f64_bytes(p1, 0, p1.length())
                        has_pos = true
                      }
                    }
                  } else {
                    let tag = @model.decode_utf8_lossy(bb, ts, bi)
                    if tag.has_prefix("an") && tag.length() > 2 {
                      align_override = @model.parse_i64_str(tag[2:].to_owned()).to_int()
                    } else if tag.has_prefix("fs") && tag.length() > 2 {
                      let fs = @model.parse_i64_str(tag[2:].to_owned()).to_int()
                      if fs > 0 {
                        font_size = fs
                      }
                    } else if tag.has_prefix("1c") {
                      let (c, _) = ass_parse_bgr_color(tag[2:].to_owned())
                      color_rgb = c
                    } else if tag.has_prefix("c") && !tag.has_prefix("clip") {
                      let (c, _) = ass_parse_bgr_color(tag[1:].to_owned())
                      color_rgb = c
                    } else if tag.has_prefix("1a") {
                      let op = ass_parse_alpha_hex(tag[2:].to_owned())
                      if op >= 0 {
                        opacity = op
                      }
                    } else if tag.has_prefix("alpha") {
                      let op = ass_parse_alpha_hex(tag[5:].to_owned())
                      if op >= 0 {
                        opacity = op
                      }
                    } else if tag.has_prefix("p") && tag.length() >= 2 {
                      let pv = @model.parse_i64_str(tag[1:].to_owned()).to_int()
                      if pv > 0 {
                        is_drawing = true
                      }
                    }
                  }
                } else {
                  bi += 1
                }
              }
              ti = close + 1
              continue
            }
          }
          body_buf.write_byte(tb[ti])
          ti += 1
        }
        if is_drawing {
          continue
        }
        let body_raw = body_buf.to_bytes()
        let text = ass_unescape_text(
          @model.decode_utf8_lossy(body_raw, 0, body_raw.length()),
          wrap_style,
        )
        if text.trim().length() == 0 {
          continue
        }
        let eff_align = if align_override > 0 {
          align_override
        } else {
          st_align
        }
        let placement = if has_move {
          if move_x1 < move_x2 {
            @model.PLACEMENT_SCROLL_LTR
          } else {
            @model.PLACEMENT_SCROLL_RTL
          }
        } else if has_pos {
          if eff_align >= 1 && eff_align <= 3 {
            @model.PLACEMENT_BOTTOM
          } else if eff_align == 8 || eff_align == 9 {
            @model.PLACEMENT_TOP
          } else if pos_y > play_res_y / 2.0 {
            @model.PLACEMENT_BOTTOM
          } else {
            @model.PLACEMENT_TOP
          }
        } else {
          let su = style_name.to_upper()
          if su.contains("BTM") || su.contains("BOTTOM") {
            @model.PLACEMENT_BOTTOM
          } else if su.contains("L2R") {
            @model.PLACEMENT_SCROLL_LTR
          } else if su.contains("TOP") {
            @model.PLACEMENT_TOP
          } else if eff_align >= 1 && eff_align <= 3 {
            @model.PLACEMENT_BOTTOM
          } else {
            @model.PLACEMENT_SCROLL_RTL
          }
        }
        out.push(
          @model.LiteRecord::new(
            position_ms=pos_ms,
            placement~,
            color_rgb~,
            font_size~,
            opacity~,
            author~,
            text~,
          ),
        )
      }
    }
  }
  out
}

///|
fn split_delimited_line(
  b : Bytes,
  s : Int32,
  e : Int32,
) -> (Int32, Int32, Int32, Int32)? {
  // Try Tab, '|', then ',' (handling clock decimal comma HH:MM:SS,mmm,text)
  for sep in [b'\t', b'|'] {
    for i in s..<e {
      if b[i] == sep {
        return Some((s, i, i + 1, e))
      }
    }
  }
  let mut first_comma = -1
  for i in s..<e {
    if b[i] == b',' {
      first_comma = i
      break
    }
  }
  if first_comma < 0 {
    return None
  }
  // Check if time part has ':' and digits after first comma followed by another comma
  let mut has_colon = false
  for i in s..<first_comma {
    if b[i] == b':' {
      has_colon = true
      break
    }
  }
  if has_colon {
    let mut second_comma = -1
    let mut all_digits = true
    for i in (first_comma + 1)..<e {
      if b[i] == b',' {
        second_comma = i
        break
      }
      if b[i] < b'0' || b[i] > b'9' {
        all_digits = false
        break
      }
    }
    if all_digits &&
      second_comma > first_comma + 1 &&
      second_comma - first_comma - 1 <= 6 {
      return Some((s, second_comma, second_comma + 1, e))
    }
  }
  Some((s, first_comma, first_comma + 1, e))
}

///|
pub fn is_valid_delimited_time(s : String) -> Bool {
  let b = @utf8.encode(s)
  let n = b.length()
  if n == 0 || b[0] < b'0' || b[0] > b'9' {
    return false
  }
  let mut colons = 0
  let mut dots = 0
  for i in 0..<n {
    let c = b[i]
    if c >= b'0' && c <= b'9' {
      continue
    } else if c == b':' {
      if dots > 0 || colons >= 2 {
        return false
      }
      colons += 1
    } else if c == b'.' || c == b',' {
      if dots > 0 {
        return false
      }
      dots += 1
    } else {
      return false
    }
  }
  b[n - 1] >= b'0' && b[n - 1] <= b'9'
}

///|
pub fn looks_like_delimited(b : Bytes) -> Bool {
  let n = b.length()
  let mut start = 0
  if n >= 3 && b[0] == b'\xEF' && b[1] == b'\xBB' && b[2] == b'\xBF' {
    start = 3
  }
  let first_ws = @scan.skip_ws(b, start, n)
  if first_ws >= n {
    return false
  }
  let fc = b[first_ws]
  if fc == b'{' || fc == b'[' || fc == b'<' {
    return false
  }
  let mut total_lines = 0
  let mut valid_lines = 0
  let mut ls = start
  for i in start..<=n {
    if i == n || b[i] == b'\n' {
      let mut le = i
      if le > ls && b[le - 1] == b'\r' {
        le -= 1
      }
      let mut s = ls
      while s < le && (b[s] == b' ' || b[s] == b'\t') {
        s += 1
      }
      if s < le && b[s] != b'#' {
        total_lines += 1
        match split_delimited_line(b, s, le) {
          Some((ts, te, xs, xe)) => {
            let time_raw = @model.decode_utf8_lossy(b, ts, te).trim().to_owned()
            let text = @model.decode_utf8_lossy(b, xs, xe).trim().to_owned()
            if text.length() > 0 && is_valid_delimited_time(time_raw) {
              valid_lines += 1
            }
          }
          None => ()
        }
        if total_lines >= 50 {
          break
        }
      }
      ls = i + 1
    }
  }
  total_lines > 0 && valid_lines * 10 >= total_lines * 6
}

///|
pub fn parse_generic_delimited_bytes(b : Bytes) -> Array[@model.LiteRecord] {
  let out : Array[@model.LiteRecord] = []
  let n = b.length()
  let mut start = 0
  if n >= 3 && b[0] == b'\xEF' && b[1] == b'\xBB' && b[2] == b'\xBF' {
    start = 3
  }
  let mut ls = start
  for i in start..<=n {
    if i == n || b[i] == b'\n' {
      let mut le = i
      if le > ls && b[le - 1] == b'\r' {
        le -= 1
      }
      let mut s = ls
      while s < le && (b[s] == b' ' || b[s] == b'\t') {
        s += 1
      }
      if s < le && b[s] != b'#' {
        match split_delimited_line(b, s, le) {
          Some((ts, te, xs, xe)) => {
            let time_raw = @model.decode_utf8_lossy(b, ts, te).trim().to_owned()
            let text = @model.decode_utf8_lossy(b, xs, xe).trim().to_owned()
            if text.length() > 0 && is_valid_delimited_time(time_raw) {
              // Replace comma decimal separator with dot for parse_hms_to_ms
              let time_norm = time_raw.replace(old=",", new=".")
              let pos_ms = @model.parse_hms_to_ms(time_norm)
              out.push(@model.LiteRecord::new(position_ms=pos_ms, text~))
            }
          }
          None => ()
        }
      }
      ls = i + 1
    }
  }
  out
}

///|
fn sqlite_ddl_columns(sql : String) -> Array[String] {
  let out : Array[String] = []
  let mut start = -1
  for i in 0..<sql.length() {
    if sql.get_char(i).unwrap_or('x') == '(' {
      start = i
      break
    }
  }
  if start < 0 {
    return out
  }
  let segments : Array[String] = []
  let mut depth = 0
  let mut seg_start = start + 1
  for i in start..<sql.length() {
    let c = sql.get_char(i).unwrap_or('x')
    if c == '(' {
      depth += 1
    } else if c == ')' {
      depth -= 1
      if depth == 0 {
        let seg = sql[seg_start:i].to_owned().trim().to_owned()
        if seg != "" {
          segments.push(seg)
        }
        break
      }
    } else if c == ',' && depth == 1 {
      segments.push(sql[seg_start:i].to_owned().trim().to_owned())
      seg_start = i + 1
    }
  }
  for seg in segments {
    let up = seg.to_upper()
    if up.has_prefix("PRIMARY") ||
      up.has_prefix("FOREIGN") ||
      up.has_prefix("UNIQUE") ||
      up.has_prefix("CHECK") ||
      up.has_prefix("CONSTRAINT") {
      continue
    }
    let mut end = seg.length()
    for i in 0..<seg.length() {
      let c = seg.get_char(i).unwrap_or('x')
      if c == ' ' || c == '(' || c == '\t' || c == '\n' || c == '\r' {
        end = i
        break
      }
    }
    let raw_col = seg[:end].to_owned()
    // Strip optional SQLite identifier quotes (`col`, "col", [col])
    let col = if raw_col.length() >= 2 &&
      (
        (raw_col.has_prefix("`") && raw_col.has_suffix("`")) ||
        (raw_col.has_prefix("\"") && raw_col.has_suffix("\"")) ||
        (raw_col.has_prefix("[") && raw_col.has_suffix("]"))
      ) {
      raw_col[1:raw_col.length() - 1].to_owned()
    } else {
      raw_col
    }
    out.push(col)
  }
  out
}

///|
pub fn parse_animeko_sqlite_bytes(b : Bytes) -> Array[@model.LiteRecord] {
  let out : Array[@model.LiteRecord] = []
  if b.length() < 16 {
    return out
  }
  let magic : Bytes = b"SQLite format 3\x00"
  for i in 0..<16 {
    if b[i] != magic[i] {
      return out
    }
  }
  let limits : @sqlite.Limits = {
    max_rows: 5000000,
    max_payload_bytes: 1073741824,
    max_pages: 5000000,
    max_depth: 64,
  }
  let db = @sqlite.open_database(b, limits~) catch { _ => return out }
  let schema = db.schema() catch { _ => return out }
  let mut ddl = ""
  for e in schema {
    if e.object_type == "table" && e.name == "danmaku" {
      ddl = e.sql.unwrap_or("")
      break
    }
  }
  if ddl.length() == 0 {
    return out
  }
  let cols = sqlite_ddl_columns(ddl)
  let mut idx_id = -1
  let mut idx_sender = -1
  let mut idx_time = -1
  let mut idx_color = -1
  let mut idx_text = -1
  let mut idx_loc = -1
  for i, c in cols {
    if c == "id" {
      idx_id = i
    } else if c == "senderId" {
      idx_sender = i
    } else if c == "content_playTimeMillis" {
      idx_time = i
    } else if c == "content_color" {
      idx_color = i
    } else if c == "content_text" {
      idx_text = i
    } else if c == "content_location" {
      idx_loc = i
    }
  }
  if idx_text < 0 || idx_time < 0 || idx_loc < 0 {
    return out
  }
  let rows = db.table_rows("danmaku") catch { _ => return out }
  for row in rows {
    let vals = row.values
    let text = if idx_text < vals.length() {
      match vals[idx_text] {
        @sqlite.Value::Text(s) => s
        _ => ""
      }
    } else {
      ""
    }
    if text.trim().length() == 0 {
      continue
    }
    let loc = if idx_loc < vals.length() {
      match vals[idx_loc] {
        @sqlite.Value::Text(s) => s
        _ => ""
      }
    } else {
      ""
    }
    if loc != "TOP" && loc != "BOTTOM" && loc != "NORMAL" {
      continue
    }
    let placement = match loc {
      "TOP" => @model.PLACEMENT_TOP
      "BOTTOM" => @model.PLACEMENT_BOTTOM
      _ => @model.PLACEMENT_SCROLL_RTL
    }
    let id = if idx_id >= 0 && idx_id < vals.length() {
      match vals[idx_id] {
        @sqlite.Value::Text(s) => s
        @sqlite.Value::Integer(n) => n.to_string()
        _ => ""
      }
    } else {
      ""
    }
    let author = if idx_sender >= 0 && idx_sender < vals.length() {
      match vals[idx_sender] {
        @sqlite.Value::Text(s) => s
        _ => ""
      }
    } else {
      ""
    }
    let pos_ms = if idx_time < vals.length() {
      match vals[idx_time] {
        @sqlite.Value::Integer(n) =>
          if n >= 0L {
            n.to_int().reinterpret_as_uint()
          } else {
            0U
          }
        _ => 0U
      }
    } else {
      0U
    }
    let color_rgb = if idx_color >= 0 && idx_color < vals.length() {
      match vals[idx_color] {
        @sqlite.Value::Integer(n) =>
          if n >= 0L && n <= 0xFFFFFFL {
            n.to_int().reinterpret_as_uint()
          } else {
            @model.COLOR_WHITE
          }
        _ => @model.COLOR_WHITE
      }
    } else {
      @model.COLOR_WHITE
    }
    out.push(
      @model.LiteRecord::new(
        id~,
        position_ms=pos_ms,
        placement~,
        color_rgb~,
        author~,
        text~,
      ),
    )
  }
  out
}
