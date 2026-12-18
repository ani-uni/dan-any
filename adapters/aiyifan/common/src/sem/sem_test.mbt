// 爱壹帆 / 酷播语义映射辅助测试。
// 期望值来源：
// - 官方 APK kubb-1-8-1.apk（com.ppde.ppcd.video.danmaku.b.<init> 的 position 分支）
// - 官方网页前端位置枚举 QP6B（Barrel=0 / FixTop=1 / FixBottom=2）
// - 2986 条线上真实样本（iyf-research/aiyifan-api-research.md）

///|
test "position_to_placement：官方三分支（APK b.<init> 字节码）" {
  // position==0 → mode 1 (ROLLING)
  assert_eq(@sem.position_to_placement(0), @v3.Placement::PLACEMENT_SCROLL_RTL)
  // position==1 → mode 5 (CENTER_TOP)
  assert_eq(@sem.position_to_placement(1), @v3.Placement::PLACEMENT_TOP)
  // position==2 → mode 4 (CENTER_BOTTOM)
  assert_eq(@sem.position_to_placement(2), @v3.Placement::PLACEMENT_BOTTOM)
}

///|
test "position_to_placement：越界一律滚动（官方 default 分支）" {
  for p in [3, 4, 5, 99, -1, -100] {
    assert_eq(@sem.position_to_placement(p), @v3.Placement::PLACEMENT_SCROLL_RTL)
  }
}

///|
test "placement_to_position：反向映射，LTR/UNSPECIFIED 折叠成滚动 0" {
  assert_eq(@sem.placement_to_position(@v3.Placement::PLACEMENT_TOP), 1)
  assert_eq(@sem.placement_to_position(@v3.Placement::PLACEMENT_BOTTOM), 2)
  assert_eq(@sem.placement_to_position(@v3.Placement::PLACEMENT_SCROLL_RTL), 0)
  assert_eq(@sem.placement_to_position(@v3.Placement::PLACEMENT_SCROLL_LTR), 0)
  assert_eq(@sem.placement_to_position(@v3.Placement::PLACEMENT_UNSPECIFIED), 0)
}

///|
test "position 双向映射闭合" {
  for p in [0, 1, 2] {
    assert_eq(@sem.placement_to_position(@sem.position_to_placement(p)), p)
  }
}

///|
test "is_valid_position" {
  assert_true(@sem.is_valid_position(0))
  assert_true(@sem.is_valid_position(1))
  assert_true(@sem.is_valid_position(2))
  assert_false(@sem.is_valid_position(3))
  assert_false(@sem.is_valid_position(-1))
}

///|
test "second_to_position_ms：线上真实毫秒值（3 位小数）" {
  // 实测样本原值（web-barrage-multi / big）
  assert_eq(@sem.second_to_position_ms(322.605), Some(322605U))
  assert_eq(@sem.second_to_position_ms(586.007), Some(586007U))
  assert_eq(@sem.second_to_position_ms(1099.643), Some(1099643U))
  assert_eq(@sem.second_to_position_ms(1.528), Some(1528U))
  assert_eq(@sem.second_to_position_ms(2745.332), Some(2745332U))
  assert_eq(@sem.second_to_position_ms(76.724), Some(76724U))
  assert_eq(@sem.second_to_position_ms(106.651), Some(106651U))
}

///|
test "second_to_position_ms：整型（App 通道）与零" {
  assert_eq(@sem.second_to_position_ms(0.0), Some(0U))
  assert_eq(@sem.second_to_position_ms(1.0), Some(1000U))
  assert_eq(@sem.second_to_position_ms(322.0), Some(322000U))
  assert_eq(@sem.second_to_position_ms(1240.0), Some(1240000U))
}

///|
test "second_to_position_ms：负数与超 uint32 → None（不截断）" {
  assert_true(@sem.second_to_position_ms(-1.0) is None)
  assert_true(@sem.second_to_position_ms(-0.001) is None)
  assert_true(@sem.second_to_position_ms(4294967.296) is None)
  assert_true(@sem.second_to_position_ms(1.0e10) is None)
}

