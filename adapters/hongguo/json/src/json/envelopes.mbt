// 红果短剧 JSON 的 envelope 识别与条目提取。
//
// Web（/api/pc/danmaku）：
//   {isSuccess:true, data:{items:[{offset_time,offset_time_ms,id,content}],
//    has_more,next_cursor,next_query_time_ms,next_offset}}
// App（comment/list）：
//   {code:0, data:{data_list:[{comment:{comment_id,common:{content:{text}},
//    expand:{offset_time,danmaku_position_type},stat:{digg_count},...}}],
//    extra:{...},common_list_info:{cursor,has_more}}}
//
// detect 强签名：
// - Web：根级 isSuccess=true + data.items 数组，元素满足 Web item 签名；
//   空 items 时要求 data 带官方游标键（has_more/next_cursor/next_query_time_ms）。
// - App：根级 code=0 + data.data_list 数组，元素含 comment 对象；
//   空 data_list 时要求 data 带 extra/common_list_info。
// 裸数组 / 其它平台 JSON 一律拒绝（避免误判 dplayer 等）。

///|
/// 两种输入形态
#derive(Eq, Debug)
pub(all) enum HongguoEnvelope {
  /// Web：{isSuccess:true, data:{items,...}}
  Web(@jsonlib.Json)
  /// App：{code:0, data:{data_list,...}}
  App(@jsonlib.Json)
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
    Ok(@jsonlib.parse(text, preserve_number_repr=true))
  } catch {
    _ => Err(Failure("json parse failed"))
  }
  match parsed {
    Ok(j) => Some(j)
    Err(_) => None
  }
}

///|
/// JSON 值 → 文本（字符串原样；数字优先用原始 repr，避免 Double 丢精度）
pub fn value_text(v : @jsonlib.Json) -> String {
  match v {
    @jsonlib.Json::String(s) => s
    @jsonlib.Json::Number(_, repr=Some(r)) => r
    @jsonlib.Json::Number(n, ..) => n.to_string()
    _ => ""
  }
}

///|
/// JSON 数字 → Int64（仅接受整数值）
fn json_int64_of(v : @jsonlib.Json) -> Int64? {
  match v {
    @jsonlib.Json::Number(n, ..) => {
      let i = n.to_int64()
      if i.to_double() == n {
        Some(i)
      } else {
        None
      }
    }
    _ => None
  }
}

///|
/// 取对象字段（缺失 → 空 Map）
pub fn object_of(v : @jsonlib.Json?) -> Map[String, @jsonlib.Json] {
  match v {
    Some(@jsonlib.Json::Object(m)) => m
    _ => Map([])
  }
}

///|
/// Web item 判据：content 串 + id（串/数）+ 时间字段（offset_time_ms 或 offset_time）
pub fn is_web_item(o : Map[String, @jsonlib.Json]) -> Bool {
  let has_content = match o.get("content") {
    Some(@jsonlib.Json::String(_)) => true
    _ => false
  }
  if !has_content {
    return false
  }
  let has_id = match o.get("id") {
    Some(@jsonlib.Json::String(_)) | Some(@jsonlib.Json::Number(_, ..)) => true
    _ => false
  }
  if !has_id {
    return false
  }
  match o.get("offset_time_ms") {
    Some(@jsonlib.Json::String(_)) | Some(@jsonlib.Json::Number(_, ..)) => true
    _ =>
      match o.get("offset_time") {
        Some(@jsonlib.Json::String(_)) | Some(@jsonlib.Json::Number(_, ..)) => true
        _ => false
      }
  }
}

///|
/// App comment 判据：text（common.content.text 或顶层 text）为串。
/// 只用于容器内扫描；必须位于 data.data_list[].comment 才被接受。
pub fn is_app_comment(o : Map[String, @jsonlib.Json]) -> Bool {
  let has_text = match o.get("common") {
    Some(@jsonlib.Json::Object(common)) =>
      match common.get("content") {
        Some(@jsonlib.Json::Object(content)) =>
          match content.get("text") {
            Some(@jsonlib.Json::String(_)) => true
            _ => false
          }
        _ => false
      }
    _ =>
      match o.get("text") {
        Some(@jsonlib.Json::String(_)) => true
        _ => false
      }
  }
  has_text
}

