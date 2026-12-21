// 可见 ASS 解析：Script Info / Styles / Events，覆盖标签与文本反转义。

priv struct AssStyle {
  font_size : UInt
  color_argb : UInt
  opacity : UInt
  bold : Bool
  align : Int?
}

priv struct AssMove {
  x1 : Int
  x2 : Int
}

priv struct AssPos {
  y : Int
}

priv struct AssOverride {
  mut move_args : AssMove?
  mut pos_args : AssPos?
  mut align : Int?
  mut font_size : UInt?
  mut color_argb : UInt?
  mut opacity : UInt?
  mut bold : Bool?
  mut wrap_style : Int?
  mut drawing_level : Int
}

///|
fn empty_override() -> AssOverride {
  {
    move_args: None,
    pos_args: None,
    align: None,
    font_size: None,
    color_argb: None,
    opacity: None,
    bold: None,
    wrap_style: None,
    drawing_level: 0,
  }
}

///|
fn copy_override(ov : AssOverride) -> AssOverride {
  {
    move_args: ov.move_args,
    pos_args: ov.pos_args,
    align: ov.align,
    font_size: ov.font_size,
    color_argb: ov.color_argb,
    opacity: ov.opacity,
    bold: ov.bold,
    wrap_style: ov.wrap_style,
    drawing_level: ov.drawing_level,
  }
}

///|
fn is_digit(ch : Char) -> Bool {
  ch >= '0' && ch <= '9'
}

///|
fn parse_uint_str(s : String) -> UInt? {
  if s.length() == 0 {
    return None
  }
  let mut value = 0U
  for ch in s {
    if !is_digit(ch) {
      return None
    }
    value = value * 10U + (ch.to_int() - 48).reinterpret_as_uint()
  }
  Some(value)
}

///|
///|
fn parse_number_token(s : String, start : Int) -> (Double?, Int) {
  let len = s.length()
  let mut i = start
  let mut sign = 1.0
  if i < len && s.get_char(i) == Some('-') {
    sign = -1.0
    i += 1
  }
  let mut value = 0.0
  let mut digits = 0
  while i < len {
    match s.get_char(i) {
      Some(ch) if is_digit(ch) => {
        value = value * 10.0 + (ch.to_int() - 48).to_double()
        digits += 1
        i += 1
      }
      _ => break
    }
  }
  if i < len && s.get_char(i) == Some('.') {
    i += 1
    let mut scale = 0.1
    while i < len {
      match s.get_char(i) {
        Some(ch) if is_digit(ch) => {
          value += (ch.to_int() - 48).to_double() * scale
          scale = scale / 10.0
          digits += 1
          i += 1
        }
        _ => break
      }
    }
  }
  if digits == 0 {
    (None, i)
  } else {
    (Some(sign * value), i)
  }
}

///| ASS 时间 `H:MM:SS.CS` → 毫秒。
pub fn parse_ass_time_ms(s : String) -> UInt? {
  let parts : Array[String] = []
  for part in s.trim().split(":") {
    parts.push(part.to_owned())
  }
  if parts.length() != 3 {
    return None
  }
  let hour = match parse_uint_str(parts[0]) {
    Some(v) => v
    None => return None
  }
  let minute = match parse_uint_str(parts[1]) {
    Some(v) => v
    None => return None
  }
  let sec_parts : Array[String] = []
  for part in parts[2].split(".") {
    sec_parts.push(part.to_owned())
  }
  let second = match parse_uint_str(sec_parts[0]) {
    Some(v) => v
    None => return None
  }
  let centis = if sec_parts.length() > 1 {
    match parse_uint_str(sec_parts[1]) {
      Some(v) => v
      None => 0U
    }
  } else {
    0U
  }
  Some(((hour * 3600U + minute * 60U + second) * 1000U) + centis * 10U)
}

