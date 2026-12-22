///|
test "soa roundtrip preserves all 13 fields" {
  let recs : Array[LiteRecord] = [
    LiteRecord::new(
      id="76561206160325066",
      position_ms=12345U,
      placement=PLACEMENT_TOP,
      color_rgb=0xCD87FFU,
      grad_end_rgb=0x7EC8FF,
      like_count=42,
      font_size=28,
      opacity=85,
      send_time=1730000123L,
      author="user_abc",
      text="前方高能 <神回> & \"经典\"",
      source_tag="bilibili",
      flags=FLAG_FROM_LIVE,
    ),
    LiteRecord::new(
      id="",
      position_ms=0U,
      placement=PLACEMENT_SCROLL_RTL,
      color_rgb=COLOR_WHITE,
      grad_end_rgb=-1,
      like_count=-1,
      font_size=25,
      opacity=-1,
      send_time=0L,
      author="",
      text="plain",
    ),
  ]
  let encoded = encode_soa(recs)
  assert_eq(encoded[0:4].to_owned(), b"DLT2")
  let decoded = decode_soa(encoded)
  assert_eq(decoded.length(), 2)
  assert_eq(decoded[0].id, "76561206160325066")
  assert_eq(decoded[0].position_ms, 12345U)
  assert_eq(decoded[0].placement, PLACEMENT_TOP)
  assert_eq(decoded[0].color_rgb, 0xCD87FFU)
  assert_eq(decoded[0].grad_end_rgb, 0x7EC8FF)
  assert_eq(decoded[0].like_count, 42)
  assert_eq(decoded[0].font_size, 28)
  assert_eq(decoded[0].opacity, 85)
  assert_eq(decoded[0].send_time, 1730000123L)
  assert_eq(decoded[0].author, "user_abc")
  assert_eq(decoded[0].text, "前方高能 <神回> & \"经典\"")
  assert_eq(decoded[0].source_tag, "bilibili")
  assert_eq(decoded[0].flags, FLAG_FROM_LIVE | FLAG_HAS_GRADIENT)
  assert_eq(decoded[1].opacity, -1)
  assert_eq(decoded[1].like_count, -1)
  assert_eq(decoded[1].grad_end_rgb, -1)
  assert_eq(decoded[1].flags, 0U)
}

///|
test "DLT2: truncated columns, pools and invalid cumulative offsets reject the whole batch" {
  let data = encode_soa([
    LiteRecord::new(id="a", author="甲", source_tag="bili", text="🌙"),
    LiteRecord::new(id="bb", author="乙", source_tag="baha", text="hello"),
  ])
  assert_eq(decode_soa(data).length(), 2)
  for i in 0..<data.length() {
    assert_true(decode_soa(data[0:i].to_owned()).is_empty())
  }
  for column in [8, 9, 10, 11] {
    let pos = SOA_HEADER_BYTES + (column * 2 + 1) * 4
    for bad in [0U, 4294967295U] {
      let buf = Buffer()
      buf.write_bytesview(data[:pos])
      write_u32_le(buf, bad)
      buf.write_bytesview(data[pos + 4:])
      assert_true(decode_soa(buf.to_bytes()).is_empty())
    }
  }
}

///|
test "color and time utilities" {
  assert_eq(parse_color_str("#ff00aa"), 0xFF00AAU)
  assert_eq(parse_color_str("rgb(255, 128, 0)"), 0xFF8000U)
  assert_eq(parse_color_str("16777215"), 0xFFFFFFU)
  assert_eq(parse_sec_str_to_ms("12.345"), 12345U)
  assert_eq(parse_sec_str_to_ms("4294967.29549"), 4294967295U)
  assert_eq(parse_sec_str_to_ms("4294967.2955"), 0U)
  assert_eq(parse_sec_str_to_ms("4294967.2965"), 0U)
  assert_eq(parse_sec_str_to_ms("4294968"), 0U)
  assert_eq(parse_sec_str_to_ms("18446744073709551617"), 0U)
  assert_eq(parse_hms_to_ms("1:02:03.45"), 3723450U)
  assert_eq(format_hex6(0x00AB12U), "00ab12")
}

///|
test "xml unescape handles named and numeric entities" {
  let raw = @utf8.encode("a &amp; b &lt;c&gt; &quot;d&quot; &#65; &#x1F600;")
  assert_eq(unescape_xml_bytes(raw, 0, raw.length()), "a & b <c> \"d\" A 😀")
}
