// ASS 布局模型、默认配置与 protobuf / CLI 参数解码。

///| 文本宽度测量回调：一行文本、字号（px）、是否粗体 → 像素宽度。
pub type WidthMeasure = (String, UInt, Bool) -> Int

///| ASS 生成配置。
pub(all) struct AssOptions {
  play_res_x : Int
  play_res_y : Int
  font_name : String
  base_font_size : UInt
  scroll_time_ms : UInt
  fix_time_ms : UInt
  bottom_reserve_px : Int
  max_delay_ms : UInt
  width_scale : Double
  include_raw : Bool
  outline : Double
  shadow : Double
  bold : Bool
  opacity : UInt
  line_gap : Double
  side_margin : Double
  drop_overflow : Bool
  font_size_mode : @v3.AssFontSizeMode
  override_opacity : Bool
  override_bold : Bool
  scroll_area : Double
  top_area : Double?
  bottom_ignore_reserve : Bool
  reference_height : UInt?
  reference_height_applied : Bool
}

///|
pub fn AssOptions::default() -> Self {
  {
    play_res_x: 1920,
    play_res_y: 1080,
    font_name: "SimHei",
    base_font_size: 25U,
    scroll_time_ms: 8000U,
    fix_time_ms: 4000U,
    bottom_reserve_px: 60,
    max_delay_ms: 2000U,
    width_scale: 1.0,
    include_raw: true,
    outline: 2.0,
    shadow: 0.0,
    bold: false,
    opacity: 100U,
    line_gap: 0.0,
    side_margin: 0.0,
    drop_overflow: false,
    font_size_mode: @v3.AssFontSizeMode::ASS_FONT_SIZE_MODE_FALLBACK,
    override_opacity: false,
    override_bold: false,
    scroll_area: 1.0,
    top_area: None,
    bottom_ignore_reserve: false,
    reference_height: None,
    reference_height_applied: false,
  }
}

///|
fn clamp_opacity(v : UInt) -> UInt {
  if v > 100U {
    100U
  } else {
    v
  }
}

///|
fn non_negative(v : Double) -> Double {
  if v.is_nan() || v.is_inf() || v < 0.0 {
    0.0
  } else {
    v
  }
}

///|
fn positive_double(v : Double, fallback : Double) -> Double {
  if v.is_nan() || v.is_inf() || v <= 0.0 {
    fallback
  } else {
    v
  }
}

///|
fn clamp_scroll_area(v : Double, fallback : Double) -> Double {
  let positive = positive_double(v, fallback)
  if positive > 1.0 {
    1.0
  } else {
    positive
  }
}

