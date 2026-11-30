// 人人视频弹幕 JSON 的 envelope 识别与条目提取。
//
// 官方两种形态：
// 1) 静态 CDN：`https://static-dm.yichengwlkj.com/v1/produce/danmu/EPISODE/<id>`
//    返回根级裸数组，条目 `{d,p,a,e}`（207 条真实样本）。
// 2) 动态列表：`GET /m-station/danmu/list?...`
//    返回 `{requestId, code, msg, recordsTotal, data:{danmuList, guide}}`。
//    宿主也可能把 `data` 剥出来传成 `{danmuList:[...]}` 或裸数组。
//
// detect 强签名只认条目级 `d` + `p` 两个字符串：它们是当前官方解析器实际读取的
// 两个业务键；`a`/`e` 在跨格式导出时可以合法地写成空串，因此不把可选字段纳入签名。
// 已核对不与 dplayer/artplayer/ddplay/baha/mgtv/youku/migu/maiduidui 等冲突
// （那些格式不含同名的字符串 d+p 组合）。

///|
/// 三种输入形态
#derive(Eq, Debug)
pub(all) enum RenrenEnvelope {
  /// 静态 CDN：根级裸数组
  Static(@jsonlib.Json)
  /// 动态列表：根级 data.danmuList
  Dynamic(@jsonlib.Json)
  /// 必要等价包装：根级 danmuList 或 data 数组
  Wrapped(@jsonlib.Json)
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
/// 判据：对象是 renren item —— `d` 是字符串，且至少出现 `p`/`a`/`e` 之一。
///
/// 官方正常条目四键齐备；放宽到“d + 任一官方案件键”是为了让缺 p 或 p 形态
/// 畸形的条目仍能进入导入器做逐条 FieldLoss（而不是整份文件 UnsupportedFormat）。
/// 只有 `d` 一个键的对象仍拒绝，避免与其它平台的普通文本对象混淆。
fn is_renren_item(o : Map[String, @jsonlib.Json]) -> Bool {
  match o.get("d") {
    Some(@jsonlib.Json::String(_)) => o.contains("p") || o.contains("a") || o.contains("e")
    _ => false
  }
}

///|
/// 数组里是否存在 renren item（扫描而非只看 arr[0]）
fn has_renren_item(arr : Array[@jsonlib.Json]) -> Bool {
  for item in arr {
    match item {
      @jsonlib.Json::Object(o) =>
        if is_renren_item(o) {
          return true
        }
      _ => ()
    }
  }
  false
}

///|
/// 识别 envelope；非 renren 形态 → None。
fn detect_envelope_inner(root : @jsonlib.Json) -> RenrenEnvelope? {
  match root {
    @jsonlib.Json::Array(arr) =>
      if has_renren_item(arr) {
        Some(RenrenEnvelope::Static(root))
      } else {
        None
      }
    @jsonlib.Json::Object(m) =>
      match m.get("danmuList") {
        Some(@jsonlib.Json::Array(arr)) =>
          if has_renren_item(arr) {
            Some(RenrenEnvelope::Wrapped(root))
          } else if arr.length() == 0 && (m.contains("code") || m.contains("msg")) {
            // 空列表只有在带官方伴随键时才接受，避免把任意平台的空 danmuList 判成 renren。
            Some(RenrenEnvelope::Wrapped(root))
          } else {
            None
          }
        _ =>
          match m.get("data") {
            Some(@jsonlib.Json::Object(d)) =>
              match d.get("danmuList") {
                Some(@jsonlib.Json::Array(arr)) =>
                  if has_renren_item(arr) {
                    Some(RenrenEnvelope::Dynamic(root))
                  } else if arr.length() == 0 &&
                    (m.contains("code") || m.contains("requestId")) {
                    // 官方空响应有 requestId/code/msg/recordsTotal；只凭空数组不认。
                    Some(RenrenEnvelope::Dynamic(root))
                  } else {
                    None
                  }
                _ => None
              }
            Some(@jsonlib.Json::Array(arr)) =>
              if has_renren_item(arr) {
                Some(RenrenEnvelope::Wrapped(root))
              } else {
                None
              }
            _ => None
          }
      }
    _ => None
  }
}

///|
/// 对外识别入口
pub fn detect_envelope(bytes : Bytes) -> RenrenEnvelope? {
  match parse_json_opt(bytes) {
    Some(j) => detect_envelope_inner(j)
    None => None
  }
}

///|
/// 摊平为条目数组。
pub fn items_of(env : RenrenEnvelope) -> Array[@jsonlib.Json]? {
  match env {
    RenrenEnvelope::Static(j) =>
      match j {
        @jsonlib.Json::Array(a) => Some(a)
        _ => None
      }
    RenrenEnvelope::Wrapped(j) =>
      match j {
        @jsonlib.Json::Object(m) =>
          match m.get("danmuList") {
            Some(@jsonlib.Json::Array(a)) => Some(a)
            _ =>
              match m.get("data") {
                Some(@jsonlib.Json::Array(a)) => Some(a)
                _ => None
              }
          }
        _ => None
      }
    RenrenEnvelope::Dynamic(j) =>
      match j {
        @jsonlib.Json::Object(m) =>
          match m.get("data") {
            Some(@jsonlib.Json::Object(d)) =>
              match d.get("danmuList") {
                Some(@jsonlib.Json::Array(a)) => Some(a)
                _ => None
              }
            _ => None
          }
        _ => None
      }
  }
}

///|
/// envelope 形态名（doc 扩展用）。
///
/// `Wrapped` 还需区分根级 `danmuList` 与 `data` 数组，否则导出会把 `data` 数组
/// 改写成根级 `danmuList`（原生形态被改写）。
pub fn envelope_kind(env : RenrenEnvelope) -> String {
  match env {
    RenrenEnvelope::Static(_) => "static"
    RenrenEnvelope::Dynamic(_) => "dynamic"
    RenrenEnvelope::Wrapped(j) =>
      match j {
        @jsonlib.Json::Object(m) =>
          if m.contains("danmuList") {
            "wrapped_list"
          } else {
            "wrapped_data"
          }
        _ => "wrapped_data"
      }
  }
}

///|
/// envelope 级元数据。
///
/// 动态响应的根级字段与 data 内的 guide 不属于任何一条弹幕，但不能丢：
/// - 除 `data` 外的根级键原样进 doc；
/// - data 内除 `danmuList` 外的键收进 `data_extra`；
/// - `envelope` 记录原形态，导出时决定是否重建动态包装。
///
/// 静态裸数组没有文件级元数据，返回空 Map。
pub fn doc_of(env : RenrenEnvelope) -> Map[String, @jsonlib.Json] {
  let out : Map[String, @jsonlib.Json] = Map([])
  let root = match env {
    RenrenEnvelope::Dynamic(j) => Some(j)
    RenrenEnvelope::Wrapped(j) => Some(j)
    RenrenEnvelope::Static(_) => None
  }
  match root {
    Some(@jsonlib.Json::Object(m)) => {
      out["envelope"] = @jsonlib.Json::string(envelope_kind(env))
      for key in m.keys() {
        if key == "data" || key == "danmuList" {
          continue
        }
        match m.get(key) {
          Some(v) => out[key] = v
          None => ()
        }
      }
      match m.get("data") {
        Some(@jsonlib.Json::Object(d)) => {
          let extras : Array[(String, @jsonlib.Json)] = []
          for key in d.keys() {
            if key != "danmuList" {
              match d.get(key) {
                Some(v) => extras.push((key, v))
                None => ()
              }
            }
          }
          out["data_extra"] = obj_of(extras)
        }
        _ => ()
      }
    }
    _ => ()
  }
  out
}

///|
/// doc 里的 envelope 形态（导出用）；缺失/非法 → "static"
pub fn doc_envelope(doc : Map[String, @jsonlib.Json]) -> String {
  match doc.get("envelope") {
    Some(@jsonlib.Json::String(s)) =>
      if s == "dynamic" ||
        s == "wrapped_list" ||
        s == "wrapped_data" ||
        s == "wrapped" {
        s
      } else {
        "static"
      }
    _ => "static"
  }
}
