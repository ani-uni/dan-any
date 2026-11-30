// 咪咕视频弹幕 JSON 的 envelope 识别与条目提取。
//
// 官方载体（AES 解密后）：
//   {"code":200,"body":{"result":[{msg,playtime,type,textcolor,...}, ...]},"message":null}
// 社区实现 / 宿主可能摊平成根级 result 数组或裸条目数组。
//
// 三种输入形态：
// 1) Raw：根级 `body.result`（官方响应）
// 2) Wrapped：根级 `result` 数组（宿主已剥掉 body）
// 3) Bare：根级裸数组（条目数组，供宿主摊平后传入）
//
// detect 强签名：目标数组里**首个**对象元素同时含
// `msg` + `playtime` + `type` + `textcolor` + `uid`。这套五元组合为咪咕独有
// （其它平台的 type 不是 "4"/"5"/"6"/"0" 位置串，且没有 playtime+textcolor 组合）。
// 刻意**不把 colorList/hp/praiseCount 等可选字段纳入签名**：导出产物对跨格式记录
// 会合理地不写它们（不伪造原则），识别不了自己的产物比误判更糟。
//
// 容器键 `body.result` / `result` 无条件接受（含空数组），与 hanjutv/maiduidui 同构。

///|
/// 三种输入形态
#derive(Eq, Debug)
pub(all) enum MiguEnvelope {
  /// 原始响应：根级 body.result
  Raw(@jsonlib.Json)
  /// 包一层：根级 result
  Wrapped(@jsonlib.Json)
  /// 兜底：根级裸数组（已摊平的条目）
  Bare(@jsonlib.Json)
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
/// 判据：对象是咪咕 item 形态 —— `msg` + `playtime` + `type` + `textcolor` + `uid`
fn is_migu_item(o : Map[String, @jsonlib.Json]) -> Bool {
  o.contains("msg") &&
  o.contains("playtime") &&
  o.contains("type") &&
  o.contains("textcolor") &&
  o.contains("uid")
}

///|
/// 数组里是否存在咪咕 item（扫描而非只看 arr[0]：混入非对象元素不该让整份文件失去识别）
fn has_migu_item(arr : Array[@jsonlib.Json]) -> Bool {
  for item in arr {
    match item {
      @jsonlib.Json::Object(o) =>
        if is_migu_item(o) {
          return true
        }
      _ => ()
    }
  }
  false
}

///|
/// 识别 envelope；非咪咕形态 → None。
///
/// 顺序：根数组（裸条目）→ 根级 body.result → 根级 result。
fn detect_envelope_inner(root : @jsonlib.Json) -> MiguEnvelope? {
  match root {
    @jsonlib.Json::Array(arr) =>
      if has_migu_item(arr) {
        Some(MiguEnvelope::Bare(root))
      } else {
        None
      }
    @jsonlib.Json::Object(m) =>
      match m.get("body") {
        Some(@jsonlib.Json::Object(body)) =>
          match body.get("result") {
            Some(@jsonlib.Json::Array(_)) => Some(MiguEnvelope::Raw(root))
            _ =>
              match m.get("result") {
                Some(@jsonlib.Json::Array(_)) => Some(MiguEnvelope::Wrapped(root))
                _ => None
              }
          }
        _ =>
          match m.get("result") {
            Some(@jsonlib.Json::Array(_)) => Some(MiguEnvelope::Wrapped(root))
            _ => None
          }
      }
    _ => None
  }
}

///|
/// 对外识别入口
pub fn detect_envelope(bytes : Bytes) -> MiguEnvelope? {
  match parse_json_opt(bytes) {
    Some(j) => detect_envelope_inner(j)
    None => None
  }
}

///|
/// 摊平为条目数组。
pub fn items_of(env : MiguEnvelope) -> Array[@jsonlib.Json]? {
  match env {
    MiguEnvelope::Bare(j) =>
      match j {
        @jsonlib.Json::Array(a) => Some(a)
        _ => None
      }
    MiguEnvelope::Wrapped(j) =>
      match j {
        @jsonlib.Json::Object(m) =>
          match m.get("result") {
            Some(@jsonlib.Json::Array(a)) => Some(a)
            _ => None
          }
        _ => None
      }
    MiguEnvelope::Raw(j) =>
      match j {
        @jsonlib.Json::Object(m) =>
          match m.get("body") {
            Some(@jsonlib.Json::Object(body)) =>
              match body.get("result") {
                Some(@jsonlib.Json::Array(a)) => Some(a)
                _ => None
              }
            _ => None
          }
        _ => None
      }
  }
}
