// 芒果TV 语义映射辅助测试。
// 期望值来源：APHONE APK 的 TypeValue/PosValue 常量 + getType() 中文名、
// 官方 PC 前端 al()/setHover()/setBack() 判据、v2 transMode(fmt="mgtv")。

///|
test "type_to_tags：普通与本地普通不打 tag" {
  assert_true(@sem.type_to_tags(0).is_empty())
  assert_true(@sem.type_to_tags(-1).is_empty()) // LOCAL_NORMAL
  assert_true(@sem.type_to_tags(255).is_empty()) // LOCAL_NORMAL（APHONE 常量值）
  assert_true(@sem.type_to_tags(400).is_empty()) // LIVE_ROOM_USER
  assert_true(@sem.type_to_tags(401).is_empty()) // LIVE_ROOM_PRESENTER
  assert_true(@sem.type_to_tags(402).is_empty()) // LIVE_ROOM_YELLING
}

///|
test "type_to_tags：交互类（角色/明星/AI官方/社交明星）" {
  for t in [2, 3, 4, 5, 6] {
    let tags = @sem.type_to_tags(t)
    assert_eq(tags.length(), 1)
    assert_eq(tags[0], @v3.Tag::TAG_INTERACTIVE)
  }
}

///|
test "type_to_tags：特殊渲染类 → TAG_ADVANCED" {
  for t in [1, 7, 8, 9, 11, 12, 13, 14, 15, 16, 17, 18, 19, 20] {
    let tags = @sem.type_to_tags(t)
    assert_eq(tags.length(), 1)
    assert_eq(tags[0], @v3.Tag::TAG_ADVANCED)
  }
}

///|
test "type_to_tags：本地镜像特效同样 TAG_ADVANCED" {
  for t in [-12, -13, -14, -15, -16, -17, -18, -19, -20] {
    assert_eq(@sem.type_to_tags(t), [@v3.Tag::TAG_ADVANCED])
  }
  // APHONE 的 LOCAL_* 正数常量
  for t in [236, 237, 238, 239, 240, 241, 242, 243, 244] {
    assert_eq(@sem.type_to_tags(t), [@v3.Tag::TAG_ADVANCED])
  }
}

///|
test "type_to_tags：本地明星/角色是纯文本（不加 tag）" {
  assert_true(@sem.type_to_tags(-2).is_empty()) // LOCAL_STAR
  assert_true(@sem.type_to_tags(-3).is_empty()) // LOCAL_ROLE
  assert_true(@sem.type_to_tags(-7).is_empty()) // LOCAL_PK
  assert_true(@sem.type_to_tags(253).is_empty())
  assert_true(@sem.type_to_tags(254).is_empty())
}

///|
test "type_needs_native 与 TAG_ADVANCED 永不分歧" {
  // 覆盖全部已知值 + 若干未知值
  for t in [
    0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 11, 12, 13, 14, 15, 16, 17, 18, 19, 20, 400,
    401, 402, 236, 237, 238, 239, 240, 241, 242, 243, 244, 249, 253, 254, 255, -1,
    -2, -3, -7, -12, -13, -14, -15, -16, -17, -18, -19, -20, 999, -99,
  ] {
    let has_advanced = @sem.type_to_tags(t).contains(@v3.Tag::TAG_ADVANCED)
    assert_eq(@sem.type_needs_native(t), has_advanced)
  }
}

///|
test "type_label：官方中文名（APHONE getType 解出）" {
  assert_eq(@sem.type_label(0), "普通弹幕")
  assert_eq(@sem.type_label(1), "广告弹幕")
  assert_eq(@sem.type_label(2), "明星弹幕")
  assert_eq(@sem.type_label(3), "角色弹幕")
  assert_eq(@sem.type_label(12), "勋章弹幕")
  assert_eq(@sem.type_label(14), "波浪弹幕")
  assert_eq(@sem.type_label(18), "AI创建弹幕")
  assert_eq(@sem.type_label(20), "流星弹幕")
  assert_eq(@sem.type_label(400), "直播间用户弹幕")
  assert_eq(@sem.type_label(255), "普通弹幕-本地")
  assert_eq(@sem.type_label(-1), "普通弹幕-本地")
  // 未知值 → 空串（不编造）
  assert_eq(@sem.type_label(9999), "")
}

///|
test "type_is_local：APHONE isLocal 判定集合" {
  for t in [-1, -2, -3, -7, -12, -13, -14, -15, -16, -17, -18, -19, -20] {
    assert_true(@sem.type_is_local(t))
  }
  for t in [0, 1, 2, 3, 12, 14, 18, 255, 236, 400] {
    assert_false(@sem.type_is_local(t))
  }
}

///|
test "position_to_placement：官方 ut/PosValue 枚举" {
  assert_eq(@sem.position_to_placement(0), Some(@v3.PLACEMENT_SCROLL_RTL))
  assert_eq(@sem.position_to_placement(1), Some(@v3.PLACEMENT_TOP))
  assert_eq(@sem.position_to_placement(2), Some(@v3.PLACEMENT_BOTTOM))
  // 越界返回 None（v2 静默折叠）
  assert_eq(@sem.position_to_placement(3), None)
  assert_eq(@sem.position_to_placement(-1), None)
}

