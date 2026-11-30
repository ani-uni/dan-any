// 埋堆堆 item → 扩展载荷划分。
//
// 关键设计（教训来自 youku/tencent/mgtv/aiyifan/hanjutv 会话）：
// raw 兜底必须按**各专用载荷实际写出的键集**动态判定，不能按字段名静态跳过。
// 否则"存在但形态不符"的值（如 `colorList: "abc"`、`times: null`、`barrageUuid: 2.5`）
// 既不入专用载荷也不入 raw，永久丢失。

///|
fn maiduidui_ext(payload_type : String, data : String) -> @v3.ExtensionPayload {
  { platform: @sem.MAIDUIDUI_PLATFORM, payload_type, version: 1U, data: @utf8.encode(data) }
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
/// 已单独建模：`content`（→ content.text）、`uuid`（→ source_danmaku + record id）、
///             `times`（→ time，但原值仍镜像进 raw）、`memberUuid`（→ author.id）、`dan_any`（→ 反向载体）
/// 形态分流的：`colorList` / `color` / `barrageUuid` / `isBarrageEmoji` /
///             `emojiUuidList` / `likeNum` / `unLikeNum` / `roleUuid` / `roleName` /
///             `roleImage`（见 build_extensions）
fn top_payload_of(key : String) -> String {
  match key {
    // 完全由标准语义 / 载体消费，不进扩展
    "content" | "uuid" | "times" | "dan_any" => ""
    // memberUuid 由 author.id 消费，但 **空串时必须留在 raw**：
    // 标准侧 author.id 为空会整体省略（不伪造人造身份），那样导出就丢了官方确实发过的
    // `"memberUuid":""` —— 逐字节保真破坏。故一律进 raw，导出优先取原值。
    "memberUuid" => @sem.MAIDUIDUI_EXT_RAW
    // 按形态分流（见 build_extensions）
    "colorList" | "barrageUuid" => ""
    // `color` 是 @Deprecated 冗余字段（barrageUuid=8/9 时是 #FFFFFF 占位，
    // 与真实首色不同），标准侧**从不消费**，一律进 raw 以便逐字节回放。
    "color" => @sem.MAIDUIDUI_EXT_RAW
    "isBarrageEmoji" | "emojiUuidList" => ""
    "likeNum" | "unLikeNum" => ""
    "roleUuid" | "roleName" | "roleImage" => ""
    // 由调用方注入（响应里恒等于请求参数，不是 item 级语义）
    "vodUuid" | "sactionUuid" => @sem.MAIDUIDUI_EXT_RAW
    _ => @sem.MAIDUIDUI_EXT_RAW
  }
}

///|
/// 判断 JSON 值是否为字符串数组（colorList / emojiUuidList 的合法形态）
fn as_string_array(v : @jsonlib.Json) -> Array[String]? {
  match v {
    @jsonlib.Json::Array(a) => {
      let out : Array[String] = []
      for x in a {
        match x {
          @jsonlib.Json::String(s) => out.push(s)
          _ => return None
        }
      }
      Some(out)
    }
    _ => None
  }
}

///|
/// 判断 JSON 值是否为数值数组（emojiUuidList 的合法形态）
fn as_number_array(v : @jsonlib.Json) -> Array[Int64]? {
  match v {
    @jsonlib.Json::Array(a) => {
      let out : Array[Int64] = []
      for x in a {
        match x {
          @jsonlib.Json::Number(n, ..) => out.push(n.to_int64())
          _ => return None
        }
      }
      Some(out)
    }
    _ => None
  }
}

///|
/// 把 item 的全部键分流进专用载荷 + raw 兜底。
///
/// 规则：
/// - `content`/`uuid`/`dan_any` 完全由标准语义/载体消费，不进扩展
/// - `times`：合法值进标准语义，但**原值一律镜像进 raw**（与 hanjutv 的 `t` 同款）——
///   非法值（负数/超范围/非数值）只有 FieldLoss 没有标准位，若不进 raw 就永久丢失
/// - `colorList`：合法的字符串数组 → style（**标准侧只取 [0]，全数组必须保真**）；非法 → raw
/// - `color`：`@Deprecated` 冗余字段，**从不进 style**，一律 raw（导出时也不使用）
/// - `barrageUuid`：实测 1..9 的配色方案 ID → style；越界/非数值 → raw
/// - `isBarrageEmoji`：0/1 → emoji；其它 → raw
/// - `emojiUuidList`：数值数组 → emoji；非法 → raw
/// - `likeNum`/`unLikeNum`：合法非负计数 → signals；非法 → raw
/// - `roleUuid`/`roleName`/`roleImage`：非空串 → role；空串/非法 → raw
///   （本剧 16 811 条三字段恒空，但空串进 role 会让 role 载荷恒存在且无信息量）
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
  // ---- colorList：合法字符串数组 → style（标准侧只取 [0]，双色必须原值保真）----
  match map.get("colorList") {
    Some(v) =>
      match as_string_array(v) {
        Some(_) => push_to(by_type, @sem.MAIDUIDUI_EXT_STYLE, "colorList", v)
        None => push_to(by_type, @sem.MAIDUIDUI_EXT_RAW, "colorList", v)
      }
    None => ()
  }
  // ---- times：原值一律镜像进 raw（导出靠原值保证整数形态与字节级往返）----
  // 合法值已被 time.position_ms 消费，但标准侧只有 uint32 ms，拿不回原始 JSON 数字形态；
  // 非法值（负数/超范围/非数值）更是只记了 FieldLoss，若不进 raw 就永久丢失。
  match map.get("times") {
    Some(v) => push_to(by_type, @sem.MAIDUIDUI_EXT_RAW, "times", v)
    None => ()
  }
  // ---- barrageUuid：实测 1..9 的配色方案 ID → style；其余 → raw ----
  match map.get("barrageUuid") {
    Some(v) =>
      match v {
        @jsonlib.Json::Number(n, ..) =>
          if @sem.is_observed_scheme(n.to_int64()) {
            push_to(by_type, @sem.MAIDUIDUI_EXT_STYLE, "barrageUuid", v)
          } else {
            push_to(by_type, @sem.MAIDUIDUI_EXT_RAW, "barrageUuid", v)
          }
        _ => push_to(by_type, @sem.MAIDUIDUI_EXT_RAW, "barrageUuid", v)
      }
    None => ()
  }
  // ---- isBarrageEmoji：0/1 → emoji；其余 → raw ----
  match map.get("isBarrageEmoji") {
    Some(v) =>
      match v {
        @jsonlib.Json::Number(n, ..) =>
          if n.to_int64() == 0L || n.to_int64() == 1L {
            push_to(by_type, @sem.MAIDUIDUI_EXT_EMOJI, "isBarrageEmoji", v)
          } else {
            push_to(by_type, @sem.MAIDUIDUI_EXT_RAW, "isBarrageEmoji", v)
          }
        _ => push_to(by_type, @sem.MAIDUIDUI_EXT_RAW, "isBarrageEmoji", v)
      }
    None => ()
  }
  // ---- emojiUuidList：数值数组 → emoji；非法 → raw ----
  match map.get("emojiUuidList") {
    Some(v) =>
      match as_number_array(v) {
        Some(_) => push_to(by_type, @sem.MAIDUIDUI_EXT_EMOJI, "emojiUuidList", v)
        None => push_to(by_type, @sem.MAIDUIDUI_EXT_RAW, "emojiUuidList", v)
      }
    None => ()
  }
  // ---- likeNum / unLikeNum：合法非负计数 → signals；非法 → raw（两者互斥）----
  for key in ["likeNum", "unLikeNum"] {
    match map.get(key) {
      Some(v) =>
        match v {
          @jsonlib.Json::Number(n, ..) =>
            if @sem.is_valid_counter(n.to_int64()) {
              push_to(by_type, @sem.MAIDUIDUI_EXT_SIGNALS, key, v)
            } else {
              push_to(by_type, @sem.MAIDUIDUI_EXT_RAW, key, v)
            }
          _ => push_to(by_type, @sem.MAIDUIDUI_EXT_RAW, key, v)
        }
      None => ()
    }
  }
  // ---- role*：非空串 → role；空串与非法形态 → raw ----
  // 空串进 role 会让 payload 恒存在（16 811 条全部如此）却零信息量，
  // 且导出时无法区分"官方发的空串"与"跨格式记录没有这个字段"。
  for key in ["roleUuid", "roleName", "roleImage"] {
    match map.get(key) {
      Some(v) =>
        match v {
          @jsonlib.Json::String(s) =>
            if s == "" {
              push_to(by_type, @sem.MAIDUIDUI_EXT_RAW, key, v)
            } else {
              push_to(by_type, @sem.MAIDUIDUI_EXT_ROLE, key, v)
            }
          _ => push_to(by_type, @sem.MAIDUIDUI_EXT_RAW, key, v)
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
    @sem.MAIDUIDUI_EXT_RAW,
    @sem.MAIDUIDUI_EXT_SIGNALS,
    @sem.MAIDUIDUI_EXT_STYLE,
    @sem.MAIDUIDUI_EXT_EMOJI,
    @sem.MAIDUIDUI_EXT_ROLE,
  ] {
    match by_type.get(pt) {
      Some(pairs) =>
        if pairs.length() > 0 {
          out.push(maiduidui_ext(pt, obj_of(pairs).stringify()))
        }
      None => ()
    }
  }
  out
}

///|
/// 取某专用载荷的键值对（导出用）。
///
/// **顺序必须确定**：Map 的键迭代序依赖内部哈希实现，同一进程内稳定但跨进程/跨目标
/// 不保证 —— 而导出要求的幂等是"任意两次导出字节相同"。故按**已知键序**排序，
/// 未知键追加在末尾并按字典序排，保证任何输入下顺序都可复现。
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
            "uuid", "times", "content", "colorList", "color", "barrageUuid",
            "isBarrageEmoji", "emojiUuidList", "likeNum", "unLikeNum",
            "memberUuid", "roleUuid", "roleName", "roleImage",
            "vodUuid", "sactionUuid",
          ]
          for k in known {
            match m.get(k) {
              Some(v) => out.push((k, v))
              None => ()
            }
          }
          // 未知键（平台未来新增字段）：按字典序追加，保证顺序可复现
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
    @sem.MAIDUIDUI_EXT_STYLE,
    @sem.MAIDUIDUI_EXT_EMOJI,
    @sem.MAIDUIDUI_EXT_SIGNALS,
    @sem.MAIDUIDUI_EXT_ROLE,
    @sem.MAIDUIDUI_EXT_RAW,
  ] {
    for (k, v) in payload_of(exts, pt) {
      if k == key {
        return Some(v)
      }
    }
  }
  None
}
