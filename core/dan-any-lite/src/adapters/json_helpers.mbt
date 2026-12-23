// Shared platform semantic helpers used by both WASM/Native zero-DOM scanners and JS host-FFI adapters.

///|
pub fn parse_tencent_content_style(s : String) -> (UInt32, Int32) {
  if s.length() == 0 {
    return (@model.COLOR_WHITE, -1)
  }
  let b = @utf8.encode(s)
  let n = b.length()
  let mut grad0 = -1
  let mut grad1 = -1
  let mut col = -1
  let mut i = 0
  while i + 7 < n {
    if b[i] == b'"' {
      if i + 17 < n &&
        b[i + 1] == b'g' &&
        b[i + 2] == b'r' &&
        b[i + 9] == b'_' &&
        b[i + 10] == b'c' {
        i += 17
        while i < n && b[i] != b'[' {
          i += 1
        }
        if i < n {
          i += 1
          let mut found = 0
          while i < n && b[i] != b']' {
            if b[i] == b'"' {
              let s0 = i + 1
              i = s0
              while i < n && b[i] != b'"' {
                i += 1
              }
              let rgb = @model.parse_hex_rgb_bytes(b, s0, i)
              if rgb >= 0 {
                if found == 0 {
                  grad0 = rgb
                } else if found == 1 {
                  grad1 = rgb
                }
                found += 1
              }
            }
            i += 1
          }
        }
        continue
      }
      if i + 7 < n &&
        b[i + 1] == b'c' &&
        b[i + 2] == b'o' &&
        b[i + 3] == b'l' &&
        b[i + 4] == b'o' &&
        b[i + 5] == b'r' &&
        b[i + 6] == b'"' {
        i += 7
        while i < n && b[i] != b'"' && b[i] != b',' && b[i] != b'}' {
          i += 1
        }
        if i < n && b[i] == b'"' {
          let s0 = i + 1
          i = s0
          while i < n && b[i] != b'"' {
            i += 1
          }
          col = @model.parse_hex_rgb_bytes(b, s0, i)
        }
        continue
      }
    }
    i += 1
  }
  let primary = if grad0 >= 0 {
    grad0.reinterpret_as_uint()
  } else if col >= 0 {
    col.reinterpret_as_uint()
  } else {
    @model.COLOR_WHITE
  }
  let grad_end = if grad0 >= 0 && grad1 >= 0 && grad0 != grad1 {
    grad1
  } else {
    -1
  }
  (primary, grad_end)
}

///|
/// Parse Youku `propertis` JSON string/object: returns `(placement, color_rgb)`
pub fn parse_youku_propertis_str(s : String) -> (Int32, UInt32) {
  if s.length() == 0 {
    return (@model.PLACEMENT_SCROLL_RTL, @model.COLOR_WHITE)
  }
  let b = @utf8.encode(s)
  let n = b.length()
  let mut pos_val = 0
  let mut color_set = false
  let mut color_rgb = @model.COLOR_WHITE
  let mut grad0 = -1
  let _ = @scan.for_each_obj_field(b, 0, fn(ks, ke, vp) {
    if @scan.key_eq(b, ks, ke, "pos") {
      let (v, next) = @scan.read_json_i64(b, vp, n)
      pos_val = v.to_int()
      next
    } else if @scan.key_eq(b, ks, ke, "color") {
      let (sv, next) = @scan.read_json_str_or_num(b, vp, n)
      if sv.length() > 0 {
        color_rgb = @model.parse_color_str(sv)
        color_set = true
      }
      next
    } else if @scan.key_eq(b, ks, ke, "gradientColors") {
      let mut i = @scan.skip_ws(b, vp, n)
      if i < n && b[i] == b'[' {
        i += 1
        @scan.for_each_array_elem(b, i, fn(ep) {
          let (sv, next) = @scan.read_json_str_or_num(b, ep, n)
          if grad0 < 0 && sv.length() > 0 {
            let h = @model.parse_hex_rgb_str(sv)
            if h >= 0 {
              grad0 = h
            }
          }
          next
        })
      }
      @scan.skip_json_val(b, vp, n)
    } else {
      @scan.skip_json_val(b, vp, n)
    }
  })
  let placement = match pos_val {
    4 => @model.PLACEMENT_TOP
    6 => @model.PLACEMENT_BOTTOM
    _ => @model.PLACEMENT_SCROLL_RTL
  }
  let final_color = if color_set {
    color_rgb
  } else if grad0 >= 0 {
    grad0.reinterpret_as_uint()
  } else {
    @model.COLOR_WHITE
  }
  (placement, final_color)
}