///|
fn hex_value(ch : Char) -> Int? {
  let c = ch.to_int()
  if c >= 48 && c <= 57 {
    Some(c - 48)
  } else if c >= 65 && c <= 70 {
    Some(c - 65 + 10)
  } else if c >= 97 && c <= 102 {
    Some(c - 97 + 10)
  } else {
    None
  }
}

///| 解析 `&HAABBGGRR` / `&HBBGGRR`，返回 (ARGB, alpha 0-255)。
fn parse_ass_color(s : String) -> (UInt, UInt)? {
  let marker = match s.find("&H") {
    Some(i) => i
    None => return None
  }
  let mut i = marker + 2
  let digits : Array[Int] = []
  while i < s.length() {
    match s.get_char(i) {
      Some(ch) => match hex_value(ch) {
        Some(v) => {
          digits.push(v)
          i += 1
        }
        None => break
      }
      None => break
    }
  }
  if digits.length() != 6 && digits.length() != 8 {
    return None
  }
  let offset = digits.length() - 6
  let alpha = if offset == 2 {
    (digits[0] * 16 + digits[1]).reinterpret_as_uint()
  } else {
    0U
  }
  let argb_alpha = if offset == 2 { alpha } else { 255U }
  let b = (digits[offset] * 16 + digits[offset + 1]).reinterpret_as_uint()
  let g = (digits[offset + 2] * 16 + digits[offset + 3]).reinterpret_as_uint()
  let r = (digits[offset + 4] * 16 + digits[offset + 5]).reinterpret_as_uint()
  Some(((argb_alpha << 24) | (r << 16) | (g << 8) | b, alpha))
}

///| 从 `&H` 后解析颜色标签。
fn parse_color_tag(s : String, start : Int) -> UInt? {
  let mut i = start
  while i < s.length() && s.get_char(i) != Some('\\') {
    i += 1
  }
  match parse_ass_color(s[start:i].to_owned()) {
    Some((argb, _)) => Some(argb)
    None => None
  }
}

///|
fn parse_signed_int64(s : String) -> Int64? {
  let t = s.trim()
  let len = t.length()
  if len == 0 {
    return None
  }
  let mut i = 0
  let mut sign = 1L
  match t.get_char(0) {
    Some('-') => {
      sign = 0L - 1L
      i = 1
    }
    Some('+') => i = 1
    _ => ()
  }
  if i >= len {
    return None
  }
  let mut value = 0L
  while i < len {
    match t.get_char(i) {
      Some(ch) if is_digit(ch) => {
        value = value * 10L + (ch.to_int() - 48).to_int64()
        i += 1
      }
      _ => return None
    }
  }
  Some(sign * value)
}

///| 样式颜色：`&HAABBGGRR`/`&HBBGGRR` 或十进制 BGR（SSA v4，支持有符号 32 位）。
fn parse_style_color(s : String) -> (UInt, UInt)? {
  let t = s.trim()
  if t.length() == 0 {
    return None
  }
  match parse_ass_color(t.to_owned()) {
    Some(v) => Some(v)
    None =>
      match parse_signed_int64(t.to_owned()) {
        Some(v) => {
          let low = ((v % 16777216L) + 16777216L) % 16777216L
          let r = (low % 256L).to_int().reinterpret_as_uint()
          let g = ((low / 256L) % 256L).to_int().reinterpret_as_uint()
          let b = ((low / 65536L) % 256L).to_int().reinterpret_as_uint()
          let argb = (0xFF000000U | (r << 16) | (g << 8)) | b
          Some((argb, 0U))
        }
        None => None
      }
  }
}

///| SSA v4 旧对齐值 → ASS 数字键盘 `\an` 对齐值。
fn legacy_align_to_an(value : Int) -> Int? {
  match value {
    1 => Some(1)
    2 => Some(2)
    3 => Some(3)
    5 => Some(7)
    6 => Some(8)
    7 => Some(9)
    9 => Some(4)
    10 => Some(5)
    11 => Some(6)
    _ => None
  }
}

