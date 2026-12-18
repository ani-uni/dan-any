test "平台常量与载荷键带平台前缀" {
  assert_eq(@sem.MIGU_PLATFORM, "migu")
  assert_eq(@sem.MIGU_EXT_RAW, "migu.raw")
  assert_eq(@sem.MIGU_EXT_STYLE, "migu.style")
  assert_eq(@sem.MIGU_EXT_SIGNALS, "migu.signals")
  assert_eq(@sem.MIGU_EXT_META, "migu.meta")
  assert_eq(@dan_any.RESTORED_CARRIER_EXT_TYPE, "dan_any.restored_carrier")
}

test "type 位置映射：4底 5顶 其余滚动" {
  assert_eq(@sem.placement_of("4"), @v3.Placement::PLACEMENT_BOTTOM)
  assert_eq(@sem.placement_of("5"), @v3.Placement::PLACEMENT_TOP)
  assert_eq(@sem.placement_of("6"), @v3.Placement::PLACEMENT_SCROLL_RTL)
  assert_eq(@sem.placement_of("0"), @v3.Placement::PLACEMENT_SCROLL_RTL)
  assert_eq(@sem.placement_of(""), @v3.Placement::PLACEMENT_SCROLL_RTL)
  assert_eq(@sem.placement_of("999"), @v3.Placement::PLACEMENT_SCROLL_RTL)
}

test "type 数值形态映射" {
  assert_eq(@sem.placement_of_int(4L), @v3.Placement::PLACEMENT_BOTTOM)
  assert_eq(@sem.placement_of_int(5L), @v3.Placement::PLACEMENT_TOP)
  assert_eq(@sem.placement_of_int(6L), @v3.Placement::PLACEMENT_SCROLL_RTL)
}

test "Placement 反推 type：默认滚动" {
  assert_eq(@sem.placement_to_type(@v3.Placement::PLACEMENT_BOTTOM), "4")
  assert_eq(@sem.placement_to_type(@v3.Placement::PLACEMENT_TOP), "5")
  assert_eq(@sem.placement_to_type(@v3.Placement::PLACEMENT_SCROLL_RTL), "6")
  assert_eq(@sem.placement_to_type(@v3.Placement::PLACEMENT_SCROLL_LTR), "6")
  assert_eq(@sem.placement_to_type(@v3.Placement::PLACEMENT_UNSPECIFIED), "6")
}

test "playtime 秒→毫秒" {
  assert_eq(@sem.playtime_to_position_ms(0L), Some(0U))
  assert_eq(@sem.playtime_to_position_ms(1L), Some(1000U))
  assert_eq(@sem.playtime_to_position_ms(22L), Some(22000U))
  assert_eq(@sem.playtime_to_position_ms(4294967L), Some(4294967000U))
}

test "playtime 负数与超 uint32 上限置空" {
  assert_eq(@sem.playtime_to_position_ms(-1L), None)
  assert_eq(@sem.playtime_to_position_ms(4294968L), None)
  assert_eq(@sem.playtime_to_position_ms(9223372036854776L), None)
}

test "position_ms→playtime 整秒" {
  assert_eq(@sem.position_ms_to_playtime(22000U), 22L)
  assert_eq(@sem.position_ms_to_playtime(22999U), 22L)
  assert_true(@sem.is_whole_second(22000U))
  assert_false(@sem.is_whole_second(22999U))
}

test "tsl 毫秒→Timestamp" {
  let ts = @sem.tsl_to_timestamp(1794310072286L).unwrap()
  assert_eq(ts.seconds, 1794310072L)
  assert_eq(ts.nanos, 286000000)
  assert_eq(@sem.timestamp_to_tsl(ts), "1794310072286")
}

test "tsl 非法值置空" {
  assert_eq(@sem.tsl_to_timestamp(0L), None)
  assert_eq(@sem.tsl_to_timestamp(-1000L), None)
  assert_eq(@sem.tsl_to_timestamp(100000000000L), None)
  assert_eq(@sem.tsl_to_timestamp(9999999999999L), None)
}

test "颜色解析：带/不带 # 与大写小写" {
  assert_eq(@sem.parse_color("FBFFFF"), Some(0xFBFFFFL))
  assert_eq(@sem.parse_color("#FBFFFF"), Some(0xFBFFFFL))
  assert_eq(@sem.parse_color("#fbffff"), Some(0xFBFFFFL))
  assert_eq(@sem.parse_color("000000"), Some(0L))
  assert_eq(@sem.parse_color("FFFFFF"), Some(0xFFFFFFL))
  assert_eq(@sem.parse_color(@sem.MIGU_DEFAULT_COLOR), Some(0xFBFFFFL))
}

test "颜色解析非法形态" {
  assert_eq(@sem.parse_color(""), None)
  assert_eq(@sem.parse_color("FFF"), None)
  assert_eq(@sem.parse_color("#FFF"), None)
  assert_eq(@sem.parse_color("GGGGGG"), None)
  assert_eq(@sem.parse_color("1234567"), None)
}

test "RGB→ARGB 与 hex" {
  assert_eq(@sem.rgb_to_argb(0xFBFFFFU), 0xFFFBFFFFU)
  assert_eq(@sem.rgb_value_to_argb(0xFBFFFFL), 4294705151U)
  assert_eq(@sem.rgb_of(0xFFFBFFFFU), 0xFBFFFFU)
  assert_eq(@sem.rgb_to_hex(0xFBFFFFU), "#FBFFFF")
  assert_eq(@sem.rgb_to_hex(0U), "#000000")
}

test "colorList 逗号串拆分" {
  let c = @sem.split_color_list("#FAD29A,#FFCB8A,#FEB775")
  assert_eq(c.length(), 3)
  assert_eq(c[0], "#FAD29A")
  assert_eq(c[2], "#FEB775")
  assert_true(@sem.is_gradient(c.length()))
  assert_false(@sem.is_gradient(@sem.split_color_list("#FBFFFF").length()))
}

test "渐变方向坐标合法性" {
  assert_true(@sem.is_valid_point(0.0))
  assert_true(@sem.is_valid_point(1.0))
  assert_true(@sem.is_valid_point(0.5))
  assert_false(@sem.is_valid_point(-0.1))
  assert_false(@sem.is_valid_point(1.1))
}

test "计数字段合法性" {
  assert_true(@sem.is_valid_counter(0L))
  assert_true(@sem.is_valid_counter(5L))
  assert_false(@sem.is_valid_counter(-1L))
  assert_false(@sem.is_valid_counter(4294967296L))
}
