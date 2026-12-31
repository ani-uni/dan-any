// White-box unit tests for Lite adapters, detection, and round-trip semantics across all 4 targets.

///|
test "detect_lite recognizes XML, JSON, ASS, PB, and delimited" {
  assert_eq(
    detect_lite(@utf8.encode("{\"barrage_list\":[]}"), "", ""),
    "dan_any.adapter.tencent-json",
  )
  assert_eq(
    detect_lite(
      @utf8.encode(
        "<?xml version=\"1.0\"?><i><d p=\"1,1,25,16777215,0,0,a,1,5\">hi</d></i>",
      ),
      "",
      "",
    ),
    "dan_any.adapter.bili-xml",
  )
  assert_eq(
    detect_lite(
      @utf8.encode("<i><d p='1,1,25,16777215,1700000000'>hi</d></i>"),
      "",
      "",
    ),
    "dan_any.adapter.tucao-xml",
  )
  assert_eq(
    detect_lite(
      @utf8.encode("<danmu><code>A00000</code><data></data></danmu>"),
      "",
      "",
    ),
    "dan_any.adapter.iqiyi-xml",
  )
  assert_eq(
    detect_lite(
      @utf8.encode("[Script Info]\nPlayResX: 1920\n[Events]\n"),
      "",
      "",
    ),
    "dan_any.adapter.generic-ass",
  )
  assert_eq(
    detect_lite(@utf8.encode("1.5,hello\n2.0,world\n"), "test.csv", ""),
    "dan_any.adapter.generic-delimited",
  )
}

///|
test "bili-xml tolerates unescaped < inside text body" {
  let xml = @utf8.encode(
    "<i><d p=\"2.5,5,25,16711680,1700000000,0,u1,99,8\">a < b &amp; c</d></i>",
  )
  let recs = parse_bili_xml_bytes(xml)
  assert_eq(recs.length(), 1)
  assert_eq(recs[0].position_ms, 2500U)
  assert_eq(recs[0].placement, @model.PLACEMENT_TOP)
  assert_eq(recs[0].color_rgb, 0xFF0000U)
  assert_eq(recs[0].text, "a < b & c")
  assert_eq(recs[0].id, "99")
  assert_eq(recs[0].author, "u1")
}

///|
test "import_lite_bytes tencent-json extracts gradient and likes" {
  let json = @utf8.encode(
    "{\"barrage_list\":[{\"id\":\"101\",\"time_offset\":\"1500\",\"up_count\":\"42\",\"create_time\":\"1700000000\",\"content\":\"hi\",\"vuid\":\"u9\",\"track_type\":1,\"content_style\":\"{\\\"color\\\":\\\"ffffff\\\",\\\"gradient_colors\\\":[\\\"ff0000\\\",\\\"00ff00\\\"]}\"}]}",
  )
  match import_lite_bytes(json, "tencent-json") {
    Ok(recs) => {
      assert_eq(recs.length(), 1)
      assert_eq(recs[0].id, "101")
      assert_eq(recs[0].position_ms, 1500U)
      assert_eq(recs[0].placement, @model.PLACEMENT_TOP)
      assert_eq(recs[0].color_rgb, 0xFF0000U)
      assert_eq(recs[0].grad_end_rgb, 0x00FF00)
      assert_eq(recs[0].like_count, 42)
      assert_eq(recs[0].send_time, 1700000000L)
      assert_eq(recs[0].author, "u9")
      assert_eq(recs[0].text, "hi")
    }
    Err(e) => fail(e)
  }
}

///|
test "generic-delimited handles clock comma decimals and comments" {
  let raw = @utf8.encode(
    "# comment\n00:01:02,500,hello, world\n3.25\ttab text\n",
  )
  let recs = parse_generic_delimited_bytes(raw)
  assert_eq(recs.length(), 2)
  assert_eq(recs[0].position_ms, 62500U)
  assert_eq(recs[0].text, "hello, world")
  assert_eq(recs[1].position_ms, 3250U)
  assert_eq(recs[1].text, "tab text")
}