///| 跳过 `open_index` 处的平衡括号，返回闭合括号后一位（未闭合返回 len）。
fn skip_parens(s : String, open_index : Int) -> Int {
  let len = s.length()
  let mut i = open_index
  let mut depth = 0
  while i < len {
    match s.get_char(i) {
      Some('(') => depth += 1
      Some(')') => {
        depth -= 1
        if depth == 0 {
          return i + 1
        }
      }
      _ => ()
    }
    i += 1
  }
  len
}

///|
fn apply_style_reset(into : AssOverride, style : AssStyle) -> Unit {
  into.font_size = Some(style.font_size)
  into.color_argb = Some(style.color_argb)
  into.opacity = Some(style.opacity)
  into.bold = Some(style.bold)
  into.align = style.align
}

///|
fn parse_override(
  block : String,
  into : AssOverride,
  styles : Map[String, AssStyle],
  base_style : AssStyle,
) -> Unit {
  let len = block.length()
  let mut i = 0
  while i < len {
    if block.get_char(i) != Some('\\') {
      i += 1
      continue
    }
    i += 1
    // \r[StyleName]：重置为指定样式（空或未知回退事件基础样式）。
    if i < len && block.get_char(i) == Some('r') {
      i += 1
      let style_start = i
      while i < len && block.get_char(i) != Some('\\') {
        i += 1
      }
      let requested = block[style_start:i].trim().to_owned()
      let target = if requested == "" {
        base_style
      } else {
        match styles.get(requested) {
          Some(style) => style
          None => base_style
        }
      }
      apply_style_reset(into, target)
      continue
    }
    let name_start = i
    if i < len {
      match block.get_char(i) {
        Some(ch) if is_digit(ch) => i += 1
        _ => ()
      }
    }
    while i < len {
      match block.get_char(i) {
        Some(ch) if (ch >= 'a' && ch <= 'z') || (ch >= 'A' && ch <= 'Z') => i += 1
        _ => break
      }
    }
    let name = block[name_start:i].to_owned()
    if i < len && block.get_char(i) == Some('(') {
      let args_start = i + 1
      let after = skip_parens(block, i)
      if name == "t" {
        i = after
      } else {
        let close = if after > i && after <= len && block.get_char(after - 1) == Some(')') {
          after - 1
        } else {
          len
        }
        let args = if args_start <= close { block[args_start:close].to_owned() } else { "" }
        let nums : Array[Double] = []
        let mut p = 0
        while p < args.length() {
          let (value, next) = parse_number_token(args, p)
          match value {
            Some(v) => nums.push(v)
            None => ()
          }
          if next <= p {
            p += 1
          } else {
            p = next
          }
          while p < args.length() && args.get_char(p) == Some(',') {
            p += 1
          }
        }
        if name == "move" && nums.length() >= 4 {
          into.move_args = Some({
            x1: nums[0].to_int(),
            x2: nums[2].to_int(),
          })
        } else if name == "pos" && nums.length() >= 2 {
          into.pos_args = Some({ y: nums[1].to_int() })
        }
        i = after
      }
    } else if name == "an" ||
      name == "a" ||
      name == "fs" ||
      name == "b" ||
      name == "p" ||
      name == "q" {
      let (value, next) = parse_number_token(block, i)
      match name {
        "an" =>
          match value {
            Some(v) => into.align = Some(v.to_int())
            None => ()
          }
        "a" =>
          match value {
            Some(v) =>
              match legacy_align_to_an(v.to_int()) {
                Some(a) => into.align = Some(a)
                None => ()
              }
            None => ()
          }
        "fs" =>
          match value {
            Some(v) if v > 0.0 => into.font_size = Some(v.to_uint())
            _ => ()
          }
        "b" =>
          match value {
            Some(v) => into.bold = Some(v > 0.0)
            None => ()
          }
        "p" =>
          match value {
            Some(v) if v >= 0.0 => into.drawing_level = v.to_int()
            _ => ()
          }
        "q" =>
          match value {
            Some(v) if v >= 0.0 && v <= 3.0 => into.wrap_style = Some(v.to_int())
            _ => ()
          }
        _ => ()
      }
      i = next
    } else if name == "c" || name == "1c" || name == "3c" || name == "4c" {
      while i < len && block.get_char(i) == Some(' ') {
        i += 1
      }
      match parse_color_tag(block, i) {
        Some(argb) => if name != "3c" && name != "4c" { into.color_argb = Some(argb) }
        None => ()
      }
      while i < len && block.get_char(i) != Some('\\') {
        i += 1
      }
    } else if name == "alpha" || name == "1a" || name == "3a" || name == "4a" {
      while i < len && block.get_char(i) == Some(' ') {
        i += 1
      }
      let mut digits = i
      if digits < len && block.get_char(digits) == Some('&') {
        digits += 1
      }
      if digits < len &&
        (block.get_char(digits) == Some('H') || block.get_char(digits) == Some('h')) {
        digits += 1
      }
      let hi = if digits < len { hex_value(block.get_char(digits).unwrap()) } else { None }
      let lo = if digits + 1 < len {
        hex_value(block.get_char(digits + 1).unwrap())
      } else {
        None
      }
      match (hi, lo) {
        (Some(h), Some(l)) =>
          if name == "alpha" || name == "1a" {
            let alpha = (h * 16 + l).reinterpret_as_uint()
            into.opacity = Some(100U - (alpha * 100U + 127U) / 255U)
          }
        _ => ()
      }
      while i < len && block.get_char(i) != Some('\\') {
        i += 1
      }
    } else if name == "fn" {
      let mut j = i
      while j < len && block.get_char(j) != Some('\\') {
        j += 1
      }
      // 字体名暂不进入标准语义；原始事件行已保留。
      i = j
    } else {
      // 未知标签：跳过到下一个反斜杠
      while i < len && block.get_char(i) != Some('\\') {
        i += 1
      }
    }
  }
}

