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
  assert_eq(decimal_seconds_to_ms("9223372036854775.808"), None)
  assert_eq(decimal_seconds_to_ms("9223372036854775.8075"), None)
  assert_eq(decimal_seconds_to_ms("9223372036854775.807499"), Some(9223372036854775807L))
  assert_eq(decimal_seconds_to_ms("9223372036854775.8065"), Some(9223372036854775807L))
  assert_eq(decimal_seconds_to_ms("9223372036854774.9995"), Some(9223372036854775000L))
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

///|
test "format_seconds_text：毫秒最短十进制秒表示" {
  assert_eq(format_seconds_text(0U), "0")
  assert_eq(format_seconds_text(1000U), "1")
  assert_eq(format_seconds_text(65000U), "65")
  assert_eq(format_seconds_text(65500U), "65.5")
  assert_eq(format_seconds_text(65050U), "65.05")
  assert_eq(format_seconds_text(65012U), "65.012")
  assert_eq(format_seconds_text(1U), "0.001")
}

///|
test "时间：各毫秒尾数和 UInt32 两端的格式化往返" {
  for i in 0..<1000 {
    let offset = i.reinterpret_as_uint()
    for ms in [offset, 1234000U + offset, 4294967295U - offset] {
      let text = format_seconds_text(ms)
      assert_eq(decimal_seconds_to_ms(text), Some(ms.to_int64()))
      if ms % 1000U != 0U {
        assert_false(text.has_suffix("0"))
      }
    }
  }
}

///|
test "canonical_decimal_text：精确十进制规范化与非法输入拒绝" {
  assert_eq(canonical_decimal_text("0"), Some("0"))
  assert_eq(canonical_decimal_text("0.00"), Some("0"))
  assert_eq(canonical_decimal_text("000"), Some("0"))
  assert_eq(canonical_decimal_text("1"), canonical_decimal_text("1.0"))
  assert_eq(canonical_decimal_text("1.0"), canonical_decimal_text("01.00"))
  assert_eq(canonical_decimal_text("100"), canonical_decimal_text("0100.00"))
  assert_eq(canonical_decimal_text("12.3"), canonical_decimal_text("12.300"))
  assert_eq(canonical_decimal_text("0.0010"), Some("1e-3"))
  assert_not_eq(canonical_decimal_text("1.0001"), canonical_decimal_text("1.0004"))
  assert_eq(
    canonical_decimal_text("1234567890123456.00"),
    canonical_decimal_text("1234567890123456"),
  )
  assert_eq(canonical_decimal_text(""), None)
  assert_eq(canonical_decimal_text(".5"), None)
  assert_eq(canonical_decimal_text("1."), None)
  assert_eq(canonical_decimal_text("-1"), None)
  assert_eq(canonical_decimal_text("1e2"), None)
  assert_eq(canonical_decimal_text(" 1"), None)
}
