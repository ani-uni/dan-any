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
  @contract.assert_bundle_contract(batch)
  assert_eq(batch.records.length(), 4)
  assert_eq(batch.origins.length(), 4)
  assert_eq(batch.origin_links.length(), 4)
  assert_true(batch.origins[0].id != batch.origins[1].id)
  let origin_tracker = @identity.DigestOriginTracker::new()
  assert_eq(
    batch.origins[0].id,
    @identity.origin_id_v1(
      "generic",
      danmaku_id=origin_tracker.next_fallback_danmaku_id(
        batch.records[0].content_digest.unwrap(),
      ),
    ),
  )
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

///|
fn test_parse_visible(text : String) -> @v3.DanmakuBundle raise {
  let idp = @identity.DeterministicRecordIdProvider::new(0L)
  parse_visible_ass(text, @utf8.encode(text), idp, AssOptions::default())
}

///|
fn test_style_section(name : String, style_lines : Array[String], events : Array[String]) -> String {
  let sb = StringBuilder()
  sb.write_string("[Script Info]\nPlayResX: 1920\nPlayResY: 1080\n\n")
  sb.write_string("[" + name + "]\n")
  for line in style_lines {
    sb.write_string(line)
    sb.write_char('\n')
  }
  sb.write_string("\n[Events]\n")
  sb.write_string(
    "Format: Layer, Start, End, Style, Name, MarginL, MarginR, MarginV, Effect, Text\n",
  )
  for event in events {
    sb.write_string("Dialogue: 0,0:00:01.00,0:00:05.00,Default,,0,0,0,,")
    sb.write_string(event)
    sb.write_char('\n')
  }
  sb.to_string()
}

///|
test "ass parser：SSA [V4 Styles] 十进制颜色 + AlphaLevel" {
  let text = "[Script Info]\nScriptType: v4.00\nPlayResX: 640\nPlayResY: 480\n\n[V4 Styles]\nFormat: Name, Fontname, Fontsize, PrimaryColour, SecondaryColour, TertiaryColour, BackColour, Bold, Italic, BorderStyle, Outline, Shadow, Alignment, MarginL, MarginR, MarginV, AlphaLevel, Encoding\nStyle: Default,Arial,24,255,16777215,16777215,0,-1,0,1,2,0,2,10,10,10,64,1\nStyle: Blue,Arial,30,16711680,16777215,16777215,0,0,0,1,2,0,2,10,10,10,0,1\n\n[Events]\nFormat: Marked, Start, End, Style, Name, MarginL, MarginR, MarginV, Effect, Text\nDialogue: Marked=0,0:00:01.00,0:00:05.00,Default,,0,0,0,,hello\nDialogue: Marked=0,0:00:02.00,0:00:05.00,Blue,,0,0,0,,blue\n"
  let batch = test_parse_visible(text)
  assert_eq(batch.records.length(), 2)
  let f0 = batch.records[0].data.unwrap().appearance.unwrap().font.unwrap()
  assert_eq(f0.size_px, Some(24U))
  assert_eq(f0.color_argb, Some(0xFFFF0000U))
  assert_eq(f0.opacity, Some(75U))
  assert_eq(f0.bold, Some(true))
  let f1 = batch.records[1].data.unwrap().appearance.unwrap().font.unwrap()
  assert_eq(f1.size_px, Some(30U))
  assert_eq(f1.color_argb, Some(0xFF0000FFU))
  assert_eq(f1.opacity, Some(100U))
  assert_eq(f1.bold, Some(false))
  let adapter : &@adapter_api.DanmakuAdapter = AssAdapter::new()
  assert_true(adapter.detect(@utf8.encode(text)))
}

///|
test "ass parser：SSA [V4 Styles] 动态 Format 与负数颜色" {
  let text = test_style_section(
    "V4 Styles",
    [
      "Format: Fontsize, Name, PrimaryColour, Bold, AlphaLevel, Alignment",
      "Style: 42,Default,16777215,1,255,6",
      "Style: 33,White,-1,0,0,11",
    ],
    ["{\\fs20}first", "{\\rWhite}second"],
  )
  let batch = test_parse_visible(text)
  assert_eq(batch.records.length(), 2)
  let f0 = batch.records[0].data.unwrap().appearance.unwrap().font.unwrap()
  assert_eq(f0.size_px, Some(20U))
  assert_eq(f0.color_argb, Some(0xFFFFFFFFU))
  assert_eq(f0.opacity, Some(0U))
  assert_eq(f0.bold, Some(true))
  let d1 = batch.records[1].data.unwrap()
  let f1 = d1.appearance.unwrap().font.unwrap()
  assert_eq(f1.size_px, Some(33U))
  assert_eq(f1.color_argb, Some(0xFFFFFFFFU))
  assert_eq(f1.opacity, Some(100U))
  assert_eq(f1.bold, Some(false))
  assert_eq(
    d1.appearance.unwrap().placement,
    @v3.Placement::PLACEMENT_TOP,
  )
}

