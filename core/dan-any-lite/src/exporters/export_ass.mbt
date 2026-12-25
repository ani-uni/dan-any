// Lightweight ASS collision layout and writer directly over LiteRecord[].

///|
priv struct AssOccupied {
  top : Int32
  bottom : Int32
  scroll : Bool
  mut tf : Int64
  mut td : Int64
}

///|
fn ass_is_scroll(mode : Int32) -> Bool {
  mode != @model.PLACEMENT_TOP && mode != @model.PLACEMENT_BOTTOM
}

///|
fn ass_non_negative(v : Double) -> Double {
  if v.is_nan() || v.is_inf() || v < 0.0 {
    0.0
  } else {
    v
  }
}

///|
fn ass_scale_to_3_decimals(v : Double, scale : Double) -> Double {
  let scaled = ass_non_negative(v) * scale
  let rounded = (scaled * 1000.0).round() / 1000.0
  if rounded < 0.0 {
    0.0
  } else {
    rounded
  }
}

///|
fn ass_sanitize_font_name(name : String) -> String {
  let sb = StringBuilder()
  for ch in name {
    match ch {
      ',' | '\r' | '\n' => sb.write_char(' ')
      _ => sb.write_char(ch)
    }
  }
  let trimmed = sb.to_string().trim().to_owned()
  if trimmed.length() == 0 {
    "SimHei"
  } else {
    trimmed
  }
}

///|
fn ass_sanitize_text(text : String) -> String {
  let sb = StringBuilder()
  for ch in text {
    let code = ch.to_int()
    if code == 0x0A {
      sb.write_char(ch)
    } else if (code >= 0x00 && code <= 0x1F) || code == 0x7F {
      sb.write_char(' ')
    } else {
      sb.write_char(ch)
    }
  }
  sb.to_string()
}

///|
fn ass_estimate_width(text : String, size_px : Int32) -> Int32 {
  let mut max_w = 0.0
  let mut cur = 0.0
  let sz = size_px.to_double()
  for ch in text {
    if ch == '\n' {
      if cur > max_w {
        max_w = cur
      }
      cur = 0.0
    } else if ch != '\r' {
      let cp = ch.to_int()
      if cp < 128 {
        cur += sz * 0.55
      } else {
        cur += sz
      }
    }
  }
  if cur > max_w {
    max_w = cur
  }
  let w = max_w.round().to_int()
  if w < 1 {
    1
  } else {
    w
  }
}

///|
fn ass_line_count(text : String) -> Int32 {
  let mut lines = 1
  for ch in text {
    if ch == '\n' {
      lines += 1
    }
  }
  lines
}

///|
fn write_ass_pad2(buf : Buffer, v : Int32) -> Unit {
  buf.write_byte((48 + v / 10).to_byte())
  buf.write_byte((48 + v % 10).to_byte())
}

///|
fn write_ass_time(buf : Buffer, ms : UInt32) -> Unit {
  let total_cs = (ms.to_int64() + 5L) / 10L
  let cs = (total_cs % 100L).to_int()
  let total_s = total_cs / 100L
  let sec = (total_s % 60L).to_int()
  let total_m = total_s / 60L
  let min = (total_m % 60L).to_int()
  let hour = total_m / 60L
  @model.write_u64_ascii(buf, hour.reinterpret_as_uint64())
  buf.write_byte(b':')
  write_ass_pad2(buf, min)
  buf.write_byte(b':')
  write_ass_pad2(buf, sec)
  buf.write_byte(b'.')
  write_ass_pad2(buf, cs)
}

///|
fn ass_hex_byte(nibble : Int32) -> Byte {
  (if nibble < 10 { 48 + nibble } else { 55 + nibble }).to_byte()
}

///|
fn write_ass_hex2(buf : Buffer, v : UInt32) -> Unit {
  buf.write_byte(ass_hex_byte(((v >> 4) & 0xFU).reinterpret_as_int()))
  buf.write_byte(ass_hex_byte((v & 0xFU).reinterpret_as_int()))
}