///|
/// Parse Youku `extFields` JSON string/object for `voteUp`.
pub fn parse_youku_ext_fields_str(s : String) -> Int32 {
  if s.length() == 0 {
    return -1
  }
  let b = @utf8.encode(s)
  let n = b.length()
  let mut vote_up = -1
  let _ = @scan.for_each_obj_field(b, 0, fn(ks, ke, vp) {
    if @scan.key_eq(b, ks, ke, "voteUp") {
      let (v, next) = @scan.read_json_i64(b, vp, n)
      vote_up = v.to_int()
      next
    } else {
      @scan.skip_json_val(b, vp, n)
    }
  })
  vote_up
}

///|
/// Parse Beijing time "YYYY-MM-DD HH:mm:ss" (UTC+8) to Unix seconds.
pub fn parse_beijing_datetime(s : String) -> Int64 {
  let b = @utf8.encode(s)
  if b.length() < 19 {
    return 0L
  }
  let y = @model.parse_i64_bytes(b, 0, 4)
  let mo = @model.parse_i64_bytes(b, 5, 7)
  let d = @model.parse_i64_bytes(b, 8, 10)
  let h = @model.parse_i64_bytes(b, 11, 13)
  let mi = @model.parse_i64_bytes(b, 14, 16)
  let se = @model.parse_i64_bytes(b, 17, 19)
  if y < 1970L || mo < 1L || mo > 12L || d < 1L || d > 31L {
    return 0L
  }
  // Civil date to days since 1970-01-01 (Howard Hinnant algorithm)
  let y0 = if mo <= 2L { y - 1L } else { y }
  let era = (if y0 >= 0L { y0 } else { y0 - 399L }) / 400L
  let yoe = y0 - era * 400L
  let m0 = if mo > 2L { mo - 3L } else { mo + 9L }
  let doy = (153L * m0 + 2L) / 5L + d - 1L
  let doe = yoe * 365L + yoe / 4L - yoe / 100L + doy
  let days = era * 146097L + doe - 719468L
  days * 86400L + h * 3600L + mi * 60L + se - 28800L
}

///|
/// Parse ISO8601 UTC timestamp "YYYY-MM-DDTHH:mm:ss..." to Unix seconds.
pub fn parse_iso8601_utc(s : String) -> Int64 {
  let b = @utf8.encode(s)
  if b.length() < 19 {
    return 0L
  }
  let y = @model.parse_i64_bytes(b, 0, 4)
  let mo = @model.parse_i64_bytes(b, 5, 7)
  let d = @model.parse_i64_bytes(b, 8, 10)
  let h = @model.parse_i64_bytes(b, 11, 13)
  let mi = @model.parse_i64_bytes(b, 14, 16)
  let se = @model.parse_i64_bytes(b, 17, 19)
  if y < 1970L || mo < 1L || mo > 12L || d < 1L || d > 31L {
    return 0L
  }
  let y0 = if mo <= 2L { y - 1L } else { y }
  let era = (if y0 >= 0L { y0 } else { y0 - 399L }) / 400L
  let yoe = y0 - era * 400L
  let m0 = if mo > 2L { mo - 3L } else { mo + 9L }
  let doy = (153L * m0 + 2L) / 5L + d - 1L
  let doe = yoe * 365L + yoe / 4L - yoe / 100L + doy
  let days = era * 146097L + doe - 719468L
  days * 86400L + h * 3600L + mi * 60L + se
}

///|
pub fn parse_px_font_size(s : String) -> Int32 {
  let t = s.trim().to_owned()
  if t.length() == 0 {
    return @model.DEFAULT_FONT_SIZE
  }
  let b = @utf8.encode(t)
  let v = @model.parse_f64_bytes(b, 0, b.length()).round().to_int()
  if v > 0 {
    v
  } else {
    @model.DEFAULT_FONT_SIZE
  }
}

