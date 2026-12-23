///|
fn ascii_bytes(s : String) -> Bytes {
  let arr : Array[Byte] = []
  for ch in s {
    arr.push(ch.to_int().to_byte())
  }
  Bytes::from_array(arr)
}

///|
test "generic ASS scales by reference height and sanitizes font/text" {
  let records = [
    @model.LiteRecord::new(
      id="1",
      position_ms=1000U,
      placement=@model.PLACEMENT_SCROLL_RTL,
      color_rgb=0xFF0000U,
      font_size=25,
      text="a\u{0001}b\nc",
    ),
    @model.LiteRecord::new(id="2", position_ms=2000U, text="\u{0007} "),
  ]
  let opts_hd = @model.parse_export_options(
    ascii_bytes(
      "ass_play_res_x=1280\nass_play_res_y=720\nass_reference_height=1080\nass_font_name=Foo,Bar\nass_base_font_size=25\nass_outline=2.0\nass_line_gap=2.0\nass_side_margin=4.0\nass_bottom_reserve_px=60\n",
    ),
  )
  let out_hd = export_generic_ass(records, opts_hd)
  let text_hd = @model.decode_utf8_lossy(out_hd, 0, out_hd.length())
  assert_true(text_hd.contains("Style: Default,Foo Bar,17,"))
  assert_true(text_hd.contains(",1.333,0,7,0,0,0,0"))
  assert_true(text_hd.contains("a b\\Nc"))
  assert_eq(text_hd.split("Dialogue:").collect().length(), 2)

  let opts_uhd = @model.parse_export_options(
    ascii_bytes(
      "ass_play_res_x=3840\nass_play_res_y=2160\nass_reference_height=1080\nass_font_name=,\nass_base_font_size=25\nass_outline=2.0\nass_line_gap=2.0\nass_side_margin=4.0\nass_bottom_reserve_px=60\n",
    ),
  )
  let out_uhd = export_generic_ass(
    [@model.LiteRecord::new(id="1", position_ms=1000U, text="hi")],
    opts_uhd,
  )
  let text_uhd = @model.decode_utf8_lossy(out_uhd, 0, out_uhd.length())
  assert_true(text_uhd.contains("Style: Default,SimHei,50,"))
  assert_true(text_uhd.contains(",4,0,7,0,0,0,0"))
}

///|
test "exporters map unified placement to target wire modes" {
  let records = [
    @model.LiteRecord::new(
      id="1",
      placement=@model.PLACEMENT_SCROLL_RTL,
      text="a",
    ),
    @model.LiteRecord::new(
      id="2",
      placement=@model.PLACEMENT_SCROLL_LTR,
      text="b",
    ),
    @model.LiteRecord::new(id="3", placement=@model.PLACEMENT_TOP, text="c"),
    @model.LiteRecord::new(id="4", placement=@model.PLACEMENT_BOTTOM, text="d"),
  ]
  let xml = export_bili_xml(records, @model.LiteExportOptions::default())
  let xml_s = @model.decode_utf8_lossy(xml, 0, xml.length())
  assert_true(xml_s.contains("0.00000,1,25,"))
  assert_true(xml_s.contains("0.00000,6,25,"))
  assert_true(xml_s.contains("0.00000,5,25,"))
  assert_true(xml_s.contains("0.00000,4,25,"))
  let dd = export_ddplay_json(records, @model.LiteExportOptions::default())
  let dd_s = @model.decode_utf8_lossy(dd, 0, dd.length())
  assert_true(dd_s.contains("\"p\":\"0.000,1,16777215,0\""))
  assert_true(dd_s.contains("\"p\":\"0.000,6,16777215,0\""))
  assert_true(dd_s.contains("\"p\":\"0.000,5,16777215,0\""))
  assert_true(dd_s.contains("\"p\":\"0.000,4,16777215,0\""))
}

