///|
test "resolve_gradient_skin returns exact stops and is case-insensitive" {
  assert_eq(
    @format.resolve_gradient_skin("bilibili"),
    Some([16478873U, 3389695U]),
  )
  assert_eq(
    @format.resolve_gradient_skin("SWEET"),
    Some([16739211U, 10639871U]),
  )
  assert_eq(@format.resolve_gradient_skin(" cyber "), Some([65415U, 6352895U]))
  assert_eq(
    @format.resolve_gradient_skin("sunset"),
    Some([16754470U, 16732754U]),
  )
  assert_eq(@format.resolve_gradient_skin("ocean"), Some([3027346U, 1835007U]))
  assert_eq(@format.resolve_gradient_skin("mint"), Some([4450683U, 3733975U]))
  assert_eq(
    @format.resolve_gradient_skin("rainbow"),
    Some(
      [
        16711680U, 16753920U, 16776960U, 65280U, 65535U, 255U, 8388863U,
      ],
    ),
  )
  assert_eq(@format.resolve_gradient_skin("unknown"), None)
  assert_eq(@format.resolve_gradient_skin(""), None)
}

///|
test "lerp_rgb endpoints, midpoint and clamping" {
  assert_eq(@format.lerp_rgb(0x000000U, 0xFFFFFFU, 0.0), 0x000000U)
  assert_eq(@format.lerp_rgb(0x000000U, 0xFFFFFFU, 1.0), 0xFFFFFFU)
  assert_eq(@format.lerp_rgb(0x000000U, 0xFFFFFFU, 0.5), 0x808080U)
  assert_eq(@format.lerp_rgb(0xFF0000U, 0x0000FFU, 0.5), 0x800080U)
  assert_eq(@format.lerp_rgb(0x102030U, 0x405060U, -1.0), 0x000000U)
  assert_eq(@format.lerp_rgb(0x102030U, 0x405060U, 2.0), 0x708090U)
}

///|
test "sample_gradient_rgb interpolation, clamping and single/empty stops" {
  let stops = [0xFF0000U, 0x0000FFU]
  assert_eq(@format.sample_gradient_rgb(stops, 0.0), 0xFF0000U)
  assert_eq(@format.sample_gradient_rgb(stops, 1.0), 0x0000FFU)
  assert_eq(@format.sample_gradient_rgb(stops, 0.5), 0x800080U)
  assert_eq(@format.sample_gradient_rgb(stops, -1.0), 0xFF0000U)
  assert_eq(@format.sample_gradient_rgb(stops, 2.0), 0x0000FFU)
  assert_eq(@format.sample_gradient_rgb([0x123456U], 0.7), 0x123456U)
  assert_eq(@format.sample_gradient_rgb([], 0.5), 0xFFFFFFU)
  let three = [0x000000U, 0xFF0000U, 0xFFFFFFU]
  assert_eq(@format.sample_gradient_rgb(three, 0.5), 0xFF0000U)
  assert_eq(@format.sample_gradient_rgb(three, 0.25), 0x800000U)
}

///|
test "format_compact_count mirrors k/w abbreviations" {
  assert_eq(@format.format_compact_count(0, true), "0")
  assert_eq(@format.format_compact_count(999, true), "999")
  assert_eq(@format.format_compact_count(1000, true), "1.0k")
  assert_eq(@format.format_compact_count(1234, true), "1.2k")
  assert_eq(@format.format_compact_count(9999, true), "10.0k")
  assert_eq(@format.format_compact_count(10000, true), "1.0w")
  assert_eq(@format.format_compact_count(10500, true), "1.1w")
  assert_eq(@format.format_compact_count(12345, true), "1.2w")
  assert_eq(@format.format_compact_count(12500, true), "1.3w")
  assert_eq(@format.format_compact_count(999999, true), "100.0w")
  assert_eq(@format.format_compact_count(12345, false), "12345")
}

///|
test "format_like_badge thresholds, icons and compact mode" {
  assert_eq(
    @format.format_like_badge(4, 5, 100, "♡", "🔥", "\u{200A}", true),
    None,
  )
  assert_eq(
    @format.format_like_badge(5, 5, 100, "♡", "🔥", "\u{200A}", true),
    Some("\u{200A}♡5"),
  )
  assert_eq(
    @format.format_like_badge(99, 5, 100, "♡", "🔥", " ", false),
    Some(" ♡99"),
  )
  assert_eq(
    @format.format_like_badge(100, 5, 100, "♡", "🔥", "", true),
    Some("🔥100"),
  )
  assert_eq(
    @format.format_like_badge(12345, 5, 100, "♡", "🔥", "\u{200A}", true),
    Some("\u{200A}🔥1.2w"),
  )
  assert_eq(
    @format.format_like_badge(12345, 5, 999999, "♡", "🔥", "", false),
    Some("♡12345"),
  )
}

///|
test "strip_count_suffix handles hair-space, ASCII variants and safety" {
  assert_eq(@format.strip_count_suffix("hello\u{200A}x\u{200A}3"), "hello")
  assert_eq(@format.strip_count_suffix("hello\u{200A}X\u{200A}10"), "hello")
  assert_eq(@format.strip_count_suffix("hello x 3"), "hello")
  assert_eq(@format.strip_count_suffix("hello x3"), "hello")
  assert_eq(@format.strip_count_suffix("hello X3"), "hello")
  assert_eq(@format.strip_count_suffix("中文 x 2"), "中文")
  assert_eq(@format.strip_count_suffix("a x 2 x 3"), "a x 2")
  assert_eq(@format.strip_count_suffix("plain"), "plain")
  assert_eq(@format.strip_count_suffix("x3"), "x3")
  assert_eq(@format.strip_count_suffix("hello\u{200A}x\u{200A}abc"), "hello\u{200A}x\u{200A}abc")
  assert_eq(@format.strip_count_suffix("hello x "), "hello x ")
  assert_eq(@format.strip_count_suffix("hello ×3"), "hello ×3")
}

///|
test "format_count_suffix replaces placeholders in one pass" {
  assert_eq(
    @format.format_count_suffix("你好", 5, "{text}\u{200A}x\u{200A}{count}"),
    "你好\u{200A}x\u{200A}5",
  )
  assert_eq(@format.format_count_suffix("abc", 3, "{count}:{text}"), "3:abc")
  assert_eq(@format.format_count_suffix("a", 2, "{text}{text}"), "aa")
  assert_eq(@format.format_count_suffix("plain", 9, "plain"), "plain")
  assert_eq(@format.format_count_suffix("{count}", 2, "{text}"), "{count}")
  assert_eq(@format.format_count_suffix("x", 2, "{unknown}"), "{unknown}")
}