///|
pub fn parse_color_with_alpha_flex(s : String) -> (UInt32, Int32) {
  let t = s.trim().to_owned()
  if t.length() == 0 {
    return (@model.COLOR_WHITE, -1)
  }
  let b = @utf8.encode(t)
  let has_hash = b.length() > 0 && b[0] == b'#'
  let st = if has_hash { 1 } else { 0 }
  let len = b.length() - st
  let mut has_hex_alpha = false
  for k in st..<b.length() {
    let c = b[k].to_int()
    if (c >= 65 && c <= 70) || (c >= 97 && c <= 102) {
      has_hex_alpha = true
      break
    }
  }
  if (has_hash || has_hex_alpha) && len == 4 {
    let a1 = @model.hex_nibble(b[st].to_int())
    let r1 = @model.hex_nibble(b[st + 1].to_int())
    let g1 = @model.hex_nibble(b[st + 2].to_int())
    let b1 = @model.hex_nibble(b[st + 3].to_int())
    if a1 >= 0 && r1 >= 0 && g1 >= 0 && b1 >= 0 {
      let a = a1 * 17
      let rgb = ((r1 * 17) << 16) | ((g1 * 17) << 8) | (b1 * 17)
      let op = if a < 255 { (a * 100 + 127) / 255 } else { -1 }
      return (rgb.reinterpret_as_uint(), op)
    }
  }
  if (has_hash || has_hex_alpha) && len == 8 {
    let (rgb, op) = parse_hex_color_with_alpha(t)
    return (rgb, if op == 100 { -1 } else { op })
  }
  (@model.parse_color_str(t), -1)
}

///|
pub fn is_nonzero_digits(s : String) -> Bool {
  if s.length() == 0 || s == "0" {
    return false
  }
  for ch in s {
    let c = ch.to_int()
    if c < 48 || c > 57 {
      return false
    }
  }
  true
}

///|
pub fn parse_argb_i64(v : Int64) -> (UInt32, Int32) {
  let u = v.reinterpret_as_uint64()
  let rgb = (u & 0xFFFFFFUL).to_uint()
  let a = ((u >> 24) & 0xFFUL).to_int()
  let op = if a > 0 && a < 255 { (a * 100 + 127) / 255 } else { -1 }
  (rgb, op)
}

///|
pub fn parse_danuni_id_part(s : String) -> String {
  let b = @utf8.encode(s)
  for i in 0..<b.length() {
    if b[i] == b'@' {
      return @model.decode_utf8_lossy(b, 0, i)
    }
  }
  s
}

///|
pub fn parse_5dm_placement_str(s : String) -> Int32 {
  let v = s.trim().to_lower().to_owned()
  match v {
    "1" | "top" => @model.PLACEMENT_TOP
    "2" | "bottom" => @model.PLACEMENT_BOTTOM
    _ => @model.PLACEMENT_SCROLL_RTL
  }
}

///|
pub fn parse_jiongciyuan_inner_full(
  s : String,
) -> (String, UInt32, Int32, Int32) {
  let b = @utf8.encode(s)
  let n = b.length()
  let i0 = @scan.skip_ws(b, 0, n)
  if i0 >= n || b[i0] != b'{' {
    return (s, @model.COLOR_WHITE, @model.PLACEMENT_SCROLL_RTL, -1)
  }
  let mut text = ""
  let mut color = @model.COLOR_WHITE
  let mut opacity = -1
  let mut tp = 0
  let _ = @scan.for_each_obj_field(b, i0, fn(ks, ke, vp) {
    if @scan.key_eq(b, ks, ke, "content") {
      let (v, next) = @scan.read_json_str_or_num(b, vp, n)
      text = v
      next
    } else if @scan.key_eq(b, ks, ke, "color") {
      let (v, next) = @scan.read_json_i64(b, vp, n)
      let (rgb, op) = parse_argb_i64(v)
      color = rgb
      opacity = op
      next
    } else if @scan.key_eq(b, ks, ke, "type") {
      let (v, next) = @scan.read_json_i64(b, vp, n)
      tp = v.to_int()
      next
    } else {
      @scan.skip_json_val(b, vp, n)
    }
  })
  let mode = match tp {
    2 => @model.PLACEMENT_TOP
    4 => @model.PLACEMENT_BOTTOM
    _ => @model.PLACEMENT_SCROLL_RTL
  }
  (text, color, mode, opacity)
}

///|
/// Parse comma-separated Migu `colorList` (e.g. "#FF0000,#00FF00") -> `(first_rgb, end_rgb)`
pub fn parse_migu_color_list(s : String) -> (Int32, Int32) {
  if s.length() == 0 {
    return (-1, -1)
  }
  let b = @utf8.encode(s)
  let n = b.length()
  let mut c0 = -1
  let mut c1 = -1
  let mut fs = 0
  for i in 0..<=n {
    if i == n || b[i] == b',' {
      let h = @model.parse_hex_rgb_bytes(b, fs, i)
      if h >= 0 {
        if c0 < 0 {
          c0 = h
        } else {
          c1 = h
        }
      }
      fs = i + 1
    }
  }
  let end = if c0 >= 0 && c1 >= 0 && c0 != c1 { c1 } else { -1 }
  (c0, end)
}

