// 宽度估算与碰撞布局。

///|
test "width：CJK 比 ASCII 宽" {
  let ascii = estimate_line_width("ab", 25U, false, 1.0)
  let cjk = estimate_line_width("测试", 25U, false, 1.0)
  assert_true(cjk > ascii)
}

///|
test "width：多行取最宽行" {
  let expected = estimate_line_width("测试", 25U, false, 1.0)
  assert_eq(measure_text_width(None, "a\n测试", 25U, false, 1.0), expected)
}

///|
test "width：宿主回调覆盖估算" {
  let measure : WidthMeasure = fn(line, _size, _bold) {
    if line == "固定" { 100 } else { 1 }
  }
  assert_eq(measure_text_width(Some(measure), "固定", 25U, false, 1.0), 100)
}

///|
fn scroll_item(text : String, position : UInt, order : Int) -> AssItem {
  {
    text,
    placement: @v3.Placement::PLACEMENT_SCROLL_RTL,
    size_px: 25U,
    color_argb: 0xFFFFFFFFU,
    opacity: 100U,
    bold: false,
    position_ms: position,
    order,
  }
}

///|
test "layout：同屏滚动弹幕分到不同轨道" {
  let options = AssOptions::default()
  let items = [scroll_item("abcdef", 0U, 0), scroll_item("abcdef", 0U, 1)]
  let result = layout_items(items, options, None)
  assert_eq(result.length(), 2)
  assert_true(result[0].top != result[1].top)
  assert_true(!result[0].comment && !result[1].comment)
}

///|
test "layout：单轨道满时延迟起播" {
  let options : AssOptions = {
    ..AssOptions::default(),
    play_res_y: 40,
    bottom_reserve_px: 0,
    max_delay_ms: 5000U,
    outline: 0.0,
    shadow: 0.0,
  }
  let items = [scroll_item("abcdef", 0U, 0), scroll_item("abcdef", 0U, 1)]
  let result = layout_items(items, options, None)
  assert_eq(result.length(), 2)
  assert_true(result[1].start_ms > result[0].start_ms)
  assert_true(!result[1].comment)
}

///|
test "layout：固定弹幕轨道不足降级 Comment" {
  let options : AssOptions = {
    ..AssOptions::default(),
    play_res_x: 200,
    play_res_y: 100,
    bottom_reserve_px: 0,
    max_delay_ms: 0U,
    outline: 0.0,
    fix_time_ms: 4000U,
  }
  let items : Array[AssItem] = []
  for i in 0..<6 {
    items.push({
      text: "top",
      placement: @v3.Placement::PLACEMENT_TOP,
      size_px: 25U,
      color_argb: 0xFFFFFFFFU,
      opacity: 100U,
      bold: false,
      position_ms: 0U,
      order: i,
    })
  }
  let result = layout_items(items, options, None)
  assert_eq(result.length(), 6)
  assert_eq(result.filter(fn(x) { x.comment }).length(), 2)
}

///|
test "layout：底部弹幕贴底且不越界" {
  let options : AssOptions = {
    ..AssOptions::default(),
    play_res_x: 200,
    play_res_y: 100,
    bottom_reserve_px: 10,
    outline: 0.0,
    max_delay_ms: 5000U,
  }
  let item : AssItem = {
    text: "bottom",
    placement: @v3.Placement::PLACEMENT_BOTTOM,
    size_px: 25U,
    color_argb: 0xFFFFFFFFU,
    opacity: 100U,
    bold: false,
    position_ms: 0U,
    order: 0,
  }
  let result = layout_items([item], options, None)
  assert_eq(result.length(), 1)
  assert_true(!result[0].comment)
  assert_true(result[0].top + result[0].height <= 90)
  assert_true(result[0].top > 0)
}

///|
test "layout：前后不重叠的滚动弹幕复用轨道" {
  let options = AssOptions::default()
  let items = [scroll_item("abcdef", 0U, 0), scroll_item("abcdef", 20000U, 1)]
  let result = layout_items(items, options, None)
  assert_eq(result[0].top, result[1].top)
}

