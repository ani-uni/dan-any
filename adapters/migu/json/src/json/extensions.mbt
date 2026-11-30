// 咪咕 item → 扩展载荷划分。
//
// 关键设计（教训来自 tencent/mgtv/youku/maiduidui）：
// raw 兜底必须按**各专用载荷实际写出的键集**动态判定，不能按字段名静态跳过。
// 否则"存在但形态不符"的值既不入专用载荷也不入 raw，永久丢失。

///|
fn migu_ext(payload_type : String, data : String) -> @v3.ExtensionPayload {
  { platform: @sem.MIGU_PLATFORM, payload_type, version: 1U, data: @utf8.encode(data) }
}

///|
fn obj_of(pairs : Array[(String, @jsonlib.Json)]) -> @jsonlib.Json {
  @json_ext.jobj(pairs)
}

///|
fn contains_key(pairs : Array[(String, @jsonlib.Json)], key : String) -> Bool {
  for p in pairs {
    if p.0 == key {
      return true
    }
  }
  false
}

///|
/// 把键值追加到指定载荷（同键只保留首次）
fn push_to(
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
/// 顶层键 → 专用载荷归属。返回空串表示"已单独建模或按形态分流"。
///
/// 已单独建模：`msg`（content.text）、`playtime`（time，但原值仍镜像进 raw）、
///             `type`（placement，原值镜像进 raw）、`uid`（author.id）、
///             `commentId`（record.id）、`tsl`（send_time，原值镜像进 raw）、
///             `dan_any`（反向载体）
/// 形态分流的：`textcolor`/`colorList`/`CStart`/`CEnd`/`SPoint*`/`EPoint*`/
///             `praiseCount`/`hp`/`priority`/`numid`/`ts`/`vipLevel`/`pic`/
///             `aiScore`/`l`/`z`/`hasLike`/`isComment`（见 build_extensions）
fn top_payload_of(key : String) -> String {
  match key {
    "msg" | "commentId" | "dan_any" => ""
    // 标准语义消费，但原值一律镜像进 raw（保数字/字符串形态与非法值）
    "playtime" | "type" | "uid" | "tsl" => @sem.MIGU_EXT_RAW
    // 形态分流（大小写两种写法都由 build_extensions 成对处理：合法→style、非法→raw。
    // 这里必须一并返回 ""，否则小写变体先被顶层静态分流塞进 raw，再被 build_extensions
    // 追加进 style，造成同一键同时存在两份载荷——违反载荷互斥不变量）。
    "textcolor" | "colorList" |
    "CStart" | "CEnd" | "cStart" | "cEnd" |
    "SPointX" | "SPointY" | "EPointX" | "EPointY" |
    "sPointX" | "sPointY" | "ePointX" | "ePointY" => ""
    "praiseCount" | "hp" | "priority" => ""
    "numid" | "ts" | "vipLevel" | "pic" | "aiScore" | "l" | "z" |
    "hasLike" | "isComment" | "uname" | "curtime" | "contentstarttime" |
    "level" | "giftCount" | "giftImg" | "giftName" | "isNative" => @sem.MIGU_EXT_META
    "textsize" => @sem.MIGU_EXT_RAW
    _ => @sem.MIGU_EXT_RAW
  }
}

///|
/// 字符串是否为合法颜色（`#RRGGBB` 或 `RRGGBB`）
fn is_color_string(v : @jsonlib.Json) -> Bool {
  match v {
    @jsonlib.Json::String(s) =>
      match @sem.parse_color(s) {
        Some(_) => true
        None => false
      }
    _ => false
  }
}

///|
/// 数值是否为 0..1 的渐变坐标
fn is_point_value(v : @jsonlib.Json) -> Bool {
  match v {
    @jsonlib.Json::Number(n, ..) => @sem.is_valid_point(n)
    _ => false
  }
}

///|
/// 把 item 的全部键分流进专用载荷 + raw 兜底。
fn build_extensions(
  map : Map[String, @jsonlib.Json],
  base : Array[@v3.ExtensionPayload],
) -> Array[@v3.ExtensionPayload] {
  let by_type : Map[String, Array[(String, @jsonlib.Json)]] = Map::new()
  // ---- 顶层键静态分流 ----
  for key in map.keys() {
    let target = top_payload_of(key)
    if target == "" {
      continue
    }
    match map.get(key) {
      Some(v) => push_to(by_type, target, key, v)
      None => ()
    }
  }
  // ---- textcolor：合法颜色串 → style；非法（含空串）→ raw（导出用默认值反推）----
  match map.get("textcolor") {
    Some(v) =>
      if is_color_string(v) {
        push_to(by_type, @sem.MIGU_EXT_STYLE, "textcolor", v)
      } else {
        push_to(by_type, @sem.MIGU_EXT_RAW, "textcolor", v)
      }
    None => ()
  }
  // ---- colorList：合法逗号色串 → style；非法 → raw ----
  match map.get("colorList") {
    Some(v) =>
      match v {
        @jsonlib.Json::String(s) => {
          let colors = @sem.split_color_list(s)
          let mut all_valid = colors.length() > 0
          for c in colors {
            match @sem.parse_color(c) {
              Some(_) => ()
              None => all_valid = false
            }
          }
          if all_valid {
            push_to(by_type, @sem.MIGU_EXT_STYLE, "colorList", v)
          } else {
            push_to(by_type, @sem.MIGU_EXT_RAW, "colorList", v)
          }
        }
        _ => push_to(by_type, @sem.MIGU_EXT_RAW, "colorList", v)
      }
    None => ()
  }
  // ---- CStart / CEnd：合法颜色串 → style；非法 → raw ----
  for key in ["CStart", "CEnd", "cStart", "cEnd"] {
    match map.get(key) {
      Some(v) =>
        if is_color_string(v) {
          push_to(by_type, @sem.MIGU_EXT_STYLE, key, v)
        } else {
          push_to(by_type, @sem.MIGU_EXT_RAW, key, v)
        }
      None => ()
    }
  }
  // ---- SPoint*/EPoint*：0..1 数值 → style；非法 → raw ----
  for key in ["SPointX", "SPointY", "EPointX", "EPointY", "sPointX", "sPointY", "ePointX", "ePointY"] {
    match map.get(key) {
      Some(v) =>
        if is_point_value(v) {
          push_to(by_type, @sem.MIGU_EXT_STYLE, key, v)
        } else {
          push_to(by_type, @sem.MIGU_EXT_RAW, key, v)
        }
      None => ()
    }
  }
  // ---- praiseCount：合法非负 → signals；非法 → raw ----
  match map.get("praiseCount") {
    Some(v) =>
      match v {
        @jsonlib.Json::Number(n, ..) =>
          if @sem.is_valid_counter(n.to_int64()) {
            push_to(by_type, @sem.MIGU_EXT_SIGNALS, "praiseCount", v)
          } else {
            push_to(by_type, @sem.MIGU_EXT_RAW, "praiseCount", v)
          }
        _ => push_to(by_type, @sem.MIGU_EXT_RAW, "praiseCount", v)
      }
    None => ()
  }
  // ---- hp / priority：Boolean / Number → signals；非法 → raw ----
  for key in ["hp", "priority"] {
    match map.get(key) {
      Some(v) =>
        match v {
          @jsonlib.Json::True | @jsonlib.Json::False =>
            push_to(by_type, @sem.MIGU_EXT_SIGNALS, key, v)
          @jsonlib.Json::Number(_, ..) =>
            push_to(by_type, @sem.MIGU_EXT_SIGNALS, key, v)
          _ => push_to(by_type, @sem.MIGU_EXT_RAW, key, v)
        }
      None => ()
    }
  }
  // ---- 产出（空载荷不写；固定顺序保证两次导出字节一致）----
  let out : Array[@v3.ExtensionPayload] = []
  for e in base {
    out.push(e)
  }
  for pt in [
    @sem.MIGU_EXT_RAW,
    @sem.MIGU_EXT_STYLE,
    @sem.MIGU_EXT_SIGNALS,
    @sem.MIGU_EXT_META,
  ] {
    match by_type.get(pt) {
      Some(pairs) =>
        if pairs.length() > 0 {
          out.push(migu_ext(pt, obj_of(pairs).stringify()))
        }
      None => ()
    }
  }
  out
}

///|
/// 取某专用载荷的键值对（导出用）。
/// 顺序确定：已知键序 + 未知键字典序（不能用 Map::keys() 自然序）。
fn payload_of(
  exts : Array[@v3.ExtensionPayload],
  payload_type : String,
) -> Array[(String, @jsonlib.Json)] {
  for e in exts {
    if e.payload_type == payload_type {
      let text = try {
        @utf8.decode(e.data)
      } catch {
        _ => ""
      }
      let parsed : Result[@jsonlib.Json, Error] = try {
        Ok(@jsonlib.parse(text))
      } catch {
        _ => Err(Failure("bad payload"))
      }
      match parsed {
        Ok(@jsonlib.Json::Object(m)) => {
          let out : Array[(String, @jsonlib.Json)] = []
          let known = [
            "msg", "playtime", "type", "textcolor", "uid", "commentId", "tsl", "ts",
            "numid", "colorList", "CStart", "CEnd", "cStart", "cEnd",
            "SPointX", "SPointY", "EPointX", "EPointY",
            "sPointX", "sPointY", "ePointX", "ePointY",
            "textsize", "pic", "vipLevel", "priority", "praiseCount", "hp",
            "aiScore", "l", "z", "hasLike", "isComment", "uname", "curtime",
            "contentstarttime", "level", "giftCount", "giftImg", "giftName", "isNative",
          ]
          for k in known {
            match m.get(k) {
              Some(v) => out.push((k, v))
              None => ()
            }
          }
          let rest : Array[String] = []
          for k in m.keys() {
            let mut is_known = false
            for kk in known {
              if kk == k {
                is_known = true
              }
            }
            if !is_known {
              rest.push(k)
            }
          }
          rest.sort()
          for k in rest {
            match m.get(k) {
              Some(v) => out.push((k, v))
              None => ()
            }
          }
          return out
        }
        _ => return []
      }
    }
  }
  []
}

///|
/// 在全部扩展载荷里按键名找值（导出时优先取原值）
fn find_in_payloads(
  exts : Array[@v3.ExtensionPayload],
  key : String,
) -> @jsonlib.Json? {
  for pt in [
    @sem.MIGU_EXT_STYLE,
    @sem.MIGU_EXT_SIGNALS,
    @sem.MIGU_EXT_META,
    @sem.MIGU_EXT_RAW,
  ] {
    for (k, v) in payload_of(exts, pt) {
      if k == key {
        return Some(v)
      }
    }
  }
  None
}
