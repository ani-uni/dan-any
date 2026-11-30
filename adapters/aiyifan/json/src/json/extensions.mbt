// 爱壹帆 / 酷播 item → 扩展载荷划分。
//
// 关键设计（教训来自 youku/tencent/mgtv 会话）：
// raw 兜底必须按**各专用载荷实际写出的键集**动态判定，不能按字段名静态跳过。
// 否则"存在但形态不符"的值（如 `color: 123`、`second: "abc"`、`uid: null`）
// 既不入专用载荷也不入 raw，永久丢失。

///|
fn aiyifan_ext(payload_type : String, data : String) -> @v3.ExtensionPayload {
  { platform: @sem.AIYIFAN_PLATFORM, payload_type, version: 1U, data: @utf8.encode(data) }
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
/// 顶层键 → 专用载荷归属。返回空串表示"已单独建模 / 由形态判定处理"。
///
/// 已单独建模的：contxt（→ content.text）、guid（→ source_danmaku）、
///                   uid（→ author）、second（→ time）、position（→ placement）、
///                   color（→ font.color_argb）、dan_any（→ 反向载体）
/// 形态判定的：uid / nicKName 等按"是字符串才视为已消费"在 build_extensions 里摘
fn top_payload_of(key : String) -> String {
  match key {
    "contxt" | "guid" | "color" | "dan_any" => ""
    // second / position 由**是否被标准语义取用**决定：合法值已被消费，非法值
    // （负数/超 uint32/0-1-2 之外）标准侧拿不到，必须回 raw，否则既不在扩展
    // 也不在标准语义里 —— 与 youku playat 同款静默丢失。
    "second" | "position" => @sem.AIYIFAN_EXT_RAW
    // 作者展示信息：Web 与 App 都有这四项（App 少了 prefix 之外的 gid）
    "nickName" | "avatar" | "country" | "userKey" | "prefix" => @sem.AIYIFAN_EXT_AUTHOR
    // 计数信号
    "good" | "gid" => @sem.AIYIFAN_EXT_SIGNALS
    // 发送端样式原值（键名保持官方原名 font；导出同名回放）
    "font" => @sem.AIYIFAN_EXT_STYLE
    // 媒体身份
    "lid" | "vid" | "cid" | "id" => @sem.AIYIFAN_EXT_MEDIA
    // addTime 由**形态**决定归属：字符串形态是官方形态 → time 载荷；
    // 非字符串（数字/null/对象）标准侧拿不到也回放不了，必须留在 raw，否则静默丢失。
    "addTime" => @sem.AIYIFAN_EXT_RAW
    // uid 由标准语义消费；其余一律 raw
    "uid" => @sem.AIYIFAN_EXT_RAW
    _ => @sem.AIYIFAN_EXT_RAW
  }
}

///|
/// 构建 origin 扩展。
/// `base` 是每条记录都要带的载荷（doc 元数据、内嵌还原标记等）。
fn build_extensions(
  map : Map[String, @jsonlib.Json],
  base : Array[@v3.ExtensionPayload],
) -> Array[@v3.ExtensionPayload] {
  let by_type : Map[String, Array[(String, @jsonlib.Json)]] = Map::new()
  // ---- 顶层键 ----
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
  // ---- uid：官方两通道都发**数字**，标准语义按数字消费（→ author.id）；
  //      非空字符串也能消费；null/对象等形态标准侧拿不到，必须留在 raw（否则静默丢失）----
  let uid_consumed = match map.get("uid") {
    Some(@jsonlib.Json::String(s)) => s != ""
    Some(@jsonlib.Json::Number(_, ..)) => true
    _ => false
  }
  if uid_consumed {
    strip_from(by_type, @sem.AIYIFAN_EXT_RAW, "uid")
  }
  // ---- color：只有"被 parse_color_argb 成功解析"的形态才谈得上已消费；
  //      但**原串无条件保留**进 style.color_raw —— alpha=FF 的 8 位形态规范化后会变 6 位，
  //      大小写也会被归一，只有原串能保证往返字节一致（youku property_raw 同款教训）。
  //      color 键本身不进 raw（它是内层语义字段，导出侧单独回放）----
  match map.get("color") {
    // 空串也是合法原值（实测 57/2986 条），必须无条件保留，否则导出丢键
    Some(@jsonlib.Json::String(s)) =>
      push_to(
        by_type,
        @sem.AIYIFAN_EXT_STYLE,
        "color_raw",
        @jsonlib.Json::string(s),
      )
    // 非字符串畸形值：标准语义拿不到颜色，必须回落 raw（top_payload_of 对 color 返回空串，
    // 不在这里补就永久丢失）
    Some(v) => push_to(by_type, @sem.AIYIFAN_EXT_RAW, "color", v)
    None => ()
  }
  // ---- second / position：合法值已被标准语义消费，从 raw 摘掉；
  //      非法值（负 second、超 uint32、position 不在 0/1/2）保留在 raw 供导出回放 ----
  let second_consumed = match map.get("second") {
    Some(@jsonlib.Json::Number(_, ..)) =>
      match jnum_of(map, "second") {
        Some(v) => @sem.second_to_position_ms(v) is Some(_)
        None => false
      }
    _ => false
  }
  if second_consumed {
    strip_from(by_type, @sem.AIYIFAN_EXT_RAW, "second")
  }
  let position_consumed = match map.get("position") {
    Some(@jsonlib.Json::Number(_, ..)) =>
      match jint_of(map, "position") {
        Some(v) => @sem.is_valid_position(v)
        None => false
      }
    _ => false
  }
  if position_consumed {
    strip_from(by_type, @sem.AIYIFAN_EXT_RAW, "position")
  }
  // ---- addTime：字符串形态归 time（原串）；非字符串留在 raw（top_payload_of 已兜底）----
  match map.get("addTime") {
    Some(@jsonlib.Json::String(s)) =>
      if s != "" {
        push_to(by_type, @sem.AIYIFAN_EXT_TIME, "addTime", @jsonlib.Json::string(s))
        strip_from(by_type, @sem.AIYIFAN_EXT_RAW, "addTime")
      }
    _ => ()
  }
  // ---- 产出（空载荷不写；固定顺序保证两次导出字节一致）----
  let out : Array[@v3.ExtensionPayload] = []
  for e in base {
    out.push(e)
  }
  for pt in [
    @sem.AIYIFAN_EXT_RAW,
    @sem.AIYIFAN_EXT_SIGNALS,
    @sem.AIYIFAN_EXT_AUTHOR,
    @sem.AIYIFAN_EXT_STYLE,
    @sem.AIYIFAN_EXT_MEDIA,
    @sem.AIYIFAN_EXT_TIME,
    @sem.AIYIFAN_EXT_DOC,
  ] {
    match by_type.get(pt) {
      Some(pairs) =>
        if pairs.length() > 0 {
          out.push(aiyifan_ext(pt, obj_of(pairs).stringify()))
        }
        None => ()
    }
  }
  out
}

///|
/// 从指定载荷里移除一个键（不存在则无操作）
fn strip_from(
  by_type : Map[String, Array[(String, @jsonlib.Json)]],
  payload_type : String,
  key : String,
) -> Unit {
  match by_type.get(payload_type) {
    Some(pairs) => {
      let kept : Array[(String, @jsonlib.Json)] = []
      for p in pairs {
        if p.0 != key {
          kept.push(p)
        }
      }
      by_type[payload_type] = kept
    }
    None => ()
  }
}

///|
fn jnum_of(m : Map[String, @jsonlib.Json], key : String) -> Double? {
  match m.get(key) {
    Some(@jsonlib.Json::Number(v, ..)) => Some(v)
    _ => None
  }
}

///|
fn jint_of(m : Map[String, @jsonlib.Json], key : String) -> Int? {
  match m.get(key) {
    Some(@jsonlib.Json::Number(v, ..)) => Some(v.to_int())
    _ => None
  }
}

///|
/// 取 origin 上某个 payload_type 的对象内容（缺失 → 空 Map）
fn ext_obj(o : @v3.OriginRecord, payload_type : String) -> Map[String, @jsonlib.Json] {
  @json_ext.read_ext_object(o, payload_type)
}