///|
test "ass parser：无 Format 的样式回退标准列位" {
  let text = test_style_section(
    "V4+ Styles",
    [
      "Style: Default,SimHei,28,&H00FF00&,&H00FFFFFF,&H00000000,&H00000000,-1,0,0,0,100,100,0,0,1,2,0,8,0,0,0,1",
    ],
    ["plain"],
  )
  let batch = test_parse_visible(text)
  assert_eq(batch.records.length(), 1)
  let f = batch.records[0].data.unwrap().appearance.unwrap().font.unwrap()
  assert_eq(f.size_px, Some(28U))
  assert_eq(f.color_argb, Some(0xFF00FF00U))
  assert_eq(f.opacity, Some(100U))
  assert_eq(f.bold, Some(true))
}

///|
test "ass parser：\\alpha/\\1a 标签的 &HAA&、&HAA 与裸十六进制写法映射为不透明度" {
  let text = test_style_section(
    "V4+ Styles",
    [
      "Style: Default,SimHei,25,&H00FFFFFF,&H00FFFFFF,&H00000000,&H00000000,0,0,0,0,100,100,0,0,1,2,0,7,0,0,0,0",
    ],
    [
      "{\\alpha&H7F&}half",
      "{\\1a&HFF&}transparent",
      "{\\alpha&H00&}opaque",
      "{\\alpha&H7f}no-trailing",
      "{\\alpha7F}bare",
      "{\\alpha&HZZ&}invalid",
      "{\\3a&HFF&}outline-only",
      "{\\alpha&H}empty",
    ],
  )
  let batch = test_parse_visible(text)
  assert_eq(batch.records.length(), 8)
  for i, expected in [50U, 0U, 100U, 50U, 50U, 100U, 100U, 100U] {
    let font = batch.records[i].data.unwrap().appearance.unwrap().font.unwrap()
    assert_eq(font.opacity, Some(expected))
  }
}

///|
test "ass parser：旧式 \\a 对齐映射" {
  let text = test_style_section(
    "V4+ Styles",
    [
      "Format: Name, Fontname, Fontsize, PrimaryColour, SecondaryColour, OutlineColour, BackColour, Bold, Italic, Underline, StrikeOut, ScaleX, ScaleY, Spacing, Angle, BorderStyle, Outline, Shadow, Alignment, MarginL, MarginR, MarginV, Encoding",
      "Style: Default,SimHei,25,&H00FFFFFF,&H00FFFFFF,&H00000000,&H00000000,0,0,0,0,100,100,0,0,1,2,0,7,0,0,0,0",
    ],
    [
      "{\\a6}top",
      "{\\a2}bottom",
      "{\\a10}middle",
      "{\\a1}bottom-left",
      "{\\a5}top-left",
    ],
  )
  let batch = test_parse_visible(text)
  assert_eq(batch.records.length(), 5)
  assert_eq(
    batch.records[0].data.unwrap().appearance.unwrap().placement,
    @v3.Placement::PLACEMENT_TOP,
  )
  assert_eq(
    batch.records[1].data.unwrap().appearance.unwrap().placement,
    @v3.Placement::PLACEMENT_BOTTOM,
  )
  assert_eq(
    batch.records[2].data.unwrap().appearance.unwrap().placement,
    @v3.Placement::PLACEMENT_TOP,
  )
  assert_eq(
    batch.records[3].data.unwrap().appearance.unwrap().placement,
    @v3.Placement::PLACEMENT_BOTTOM,
  )
  assert_eq(
    batch.records[4].data.unwrap().appearance.unwrap().placement,
    @v3.Placement::PLACEMENT_TOP,
  )
}

