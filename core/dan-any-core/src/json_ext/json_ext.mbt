// JSON 小工具：适配器共用的对象构造与扩展载荷读取。
//
// 收拢前 `jobj` 在 9 个包里各写一遍、`read_ext_object` 在 6 个包里各写一遍，
// 内容逐字节相同。放在 core 供各适配器包复用。

///| 标准扩展：平台原始弹幕 ID（平台 ID 空间不唯一时可为平台作用域限定形式）。
///| data 为 ID 的 UTF-8 字节（非 JSON），由各适配器在导入时写入，
///| core/parser 与 detaolu 只读这一个标准载荷，不碰平台私有 schema。
pub const PLATFORM_ID_EXT_TYPE : String = "dan_any.platform_id"

///| 标准扩展：实例标识（federation 场景区分自身/外部实例来源）。
pub const INSTANCE_ID_EXT_TYPE : String = "dan_any.instance_id"

///|
pub fn make_platform_id_ext(platform : String, id : String) -> @v3.ExtensionPayload {
  {
    platform,
    payload_type: PLATFORM_ID_EXT_TYPE,
    version: 1U,
    data: @utf8.encode(id),
  }
}

///|
pub fn make_instance_id_ext(platform : String, id : String) -> @v3.ExtensionPayload {
  {
    platform,
    payload_type: INSTANCE_ID_EXT_TYPE,
    version: 1U,
    data: @utf8.encode(id),
  }
}

///| 从 origin 读出标准载荷的 UTF-8 文本（缺失/空/解码失败 → None）。
fn read_std_text(o : @v3.OriginRecord, payload_type : String) -> String? {
  let mut out : String? = None
  for e in o.extensions {
    if e.payload_type == payload_type {
      let r : Result[Unit, Error] = try {
        let s = @utf8.decode(e.data.clamped_view())
        if !s.is_empty() {
          out = Some(s)
        }
        Ok(())
      } catch {
        _ => Ok(())
      }
      ignore(r)
    }
  }
  out
}

///| 从 origin 读出标准平台弹幕 ID（缺失/空/解码失败 → None）。
pub fn read_platform_id(o : @v3.OriginRecord) -> String? {
  read_std_text(o, PLATFORM_ID_EXT_TYPE)
}

///| 从 origin 读出标准实例标识（缺失/空 → None）。
pub fn read_instance_id(o : @v3.OriginRecord) -> String? {
  read_std_text(o, INSTANCE_ID_EXT_TYPE)
}

///| 字节是否存在 ASCII 子串（大小写敏感；用于 detect 前置快筛）。
///| UTF-8 下字段名/标签均为 ASCII，直接按字节扫描比解码 + 完整 JSON 解析便宜得多。
pub fn bytes_contains(bytes : Bytes, needle : String) -> Bool {
  let n = needle.length()
  if n == 0 || bytes.length() < n {
    return false
  }
  for i in 0..<(bytes.length() - n + 1) {
    let mut ok = true
    for j in 0..<n {
      if bytes[i + j] != needle[j].to_byte() {
        ok = false
        break
      }
    }
    if ok {
      return true
    }
  }
  false
}

///|
/// 键值对数组 → JSON 对象（保序；重复键后者覆盖前者，与 Map 语义一致）
pub fn jobj(fields : Array[(String, @json.Json)]) -> @json.Json {
  let m : Map[String, @json.Json] = Map([])
  for pair in fields {
    m[pair.0] = pair.1
  }
  @json.Json::object(m)
}

///|
/// 从 origin 的扩展载荷里读出指定 payload_type 的 JSON 对象。
/// 缺失 / 非对象 / 解析失败 → 空 Map（不抛错，扩展是可选信息）。
pub fn read_ext_object(
  o : @v3.OriginRecord,
  payload_type : String,
) -> Map[String, @json.Json] {
  let mut found : Map[String, @json.Json] = Map([])
  for e in o.extensions {
    if e.payload_type == payload_type {
      let r : Result[Unit, Error] = try {
        match @json.parse(@utf8.decode(e.data.clamped_view())) {
          @json.Json::Object(m) => found = m
          _ => ()
        }
        Ok(())
      } catch {
        _ => Ok(())
      }
      let _ = r
    }
  }
  found
}

