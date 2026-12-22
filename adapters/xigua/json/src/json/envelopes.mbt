// xigua JSON 信封判别与条目提取。
// 两种一手形态：
// 1. danmaku/list/v1：{start_time,end_time,count,data[],base_resp,default_input}
// 2. page_list/v1?format=json：{base_resp,data[],has_more,next_offset_time}
// 空窗口 data 可为 [] 或 null；base_resp.status_code != 0 时可能 data 为空。

///|
pub enum XiguaEnvelope {
  List
  Page
  Bare
}

///|
fn utf8(s : String) -> Bytes {
  @utf8.encode(s)
}

///|
/// 解析为 Json（保留数字原 repr），失败返回 None。
pub fn parse_json(bytes : Bytes) -> @jsonlib.Json? {
  let r : Result[@jsonlib.Json, Error] = try {
    Ok(@jsonlib.parse(@utf8.decode(bytes.clamped_view()), preserve_number_repr=true))
  } catch {
    _ => Err(Failure("bad json"))
  }
  match r {
    Ok(j) => Some(j)
    Err(_) => None
  }
}

///|
pub fn parse_text(text : String) -> @jsonlib.Json? {
  parse_json(utf8(text))
}

///|
/// 顶层对象形态判别。自身导出产物根含 dan_any 也接受（兼容导出→重导入）。
pub fn detect_envelope(bytes : Bytes) -> XiguaEnvelope? {
  match parse_json(bytes) {
    Some(@jsonlib.Json::Object(m)) =>
      if m.contains("base_resp") && m.contains("data") {
        if m.contains("has_more") || m.contains("next_offset_time") {
          Some(XiguaEnvelope::Page)
        } else if m.contains("start_time") && m.contains("end_time") {
          Some(XiguaEnvelope::List)
        } else {
          // 只靠 base_resp+data 也接受（空窗口/简化导出）
          Some(XiguaEnvelope::List)
        }
      } else if m.contains("data") && m.contains(@sem.XIGUA_DAN_ANY_FIELD) {
        // 自身跨格式导出：无 xigua doc 时根不写 base_resp，只有 data + dan_any 客户端标记
        Some(XiguaEnvelope::List)
      } else {
        None
      }
    _ => None
  }
}

///|
/// 裸数组内是否存在西瓜 item（显式 import 用，detect 保持保守）
fn has_xigua_item(arr : Array[@jsonlib.Json]) -> Bool {
  for item in arr {
    match item {
      @jsonlib.Json::Object(o) =>
        if o.contains("text") || o.contains("offset_time") {
          return true
        }
      _ => ()
    }
  }
  false
}

///|
/// 显式 import 入口：在 detect_envelope 之外额外接受同构条目的裸数组
pub fn detect_import_envelope(bytes : Bytes) -> XiguaEnvelope? {
  match detect_envelope(bytes) {
    Some(e) => Some(e)
    None =>
      match parse_json(bytes) {
        Some(@jsonlib.Json::Array(arr)) =>
          if arr.length() > 0 && has_xigua_item(arr) {
            Some(XiguaEnvelope::Bare)
          } else {
            None
          }
        _ => None
      }
  }
}

///|
/// 取 data 数组；data=null 视为空数组。
pub fn items_of(env : XiguaEnvelope, bytes : Bytes) -> Array[@jsonlib.Json]? {
  match env {
    XiguaEnvelope::Bare =>
      match parse_json(bytes) {
        Some(@jsonlib.Json::Array(a)) => Some(a)
        _ => None
      }
    _ =>
      match parse_json(bytes) {
        Some(@jsonlib.Json::Object(m)) =>
          match m.get("data") {
            Some(@jsonlib.Json::Array(a)) => Some(a)
            Some(@jsonlib.Json::Null) => Some([])
            _ => None
          }
        _ => None
      }
  }
}

///|
/// 文档级原键序（导出重建用；Map::keys 跨目标无序，必须显式记录）。
pub fn doc_key_order(bytes : Bytes) -> Array[String] {
  match parse_json(bytes) {
    Some(@jsonlib.Json::Object(m)) => {
      let known = [
        "start_time", "end_time", "count", "data", "base_resp", "default_input",
        "has_more", "next_offset_time", "dan_any",
      ]
      let out : Array[String] = []
      for key in known {
        if m.contains(key) {
          out.push(key)
        }
      }
      let rest : Array[String] = []
      for key in m.keys() {
        let mut found = false
        for k in known {
          if k == key {
            found = true
          }
        }
        if !found {
          rest.push(key)
        }
      }
      rest.sort()
      for key in rest {
        out.push(key)
      }
      out
    }
    _ => []
  }
}

///|
/// 文档级根字段（排除 data 与 dan_any）。
pub fn doc_fields(bytes : Bytes) -> Map[String, @jsonlib.Json] {
  match parse_json(bytes) {
    Some(@jsonlib.Json::Object(m)) => {
      let out : Map[String, @jsonlib.Json] = Map([])
      for key in m.keys() {
        if key != "data" && key != "dan_any" {
          match m.get(key) {
            Some(v) => out[key] = v
            None => ()
          }
        }
      }
      out
    }
    _ => Map([])
  }
}
