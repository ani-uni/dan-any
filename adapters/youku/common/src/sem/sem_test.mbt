// 优酷语义映射辅助测试。
// 期望值来源：
// - 官方 APK j.f1.y0.e.o.e.e(int)（pos 4→5、6→4、else→1）
// - 官方网页弹幕组件 youku-barrage@0.3.0 的 L.b 枚举（RightToLeft=3/TopFixed=4/BottomFixed=6）
// - 2591 条线上真实样本（youku-research/youku-api-research.md）

///|
test "pos_to_placement：官方三分支" {
  assert_eq(@sem.pos_to_placement(4), @v3.Placement::PLACEMENT_TOP)
  assert_eq(@sem.pos_to_placement(6), @v3.Placement::PLACEMENT_BOTTOM)
  assert_eq(@sem.pos_to_placement(3), @v3.Placement::PLACEMENT_SCROLL_RTL)
}

///|
test "pos_to_placement：其余值一律滚动（官方 default=1）" {
  for p in [0, 1, 2, 5, 7, 99, -1] {
    assert_eq(@sem.pos_to_placement(p), @v3.Placement::PLACEMENT_SCROLL_RTL)
  }
}

///|
test "placement_to_pos：反向映射，LTR/UNSPECIFIED 折叠成滚动" {
  assert_eq(@sem.placement_to_pos(@v3.Placement::PLACEMENT_TOP), 4)
  assert_eq(@sem.placement_to_pos(@v3.Placement::PLACEMENT_BOTTOM), 6)
  assert_eq(@sem.placement_to_pos(@v3.Placement::PLACEMENT_SCROLL_RTL), 3)
  assert_eq(@sem.placement_to_pos(@v3.Placement::PLACEMENT_SCROLL_LTR), 3)
  assert_eq(@sem.placement_to_pos(@v3.Placement::PLACEMENT_UNSPECIFIED), 3)
}

///|
test "playat_to_position_ms：毫秒直取与边界" {
  assert_eq(@sem.playat_to_position_ms(0L), Some(0U))
  assert_eq(@sem.playat_to_position_ms(2801L), Some(2801U))
  assert_eq(@sem.playat_to_position_ms(1499240L), Some(1499240U))
  assert_eq(@sem.playat_to_position_ms(4294967295L), Some(4294967295U))
  assert_true(@sem.playat_to_position_ms(-1L) is None)
  assert_true(@sem.playat_to_position_ms(4294967296L) is None)
}

///|
test "createtime_to_unix_secs：北京时区（UTC+8）解析" {
  // 2019-06-17 22:37:20 +08:00 = 2019-06-17T14:37:20Z
  assert_eq(@sem.createtime_to_unix_secs("2019-06-17 22:37:20"), Some(1560782240L))
  // 1970-01-01 08:00:00 +08:00 = 0
  assert_eq(@sem.createtime_to_unix_secs("1970-01-01 08:00:00"), Some(0L))
  // 2021-08-04 17:15:18 +08:00 = 2021-08-04T09:15:18Z
  assert_eq(@sem.createtime_to_unix_secs("2021-08-04 17:15:18"), Some(1628068518L))
}

///|
test "createtime_to_unix_secs：畸形输入 → None（不伪造）" {
  assert_true(@sem.createtime_to_unix_secs("") is None)
  assert_true(@sem.createtime_to_unix_secs("not a date") is None)
  assert_true(@sem.createtime_to_unix_secs("2021-08-04T17:15:18") is None)
  assert_true(@sem.createtime_to_unix_secs("2021/08/04 17:15:18") is None)
  assert_true(@sem.createtime_to_unix_secs("2021-08-04 17-15-18") is None)
}

///|
test "unix_secs_to_createtime：导出形态往返" {
  assert_eq(@sem.unix_secs_to_createtime(1560782240L), Some("2019-06-17 22:37:20"))
  assert_eq(@sem.unix_secs_to_createtime(0L), Some("1970-01-01 08:00:00"))
  // 往返
  let s = "2022-05-10 13:18:53"
  let secs = @sem.createtime_to_unix_secs(s).unwrap()
  assert_eq(@sem.unix_secs_to_createtime(secs), Some(s))
}

