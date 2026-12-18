// 韩剧TV / 韩小圈 sem 包测试。
//
// 重点覆盖实测证据：tp 只有 1/2、sc/ec 渐变配对、fs 恒 5、qua 的 lc 分桶边界。

///|
test "tp 1 映射滚动、2 映射顶部" {
  assert_eq(@sem.tp_to_placement(1), @v3.Placement::PLACEMENT_SCROLL_RTL)
  assert_eq(@sem.tp_to_placement(2), @v3.Placement::PLACEMENT_TOP)
}

///|
test "tp 未观测值（含 bili 风格 4/5/6）一律按滚动，不发 BOTTOM" {
  for tp in [0, 3, 4, 5, 6, 7, 8, 9, -1] {
    assert_eq(@sem.tp_to_placement(tp), @v3.Placement::PLACEMENT_SCROLL_RTL)
    assert_false(@sem.is_observed_tp(tp))
  }
  assert_true(@sem.is_observed_tp(1))
  assert_true(@sem.is_observed_tp(2))
}

///|
test "placement 回写 tp：TOP→2，其余→1" {
  assert_eq(@sem.placement_to_tp(@v3.Placement::PLACEMENT_TOP), 2)
  assert_eq(@sem.placement_to_tp(@v3.Placement::PLACEMENT_SCROLL_RTL), 1)
  assert_eq(@sem.placement_to_tp(@v3.Placement::PLACEMENT_SCROLL_LTR), 1)
  assert_eq(@sem.placement_to_tp(@v3.Placement::PLACEMENT_BOTTOM), 1)
  assert_eq(@sem.placement_to_tp(@v3.Placement::PLACEMENT_UNSPECIFIED), 1)
}

///|
test "tp_is_top 只认 2" {
  assert_true(@sem.tp_is_top(2))
  assert_false(@sem.tp_is_top(1))
  assert_false(@sem.tp_is_top(5))
}

///|
test "t 直取毫秒（实测最大 5559394 仍在 uint32 内）" {
  assert_eq(@sem.t_to_position_ms(0L), Some(0U))
  assert_eq(@sem.t_to_position_ms(1L), Some(1U))
  assert_eq(@sem.t_to_position_ms(5559394L), Some(5559394U))
  assert_eq(@sem.t_to_position_ms(3007411L), Some(3007411U))
  assert_eq(@sem.t_to_position_ms(4294967295L), Some(4294967295U))
}

///|
test "t 负数与超 uint32 一律置空（不截断不伪造）" {
  assert_eq(@sem.t_to_position_ms(-1L), None)
  assert_eq(@sem.t_to_position_ms(-1000L), None)
  assert_eq(@sem.t_to_position_ms(4294967296L), None)
  assert_eq(@sem.t_to_position_ms(99999999999L), None)
}

///|
test "position_ms 回写 t" {
  assert_eq(@sem.position_ms_to_t(0U), 0L)
  assert_eq(@sem.position_ms_to_t(10559U), 10559L)
  assert_eq(@sem.position_ms_to_t(4294967295U), 4294967295L)
}

///|
test "RGB 合法性：实测 10 种官方色板值全部合法" {
  for c in [
    11890L, 38979L, 41194L, 6599668L, 6830715L, 14811775L, 15138834L, 16079851L,
    16753471L, 16777215L,
  ] {
    assert_true(@sem.is_valid_rgb(c))
  }
}

///|
test "RGB 合法性：负数与超 24 位一律非法" {
  assert_false(@sem.is_valid_rgb(-1L))
  assert_false(@sem.is_valid_rgb(16777216L))
  assert_false(@sem.is_valid_rgb(4294967295L))
}

///|
test "rgb 补不透明 alpha，往返一致" {
  // 实测 16777215 = #FFFFFF（纯白）
  assert_eq(@sem.rgb_to_argb(16777215U), 4294967295U)
  assert_eq(@sem.rgb_of(@sem.rgb_to_argb(16777215U)), 16777215U)
  // 实测 15138834 = #E70012 → 0xFFE70012 = 4293328914
  assert_eq(@sem.rgb_to_argb(15138834U), 4293328914U)
  assert_eq(@sem.rgb_of(@sem.rgb_to_argb(15138834U)), 15138834U)
  // 实测 11890 = #002E72（深蓝，不能丢前导零）→ 0xFF002E72 = 4278201970
  assert_eq(@sem.rgb_to_argb(11890U), 4278201970U)
  assert_eq(@sem.rgb_of(@sem.rgb_to_argb(11890U)), 11890U)
}