///|
fn write_ass_color_bgr(buf : Buffer, rgb : UInt32) -> Unit {
  buf.write_byte(b'&')
  buf.write_byte(b'H')
  write_ass_hex2(buf, rgb & 0xFFU)
  write_ass_hex2(buf, (rgb >> 8) & 0xFFU)
  write_ass_hex2(buf, (rgb >> 16) & 0xFFU)
  buf.write_byte(b'&')
}

///|
fn write_ass_outline_color(buf : Buffer, rgb : UInt32) -> Unit {
  let r = ((rgb >> 16) & 0xFFU).reinterpret_as_int()
  let g = ((rgb >> 8) & 0xFFU).reinterpret_as_int()
  let b = (rgb & 0xFFU).reinterpret_as_int()
  if r * 299 + g * 587 + b * 114 < 0x30 * 1000 {
    buf.write_string_utf8("&HFFFFFF&")
  } else {
    buf.write_string_utf8("&H000000&")
  }
}

///|
fn ass_clamp_opacity(op : Int32) -> Int32 {
  if op < 0 {
    0
  } else if op > 100 {
    100
  } else {
    op
  }
}

///|
fn ass_opacity_alpha(op : Int32) -> UInt32 {
  let clamped = ass_clamp_opacity(op)
  ((100 - clamped) * 255 / 100).reinterpret_as_uint()
}

///|
fn ass_hex2(v : UInt32) -> String {
  let hi = ((v >> 4) & 0xFU).reinterpret_as_int()
  let lo = (v & 0xFU).reinterpret_as_int()
  let sb = StringBuilder()
  sb.write_char(ass_hex_byte(hi).to_int().unsafe_to_char())
  sb.write_char(ass_hex_byte(lo).to_int().unsafe_to_char())
  sb.to_string()
}

///|
fn ass_format_num(v : Double) -> String {
  if v <= 0.0 {
    return "0"
  }
  let scaled = (v * 1000.0).round().to_int64()
  let whole = scaled / 1000L
  let frac = (scaled % 1000L).to_int()
  if frac == 0 {
    return whole.to_string()
  }
  let d1 = frac / 100
  let d2 = frac / 10 % 10
  let d3 = frac % 10
  if d3 != 0 {
    "\{whole}.\{d1}\{d2}\{d3}"
  } else if d2 != 0 {
    "\{whole}.\{d1}\{d2}"
  } else {
    "\{whole}.\{d1}"
  }
}

///|
fn write_ass_escaped(buf : Buffer, text : String) -> Unit {
  for ch in text {
    match ch {
      '\r' => ()
      '\n' => buf.write_string_utf8("\\N")
      '{' => buf.write_string_utf8("\\{")
      '}' => buf.write_string_utf8("\\}")
      '\\' => {
        buf.write_byte(b'\\')
        @model.write_utf8_codepoint(buf, 0x200B)
      }
      _ => @model.write_utf8_codepoint(buf, ch.to_int())
    }
  }
}

///|
/// 原地移除已过期轨道，避免每条弹幕分配新数组。
fn prune_ass_in_place(pool : Array[AssOccupied], desired : Int64) -> Unit {
  let mut w = 0
  let len = pool.length()
  for i = 0; i < len; i = i + 1 {
    if pool[i].td > desired {
      if w != i {
        pool[w] = pool[i]
      }
      w = w + 1
    }
  }
  while pool.length() > w {
    ignore(pool.pop())
  }
}

///|
/// 合并相同 (top, bottom, scroll) 轨道为单一 max(tf)/max(td) 区间（与全量比较数学等价）。
fn merge_ass_occupied(
  pool : Array[AssOccupied],
  top : Int32,
  bottom : Int32,
  scroll : Bool,
  tf : Int64,
  td : Int64,
) -> Unit {
  for o in pool {
    if o.top == top && o.bottom == bottom && o.scroll == scroll {
      if tf > o.tf {
        o.tf = tf
      }
      if td > o.td {
        o.td = td
      }
      return
    }
  }
  pool.push({ top, bottom, scroll, tf, td, })
}