///|
fn export_text(
  records : Array[@model.LiteRecord],
  target : String,
  opts : @model.LiteExportOptions,
) -> String {
  let out = export_lite(records, target, opts).unwrap()
  @model.decode_utf8_lossy(out, 0, out.length())
}

///|
fn marker_records(source_tag : String) -> Array[@model.LiteRecord] {
  [@model.LiteRecord::new(id="1", position_ms=1500U, text="hi", source_tag~)]
}

///|
test "export_lite injects a lite export marker record by default" {
  for target in ["ddplay-json", "bili-xml", "tencent-json"] {
    let text = export_text(
      marker_records("bili"),
      target,
      @model.LiteExportOptions::default(),
    )
    let marker = @wm.encode_export_marker(LITE_CLIENT_VERSION, "lite", target, ["bili"])
    assert_true(text.contains(marker))
    assert_true(text.contains("DANANY|1|\{LITE_CLIENT_VERSION}|lite|"))
    match @wm.decode_export_marker(marker) {
      Valid(info) => {
        assert_eq(info.schema_ver, 1)
        assert_eq(info.client_ver, LITE_CLIENT_VERSION)
        assert_eq(info.mode, "lite")
        assert_eq(info.transformer, target)
        assert_eq(info.sources, ["bili"])
      }
      _ => fail("expected valid marker")
    }
  }
  assert_true(
    export_text(
      marker_records("bili"),
      "dan_any.adapter.ddplay-json",
      @model.LiteExportOptions::default(),
    ).contains("|lite|ddplay-json|bili|"),
  )
  assert_true(
    @wm.decode_export_marker("DANANY|1|3.5.1|lite|bili-xml|bili|00000000")
    is Corrupted(_),
  )
}

///|
test "export_lite marker carries unique sanitized source tags" {
  let records = [
    @model.LiteRecord::new(id="1", position_ms=0U, text="a", source_tag="yt"),
    @model.LiteRecord::new(id="2", position_ms=0U, text="b"),
    @model.LiteRecord::new(id="3", position_ms=0U, text="c", source_tag="bili"),
    @model.LiteRecord::new(id="4", position_ms=0U, text="d", source_tag="yt"),
  ]
  let text = export_text(
    records,
    "ddplay-json",
    @model.LiteExportOptions::default(),
  )
  let marker = @wm.encode_export_marker(LITE_CLIENT_VERSION, "lite", "ddplay-json", [
    "yt", "bili", "bili",
  ])
  assert_true(text.contains(marker))
  assert_true(text.contains("\"count\":5,"))
  match @wm.decode_export_marker(marker) {
    Valid(info) => {
      assert_eq(info.sources.length(), 2)
      assert_true(info.sources.contains("bili") && info.sources.contains("yt"))
    }
    _ => fail("expected valid marker")
  }
  let no_sources = export_text(
    marker_records(""),
    "bili-xml",
    @model.LiteExportOptions::default(),
  )
  assert_true(no_sources.contains("|lite|bili-xml|unknown|"))
}

///|
test "export_lite skips marker for danuni targets, empty input, lossy_marker=0 or existing marker" {
  let records = marker_records("bili")
  for target in ["danuni-v2-json", "danuni-v2-pb", "danuni-v3-bundle"] {
    assert_true(
      !export_text(records, target, @model.LiteExportOptions::default()).contains(
        "DANANY|",
      ),
    )
  }
  assert_true(
    !export_text([], "bili-xml", @model.LiteExportOptions::default()).contains(
      "DANANY|",
    ),
  )
  for
    opts_text in [
      "lossy_marker=0", "lossy_marker=false", "lossy_marker=no", "lossy_marker=off",
    ] {
    let opts = @model.parse_export_options(ascii_bytes("\{opts_text}\n"))
    assert_true(!opts.lossy_marker)
    let text = export_text(records, "bili-xml", opts)
    assert_true(!text.contains("DANANY|"))
    assert_eq(text.split("<d ").collect().length(), 2)
  }
  assert_true(
    @model.parse_export_options(ascii_bytes("lossy_marker=1\n")).lossy_marker,
  )
  assert_true(@model.parse_export_options(b"").lossy_marker)
  assert_true(
    @model.parse_export_options(ascii_bytes("lossy_marker=garbage\n")).lossy_marker,
  )
  let existing = @wm.encode_export_marker("3.5.1", "lite", "bili-xml", ["bili"])
  let already = [
    @model.LiteRecord::new(id="1", position_ms=0U, text="a"),
    @model.LiteRecord::new(id="2", position_ms=0U, text=existing),
  ]
  assert_eq(
    export_text(already, "bili-xml", @model.LiteExportOptions::default())
    .split("<d ")
    .collect()
    .length(),
    3,
  )
}

