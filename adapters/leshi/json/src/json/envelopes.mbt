// 乐视视频 JSON envelope 识别与条目提取。
//
// 唯一载体 `hd-my.le.com/danmu/list`（官方 PC 播放器与 APK 共用）：
//   `{code:200, data:{list:[{uid,start,txt,color,font,type,position,addtime,
//    from,vip,version,region,appid,sappid,platid,_id}], user:[]}}`
// 线上既有纯 JSON（无 callback），也有 JSONP 包裹 `vjs_<digits>({...})`。
//
// detect 强签名：
// - 根 `code` 数字 200（或串 "200"）+ `data` 对象 + `data.list` 数组；
//   数组中首条 item 含核心 5 键（start/txt/color/font/position）。
// - 空 `list` 时必须带 `data.user` 数组键（官方匿名响应恒有），兜底空窗口。
// - 裸数组 / 其它平台 JSON 一律拒绝（避免误判 dplayer 等）；显式 import 另走
//   detect_import_envelope 接受同构条目的裸数组。

///|
/// 输入形态
#derive(Eq, Debug)
pub(all) enum LeshiEnvelope {
  Response(@jsonlib.Json)
  Bare(@jsonlib.Json)
}

///|
/// JSONP 外壳剥离：`vjs_<digits>(payload)` → payload。非 JSONP 原样返回。
fn strip_jsonp(text : String) -> String {
  let t = text.trim().to_owned()
  if !t.has_prefix("vjs_") {
    return t
  }
  let open = t.find("(")
  if open is None || !t.has_suffix(")") {
    return t
  }
  let oi = open.unwrap()
  let callback = t[:oi].to_owned()
  if callback.length() <= 4 {
    return t
  }
  for i in 4..<callback.length() {
    let ch = callback.get_char(i).unwrap_or('x')
    let code = ch.to_int()
    if code < 0x30 || code > 0x39 {
      return t
    }
  }
  t[oi + 1:t.length() - 1].to_owned()
}

///|
/// 解析字节为 JSON（先剥 JSONP 外壳；失败 → None，供 detect 使用）
pub fn parse_json_opt(bytes : Bytes) -> @jsonlib.Json? {
  let text : String = try {
    @utf8.decode(bytes.clamped_view())
  } catch {
    _ => return None
  }
  let inner = strip_jsonp(text)
  if inner == "" {
    return None
  }
  let parsed : Result[@jsonlib.Json, Error] = try {
    Ok(@jsonlib.parse(inner, preserve_number_repr=true))
  } catch {
    _ => Err(Failure("bad leshi json"))
  }
  match parsed {
    Ok(j) => Some(j)
    Err(_) => None
  }
}

///|
/// 值是否为数字或十进制数字串（position/start 线上两形态都接受）
fn number_like(v : @jsonlib.Json?) -> Bool {
  match v {
    Some(@jsonlib.Json::Number(_, ..)) => true
    Some(@jsonlib.Json::String(s)) =>
      if s == "" {
        false
      } else {
        for ch in s {
          let code = ch.to_int()
          if code < 0x30 || code > 0x39 {
            return false
          }
        }
        true
      }
    _ => false
  }
}

///|
/// start 是否为数字或合法十进制数字串（允许小数，如 "12.5"）
fn start_like(v : @jsonlib.Json?) -> Bool {
  match v {
    Some(@jsonlib.Json::Number(_, ..)) => true
    Some(@jsonlib.Json::String(s)) => @sem.parse_seconds_decimal(s) is Some(_)
    _ => false
  }
}

///|
/// item 强签名：核心 5 键齐备（扩展键允许缺失，跨格式产物可能省略）
fn is_leshi_item(v : @jsonlib.Json?) -> Bool {
  match v {
    Some(@jsonlib.Json::Object(m)) =>
      start_like(m.get("start")) &&
      jstr_opt(m, "txt") is Some(_) &&
      jstr_opt(m, "color") is Some(_) &&
      jstr_opt(m, "font") is Some(_) &&
      number_like(m.get("position"))
    _ => false
  }
}

