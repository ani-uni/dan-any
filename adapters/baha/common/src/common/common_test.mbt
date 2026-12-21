// baha common 语义映射辅助测试

///|
test "size ↔ 字号（官方 16/24/28 + 最近档归类）" {
  // 官方渲染值（anime_player.js danmuFormatFn；Baha-Plus / tiansh 两处独立确认）
  assert_eq(@common.size_to_fontsize(0), Some(16U))
  assert_eq(@common.size_to_fontsize(1), Some(24U))
  assert_eq(@common.size_to_fontsize(2), Some(28U))
  assert_eq(@common.size_to_fontsize(3), None)
  assert_eq(@common.size_to_fontsize(-1), None)
  // 导出方向：官方三档精确往返
  assert_eq(@common.fontsize_to_size(16U), 0)
  assert_eq(@common.fontsize_to_size(24U), 1)
  assert_eq(@common.fontsize_to_size(28U), 2)
  // 阈值 = 官方三档两两中点（20/26）
  assert_eq(@common.fontsize_to_size(20U), 0)
  assert_eq(@common.fontsize_to_size(21U), 1)
  assert_eq(@common.fontsize_to_size(26U), 1)
  assert_eq(@common.fontsize_to_size(27U), 2)
  assert_eq(@common.fontsize_to_size(10U), 0)
  // 极端边界与单调性/规范往返
  assert_eq(@common.fontsize_to_size(0U), 0)
  assert_eq(@common.fontsize_to_size(4294967295U), 2)
  for s in 0..<=2 {
    assert_eq(@common.fontsize_to_size(@common.size_to_fontsize(s).unwrap()), s)
  }
  let mut prev = 0
  for px in 0U..<=64U {
    let cur = @common.fontsize_to_size(px)
    assert_true(cur >= prev && cur <= 2)
    prev = cur
  }
}

///|
test "position ↔ Placement（v2 transMode baha；越界不静默折叠）" {
  assert_eq(@common.position_to_placement(0), Some(@v3.PLACEMENT_SCROLL_RTL))
  assert_eq(@common.position_to_placement(1), Some(@v3.PLACEMENT_TOP))
  assert_eq(@common.position_to_placement(2), Some(@v3.PLACEMENT_BOTTOM))
  assert_eq(@common.position_to_placement(3), None)
  assert_eq(@common.position_to_placement(-1), None)
  // 导出方向（v2 BahaTransformer：Top→1、Bottom→2、其余→0）
  assert_eq(@common.placement_to_position(@v3.PLACEMENT_TOP), 1)
  assert_eq(@common.placement_to_position(@v3.PLACEMENT_BOTTOM), 2)
  assert_eq(@common.placement_to_position(@v3.PLACEMENT_SCROLL_RTL), 0)
  assert_eq(@common.placement_to_position(@v3.PLACEMENT_SCROLL_LTR), 0)
  assert_eq(@common.placement_to_position(@v3.PLACEMENT_UNSPECIFIED), 0)
}

///|
test "颜色：解析容忍缺 #，导出恒 6 位大写（修 v2 未补零）" {
  assert_eq(@common.parse_hex_color("#FFFFFF"), Some(16777215U))
  assert_eq(@common.parse_hex_color("#ffffff"), Some(16777215U))
  assert_eq(@common.parse_hex_color("ff0000"), Some(16711680U))
  assert_eq(@common.parse_hex_color("#00FF00"), Some(65280U))
  assert_eq(@common.parse_hex_color("#FFF"), None)
  assert_eq(@common.parse_hex_color("#GGGGGG"), None)
  assert_eq(@common.parse_hex_color(""), None)
  // 导出补零（v2 对 0xFF 输出 "#FF"）
  assert_eq(@common.format_hex_color(255U), "#0000FF")
  assert_eq(@common.format_hex_color(0U), "#000000")
  assert_eq(@common.format_hex_color(16777215U), "#FFFFFF")
  assert_eq(@common.format_hex_color(65280U), "#00FF00")
  // 往返
  assert_eq(@common.parse_hex_color(@common.format_hex_color(16711680U)), Some(16711680U))
}