///|
test "malformed and truncated inputs do not panic or loop" {
  // Truncated JSON & stray closing brackets (must never infinite-loop)
  assert_eq(
    import_lite_bytes(@utf8.encode("{\"barrage_list\":[{"), "tencent-json")
    .unwrap()
    .length(),
    0,
  )
  assert_true(
    import_lite_bytes(
      @utf8.encode("{\"barrage_list\":[{\"content\":\"ab"),
      "tencent-json",
    )
    .unwrap()
    .length() <=
    1,
  )
  assert_eq(
    import_lite_bytes(
      @utf8.encode("{\"comments\":[{\"cid\":1,]}]}"),
      "ddplay-json",
    )
    .unwrap()
    .length(),
    0,
  )
  assert_eq(
    import_lite_bytes(@utf8.encode("{\"data\":[}]}"), "dplayer-json")
    .unwrap()
    .length(),
    0,
  )
  // Unpaired UTF-16 surrogate in JSON string must not drop the whole record
  let sur = import_lite_bytes(
    @utf8.encode(
      "{\"barrage_list\":[{\"content\":\"pre\\ud800post\",\"time_offset\":\"100\"}]}",
    ),
    "tencent-json",
  ).unwrap()
  assert_eq(sur.length(), 1)
  assert_true(sur[0].text.contains("pre") && sur[0].text.contains("post"))
  // Malformed DLT1 SoA with negative/huge pool length must not trap
  let bad_soa = b"DLT1\x01\x00\x00\x00\xf0\xff\xff\xff\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00"
  assert_eq(@model.decode_soa(bad_soa).length(), 0)
  // detect_lite must not false-positive on plain text or unknown JSON/XML
  assert_eq(detect_lite(@utf8.encode("hello,world"), "", ""), "")
  assert_eq(detect_lite(@utf8.encode("{\"a\":1,\"b\":2}"), "", ""), "")
  assert_eq(detect_lite(@utf8.encode("<a,b>"), "", ""), "")
  // Truncated PB varint / bad length
  assert_eq(
    parse_bili_pb_bytes(b"\x0a\xff\xff\xff\xff\x0f\x08\x01").length(),
    0,
  )
  assert_eq(parse_danuni_v3_bundle_bytes(b"\x0a\x99\x99\x01").length(), 0)
  // Unclosed XML
  assert_eq(
    parse_bili_xml_bytes(
      @utf8.encode("<i><d p=\"1,1,25,16777215,0,0,a,1\">no close"),
    ).length(),
    0,
  )
  assert_eq(
    parse_iqiyi_xml_bytes(@utf8.encode("<danmu><bulletInfo><content>abc")).length(),
    0,
  )
  // Bad SQLite magic
  assert_eq(
    parse_animeko_sqlite_bytes(@utf8.encode("not a sqlite file at all")).length(),
    0,
  )
  // Unknown adapter returns Err
  assert_true(import_lite_bytes(b"", "nonexistent-adapter") is Err(_))
}

///|
test "lenient leshi start accepts string and bare array" {
  let json = @utf8.encode(
    "[{\"_id\":\"l1\",\"txt\":\"hi\",\"start\":\"12.5\",\"position\":1,\"color\":\"#ff0000\",\"font\":\"l\",\"uid\":\"123\"},{\"_id\":\"l2\",\"txt\":\"yo\",\"start\":3,\"position\":3,\"color\":\"#00ff00\"}]",
  )
  match import_lite_bytes(json, "leshi-json") {
    Ok(recs) => {
      assert_eq(recs.length(), 2)
      assert_eq(recs[0].position_ms, 12500U)
      assert_eq(recs[0].placement, @model.PLACEMENT_TOP)
      assert_eq(recs[0].color_rgb, 0xFF0000U)
      assert_eq(recs[0].font_size, 24)
      assert_eq(recs[0].author, "123")
      assert_eq(recs[1].position_ms, 3000U)
      assert_eq(recs[1].placement, @model.PLACEMENT_BOTTOM)
    }
    Err(e) => fail(e)
  }
}

///|
test "lenient xigua offset_time accepts string or number and bare array" {
  let json = @utf8.encode(
    "[{\"danmaku_id\":\"9\",\"text\":\"hi\",\"offset_time\":\"1500\",\"digg_count\":\"7\",\"user_info\":{\"user_id\":\"u\"},\"text_color\":\"#ff0000\",\"gradient_colors\":[\"#ff0000\",\"#0000ff\"]},{\"danmaku_id\":\"10\",\"text\":\"yo\",\"offset_time\":2500}]",
  )
  match import_lite_bytes(json, "xigua-json") {
    Ok(recs) => {
      assert_eq(recs.length(), 2)
      assert_eq(recs[0].position_ms, 1500U)
      assert_eq(recs[0].color_rgb, 0xFF0000U)
      assert_eq(recs[0].grad_end_rgb, 0x0000FF)
      assert_eq(recs[0].like_count, 7)
      assert_eq(recs[0].author, "u")
      assert_eq(recs[1].position_ms, 2500U)
    }
    Err(e) => fail(e)
  }
}

///|
test "lenient maiduidui color fallback and bare/barrageList envelopes" {
  let bare = @utf8.encode(
    "[{\"uuid\":\"m1\",\"content\":\"hi\",\"color\":\"#ff0000\",\"times\":\"2.5\",\"memberUuid\":\"u\",\"likeNum\":3}]",
  )
  match import_lite_bytes(bare, "maiduidui-json") {
    Ok(recs) => {
      assert_eq(recs.length(), 1)
      assert_eq(recs[0].color_rgb, 0xFF0000U)
      assert_eq(recs[0].position_ms, 2500U)
      assert_eq(recs[0].like_count, 3)
      assert_eq(recs[0].author, "u")
    }
    Err(e) => fail(e)
  }
  let envelope = @utf8.encode(
    "{\"barrageList\":[{\"uuid\":\"m2\",\"content\":\"yo\",\"color\":\"16711680\",\"times\":3}]}",
  )
  match import_lite_bytes(envelope, "maiduidui-json") {
    Ok(recs) => {
      assert_eq(recs.length(), 1)
      assert_eq(recs[0].color_rgb, 0xFF0000U)
      assert_eq(recs[0].position_ms, 3000U)
    }
    Err(e) => fail(e)
  }
}

