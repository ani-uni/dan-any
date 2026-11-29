// 腾讯视频语义映射辅助测试。
// 期望值来源：官方 APK 生成代码（TrackType/BarrageQualityType 枚举）、
// 官方消费方类（ht1.a.i() 只读 gradient_colors[0]）、线上 73117 条实测统计。

///|
/// 依据：APK `publisherpanel/dataprovider/b.java:222-224` 把"顶部"选项
/// (`BARRAGE_POSITION_TYPE_MIDDLE`) 发送为 `TRACK_TYPE_VERTICAL`；
/// `GetRichData.data.barrage_positions=[{position_type:1,name:"顶部"}]`。
/// 线上 `track_type=1` 的 57 条全是 content_score=10000/show_weight=10 的高赞精选。
test "track_to_placement：0→SCROLL_RTL，1→TOP（顶部弹幕，不是竖排）" {
  assert_eq(@sem.track_to_placement(0), @v3.PLACEMENT_SCROLL_RTL)
  assert_eq(@sem.track_to_placement(1), @v3.PLACEMENT_TOP)
  // 未知值 UNSPECIFIED（不伪造为滚动，也不伪造为顶部）
  assert_eq(@sem.track_to_placement(2), @v3.PLACEMENT_UNSPECIFIED)
  assert_eq(@sem.track_to_placement(-1), @v3.PLACEMENT_UNSPECIFIED)
}

///|
test "placement_to_track：SCROLL_RTL→0、TOP→1、BOTTOM 无对应值回落 0" {
  assert_eq(@sem.placement_to_track(@v3.PLACEMENT_SCROLL_RTL), 0)
  assert_eq(@sem.placement_to_track(@v3.PLACEMENT_TOP), 1)
  // 底部弹幕在腾讯协议里没有任何证据（barrage_positions 只给了"顶部"）
  assert_eq(@sem.placement_to_track(@v3.PLACEMENT_BOTTOM), 0)
  assert_eq(@sem.placement_to_track(@v3.PLACEMENT_UNSPECIFIED), 0)
}

///|
test "is_top：只有 1 是顶部弹幕" {
  assert_true(@sem.is_top(1))
  assert_false(@sem.is_top(0))
  assert_false(@sem.is_top(9))
}

///|
test "parse_hex_rgb：6 位 hex（含 # 与大小写）→ 0xAARRGGBB" {
  assert_eq(@sem.parse_hex_rgb("ffffff"), Some(0xFFFFFFFFU))
  assert_eq(@sem.parse_hex_rgb("#ffffff"), Some(0xFFFFFFFFU))
  assert_eq(@sem.parse_hex_rgb("CD87FF"), Some(0xFFCD87FFU))
  assert_eq(@sem.parse_hex_rgb("cd87ff"), Some(0xFFCD87FFU))
  assert_eq(@sem.parse_hex_rgb("000000"), Some(0xFF000000U))
}

///|
test "parse_hex_rgb：非法输入返回 None（不伪造默认色）" {
  assert_true(@sem.parse_hex_rgb("").is_none())
  assert_true(@sem.parse_hex_rgb("fff").is_none()) // 3 位简写不接受
  assert_true(@sem.parse_hex_rgb("ffffff00").is_none()) // 8 位有 alpha 歧义，不接受
  assert_true(@sem.parse_hex_rgb("gggggg").is_none())
  assert_true(@sem.parse_hex_rgb("fffff").is_none())
}

///|
test "color_to_hex：0xAARRGGBB → 小写 rrggbb（官方 JSON 形态）" {
  assert_eq(@sem.color_to_hex(0xFFFFFFFFU), "ffffff")
  assert_eq(@sem.color_to_hex(0xFFCD87FFU), "cd87ff")
  assert_eq(@sem.color_to_hex(0xFF000000U), "000000")
  assert_eq(@sem.color_to_hex(0xFF6022AAU), "6022aa")
}

///|
test "hex 往返：parse_hex_rgb ∘ color_to_hex 恒等" {
  for c in [0xFF000000U, 0xFFFFFFFFU, 0xFFCD87FFU, 0xFF196440U, 0xFFFBF076U] {
    let back = @sem.parse_hex_rgb(@sem.color_to_hex(c))
    assert_eq(back, Some(c))
  }
}

///|
test "is_gradient：腾讯判据是两端不同（不是 -1 哨兵）" {
  assert_false(@sem.is_gradient(0xFFFFFFFFU, 0xFFFFFFFFU))
  assert_true(@sem.is_gradient(0xFFCD87FFU, 0xFFFBF076U))
}

///|
test "ms_to_position_ms：毫秒直取，负数/超限返回 None" {
  assert_eq(@sem.ms_to_position_ms(0L), Some(0U))
  assert_eq(@sem.ms_to_position_ms(61000L), Some(61000U))
  assert_eq(@sem.ms_to_position_ms(4294967295L), Some(4294967295U))
  assert_true(@sem.ms_to_position_ms(-1L).is_none())
  assert_true(@sem.ms_to_position_ms(4294967296L).is_none())
}

///|
test "unix_secs_to_timestamp：nanos 恒 0（秒级源）" {
  let (s, n) = @sem.unix_secs_to_timestamp(1795863293L)
  assert_eq(s, 1795863293L)
  assert_eq(n, 0)
}

///|
test "parse_gradient_pair / parse_primary_color：官方只认 gradient_colors[0]" {
  let style = "{\"color\":\"ffffff\",\"gradient_colors\":[\"ff53fd\",\"fbf076\"],\"position\":1}"
  // 主色必须是 gradient_colors[0]（ff53fd），不是 color（ffffff）
  assert_eq(@sem.parse_primary_color(style), Some("ff53fd"))
  match @sem.parse_gradient_pair(style) {
    Some((l, r)) => {
      assert_eq(l, "ff53fd")
      assert_eq(r, "fbf076")
    }
    None => fail("应解析出双端")
  }
}

///|
test "parse_primary_color：无 gradient 时回退 color" {
  assert_eq(@sem.parse_primary_color("{\"color\":\"CD87FF\"}"), Some("CD87FF"))
}

///|
test "parse_gradient_pair：单元素复制成两端（官方 constant 形态）" {
  match @sem.parse_gradient_pair("{\"gradient_colors\":[\"abcdef\"]}") {
    Some((l, r)) => {
      assert_eq(l, "abcdef")
      assert_eq(r, "abcdef")
    }
    None => fail("单元素应复制")
  }
}

///|
test "parse_primary_color / parse_gradient_pair：非法 JSON 返回 None" {
  assert_true(@sem.parse_primary_color("").is_none())
  assert_true(@sem.parse_primary_color("not json").is_none())
  assert_true(@sem.parse_gradient_pair("not json").is_none())
  assert_true(@sem.parse_gradient_pair("{}").is_none())
  assert_true(@sem.parse_gradient_pair("{\"gradient_colors\":[]}").is_none())
}

///|
test "parse_position_raw：只作原样保留（语义未确认）" {
  assert_eq(@sem.parse_position_raw("{\"position\":1}"), Some(1))
  assert_eq(@sem.parse_position_raw("{\"position\":0}"), Some(0))
  assert_true(@sem.parse_position_raw("{}").is_none())
  assert_true(@sem.parse_position_raw("bad").is_none())
}
