// 可见 ASS 解析：类型推断、样式、覆盖标签与转义。

const ASS_SAMPLE : String = "[Script Info]\nPlayResX: 1920\nPlayResY: 1080\n\n[V4+ Styles]\nFormat: Name, Fontname, Fontsize, PrimaryColour, SecondaryColour, OutlineColour, BackColour, Bold, Italic, Underline, StrikeOut, ScaleX, ScaleY, Spacing, Angle, BorderStyle, Outline, Shadow, Alignment, MarginL, MarginR, MarginV, Encoding\nStyle: Default,SimHei,25,&H00FFFFFF,&H00FFFFFF,&H00000000,&H00000000,0,0,0,0,100,100,0,0,1,2,0,7,0,0,0,0\n\n[Events]\nFormat: Layer, Start, End, Style, Name, MarginL, MarginR, MarginV, Effect, Text\nDialogue: 0,0:00:01.00,0:00:09.00,Default,,0,0,0,,{\\an7\\move(1920,0,-100,0)\\c&H0000FF&\\fs30}hello\nDialogue: 1,0:00:02.00,0:00:06.00,Default,alice,0,0,0,,{\\an8\\pos(960,50)\\c&HFFFFFF&}top\nDialogue: 1,0:00:03.00,0:00:07.00,Default,,0,0,0,,{\\an2\\pos(960,1000)}bottom\nDialogue: 0,0:00:04.00,0:00:12.00,Default,,0,0,0,,{\\an7\\pos(0,0)}a\\{b\\}\\Nc\n"

///|
test "ass parser：时间" {
  assert_eq(parse_ass_time_ms("0:00:01.23"), Some(1230U))
  assert_eq(parse_ass_time_ms("1:02:03.45"), Some(3723450U))
  assert_eq(parse_ass_time_ms("bad"), None)
}

///|
test "ass parser：滚动/顶部/底部与样式" {
  let idp = @identity.DeterministicRecordIdProvider::new(0L)
  let batch = parse_visible_ass(ASS_SAMPLE, @utf8.encode(ASS_SAMPLE), idp, AssOptions::default())
  assert_eq(batch.records.length(), 4)
  assert_eq(batch.origins.length(), 4)
  assert_eq(batch.origin_links.length(), 4)
  let d0 = batch.records[0].data.unwrap()
  assert_eq(d0.time.unwrap().position_ms, 1000U)
  assert_eq(d0.appearance.unwrap().placement, @v3.Placement::PLACEMENT_SCROLL_RTL)
  let f0 = d0.appearance.unwrap().font.unwrap()
  assert_eq(f0.size_px, Some(30U))
  assert_eq(f0.color_argb, Some(0xFFFF0000U))
  assert_eq(d0.content.unwrap().body, @v3.DanmakuContent_Body::Text("hello"))
  let d1 = batch.records[1].data.unwrap()
  assert_eq(d1.appearance.unwrap().placement, @v3.Placement::PLACEMENT_TOP)
  assert_eq(d1.content.unwrap().body, @v3.DanmakuContent_Body::Text("top"))
  let d2 = batch.records[2].data.unwrap()
  assert_eq(d2.appearance.unwrap().placement, @v3.Placement::PLACEMENT_BOTTOM)
  assert_eq(d2.content.unwrap().body, @v3.DanmakuContent_Body::Text("bottom"))
  let d3 = batch.records[3].data.unwrap()
  assert_eq(d3.content.unwrap().body, @v3.DanmakuContent_Body::Text("a{b}\nc"))
}

///|
test "ass parser：无事件时报 MalformedInput" {
  let idp = @identity.DeterministicRecordIdProvider::new(0L)
  let text = "[Script Info]\nPlayResX: 1920\n"
  let result = try {
    ignore(parse_visible_ass(text, @utf8.encode(text), idp, AssOptions::default()))
    false
  } catch {
    _ => true
  }
  assert_true(result)
}