///|
test "export_lite embed_mode: lossy injects marker, none omits marker, embed returns Err" {
  let records = [
    @model.LiteRecord::new(id="1", position_ms=1000U, text="hello", source_tag="bili"),
  ]
  let lossy_opts = @model.parse_export_options(ascii_bytes("lossy_marker=0\nembed_mode=lossy\n"))
  assert_true(lossy_opts.lossy_marker)
  assert_true(export_text(records, "bili-xml", lossy_opts).contains("DANANY|1|"))

  let none_opts = @model.parse_export_options(ascii_bytes("lossy_marker=1\nembed_mode=none\n"))
  assert_true(!none_opts.lossy_marker)
  assert_true(!export_text(records, "bili-xml", none_opts).contains("DANANY|"))

  let embed_opts = @model.parse_export_options(ascii_bytes("embed_mode=embed\n"))
  match export_lite(records, "bili-xml", embed_opts) {
    Err(msg) => assert_true(msg.contains("Full DanmakuBundle"))
    Ok(_) => fail("expected embed mode to fail in lite")
  }
}

///|
test "XML exporters strip XML 1.0 invalid chars and lone surrogates while JSON preserves escaped control chars" {
  let sb = StringBuilder()
  sb.write_string("甲\u{08}乙\u{00}\u{0B}\u{0C}\u{1F}\t\n\r😀\u{D7FF}\u{E000}\u{FFFD}")
  sb.write_char(Int::unsafe_to_char(0xD800))
  sb.write_string("x")
  sb.write_char(Int::unsafe_to_char(0xDC00))
  sb.write_string("\u{FFFE}\u{FFFF}&<>")
  let dirty = sb.to_string()
  let recs = [
    @model.LiteRecord::new(
      id="id\u{08}1",
      position_ms=1000U,
      author="u\u{08}\t\n\r1",
      text=dirty,
    ),
  ]
  let opts = @model.parse_export_options(ascii_bytes("lossy_marker=0\n"))
  for target in ["bili-xml", "iqiyi-xml", "tucao-xml"] {
    let out = export_text(recs, target, opts)
    assert_true(!out.contains("\u{08}"))
    assert_true(!out.contains("\u{00}"))
    assert_true(!out.contains("\u{0B}"))
    assert_true(!out.contains("\u{0C}"))
    assert_true(!out.contains("\u{1F}"))
    assert_true(!out.contains("\u{FFFE}"))
    assert_true(!out.contains("\u{FFFF}"))
    assert_true(out.contains("甲乙\t\n\r😀\u{D7FF}\u{E000}\u{FFFD}x&amp;&lt;&gt;"))
  }
  let bili_out = export_text(recs, "bili-xml", opts)
  assert_true(bili_out.contains(",u&#9;&#10;&#13;1,id1,5\""))
  // JSON 允许并转义控制字符，不作过滤
  let json_recs = [
    @model.LiteRecord::new(id="1", position_ms=1000U, author="u1", text="甲\u{08}乙"),
  ]
  let json_out = export_text(json_recs, "ddplay-json", opts)
  assert_true(json_out.contains("\\u0008"))
}