///|
test "read_propertis：解析内嵌 JSON 字符串" {
  let p = @sem.read_propertis("{\"size\":1,\"color\":16777215,\"pos\":3}").unwrap()
  assert_eq(@sem.prop_int(p, "size"), Some(1))
  assert_eq(@sem.prop_int(p, "color"), Some(16777215))
  assert_eq(@sem.prop_int(p, "pos"), Some(3))
}

///|
test "read_propertis：数字与字符串两种形态都接" {
  // 实测原样样本：pos:"6" / size:"2" / color:"3662732"
  let p = @sem.read_propertis(
    "{\"pos\":\"6\",\"size\":\"2\",\"color\":\"3662732\"}",
  ).unwrap()
  assert_eq(@sem.prop_int(p, "pos"), Some(6))
  assert_eq(@sem.prop_int(p, "size"), Some(2))
  assert_eq(@sem.prop_int(p, "color"), Some(3662732))
}

///|
test "read_propertis：空串/畸形/非对象 → None" {
  assert_true(@sem.read_propertis("") is None)
  assert_true(@sem.read_propertis("not json") is None)
  assert_true(@sem.read_propertis("[1,2]") is None)
  assert_true(@sem.read_propertis("123") is None)
}

///|
test "parse_color_argb：0xRRGGBB → 0xFFRRGGBB" {
  assert_eq(@sem.parse_color_argb(Some(@jsonlib.Json::number(16777215.0))), Some(4294967295U))
  assert_eq(@sem.parse_color_argb(Some(@jsonlib.Json::number(0.0))), Some(4278190080U))
  assert_eq(@sem.parse_color_argb(Some(@jsonlib.Json::number(3662732.0))), Some(4278190080U | 3662732U))
  assert_eq(@sem.parse_color_argb(Some(@jsonlib.Json::string("3662732"))), Some(4278190080U | 3662732U))
}

///|
test "parse_color_argb：缺省/越界/非数字/负值 → None" {
  assert_true(@sem.parse_color_argb(None) is None)
  assert_true(@sem.parse_color_argb(Some(@jsonlib.Json::number(-1.0))) is None)
  assert_true(@sem.parse_color_argb(Some(@jsonlib.Json::number(16777216.0))) is None)
  assert_true(@sem.parse_color_argb(Some(@jsonlib.Json::string("abc"))) is None)
  assert_true(@sem.parse_color_argb(Some(@jsonlib.Json::string(""))) is None)
}

///|
test "is_gradient / parse_gradient_pair：双元素且两端不同" {
  let g = @sem.read_propertis("{\"gradientColors\":[16775630,16753370]}").unwrap()
  assert_true(@sem.is_gradient(g))
  assert_eq(
    @sem.parse_gradient_pair(g),
    Some((4278190080U | 16775630U, 4278190080U | 16753370U)),
  )
  // 两端相同 → 不算渐变（等价纯色）
  let same = @sem.read_propertis("{\"gradientColors\":[16777215,16777215]}").unwrap()
  assert_false(@sem.is_gradient(same))
  // 实测样本里渐变元素也可能是字符串
  let gs = @sem.read_propertis(
    "{\"gradientColors\":[\"16766878\",\"16740024\"]}",
  ).unwrap()
  assert_eq(
    @sem.parse_gradient_pair(gs),
    Some((4278190080U | 16766878U, 4278190080U | 16740024U)),
  )
  // 单元素不是渐变
  let one = @sem.read_propertis("{\"gradientColors\":[16777215]}").unwrap()
  assert_true(@sem.parse_gradient_pair(one) is None)
  assert_false(@sem.is_gradient(one))
  // 没有该键
  let none = @sem.read_propertis("{\"color\":16777215}").unwrap()
  assert_false(@sem.is_gradient(none))
}

///|
test "format_hex6：导出用 6 位 hex" {
  assert_eq(@sem.format_hex6(4294967295U), "ffffff")
  assert_eq(@sem.format_hex6(4278190080U | 3662732U), "37e38c") // 3662732 = 0x37E38C
  assert_eq(@sem.format_hex6(4278190080U), "000000")
}

