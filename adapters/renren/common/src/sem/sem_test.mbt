test "平台常量与载荷键" {
  assert_eq(@sem.RENREN_PLATFORM, "renren")
  assert_eq(@sem.RENREN_EXT_RAW, "renren.raw")
  assert_eq(@sem.RENREN_EXT_LAYOUT, "renren.layout")
  assert_eq(@sem.RENREN_EXT_STYLE, "renren.style")
  assert_eq(@sem.RENREN_EXT_SIGNALS, "renren.signals")
  assert_eq(@sem.RENREN_EXT_AUTHOR, "renren.author")
  assert_eq(@sem.RENREN_EXT_DOC, "renren.doc")
  assert_eq(@sem.RENREN_EXT_SKIPPED, "renren.skipped")
  assert_eq(@dan_any.RESTORED_CARRIER_EXT_TYPE, "dan_any.restored_carrier")
}

test "p 11 段解析" {
  let p = "12.345,1,25,14463824,1678439813001,0,1001,9001,8,3,7"
  let f = @sem.fields_of(p)
  assert_eq(f.raw, p)
  assert_eq(f.parts.length(), 11)
  assert_eq(f.seconds, "12.345")
  assert_eq(f.kind, "1")
  assert_eq(f.font_size, "25")
  assert_eq(f.color, "14463824")
  assert_eq(f.create_time, "1678439813001")
  assert_eq(f.fixed_type, "0")
  assert_eq(f.author_id, "1001")
  assert_eq(f.danmu_id, "9001")
  assert_eq(f.level, "8")
  assert_eq(f.style, "3")
  assert_eq(f.like_count, "7")
  assert_eq(f.extra.length(), 0)
  assert_true(@sem.is_full_p(p))
}

test "p 缺段为空、多段进 extra，原串保留" {
  let f = @sem.fields_of("1.000,1,25")
  assert_eq(f.parts.length(), 3)
  assert_eq(f.seconds, "1.000")
  assert_eq(f.font_size, "25")
  assert_eq(f.color, "")
  assert_eq(f.author_id, "")
  assert_eq(f.extra.length(), 0)
  assert_false(@sem.is_full_p("1.000,1,25"))
  let g = @sem.fields_of("1,2,3,4,5,6,7,8,9,10,11,12,x")
  assert_eq(g.extra.length(), 2)
  assert_eq(g.extra[0], "12")
  assert_eq(g.extra[1], "x")
  assert_eq(@sem.join_p(["a", "b", "c"]), "a,b,c")
}

test "秒字符串精确换算为毫秒" {
  assert_eq(@sem.seconds_to_position_ms("0"), Some(0U))
  assert_eq(@sem.seconds_to_position_ms("0.000"), Some(0U))
  assert_eq(@sem.seconds_to_position_ms("1.000"), Some(1000U))
  assert_eq(@sem.seconds_to_position_ms("12.345"), Some(12345U))
  assert_eq(@sem.seconds_to_position_ms("+1.5"), Some(1500U))
  assert_eq(@sem.seconds_to_position_ms(".5"), Some(500U))
  assert_eq(@sem.seconds_to_position_ms("1."), Some(1000U))
  assert_eq(@sem.seconds_to_position_ms(" 1.234 "), Some(1234U))
}

test "秒小数超过三位四舍五入" {
  assert_eq(@sem.seconds_to_position_ms("1.2344"), Some(1234U))
  assert_eq(@sem.seconds_to_position_ms("1.2345"), Some(1235U))
  assert_eq(@sem.seconds_to_position_ms("1.2349"), Some(1235U))
  assert_eq(@sem.seconds_to_position_ms("1.9999"), Some(2000U))
}

