///|
test "rgb/argb 往返与 hex 形态" {
  assert_eq(@color.rgb_to_argb(0x123456U), 0xFF123456U)
  assert_eq(@color.argb_to_rgb(0x80123456U), 0x123456U)
  assert_eq(@color.rgb_to_hex(0x002E72U), "#002E72")
  assert_eq(@color.argb_to_hex(0xFF00FF00U), "#00FF00")
  assert_eq(@color.format_hex(0xABCDEFU, false), "ABCDEF")
}

///|
test "parse_rgb_hex 接受 # / 0x / 裸 6 位，拒绝 8 位与非 hex" {
  assert_eq(@color.parse_rgb_hex("#aAbBcC"), Some(0xAABBCCU))
  assert_eq(@color.parse_rgb_hex("0x123456"), Some(0x123456U))
  assert_eq(@color.parse_rgb_hex("FFFFFF"), Some(0xFFFFFFU))
  assert_eq(@color.parse_rgb_hex("#FF000000"), None)
  assert_eq(@color.parse_rgb_hex("12 45 6"), None)
}

///|
test "两色/多色渐变色标" {
  let g = @color.gradient_two(0xFF000000U, 0xFFFFFFFFU)
  assert_eq(g.stops.length(), 2)
  assert_eq(g.stops[0].color_argb, 0xFF000000U)
  assert_eq(g.stops[1].color_argb, 0xFFFFFFFFU)
  assert_eq(g.angle_deg, None)
  assert_eq(@color.gradient_even([]), None)
  let g3 = @color.gradient_even([1U, 2U, 3U]).unwrap()
  assert_eq(g3.stops.length(), 3)
}
