// 可见 ASS 解析：Script Info / Styles / Events，覆盖标签与文本反转义。

priv struct AssStyle {
  font_size : UInt
  color_argb : UInt
  opacity : UInt
  bold : Bool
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
    255U
  }
  let b = (digits[offset] * 16 + digits[offset + 1]).reinterpret_as_uint()
  let g = (digits[offset + 2] * 16 + digits[offset + 3]).reinterpret_as_uint()
  let r = (digits[offset + 4] * 16 + digits[offset + 5]).reinterpret_as_uint()
  Some(((alpha << 24) | (r << 16) | (g << 8) | b, alpha))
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
fn parse_override(block : String, into : AssOverride) -> Unit {
  let len = block.length()
  let mut i = 0
  while i < len {
    if block.get_char(i) != Some('\\') {
      i += 1
      continue
    }
    i += 1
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
      let mut end = args_start
      while end < len && block.get_char(end) != Some(')') {
        end += 1
      }
      let args = block[args_start:end].to_owned()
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
      i = if end < len { end + 1 } else { end }
    } else if name == "an" || name == "fs" || name == "b" {
      let (value, next) = parse_number_token(block, i)
      match name {
        "an" =>
          match value {
            Some(v) => into.align = Some(v.to_int())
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
      let mut j = i
      while j < len && block.get_char(j) != Some('&') {
        j += 1
      }
      let hex = if j > i && block.get_char(j) == Some('&') {
        block[i + 1:j].to_owned()
      } else {
        ""
      }
      if hex.length() >= 2 {
        let hi = match hex_value(hex.get_char(0).unwrap()) { Some(v) => v; None => 0 }
        let lo = match hex_value(hex.get_char(1).unwrap()) { Some(v) => v; None => 0 }
        let alpha = (hi * 16 + lo).reinterpret_as_uint()
        if name == "alpha" || name == "1a" {
          into.opacity = Some(100U - (alpha * 100U + 127U) / 255U)
        }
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
fn ass_unescape_text(text : String) -> String {
  let sb = StringBuilder()
  let len = text.length()
  let mut i = 0
  while i < len {
    match text.get_char(i) {
      Some('\\') =>
        if i + 1 < len {
          match text.get_char(i + 1) {
            Some('N') | Some('n') => {
              sb.write_char('\n')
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
fn split_event_text(text : String) -> (AssOverride, String) {
  let ov = empty_override()
  let sb = StringBuilder()
  let len = text.length()
  let mut i = 0
  while i < len {
    if text.get_char(i) == Some('\\') && i + 1 < len {
      match text.get_char(i + 1) {
        Some('{') | Some('}') | Some('N') | Some('n') | Some('h') | Some('\\') => {
          sb.write_char('\\')
          sb.write_char(text.get_char(i + 1).unwrap())
          i += 2
        }
        _ => {
          sb.write_char('\\')
          i += 1
        }
      }
    } else if text.get_char(i) == Some('{') {
      let mut j = i + 1
      while j < len && text.get_char(j) != Some('}') {
        j += 1
      }
      if j < len {
        parse_override(text[i + 1:j].to_owned(), ov)
        i = j + 1
      } else {
        sb.write_char('{')
        i += 1
      }
    } else {
      match text.get_char(i) {
        Some(ch) => sb.write_char(ch)
        None => ()
      }
      i += 1
    }
  }
  (ov, ass_unescape_text(sb.to_string()))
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
      let align = match ov.align {
        Some(a) => a
        None => 7
      }
      if align == 8 || align == 9 || pos.y < play_res_y / 2 {
        return @v3.Placement::PLACEMENT_TOP
      }
      if align == 1 || align == 2 || align == 3 || pos.y > play_res_y / 2 {
        return @v3.Placement::PLACEMENT_BOTTOM
      }
      return @v3.Placement::PLACEMENT_TOP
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
fn parse_style(line : String) -> (String, AssStyle)? {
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
  if fields.length() < 8 {
    return None
  }
  let font_size = match parse_uint_str(fields[2].trim().to_owned()) {
    Some(v) => v
    None => 25U
  }
  let (color_argb, alpha) = match parse_ass_color(fields[3]) {
    Some((argb, alpha)) => (argb, alpha)
    None => (0xFFFFFFFFU, 255U)
  }
  let opacity = 100U - (alpha * 100U + 127U) / 255U
  let bold = fields[7].trim() == "1" || fields[7].trim() == "-1"
  Some((fields[0].trim().to_owned(), {
    font_size,
    color_argb: (color_argb & 0x00FFFFFFU) | 0xFF000000U,
    opacity,
    bold,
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
  let mut section = ""
  let event_format : Array[String] = []
  for raw_line in text.split("\n") {
    let line = raw_line.trim().to_owned()
    if line.length() == 0 {
      continue
    }
    if line.has_prefix("[") && line.has_suffix("]") {
      section = line[1:line.length() - 1].to_lower().to_owned()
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
      }
    } else if section == "v4+ styles" {
      if line.has_prefix("Style:") {
        match parse_style(line) {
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
  let mut index = 0
  for (start_text, _end_text, style_name, author_name, event_text, raw_line) in events {
    let start_ms = match parse_ass_time_ms(start_text) {
      Some(v) => v
      None => continue
    }
    let (ov, visible_text) = split_event_text(event_text)
    if visible_text.trim().length() == 0 {
      continue
    }
    let style = match styles.get(style_name) {
      Some(s) => s
      None => {
        font_size: fallback_options.base_font_size,
        color_argb: 0xFFFFFFFFU,
        opacity: 100U,
        bold: fallback_options.bold,
      }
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
    let origin_id = @identity.origin_id_v1(ASS_PLATFORM, danmaku_id="ass-line:\{index}")
    origins.push({
      id: origin_id,
      platform: ASS_PLATFORM,
      format: ASS_FORMAT,
      source_media: None,
      source_danmaku: None,
      source_author: None,
      adapter_id: ASS_ADAPTER_ID,
      adapter_version: ASS_ADAPTER_VERSION,
      fidelity: Some({
        byte_fidelity: @v3.FIDELITY_EXACT_BYTE,
        semantic_fidelity: @v3.FIDELITY_PARTIAL,
        note: Some("从 ASS 可见行解析，原始 ID/发送时间/高级弹幕不可恢复"),
      }),
      imported_at_ms: None,
      extensions: [
        {
          platform: ASS_PLATFORM,
          payload_type: "ass.raw",
          version: 1U,
          data: @utf8.encode(raw_line),
        },
      ],
    })
    links.push({
      record_id: record.id,
      origins: [{ origin_id, locator: None, raw: None }],
    })
    records.push(record)
    index += 1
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
    dedupe_report: None
  }
  batch
}