///|
fn ass_unescape_text(text : String, wrap_style : Int) -> String {
  let sb = StringBuilder()
  let len = text.length()
  let mut i = 0
  while i < len {
    match text.get_char(i) {
      Some('\\') =>
        if i + 1 < len {
          match text.get_char(i + 1) {
            Some('N') => {
              sb.write_char('\n')
              i += 2
            }
            Some('n') => {
              if wrap_style == 2 {
                sb.write_char('\n')
              } else {
                sb.write_char(' ')
              }
              i += 2
            }
            Some('h') => {
              sb.write_char(' ')
              i += 2
            }
            Some('{') => {
              sb.write_char('{')
              i += 2
            }
            Some('}') => {
              sb.write_char('}')
              i += 2
            }
            Some('\\') => {
              sb.write_char('\\')
              i += 2
            }
            Some(other) => {
              sb.write_char('\\')
              sb.write_char(other)
              i += 2
            }
            None => i += 1
          }
        } else {
          i += 1
        }
      Some(ch) if ch.to_int() == 0x200B => i += 1
      Some(ch) => {
        sb.write_char(ch)
        i += 1
      }
      None => i += 1
    }
  }
  sb.to_string()
}

///|
fn split_event_text(
  text : String,
  styles : Map[String, AssStyle],
  base_style : AssStyle,
  script_wrap_style : Int,
) -> (AssOverride, String) {
  let ov = empty_override()
  let mut snapshot : AssOverride? = None
  let sb = StringBuilder()
  let len = text.length()
  let mut i = 0
  while i < len {
    if text.get_char(i) == Some('\\') && i + 1 < len {
      match text.get_char(i + 1) {
        Some('{') | Some('}') | Some('N') | Some('n') | Some('h') | Some('\\') => {
          if ov.drawing_level <= 0 {
            if snapshot is None {
              snapshot = Some(copy_override(ov))
            }
            sb.write_char('\\')
            sb.write_char(text.get_char(i + 1).unwrap())
          }
          i += 2
        }
        _ => {
          if ov.drawing_level <= 0 {
            if snapshot is None {
              snapshot = Some(copy_override(ov))
            }
            sb.write_char('\\')
          }
          i += 1
        }
      }
    } else if text.get_char(i) == Some('{') {
      let mut j = i + 1
      while j < len && text.get_char(j) != Some('}') {
        j += 1
      }
      if j < len {
        parse_override(text[i + 1:j].to_owned(), ov, styles, base_style)
        i = j + 1
      } else {
        if ov.drawing_level <= 0 {
          if snapshot is None {
            snapshot = Some(copy_override(ov))
          }
          sb.write_char('{')
        }
        i += 1
      }
    } else {
      if ov.drawing_level <= 0 {
        if snapshot is None {
          snapshot = Some(copy_override(ov))
        }
        match text.get_char(i) {
          Some(ch) => sb.write_char(ch)
          None => ()
        }
      }
      i += 1
    }
  }
  let effective_wrap = match ov.wrap_style {
    Some(q) => q
    None => script_wrap_style
  }
  let effective = match snapshot {
    Some(s) => s
    None => ov
  }
  (effective, ass_unescape_text(sb.to_string(), effective_wrap))
}

