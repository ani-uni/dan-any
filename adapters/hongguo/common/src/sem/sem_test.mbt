// 红果短剧共享语义测试：毫秒时间边界、Unix 秒、官方位置枚举、颜色。

///|
fn ts_of(seconds : Int64) -> (Int64, Int) {
  match @sem.unix_seconds_to_timestamp(seconds) {
    Some(ts) => (ts.seconds, ts.nanos)
    None => abort("expect timestamp")
  }
}

test "parse_ms_decimal：常规与边界" {
  assert_eq(@sem.parse_ms_decimal("945"), Some(945U))
  assert_eq(@sem.parse_ms_decimal("30687"), Some(30687U))
  assert_eq(@sem.parse_ms_decimal("4294967295"), Some(4294967295U))
  assert_eq(@sem.parse_ms_decimal("0"), Some(0U))
  assert_eq(@sem.parse_ms_decimal("  42 "), Some(42U))
}

test "parse_ms_decimal：负数/超界/非法 → None" {
  assert_eq(@sem.parse_ms_decimal("-1"), None)
  assert_eq(@sem.parse_ms_decimal("4294967296"), None)
  assert_eq(@sem.parse_ms_decimal("18446744073709551616"), None)
  assert_eq(@sem.parse_ms_decimal(""), None)
  assert_eq(@sem.parse_ms_decimal("945.5"), None)
}

test "position_seconds_to_ms：边界与回绕保护" {
  assert_eq(@sem.position_seconds_to_ms(0L), Some(0U))
  assert_eq(@sem.position_seconds_to_ms(30L), Some(30000U))
  assert_eq(@sem.position_seconds_to_ms(4294967L), Some(4294967000U))
  assert_eq(@sem.position_seconds_to_ms(4294968L), None)
  assert_eq(@sem.position_seconds_to_ms(-1L), None)
}

test "fmt_ms：毫秒转十进制串" {
  assert_eq(@sem.fmt_ms(945U), "945")
  assert_eq(@sem.fmt_ms(30687U), "30687")
  assert_eq(@sem.fmt_ms(4294967295U), "4294967295")
}

test "unix_seconds_to_timestamp：一手样本值" {
  assert_eq(ts_of(1794998625L), (1794998625L, 0))
  assert_eq(ts_of(1795922138L), (1795922138L, 0))
  assert_eq(ts_of(946684800L), (946684800L, 0))
  assert_eq(ts_of(4102444800L), (4102444800L, 0))
}

test "unix_seconds_to_timestamp：越界不伪造" {
  assert_eq(@sem.unix_seconds_to_timestamp(946684799L), None)
  assert_eq(@sem.unix_seconds_to_timestamp(4102444801L), None)
  assert_eq(@sem.unix_seconds_to_timestamp(-1L), None)
}

test "timestamp_to_unix_seconds：秒级源" {
  assert_eq(@sem.timestamp_to_unix_seconds({ seconds: 1794998625L, nanos: 0 }), 1794998625L)
  assert_eq(@sem.timestamp_to_unix_seconds({ seconds: 1794998625L, nanos: 499999999 }), 1794998625L)
  assert_eq(@sem.timestamp_to_unix_seconds({ seconds: 1794998625L, nanos: 500000000 }), 1794998626L)
}

test "position_of：官方 0/1/2 与未知值" {
  assert_eq(@sem.position_of(0L), Some(@v3.Placement::PLACEMENT_SCROLL_RTL))
  assert_eq(@sem.position_of(1L), Some(@v3.Placement::PLACEMENT_BOTTOM))
  assert_eq(@sem.position_of(2L), Some(@v3.Placement::PLACEMENT_TOP))
  assert_eq(@sem.position_of(3L), None)
  assert_eq(@sem.position_of(-1L), None)
  assert_eq(@sem.web_placement(), @v3.Placement::PLACEMENT_SCROLL_RTL)
}

test "placement_to_position：导出映射" {
  assert_eq(@sem.placement_to_position(@v3.Placement::PLACEMENT_SCROLL_RTL), Some(0L))
  assert_eq(@sem.placement_to_position(@v3.Placement::PLACEMENT_BOTTOM), Some(1L))
  assert_eq(@sem.placement_to_position(@v3.Placement::PLACEMENT_TOP), Some(2L))
  assert_eq(@sem.placement_to_position(@v3.Placement::PLACEMENT_SCROLL_LTR), None)
  assert_eq(@sem.placement_to_position(@v3.Placement::PLACEMENT_UNSPECIFIED), None)
}

test "parse_color：十进制与十六进制" {
  assert_eq(@sem.parse_color("16777215"), Some(16777215L))
  assert_eq(@sem.parse_color("#FFFFFF"), Some(16777215L))
  assert_eq(@sem.parse_color("ffffff"), Some(16777215L))
  assert_eq(@sem.parse_color("red"), None)
  assert_eq(@sem.parse_color(""), None)
  assert_eq(@sem.parse_color("16777216"), None)
}

test "ARGB 转换" {
  assert_eq(@sem.rgb_to_argb(16777215U), 4294967295U)
  assert_eq(@sem.rgb_value_to_argb(16777215L), 4294967295U)
  assert_eq(@sem.rgb_of(4294967295U), 16777215U)
  assert_eq(@sem.rgb_to_decimal(16777215U), "16777215")
}