///|
/// 扫描数组找 Web item
fn has_web_items(value : @jsonlib.Json?) -> Bool {
  match value {
    Some(@jsonlib.Json::Array(arr)) => {
      for item in arr {
        match item {
          @jsonlib.Json::Object(o) =>
            if is_web_item(o) {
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
/// 扫描 data_list 找合法 App comment 元素
fn has_app_items(value : @jsonlib.Json?) -> Bool {
  match value {
    Some(@jsonlib.Json::Array(arr)) => {
      for item in arr {
        match item {
          @jsonlib.Json::Object(o) =>
            match o.get("comment") {
              Some(@jsonlib.Json::Object(comment)) =>
                if is_app_comment(comment) {
                  return true
                }
              _ => ()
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
/// 空 Web 窗口：data 带官方游标键
fn is_web_data_empty(m : Map[String, @jsonlib.Json]) -> Bool {
  if m.contains("has_more") || m.contains("next_cursor") ||
    m.contains("next_query_time_ms") {
    true
  } else {
    false
  }
}

///|
/// 空 App 窗口：data 带 extra/common_list_info
fn is_app_data_empty(m : Map[String, @jsonlib.Json]) -> Bool {
  if m.contains("extra") || m.contains("common_list_info") {
    true
  } else {
    false
  }
}

///|
fn detect_envelope_inner(root : @jsonlib.Json) -> HongguoEnvelope? {
  match root {
    @jsonlib.Json::Object(m) => {
      let is_success = match m.get("isSuccess") {
        Some(@jsonlib.Json::True) => true
        _ => false
      }
      let data = object_of(m.get("data"))
      if is_success {
        match m.get("data") {
          Some(@jsonlib.Json::Object(d)) =>
            if has_web_items(d.get("items")) || is_web_data_empty(d) {
              return Some(HongguoEnvelope::Web(root))
            }
          _ => ()
        }
      }
      let code_zero = match m.get("code") {
        Some(@jsonlib.Json::Number(n, ..)) => n == 0.0
        _ => false
      }
      if code_zero {
        match m.get("data") {
          Some(@jsonlib.Json::Object(d)) =>
            if d.contains("data_list") {
              if has_app_items(d.get("data_list")) || is_app_data_empty(d) {
                return Some(HongguoEnvelope::App(root))
              }
            }
          _ => ()
        }
      }
      let _ = data
      None
    }
    _ => None
  }
}

///|
/// 对外识别入口
pub fn detect_envelope(bytes : Bytes) -> HongguoEnvelope? {
  match parse_json_opt(bytes) {
    Some(j) => detect_envelope_inner(j)
    None => None
  }
}

///|
/// 取 data 对象
pub fn data_object(env : HongguoEnvelope) -> Map[String, @jsonlib.Json] {
  match env {
    HongguoEnvelope::Web(@jsonlib.Json::Object(m)) => object_of(m.get("data"))
    HongguoEnvelope::App(@jsonlib.Json::Object(m)) => object_of(m.get("data"))
    _ => Map([])
  }
}

///|
/// 摊平为条目数组。Web 取 data.items；App 取每个 data_list[i].comment。
/// 非对象/缺 comment 的元素保留为 Json::Null，让 adapter 记 FieldLoss + skipped。
pub fn items_of(env : HongguoEnvelope) -> Array[@jsonlib.Json]? {
  let data = data_object(env)
  match env {
    HongguoEnvelope::Web(_) =>
      match data.get("items") {
        Some(@jsonlib.Json::Array(a)) => Some(a)
        None => Some([])
        Some(_) => None
      }
    HongguoEnvelope::App(_) =>
      match data.get("data_list") {
        Some(@jsonlib.Json::Array(arr)) => {
          let out : Array[@jsonlib.Json] = []
          for element in arr {
            match element {
              @jsonlib.Json::Object(o) =>
                match o.get("comment") {
                  Some(c) => out.push(c)
                  None => out.push(@jsonlib.Json::null())
                }
              _ => out.push(@jsonlib.Json::null())
            }
          }
          Some(out)
        }
        None => Some([])
        Some(_) => None
      }
  }
}

///|
/// envelope 形态名（doc 扩展用）
pub fn envelope_kind(env : HongguoEnvelope) -> String {
  match env {
    HongguoEnvelope::Web(_) => "web"
    HongguoEnvelope::App(_) => "app"
  }
}

///|
/// 根级对象
fn root_object(env : HongguoEnvelope) -> Map[String, @jsonlib.Json] {
  match env {
    HongguoEnvelope::Web(@jsonlib.Json::Object(m)) => m
    HongguoEnvelope::App(@jsonlib.Json::Object(m)) => m
    _ => Map([])
  }
}

///|
/// envelope 级元数据：根键序、data 键序、根除 data 外字段、data 除条目数组外字段，
/// 以及 App data_list 元素除 comment 外的字段（逐 index），供导出按原键序重建。
pub fn doc_of(env : HongguoEnvelope) -> Map[String, @jsonlib.Json] {
  let out : Map[String, @jsonlib.Json] = Map([])
  out["envelope"] = @jsonlib.Json::string(envelope_kind(env))
  let root = root_object(env)
  let data = data_object(env)
  let item_key = match env {
    HongguoEnvelope::Web(_) => "items"
    HongguoEnvelope::App(_) => "data_list"
  }
  if root.length() > 0 {
    let root_pairs : Array[(String, @jsonlib.Json)] = []
    let root_order : Array[@jsonlib.Json] = []
    for key in root.keys() {
      root_order.push(@jsonlib.Json::string(key))
      if key == "data" {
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
  let data_pairs : Array[(String, @jsonlib.Json)] = []
  let data_order : Array[@jsonlib.Json] = []
  for key in data.keys() {
    data_order.push(@jsonlib.Json::string(key))
    if key == item_key {
      continue
    }
    match data.get(key) {
      Some(v) => data_pairs.push((key, v))
      None => ()
    }
  }
  out["data_extra"] = @json_ext.jobj(data_pairs)
  out["data_order"] = @jsonlib.Json::array(data_order)
  // App：data_list 每个元素除 comment 外的键（保留原样，导出时按 index 合回）
  match env {
    HongguoEnvelope::App(_) =>
      match data.get("data_list") {
        Some(@jsonlib.Json::Array(arr)) => {
          let extras : Array[@jsonlib.Json] = []
          for element in arr {
            match element {
              @jsonlib.Json::Object(o) => {
                let pairs : Array[(String, @jsonlib.Json)] = []
                let order : Array[@jsonlib.Json] = []
                for key in o.keys() {
                  order.push(@jsonlib.Json::string(key))
                  if key == "comment" {
                    continue
                  }
                  match o.get(key) {
                    Some(v) => pairs.push((key, v))
                    None => ()
                  }
                }
                extras.push(
                  @json_ext.jobj([
                    ("extra", @json_ext.jobj(pairs)),
                    ("order", @jsonlib.Json::array(order)),
                  ]),
                )
              }
              other => extras.push(other)
            }
          }
          out["data_list_extras"] = @jsonlib.Json::array(extras)
        }
        _ => ()
      }
    _ => ()
  }
  out
}

///|
/// doc 里的 envelope 形态；缺失/非法 → "web"
pub fn doc_envelope(doc : Map[String, @jsonlib.Json]) -> String {
  match doc.get("envelope") {
    Some(@jsonlib.Json::String(s)) =>
      if s == "app" {
        "app"
      } else {
        "web"
      }
    _ => "web"
  }
}

///|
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
pub fn doc_data_order(doc : Map[String, @jsonlib.Json]) -> Array[String] {
  string_array(doc, "data_order")
}

///|
/// 读对象字段（缺失 → 空 Map）
pub fn doc_object(doc : Map[String, @jsonlib.Json], key : String) -> Map[String, @jsonlib.Json] {
  match doc.get(key) {
    Some(@jsonlib.Json::Object(m)) => m
    _ => Map([])
  }
}

///|
/// 读 App data_list 元素 extras（缺失 → 空数组）
pub fn doc_data_list_extras(doc : Map[String, @jsonlib.Json]) -> Array[@jsonlib.Json] {
  match doc.get("data_list_extras") {
    Some(@jsonlib.Json::Array(a)) => a
    _ => []
  }
}