///|
test "时间：100ms 单位 ↔ 毫秒（导入 ×100 精确，导出最近舍入）" {
  assert_eq(@common.time_units_to_ms(0L), Some(0U))
  assert_eq(@common.time_units_to_ms(123L), Some(12300U))
  assert_eq(@common.time_units_to_ms(1L), Some(100U))
  assert_eq(@common.time_units_to_ms(-1L), None)
  // 溢出 UInt32（4294967295ms / 100 = 42949672.95）与 Int64 乘法回绕边界
  assert_eq(@common.time_units_to_ms(42949673L), None)
  assert_eq(@common.time_units_to_ms(42949672L), Some(4294967200U))
  assert_eq(@common.time_units_to_ms(92233720368547758L), None)
  assert_eq(@common.time_units_to_ms(92233720368547759L), None)
  assert_eq(@common.time_units_to_ms(9223372036854775807L), None)
  assert_eq(@common.time_units_to_ms(-9223372036854775808L), None)
  // 导出方向：最近 100ms、半值远离零（v2 为 ~~(ms/100) 截断）
  assert_eq(@common.ms_to_time_units(0U), 0U)
  assert_eq(@common.ms_to_time_units(49U), 0U)
  assert_eq(@common.ms_to_time_units(50U), 1U)
  assert_eq(@common.ms_to_time_units(12340U), 123U)
  assert_eq(@common.ms_to_time_units(12399U), 124U)
  assert_eq(@common.ms_to_time_units(12300U), 123U)
  assert_eq(@common.ms_to_time_units(4294967200U), 42949672U)
  assert_eq(@common.ms_to_time_units(4294967249U), 42949672U)
  assert_eq(@common.ms_to_time_units(4294967250U), 42949673U)
  assert_eq(@common.ms_to_time_units(4294967295U), 42949673U)
}

///|
test "UTF-8 字节数（官方 60 字节上限提示用）" {
  assert_eq(@common.utf8_byte_len(""), 0)
  assert_eq(@common.utf8_byte_len("abc"), 3)
  assert_eq(@common.utf8_byte_len("彈"), 3) // U+5F48 → 3 字节
  assert_eq(@common.utf8_byte_len("彈幕"), 6)
  assert_eq(@common.utf8_byte_len("é"), 2) // U+00E9 → 2 字节
  assert_eq(@common.utf8_byte_len("🎬"), 4) // U+1F3AC → 4 字节（增补面）
  assert_eq(@common.utf8_byte_len("a彈🎬"), 8)
  // 与真实编码结果一致（不重复实现错误）
  assert_eq(@common.utf8_byte_len("彈幕測試"), @utf8.encode("彈幕測試").length())
  assert_eq(@common.utf8_byte_len("a🎬b"), @utf8.encode("a🎬b").length())
}

///|
test "内嵌记录编解码与摘要复核" {
  let data : @v3.Danmaku = {
    time: Some({ position_ms: 1000U, duration_ms: None }),
    author: Some({ id: Some({ domain: "baha", id: "u1" }) }),
    classification: Some({ tags: [] }),
    appearance: Some({
      placement: @v3.PLACEMENT_SCROLL_RTL,
      font: Some({ size_px: Some(25U), color_argb: Some(255U), opacity: None, gradient: None, bold: None }),
    }),
    content: Some({ body: @v3.DanmakuContent_Body::Text("hi") }),
    send_time: None,
  }
  let rec : @v3.DanmakuRecord = {
    id: "r1",
    data: Some(data),
    content_digest: Some(@digest.semantic_digest(data)),
  }
  let encoded = @common.encode_dan_any(rec)
  assert_true(encoded.length() > 20)
  match @common.decode_dan_any(encoded) {
    @common.DanAnyDecodeResult::Restored(r) => {
      assert_eq(r.id, "r1")
      assert_eq(r.content_digest.unwrap(), rec.content_digest.unwrap())
    }
    _ => fail("应无损还原")
  }
  // 空串 → Empty；"lossy" → Lossy
  match @common.decode_dan_any("") {
    @common.DanAnyDecodeResult::Empty => ()
    _ => fail("空串应为 Empty")
  }
  match @common.decode_dan_any("lossy") {
    @common.DanAnyDecodeResult::Lossy => ()
    _ => fail("lossy 应为 Lossy")
  }
  // 非 hex → Invalid
  match @common.decode_dan_any("zz") {
    @common.DanAnyDecodeResult::Invalid(_) => ()
    _ => fail("非法 hex 应为 Invalid")
  }
}

///|
test "is_upgrade_lossy：升级标记 ∧ 语义有损" {
  let lossy_origin : @v3.OriginRecord = {
    id: "o1",
    meta_index: 0U,
    source_danmaku: None,
    source_author: None,
    fidelity: Some({
      byte_fidelity: @v3.FIDELITY_EXACT_BYTE,
      semantic_fidelity: @v3.FIDELITY_PARTIAL,
      note: None,
    }),
    imported_at_ms: None,
    extensions: [
      {
        payload_type: @common.DAN_ANY_UPGRADE_TIP_TYPE,
        data: @utf8.encode("{}"),
      },
    ],
    platform_id: "",
  }
  assert_true(@common.is_upgrade_lossy(lossy_origin))
  // 无升级标记 → false
  assert_true(@common.is_upgrade_lossy({ ..lossy_origin, extensions: [] }) == false)
  // 有标记但语义无损 → false
  assert_true(
    @common.is_upgrade_lossy({
      ..lossy_origin,
      fidelity: Some({
        byte_fidelity: @v3.FIDELITY_EXACT_BYTE,
        semantic_fidelity: @v3.FIDELITY_EXACT_SEMANTIC,
        note: None,
      }),
    }) ==
    false,
  )
}
