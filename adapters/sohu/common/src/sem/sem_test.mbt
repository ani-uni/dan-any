// 搜狐视频共享语义测试：整数秒、十进制颜色、发送时间、扩展常量。

///|
fn ts_of(raw : String) -> (Int64, Int) {
  match @sem.decimal_seconds_to_timestamp(raw) {
    Some(ts) => (ts.seconds, ts.nanos)
    None => abort("expect timestamp")
  }
}

test "parse_int64_str：常规与溢出" {
  assert_eq(@sem.parse_int64_str("16777215"), Some(16777215L))
  assert_eq(@sem.parse_int64_str("  42 "), Some(42L))
  assert_eq(@sem.parse_int64_str("-1"), Some(-1L))
  assert_eq(@sem.parse_int64_str(""), None)
  assert_eq(@sem.parse_int64_str("12a"), None)
  // 2^64 回绕不得变成 0
  assert_eq(@sem.parse_int64_str("18446744073709551616"), None)
  assert_eq(@sem.parse_int64_str("999999999999999999999999"), None)
}

test "position_seconds_to_ms：边界与回绕保护" {
  assert_eq(@sem.position_seconds_to_ms(0L), Some(0U))
  assert_eq(@sem.position_seconds_to_ms(2784L), Some(2784000U))
  assert_eq(@sem.position_seconds_to_ms(4294967L), Some(4294967000U))
  // 4294968 秒 ×1000 已超过 uint32
  assert_eq(@sem.position_seconds_to_ms(4294968L), None)
  assert_eq(@sem.position_seconds_to_ms(-1L), None)
}

test "position_ms_to_seconds_rounded：四舍五入与边界" {
  assert_eq(@sem.position_ms_to_seconds_rounded(0U), 0L)
  assert_eq(@sem.position_ms_to_seconds_rounded(1499U), 1L)
  assert_eq(@sem.position_ms_to_seconds_rounded(1500U), 2L)
  assert_eq(@sem.position_ms_to_seconds_rounded(2784000U), 2784L)
  assert_eq(@sem.position_ms_to_seconds_rounded(4294967295U), 4294967L)
}

test "decimal_seconds_to_timestamp：3 位小数精确映射" {
  assert_eq(ts_of("1673187892.772"), (1673187892L, 772000000))
  assert_eq(ts_of("1497657787.040"), (1497657787L, 40000000))
  assert_eq(ts_of("1673187892"), (1673187892L, 0))
  assert_eq(ts_of("1673187892."), (1673187892L, 0))
}

test "decimal_seconds_to_timestamp：超出 9 位小数四舍五入" {
  assert_eq(ts_of("1000000000.1234567894"), (1000000000L, 123456789))
  assert_eq(ts_of("1000000000.1234567895"), (1000000000L, 123456790))
  // 9 位全 9 进 1 纳秒仍是合法值
  assert_eq(ts_of("1000000000.9999999999"), (1000000001L, 0))
}

test "decimal_seconds_to_timestamp：非法与越界不伪造" {
  assert_eq(@sem.decimal_seconds_to_timestamp(""), None)
  assert_eq(@sem.decimal_seconds_to_timestamp("-1.0"), None)
  assert_eq(@sem.decimal_seconds_to_timestamp("1.2.3"), None)
  assert_eq(@sem.decimal_seconds_to_timestamp("0"), None)
  // 2000 年之前 / 2100 年之后
  assert_eq(@sem.decimal_seconds_to_timestamp("946684799.999"), None)
  assert_eq(@sem.decimal_seconds_to_timestamp("4102444801.000"), None)
  assert_eq(@sem.decimal_seconds_to_timestamp("18446744073709551616.0"), None)
  // 纳秒进位不得越过 2100 年上界
  assert_eq(@sem.decimal_seconds_to_timestamp("4102444800.9999999999"), None)
}

test "timestamp_to_decimal_seconds：恒三位小数" {
  assert_eq(
    @sem.timestamp_to_decimal_seconds({ seconds: 1673187892L, nanos: 772000000 }),
    "1673187892.772",
  )
  assert_eq(
    @sem.timestamp_to_decimal_seconds({ seconds: 1497657787L, nanos: 40000000 }),
    "1497657787.040",
  )
  assert_eq(
    @sem.timestamp_to_decimal_seconds({ seconds: 1673187892L, nanos: 0 }),
    "1673187892.000",
  )
  // 负时间戳（跨格式/DanmakuRecord 手工构造）不得 panic、不得输出负小数
  assert_eq(
    @sem.timestamp_to_decimal_seconds({ seconds: -1L, nanos: 500000000 }),
    "-1.500",
  )
  assert_eq(
    @sem.timestamp_to_decimal_seconds({ seconds: -1L, nanos: 0 }),
    "-1.000",
  )
}

test "parse_color：十进制优先，兼容 #RRGGBB 与裸十六进制" {
  assert_eq(@sem.parse_color("16777215"), Some(16777215L))
  assert_eq(@sem.parse_color("9294912"), Some(9294912L))
  assert_eq(@sem.parse_color("#00FF00"), Some(65280L))
  assert_eq(@sem.parse_color("00ff00"), Some(65280L))
  assert_eq(@sem.parse_color(""), None)
  assert_eq(@sem.parse_color("  "), None)
  assert_eq(@sem.parse_color("16777216"), None)
  assert_eq(@sem.parse_color("#12345"), None)
  assert_eq(@sem.parse_color("#GGGGGG"), None)
}

test "rgb 与 ARGB 互转" {
  assert_eq(@sem.rgb_value_to_argb(9294912L), 4287484992U)
  assert_eq(@sem.rgb_of(4287484992U), 9294912U)
  assert_eq(@sem.rgb_to_decimal(16777215U), "16777215")
  assert_eq(@sem.rgb_to_decimal(0U), "0")
}

test "placement：恒滚动，且只有滚动可无损导出" {
  assert_eq(@sem.placement_of(), @v3.Placement::PLACEMENT_SCROLL_RTL)
  assert_true(@sem.is_lossless_placement(@v3.Placement::PLACEMENT_SCROLL_RTL))
  assert_false(@sem.is_lossless_placement(@v3.Placement::PLACEMENT_TOP))
  assert_false(@sem.is_lossless_placement(@v3.Placement::PLACEMENT_BOTTOM))
  assert_false(@sem.is_lossless_placement(@v3.Placement::PLACEMENT_SCROLL_LTR))
}

test "扩展载荷常量与平台名" {
  assert_eq(@sem.SOHU_PLATFORM, "sohu")
  assert_eq(@sem.SOHU_DEFAULT_COLOR, "16777215")
  assert_eq(@sem.SOHU_EXT_RAW, "sohu.raw")
  assert_eq(@sem.SOHU_EXT_STYLE, "sohu.style")
  assert_eq(@sem.SOHU_EXT_SIGNALS, "sohu.signals")
  assert_eq(@sem.SOHU_EXT_AUTHOR, "sohu.author")
  assert_eq(@sem.SOHU_EXT_DOC, "sohu.doc")
  assert_eq(@sem.SOHU_EXT_SKIPPED, "sohu.skipped")
  assert_eq(@sem.SOHU_DAN_ANY_FIELD, "dan_any")
  assert_eq(@sem.SOHU_LOSSY_FLAG, "lossy")
}
