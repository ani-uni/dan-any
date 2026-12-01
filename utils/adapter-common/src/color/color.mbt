// 颜色工具：各平台适配器反复实现的 RGB/ARGB 与 hex 转换、渐变色标构造。
//
// 收拢前 `rgb_to_argb` / `rgb_of` 在 6+ 包、`rgb_value_to_argb` 在 4 包、
// `format_hex_color` 在 3 包各写一份（字节级一致）。渐变色标是 2026-12-01
// 标准模型 D9 新增 TextGradient 后的统一构造入口。

///|
/// 不透明 alpha 掩码
pub const OPAQUE_ALPHA : UInt32 = 4278190080U // 0xFF000000

///|
/// RGB888 最大值
pub const RGB_MAX : UInt32 = 16777215U // 0xFFFFFF

///|
/// 24 位 RGB → 不透明 ARGB（补 0xFF alpha）
pub fn rgb_to_argb(rgb : UInt32) -> UInt32 {
  OPAQUE_ALPHA | (rgb & RGB_MAX)
}

///|
/// 有符号整数 RGB → ARGB（先掩码再补 alpha；平台原值多为非负）
pub fn rgb_value_to_argb(rgb : Int64) -> UInt32 {
  rgb_to_argb((rgb & 16777215L).to_uint())
}

///|
/// ARGB → RGB888（丢弃 alpha）
pub fn argb_to_rgb(argb : UInt32) -> UInt32 {
  argb & RGB_MAX
}

///|
/// 0xRRGGBB → `#RRGGBB`（恒 6 位大写 hex，含 `#`）
pub fn rgb_to_hex(rgb : UInt32) -> String {
  format_hex((rgb & RGB_MAX), true)
}

///|
/// 0xAARRGGBB → `#RRGGBB`（丢弃 alpha）
pub fn argb_to_hex(argb : UInt32) -> String {
  rgb_to_hex(argb_to_rgb(argb))
}

///|
/// 数值 → 6 位 hex；`with_hash` 决定是否带 `#` 前缀（iqiyi 等平台不要前缀）。
pub fn format_hex(color : UInt32, with_hash : Bool) -> String {
  let digits = "0123456789ABCDEF"
  let mut out = if with_hash { "#" } else { "" }
  for shift in [20, 16, 12, 8, 4, 0] {
    out = out + digits.get_char(((color >> shift) & 0xF).reinterpret_as_int()).unwrap().to_string()
  }
  out
}

///|
/// `0xRRGGBB` / `#RRGGBB` / `RRGGBB` 文本 → RGB（大小写兼容；`0xRRGGBBAA`
/// 形式拒绝，避免误吞 ARGB）。
pub fn parse_rgb_hex(s : String) -> UInt32? {
  let t = s.trim().to_owned()
  let body = if t.has_prefix("0x") || t.has_prefix("0X") {
    t[2:].to_owned()
  } else if t.has_prefix("#") {
    t[1:].to_owned()
  } else {
    t
  }
  if body.length() != 6 {
    return None
  }
  let mut v : UInt32 = 0U
  for i in 0..<6 {
    let c = body.get_char(i).unwrap()
    let d : UInt32 = if c >= '0' && c <= '9' {
      (c.to_int() - 48).reinterpret_as_uint()
    } else if c >= 'a' && c <= 'f' {
      (c.to_int() - 87).reinterpret_as_uint()
    } else if c >= 'A' && c <= 'F' {
      (c.to_int() - 55).reinterpret_as_uint()
    } else {
      return None
    }
    v = v * 16U + d
  }
  Some(v)
}

///|
/// 构造两色渐变（起止色，等距分布）；`color_argb` 取首色作为回退。
pub fn gradient_two(start_argb : UInt32, end_argb : UInt32) -> @v3.TextGradient {
  @v3.TextGradient::{
    stops: [
      @v3.ColorStop::{ color_argb: start_argb, position_permille: None },
      @v3.ColorStop::{ color_argb: end_argb, position_permille: None },
    ],
    angle_deg: None,
  }
}

///|
/// N 色等距渐变（至少 2 个色标；不足时返回 None）。
pub fn gradient_even(colors : Array[UInt32]) -> @v3.TextGradient? {
  if colors.length() < 2 {
    return None
  }
  let stops : Array[@v3.ColorStop] = []
  for c in colors {
    stops.push(@v3.ColorStop::{ color_argb: c, position_permille: None })
  }
  Some(@v3.TextGradient::{ stops, angle_deg: None })
}