///|
test "position_ms_to_second：导出形态往返" {
  assert_eq(@sem.position_ms_to_second(322605U), 322.605)
  assert_eq(@sem.position_ms_to_second(0U), 0.0)
  assert_eq(@sem.position_ms_to_second(1240000U), 1240.0)
}

///|
test "is_plausible_add_time：合法形态" {
  assert_true(@sem.is_plausible_add_time("2026-11-29T22:27:00"))
  assert_true(@sem.is_plausible_add_time("2023-06-24T04:53:00"))
  assert_true(@sem.is_plausible_add_time("1970-01-01T00:00:00"))
}

///|
test "is_plausible_add_time：畸形输入" {
  assert_false(@sem.is_plausible_add_time(""))
  assert_false(@sem.is_plausible_add_time("2026-11-29 22:27:00")) // 空格而非 T
  assert_false(@sem.is_plausible_add_time("2026-11-29T22:27:00Z")) // 带 Z（None）
  assert_false(@sem.is_plausible_add_time("2026/11/29T22:27:00"))
  assert_false(@sem.is_plausible_add_time("2026-11-29T22:27"))
  assert_false(@sem.is_plausible_add_time("not a date"))
  assert_false(@sem.is_plausible_add_time("2026-11-29T22-27-00"))
}

///|
test "parse_color_argb：6 位补不透明 FF（实测 2919/2986 条）" {
  assert_eq(@sem.parse_color_argb("#ffffff"), Some(4294967295U))
  assert_eq(@sem.parse_color_argb("#FFFFFF"), Some(4294967295U)) // 大小写都收
  assert_eq(@sem.parse_color_argb("#fe0000"), Some(4294836224U))
  assert_eq(@sem.parse_color_argb("#3bc529"), Some(4282107177U))
  assert_eq(@sem.parse_color_argb("#000000"), Some(4278190080U))
}

///|
test "parse_color_argb：8 位保留原 alpha（实测 10/2986 条）" {
  // #ffffffff = 白、不透明 → 与 #ffffff 同值（alpha=FF 时 8 位退化为 6 位语义）
  assert_eq(@sem.parse_color_argb("#ffffffff"), Some(4294967295U))
  // #ff00bacf = 蓝，alpha=FF → 与 #00bacf 同值（故往返必须靠 color_raw 保留形态）
  assert_eq(@sem.parse_color_argb("#ff00bacf"), Some(4278237903U))
  assert_eq(@sem.parse_color_argb("#00bacf"), Some(4278237903U))
  // #80000000 = 半透明黑，alpha=0x80（若强制 FF 会得到 4278190080）
  assert_eq(@sem.parse_color_argb("#80000000"), Some(2147483648U))
  assert_eq(@sem.parse_color_argb("#00ff0000"), Some(16711680U))
}

///|
test "parse_color_argb：空串/畸形/非法 → None（不伪造白色）" {
  assert_true(@sem.parse_color_argb("") is None) // 实测 57/2986 条
  assert_true(@sem.parse_color_argb("ffffff") is None) // 缺 #
  assert_true(@sem.parse_color_argb("#fff") is None) // 3 位
  assert_true(@sem.parse_color_argb("#fffff") is None) // 5 位
  assert_true(@sem.parse_color_argb("#ffffff0") is None) // 7 位
  assert_true(@sem.parse_color_argb("#gggggg") is None) // 非 hex
  assert_true(@sem.parse_color_argb("#fffff ") is None) // 尾随空格
  assert_true(@sem.parse_color_argb(" #ffffff") is None) // 前导空格
}

///|
test "rgb_of / alpha_of" {
  assert_eq(@sem.rgb_of(4294967295U), 16777215U)
  assert_eq(@sem.rgb_of(2147483648U), 0U)
  assert_eq(@sem.rgb_of(4278237903U), 47823U)
  assert_eq(@sem.alpha_of(4294967295U), 255U)
  assert_eq(@sem.alpha_of(2147483648U), 128U)
  assert_eq(@sem.alpha_of(16711680U), 0U)
}

///|
test "format_color_argb：alpha=FF → 6 位小写" {
  assert_eq(@sem.format_color_argb(4294967295U), "#ffffff")
  assert_eq(@sem.format_color_argb(4294836224U), "#fe0000")
  assert_eq(@sem.format_color_argb(4278190080U), "#000000")
}

