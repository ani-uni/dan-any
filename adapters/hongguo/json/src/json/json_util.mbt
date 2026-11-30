// hongguo JSON 适配器内部小工具（同包唯一一份，避免跨文件重复定义）。

///|
fn utf8(s : String) -> Bytes {
  @utf8.encode(s)
}

///|
fn jstr_opt(m : Map[String, @jsonlib.Json], key : String) -> String? {
  match m.get(key) {
    Some(@jsonlib.Json::String(s)) => Some(s)
    _ => None
  }
}

///|
fn obj_of(pairs : Array[(String, @jsonlib.Json)]) -> @jsonlib.Json {
  @json_ext.jobj(pairs)
}

///|
fn obj_of_map(m : Map[String, @jsonlib.Json]) -> @jsonlib.Json {
  @jsonlib.Json::object(m)
}

///|
fn pair_contains(pairs : Array[(String, @jsonlib.Json)], key : String) -> Bool {
  for p in pairs {
    if p.0 == key {
      return true
    }
  }
  false
}

///|
fn json_int(v : Int) -> @jsonlib.Json {
  @jsonlib.Json::number(v.to_double())
}

///|
fn json_int64(v : Int64) -> @jsonlib.Json {
  @jsonlib.Json::number(v.to_double())
}