///|
test "rgb_of 丢弃 alpha" {
  assert_eq(@sem.rgb_of(4294967295U), 16777215U)
  assert_eq(@sem.rgb_of(0xFFE70012U), 15138834U)
}

///|
test "rgb_to_uint 只保留 24 位" {
  assert_eq(@sem.rgb_to_uint(16777215L), 16777215U)
  assert_eq(@sem.rgb_to_uint(11890L), 11890U)
}

///|
test "渐变判据：sc 与 ec 不等即渐变（实测 4 组官方配对）" {
  // #FFA33F → #FBEA72
  assert_true(@sem.is_gradient(16753471L, 16509554L))
  // #64B3F4 → #FBEA71
  assert_true(@sem.is_gradient(6599668L, 16509553L))
  // #F55BEB → #64B3F4
  assert_true(@sem.is_gradient(16079851L, 6599668L))
  // #F55BEB → #FBEA72
  assert_true(@sem.is_gradient(16079851L, 16509554L))
  // 纯色
  assert_false(@sem.is_gradient(16777215L, 16777215L))
  assert_false(@sem.is_gradient(15138834L, 15138834L))
}

///|
test "渐变起始色取 sc" {
  assert_eq(@sem.gradient_start(16753471L, 16509554L), 16753471L)
}

///|
test "fs 恒为 5 是实测唯一取值" {
  assert_true(@sem.is_observed_font_scale(5))
  assert_false(@sem.is_observed_font_scale(0))
  assert_false(@sem.is_observed_font_scale(16))
  assert_false(@sem.is_observed_font_scale(24))
  assert_false(@sem.is_observed_font_scale(28))
}

///|
test "qua 档位只认实测的 30/70/90" {
  for q in [30, 70, 90] {
    assert_true(@sem.is_observed_qua(q))
  }
  for q in [0, 10, 50, 80, 100, -1] {
    assert_false(@sem.is_observed_qua(q))
  }
}

///|
test "qua 的 lc 分桶边界（实测：0-19 无、20-49→70、≥50→90）" {
  assert_eq(@sem.qua_bucket_of_like_count(0L), None)
  assert_eq(@sem.qua_bucket_of_like_count(19L), None)
  assert_eq(@sem.qua_bucket_of_like_count(20L), Some(70))
  assert_eq(@sem.qua_bucket_of_like_count(49L), Some(70))
  assert_eq(@sem.qua_bucket_of_like_count(50L), Some(90))
  assert_eq(@sem.qua_bucket_of_like_count(52L), Some(90))
  assert_eq(@sem.qua_bucket_of_like_count(4742L), Some(90))
}

///|
test "计数字段合法性：lc/bc 共用，负数与超 uint32 非法（不发 WeightSignal）" {
  assert_true(@sem.is_valid_counter(0L))
  assert_true(@sem.is_valid_counter(1L))
  assert_true(@sem.is_valid_counter(333L))
  assert_true(@sem.is_valid_counter(4742L))
  assert_true(@sem.is_valid_counter(4294967295L))
  assert_false(@sem.is_valid_counter(-1L))
  assert_false(@sem.is_valid_counter(4294967296L))
}

///|
test "平台常量与载荷前缀互斥" {
  assert_eq(@sem.HANJUTV_PLATFORM, "hanjutv")
  assert_eq(@sem.HANJUTV_EXT_RAW, "hanjutv.raw")
  assert_eq(@sem.HANJUTV_EXT_SIGNALS, "hanjutv.signals")
  assert_eq(@sem.HANJUTV_EXT_STYLE, "hanjutv.style")
  assert_eq(@sem.HANJUTV_EXT_ORIGIN_MODE, "hanjutv.origin_mode")
  assert_eq(@sem.HANJUTV_EXT_DOC, "hanjutv.doc")
  assert_eq(@dan_any.RESTORED_CARRIER_EXT_TYPE, "dan_any.restored_carrier")
  assert_eq(@sem.HANJUTV_DAN_ANY_FIELD, "dan_any")
  assert_eq(@sem.HANJUTV_LOSSY_FLAG, "lossy")
}
