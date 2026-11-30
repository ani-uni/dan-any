// Animeko 语义映射测试。
//
// 依据（open-ani/animeko @ 5bc9006）：
// - danmaku/api/src/commonMain/kotlin/DanmakuInfo.kt：DanmakuLocation = TOP / BOTTOM / NORMAL
// - danmaku/ui/src/commonMain/kotlin/StyledDanmaku.kt:53-55：
//     Color(0xFF_00_00_00L or presentation.danmaku.color.toUInt().toLong())
// - danmaku/ui/src/commonMain/kotlin/FloatingDanmakuTrack.kt：
//     left() = trackWidth - distanceX；isGone() = right() <= 0 → NORMAL 从右向左 = SCROLL_RTL
// - client/.../DanmakuAniApi.kt：playTime 单位为毫秒

///|
test "location：三值映射，NORMAL 是 SCROLL_RTL" {
  assert_eq(@sem.location_to_placement("TOP"), Some(@v3.Placement::PLACEMENT_TOP))
  assert_eq(
    @sem.location_to_placement("BOTTOM"),
    Some(@v3.Placement::PLACEMENT_BOTTOM),
  )
  assert_eq(
    @sem.location_to_placement("NORMAL"),
    Some(@v3.Placement::PLACEMENT_SCROLL_RTL),
  )
}

///|
test "location：非法值与大小写不符返回 None（不静默折叠）" {
  assert_eq(@sem.location_to_placement("top"), None)
  assert_eq(@sem.location_to_placement("SCROLL"), None)
  assert_eq(@sem.location_to_placement(""), None)
}

///|
test "placement → location：SCROLL_LTR 折叠为 NORMAL" {
  assert_eq(@sem.placement_to_location(@v3.Placement::PLACEMENT_TOP), "TOP")
  assert_eq(@sem.placement_to_location(@v3.Placement::PLACEMENT_BOTTOM), "BOTTOM")
  assert_eq(
    @sem.placement_to_location(@v3.Placement::PLACEMENT_SCROLL_RTL),
    "NORMAL",
  )
  assert_eq(
    @sem.placement_to_location(@v3.Placement::PLACEMENT_SCROLL_LTR),
    "NORMAL",
  )
  assert_eq(
    @sem.placement_to_location(@v3.Placement::PLACEMENT_UNSPECIFIED),
    "NORMAL",
  )
}

///|
test "color：-1 与 16777215 都成不透明白" {
  assert_eq(@sem.color_to_argb(-1L), 4294967295U)
  assert_eq(@sem.color_to_argb(16777215L), 4294967295U)
  assert_eq(@sem.color_to_argb(0L), 4278190080U)
  assert_eq(@sem.color_to_argb(16762173L), 4294952253U)
}

///|
test "color：argb 反向取低 24 位" {
  assert_eq(@sem.argb_to_color(4294967295U), 16777215L)
  assert_eq(@sem.argb_to_color(4278190080U), 0L)
  assert_eq(@sem.argb_to_color(4294952253U), 16762173L)
}

///|
test "color：合法性判据（-1 或 0..0xFFFFFF）" {
  assert_true(@sem.is_legal_color(-1L))
  assert_true(@sem.is_legal_color(0L))
  assert_true(@sem.is_legal_color(16777215L))
  assert_false(@sem.is_legal_color(-2L))
  assert_false(@sem.is_legal_color(16777216L))
}

///|
test "playTime：毫秒边界" {
  assert_eq(@sem.playtime_to_position_ms(0L), Some(0U))
  assert_eq(@sem.playtime_to_position_ms(599940L), Some(599940U))
  assert_eq(@sem.playtime_to_position_ms(4294967295L), Some(4294967295U))
  assert_eq(@sem.playtime_to_position_ms(-1L), None)
  assert_eq(@sem.playtime_to_position_ms(4294967296L), None)
}

///|
test "media_id：subjectId:episodeId" {
  assert_eq(@sem.subject_episode_media_id(253L, 1027L), "253:1027")
  assert_eq(@sem.subject_episode_media_id(0L, 0L), "0:0")
}

///|
test "扩展载荷键与载体常量" {
  assert_eq(@sem.ANIMEKO_PLATFORM, "animeko")
  assert_eq(@sem.ANIMEKO_EXT_RAW, "animeko.raw")
  assert_eq(@sem.ANIMEKO_EXT_SOURCE, "animeko.source")
  assert_eq(@sem.ANIMEKO_EXT_WAL, "animeko.wal")
  assert_eq(@sem.ANIMEKO_EXT_RESTORED, "animeko.restored_carrier")
  assert_eq(@sem.ANIMEKO_DAN_ANY_FIELD, "dan_any")
  assert_eq(@sem.ANIMEKO_LOSSY_FLAG, "lossy")
}

///|
test "内嵌载体：编解码往返 + lossy 哨兵 + 空串" {
  let d : @v3.Danmaku = {
    time: Some({ position_ms: 1234U, duration_ms: None }),
    author: Some({ id: Some({ domain: "animeko", id: "s1" }) }),
    classification: Some({ tags: [] }),
    appearance: Some({
      placement: @v3.Placement::PLACEMENT_TOP,
      font: Some({
        size_px: None,
        color_argb: Some(4294967295U),
        opacity: None,
        gradient: None, bold: None,
      }),
    }),
    content: Some({ body: @v3.DanmakuContent_Body::Text("你好") }),
    send_time: None,
  }
  let rec : @v3.DanmakuRecord = {
    id: "rec-1",
    data: Some(d),
    content_digest: Some(@digest.semantic_digest(d)),
  }
  let s = @sem.encode_dan_any(rec)
  match @sem.decode_dan_any(s) {
    @sem.DanAnyDecodeResult::Restored(back) => {
      assert_eq(back.id, "rec-1")
      assert_eq(back.data.unwrap().time.unwrap().position_ms, 1234U)
    }
    _ => fail("内嵌往返应还原")
  }
  match @sem.decode_dan_any("lossy") {
    @sem.DanAnyDecodeResult::Lossy => ()
    _ => fail("lossy 哨兵应识别")
  }
  match @sem.decode_dan_any("") {
    @sem.DanAnyDecodeResult::Empty => ()
    _ => fail("空串应为 Empty")
  }
}

///|
test "EmbedMode 枚举" {
  assert_true(@sem.AnimekoEmbedMode::Embed == @sem.AnimekoEmbedMode::Embed)
  assert_false(@sem.AnimekoEmbedMode::Embed == @sem.AnimekoEmbedMode::Lossy)
}