///|
test "has_skin / has_reply / has_effect 判据" {
  let skin = @sem.read_propertis(
    "{\"skinType\":1,\"skinId\":1171,\"skinAvatar\":\"http://x\"}",
  ).unwrap()
  assert_true(@sem.has_skin(skin))
  let skin2 = @sem.read_propertis("{\"skinType\":2}").unwrap()
  assert_true(@sem.has_skin(skin2))
  let reply = @sem.read_propertis("{\"rootId\":\"1551435255\",\"parentId\":\"0\"}").unwrap()
  assert_true(@sem.has_reply(reply))
  let effect = @sem.read_propertis("{\"svipStarry\":\"1\",\"flowLightColors\":[1,2]}").unwrap()
  assert_true(@sem.has_effect(effect))
  let plain = @sem.read_propertis("{\"size\":1,\"color\":16777215,\"pos\":3}").unwrap()
  assert_false(@sem.has_skin(plain))
  assert_false(@sem.has_reply(plain))
  assert_false(@sem.has_effect(plain))
}

///|
test "needs_native：皮肤或特效 → TAG_ADVANCED + Native" {
  let skin = @sem.read_propertis("{\"skinType\":1}").unwrap()
  assert_true(@sem.needs_native(skin))
  let effect = @sem.read_propertis("{\"bgCenterDynamic\":\"http://x\"}").unwrap()
  assert_true(@sem.needs_native(effect))
  let plain = @sem.read_propertis("{\"size\":1,\"color\":16777215,\"pos\":3}").unwrap()
  assert_false(@sem.needs_native(plain))
}

///|
test "扩展载荷键唯一且前缀一致" {
  for k in [
    @sem.YOUKU_EXT_RAW,
    @sem.YOUKU_EXT_SIGNALS,
    @sem.YOUKU_EXT_COLOR,
    @sem.YOUKU_EXT_STYLE,
    @sem.YOUKU_EXT_SKIN,
    @sem.YOUKU_EXT_REPLY,
    @sem.YOUKU_EXT_EFFECT,
    @sem.YOUKU_EXT_MEDIA,
    @sem.YOUKU_EXT_RESTORED,
  ] {
    assert_true(k.has_prefix("youku."))
  }
  assert_eq(@sem.YOUKU_EXT_RAW, "youku.raw")
  assert_eq(@sem.YOUKU_EXT_SIGNALS, "youku.signals")
  assert_eq(@sem.YOUKU_DAN_ANY_FIELD, "dan_any")
  assert_eq(@sem.YOUKU_LOSSY_FLAG, "lossy")
}

///|
test "encode/decode 往返（内容摘要复核）" {
  let d : @v3.Danmaku = {
    time: Some({ position_ms: 2801U, duration_ms: None }),
    author: Some({ id: Some({ domain: "youku", id: "UID1" }) }),
    classification: Some({ tags: [] }),
    appearance: Some({
      placement: @v3.Placement::PLACEMENT_SCROLL_RTL,
      font: Some({
        size_px: None,
        color_argb: Some(4294967295U),
        opacity: None,
        gradient: None, bold: None,
      }),
    }),
    content: Some({ body: @v3.DanmakuContent_Body::Text("hi") }),
    send_time: None,
  }
  let r : @v3.DanmakuRecord = {
    id: "rec1",
    data: Some(d),
    content_digest: Some(@digest.semantic_digest(d)),
  }
  let enc : Result[String, Error] = try {
    Ok(@sem.encode_dan_any(r))
  } catch {
    e => Err(e)
  }
  let enc = enc.unwrap()
  let decoded : Result[@dan_any.DanAnyDecodeResult, Error] = try {
    Ok(@sem.decode_dan_any(enc))
  } catch {
    e => Err(e)
  }
  match decoded.unwrap() {
    @dan_any.DanAnyDecodeResult::Restored(got) => assert_eq(got.id, "rec1")
    _ => fail("decode should restore")
  }
  assert_true(@sem.decode_dan_any("") is @dan_any.DanAnyDecodeResult::Empty)
  assert_true(@sem.decode_dan_any("lossy") is @dan_any.DanAnyDecodeResult::Lossy)
}