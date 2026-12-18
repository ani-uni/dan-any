///|
test "json_scalar_text：保留数字 repr 与字符串原值" {
  let obj = try @json.parse("{\"a\":101.0,\"b\":\"42\",\"c\":null}", preserve_number_repr=true) catch {
    _ => fail("parse failed")
  }
  match obj {
    @json.Json::Object(m) => {
      assert_eq(@json_ext.json_scalar_text(m.get("a")), Some("101.0"))
      assert_eq(@json_ext.json_scalar_text(m.get("b")), Some("42"))
      assert_eq(@json_ext.json_scalar_text(m.get("c")), None)
      assert_eq(@json_ext.json_scalar_text(m.get("missing")), None)
    }
    _ => fail("expected object")
  }
}

///|
test "json_to_int64：64 位整数 repr、整值浮点与字符串解析" {
  let obj = try
    @json.parse(
      "{\"big\":1234567890123456789,\"flt\":12.0,\"frac\":12.5,\"str\":\"-99\",\"bad\":\"abc\"}",
      preserve_number_repr=true,
    )
  catch {
    _ => fail("parse failed")
  }
  match obj {
    @json.Json::Object(m) => {
      assert_eq(@json_ext.json_to_int64(m.get("big")), Some(1234567890123456789L))
      assert_eq(@json_ext.json_to_int64(m.get("flt")), Some(12L))
      assert_eq(@json_ext.json_to_int64(m.get("frac")), None)
      assert_eq(@json_ext.json_to_int64(m.get("str")), Some(-99L))
      assert_eq(@json_ext.json_to_int64(m.get("bad")), None)
    }
    _ => fail("expected object")
  }
}