///|
test "ass parser：\\p 矢量绘制文本过滤与纯绘制事件跳过" {
  let text = test_style_section(
    "V4+ Styles",
    [
      "Format: Name, Fontname, Fontsize, PrimaryColour, SecondaryColour, OutlineColour, BackColour, Bold, Italic, Underline, StrikeOut, ScaleX, ScaleY, Spacing, Angle, BorderStyle, Outline, Shadow, Alignment, MarginL, MarginR, MarginV, Encoding",
      "Style: Default,SimHei,25,&H00FFFFFF,&H00FFFFFF,&H00000000,&H00000000,0,0,0,0,100,100,0,0,1,2,0,7,0,0,0,0",
    ],
    [
      "{\\p1}m 0 0 l 100 0{\\p0}visible",
      "{\\p1}m 0 0 l 100 0 100 100",
      "before{\\p1}m 0 0{\\p0}after",
      "{\\p1}m 0 0{\\p2}l 10 10{\\p0}{\\c&H0000FF&}colored",
    ],
  )
  let batch = test_parse_visible(text)
  assert_eq(batch.records.length(), 3)
  assert_eq(
    batch.records[0].data.unwrap().content.unwrap().body,
    @v3.DanmakuContent_Body::Text("visible"),
  )
  assert_eq(
    batch.records[1].data.unwrap().content.unwrap().body,
    @v3.DanmakuContent_Body::Text("beforeafter"),
  )
  assert_eq(
    batch.records[2].data.unwrap().content.unwrap().body,
    @v3.DanmakuContent_Body::Text("colored"),
  )
  assert_eq(
    batch.records[2].data.unwrap().appearance.unwrap().font.unwrap().color_argb,
    Some(0xFFFF0000U),
  )
}

///|
test "ass parser：\\r / \\rStyle 重置样式" {
  let text = test_style_section(
    "V4+ Styles",
    [
      "Format: Name, Fontname, Fontsize, PrimaryColour, SecondaryColour, OutlineColour, BackColour, Bold, Italic, Underline, StrikeOut, ScaleX, ScaleY, Spacing, Angle, BorderStyle, Outline, Shadow, Alignment, MarginL, MarginR, MarginV, Encoding",
      "Style: Default,SimHei,25,&H0000FF&,&H00FFFFFF,&H00000000,&H00000000,0,0,0,0,100,100,0,0,1,2,0,2,0,0,0,0",
      "Style: Alt,SimHei,40,&H00FF00&,&H00FFFFFF,&H00000000,&H00000000,1,0,0,0,100,100,0,0,1,2,0,8,0,0,0,0",
    ],
    [
      "{\\c&HFF0000&}blue{\\r}normal",
      "{\\rAlt}alt",
      "{\\c&HFF0000&}{\\r}base",
      "{\\rNoSuchStyle}fallback",
    ],
  )
  let batch = test_parse_visible(text)
  assert_eq(batch.records.length(), 4)
  let d0 = batch.records[0].data.unwrap()
  let f0 = d0.appearance.unwrap().font.unwrap()
  assert_eq(f0.color_argb, Some(0xFF0000FFU))
  assert_eq(f0.size_px, Some(25U))
  assert_eq(f0.bold, Some(false))
  assert_eq(
    d0.content.unwrap().body,
    @v3.DanmakuContent_Body::Text("bluenormal"),
  )
  let d1 = batch.records[1].data.unwrap()
  let f1 = d1.appearance.unwrap().font.unwrap()
  assert_eq(f1.size_px, Some(40U))
  assert_eq(f1.color_argb, Some(0xFF00FF00U))
  assert_eq(f1.bold, Some(true))
  assert_eq(
    d1.appearance.unwrap().placement,
    @v3.Placement::PLACEMENT_TOP,
  )
  let d2 = batch.records[2].data.unwrap()
  let f2 = d2.appearance.unwrap().font.unwrap()
  assert_eq(f2.color_argb, Some(0xFFFF0000U))
  assert_eq(f2.size_px, Some(25U))
  assert_eq(
    d2.appearance.unwrap().placement,
    @v3.Placement::PLACEMENT_BOTTOM,
  )
  let d3 = batch.records[3].data.unwrap()
  assert_eq(
    d3.appearance.unwrap().font.unwrap().color_argb,
    Some(0xFFFF0000U),
  )
}

///|
test "ass parser：\\t 动画块整段跳过（含嵌套括号）" {
  let text = test_style_section(
    "V4+ Styles",
    [
      "Format: Name, Fontname, Fontsize, PrimaryColour, SecondaryColour, OutlineColour, BackColour, Bold, Italic, Underline, StrikeOut, ScaleX, ScaleY, Spacing, Angle, BorderStyle, Outline, Shadow, Alignment, MarginL, MarginR, MarginV, Encoding",
      "Style: Default,SimHei,25,&HFFFFFF&,&H00FFFFFF,&H00000000,&H00000000,0,0,0,0,100,100,0,0,1,2,0,7,0,0,0,0",
    ],
    [
      "{\\c&H00FF00&\\t(0,500,\\c&H0000FF&)}green",
      "{\\t(0,500,\\fs80\\c&H0000FF&)}white",
      "{\\t(0,500,\\clip(0,0,10,10)\\c&H0000FF&)\\c&H00FF00&}nested",
    ],
  )
  let batch = test_parse_visible(text)
  assert_eq(batch.records.length(), 3)
  let f0 = batch.records[0].data.unwrap().appearance.unwrap().font.unwrap()
  assert_eq(f0.color_argb, Some(0xFF00FF00U))
  let f1 = batch.records[1].data.unwrap().appearance.unwrap().font.unwrap()
  assert_eq(f1.color_argb, Some(0xFFFFFFFFU))
  assert_eq(f1.size_px, Some(25U))
  let f2 = batch.records[2].data.unwrap().appearance.unwrap().font.unwrap()
  assert_eq(f2.color_argb, Some(0xFF00FF00U))
  assert_eq(
    batch.records[2].data.unwrap().content.unwrap().body,
    @v3.DanmakuContent_Body::Text("nested"),
  )
}

