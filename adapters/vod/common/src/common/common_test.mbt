// VOD JSON（dmku / yzmplayer）语义映射：先写失败测试，再实现。

///|
test "mode：dmku 三值 → placement" {
  assert_eq(@common.mode_to_placement("right"), @v3.PLACEMENT_SCROLL_RTL)
  assert_eq(@common.mode_to_placement("top"), @v3.PLACEMENT_TOP)
  assert_eq(@common.mode_to_placement("bottom"), @v3.PLACEMENT_BOTTOM)
  // 未知 mode：按 v2 回退滚动（dmku 官方丢弃，但 v3 不静默丢数据）
  assert_eq(@common.mode_to_placement("unknown"), @v3.PLACEMENT_SCROLL_RTL)
}

///|
test "placement → dmku mode（严格输出交集）" {
  assert_eq(@common.placement_to_mode(@v3.PLACEMENT_SCROLL_RTL), "right")
  assert_eq(@common.placement_to_mode(@v3.PLACEMENT_TOP), "top")
  assert_eq(@common.placement_to_mode(@v3.PLACEMENT_BOTTOM), "bottom")
  assert_eq(@common.placement_to_mode(@v3.PLACEMENT_SCROLL_LTR), "right")
  assert_eq(@common.placement_to_mode(@v3.PLACEMENT_UNSPECIFIED), "right")
}

///|
test "颜色：dmku 原生形态解析为不透明 ARGB" {
  assert_eq(@common.parse_color("#00FFAA"), Some(0xFF00FFAAU))
  assert_eq(@common.parse_color("#0FA"), Some(0xFF00FFAAU))
  assert_eq(@common.parse_color("rgb(0, 255, 170)"), Some(0xFF00FFAAU))
  assert_eq(@common.parse_color("00FFAA"), Some(0xFF00FFAAU))
  assert_eq(@common.parse_color(""), None)
  assert_eq(@common.parse_color("red"), None)
}

///|
test "颜色导出：严格 6 位大写 #RRGGBB（双方都能解析）" {
  assert_eq(@common.format_color(0xFF00FFAAU), "#00FFAA")
  assert_eq(@common.format_color(0xFFFFFFFFU), "#FFFFFF")
}

///|
test "时间：十进制秒精确转毫秒（最近毫秒半值远离零）" {
  assert_eq(@common.parse_seconds_ms("1.25"), Some(1250U))
  assert_eq(@common.parse_seconds_ms("0.0005"), Some(1U)) // 半值远离零
  assert_eq(@common.parse_seconds_ms("1.2345"), Some(1235U))
  assert_eq(@common.parse_seconds_ms("2"), Some(2000U))
  assert_eq(@common.parse_seconds_ms("-1"), None)
  assert_eq(@common.parse_seconds_ms("1.5e3"), None)
}

///|
test "字号：dmku 小数 px 解析为整数（四舍五入）+ 原值另存" {
  assert_eq(@common.parse_font_size("27.5px"), Some(28U))
  assert_eq(@common.parse_font_size("25px"), Some(25U))
  assert_eq(@common.parse_font_size("24.4px"), Some(24U))
  assert_eq(@common.parse_font_size("px"), None)
  assert_eq(@common.parse_font_size("25em"), None)
}

///|
test "导出时间：毫秒 → 秒的最短十进制" {
  assert_eq(@common.format_seconds(1250U), "1.25")
  assert_eq(@common.format_seconds(2000U), "2")
  assert_eq(@common.format_seconds(10U), "0.01")
}

///|
test "审查I5：parse_font_size 顶端四舍五入不回绕" {
  // 4294967.295px → ms=4294967295，+500 会回绕成 499 → 0px（旧 bug）
  assert_eq(@common.parse_font_size("4294967.295px"), Some(4294967U))
  assert_eq(@common.parse_font_size("24.4995px"), Some(24U))
}

///|
test "审查Minor：rgb 分量超长（Int64 回绕）被拒绝" {
  assert_eq(@common.parse_color("rgb(18446744073709551616,0,0)"), None)
  assert_eq(@common.parse_color("rgb(999,0,0)"), None)
}