///|
/// Parse ddplay `p[2]` color: decimal or legacy `[A-Za-z]*RRGGBB` hex suffix.
fn parse_ddplay_color_token(b : Bytes, start : Int32, end : Int32) -> UInt32 {
  let mut s = start
  let mut e = end
  while s < e && (b[s] == b' ' || b[s] == b'\t') {
    s += 1
  }
  while e > s && (b[e - 1] == b' ' || b[e - 1] == b'\t') {
    e -= 1
  }
  if s >= e {
    return @model.COLOR_WHITE
  }
  let mut all_digits = true
  for k in s..<e {
    let c = b[k].to_int()
    if c < 48 || c > 57 {
      all_digits = false
      break
    }
  }
  if all_digits {
    return @model.parse_i64_bytes(b, s, e).to_int().reinterpret_as_uint() &
      0xFFFFFFU
  }
  if e - s >= 6 {
    let hs = e - 6
    let mut rgb = 0
    let mut ok = true
    for k in hs..<e {
      let v = @model.hex_nibble(b[k].to_int())
      if v < 0 {
        ok = false
        break
      }
      rgb = (rgb << 4) | v
    }
    if ok {
      for k in s..<hs {
        let c = b[k].to_int()
        if !((c >= 65 && c <= 90) || (c >= 97 && c <= 122)) {
          ok = false
          break
        }
      }
    }
    if ok {
      return rgb.reinterpret_as_uint()
    }
  }
  @model.COLOR_WHITE
}

///|
/// Parse ddplay `p` string: `"time_s,mode,color_dec,uid"`
pub fn parse_ddplay_p(p : String) -> (UInt32, Int32, UInt32, String) {
  let b = @utf8.encode(p)
  let n = b.length()
  let mut pos_ms = 0U
  let mut mode = @model.PLACEMENT_SCROLL_RTL
  let mut color = @model.COLOR_WHITE
  let mut author = ""
  let mut idx = 0
  let mut fs = 0
  for i in 0..<=n {
    if i == n || b[i] == b',' {
      if idx == 0 {
        pos_ms = @model.parse_sec_bytes_to_ms(b, fs, i)
      } else if idx == 1 {
        mode = @model.bili_mode_to_lite_mode(
          @model.parse_i64_bytes(b, fs, i).to_int(),
        )
      } else if idx == 2 {
        color = parse_ddplay_color_token(b, fs, i)
      } else if idx == 3 {
        author = @model.decode_utf8_lossy(b, fs, i)
      }
      idx += 1
      fs = i + 1
    }
  }
  (pos_ms, mode, color, author)
}

///|
/// Parse ddplay optional `color_v2` string `"c1,c2"` -> `(first, second)`
pub fn parse_ddplay_color_v2(s : String) -> (Int32, Int32) {
  if s.length() == 0 {
    return (-1, -1)
  }
  let b = @utf8.encode(s)
  let n = b.length()
  let mut comma = -1
  for i in 0..<n {
    if b[i] == b',' {
      comma = i
      break
    }
  }
  if comma <= 0 || comma + 1 >= n {
    return (-1, -1)
  }
  let c0 = @model.parse_i64_bytes(b, 0, comma).to_int() & 0xFFFFFF
  let c1 = @model.parse_i64_bytes(b, comma + 1, n).to_int() & 0xFFFFFF
  if c0 != c1 {
    (c0, c1)
  } else {
    (c0, -1)
  }
}

///|
/// Parse Renren 11-segment `p`: `t,mode,size,color,ctime_ms,pool,uid,dmid,?,?,like`
pub fn parse_renren_p(
  p : String,
) -> (UInt32, UInt32, Int64, String, String, Int32) {
  let b = @utf8.encode(p)
  let n = b.length()
  let mut pos_ms = 0U
  let mut color = @model.COLOR_WHITE
  let mut ctime_sec = 0L
  let mut author = ""
  let mut id = ""
  let mut like = -1
  let mut idx = 0
  let mut fs = 0
  for i in 0..<=n {
    if i == n || b[i] == b',' {
      if idx == 0 {
        pos_ms = @model.parse_sec_bytes_to_ms(b, fs, i)
      } else if idx == 3 {
        color = @model.parse_i64_bytes(b, fs, i).to_int().reinterpret_as_uint() &
          0xFFFFFFU
      } else if idx == 4 {
        let raw = @model.parse_i64_bytes(b, fs, i)
        ctime_sec = if raw > 100000000000L { raw / 1000L } else { raw }
      } else if idx == 6 {
        author = @model.decode_utf8_lossy(b, fs, i)
      } else if idx == 7 {
        id = @model.decode_utf8_lossy(b, fs, i)
      } else if idx == 10 {
        if i > fs {
          like = @model.parse_i64_bytes(b, fs, i).to_int()
        }
      }
      idx += 1
      fs = i + 1
    }
  }
  (pos_ms, color, ctime_sec, author, id, like)
}

