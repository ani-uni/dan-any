// 文本宽度：可复现的 Unicode 估算；宿主可注入 WidthMeasure 覆盖。

///| 零宽/组合字符。
fn is_zero_width(c : Int) -> Bool {
  c == 0x200B || c == 0x200C || c == 0x200D || (c >= 0x0300 && c <= 0x036F) ||
  (c >= 0xFE00 && c <= 0xFE0F) || (c >= 0x1AB0 && c <= 0x1AFF) ||
  (c >= 0x1DC0 && c <= 0x1DFF) || (c >= 0x20D0 && c <= 0x20FF) ||
  (c >= 0xFE20 && c <= 0xFE2F)
}

///| 东亚全宽/宽字符（约 1em）。
fn is_wide(c : Int) -> Bool {
  (c >= 0x1100 && c <= 0x115F) ||
  (c >= 0x2E80 && c <= 0xA4CF && c != 0x303F) ||
  (c >= 0xAC00 && c <= 0xD7A3) ||
  (c >= 0xF900 && c <= 0xFAFF) ||
  (c >= 0xFE10 && c <= 0xFE19) ||
  (c >= 0xFE30 && c <= 0xFE6F) ||
  (c >= 0xFF00 && c <= 0xFF60) ||
  (c >= 0xFFE0 && c <= 0xFFE6) ||
  (c >= 0x1F000 && c <= 0x1FAFF) ||
  (c >= 0x20000 && c <= 0x3FFFD)
}

///| 单字符宽度，单位是半个 em（ASCII=1，CJK/emoji=2）。
fn char_units(c : Int) -> Int {
  if is_zero_width(c) {
    0
  } else if is_wide(c) {
    2
  } else if c < 0x20 || c == 0x7F {
    0
  } else {
    1
  }
}

///|
pub fn text_lines(text : String) -> Array[String] {
  let lines : Array[String] = []
  for line in text.split("\n") {
    lines.push(line.to_owned())
  }
  lines
}

///| 估算一行的像素宽度。
pub fn estimate_line_width(
  line : String,
  size_px : UInt,
  bold : Bool,
  scale : Double,
) -> Int {
  let mut units = 0
  for ch in line {
    units += char_units(ch.to_int())
  }
  let mut width = (units.to_double() * size_px.to_double() / 2.0 * scale).round().to_int()
  if bold {
    width = (width.to_double() * 1.03).round().to_int()
  }
  if width < 1 && line.length() > 0 {
    width = 1
  }
  width
}

///| 多行取最宽行；有回调时按行调用回调。
pub fn measure_text_width(
  measure : WidthMeasure?,
  text : String,
  size_px : UInt,
  bold : Bool,
  scale : Double,
) -> Int {
  let mut max_width = 0
  for line in text_lines(text) {
    let width = match measure {
      Some(f) => {
        let measured = f(line, size_px, bold)
        if measured < 0 { 0 } else { measured }
      }
      None => estimate_line_width(line, size_px, bold, scale)
    }
    if width > max_width {
      max_width = width
    }
  }
  max_width
}
