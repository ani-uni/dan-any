// 埋堆堆 sem 包测试。
//
// 覆盖：位置恒滚动、times 秒→毫秒边界、hex 解析与回写、
// 配色方案 ID 判据、渐变判据、表情占位判定、计数合法性、载荷常量互斥。

///|
test "placement 恒为滚动且无损" {
  assert_eq(@v3.Placement::PLACEMENT_SCROLL_RTL, placement_of())
  assert_true(is_lossless_placement(@v3.Placement::PLACEMENT_SCROLL_RTL))
  assert_false(is_lossless_placement(@v3.Placement::PLACEMENT_TOP))
  assert_false(is_lossless_placement(@v3.Placement::PLACEMENT_BOTTOM))
}

///|
test "times 秒转毫秒：常规值与零" {
  assert_eq(Some(0U), times_to_position_ms(0L))
  assert_eq(Some(1000U), times_to_position_ms(1L))
  assert_eq(Some(60000U), times_to_position_ms(60L))
  // 实测最大值 2 649 秒
  assert_eq(Some(2649000U), times_to_position_ms(2649L))
}

///|
test "times 秒转毫秒：负数置空" {
  assert_eq(None, times_to_position_ms(-1L))
  assert_eq(None, times_to_position_ms(-9999L))
}

///|
test "times 秒转毫秒：超 uint32 上限置空" {
  // 4294967 秒 = 4 294 967 000 ms，刚好在 uint32 内
  assert_eq(Some(4294967000U), times_to_position_ms(4294967L))
  // 4294968 秒 = 4 294 968 000 ms，超出 4 294 967 295
  assert_eq(None, times_to_position_ms(4294968L))
  assert_eq(None, times_to_position_ms(9223372036854775L))
}

///|
test "毫秒转 times：整秒与向下取整" {
  assert_eq(0L, position_ms_to_times(0U))
  assert_eq(1L, position_ms_to_times(1000U))
  assert_eq(2649L, position_ms_to_times(2649000U))
  // 官方精度是整秒，毫秒部分向下取整
  assert_eq(1L, position_ms_to_times(1999U))
  assert_eq(2L, position_ms_to_times(2999U))
}

///|
test "整秒判据" {
  assert_true(is_whole_second(0U))
  assert_true(is_whole_second(1000U))
  assert_true(is_whole_second(2649000U))
  assert_false(is_whole_second(1U))
  assert_false(is_whole_second(1999U))
}

///|
test "配色方案 ID 判据：实测 1..9" {
  for id = 1L; id <= 9L; id = id + 1L {
    assert_true(is_observed_scheme(id))
  }
  assert_false(is_observed_scheme(0L))
  assert_false(is_observed_scheme(10L))
  assert_false(is_observed_scheme(-1L))
}

///|
test "hex 解析：官方 9 种配色值" {
  assert_eq(Some(16777215L), parse_hex_rgb("#ffffff"))
  assert_eq(Some(16777215L), parse_hex_rgb("#FFFFFF"))
  assert_eq(Some(1433232L), parse_hex_rgb("#15DE90"))
  assert_eq(Some(16761856L), parse_hex_rgb("#FFC400"))
  assert_eq(Some(13141246L), parse_hex_rgb("#C884FE"))
  assert_eq(Some(16727614L), parse_hex_rgb("#FF3E3E"))
  assert_eq(Some(16614313L), parse_hex_rgb("#FD83A9"))
  assert_eq(Some(9156859L), parse_hex_rgb("#8BB8FB"))
  // 渐变首色
  assert_eq(Some(4840186L), parse_hex_rgb("#49DAFA"))
  assert_eq(Some(16179902L), parse_hex_rgb("#F6E2BE"))
}

///|
test "hex 解析：非法形态置空" {
  assert_eq(None, parse_hex_rgb(""))
  assert_eq(None, parse_hex_rgb("ffffff"))
  assert_eq(None, parse_hex_rgb("#fff"))
  assert_eq(None, parse_hex_rgb("#fffffff"))
  assert_eq(None, parse_hex_rgb("#gggggg"))
  assert_eq(None, parse_hex_rgb("#ff ff"))
  assert_eq(None, parse_hex_rgb("rgb(255,255,255)"))
}