///|
test "ddplay p repairs legacy hex color tokens" {
  let json = @utf8.encode(
    "{\"comments\":[{\"cid\":7001,\"p\":\"12.5,1,biliFF0000,[bili]\",\"m\":\"带前缀\"},{\"cid\":7002,\"p\":\"12.5,1,FF0000,user\",\"m\":\"纯hex\"},{\"cid\":7003,\"p\":\"12.5,6,16777215,user\",\"m\":\"十进制逆向\"}]}",
  )
  match import_lite_bytes(json, "ddplay-json") {
    Ok(recs) => {
      assert_eq(recs.length(), 3)
      assert_eq(recs[0].color_rgb, 0xFF0000U)
      assert_eq(recs[0].author, "[bili]")
      assert_eq(recs[0].placement, @model.PLACEMENT_SCROLL_RTL)
      assert_eq(recs[1].color_rgb, 0xFF0000U)
      assert_eq(recs[1].author, "user")
      assert_eq(recs[2].color_rgb, 0xFFFFFFU)
      assert_eq(recs[2].placement, @model.PLACEMENT_SCROLL_LTR)
    }
    Err(e) => fail(e)
  }
}

///|
test "unified placement values from XML modes" {
  let xml = @utf8.encode(
    "<i><d p=\"1,1,25,1,0,0,a,1,5\">a</d><d p=\"1,4,25,1,0,0,a,2,5\">b</d><d p=\"1,5,25,1,0,0,a,3,5\">c</d><d p=\"1,6,25,1,0,0,a,4,5\">d</d></i>",
  )
  let recs = parse_bili_xml_bytes(xml)
  assert_eq(recs.length(), 4)
  assert_eq(recs[0].placement, 1)
  assert_eq(recs[0].placement, @model.PLACEMENT_SCROLL_RTL)
  assert_eq(recs[1].placement, 4)
  assert_eq(recs[1].placement, @model.PLACEMENT_BOTTOM)
  assert_eq(recs[2].placement, 3)
  assert_eq(recs[2].placement, @model.PLACEMENT_TOP)
  assert_eq(recs[3].placement, 2)
  assert_eq(recs[3].placement, @model.PLACEMENT_SCROLL_LTR)
}

///|
test "XML parsers tolerate control chars such as U+0008 on input" {
  let bili_recs = parse_bili_xml_bytes(
    @utf8.encode(
      "<i><d p=\"1,1,25,16777215,0,0,a,1,5\">甲\u{08}乙</d></i>",
    ),
  )
  assert_eq(bili_recs.length(), 1)
  assert_eq(bili_recs[0].text, "甲\u{08}乙")

  let iqiyi_recs = parse_iqiyi_xml_bytes(
    @utf8.encode(
      "<danmu><bulletInfo><contentId>1</contentId><content>甲\u{08}乙</content><showTime>1</showTime><color>ffffff</color><contentType>0</contentType></bulletInfo></danmu>",
    ),
  )
  assert_eq(iqiyi_recs.length(), 1)
  assert_eq(iqiyi_recs[0].text, "甲\u{08}乙")

  let tucao_recs = parse_tucao_xml_bytes(
    @utf8.encode(
      "<i><d p='1,1,25,16777215,0'>甲\u{08}乙</d></i>",
    ),
  )
  assert_eq(tucao_recs.length(), 1)
  assert_eq(tucao_recs[0].text, "甲\u{08}乙")
}

///|
test "Bili PB proto3 omitted and explicit black match Full" {
  let records = parse_bili_pb_bytes(
    b"\x0a\x05\x18\x01\x3a\x01A\x0a\x07\x18\x01\x28\x00\x3a\x01B\x0a\x0a\x18\x01\x28\xff\xff\xff\x07\x3a\x01C",
  )
  assert_eq(records.length(), 3)
  assert_eq(records[0].color_rgb, 0U)
  assert_eq(records[1].color_rgb, 0U)
  assert_eq(records[2].color_rgb, @model.COLOR_WHITE)
}

///|
test "Bili PB native mode flags" {
  let records = parse_bili_pb_bytes(
    b"\x0a\x05\x18\x07\x3a\x01A\x0a\x07\x18\x08\x28\x00\x3a\x01B\x0a\x07\x18\x09\x28\x01\x3a\x01C",
  )
  assert_eq(records.length(), 3)
  assert_eq(records[0].flags, @model.FLAG_BILI_NATIVE_MODE7)
  assert_eq(records[1].flags, @model.FLAG_BILI_NATIVE_MODE8)
  assert_eq(records[2].flags, @model.FLAG_BILI_NATIVE_MODE9)
}
