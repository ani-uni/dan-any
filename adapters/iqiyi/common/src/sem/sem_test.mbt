///|
test "contentType → Placement：官方 fixedPosition 五类" {
  assert_eq(@sem.content_type_to_placement(0), @v3.PLACEMENT_SCROLL_RTL)
  assert_eq(@sem.content_type_to_placement(2), @v3.PLACEMENT_SCROLL_RTL)
  assert_eq(@sem.content_type_to_placement(8), @v3.PLACEMENT_SCROLL_RTL)
  assert_eq(@sem.content_type_to_placement(9), @v3.PLACEMENT_SCROLL_RTL)
  assert_eq(@sem.content_type_to_placement(100), @v3.PLACEMENT_TOP)
  assert_eq(@sem.content_type_to_placement(108), @v3.PLACEMENT_TOP)
  assert_eq(@sem.content_type_to_placement(200), @v3.PLACEMENT_BOTTOM)
  assert_eq(@sem.content_type_to_placement(208), @v3.PLACEMENT_BOTTOM)
}

///|
test "contentType 越界（305/10/未知）不静默当滚动" {
  assert_eq(
    @sem.content_type_to_placement(305),
    @v3.PLACEMENT_UNSPECIFIED,
  )
  assert_eq(@sem.content_type_to_placement(10), @v3.PLACEMENT_UNSPECIFIED)
  assert_eq(@sem.content_type_to_placement(999), @v3.PLACEMENT_UNSPECIFIED)
  assert_false(@sem.is_known_content_type(305))
  assert_true(@sem.is_known_content_type(100))
}

///|
test "Placement → contentType 导出（官方 positionContentType）" {
  assert_eq(@sem.placement_to_content_type(@v3.PLACEMENT_TOP), 100)
  assert_eq(
    @sem.placement_to_content_type(@v3.PLACEMENT_BOTTOM),
    200,
  )
  assert_eq(
    @sem.placement_to_content_type(@v3.PLACEMENT_SCROLL_RTL),
    0,
  )
  assert_eq(
    @sem.placement_to_content_type(@v3.PLACEMENT_SCROLL_LTR),
    0,
  )
  assert_eq(
    @sem.placement_to_content_type(@v3.PLACEMENT_UNSPECIFIED),
    0,
  )
}

///|
test "contentType 语义族" {
  assert_eq(@sem.content_type_family(108), "top_role")
  assert_eq(@sem.content_type_family(305), "surround_portrait")
  assert_eq(@sem.content_type_family(77), "unknown")
}

///|
test "specialEffectType 仅 1/2/3 是特效（官方 normalizeEffect）" {
  assert_true(@sem.is_effect_type(1))
  assert_true(@sem.is_effect_type(2))
  assert_true(@sem.is_effect_type(3))
  assert_false(@sem.is_effect_type(0))
  assert_false(@sem.is_effect_type(4))
  assert_false(@sem.is_effect_type(-1))
}

///|
test "颜色严格 6 位 hex（大小写均接受）" {
  assert_eq(@sem.parse_color_argb("ffffff"), Some(16777215U))
  assert_eq(@sem.parse_color_argb("FFFFFF"), Some(16777215U))
  assert_eq(@sem.parse_color_argb("20fff3"), Some(2162675U))
  assert_eq(@sem.parse_color_argb(" 00ff10 "), Some(65296U))
}

///|
test "颜色非法输入回退信号（None）：非 hex/长度不符/# 前缀" {
  assert_eq(@sem.parse_color_argb(""), None)
  assert_eq(@sem.parse_color_argb("zzzzzz"), None)
  assert_eq(@sem.parse_color_argb("fff"), None)
  assert_eq(@sem.parse_color_argb("#ffffff"), None)
  assert_eq(@sem.parse_color_argb("ffffffff"), None)
}

///|
test "颜色导出恒 6 位大写（官方大小写混用，v3 统一）" {
  assert_eq(@sem.format_color_hex(16777215U), "FFFFFF")
  assert_eq(@sem.format_color_hex(2162675U), "20FFF3")
  assert_eq(@sem.format_color_hex(0U), "000000")
}