///|
/// 从 JSON 对象取字符串（缺失或非字符串 → None）
pub fn jstr(m : Map[String, @json.Json], key : String) -> String? {
  match m.get(key) {
    Some(@json.Json::String(s)) => Some(s)
    _ => None
  }
}

///|
/// 从 JSON 对象取整数（仅接受 JSON 数字；字符串不解析，与既有实现一致）
pub fn jint(m : Map[String, @json.Json], key : String) -> Int? {
  match m.get(key) {
    Some(@json.Json::Number(n, ..)) => Some(n.to_int())
    _ => None
  }
}

///|
/// 从 JSON 对象取 Int64（仅接受 JSON 数字；字符串不解析，与既有实现一致）
pub fn jint64(m : Map[String, @json.Json], key : String) -> Int64? {
  match m.get(key) {
    Some(@json.Json::Number(n, ..)) => Some(n.to_int64())
    _ => None
  }
}

///|
/// 十进制字符串 → Int64（容忍首尾空白与正负号；空串/含非数字 → None）。
/// 收拢前在 6 个适配器包里各有一份，逻辑一致。
pub fn parse_int64_str(s : String) -> Int64? {
  let t = s.trim().to_owned()
  let len = t.length()
  if len == 0 {
    return None
  }
  let mut neg = false
  let mut i = 0
  match t.get_char(0) {
    Some('-') => {
      neg = true
      i = 1
    }
    Some('+') => i = 1
    _ => ()
  }
  if i >= len {
    return None
  }
  let mut v : Int64 = 0L
  while i < len {
    match t.get_char(i) {
      Some(c) if c >= '0' && c <= '9' => v = v * 10L + (c.to_int() - 48).to_int64()
      _ => return None
    }
    i += 1
  }
  Some(if neg { -v } else { v })
}

///|
/// 0xRRGGBB → "#RRGGBB"（恒 6 位大写 hex，含 `#`）。
/// 收拢前在 baha / artplayer 两个包里各写一份，内容一致。
/// 注意：iqiyi 的 `format_color_hex` 语义不同（无 `#` 前缀），故未合并。
pub fn format_hex_color(color : UInt32) -> String {
  let digits : Array[Char] = [
    '0', '1', '2', '3', '4', '5', '6', '7', '8', '9', 'A', 'B', 'C', 'D', 'E', 'F',
  ]
  let mut out = "#"
  for shift in [20, 16, 12, 8, 4, 0] {
    out = out + digits[((color >> shift) & 0xF).reinterpret_as_int()].to_string()
  }
  out
}

///| JSON 标量（Number/String）→ 原文字符串；Number 优先取 `repr`（需 `preserve_number_repr=true`）。
pub fn json_scalar_text(jv : @json.Json?) -> String? {
  match jv {
    Some(@json.Json::Number(n, repr~)) =>
      match repr {
        Some(r) => Some(r.to_string())
        None => Some(n.to_string())
      }
    Some(@json.Json::String(s)) => Some(s)
    _ => None
  }
}

///| JSON 标量（Number/String）→ Int64；Number 优先按 `repr` 精确解析（支持 64 位整数不失精度），
///| 其余在安全整数范围内检查是否整值。
pub fn json_to_int64(jv : @json.Json?) -> Int64? {
  match jv {
    Some(@json.Json::Number(n, repr~)) =>
      match repr {
        Some(r) =>
          match parse_int64_str(r.to_string()) {
            Some(v) => Some(v)
            None =>
              if n >= -9007199254740991.0 &&
                n <= 9007199254740991.0 &&
                n == n.to_int64().to_double() {
                Some(n.to_int64())
              } else {
                None
              }
          }
        None =>
          if n >= -9007199254740991.0 &&
            n <= 9007199254740991.0 &&
            n == n.to_int64().to_double() {
            Some(n.to_int64())
          } else {
            None
          }
      }
    Some(@json.Json::String(s)) => parse_int64_str(s)
    _ => None
  }
}