test "秒非法值与 uint32 边界" {
  assert_eq(@sem.seconds_to_position_ms(""), None)
  assert_eq(@sem.seconds_to_position_ms("-0.1"), None)
  assert_eq(@sem.seconds_to_position_ms("abc"), None)
  assert_eq(@sem.seconds_to_position_ms("1.2.3"), None)
  assert_eq(@sem.seconds_to_position_ms("1.2x"), None)
  assert_eq(@sem.seconds_to_position_ms("4294967.295"), Some(4294967295U))
  assert_eq(@sem.seconds_to_position_ms("4294967.296"), None)
  assert_eq(@sem.seconds_to_position_ms("4294968"), None)
  assert_eq(@sem.seconds_to_position_ms("9223372036854776"), None)
}

test "position_ms 回写三位小数" {
  assert_eq(@sem.position_ms_to_seconds(0U), "0.000")
  assert_eq(@sem.position_ms_to_seconds(1000U), "1.000")
  assert_eq(@sem.position_ms_to_seconds(12345U), "12.345")
  assert_eq(@sem.position_ms_to_seconds(4294967295U), "4294967.295")
}

test "p[4] 毫秒时间戳与 Timestamp 互转" {
  let ts = @sem.create_time_to_timestamp("1678439813001").unwrap()
  assert_eq(ts.seconds, 1678439813L)
  assert_eq(ts.nanos, 1000000)
  assert_eq(@sem.timestamp_to_create_time(ts), "1678439813001")
}

test "p[4] 0/非法/越界不伪造时间" {
  assert_eq(@sem.create_time_to_timestamp(""), None)
  assert_eq(@sem.create_time_to_timestamp("0"), None)
  assert_eq(@sem.create_time_to_timestamp("-1"), None)
  assert_eq(@sem.create_time_to_timestamp("abc"), None)
  assert_eq(@sem.create_time_to_timestamp("1000"), None)
  assert_eq(@sem.create_time_to_timestamp("9999999999999"), None)
}

test "十进制 RGB 与 ARGB" {
  assert_eq(@sem.parse_rgb_decimal("16777215"), Some(16777215L))
  assert_eq(@sem.parse_rgb_decimal("14463824"), Some(14463824L))
  assert_eq(@sem.parse_rgb_decimal("0"), Some(0L))
  assert_eq(@sem.parse_rgb_decimal("16777216"), None)
  assert_eq(@sem.parse_rgb_decimal("-1"), None)
  assert_eq(@sem.parse_rgb_decimal(""), None)
  assert_eq(@sem.parse_rgb_decimal("0xFFFFFF"), None)
  assert_eq(@sem.parse_rgb_decimal("18446744073709551616"), None)
  assert_eq(@sem.rgb_value_to_argb(14463824L), 4292653904U)
  assert_eq(@sem.rgb_value_to_argb(16777215L), 4294967295U)
  assert_eq(@sem.rgb_value_to_argb(0L), 4278190080U)
  assert_eq(@sem.rgb_of(4292653904U), 14463824U)
  assert_eq(@sem.rgb_to_decimal(14463824U), "14463824")
}

test "p[4] 超长十进制不因 Int64 回绕伪装成合法时间" {
  assert_eq(@sem.create_time_to_timestamp("18446745752149364617"), None)
  assert_eq(@sem.create_time_to_timestamp("9223372036854775808"), None)
  assert_eq(@sem.parse_int64_str("18446744073709551616"), None)
  assert_eq(@sem.parse_int64_str("-9223372036854775808"), None)
  assert_eq(@sem.parse_int64_str("9223372036854775807"), Some(9223372036854775807L))
}

test "位置恒滚动，不把 p1/p5 猜成顶部底部" {
  assert_eq(@sem.placement_of(), @v3.Placement::PLACEMENT_SCROLL_RTL)
  assert_true(@sem.is_lossless_placement(@v3.Placement::PLACEMENT_SCROLL_RTL))
  assert_false(@sem.is_lossless_placement(@v3.Placement::PLACEMENT_TOP))
  assert_false(@sem.is_lossless_placement(@v3.Placement::PLACEMENT_BOTTOM))
  assert_false(@sem.is_lossless_placement(@v3.Placement::PLACEMENT_SCROLL_LTR))
}