///| 清理 ASS 字体名中的字段分隔符与控制换行。
fn sanitize_ass_font_name(name : String) -> String {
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

///| 将对话文本中的 ASCII 控制字符替换为空格，保留换行作为 ASS 行分隔。
fn sanitize_ass_text(text : String) -> String {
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
fn scale_to_3_decimals(value : Double, scale : Double) -> Double {
  let scaled = non_negative(value) * scale
  let rounded = ((scaled * 1000.0).round()) / 1000.0
  if rounded < 0.0 {
    0.0
  } else {
    rounded
  }
}

///| 按 reference_height 缩放导出尺寸参数；已缩放配置保持幂等。
fn resolve_ass_options(options : AssOptions) -> AssOptions {
  let should_scale = match options.reference_height {
    Some(ref_h) => ref_h > 0U && !options.reference_height_applied
    None => false
  }
  if !should_scale {
    return options
  }
  let ref_h = options.reference_height.unwrap()
  let scale = options.play_res_y.to_double() / ref_h.to_double()
  let font_scaled = (options.base_font_size.to_double() * scale).round()
  let base_font_size = if font_scaled < 1.0 { 1U } else { font_scaled.to_uint() }
  let bottom_scaled = (options.bottom_reserve_px.to_double() * scale).round()
  let bottom_reserve_px = if bottom_scaled < 0.0 { 0 } else { bottom_scaled.to_int() }
  {
    ..options,
    font_name: sanitize_ass_font_name(options.font_name),
    base_font_size,
    bottom_reserve_px,
    outline: scale_to_3_decimals(options.outline, scale),
    shadow: scale_to_3_decimals(options.shadow, scale),
    line_gap: scale_to_3_decimals(options.line_gap, scale),
    side_margin: scale_to_3_decimals(options.side_margin, scale),
    reference_height_applied: true,
  }
}

///|
/// 将 protobuf AssOptions 叠加到基础配置上；未设置的 optional 字段沿用 base。
pub fn AssOptions::merge_proto(
  base : AssOptions,
  proto : @v3.AssOptions,
) -> AssOptions {
  let play_res_x = match proto.play_res_x {
    Some(v) if v > 0 => v
    _ => base.play_res_x
  }
  let play_res_y = match proto.play_res_y {
    Some(v) if v > 0 => v
    _ => base.play_res_y
  }
  let font_name = match proto.font_name {
    Some(v) if v.trim().length() > 0 => sanitize_ass_font_name(v)
    _ => sanitize_ass_font_name(base.font_name)
  }
  let base_font_size = match proto.base_font_size {
    Some(v) if v > 0U => v
    _ => base.base_font_size
  }
  let scroll_time_ms = match proto.scroll_time_ms {
    Some(v) if v > 0U => v
    _ => base.scroll_time_ms
  }
  let fix_time_ms = match proto.fix_time_ms {
    Some(v) if v > 0U => v
    _ => base.fix_time_ms
  }
  let bottom_reserve_px = match proto.bottom_reserve_px {
    Some(v) if v >= 0 => v
    _ => base.bottom_reserve_px
  }
  let max_delay_ms = match proto.max_delay_ms {
    Some(v) => v
    None => base.max_delay_ms
  }
  let width_scale = match proto.width_scale {
    Some(v) => positive_double(v, base.width_scale)
    None => base.width_scale
  }
  let include_raw = match proto.include_raw {
    Some(v) => v
    None => base.include_raw
  }
  let outline = match proto.outline {
    Some(v) => non_negative(v)
    None => base.outline
  }
  let shadow = match proto.shadow {
    Some(v) => non_negative(v)
    None => base.shadow
  }
  let bold = match proto.bold {
    Some(v) => v
    None => base.bold
  }
  let opacity = match proto.opacity {
    Some(v) => clamp_opacity(v)
    None => base.opacity
  }
  let line_gap = match proto.line_gap {
    Some(v) => non_negative(v)
    None => base.line_gap
  }
  let side_margin = match proto.side_margin {
    Some(v) => non_negative(v)
    None => base.side_margin
  }
  let drop_overflow = match proto.drop_overflow {
    Some(v) => v
    None => base.drop_overflow
  }
  let font_size_mode = match proto.font_size_mode {
    Some(v) =>
      match v {
        @v3.AssFontSizeMode::ASS_FONT_SIZE_MODE_OVERRIDE => v
        @v3.AssFontSizeMode::ASS_FONT_SIZE_MODE_SCALE => v
        _ => @v3.AssFontSizeMode::ASS_FONT_SIZE_MODE_FALLBACK
      }
    None => base.font_size_mode
  }
  let override_opacity = match proto.override_opacity {
    Some(v) => v
    None => base.override_opacity
  }
  let override_bold = match proto.override_bold {
    Some(v) => v
    None => base.override_bold
  }
  let scroll_area = match proto.scroll_area {
    Some(v) => clamp_scroll_area(v, base.scroll_area)
    None => base.scroll_area
  }
  let top_area = match proto.top_area {
    Some(v) => Some(clamp_scroll_area(v, scroll_area))
    None => base.top_area
  }
  let bottom_ignore_reserve = match proto.bottom_ignore_reserve {
    Some(v) => v
    None => base.bottom_ignore_reserve
  }
  let reference_height = match proto.reference_height {
    Some(v) => Some(v)
    None => base.reference_height
  }
  let reference_height_applied = match proto.reference_height {
    None => base.reference_height_applied
    Some(v) => base.reference_height_applied && base.reference_height == Some(v)
  }
  resolve_ass_options({
    play_res_x,
    play_res_y,
    font_name,
    base_font_size,
    scroll_time_ms,
    fix_time_ms,
    bottom_reserve_px,
    max_delay_ms,
    width_scale,
    include_raw,
    outline,
    shadow,
    bold,
    opacity,
    line_gap,
    side_margin,
    drop_overflow,
    font_size_mode,
    override_opacity,
    override_bold,
    scroll_area,
    top_area,
    bottom_ignore_reserve,
    reference_height,
    reference_height_applied,
  })
}

///|
pub fn AssOptions::from_proto(proto : @v3.AssOptions) -> AssOptions {
  AssOptions::merge_proto(AssOptions::default(), proto)
}

///|
/// 从编码后的 dan_any.v3.AssOptions 字节叠加配置；空字节原样返回 base。
pub fn AssOptions::from_bytes(
  bytes : Bytes,
  base~ : AssOptions = AssOptions::default(),
) -> AssOptions raise {
  if bytes.length() == 0 {
    return base
  }
  let proto = try @v3.AssOptions::read(@lib.BytesReader::from_bytes(bytes)) catch {
    e => raise @adapter_api.AdapterError::MalformedInput("AssOptions 解码失败: \{e}")
  }
  AssOptions::merge_proto(base, proto)
}

///|
fn parse_param_double(key : String, raw : String) -> Double raise {
  let parsed = try @jsonlib.parse(raw.trim().to_owned()) catch {
    _ => raise @adapter_api.AdapterError::MalformedInput("无效数字参数 \{key}=\{raw}")
  }
  match parsed {
    @jsonlib.Json::Number(n, ..) if !n.is_nan() && !n.is_inf() => n
    _ => raise @adapter_api.AdapterError::MalformedInput("无效数字参数 \{key}=\{raw}")
  }
}

///|
fn parse_param_int(key : String, raw : String) -> Int raise {
  let n = parse_param_double(key, raw)
  if n.floor() != n || n < -2147483648.0 || n > 2147483647.0 {
    raise @adapter_api.AdapterError::MalformedInput("无效整数参数 \{key}=\{raw}")
  }
  n.to_int()
}

///|
fn parse_param_uint(key : String, raw : String) -> UInt raise {
  let n = parse_param_double(key, raw)
  if n.floor() != n || n < 0.0 || n > 4294967295.0 {
    raise @adapter_api.AdapterError::MalformedInput("无效无符号整数参数 \{key}=\{raw}")
  }
  n.to_int64().to_uint()
}

///|
fn parse_param_bool(key : String, raw : String) -> Bool raise {
  match raw.trim().to_owned().to_lower() {
    "true" | "1" | "yes" | "on" => true
    "false" | "0" | "no" | "off" => false
    _ => raise @adapter_api.AdapterError::MalformedInput("无效布尔参数 \{key}=\{raw}")
  }
}

///|
fn parse_font_size_mode(key : String, raw : String) -> @v3.AssFontSizeMode raise {
  match raw.trim().to_owned().to_lower() {
    "fallback" | "0" => @v3.AssFontSizeMode::ASS_FONT_SIZE_MODE_FALLBACK
    "override" | "1" => @v3.AssFontSizeMode::ASS_FONT_SIZE_MODE_OVERRIDE
    "scale" | "2" => @v3.AssFontSizeMode::ASS_FONT_SIZE_MODE_SCALE
    _ => raise @adapter_api.AdapterError::MalformedInput("无效字号模式 \{key}=\{raw}")
  }
}

///|
/// 将 CLI 键值对叠加到可选原始 AssOptions 字节并重新编码为 protobuf 二进制。
pub fn encode_ass_params(
  base_bytes : Bytes,
  params : Array[(String, String)],
) -> Bytes raise {
  let proto = if base_bytes.length() == 0 {
    @v3.AssOptions::default()
  } else {
    try @v3.AssOptions::read(@lib.BytesReader::from_bytes(base_bytes)) catch {
      e => raise @adapter_api.AdapterError::MalformedInput("AssOptions 解码失败: \{e}")
    }
  }
  for pair in params {
    let (key, value) = pair
    match key {
      "play_res_x" => proto.play_res_x = Some(parse_param_int(key, value))
      "play_res_y" => proto.play_res_y = Some(parse_param_int(key, value))
      "font_name" => proto.font_name = Some(value)
      "base_font_size" => proto.base_font_size = Some(parse_param_uint(key, value))
      "scroll_time_ms" => proto.scroll_time_ms = Some(parse_param_uint(key, value))
      "fix_time_ms" => proto.fix_time_ms = Some(parse_param_uint(key, value))
      "bottom_reserve_px" => proto.bottom_reserve_px = Some(parse_param_int(key, value))
      "max_delay_ms" => proto.max_delay_ms = Some(parse_param_uint(key, value))
      "width_scale" => proto.width_scale = Some(parse_param_double(key, value))
      "include_raw" => proto.include_raw = Some(parse_param_bool(key, value))
      "outline" => proto.outline = Some(parse_param_double(key, value))
      "shadow" => proto.shadow = Some(parse_param_double(key, value))
      "bold" => proto.bold = Some(parse_param_bool(key, value))
      "opacity" => proto.opacity = Some(parse_param_uint(key, value))
      "line_gap" => proto.line_gap = Some(parse_param_double(key, value))
      "side_margin" => proto.side_margin = Some(parse_param_double(key, value))
      "drop_overflow" => proto.drop_overflow = Some(parse_param_bool(key, value))
      "font_size_mode" => proto.font_size_mode = Some(parse_font_size_mode(key, value))
      "override_opacity" => proto.override_opacity = Some(parse_param_bool(key, value))
      "override_bold" => proto.override_bold = Some(parse_param_bool(key, value))
      "scroll_area" => proto.scroll_area = Some(parse_param_double(key, value))
      "top_area" => proto.top_area = Some(parse_param_double(key, value))
      "bottom_ignore_reserve" =>
        proto.bottom_ignore_reserve = Some(parse_param_bool(key, value))
      "reference_height" => proto.reference_height = Some(parse_param_uint(key, value))
      _ => raise @adapter_api.AdapterError::MalformedInput("未知 ASS 参数: \{key}")
    }
  }
  let buf : @buffer.Buffer = Buffer()
  proto.write(buf)
  buf.to_bytes()
}

///| 待布局的一条可见弹幕。
pub(all) struct AssItem {
  text : String
  placement : @v3.Placement
  size_px : UInt
  color_argb : UInt
  opacity : UInt
  bold : Bool
  position_ms : UInt
  order : Int
}

///| 布局结果：滚动弹幕以左上角（\an7）为基准，固定弹幕以水平中心（top 配合 \an8，top + height 配合 \an2）为基准。
pub(all) struct AssLayoutItem {
  item : AssItem
  width : Int
  height : Int
  start_ms : UInt
  end_ms : UInt
  top : Int
  left : Int
  comment : Bool
}
