// ASS 写出：头部、样式、Dialogue/Comment、转义与时间格式化。

///| 毫秒 → ASS 时间 `H:MM:SS.CS`（厘秒四舍五入）。
pub fn format_ass_time(ms : UInt) -> String {
  let total_cs = (ms.to_int64() + 5L) / 10L
  let cs = total_cs % 100L
  let total_s = total_cs / 100L
  let second = total_s % 60L
  let total_m = total_s / 60L
  let minute = total_m % 60L
  let hour = total_m / 60L
  let sb = StringBuilder()
  sb.write_string(hour.to_string())
  sb.write_char(':')
  sb.write_string(pad2(minute.to_int()))
  sb.write_char(':')
  sb.write_string(pad2(second.to_int()))
  sb.write_char('.')
  sb.write_string(pad2(cs.to_int()))
  sb.to_string()
}

///|
fn pad2(value : Int) -> String {
  if value < 10 {
    "0\{value}"
  } else {
    value.to_string()
  }
}

///| 非负浮点数 → ASS 样式数值（最多 3 位小数，去掉多余尾零）。
pub fn format_ass_number(value : Double) -> String {
  if value.is_nan() || value.is_inf() || value <= 0.0 {
    return "0"
  }
  let scaled = (value * 1000.0).round().to_int64()
  let whole = scaled / 1000L
  let frac = (scaled % 1000L).to_int()
  if frac == 0 {
    return whole.to_string()
  }
  let d1 = frac / 100
  let d2 = (frac / 10) % 10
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
fn opacity_to_ass_alpha(opacity : UInt) -> UInt {
  (100U - clamp_opacity(opacity)) * 255U / 100U
}

///|
fn ass_escape_line(line : String) -> String {
  let sb = StringBuilder()
  let needs_leading = line.length() > 0 && (line.get_char(0) == Some(' ') || line.get_char(0) == Some('\t'))
  let needs_trailing = line.length() > 0 && (line.get_char(line.length() - 1) == Some(' ') || line.get_char(line.length() - 1) == Some('\t'))
  if needs_leading {
    sb.write_char((0x200B).unsafe_to_char())
  }
  for ch in line {
    match ch {
      '{' => sb.write_string("\\{")
      '}' => sb.write_string("\\}")
      '\\' => {
        sb.write_char('\\')
        sb.write_char((0x200B).unsafe_to_char())
      }
      _ => sb.write_char(ch)
    }
  }
  if needs_trailing {
    sb.write_char((0x200B).unsafe_to_char())
  }
  sb.to_string()
}

///| ASS 文本转义：多行用 `\N`，大括号与反斜杠避让覆盖标签。
pub fn ass_escape_text(text : String) -> String {
  let lines = text_lines(sanitize_ass_text(text))
  let escaped : Array[String] = []
  for i in 0..<lines.length() {
    let line = lines[i]
    let value = if line.length() == 0 {
      " "
    } else {
      ass_escape_line(line)
    }
    escaped.push(value)
  }
  let sb = StringBuilder()
  for i in 0..<escaped.length() {
    if i > 0 {
      sb.write_string("\\N")
    }
    sb.write_string(escaped[i])
  }
  sb.to_string()
}

///| ARGB → ASS 覆盖标签颜色 `&HBBGGRR&`。
fn ass_color(argb : UInt) -> String {
  let r = (argb >> 16) & 0xFFU
  let g = (argb >> 8) & 0xFFU
  let b = argb & 0xFFU
  "&H\{hex2(b)}\{hex2(g)}\{hex2(r)}&"
}

///|
fn hex2(value : UInt) -> String {
  let digits = "0123456789ABCDEF"
  let high = ((value >> 4) & 0x0FU).reinterpret_as_int()
  let low = (value & 0x0FU).reinterpret_as_int()
  let high_char = match digits.get_char(high) {
    Some(c) => c
    None => '0'
  }
  let low_char = match digits.get_char(low) {
    Some(c) => c
    None => '0'
  }
  let sb = StringBuilder()
  sb.write_char(high_char)
  sb.write_char(low_char)
  sb.to_string()
}

///| 颜色亮度低于阈值时用白描边，否则黑描边。
fn outline_color(argb : UInt) -> String {
  let r = (argb >> 16) & 0xFFU
  let g = (argb >> 8) & 0xFFU
  let b = argb & 0xFFU
  let luminance = r.reinterpret_as_int() * 299 + g.reinterpret_as_int() * 587 +
    b.reinterpret_as_int() * 114
  if luminance < 0x30 * 1000 {
    "&HFFFFFF&"
  } else {
    "&H000000&"
  }
}

///|
fn is_scroll_placement(placement : @v3.Placement) -> Bool {
  match placement {
    @v3.Placement::PLACEMENT_SCROLL_LTR => true
    @v3.Placement::PLACEMENT_SCROLL_RTL => true
    @v3.Placement::PLACEMENT_UNSPECIFIED => true
    _ => false
  }
}

///|
fn event_tags(item : AssLayoutItem, options : AssOptions) -> String {
  let sb = StringBuilder()
  if !item.comment {
    if is_scroll_placement(item.item.placement) {
      sb.write_string("\\an7")
      let (x1, x2) = match item.item.placement {
        @v3.Placement::PLACEMENT_SCROLL_LTR => (-item.width, options.play_res_x)
        _ => (options.play_res_x, -item.width)
      }
      sb.write_string("\\move(\{x1},\{item.top},\{x2},\{item.top})")
    } else {
      match item.item.placement {
        @v3.Placement::PLACEMENT_BOTTOM => {
          let bottom = item.top + item.height
          sb.write_string("\\an2\\pos(\{item.left},\{bottom})")
        }
        _ => sb.write_string("\\an8\\pos(\{item.left},\{item.top})")
      }
    }
  } else {
    sb.write_string("\\an7\\pos(0,0)")
  }
  sb.write_string("\\c")
  sb.write_string(ass_color(item.item.color_argb))
  sb.write_string("\\3c")
  sb.write_string(outline_color(item.item.color_argb))
  sb.write_string("\\fs")
  sb.write_string(item.item.size_px.to_string())
  let item_opacity = clamp_opacity(item.item.opacity)
  let style_opacity = clamp_opacity(options.opacity)
  if item_opacity != style_opacity {
    let alpha = opacity_to_ass_alpha(item_opacity)
    sb.write_string("\\alpha&H")
    sb.write_string(hex2(alpha))
    sb.write_string("&")
  }
  if item.item.bold != options.bold {
    if item.item.bold {
      sb.write_string("\\b1")
    } else {
      sb.write_string("\\b0")
    }
  }
  sb.to_string()
}

///| 生成完整 ASS 文本；raw_lines 追加在 Events 之后（`;` 注释行）。
pub fn write_ass(
  layout : Array[AssLayoutItem],
  options : AssOptions,
  raw_lines : Array[String],
) -> String {
  let options = resolve_ass_options(options)
  let sb = StringBuilder()
  sb.write_string("[Script Info]\n")
  sb.write_string("Title: dan-any ass\n")
  sb.write_string("ScriptType: v4.00+\n")
  sb.write_string("Collisions: Normal\n")
  sb.write_string("PlayResX: \{options.play_res_x}\n")
  sb.write_string("PlayResY: \{options.play_res_y}\n")
  sb.write_string("WrapStyle: 2\n")
  sb.write_string("ScaledBorderAndShadow: yes\n\n")
  sb.write_string("[V4+ Styles]\n")
  sb.write_string(
    "Format: Name, Fontname, Fontsize, PrimaryColour, SecondaryColour, OutlineColour, BackColour, Bold, Italic, Underline, StrikeOut, ScaleX, ScaleY, Spacing, Angle, BorderStyle, Outline, Shadow, Alignment, MarginL, MarginR, MarginV, Encoding\n",
  )
  let bold_value = if options.bold { 1 } else { 0 }
  let style_alpha = hex2(opacity_to_ass_alpha(options.opacity))
  let outline_text = format_ass_number(options.outline)
  let shadow_text = format_ass_number(options.shadow)
  let font_name = sanitize_ass_font_name(options.font_name)
  sb.write_string(
    "Style: Default,\{font_name},\{options.base_font_size},&H\{style_alpha}FFFFFF,&H\{style_alpha}FFFFFF,&H\{style_alpha}000000,&H\{style_alpha}000000,\{bold_value},0,0,0,100,100,0,0,1,\{outline_text},\{shadow_text},7,0,0,0,0\n\n",
  )
  sb.write_string("[Events]\n")
  sb.write_string(
    "Format: Layer, Start, End, Style, Name, MarginL, MarginR, MarginV, Effect, Text\n",
  )
  for item in layout {
    let scroll = is_scroll_placement(item.item.placement)
    let layer = if scroll { 0 } else { 1 }
    let kind = if item.comment { "Comment" } else { "Dialogue" }
    sb.write_string(
      "\{kind}: \{layer},\{format_ass_time(item.start_ms)},\{format_ass_time(item.end_ms)},Default,,0,0,0,,{",
    )
    sb.write_string(event_tags(item, options))
    sb.write_string("}")
    sb.write_string(ass_escape_text(item.item.text))
    sb.write_char('\n')
  }
  if raw_lines.length() > 0 {
    sb.write_char('\n')
    for line in raw_lines {
      sb.write_string(line)
      sb.write_char('\n')
    }
  }
  sb.to_string()
}