///|
fn infer_placement(
  ov : AssOverride,
  style_name : String,
  play_res_y : Int,
) -> @v3.Placement {
  match ov.move_args {
    Some(mv) =>
      if mv.x1 > mv.x2 {
        return @v3.Placement::PLACEMENT_SCROLL_RTL
      } else if mv.x1 < mv.x2 {
        return @v3.Placement::PLACEMENT_SCROLL_LTR
      }
    None => ()
  }
  match ov.pos_args {
    Some(pos) => {
      match ov.align {
        Some(a) if a >= 1 && a <= 3 => return @v3.Placement::PLACEMENT_BOTTOM
        Some(a) if a == 8 || a == 9 => return @v3.Placement::PLACEMENT_TOP
        _ => ()
      }
      if pos.y > play_res_y / 2 {
        return @v3.Placement::PLACEMENT_BOTTOM
      }
      return @v3.Placement::PLACEMENT_TOP
    }
    None => ()
  }
  match ov.align {
    Some(a) => {
      if a >= 1 && a <= 3 {
        return @v3.Placement::PLACEMENT_BOTTOM
      }
      if a >= 4 && a <= 9 {
        return @v3.Placement::PLACEMENT_TOP
      }
    }
    None => ()
  }
  let upper = style_name.to_upper()
  if upper.contains("BTM") || upper.contains("BOTTOM") {
    @v3.Placement::PLACEMENT_BOTTOM
  } else if upper.contains("L2R") {
    @v3.Placement::PLACEMENT_SCROLL_LTR
  } else if upper.contains("TOP") {
    @v3.Placement::PLACEMENT_TOP
  } else {
    @v3.Placement::PLACEMENT_SCROLL_RTL
  }
}

///|
fn field_index(fields : Array[String], name : String, default : Int) -> Int {
  for i in 0..<fields.length() {
    if fields[i] == name {
      return i
    }
  }
  default
}

///|
fn field_index_opt(fields : Array[String], name : String) -> Int? {
  for i in 0..<fields.length() {
    if fields[i] == name {
      return Some(i)
    }
  }
  None
}

///|
fn field_index_or(fields : Array[String], name : String, default : Int) -> Int {
  match field_index_opt(fields, name) {
    Some(i) => i
    None => default
  }
}

