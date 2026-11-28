// DPlayer common 语义辅助测试。

///|
test "type ↔ Placement：官方 0/1/2 与折叠规则" {
  assert_eq(@common.type_to_placement(0), @v3.PLACEMENT_SCROLL_RTL)
  assert_eq(@common.type_to_placement(1), @v3.PLACEMENT_TOP)
  assert_eq(@common.type_to_placement(2), @v3.PLACEMENT_BOTTOM)
  // 官方 number2Type 对其它值返回 'right'（折叠为滚动）
  assert_eq(@common.type_to_placement(3), @v3.PLACEMENT_SCROLL_RTL)
  assert_eq(@common.type_to_placement(-1), @v3.PLACEMENT_SCROLL_RTL)
  assert_true(@common.is_known_type(0))
  assert_true(@common.is_known_type(2))
  assert_true(@common.is_known_type(3) == false)
  // 导出方向：Top→1、Bottom→2、其余（含逆向）→0
  assert_eq(@common.placement_to_type(@v3.PLACEMENT_TOP), 1)
  assert_eq(@common.placement_to_type(@v3.PLACEMENT_BOTTOM), 2)
  assert_eq(@common.placement_to_type(@v3.PLACEMENT_SCROLL_RTL), 0)
  assert_eq(@common.placement_to_type(@v3.PLACEMENT_SCROLL_LTR), 0)
  assert_eq(@common.placement_to_type(@v3.PLACEMENT_UNSPECIFIED), 0)
}

///|
test "十进制秒 → 毫秒：精确舍入（半值远离零），拒绝科学计数法" {
  assert_eq(@common.parse_decimal_seconds_ms("12.34"), Some(12340U))
  assert_eq(@common.parse_decimal_seconds_ms("0"), Some(0U))
  assert_eq(@common.parse_decimal_seconds_ms("65"), Some(65000U))
  // 第 4 位小数决定进位（==5 进位）
  assert_eq(@common.parse_decimal_seconds_ms("1.2345"), Some(1235U))
  assert_eq(@common.parse_decimal_seconds_ms("1.2344"), Some(1234U))
  assert_eq(@common.parse_decimal_seconds_ms("1.0004"), Some(1000U))
  assert_eq(@common.parse_decimal_seconds_ms("1.0005"), Some(1001U))
  // 3 位以内保精度
  assert_eq(@common.parse_decimal_seconds_ms("1.5"), Some(1500U))
  // 非法/负/科学计数法
  assert_true(@common.parse_decimal_seconds_ms("") is None)
  assert_true(@common.parse_decimal_seconds_ms("abc") is None)
  assert_true(@common.parse_decimal_seconds_ms("-1") is None)
  assert_true(@common.parse_decimal_seconds_ms("1e3") is None)
  assert_true(@common.parse_decimal_seconds_ms("1.2.3") is None)
}

///|
test "毫秒 → 秒原文：最短十进制形态（导出用）" {
  assert_eq(@common.format_seconds(65000U), "65")
  assert_eq(@common.format_seconds(65500U), "65.5")
  assert_eq(@common.format_seconds(65012U), "65.012")
  assert_eq(@common.format_seconds(0U), "0")
  assert_eq(@common.format_seconds(1234U), "1.234")
  assert_eq(@common.format_seconds(50U), "0.05")
  // 往返
  for ms in [0U, 1U, 50U, 999U, 1000U, 1234U, 65000U, 65500U, 65012U] {
    let text = @common.format_seconds(ms)
    assert_eq(@common.parse_decimal_seconds_ms(text), Some(ms))
  }
}

///|
test "数字串解析与 UInt32 边界" {
  assert_eq(@common.parse_int64_str("16777215"), Some(16777215L))
  assert_eq(@common.parse_int64_str("0"), Some(0L))
  assert_eq(@common.parse_int64_str("+5"), Some(5L))
  assert_eq(@common.parse_int64_str("-5"), Some(-5L))
  assert_true(@common.parse_int64_str("1.5") is None)
  assert_true(@common.parse_int64_str("x") is None)
  assert_eq(@common.to_uint32(16777215L), Some(16777215U))
  assert_true(@common.to_uint32(-1L) is None)
  assert_true(@common.to_uint32(4294967296L) is None)
}