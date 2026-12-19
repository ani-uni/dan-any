// ASS 写出：时间、转义、头部与事件。

///|
test "ass time：厘秒四舍五入" {
  assert_eq(format_ass_time(0U), "0:00:00.00")
  assert_eq(format_ass_time(61234U), "0:01:01.23")
  assert_eq(format_ass_time(9995U), "0:00:10.00")
}

///|
test "ass escape：大括号、换行、首尾空格" {
  let escaped = ass_escape_text("{x}\n y ")
  assert_true(escaped.contains("\\{"))
  assert_true(escaped.contains("\\}"))
  assert_true(escaped.contains("\\N"))
  assert_true(escaped.contains("\u{200B}"))
}

///|
test "ass writer：头部、样式与事件" {
  let options : AssOptions = { ..AssOptions::default(), outline: 0.0, bottom_reserve_px: 0 }
  let scroll = AssLayoutItem::{
    item: {
      text: "hello",
      placement: @v3.Placement::PLACEMENT_SCROLL_RTL,
      size_px: 25U,
      color_argb: 0xFFFF0000U,
      opacity: 100U,
      bold: false,
      position_ms: 1000U,
      order: 0,
    },
    width: 80,
    height: 25,
    start_ms: 1000U,
    end_ms: 9000U,
    top: 0,
    left: 0,
    comment: false,
  }
  let fixed = AssLayoutItem::{
    item: {
      text: "top",
      placement: @v3.Placement::PLACEMENT_TOP,
      size_px: 30U,
      color_argb: 0xFF000000U,
      opacity: 50U,
      bold: true,
      position_ms: 2000U,
      order: 1,
    },
    width: 40,
    height: 30,
    start_ms: 2000U,
    end_ms: 6000U,
    top: 25,
    left: 100,
    comment: false,
  }
  let bottom = AssLayoutItem::{
    item: {
      text: "bottom",
      placement: @v3.Placement::PLACEMENT_BOTTOM,
      size_px: 25U,
      color_argb: 0xFFFFFFFFU,
      opacity: 100U,
      bold: false,
      position_ms: 3000U,
      order: 2,
    },
    width: 60,
    height: 25,
    start_ms: 3000U,
    end_ms: 7000U,
    top: 995,
    left: 960,
    comment: false,
  }
  let text = write_ass([scroll, fixed, bottom], options, [";RawCompressType: zstd"])
  assert_true(text.contains("[Script Info]"))
  assert_true(text.contains("PlayResX: 1920"))
  assert_true(text.contains("[Events]"))
  assert_true(text.contains("\\an7\\move(1920,0,-80,0)"))
  assert_true(text.contains("\\an8\\pos(100,25)"))
  assert_true(text.contains("\\an2\\pos(960,1020)"))
  assert_true(text.contains("\\c&H0000FF&"))
  assert_true(text.contains("\\3c&HFFFFFF&"))
  assert_true(text.contains("\\fs30"))
  assert_true(text.contains("\\alpha&H7F&"))
  assert_true(text.contains("\\b1"))
  assert_true(text.contains(";RawCompressType: zstd"))
}
