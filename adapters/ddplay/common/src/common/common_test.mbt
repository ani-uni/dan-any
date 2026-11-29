// ddplay common 语义映射辅助测试

///|
test "十进制秒→毫秒：最近毫秒半值远离零（计划 §5.2）" {
  assert_eq(@common.parse_decimal_seconds_ms("236.2440000000"), Some(236244U))
  assert_eq(@common.parse_decimal_seconds_ms("10.5"), Some(10500U))
  assert_eq(@common.parse_decimal_seconds_ms("12.345"), Some(12345U))
  assert_eq(@common.parse_decimal_seconds_ms("65"), Some(65000U))
  // 0.0005s = 0.5ms → 半值远离零进位
  assert_eq(@common.parse_decimal_seconds_ms("0.0005"), Some(1U))
  assert_eq(@common.parse_decimal_seconds_ms("0.0004"), Some(0U))
  // 非法/负值/空串
  assert_eq(@common.parse_decimal_seconds_ms(""), None)
  assert_eq(@common.parse_decimal_seconds_ms("-1.5"), None)
  assert_eq(@common.parse_decimal_seconds_ms("abc"), None)
  assert_eq(@common.parse_decimal_seconds_ms("1.2.3"), None)
}

///|
test "mode↔placement 映射与高级模式判定" {
  assert_eq(@common.mode_to_placement(1), @v3.PLACEMENT_SCROLL_RTL)
  assert_eq(@common.mode_to_placement(3), @v3.PLACEMENT_SCROLL_RTL)
  assert_eq(@common.mode_to_placement(4), @v3.PLACEMENT_BOTTOM)
  assert_eq(@common.mode_to_placement(5), @v3.PLACEMENT_TOP)
  assert_eq(@common.mode_to_placement(6), @v3.PLACEMENT_SCROLL_LTR)
  assert_eq(@common.mode_to_placement(7), @v3.PLACEMENT_UNSPECIFIED)
  assert_eq(@common.mode_to_placement(99), @v3.PLACEMENT_UNSPECIFIED)
  // 导出方向：v2 对齐（Top→5、Bottom→4、其余→1）
  assert_eq(@common.placement_to_mode(@v3.PLACEMENT_TOP), 5)
  assert_eq(@common.placement_to_mode(@v3.PLACEMENT_BOTTOM), 4)
  assert_eq(@common.placement_to_mode(@v3.PLACEMENT_SCROLL_RTL), 1)
  assert_eq(@common.placement_to_mode(@v3.PLACEMENT_SCROLL_LTR), 1)
  assert_eq(@common.placement_to_mode(@v3.PLACEMENT_UNSPECIFIED), 1)
  assert_true(@common.is_advanced_mode(7))
  assert_true(@common.is_advanced_mode(9))
  assert_true(@common.is_advanced_mode(6) == false)
  assert_true(@common.is_advanced_mode(10) == false)
}

///|
test "p 拆分与数字串解析" {
  assert_eq(@common.split_p("236.244,1,16777215,1660989286,4860632").length(), 5)
  assert_eq(@common.split_p("1,2,3").length(), 3)
  assert_eq(@common.split_p("a,,b")[1], "")
  assert_eq(@common.parse_int64_str("4860632"), Some(4860632L))
  assert_eq(@common.parse_int64_str("-7"), Some(-7L))
  assert_eq(@common.parse_int64_str(""), None)
  assert_eq(@common.parse_int64_str("12a"), None)
  assert_eq(@common.to_uint32(16777215L), Some(16777215U))
  assert_eq(@common.to_uint32(-1L), None)
}
