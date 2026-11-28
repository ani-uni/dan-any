// ArtPlayer common 语义辅助测试。

///|
test "mode ↔ Placement：官方 0/1/2，其它为非法（整条丢弃）" {
  assert_eq(@common.mode_to_placement(0), @v3.PLACEMENT_SCROLL_RTL)
  assert_eq(@common.mode_to_placement(1), @v3.PLACEMENT_TOP)
  assert_eq(@common.mode_to_placement(2), @v3.PLACEMENT_BOTTOM)
  assert_eq(@common.mode_to_placement(3), @v3.PLACEMENT_UNSPECIFIED)
  assert_eq(@common.mode_to_placement(-1), @v3.PLACEMENT_UNSPECIFIED)
  assert_true(@common.is_known_mode(0))
  assert_true(@common.is_known_mode(2))
  assert_true(@common.is_known_mode(3) == false)
  // 导出方向：Top→1、Bottom→2、其余（含逆向）→0
  assert_eq(@common.placement_to_mode(@v3.PLACEMENT_TOP), 1)
  assert_eq(@common.placement_to_mode(@v3.PLACEMENT_BOTTOM), 2)
  assert_eq(@common.placement_to_mode(@v3.PLACEMENT_SCROLL_RTL), 0)
  assert_eq(@common.placement_to_mode(@v3.PLACEMENT_SCROLL_LTR), 0)
  assert_eq(@common.placement_to_mode(@v3.PLACEMENT_UNSPECIFIED), 0)
}

///|
test "CSS 颜色解析：#RGB 展开 / #RRGGBB / 无 #；其它形态不映射" {
  assert_eq(@common.parse_css_hex_color("#FFFFFF"), Some(16777215U))
  assert_eq(@common.parse_css_hex_color("#ff0000"), Some(16711680U))
  assert_eq(@common.parse_css_hex_color("#00FF00"), Some(65280U))
  // 三位简写展开
  assert_eq(@common.parse_css_hex_color("#FFF"), Some(16777215U))
  assert_eq(@common.parse_css_hex_color("#f00"), Some(16711680U))
  assert_eq(@common.parse_css_hex_color("#0f0"), Some(65280U))
  // 无 '#' 也接受（v2 `(args.color || "FFFFFF").replace("#","0x")` 先剥 #）
  assert_eq(@common.parse_css_hex_color("FFFFFF"), Some(16777215U))
  assert_eq(@common.parse_css_hex_color("000000"), Some(0U))
  // 其它 CSS 形态无法映射到 0xRRGGBB（官方接受任意 CSS 颜色串）
  assert_true(@common.parse_css_hex_color("#RGBA") is None)
  assert_true(@common.parse_css_hex_color("#RRGGBBAA") is None)
  assert_true(@common.parse_css_hex_color("red") is None)
  assert_true(@common.parse_css_hex_color("rgb(1,2,3)") is None)
  assert_true(@common.parse_css_hex_color("") is None)
  assert_true(@common.parse_css_hex_color("#GG0000") is None)
}

///|
test "0xRRGGBB → #RRGGBB 恒 6 位大写，并与解析往返" {
  assert_eq(@common.format_hex_color(16777215U), "#FFFFFF")
  assert_eq(@common.format_hex_color(255U), "#0000FF")
  assert_eq(@common.format_hex_color(0U), "#000000")
  assert_eq(@common.format_hex_color(65280U), "#00FF00")
  for c in [0U, 255U, 65280U, 16711680U, 16777215U, 0x0036FAU] {
    let text = @common.format_hex_color(c)
    assert_eq(@common.parse_css_hex_color(text), Some(c))
  }
}

///|
test "十进制秒 ↔ 毫秒（与 dplayer/ddplay 同算法）" {
  assert_eq(@common.parse_decimal_seconds_ms("12.34"), Some(12340U))
  assert_eq(@common.parse_decimal_seconds_ms("0.5"), Some(500U))
  assert_eq(@common.parse_decimal_seconds_ms("1.2345"), Some(1235U))
  assert_true(@common.parse_decimal_seconds_ms("-1") is None)
  assert_true(@common.parse_decimal_seconds_ms("abc") is None)
  assert_eq(@common.format_seconds(65000U), "65")
  assert_eq(@common.format_seconds(65500U), "65.5")
  assert_eq(@common.format_seconds(65012U), "65.012")
  for ms in [0U, 1U, 500U, 12340U, 65000U, 65500U] {
    assert_eq(@common.parse_decimal_seconds_ms(@common.format_seconds(ms)), Some(ms))
  }
}