// JS-target only: fast-path JS record export and object import parity.

///|
test "lite js fast export matches array export byte for byte" {
  let recs = [
    @model.LiteRecord::new(
      id="7",
      position_ms=1500U,
      placement=@model.PLACEMENT_BOTTOM,
      color_rgb=0xFF0000U,
      font_size=18,
      send_time=1700000000L,
      author="a,b",
      text="hi <&>",
      source_tag="bili",
    ),
    @model.LiteRecord::new(
      id="0",
      position_ms=2500U,
      text="yo",
      source_tag="yt",
    ),
    @model.LiteRecord::new(id="", position_ms=0U, text="", source_tag="yt"),
    @model.LiteRecord::new(
      id="9",
      position_ms=3000U,
      placement=@model.PLACEMENT_TOP,
      color_rgb=0x00FF00U,
      grad_end_rgb=0x0000FF,
      like_count=5,
      opacity=80,
      text="grad",
    ),
  ]
  for target in ["bili-xml", "ddplay-json"] {
    for
      opts in [
        b"",
        ascii("bili_xml_legacy_p8=1\nddplay_emit_color_v2=1\n"),
        ascii("lossy_marker=0\n"),
      ] {
      let via_array = export_lite(recs, target, opts).unwrap()
      let via_js = export_lite_js_records(records_to_js(recs), target, opts).unwrap()
      assert_eq(via_js, via_array)
    }
  }
  let fast = export_lite_js_records(records_to_js(recs), "bili-xml", b"").unwrap()
  let text = @model.decode_utf8_lossy(fast, 0, fast.length())
  assert_true(text.contains("DANANY|1|\{@exporters.LITE_CLIENT_VERSION}|lite|bili-xml|"))
}

///|
test "lite js object import strips marker or rejects corrupted marker" {
  let marked = export_lite(
    [@model.LiteRecord::new(id="7", position_ms=1500U, text="hi")],
    "tencent-json",
    b"",
  ).unwrap()
  let root = @scan.js_parse_json_utf8(marked)
  match import_lite_object(root, "tencent-json") {
    Ok(records) => {
      assert_eq(records.length(), 1)
      assert_true((records[0].flags & @model.FLAG_LOSSY_REIMPORT) != 0U)
    }
    Err(e) => fail(e)
  }
  let corrupted = @scan.js_parse_json_str(
    "{\"barrage_list\":[{\"id\":\"1\",\"content\":\"DANANY|1|3.5.1|lite|bili-xml|bili|deadbeef\",\"time_offset\":\"1500\"}]}",
  )
  match import_lite_object(corrupted, "tencent-json") {
    Err(e) =>
      assert_eq(e, "lossy reimport rejected: corrupted dan-any export marker")
    Ok(_) => fail("expected rejection")
  }
  assert_eq(
    import_lite_object(corrupted, "tencent-json", allow_lossy_reimport=true)
    .unwrap()
    .length(),
    0,
  )
}