///|
/// Parse Jiongciyuan legacy inner JSON `content`: `{"content":"...","color":...,"type":...}`
pub fn parse_jiongciyuan_inner(s : String) -> (String, UInt32, Int32) {
  let b = @utf8.encode(s)
  let n = b.length()
  let i0 = @scan.skip_ws(b, 0, n)
  if i0 >= n || b[i0] != b'{' {
    return (s, @model.COLOR_WHITE, @model.PLACEMENT_SCROLL_RTL)
  }
  let mut text = ""
  let mut color = @model.COLOR_WHITE
  let mut tp = 0
  let _ = @scan.for_each_obj_field(b, i0, fn(ks, ke, vp) {
    if @scan.key_eq(b, ks, ke, "content") {
      let (v, next) = @scan.read_json_str_or_num(b, vp, n)
      text = v
      next
    } else if @scan.key_eq(b, ks, ke, "color") {
      let (v, next) = @scan.read_json_i64(b, vp, n)
      color = v.to_int().reinterpret_as_uint() & 0xFFFFFFU
      next
    } else if @scan.key_eq(b, ks, ke, "type") {
      let (v, next) = @scan.read_json_i64(b, vp, n)
      tp = v.to_int()
      next
    } else {
      @scan.skip_json_val(b, vp, n)
    }
  })
  let mode = match tp {
    2 => @model.PLACEMENT_TOP
    4 => @model.PLACEMENT_BOTTOM
    _ => @model.PLACEMENT_SCROLL_RTL
  }
  (text, color, mode)
}

///|
pub fn parse_placement_012(s : String) -> Int32 {
  let t = s.trim().to_lower()
  match t {
    "1" | "top" => @model.PLACEMENT_TOP
    "2" | "bottom" => @model.PLACEMENT_BOTTOM
    _ => @model.PLACEMENT_SCROLL_RTL
  }
}

///|
pub fn parse_leshi_font(s : String) -> Int32 {
  let v = s.trim().to_lower().to_owned()
  match v {
    "l" => 24
    "s" => 18
    "m" => 20
    _ => @model.DEFAULT_FONT_SIZE
  }
}

///|
fn baha_position_ms(units : Int64) -> UInt32 {
  if units < 0L || units > 42949672L {
    0U
  } else {
    (units * 100L).to_uint()
  }
}

///|
pub fn parse_baha_size(sz : Int32) -> Int32 {
  match sz {
    0 => 16
    2 => 28
    _ => 24
  }
}

///|
pub fn parse_hex_color_with_alpha(s : String) -> (UInt32, Int32) {
  let trimmed = s.trim().to_owned()
  if trimmed.length() == 0 {
    return (@model.COLOR_WHITE, -1)
  }
  let b = @utf8.encode(trimmed)
  let mut st = 0
  if st < b.length() && b[st] == b'#' {
    st += 1
  }
  let len = b.length() - st
  if len == 8 {
    let mut a = 0
    for k in 0..<2 {
      let v = @model.hex_nibble(b[st + k].to_int())
      if v < 0 {
        return (@model.COLOR_WHITE, -1)
      }
      a = (a << 4) | v
    }
    let rgb = @model.parse_hex_rgb_bytes(b, st + 2, st + 8)
    let op = (a * 100 + 127) / 255
    if rgb >= 0 {
      (rgb.reinterpret_as_uint(), op)
    } else {
      (@model.COLOR_WHITE, -1)
    }
  } else {
    (@model.parse_color_str(trimmed), -1)
  }
}

///|
pub fn strip_jsonp_wrapper(b : Bytes) -> Bytes {
  let n = b.length()
  let i = @scan.skip_ws(b, 0, n)
  if i >= n || b[i] == b'{' || b[i] == b'[' {
    return b
  }
  // Handle JSONP like vjs_123({...})
  let mut lp = i
  while lp < n && b[lp] != b'(' {
    lp += 1
  }
  if lp >= n {
    return b
  }
  let mut rp = n - 1
  while rp > lp && b[rp] != b')' {
    rp -= 1
  }
  if rp > lp + 1 {
    b[lp + 1:rp].to_owned()
  } else {
    b
  }
}
