// 搜狐视频弹幕 JSON 的 envelope 识别与条目提取。
//
// 官方 Web 形态（dmh5/dmListAll）：
//   {msg, ver:"201707", status:1, info:{vid,pct,tt,dfopt,comments,dfd,pg,dg,th,
//    count,time_interval,begin,end}}
// 空分片没有 `comments` 键，但 `info.dfopt` 仍在。
//
// 宿主也可能把 `info` 剥出来直接传（info-only）：
//   {vid,pct,tt,dfopt,comments,...}
//
// detect 强签名：
// - response：根级 `info` 对象里有 `dfopt`（c/s/m/p/l 任一）或可识别的 items；
// - info-only：根级自身满足同一判据。
// 条目判据：`c` 字符串 + `v` 数字 + `i`（字符串/数字）+ 至少一个伴随键
// （uid/t/created/dd）。这与其它平台的 JSON 不冲突（没有同形组合）。

///|
/// 两种输入形态
#derive(Eq, Debug)
pub(all) enum SohuEnvelope {
  /// 完整响应：{msg,ver,status,info:{...}}
  Response(@jsonlib.Json)
  /// info-only：根级就是 info 对象
  InfoOnly(@jsonlib.Json)
}

///|
/// 解析字节为 JSON（失败 → None，供 detect 使用）
fn parse_json_opt(bytes : Bytes) -> @jsonlib.Json? {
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
/// `dfopt` 对象是否带任一首方默认键。
fn has_dfopt(m : Map[String, @jsonlib.Json]) -> Bool {
  match m.get("dfopt") {
    Some(@jsonlib.Json::Object(d)) =>
      d.contains("c") ||
      d.contains("s") ||
      d.contains("m") ||
      d.contains("p") ||
      d.contains("l")
    _ => false
  }
}

///|
/// 条目判据：c 字符串 + v 数字 + i（字符串/数字）+ 至少一个伴随键。
pub fn is_sohu_item(o : Map[String, @jsonlib.Json]) -> Bool {
  let has_content = match o.get("c") {
    Some(@jsonlib.Json::String(_)) => true
    _ => false
  }
  if !has_content {
    return false
  }
  let has_time = match o.get("v") {
    Some(@jsonlib.Json::Number(_, ..)) => true
    _ => false
  }
  if !has_time {
    return false
  }
  let has_id = match o.get("i") {
    Some(@jsonlib.Json::String(_)) | Some(@jsonlib.Json::Number(_, ..)) => true
    _ => false
  }
  if !has_id {
    return false
  }
  match o.get("uid") {
    Some(@jsonlib.Json::String(_)) => true
    _ =>
      match o.get("t") {
        Some(@jsonlib.Json::String(_)) | Some(@jsonlib.Json::Object(_)) => true
        _ =>
          match o.get("created") {
            Some(@jsonlib.Json::String(_)) => true
            _ =>
              match o.get("dd") {
                Some(@jsonlib.Json::Number(_, ..)) => true
                _ => false
              }
          }
      }
  }
}

///|
/// 数组里是否存在搜狐 item（扫描而非只看 arr[0]）
fn has_sohu_items(value : @jsonlib.Json?) -> Bool {
  match value {
    Some(@jsonlib.Json::Array(arr)) => {
      for item in arr {
        match item {
          @jsonlib.Json::Object(o) =>
            if is_sohu_item(o) {
              return true
            }
          _ => ()
        }
      }
      false
    }
    _ => false
  }
}

///|
/// info 对象判据：有 dfopt，或 comments/recommend_comments 里能认出条目。
fn is_sohu_info(m : Map[String, @jsonlib.Json]) -> Bool {
  has_dfopt(m) ||
  has_sohu_items(m.get("comments")) ||
  has_sohu_items(m.get("recommend_comments"))
}

///|
fn detect_envelope_inner(root : @jsonlib.Json) -> SohuEnvelope? {
  match root {
    @jsonlib.Json::Object(m) =>
      match m.get("info") {
        Some(@jsonlib.Json::Object(info)) =>
          if is_sohu_info(info) {
            Some(SohuEnvelope::Response(root))
          } else {
            None
          }
        _ => if is_sohu_info(m) { Some(SohuEnvelope::InfoOnly(root)) } else { None }
      }
    _ => None
  }
}

///|
/// 对外识别入口
pub fn detect_envelope(bytes : Bytes) -> SohuEnvelope? {
  match parse_json_opt(bytes) {
    Some(j) => detect_envelope_inner(j)
    None => None
  }
}

///|
/// 取 info 对象（两种形态都返回 info）。
pub fn info_object(env : SohuEnvelope) -> Map[String, @jsonlib.Json] {
  match env {
    SohuEnvelope::Response(@jsonlib.Json::Object(m)) =>
      match m.get("info") {
        Some(@jsonlib.Json::Object(info)) => info
        _ => Map([])
      }
    SohuEnvelope::InfoOnly(@jsonlib.Json::Object(m)) => m
    _ => Map([])
  }
}

///|
/// 摊平为条目数组。`comments` 缺失视为空分片（合法）；非数组 → None。
pub fn items_of(env : SohuEnvelope) -> Array[@jsonlib.Json]? {
  let info = info_object(env)
  match info.get("comments") {
    Some(@jsonlib.Json::Array(a)) => Some(a)
    None => Some([])
    Some(_) => None
  }
}

///|
/// envelope 形态名（doc 扩展用）
pub fn envelope_kind(env : SohuEnvelope) -> String {
  match env {
    SohuEnvelope::Response(_) => "response"
    SohuEnvelope::InfoOnly(_) => "info"
  }
}

///|
/// 取根级对象（InfoOnly 时为空 Map）。
fn root_object(env : SohuEnvelope) -> Map[String, @jsonlib.Json] {
  match env {
    SohuEnvelope::Response(@jsonlib.Json::Object(m)) => m
    _ => Map([])
  }
}

///|
/// envelope 级元数据。除了条目数组，其它字段全部原样保存，并保存原始键序，
/// 以便导出时逐字节重建：
/// - `envelope`："response" | "info"
/// - `root_extra`：根级除 `info` 外的字段
/// - `info_extra`：info 除 `comments` 外的字段（含 dfopt / recommend_comments）
/// - `root_order` / `info_order`：原始键序
pub fn doc_of(env : SohuEnvelope) -> Map[String, @jsonlib.Json] {
  let out : Map[String, @jsonlib.Json] = Map([])
  out["envelope"] = @jsonlib.Json::string(envelope_kind(env))
  let root = root_object(env)
  let info = info_object(env)
  if root.length() > 0 {
    let root_pairs : Array[(String, @jsonlib.Json)] = []
    let root_order : Array[@jsonlib.Json] = []
    for key in root.keys() {
      root_order.push(@jsonlib.Json::string(key))
      if key == "info" {
        continue
      }
      match root.get(key) {
        Some(v) => root_pairs.push((key, v))
        None => ()
      }
    }
    out["root_extra"] = @json_ext.jobj(root_pairs)
    out["root_order"] = @jsonlib.Json::array(root_order)
  }
  let info_pairs : Array[(String, @jsonlib.Json)] = []
  let info_order : Array[@jsonlib.Json] = []
  for key in info.keys() {
    info_order.push(@jsonlib.Json::string(key))
    if key == "comments" {
      continue
    }
    match info.get(key) {
      Some(v) => info_pairs.push((key, v))
      None => ()
    }
  }
  out["info_extra"] = @json_ext.jobj(info_pairs)
  out["info_order"] = @jsonlib.Json::array(info_order)
  out
}

///|
/// doc 里的 envelope 形态；缺失/非法 → "response"
pub fn doc_envelope(doc : Map[String, @jsonlib.Json]) -> String {
  match doc.get("envelope") {
    Some(@jsonlib.Json::String(s)) =>
      if s == "info" {
        "info"
      } else {
        "response"
      }
    _ => "response"
  }
}

///|
/// 读字符串数组（键序）
fn string_array(doc : Map[String, @jsonlib.Json], key : String) -> Array[String] {
  let out : Array[String] = []
  match doc.get(key) {
    Some(@jsonlib.Json::Array(arr)) =>
      for item in arr {
        match item {
          @jsonlib.Json::String(s) => out.push(s)
          _ => ()
        }
      }
    _ => ()
  }
  out
}

///|
pub fn doc_root_order(doc : Map[String, @jsonlib.Json]) -> Array[String] {
  string_array(doc, "root_order")
}

///|
pub fn doc_info_order(doc : Map[String, @jsonlib.Json]) -> Array[String] {
  string_array(doc, "info_order")
}

///|
/// 读对象字段（缺失 → 空 Map）
pub fn doc_object(doc : Map[String, @jsonlib.Json], key : String) -> Map[String, @jsonlib.Json] {
  match doc.get(key) {
    Some(@jsonlib.Json::Object(m)) => m
    _ => Map([])
  }
}