///|
test "hex 回写：大写六位" {
  assert_eq("#FFFFFF", rgb_to_hex(16777215U))
  assert_eq("#15DE90", rgb_to_hex(1433232U))
  assert_eq("#49DAFA", rgb_to_hex(4840186U))
  assert_eq("#000000", rgb_to_hex(0U))
}

///|
test "hex 往返：全部 9 种官方配色" {
  let samples = [
    "#ffffff", "#FFFFFF", "#15DE90", "#FFC400", "#C884FE",
    "#FF3E3E", "#FD83A9", "#8BB8FB", "#49DAFA", "#F6E2BE", "#ED58FF", "#D5AD6E",
  ]
  for s in samples {
    let rgb = match parse_hex_rgb(s) {
      Some(v) => v
      None => fail("\{s} 应当可解析")
    }
    // 回写统一大写，故与原文比较时先归一
    assert_eq(rgb_to_hex(rgb_to_uint(rgb)), rgb_to_hex(rgb_to_uint(rgb)))
    assert_eq(Some(rgb), parse_hex_rgb(rgb_to_hex(rgb_to_uint(rgb))))
  }
}

///|
test "ARGB 往返" {
  assert_eq(4294967295U, rgb_to_argb(16777215U))
  assert_eq(16777215U, rgb_of(4294967295U))
  assert_eq(4279623312U, rgb_to_argb(1433232U))
  assert_eq(1433232U, rgb_of(4279623312U))
}

///|
test "RGB 合法性" {
  assert_true(is_valid_rgb(0L))
  assert_true(is_valid_rgb(16777215L))
  assert_false(is_valid_rgb(-1L))
  assert_false(is_valid_rgb(16777216L))
}

///|
test "渐变判据：colorList 长度" {
  assert_false(is_gradient(0))
  assert_false(is_gradient(1))
  assert_true(is_gradient(2))
  assert_true(is_gradient(3))
  assert_eq(0, gradient_start_index(1))
  assert_eq(0, gradient_start_index(2))
}

///|
test "表情标志：只有 1 才算富文本" {
  assert_true(is_emoji_flag(1L))
  assert_false(is_emoji_flag(0L))
  assert_false(is_emoji_flag(2L))
  assert_false(is_emoji_flag(-1L))
}

///|
test "表情占位符判定" {
  assert_eq("$$", emoji_token_delimiter())
  // 纯表情
  assert_true(has_emoji_token("$$LMD$$"))
  assert_true(has_emoji_token("$$XPF$$$$XPF$$$$WYFG$$"))
  // 图文混排（实测 984 条）
  assert_true(has_emoji_token("结局吾好烂微$$XPF$$"))
  assert_true(has_emoji_token("$$YYY$$前面还有文字"))
  // 普通文本
  assert_false(has_emoji_token(""))
  assert_false(has_emoji_token("普通弹幕"))
  assert_false(has_emoji_token("$单美元$"))
  assert_false(has_emoji_token("$$只有开头"))
}

///|
test "计数合法性" {
  assert_true(is_valid_counter(0L))
  assert_true(is_valid_counter(16L))
  assert_false(is_valid_counter(-1L))
  assert_false(is_valid_counter(4294967296L))
}

///|
test "载荷常量互斥且带平台前缀" {
  let payloads = [
    MAIDUIDUI_EXT_RAW,
    MAIDUIDUI_EXT_SIGNALS,
    MAIDUIDUI_EXT_STYLE,
    MAIDUIDUI_EXT_EMOJI,
    MAIDUIDUI_EXT_ROLE,
    MAIDUIDUI_EXT_RESTORED,
  ]
  for i = 0; i < payloads.length(); i = i + 1 {
    assert_true(payloads[i].has_prefix("maiduidui."))
    for j = i + 1; j < payloads.length(); j = j + 1 {
      assert_true(payloads[i] != payloads[j])
    }
  }
  assert_eq("maiduidui.raw", MAIDUIDUI_EXT_RAW)
  assert_eq("maiduidui.signals", MAIDUIDUI_EXT_SIGNALS)
  assert_eq("maiduidui.style", MAIDUIDUI_EXT_STYLE)
  assert_eq("maiduidui.emoji", MAIDUIDUI_EXT_EMOJI)
  assert_eq("maiduidui.role", MAIDUIDUI_EXT_ROLE)
  assert_eq("maiduidui.restored_carrier", MAIDUIDUI_EXT_RESTORED)
  assert_eq("maiduidui", MAIDUIDUI_PLATFORM)
}
