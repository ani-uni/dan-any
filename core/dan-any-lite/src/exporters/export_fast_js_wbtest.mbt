///|
extern "js" fn js_make_dirty_records() -> @scan.JsVal =
  #| () => [{
  #|   id: "id\x081",
  #|   positionMs: 1000,
  #|   placement: 1,
  #|   colorRgb: 0xffffff,
  #|   gradEndRgb: -1,
  #|   likeCount: -1,
  #|   fontSize: 25,
  #|   opacity: 1,
  #|   sendTime: 1700000000,
  #|   author: "u\x08\t1",
  #|   sourceTag: "qq",
  #|   flags: 0,
  #|   text: "甲\x08乙\x00\x0B\x0C\x1F\t\n\r😀\uD800\uDC00x\uDC00\uD800\uFFFE\uFFFF&<>",
  #| }]

///|
test "export_js_records_fast: bili-xml strips XML 1.0 invalid chars and lone surrogates while ddplay-json preserves control chars" {
  let records = js_make_dirty_records()
  let opts = @model.parse_export_options(ascii_bytes("lossy_marker=0\n"))
  match export_js_records_fast(records, "bili-xml", opts) {
    Some(bytes) => {
      let out = @model.decode_utf8_lossy(bytes, 0, bytes.length())
      assert_true(!out.contains("\u{08}"))
      assert_true(!out.contains("\u{00}"))
      assert_true(!out.contains("\u{0B}"))
      assert_true(!out.contains("\u{0C}"))
      assert_true(!out.contains("\u{1F}"))
      assert_true(!out.contains("\u{FFFE}"))
      assert_true(!out.contains("\u{FFFF}"))
      assert_true(out.contains(",u&#9;1,id1,5\""))
      assert_true(out.contains(">甲乙\t\n\r😀\u{10000}x&amp;&lt;&gt;</d>"))
    }
    None => fail("expected bili-xml fast path result")
  }
  match export_js_records_fast(records, "ddplay-json", opts) {
    Some(bytes) => {
      let out = @model.decode_utf8_lossy(bytes, 0, bytes.length())
      assert_true(out.contains("\\b"))
    }
    None => fail("expected ddplay-json fast path result")
  }
}