///|
test "placement_to_position：逆向、UNSPECIFIED、SCROLL_LTR 都折叠为 0" {
  assert_eq(@sem.placement_to_position(@v3.PLACEMENT_SCROLL_RTL), 0)
  assert_eq(@sem.placement_to_position(@v3.PLACEMENT_TOP), 1)
  assert_eq(@sem.placement_to_position(@v3.PLACEMENT_BOTTOM), 2)
  // 芒果无逆向弹幕
  assert_eq(@sem.placement_to_position(@v3.PLACEMENT_SCROLL_LTR), 0)
  assert_eq(@sem.placement_to_position(@v3.PLACEMENT_UNSPECIFIED), 0)
}

///|
test "placement_to_position / position_to_placement：0/1/2 精确往返" {
  for p in [0, 1, 2] {
    let pl = @sem.position_to_placement(p).unwrap()
    assert_eq(@sem.placement_to_position(pl), p)
  }
}

///|
test "color_is_absent：只有三通道全 -1 才算不存在" {
  assert_true(@sem.color_is_absent(-1, -1, -1))
  assert_false(@sem.color_is_absent(-1, 0, 0))
  assert_false(@sem.color_is_absent(0, -1, 0))
  assert_false(@sem.color_is_absent(255, 255, 255))
}

///|
test "rgb_to_color：合法三通道拼不透明 ARGB，含 -1 返回 None" {
  assert_eq(@sem.rgb_to_color(255, 255, 255), Some(4294967295U))
  assert_eq(@sem.rgb_to_color(255, 0, 0), Some(4294901760U))
  assert_eq(@sem.rgb_to_color(0, 255, 0), Some(4278255360U))
  assert_eq(@sem.rgb_to_color(0, 0, 255), Some(4278190335U))
  // 实测样本的左端色（117<<16 | 223<<8 | 255）
  assert_eq(@sem.rgb_to_color(117, 223, 255), Some(4285915135U))
  // -1 哨兵不是合法通道
  assert_eq(@sem.rgb_to_color(-1, -1, -1), None)
  assert_eq(@sem.rgb_to_color(-1, 0, 0), None)
  // 越界
  assert_eq(@sem.rgb_to_color(256, 0, 0), None)
  assert_eq(@sem.rgb_to_color(0, 0, -2), None)
}

///|
test "is_gradient：官方 al() 判据（右端全 -1 = 纯色）" {
  // 纯色：右端全 -1
  assert_false(@sem.is_gradient(255, 255, 255, -1, -1, -1))
  // 渐变：右端存在且不同（实测样本 117,223,255 → 196,124,255）
  assert_true(@sem.is_gradient(117, 223, 255, 196, 124, 255))
  // 右端与左端完全相同 → 视觉等价，不算渐变
  assert_false(@sem.is_gradient(255, 0, 0, 255, 0, 0))
  // 只是部分通道相同仍是渐变
  assert_true(@sem.is_gradient(255, 0, 0, 255, 0, 1))
}

///|
test "flag_to_theme_kind：APHONE FLAG_* 常量" {
  assert_eq(@sem.flag_to_theme_kind(6), "theme")
  assert_eq(@sem.flag_to_theme_kind(7), "mg_card_theme")
  assert_eq(@sem.flag_to_theme_kind(9), "super_vip_theme")
  assert_eq(@sem.flag_to_theme_kind(4), "super")
  assert_eq(@sem.flag_to_theme_kind(0), "")
  assert_eq(@sem.flag_to_theme_kind(8), "") // FLAG_IP_STATION 不是主题类
}

///|
test "time_ms_to_position_ms：time 已是毫秒，整数直取" {
  assert_eq(@sem.time_ms_to_position_ms(0L), Some(0U))
  assert_eq(@sem.time_ms_to_position_ms(1165L), Some(1165U))
  assert_eq(@sem.time_ms_to_position_ms(1734368L), Some(1734368U))
  assert_eq(@sem.time_ms_to_position_ms(4294967295L), Some(4294967295U))
  // 负数与溢出 → None（v2 静默当 0）
  assert_eq(@sem.time_ms_to_position_ms(-1L), None)
  assert_eq(@sem.time_ms_to_position_ms(4294967296L), None)
}

///|
test "channel_is_valid：官方 clampColor 语义" {
  assert_true(@sem.channel_is_valid(0))
  assert_true(@sem.channel_is_valid(255))
  assert_false(@sem.channel_is_valid(-1))
  assert_false(@sem.channel_is_valid(256))
}

///|
test "parse_int64_str：容忍空白与正负号" {
  assert_eq(@sem.parse_int64_str("123"), Some(123L))
  assert_eq(@sem.parse_int64_str("  -45  "), Some(-45L))
  assert_eq(@sem.parse_int64_str(""), None)
  assert_eq(@sem.parse_int64_str("12a"), None)
}

///|
test "format_hex_color：恒 6 位大写 hex" {
  assert_eq(@sem.format_hex_color(16777215U), "#FFFFFF")
  assert_eq(@sem.format_hex_color(255U), "#0000FF")
  assert_eq(@sem.format_hex_color(0U), "#000000")
}
