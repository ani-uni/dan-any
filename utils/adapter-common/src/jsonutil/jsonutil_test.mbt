///|
test "parse_json_opt：合法 / 非法 UTF-8 / 空 / 非 JSON" {
  let utf8 = fn(s : String) -> Bytes { @utf8.encode(s) }
  match @jsonutil.parse_json_opt(utf8("[1,2]")) {
    Some(@jsonlib.Json::Array(a)) => assert_eq(a.length(), 2)
    _ => assert_true(false)
  }
  assert_eq(@jsonutil.parse_json_opt(utf8("")), None)
  assert_eq(@jsonutil.parse_json_opt(utf8("not json")), None)
  assert_eq(
    @jsonutil.parse_json_opt(Bytes::from_array([0xFF])),
    None,
  )
}

///|
test "obj_of / jstr_opt / push_to" {
  let j = @jsonutil.obj_of([("a", @jsonlib.Json::string("x"))])
  match j {
    @jsonlib.Json::Object(m) => {
      assert_eq(@jsonutil.jstr_opt(m, "a"), Some("x"))
      assert_eq(@jsonutil.jstr_opt(m, "b"), None)
    }
    _ => assert_true(false)
  }
  let map : Map[String, Array[(String, @jsonlib.Json)]] = Map::new()
  @jsonutil.push_to(map, "t", "k", @jsonlib.Json::number(1.0))
  @jsonutil.push_to(map, "t", "k", @jsonlib.Json::number(2.0))
  assert_eq(map["t"].length(), 1)
  assert_true(@jsonutil.contains_key(map["t"], "k"))
}