///|
fn ass_overlap(
  top : Int32,
  height : Int32,
  gap : Int32,
  occ : AssOccupied,
) -> Bool {
  top < occ.bottom + gap && top + height + gap > occ.top
}

///|
fn ass_required_delay(
  desired : Int64,
  head_leave : Int64,
  scroll : Bool,
  occ : AssOccupied,
) -> Int64 {
  if !scroll || !occ.scroll {
    return occ.td - desired
  }
  let need_start = if occ.tf > occ.td - head_leave {
    occ.tf
  } else {
    occ.td - head_leave
  }
  need_start - desired
}

///|
fn write_int_ascii(buf : Buffer, v : Int32) -> Unit {
  if v < 0 {
    buf.write_byte(b'-')
    @model.write_u64_ascii(buf, (-v.to_int64()).reinterpret_as_uint64())
  } else {
    @model.write_u64_ascii(buf, v.to_int64().reinterpret_as_uint64())
  }
}

///|
pub fn export_generic_ass(
  records : Array[@model.LiteRecord],
  opts : @model.LiteExportOptions,
) -> Bytes {
  let n = records.length()
  let order : Array[Int32] = Array::makei(n, fn(i) { i })
  order.sort_by(fn(a, b) {
    let pa = records[a].position_ms
    let pb = records[b].position_ms
    if pa < pb {
      -1
    } else if pa > pb {
      1
    } else if a < b {
      -1
    } else if a > b {
      1
    } else {
      0
    }
  })

  let screen_w = if opts.ass_play_res_x > 0 {
    opts.ass_play_res_x
  } else {
    1920
  }
  let screen_h = if opts.ass_play_res_y > 0 {
    opts.ass_play_res_y
  } else {
    1080
  }
  let font_name = ass_sanitize_font_name(opts.ass_font_name)
  let mut base_fs_raw = if opts.ass_base_font_size > 0 {
    opts.ass_base_font_size
  } else {
    25
  }
  let mut outline = if opts.ass_outline < 0.0 { 0.0 } else { opts.ass_outline }
  let mut line_gap = if opts.ass_line_gap < 0.0 {
    0.0
  } else {
    opts.ass_line_gap
  }
  let mut side_margin = if opts.ass_side_margin < 0.0 {
    0.0
  } else {
    opts.ass_side_margin
  }
  let mut bottom_reserve_px = if opts.ass_bottom_reserve_px < 0 {
    0
  } else {
    opts.ass_bottom_reserve_px
  }
  if opts.ass_reference_height > 0 {
    let scale = screen_h.to_double() / opts.ass_reference_height.to_double()
    let fs_scaled = (base_fs_raw.to_double() * scale).round()
    base_fs_raw = if fs_scaled < 1.0 { 1 } else { fs_scaled.to_int() }
    let br_scaled = (bottom_reserve_px.to_double() * scale).round()
    bottom_reserve_px = if br_scaled < 0.0 { 0 } else { br_scaled.to_int() }
    outline = ass_scale_to_3_decimals(outline, scale)
    line_gap = ass_scale_to_3_decimals(line_gap, scale)
    side_margin = ass_scale_to_3_decimals(side_margin, scale)
  }
  let base_fs = base_fs_raw
  let outline_pad = (outline * 2.0).round().to_int()
  let gap = line_gap.round().to_int()
  let margin = side_margin.round().to_int()
  let top_bound = gap
  let usable_h = screen_h - bottom_reserve_px - gap
  let scroll_area = if opts.ass_scroll_area.is_nan() ||
    opts.ass_scroll_area <= 0.0 ||
    opts.ass_scroll_area > 1.0 {
    1.0
  } else {
    opts.ass_scroll_area
  }
  let scroll_usable_h = {
    let area_b = (screen_h.to_double() * scroll_area).round().to_int()
    if area_b < usable_h {
      area_b
    } else {
      usable_h
    }
  }
  let top_area = if opts.ass_top_area.is_nan() ||
    opts.ass_top_area.is_inf() ||
    opts.ass_top_area <= 0.0 {
    scroll_area
  } else if opts.ass_top_area > 1.0 {
    1.0
  } else {
    opts.ass_top_area
  }
  let top_usable_h = {
    let area_b = (screen_h.to_double() * top_area).round().to_int()
    if area_b < usable_h {
      area_b
    } else {
      usable_h
    }
  }
  let bottom_limit = if opts.ass_bottom_ignore_reserve {
    screen_h
  } else {
    screen_h - bottom_reserve_px
  }
  let scroll_dur = (if opts.ass_scroll_time_ms > 0 {
    opts.ass_scroll_time_ms
  } else {
    8000
  }).to_int64()
  let fix_dur = (if opts.ass_fix_time_ms > 0 {
    opts.ass_fix_time_ms
  } else {
    4000
  }).to_int64()
  let travel = if screen_w > margin {
    (screen_w - margin).to_int64()
  } else {
    0L
  }
  let style_op = ass_clamp_opacity(opts.ass_opacity)
  let style_alpha = ass_hex2(ass_opacity_alpha(style_op))
  let bold_val = if opts.ass_bold { 1 } else { 0 }

  let buf = Buffer(capacity=512 + n * 110)
  buf.write_string_utf8(
    "[Script Info]\nTitle: dan-any ass\nScriptType: v4.00+\nCollisions: Normal\n",
  )
  buf.write_string_utf8(
    "PlayResX: \{screen_w}\nPlayResY: \{screen_h}\nWrapStyle: 2\nScaledBorderAndShadow: yes\n\n",
  )
  buf.write_string_utf8(
    "[V4+ Styles]\nFormat: Name, Fontname, Fontsize, PrimaryColour, SecondaryColour, OutlineColour, BackColour, Bold, Italic, Underline, StrikeOut, ScaleX, ScaleY, Spacing, Angle, BorderStyle, Outline, Shadow, Alignment, MarginL, MarginR, MarginV, Encoding\n",
  )
  buf.write_string_utf8(
    "Style: Default,\{font_name},\{base_fs},&H\{style_alpha}FFFFFF,&H\{style_alpha}FFFFFF,&H\{style_alpha}000000,&H\{style_alpha}000000,\{bold_val},0,0,0,100,100,0,0,1,\{ass_format_num(outline)},0,7,0,0,0,0\n\n",
  )
  buf.write_string_utf8(
    "[Events]\nFormat: Layer, Start, End, Style, Name, MarginL, MarginR, MarginV, Effect, Text\n",
  )

  let rtl_occ : Array[AssOccupied] = []
  let ltr_occ : Array[AssOccupied] = []
  let fix_occ : Array[AssOccupied] = []
  let cands : Array[Int32] = []

  for idx in order {
    let r = records[idx]
    let clean_text = ass_sanitize_text(r.text)
    if clean_text.trim().length() == 0 {
      continue
    }
    let rec_fs = if r.font_size > 0 { r.font_size } else { base_fs }
    let width = ass_estimate_width(clean_text, rec_fs) + outline_pad
    let height = rec_fs * ass_line_count(clean_text) + outline_pad
    let scroll = ass_is_scroll(r.placement)
    let is_ltr = r.placement == @model.PLACEMENT_SCROLL_LTR
    let is_bottom = r.placement == @model.PLACEMENT_BOTTOM
    let duration = if scroll { scroll_dur } else { fix_dur }
    let desired = r.position_ms.to_int64()
    let head_leave = if scroll {
      travel * duration / (screen_w + width).to_int64()
    } else {
      0L
    }
    let occupied = if scroll {
      if is_ltr {
        prune_ass_in_place(ltr_occ, desired)
        ltr_occ
      } else {
        prune_ass_in_place(rtl_occ, desired)
        rtl_occ
      }
    } else {
      prune_ass_in_place(fix_occ, desired)
      fix_occ
    }
    let limit_b = if scroll {
      scroll_usable_h
    } else if is_bottom {
      bottom_limit
    } else {
      top_usable_h
    }
    cands.clear()
    if is_bottom {
      let c0 = limit_b - height
      if c0 >= top_bound && c0 + height <= limit_b {
        cands.push(c0)
      }
      for o in occupied {
        let c = o.top - gap - height
        if c >= top_bound && c + height <= limit_b {
          cands.push(c)
        }
      }
      cands.sort_by(fn(a, b) { if a > b { -1 } else if a < b { 1 } else { 0 } })
    } else {
      if top_bound + height <= limit_b {
        cands.push(top_bound)
      }
      for o in occupied {
        let c = o.bottom + gap
        if c >= top_bound && c + height <= limit_b {
          cands.push(c)
        }
      }
      cands.sort_by(fn(a, b) { if a < b { -1 } else if a > b { 1 } else { 0 } })
    }
    let mut found = false
    let mut best_top = top_bound
    let mut prev_top = -2147483648
    for top in cands {
      if top == prev_top {
        continue
      }
      prev_top = top
      let mut blocked = false
      for o in occupied {
        if ass_overlap(top, height, gap, o) {
          if ass_required_delay(desired, head_leave, scroll, o) > 0L {
            blocked = true
            break
          }
        }
      }
      if !blocked {
        found = true
        best_top = top
        break
      }
    }
    if !found && opts.ass_drop_overflow {
      continue
    }
    let start_ms = r.position_ms
    let end_ms = (desired + duration).to_int().reinterpret_as_uint()
    if found {
      let end_time = desired + duration
      let tf = if scroll {
        let denom = (screen_w + width).to_int64()
        let tf_raw = desired + (width + margin).to_int64() * duration / denom
        if tf_raw > end_time {
          end_time
        } else {
          tf_raw
        }
      } else {
        end_time
      }
      merge_ass_occupied(
        occupied,
        best_top,
        best_top + height,
        scroll,
        tf,
        end_time,
      )
      buf.write_string_utf8(
        if scroll {
          "Dialogue: 0,"
        } else {
          "Dialogue: 1,"
        },
      )
      write_ass_time(buf, start_ms)
      buf.write_byte(b',')
      write_ass_time(buf, end_ms)
      buf.write_string_utf8(",Default,,0,0,0,,{")
      if scroll {
        let (x1, x2) = if is_ltr {
          (-width, screen_w)
        } else {
          (screen_w, -width)
        }
        buf.write_string_utf8("\\an7\\move(")
        write_int_ascii(buf, x1)
        buf.write_byte(b',')
        write_int_ascii(buf, best_top)
        buf.write_byte(b',')
        write_int_ascii(buf, x2)
        buf.write_byte(b',')
        write_int_ascii(buf, best_top)
        buf.write_byte(b')')
      } else if is_bottom {
        buf.write_string_utf8("\\an2\\pos(")
        write_int_ascii(buf, screen_w / 2)
        buf.write_byte(b',')
        write_int_ascii(buf, best_top + height)
        buf.write_byte(b')')
      } else {
        buf.write_string_utf8("\\an8\\pos(")
        write_int_ascii(buf, screen_w / 2)
        buf.write_byte(b',')
        write_int_ascii(buf, best_top)
        buf.write_byte(b')')
      }
    } else {
      buf.write_string_utf8(if scroll { "Comment: 0," } else { "Comment: 1," })
      write_ass_time(buf, start_ms)
      buf.write_byte(b',')
      write_ass_time(buf, end_ms)
      buf.write_string_utf8(",Default,,0,0,0,,{\\an7\\pos(0,0)")
    }
    buf.write_string_utf8("\\c")
    write_ass_color_bgr(buf, r.color_rgb)
    buf.write_string_utf8("\\3c")
    write_ass_outline_color(buf, r.color_rgb)
    buf.write_string_utf8("\\fs")
    write_int_ascii(buf, rec_fs)
    if r.opacity >= 0 && r.opacity != style_op {
      buf.write_string_utf8("\\alpha&H")
      write_ass_hex2(buf, ass_opacity_alpha(r.opacity))
      buf.write_byte(b'&')
    }
    buf.write_byte(b'}')
    write_ass_escaped(buf, clean_text)
    buf.write_byte(b'\n')
  }
  buf.to_bytes()
}