///|
fn parse_style(
  line : String,
  format : Array[String],
  legacy : Bool,
) -> (String, AssStyle)? {
  let fields : Array[String] = []
  let text = line["Style:".length():].trim().to_owned()
  let mut start = 0
  for i in 0..<text.length() {
    if text.get_char(i) == Some(',') {
      fields.push(text[start:i].to_owned())
      start = i + 1
    }
  }
  fields.push(text[start:].to_owned())
  let name_index = field_index_or(format, "name", 0)
  if fields.length() <= name_index {
    return None
  }
  let name = fields[name_index].trim().to_owned()
  if name.length() == 0 {
    return None
  }
  let font_index = field_index_or(format, "fontsize", 2)
  let font_size = if font_index < fields.length() {
    match parse_uint_str(fields[font_index].trim().to_owned()) {
      Some(v) if v > 0U => v
      _ => 25U
    }
  } else {
    25U
  }
  let primary_index = field_index_or(format, "primarycolour", 3)
  let (color_argb, color_alpha) = if primary_index < fields.length() {
    match parse_style_color(fields[primary_index]) {
      Some((argb, a)) => (argb, a)
      None => (0xFFFFFFFFU, 255U)
    }
  } else {
    (0xFFFFFFFFU, 255U)
  }
  let alpha_field : UInt? = match field_index_opt(format, "alphalevel") {
    Some(ai) =>
      if ai < fields.length() {
        match parse_uint_str(fields[ai].trim().to_owned()) {
          Some(v) => Some(if v > 255U { 255U } else { v })
          None => None
        }
      } else {
        None
      }
    None =>
      if format.is_empty() && legacy && 16 < fields.length() {
        match parse_uint_str(fields[16].trim().to_owned()) {
          Some(v) => Some(if v > 255U { 255U } else { v })
          None => None
        }
      } else {
        None
      }
  }
  let alpha = match alpha_field {
    Some(a) => a
    None => color_alpha
  }
  let opacity = 100U - (alpha * 100U + 127U) / 255U
  let bold_index = field_index_or(format, "bold", 7)
  let bold = if bold_index < fields.length() {
    let b = fields[bold_index].trim()
    b == "1" || b == "-1"
  } else {
    false
  }
  let align_index : Int? = match field_index_opt(format, "alignment") {
    Some(i) => Some(i)
    None =>
      if format.is_empty() {
        Some(if legacy { 12 } else { 18 })
      } else {
        None
      }
  }
  let align : Int? = match align_index {
    Some(ai) =>
      if ai < fields.length() {
        match parse_uint_str(fields[ai].trim().to_owned()) {
          Some(v) =>
            if legacy {
              legacy_align_to_an(v.reinterpret_as_int())
            } else if v >= 1U && v <= 9U {
              Some(v.reinterpret_as_int())
            } else {
              None
            }
          None => None
        }
      } else {
        None
      }
    None => None
  }
  Some((name, {
    font_size,
    color_argb: (color_argb & 0x00FFFFFFU) | 0xFF000000U,
    opacity,
    bold,
    align,
  }))
}

///|
fn build_record(
  idp : &@identity.RecordIdProvider,
  text : String,
  placement : @v3.Placement,
  start_ms : UInt,
  size_px : UInt,
  color_argb : UInt,
  opacity : UInt,
  bold : Bool,
  author : @v3.Author?,
) -> @v3.DanmakuRecord {
  let data : @v3.Danmaku = {
    time: Some({ position_ms: start_ms, duration_ms: None }),
    author,
    classification: None,
    appearance: Some({
      placement,
      font: Some({
        size_px: Some(size_px),
        color_argb: Some(color_argb),
        opacity: Some(opacity),
        bold: Some(bold),
        gradient: None,
      }),
    }),
    content: Some({ body: @v3.DanmakuContent_Body::Text(text) }),
    send_time: None,
  }
  {
    id: idp.new_record_id(),
    data: Some(data),
    content_digest: Some(@digest.semantic_digest(data)),
  }
}