///|
fn test_wrap_sample(wrap_style : String, events : Array[String]) -> String {
  let sb = StringBuilder()
  sb.write_string("[Script Info]\nPlayResX: 1920\nPlayResY: 1080\n")
  if wrap_style != "" {
    sb.write_string(wrap_style)
    sb.write_char('\n')
  }
  sb.write_string(
    "\n[Events]\nFormat: Layer, Start, End, Style, Name, MarginL, MarginR, MarginV, Effect, Text\n",
  )
  for event in events {
    sb.write_string("Dialogue: 0,0:00:01.00,0:00:05.00,Default,,0,0,0,,")
    sb.write_string(event)
    sb.write_char('\n')
  }
  sb.to_string()
}

///|
test "ass parser：WrapStyle 与 \\q / \\n / \\N" {
  let wrap0 = test_wrap_sample(
    "WrapStyle: 0",
    ["a\\nb\\Nc", "{\\q2}x\\ny"],
  )
  let batch0 = test_parse_visible(wrap0)
  assert_eq(batch0.records.length(), 2)
  assert_eq(
    batch0.records[0].data.unwrap().content.unwrap().body,
    @v3.DanmakuContent_Body::Text("a b\nc"),
  )
  assert_eq(
    batch0.records[1].data.unwrap().content.unwrap().body,
    @v3.DanmakuContent_Body::Text("x\ny"),
  )
  let wrap2 = test_wrap_sample(
    "WrapStyle: 2",
    ["a\\nb\\Nc", "{\\q0}x\\ny", "{\\q1}p\\nq", "{\\q3}r\\ns"],
  )
  let batch2 = test_parse_visible(wrap2)
  assert_eq(batch2.records.length(), 4)
  assert_eq(
    batch2.records[0].data.unwrap().content.unwrap().body,
    @v3.DanmakuContent_Body::Text("a\nb\nc"),
  )
  assert_eq(
    batch2.records[1].data.unwrap().content.unwrap().body,
    @v3.DanmakuContent_Body::Text("x y"),
  )
  assert_eq(
    batch2.records[2].data.unwrap().content.unwrap().body,
    @v3.DanmakuContent_Body::Text("p q"),
  )
  assert_eq(
    batch2.records[3].data.unwrap().content.unwrap().body,
    @v3.DanmakuContent_Body::Text("r s"),
  )
}

///|
test "ass parser：显式 \\an2/\\an8 优先于 \\pos y 中线推断" {
  let text = test_style_section(
    "V4+ Styles",
    [
      "Format: Name, Fontname, Fontsize, PrimaryColour, SecondaryColour, OutlineColour, BackColour, Bold, Italic, Underline, StrikeOut, ScaleX, ScaleY, Spacing, Angle, BorderStyle, Outline, Shadow, Alignment, MarginL, MarginR, MarginV, Encoding",
      "Style: Default,SimHei,25,&H00FFFFFF,&H00FFFFFF,&H00000000,&H00000000,0,0,0,0,100,100,0,0,1,2,0,7,0,0,0,0",
    ],
    [
      "{\\an2\\pos(960,400)}high-bottom",
      "{\\an8\\pos(960,700)}low-top",
      "{\\an7\\pos(100,900)}legacy-bottom",
    ],
  )
  let batch = test_parse_visible(text)
  assert_eq(batch.records.length(), 3)
  assert_eq(
    batch.records[0].data.unwrap().appearance.unwrap().placement,
    @v3.Placement::PLACEMENT_BOTTOM,
  )
  assert_eq(
    batch.records[1].data.unwrap().appearance.unwrap().placement,
    @v3.Placement::PLACEMENT_TOP,
  )
  assert_eq(
    batch.records[2].data.unwrap().appearance.unwrap().placement,
    @v3.Placement::PLACEMENT_BOTTOM,
  )
}