///|
test "layout：scroll_area 仅限制滚动区域，底部弹幕仍贴底" {
  let options : AssOptions = {
    ..AssOptions::default(),
    play_res_x: 1920,
    play_res_y: 1080,
    bottom_reserve_px: 60,
    scroll_area: 0.4,
    outline: 2.0,
    line_gap: 2.0,
    max_delay_ms: 0U,
    drop_overflow: false,
  }
  let items : Array[AssItem] = []
  for i in 0..<12 {
    items.push({
      text: "scroll-\{i}",
      placement: @v3.Placement::PLACEMENT_SCROLL_RTL,
      size_px: 40U,
      color_argb: 0xFFFFFFFFU,
      opacity: 100U,
      bold: false,
      position_ms: 1000U,
      order: i,
    })
  }
  items.push({
    text: "bottom-stay",
    placement: @v3.Placement::PLACEMENT_BOTTOM,
    size_px: 40U,
    color_argb: 0xFFFFFFFFU,
    opacity: 100U,
    bold: false,
    position_ms: 1000U,
    order: 99,
  })
  let result = layout_items(items, options, None)
  let visible_scroll = result.filter(fn(x) {
    !x.comment && x.item.placement == @v3.Placement::PLACEMENT_SCROLL_RTL
  })
  let overflow_scroll = result.filter(fn(x) {
    x.comment && x.item.placement == @v3.Placement::PLACEMENT_SCROLL_RTL
  })
  assert_true(visible_scroll.length() > 0)
  assert_true(overflow_scroll.length() > 0)
  for s in visible_scroll {
    assert_true(s.top >= 2)
    assert_true(s.top + s.height <= 432)
  }
  let bottom_items = result.filter(fn(x) {
    x.item.placement == @v3.Placement::PLACEMENT_BOTTOM
  })
  assert_eq(bottom_items.length(), 1)
  assert_true(!bottom_items[0].comment)
  assert_eq(bottom_items[0].left, 960)
  assert_eq(bottom_items[0].top + bottom_items[0].height, 1018)
}

///|
test "layout：滚动与顶底固定弹幕分层独立，不互挤也不互相丢弃" {
  let options : AssOptions = {
    ..AssOptions::default(),
    play_res_x: 1920,
    play_res_y: 100,
    bottom_reserve_px: 0,
    outline: 0.0,
    line_gap: 0.0,
    max_delay_ms: 0U,
  }
  let items : Array[AssItem] = [
    scroll_item("s1", 0U, 0),
    scroll_item("s2", 0U, 1),
    scroll_item("s3", 0U, 2),
    scroll_item("s4", 0U, 3),
    {
      text: "top-fixed",
      placement: @v3.Placement::PLACEMENT_TOP,
      size_px: 25U,
      color_argb: 0xFFFFFFFFU,
      opacity: 100U,
      bold: false,
      position_ms: 0U,
      order: 4,
    },
    {
      text: "bottom-fixed",
      placement: @v3.Placement::PLACEMENT_BOTTOM,
      size_px: 25U,
      color_argb: 0xFFFFFFFFU,
      opacity: 100U,
      bold: false,
      position_ms: 0U,
      order: 5,
    },
  ]
  let result = layout_items(items, options, None)
  let top_item = result.filter(fn(x) { x.item.text == "top-fixed" })[0]
  let bot_item = result.filter(fn(x) { x.item.text == "bottom-fixed" })[0]
  assert_true(!top_item.comment)
  assert_true(!bot_item.comment)
  assert_eq(top_item.top, 0)
  assert_eq(bot_item.top, 75)
}

///|
test "layout：逆向滚动（LTR）与正向滚动（RTL）独立避让，顶底共享固定层防重叠" {
  let options : AssOptions = {
    ..AssOptions::default(),
    play_res_x: 1920,
    play_res_y: 50,
    bottom_reserve_px: 0,
    outline: 0.0,
    max_delay_ms: 0U,
  }
  let items : Array[AssItem] = [
    scroll_item("rtl", 0U, 0),
    {
      text: "ltr",
      placement: @v3.Placement::PLACEMENT_SCROLL_LTR,
      size_px: 25U,
      color_argb: 0xFFFFFFFFU,
      opacity: 100U,
      bold: false,
      position_ms: 0U,
      order: 1,
    },
    {
      text: "t1",
      placement: @v3.Placement::PLACEMENT_TOP,
      size_px: 25U,
      color_argb: 0xFFFFFFFFU,
      opacity: 100U,
      bold: false,
      position_ms: 0U,
      order: 2,
    },
    {
      text: "b1",
      placement: @v3.Placement::PLACEMENT_BOTTOM,
      size_px: 25U,
      color_argb: 0xFFFFFFFFU,
      opacity: 100U,
      bold: false,
      position_ms: 0U,
      order: 3,
    },
    {
      text: "b2",
      placement: @v3.Placement::PLACEMENT_BOTTOM,
      size_px: 25U,
      color_argb: 0xFFFFFFFFU,
      opacity: 100U,
      bold: false,
      position_ms: 0U,
      order: 4,
    },
  ]
  let result = layout_items(items, options, None)
  let rtl = result.filter(fn(x) { x.item.text == "rtl" })[0]
  let ltr = result.filter(fn(x) { x.item.text == "ltr" })[0]
  let t1 = result.filter(fn(x) { x.item.text == "t1" })[0]
  let b1 = result.filter(fn(x) { x.item.text == "b1" })[0]
  let b2 = result.filter(fn(x) { x.item.text == "b2" })[0]
  assert_eq(rtl.top, 0)
  assert_eq(ltr.top, 0)
  assert_eq(t1.top, 0)
  assert_eq(b1.top, 25)
  assert_true(b2.comment)
}