///| 解析可见 ASS（无 raw 时使用）。
pub fn parse_visible_ass(
  text : String,
  bytes : Bytes,
  idp : &@identity.RecordIdProvider,
  fallback_options : AssOptions,
) -> @v3.DanmakuBundle raise {
  let styles : Map[String, AssStyle] = Map([])
  let events : Array[(String, String, String, String, String, String)] = []
  let mut play_res_x = fallback_options.play_res_x
  let mut play_res_y = fallback_options.play_res_y
  let mut script_wrap_style = 0
  let mut section = ""
  let event_format : Array[String] = []
  let style_format : Array[String] = []
  for raw_line in text.split("\n") {
    let line = raw_line.trim().to_owned()
    if line.length() == 0 {
      continue
    }
    if line.has_prefix("[") && line.has_suffix("]") {
      section = line[1:line.length() - 1].to_lower().to_owned()
      style_format.clear()
      continue
    }
    if section == "script info" {
      if line.has_prefix("PlayResX:") {
        match parse_uint_str(line["PlayResX:".length():].trim().to_owned()) {
          Some(v) => play_res_x = v.reinterpret_as_int()
          None => ()
        }
      } else if line.has_prefix("PlayResY:") {
        match parse_uint_str(line["PlayResY:".length():].trim().to_owned()) {
          Some(v) => play_res_y = v.reinterpret_as_int()
          None => ()
        }
      } else if line.has_prefix("WrapStyle:") {
        match parse_uint_str(line["WrapStyle:".length():].trim().to_owned()) {
          Some(v) if v <= 3U => script_wrap_style = v.reinterpret_as_int()
          _ => ()
        }
      }
    } else if section == "v4+ styles" || section == "v4 styles" {
      let legacy = section == "v4 styles"
      if line.has_prefix("Format:") {
        style_format.clear()
        for field in line["Format:".length():].split(",") {
          style_format.push(field.trim().to_lower().to_owned())
        }
      } else if line.has_prefix("Style:") {
        match parse_style(line, style_format, legacy) {
          Some((name, style)) => styles[name] = style
          None => ()
        }
      }
    } else if section == "events" {
      if line.has_prefix("Format:") {
        event_format.clear()
        for field in line["Format:".length():].split(",") {
          event_format.push(field.trim().to_lower().to_owned())
        }
      } else if line.has_prefix("Dialogue:") || line.has_prefix("Comment:") {
        let is_comment = line.has_prefix("Comment:")
        let prefix_len = if is_comment { "Comment:".length() } else { "Dialogue:".length() }
        let body = line[prefix_len:].to_owned()
        let fields : Array[String] = []
        let mut start = 0
        for i in 0..<body.length() {
          if body.get_char(i) == Some(',') && fields.length() < 9 {
            fields.push(body[start:i].to_owned())
            start = i + 1
          }
        }
        fields.push(body[start:].to_owned())
        let start_index = field_index(event_format, "start", 1)
        let end_index = field_index(event_format, "end", 2)
        let style_index = field_index(event_format, "style", 3)
        let name_index = field_index(event_format, "name", 4)
        let text_index = field_index(event_format, "text", 9)
        if fields.length() <= text_index {
          continue
        }
        let style_name = fields[style_index].trim().to_owned()
        let name = fields[name_index].trim().to_owned()
        let mut text_part = fields[text_index]
        // 文本字段可能包含后续逗号：重新按 text_index 切分
        if text_index < 9 {
          let all_fields : Array[String] = []
          let mut s0 = 0
          let mut seen = 0
          for i in 0..<body.length() {
            if body.get_char(i) == Some(',') && seen < text_index {
              all_fields.push(body[s0:i].to_owned())
              s0 = i + 1
              seen += 1
            }
          }
          all_fields.push(body[s0:].to_owned())
          if all_fields.length() > text_index {
            text_part = all_fields[text_index]
          }
        }
        events.push((fields[start_index], fields[end_index], style_name, name, text_part, line))
        ignore(is_comment)
      }
    }
  }
  if events.length() == 0 {
    raise @adapter_api.AdapterError::MalformedInput("ASS 中没有可解析的 Dialogue/Comment")
  }
  let records : Array[@v3.DanmakuRecord] = []
  let origins : Array[@v3.OriginRecord] = []
  let links : Array[@v3.OriginLink] = []
  let origin_tracker = @identity.DigestOriginTracker::new()
  for (start_text, _end_text, style_name, author_name, event_text, raw_line) in events {
    let start_ms = match parse_ass_time_ms(start_text) {
      Some(v) => v
      None => continue
    }
    let style = match styles.get(style_name) {
      Some(s) => s
      None => {
        font_size: fallback_options.base_font_size,
        color_argb: 0xFFFFFFFFU,
        opacity: 100U,
        bold: fallback_options.bold,
        align: None,
      }
    }
    let (ov, visible_text) = split_event_text(event_text, styles, style, script_wrap_style)
    if visible_text.trim().length() == 0 {
      continue
    }
    let size_px = match ov.font_size {
      Some(v) => v
      None => style.font_size
    }
    let color_argb = match ov.color_argb {
      Some(v) => v
      None => style.color_argb
    }
    let opacity = match ov.opacity {
      Some(v) => v
      None => style.opacity
    }
    let bold = match ov.bold {
      Some(v) => v
      None => style.bold
    }
    let placement = infer_placement(ov, style_name, play_res_y)
    let author : @v3.Author? = if author_name.length() > 0 {
      Some(@v3.Author::{
        id: Some(@v3.Identifier::{ domain: ASS_PLATFORM, id: author_name }),
      })
    } else {
      None
    }
    let record = build_record(
      idp, visible_text, placement, start_ms, size_px, color_argb, opacity, bold, author,
    )
    let origin_id = @identity.origin_id_v1(
      ASS_PLATFORM,
      danmaku_id=origin_tracker.next_fallback_danmaku_id(
        record.content_digest.unwrap(),
      ),
    )
    origins.push({
      id: origin_id,
      meta_index: 0U,
      source_danmaku: None,
      source_author: None,
      fidelity: None,
      imported_at_ms: None,
      extensions: [
        { payload_type: "ass.raw", data: @utf8.encode(raw_line) },
      ],
      platform_id: "",
    })
    links.push({
      record_id: record.id,
      origins: [{ origin_id, locator: None, raw: None }],
    })
    records.push(record)
  }
  ignore(play_res_x)
  let batch : @v3.DanmakuBundle = {
    records,
    origins,
    origin_links: links,
    attachments: [{ sha256: Bytes::from_array(@crypto.sha256(bytes)), data: bytes }],
    preservation: Some({
      field_losses: [
        { field_path: "source_danmaku", reason: "ASS 可见行不携带原始弹幕 ID" },
        { field_path: "send_time", reason: "ASS 事件时间不是发送墙钟时间" },
      ],
      note: Some("从 ASS 可见 Dialogue/Comment 解析；有内嵌 raw 时优先 raw"),
    }),
    weight_signals: [],
    relations: [],
    merge_groups: [],
    header: None,
    dedupe_report: None,
    origin_metas: [
      {
        platform: ASS_PLATFORM,
        format: ASS_FORMAT,
        source_media: None,
        adapter_id: ASS_ADAPTER_ID,
        adapter_version: ASS_ADAPTER_VERSION,
        default_fidelity: Some({
          byte_fidelity: @v3.FIDELITY_EXACT_BYTE,
          semantic_fidelity: @v3.FIDELITY_PARTIAL,
          note: Some("从 ASS 可见行解析，原始 ID/发送时间/高级弹幕不可恢复"),
        }),
        extensions: [],
      },
    ],
  }
  batch
}
