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