///|
test "format_color_argb：alpha≠FF → 8 位（保留 alpha）" {
  assert_eq(@sem.format_color_argb(2147483648U), "#80000000")
  assert_eq(@sem.format_color_argb(16711680U), "#00ff0000")
  // alpha=FF 时 8 位输入规范化成 6 位输出 —— 形态差异必须靠 style.color_raw 保留
  assert_eq(@sem.format_color_argb(4278237903U), "#00bacf")
}

///|
test "颜色解析/格式化往返（规范形态闭合）" {
  for raw in [
    "#ffffff", "#fe0000", "#3bc529", "#000000", "#fffc00", "#ff7200",
    "#80000000", "#00ff0000", "#dda7e5",
  ] {
    let parsed = @sem.parse_color_argb(raw)
    assert_true(parsed is Some(_))
    match parsed {
      Some(c) => assert_eq(@sem.format_color_argb(c), raw)
      None => abort("unreachable")
    }
  }
}

///|
test "alpha=FF 的 8 位输入不往返（必须靠 style.color_raw 保留原形态）" {
  // 实测样本含 #ffffffff 与 #ff00bacf —— 二者 alpha 都是 FF，
  // 解析后与 6 位形态同值，格式化只能给出 6 位。
  // 这不是缺陷：适配器把原串无条件存进 aiyifan.style.color_raw，导出整段回放。
  assert_eq(@sem.format_color_argb(@sem.parse_color_argb("#ff00bacf").unwrap()), "#00bacf")
  assert_eq(@sem.format_color_argb(@sem.parse_color_argb("#ffffffff").unwrap()), "#ffffff")
}

///|
test "is_valid_prefix / prefix_shows_avatar" {
  for p in [0, 1, 2, 3] {
    assert_true(@sem.is_valid_prefix(p))
  }
  assert_false(@sem.is_valid_prefix(4))
  assert_false(@sem.is_valid_prefix(-1))
  // APK h.e()/h.f()：0 与 1 渲染头像+昵称；2 只国家；3 无前缀
  assert_true(@sem.prefix_shows_avatar(0))
  assert_true(@sem.prefix_shows_avatar(1))
  assert_false(@sem.prefix_shows_avatar(2))
  assert_false(@sem.prefix_shows_avatar(3))
}

///|
test "扩展载荷键互不重复" {
  let keys = [
    @sem.AIYIFAN_EXT_RAW,
    @sem.AIYIFAN_EXT_SIGNALS,
    @sem.AIYIFAN_EXT_AUTHOR,
    @sem.AIYIFAN_EXT_STYLE,
    @sem.AIYIFAN_EXT_MEDIA,
    @sem.AIYIFAN_EXT_TIME,
    @sem.AIYIFAN_EXT_DOC,
    @dan_any.RESTORED_CARRIER_EXT_TYPE,
  ]
  for i in 0..<keys.length() {
    for j in 0..<keys.length() {
      if i != j {
        assert_true(keys[i] != keys[j])
      }
    }
  }
}

///|
test "平台常量与载荷键前缀一致" {
  assert_eq(@sem.AIYIFAN_PLATFORM, "aiyifan")
  for k in [
    @sem.AIYIFAN_EXT_RAW,
    @sem.AIYIFAN_EXT_SIGNALS,
    @sem.AIYIFAN_EXT_AUTHOR,
    @sem.AIYIFAN_EXT_STYLE,
    @sem.AIYIFAN_EXT_MEDIA,
    @sem.AIYIFAN_EXT_TIME,
    @sem.AIYIFAN_EXT_DOC,
  ] {
    assert_true(k.has_prefix("aiyifan."))
  }
  assert_eq(@dan_any.RESTORED_CARRIER_EXT_TYPE, "dan_any.restored_carrier")
}

///|
test "默认颜色为白色不透明" {
  assert_eq(@sem.AIYIFAN_DEF_COLOR, 4294967295U)
  assert_eq(@sem.format_color_argb(@sem.AIYIFAN_DEF_COLOR), "#ffffff")
}