///|
test "showTime 秒 → 毫秒" {
  assert_eq(@sem.seconds_to_ms("0"), Some(0U))
  assert_eq(@sem.seconds_to_ms("1"), Some(1000U))
  assert_eq(@sem.seconds_to_ms("6779"), Some(6779000U))
  assert_eq(@sem.seconds_to_ms("-1"), None)
  assert_eq(@sem.seconds_to_ms("abc"), None)
  assert_eq(@sem.seconds_to_ms(""), None)
}

///|
test "毫秒 → showTime 秒（最近秒，半值向上）" {
  assert_eq(@sem.ms_to_seconds_str(0U), "0")
  assert_eq(@sem.ms_to_seconds_str(999U), "1")
  assert_eq(@sem.ms_to_seconds_str(500U), "1")
  assert_eq(@sem.ms_to_seconds_str(499U), "0")
  assert_eq(@sem.ms_to_seconds_str(65500U), "66")
}

///|
test "addTime 13 位毫秒 → Timestamp" {
  match @sem.parse_add_time_ms("1626608551914") {
    Some(ts) => {
      assert_eq(ts.seconds, 1626608551L)
      assert_eq(ts.nanos, 914000000)
    }
    None => fail("应解析成功")
  }
  assert_eq(@sem.parse_add_time_ms("0"), None)
  assert_eq(@sem.parse_add_time_ms("-1"), None)
  assert_eq(@sem.parse_add_time_ms("abc"), None)
  assert_eq(@sem.parse_add_time_ms("99999999999999"), None)
}

///|
test "contentId 前 13 位推导发送时间（XML 源无 addTime）" {
  // 实测样本：contentId 前 13 位 == addTime
  assert_eq(
    @sem.timestamp_from_content_id("1626608551914007805"),
    Some(1626608551914L),
  )
  assert_eq(@sem.timestamp_from_content_id("12345"), None)
  assert_eq(@sem.timestamp_from_content_id("abcdefghijklmnop"), None)
}

///|
test "weight：v2 like_diss 净分与百分位" {
  assert_eq(@sem.like_diss_score(47, 0, 9), 38)
  assert_eq(@sem.like_diss_score(2, 0, 0), 2)
  let sorted : Array[Int] = [1, 2, 3, 4, 5, 6, 7, 8, 9, 10]
  match @sem.percentile_950(sorted) {
    Some((hi, mid, lo)) => {
      assert_eq(hi, 10)
      assert_eq(mid, 6)
      assert_eq(lo, 1)
    }
    None => fail("非空数组应有百分位")
  }
  assert_eq(@sem.percentile_950([]), None)
}

///|
test "weight：v2 阈值表 10..2 与未知档位 0" {
  let p1 = Some((10, 6, 1))
  let p2 = Some((8, 4, 1))
  let p3 = Some((5, 3, 1))
  assert_eq(@sem.level_to_weight(1, 11, p1, p2, p3), 10)
  assert_eq(@sem.level_to_weight(1, 7, p1, p2, p3), 9)
  assert_eq(@sem.level_to_weight(1, 1, p1, p2, p3), 8)
  assert_eq(@sem.level_to_weight(2, 9, p1, p2, p3), 7)
  assert_eq(@sem.level_to_weight(2, 5, p1, p2, p3), 6)
  assert_eq(@sem.level_to_weight(2, 0, p1, p2, p3), 5)
  assert_eq(@sem.level_to_weight(3, 6, p1, p2, p3), 4)
  assert_eq(@sem.level_to_weight(3, 4, p1, p2, p3), 3)
  assert_eq(@sem.level_to_weight(3, 0, p1, p2, p3), 2)
  assert_eq(@sem.level_to_weight(0, 100, p1, p2, p3), 0)
  assert_eq(@sem.level_to_weight(4, 100, p1, p2, p3), 0)
}

///|
test "数值解析：整数字符串与越界" {
  assert_eq(@sem.parse_int_str("0"), Some(0))
  assert_eq(@sem.parse_int_str("108"), Some(108))
  assert_eq(@sem.parse_int_str("-5"), Some(-5))
  assert_eq(@sem.parse_int_str("2147483648"), None)
  assert_eq(@sem.parse_int_str(""), None)
  assert_eq(@sem.parse_int64_str("9999999999999"), Some(9999999999999L))
}
