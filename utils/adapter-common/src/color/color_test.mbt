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
test "逐通道 8 位取值：RGB/ARGB 与十六进制往返" {
  for i in 0..<256 {
    let channel = i.reinterpret_as_uint()
    for rgb in [channel, channel << 8, channel << 16, 0x123456U] {
      let argb = (channel << 24) | rgb
      assert_eq(@color.argb_to_rgb(argb), rgb)
      assert_eq(@color.rgb_to_argb(rgb), 0xFF000000U | rgb)
      assert_eq(@color.parse_rgb_hex(@color.argb_to_hex(argb)), Some(rgb))
    }
  }
}

///|
test "两色/多色渐变色标" {
  let g = @color.gradient_two(0xFF000000U, 0xFFFFFFFFU)
  assert_eq(g.stops.length(), 2)
  assert_eq(g.stops[0].color_argb, 0xFF000000U)
  assert_eq(g.stops[1].color_argb, 0xFFFFFFFFU)
  assert_eq(g.angle_deg, None)
  assert_eq(@color.gradient_even([]), None)
  let colors = [0x00112233U, 0x80445566U, 0x80445566U, 0xFFAABBCCU]
  let gradient = @color.gradient_even(colors).unwrap()
  assert_eq(gradient.stops.map(stop => stop.color_argb), colors)
  assert_true(gradient.stops.all(stop => stop.position_permille is None))
}
