// 语义映射辅助测试（依据见 sem.mbt 头注释；样本来自 tucao-research/）。

///|
test "parse_decimal_seconds_ms：线上真实形态（整数 / 1 位小数）" {
  assert_eq(@sem.parse_decimal_seconds_ms("3500"), Some(3500000U))
  assert_eq(@sem.parse_decimal_seconds_ms("329.9"), Some(329900U))
  assert_eq(@sem.parse_decimal_seconds_ms("0"), Some(0U))
  assert_eq(@sem.parse_decimal_seconds_ms("0.0"), Some(0U))
  assert_eq(@sem.parse_decimal_seconds_ms(" 41.2 "), Some(41200U))
}

///|
test "parse_decimal_seconds_ms：更高精度与舍入（半值远离零）" {
  assert_eq(@sem.parse_decimal_seconds_ms("1.234"), Some(1234U))
  assert_eq(@sem.parse_decimal_seconds_ms("1.2345"), Some(1235U))
  assert_eq(@sem.parse_decimal_seconds_ms("1.0004"), Some(1000U))
  assert_eq(@sem.parse_decimal_seconds_ms(".5"), Some(500U))
}

///|
test "parse_decimal_seconds_ms：非法 / 越界不伪造" {
  assert_eq(@sem.parse_decimal_seconds_ms(""), None)
  assert_eq(@sem.parse_decimal_seconds_ms("abc"), None)
  assert_eq(@sem.parse_decimal_seconds_ms("-1"), None)
  assert_eq(@sem.parse_decimal_seconds_ms("1.2.3"), None)
  assert_eq(@sem.parse_decimal_seconds_ms("1e3"), None)
  // UInt32 毫秒上界
  assert_eq(@sem.parse_decimal_seconds_ms("4294967"), Some(4294967000U))
  assert_eq(@sem.parse_decimal_seconds_ms("4294968"), None)
}

///|
test "format_ms_seconds：去尾零、最多 3 位" {
  assert_eq(@sem.format_ms_seconds(329900U), "329.9")
  assert_eq(@sem.format_ms_seconds(3500000U), "3500")
  assert_eq(@sem.format_ms_seconds(0U), "0")
  assert_eq(@sem.format_ms_seconds(1234U), "1.234")
  assert_eq(@sem.format_ms_seconds(1000U), "1")
  assert_eq(@sem.format_ms_seconds(100U), "0.1")
}

///|
test "mode_to_placement：两套口径并集" {
  // 官网 Web：0/1 滚动、2 顶部、3 底部
  assert_eq(@sem.mode_to_placement(0), @v3.Placement::PLACEMENT_SCROLL_RTL)
  assert_eq(@sem.mode_to_placement(1), @v3.Placement::PLACEMENT_SCROLL_RTL)
  assert_eq(@sem.mode_to_placement(2), @v3.Placement::PLACEMENT_TOP)
  assert_eq(@sem.mode_to_placement(3), @v3.Placement::PLACEMENT_BOTTOM)
  // 官方 App / bilibili：4 底部、5 顶部、6 L2R、7 特殊
  assert_eq(@sem.mode_to_placement(4), @v3.Placement::PLACEMENT_BOTTOM)
  assert_eq(@sem.mode_to_placement(5), @v3.Placement::PLACEMENT_TOP)
  assert_eq(@sem.mode_to_placement(6), @v3.Placement::PLACEMENT_SCROLL_LTR)
  assert_eq(@sem.mode_to_placement(7), @v3.Placement::PLACEMENT_UNSPECIFIED)
  assert_eq(@sem.mode_to_placement(99), @v3.Placement::PLACEMENT_SCROLL_RTL)
}

///|
test "placement_to_mode：目标格式是 tucao，顶部/底部写 2/3" {
  assert_eq(@sem.placement_to_mode(@v3.Placement::PLACEMENT_SCROLL_RTL), 1)
  assert_eq(@sem.placement_to_mode(@v3.Placement::PLACEMENT_SCROLL_LTR), 6)
  assert_eq(@sem.placement_to_mode(@v3.Placement::PLACEMENT_TOP), 2)
  assert_eq(@sem.placement_to_mode(@v3.Placement::PLACEMENT_BOTTOM), 3)
  assert_eq(@sem.placement_to_mode(@v3.Placement::PLACEMENT_UNSPECIFIED), 1)
}

///|
test "mode_cross_ecosystem_note：只有 1 无歧义" {
  assert_eq(@sem.mode_cross_ecosystem_note(1), None)
  assert_true(@sem.mode_cross_ecosystem_note(2) is Some(_))
  assert_true(@sem.mode_cross_ecosystem_note(3) is Some(_))
  assert_true(@sem.mode_cross_ecosystem_note(4) is Some(_))
  assert_true(@sem.mode_cross_ecosystem_note(7) is Some(_))
  assert_true(@sem.mode_cross_ecosystem_note(99) is Some(_))
}

///|
test "颜色：十进制 RGB ↔ ARGB" {
  assert_eq(@sem.parse_rgb_decimal("16777215"), Some(16777215U))
  assert_eq(@sem.parse_rgb_decimal("0"), Some(0U))
  assert_eq(@sem.parse_rgb_decimal(" 15138834 "), Some(15138834U))
  assert_eq(@sem.parse_rgb_decimal("16777216"), None)
  assert_eq(@sem.parse_rgb_decimal("-1"), None)
  assert_eq(@sem.parse_rgb_decimal(""), None)
  assert_eq(@sem.rgb_to_argb(16777215U), 0xFFFFFFFFU)
  assert_eq(@sem.rgb_to_argb(0U), 0xFF000000U)
  assert_eq(@sem.argb_to_rgb(0xFFFFFFFFU), 0xFFFFFFU)
  assert_eq(@sem.argb_to_rgb(0xFF102030U), 0x102030U)
}

///|
test "ts_from_seconds：秒级源 nanos=0" {
  let ts = @sem.ts_from_seconds(1409441773L)
  assert_eq(ts.seconds, 1409441773L)
  assert_eq(ts.nanos, 0)
}
