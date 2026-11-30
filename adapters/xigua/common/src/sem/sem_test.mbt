// xigua-common/sem 单元测试。

///|
test "offset 毫秒串：0/边界/超界/负数/非数字" {
  assert_true(offset_ms_to_position_ms("0") is Some(_))
  assert_eq(offset_ms_to_position_ms("0").unwrap(), 0U)
  assert_eq(offset_ms_to_position_ms("4294967295").unwrap(), 4294967295U)
  assert_true(offset_ms_to_position_ms("4294967296") is None)
  assert_true(offset_ms_to_position_ms("-1") is None)
  assert_true(offset_ms_to_position_ms("abc") is None)
  assert_true(offset_ms_to_position_ms("") is None)
  assert_eq(offset_i64_to_position_ms(300197L).unwrap(), 300197U)
  assert_true(offset_i64_to_position_ms(-1L) is None)
  assert_eq(position_ms_to_offset(300197U), "300197")
}

///|
test "text_color：0xRRGGBB / 大小写 / 空 / 非法" {
  assert_eq(text_color_to_argb("0xfdfdfd").unwrap(), 4294835709U)
  assert_eq(text_color_to_argb("0XFF6969").unwrap(), 4294928745U)
  assert_eq(text_color_to_argb("fdfdfd").unwrap(), 4294835709U)
  assert_true(text_color_to_argb("") is None)
  assert_true(text_color_to_argb("0xfff") is None)
  assert_true(text_color_to_argb("0xgggggg") is None)
  assert_eq(argb_to_text_color(4294835709U), "0xfdfdfd")
  assert_eq(argb_to_text_color(4294928745U), "0xff6969")
  assert_eq(argb_to_text_color(4278190335U), "0x0000ff")
}

///|
test "位置恒滚动" {
  assert_eq(placement_scroll(), @v3.Placement::PLACEMENT_SCROLL_RTL)
}

///|
test "dan_any 往返：空/lossy/hex 解码" {
  match decode_dan_any("") {
    @dan_any.DanAnyDecodeResult::Empty => ()
    _ => assert_true(false)
  }
  match decode_dan_any("lossy") {
    @dan_any.DanAnyDecodeResult::Lossy => ()
    _ => assert_true(false)
  }
  match decode_dan_any("not-hex") {
    @dan_any.DanAnyDecodeResult::Invalid(_) => ()
    _ => assert_true(false)
  }
}
