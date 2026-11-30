// JSON 小工具：适配器 envelope 判别与扩展载荷构造的重复实现。
//
// `parse_json_opt` 收拢前在 8 个 json 适配器中逐字节相同；`obj_of` 在 9 个包中
// 转调 @json_ext.jobj；`jstr_opt` / `contains_key` / `push_to` 也是逐字节重复。

///|
/// UTF-8 Bytes → JSON；解码失败 / 空串 / 解析失败 → None（detect 用，不抛错）。
pub fn parse_json_opt(bytes : Bytes) -> @jsonlib.Json? {
  let text : String = try {
    @utf8.decode(bytes.clamped_view())
  } catch {
    _ => return None
  }
  if text == "" {
    return None
  }
  let parsed : Result[@jsonlib.Json, Error] = try {
    Ok(@jsonlib.parse(text))
  } catch {
    _ => Err(Failure("json parse failed"))
  }
  match parsed {
    Ok(j) => Some(j)
    Err(_) => None
  }
}

///|
/// 键值对数组 → JSON 对象（保序；转调 core json_ext.jobj）
pub fn obj_of(pairs : Array[(String, @jsonlib.Json)]) -> @jsonlib.Json {
  let m : Map[String, @jsonlib.Json] = Map::new()
  for pair in pairs {
    m[pair.0] = pair.1
  }
  @jsonlib.Json::object(m)
}

///|
/// 从 JSON 对象取字符串（缺失或非字符串 → None）
pub fn jstr_opt(
  m : Map[String, @jsonlib.Json],
  key : String,
) -> String? {
  match m.get(key) {
    Some(@jsonlib.Json::String(s)) => Some(s)
    _ => None
  }
}

///|
/// 键值数组中是否含指定键
pub fn contains_key(pairs : Array[(String, @jsonlib.Json)], key : String) -> Bool {
  for p in pairs {
    if p.0 == key {
      return true
    }
  }
  false
}

///|
/// 把键值追加到指定载荷（同键只保留首次）
pub fn push_to(
  by_type : Map[String, Array[(String, @jsonlib.Json)]],
  payload_type : String,
  key : String,
  v : @jsonlib.Json,
) -> Unit {
  let cur = match by_type.get(payload_type) {
    Some(a) => a
    None => []
  }
  if !contains_key(cur, key) {
    cur.push((key, v))
  }
  by_type[payload_type] = cur
}

///|
/// 构造 ExtensionPayload（UTF-8 编码 data）
pub fn ext_payload(
  platform : String,
  payload_type : String,
  data : String,
) -> @v3.ExtensionPayload {
  { platform, payload_type, version: 1U, data: @utf8.encode(data) }
}
