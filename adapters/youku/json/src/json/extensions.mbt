// 优酷 item → 扩展载荷划分。
//
// 关键设计（教训来自 tencent/mgtv 会话）：
// raw 兜底必须按**各专用载荷实际写出的键集**动态判定，不能按字段名静态跳过。
// 否则"存在但形态不符"的值（如 `propertis: null`、`voteUp: "many"`）既不入专用载荷
// 也不入 raw，永久丢失。

///|
fn ext(platform : String, payload_type : String, data : String) -> @v3.ExtensionPayload {
  { platform, payload_type, version: 1U, data: @utf8.encode(data) }
}

///|
fn youku_ext(payload_type : String, data : String) -> @v3.ExtensionPayload {
  ext(@sem.YOUKU_PLATFORM, payload_type, data)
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
/// propertis 键 → 专用载荷归属
fn prop_payload_of(key : String) -> String {
  match key {
    "size" | "alpha" | "appVersion" | "stream" => @sem.YOUKU_EXT_STYLE
    "color"
    | "gradientColors"
    | "gradientColorPositions"
    | "color2"
    | "colorId"
    | "flowLightColors"
    | "flowLightColorsV2"
    | "flowLightColorPositions"
    | "flowLightColorPositionsV2"
    | "flowLightCircleColors" => @sem.YOUKU_EXT_COLOR
    "skinType" | "skinId" | "skinAvatar" | "cosplayRoleId" => @sem.YOUKU_EXT_SKIN
    "rootId"
    | "parentId"
    | "refId"
    | "replyFlag"
    | "replyId"
    | "replyUid"
    | "replyContent" => @sem.YOUKU_EXT_REPLY
    "effect"
    | "smks"
    | "dmflag"
    | "markSource"
    | "isBrandAdDanmu"
    | "svipStarry"
    | "bgCenterDynamic"
    | "bgFrontDynamic"
    | "bgBehindDynamic"
    | "renderBackgroudUrl"
    | "dmfid" => @sem.YOUKU_EXT_EFFECT
    // 未建模的 propertis 键独立成 youku.prop —— **不能**并入 raw，
    // 否则导出侧 raw 回放会把内层键（pos 等）写成 item 顶层字段。
    _ => @sem.YOUKU_EXT_PROP
  }
}

///|
/// 顶层键 → 专用载荷归属。返回空串表示"已单独建模，不写扩展"。
fn top_payload_of(key : String) -> String {
  match key {
    "content" | "propertis" | "dan_any" => ""
    // createtime / uid 的**形态**决定归属：字符串形态已被标准语义消费；
    // 非字符串（null/数字/对象）标准侧拿不到，必须回落 raw，否则静默丢失。
    "createtime" => @sem.YOUKU_EXT_RAW
    "uid" => @sem.YOUKU_EXT_RAW
    "iid" => ""
    "id" => @sem.YOUKU_EXT_RAW
    "aid" => @sem.YOUKU_EXT_MEDIA
    "extFields" => "" // 子键已单独归入 signals
    _ => @sem.YOUKU_EXT_RAW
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
  // ---- createtime / uid：字符串形态已被标准语义消费，从 raw 里摘掉；其余形态留下 ----
  for key in ["createtime", "uid"] {
    let consumed = match map.get(key) {
      Some(@jsonlib.Json::String(s)) => s != ""
      _ => false
    }
    if consumed {
      match by_type.get(@sem.YOUKU_EXT_RAW) {
        Some(pairs) => {
          let kept : Array[(String, @jsonlib.Json)] = []
          for p in pairs {
            if p.0 != key {
              kept.push(p)
            }
          }
          by_type[@sem.YOUKU_EXT_RAW] = kept
        }
        None => ()
      }
    }
  }
  // ---- extFields 子键进 signals（不论 extFields 是对象还是畸形串：
  //      对象 → 逐键；非对象 → 整值进 raw，避免形态不符导致丢失）----
  match map.get("extFields") {
    Some(@jsonlib.Json::Object(ef)) =>
      for key in ef.keys() {
        match ef.get(key) {
          Some(v) => push_to(by_type, @sem.YOUKU_EXT_SIGNALS, key, v)
          None => ()
        }
      }
    Some(v) => push_to(by_type, @sem.YOUKU_EXT_RAW, "extFields", v)
    None => ()
  }
  // ---- propertis 键 ----
  let mut prop_is_string = false
  let prop_raw = match map.get("propertis") {
    Some(@jsonlib.Json::String(s)) => {
      prop_is_string = true
      s
    }
    Some(v) => {
      // propertis 不是字符串（畸形）：整值进 raw
      push_to(by_type, @sem.YOUKU_EXT_RAW, "propertis", v)
      ""
    }
    None => ""
  }
  // 原始串**无条件**保留进 style.property_raw。
  // 只在解析失败时保留会让"解析成功"的条目在导出侧从结构化键重建：
  // 键序丢失、字符串形态（"pos":"6"）被规范化成数字、未知键只剩顺序 ——
  // 这正是 tencent 会话 content_style 踩过的同一个坑（digest 相等但字节变了）。
  // 空串也是官方合法值（键存在但无内容）：必须保留，否则导出丢键、
  // 且产物不再被自己的 detect 识别（detect 要求 playat + (propertis|dan_any)）。
  if prop_is_string {
    push_to(
      by_type,
      @sem.YOUKU_EXT_STYLE,
      "property_raw",
      @jsonlib.Json::string(prop_raw),
    )
  }
  match @sem.read_propertis(prop_raw) {
    Some(prop) =>
      for key in prop.keys() {
        let target = prop_payload_of(key)
        match prop.get(key) {
          Some(v) => push_to(by_type, target, key, v)
          None => ()
        }
      }
    None => ()
  }
  // ---- iid 进 media（source_media 之外的副本，便于不依赖 OriginRecord 读取）----
  match map.get("iid") {
    Some(v) => push_to(by_type, @sem.YOUKU_EXT_MEDIA, "iid", v)
    None => ()
  }
  // ---- 产出（空载荷不写）----
  let out : Array[@v3.ExtensionPayload] = []
  for e in base {
    out.push(e)
  }
  for pt in [
    @sem.YOUKU_EXT_RAW,
    @sem.YOUKU_EXT_SIGNALS,
    @sem.YOUKU_EXT_COLOR,
    @sem.YOUKU_EXT_STYLE,
    @sem.YOUKU_EXT_SKIN,
    @sem.YOUKU_EXT_REPLY,
    @sem.YOUKU_EXT_EFFECT,
    @sem.YOUKU_EXT_MEDIA,
    @sem.YOUKU_EXT_PROP,
    @sem.YOUKU_EXT_DOC,
  ] {
    match by_type.get(pt) {
      Some(pairs) =>
        if pairs.length() > 0 {
          out.push(youku_ext(pt, obj_of(pairs).stringify()))
        }
      None => ()
    }
  }
  out
}

///|
/// 取 origin 上某个 payload_type 的对象内容（缺失 → 空 Map）
fn ext_obj(o : @v3.OriginRecord, payload_type : String) -> Map[String, @jsonlib.Json] {
  @json_ext.read_ext_object(o, payload_type)
}