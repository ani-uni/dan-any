// 时间规范测试（向量与 conformance/vectors/time.json 一致）

///|
test "时间：整数与常见小数" {
  assert_eq(decimal_seconds_to_ms("0"), Some(0L))
  assert_eq(decimal_seconds_to_ms("1"), Some(1000L))
  assert_eq(decimal_seconds_to_ms("1.5"), Some(1500L))
  assert_eq(decimal_seconds_to_ms("12.345"), Some(12345L))
  assert_eq(decimal_seconds_to_ms("123456789"), Some(123456789000L))
}

///|
test "时间：最近毫秒 + 半值远离零" {
  // 第 4 位 ≥5 进位
  assert_eq(decimal_seconds_to_ms("1.0005"), Some(1001L)) // 恰好半值
  assert_eq(decimal_seconds_to_ms("1.0006"), Some(1001L))
  assert_eq(decimal_seconds_to_ms("1.0004999"), Some(1000L))
  assert_eq(decimal_seconds_to_ms("0.0005"), Some(1L))
  assert_eq(decimal_seconds_to_ms("0.0004999"), Some(0L))
  // 更远位不影响判定（第 4 位已是 4）
  assert_eq(decimal_seconds_to_ms("0.0004999999999999999999"), Some(0L))
  // 更长小数
  assert_eq(decimal_seconds_to_ms("12.3456"), Some(12346L))
  assert_eq(decimal_seconds_to_ms("0.9999999"), Some(1000L))
}

///|
test "时间：非法输入返回 None" {
  assert_eq(decimal_seconds_to_ms(""), None)
  assert_eq(decimal_seconds_to_ms("-1"), None)
  assert_eq(decimal_seconds_to_ms("1e3"), None)
  assert_eq(decimal_seconds_to_ms("1."), None)
  assert_eq(decimal_seconds_to_ms(".5"), None)
  assert_eq(decimal_seconds_to_ms(" 1"), None)
  assert_eq(decimal_seconds_to_ms("1 "), None)
  assert_eq(decimal_seconds_to_ms("1.2.3"), None)
  assert_eq(decimal_seconds_to_ms("abc"), None)
}

///|
test "时间：溢出返回 None" {
  assert_eq(decimal_seconds_to_ms("9223372036854775807"), None)
  assert_eq(decimal_seconds_to_ms("9223372036854776"), None)
  // 刚好不溢出
  assert_true(decimal_seconds_to_ms("9223372036854775") is Some(_))
}

///|
test "时间：uint32 位置范围检查" {
  assert_true(fits_position_ms(0L))
  assert_true(fits_position_ms(4294967295L))
  assert_true(!fits_position_ms(4294967296L))
  assert_true(!fits_position_ms(-1L))
}