///|
/// 裸数组内是否存在乐视 item（扫描而非只看首元素）
fn has_leshi_item(arr : Array[@jsonlib.Json]) -> Bool {
  for item in arr {
    if is_leshi_item(Some(item)) {
      return true
    }
  }
  false
}

///|
/// code 是否为 200（数字或串）
fn is_code_200(v : @jsonlib.Json?) -> Bool {
  match v {
    Some(@jsonlib.Json::Number(n, ..)) => n == 200.0
    Some(@jsonlib.Json::String(s)) => s == "200"
    _ => false
  }
}

///|
/// 对外识别入口
pub fn detect_envelope(bytes : Bytes) -> LeshiEnvelope? {
  let parsed = parse_json_opt(bytes)
  match parsed {
    Some(j) => detect_envelope_inner(j)
    None => None
  }
}

///|
/// 显式 import 入口：在 detect_envelope 之外额外接受同构条目的裸数组
pub fn detect_import_envelope(bytes : Bytes) -> LeshiEnvelope? {
  match detect_envelope(bytes) {
    Some(e) => Some(e)
    None =>
      match parse_json_opt(bytes) {
        Some(j) =>
          match j {
            @jsonlib.Json::Array(arr) =>
              if arr.length() > 0 && has_leshi_item(arr) {
                Some(LeshiEnvelope::Bare(j))
              } else {
                None
              }
            _ => None
          }
        None => None
      }
  }
}

///|
/// 从已解析 JSON 识别信封
fn detect_envelope_inner(root : @jsonlib.Json) -> LeshiEnvelope? {
  match root {
    @jsonlib.Json::Object(m) => {
      if !is_code_200(m.get("code")) {
        return None
      }
      match m.get("data") {
        Some(@jsonlib.Json::Object(data)) => {
          match data.get("list") {
            Some(@jsonlib.Json::Array(items)) => {
              if items.length() > 0 {
                if is_leshi_item(Some(items[0])) {
                  Some(LeshiEnvelope::Response(root))
                } else {
                  None
                }
              } else {
                // 空列表必须有官方容器键 user 才认（避免误判别的平台空数组）
                match data.get("user") {
                  Some(@jsonlib.Json::Array(_)) => Some(LeshiEnvelope::Response(root))
                  _ => None
                }
              }
            }
            _ => None
          }
        }
        _ => None
      }
    }
    _ => None
  }
}

///|
/// 取 data 对象
pub fn data_object(env : LeshiEnvelope) -> Map[String, @jsonlib.Json] {
  match env {
    LeshiEnvelope::Response(@jsonlib.Json::Object(m)) =>
      match m.get("data") {
        Some(@jsonlib.Json::Object(d)) => d
        _ => Map([])
      }
    _ => Map([])
  }
}

///|
/// 取条目数组
pub fn items_of(env : LeshiEnvelope) -> Array[@jsonlib.Json]? {
  match env {
    LeshiEnvelope::Bare(j) =>
      match j {
        @jsonlib.Json::Array(items) => Some(items)
        _ => None
      }
    _ =>
      match data_object(env).get("list") {
        Some(@jsonlib.Json::Array(items)) => Some(items)
        _ => None
      }
  }
}

///|
/// envelope 级元数据：根/data 键序 + 非条目字段，供导出按原键序重建。
pub fn doc_of(env : LeshiEnvelope) -> Map[String, @jsonlib.Json] {
  let out : Map[String, @jsonlib.Json] = Map([])
  let root : Map[String, @jsonlib.Json] = match env {
    LeshiEnvelope::Response(@jsonlib.Json::Object(m)) => {
      out["envelope"] = @jsonlib.Json::string("response")
      m
    }
    _ => {
      out["envelope"] = @jsonlib.Json::string("bare")
      Map([])
    }
  }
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
  let data = data_object(env)
  let data_pairs : Array[(String, @jsonlib.Json)] = []
  let data_order : Array[@jsonlib.Json] = []
  for key in data.keys() {
    data_order.push(@jsonlib.Json::string(key))
    if key == "list" {
      continue
    }
    match data.get(key) {
      Some(v) => data_pairs.push((key, v))
      None => ()
    }
  }
  out["data_extra"] = @json_ext.jobj(data_pairs)
  out["data_order"] = @jsonlib.Json::array(data_order)
  out
}
