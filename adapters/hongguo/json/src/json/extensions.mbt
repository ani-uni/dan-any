// hongguo item → 扩展载荷划分。
//
// `hongguo.raw` 保存**整条原始 item**（Web 4 键 / App comment 全字段 + 未知键），
// 导出以 raw 为主来源。`hongguo.signals` 只是命名镜像，供宿主检查点赞/状态。
// raw 兜底按「专用载荷实际写出的键集」动态判定：形态不符的值必须落 raw，不静默丢。

///|
fn hongguo_ext(payload_type : String, data : String) -> @v3.ExtensionPayload {
  { platform: @sem.HONGGUO_PLATFORM, payload_type, version: 1U, data: utf8(data) }
}

///|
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
  if !pair_contains(cur, key) {
    cur.push((key, v))
  }
  by_type[payload_type] = cur
}

///|
/// 信号键：官方 APK 只用于 UI 计数/状态，无权重公式。
fn signal_keys() -> Array[String] {
  [
    "digg_count", "status", "comment_type", "playlet_role_type",
    "is_repeat_danmaku", "user_digg", "user_disagree", "reply_count",
  ]
}

///|
/// 把 item 的全部键分流进专用载荷 + raw 兜底。
pub fn build_extensions(
  map : Map[String, @jsonlib.Json],
  base : Array[@v3.ExtensionPayload],
) -> Array[@v3.ExtensionPayload] {
  let by_type : Map[String, Array[(String, @jsonlib.Json)]] = Map::new()
  let signals : Array[(String, @jsonlib.Json)] = []
  for key in signal_keys() {
    match map.get(key) {
      Some(v) => signals.push((key, v))
      None => ()
    }
  }
  // App 的 stat / user_info / expand 整块原样进 signals 镜像（raw 也保留）
  for key in ["stat", "user_info", "status", "comment_type"] {
    match map.get(key) {
      Some(v) => push_to(by_type, @sem.HONGGUO_EXT_SIGNALS, key, v)
      None => ()
    }
  }
  // digg_count 在 App 真实模型里位于 stat.digg_count（社区样本与 APK 一致）；
  // 同时把内层键提升到 signals 顶层供宿主/测试直接读取，外层 stat 原块仍保留。
  match map.get("stat") {
    Some(@jsonlib.Json::Object(stat)) =>
      for key in ["digg_count", "reply_count", "user_digg", "user_disagree"] {
        match stat.get(key) {
          Some(v) => push_to(by_type, @sem.HONGGUO_EXT_SIGNALS, key, v)
          None => ()
        }
      }
    _ => ()
  }
  for (k, v) in signals {
    push_to(by_type, @sem.HONGGUO_EXT_SIGNALS, k, v)
  }
  // raw：整条 item，排除 dan_any 载体键；再排除已被专用载荷接收的键？不排除——
  // 按仓库惯例整条原文无条件进 raw（保证逐字回放），专用载荷只是命名镜像。
  let raw_pairs : Array[(String, @jsonlib.Json)] = []
  for key in map.keys() {
    if key == @sem.HONGGUO_DAN_ANY_FIELD {
      continue
    }
    match map.get(key) {
      Some(v) => raw_pairs.push((key, v))
      None => ()
    }
  }
  if raw_pairs.length() > 0 {
    by_type[@sem.HONGGUO_EXT_RAW] = raw_pairs
  }
  let out : Array[@v3.ExtensionPayload] = []
  for e in base {
    out.push(e)
  }
  for pt in [@sem.HONGGUO_EXT_RAW, @sem.HONGGUO_EXT_SIGNALS] {
    match by_type.get(pt) {
      Some(pairs) =>
        if pairs.length() > 0 {
          out.push(hongguo_ext(pt, obj_of(pairs).stringify()))
        }
      None => ()
    }
  }
  out
}

///|
/// 读回 `hongguo.raw` 的整条 item（保持原始键序）。
pub fn raw_item_of(exts : Array[@v3.ExtensionPayload]) -> Map[String, @jsonlib.Json] {
  for e in exts {
    if e.payload_type == @sem.HONGGUO_EXT_RAW {
      let text = try {
        @utf8.decode(e.data)
      } catch {
        _ => ""
      }
      let parsed : Result[@jsonlib.Json, Error] = try {
        Ok(@jsonlib.parse(text, preserve_number_repr=true))
      } catch {
        _ => Err(Failure("bad raw payload"))
      }
      match parsed {
        Ok(@jsonlib.Json::Object(m)) => return m
        _ => ()
      }
    }
  }
  Map([])
}

///|
/// 取某专用载荷的键值对（导出用）。
/// 顺序确定：已知键序 + 未知键字典序（不用 Map::keys() 自然序）。
pub fn payload_of(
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
        Ok(@jsonlib.parse(text, preserve_number_repr=true))
      } catch {
        _ => Err(Failure("bad payload"))
      }
      match parsed {
        Ok(@jsonlib.Json::Object(m)) => {
          let out : Array[(String, @jsonlib.Json)] = []
          let known = match payload_type {
            @sem.HONGGUO_EXT_SIGNALS => [
              "digg_count", "status", "comment_type", "playlet_role_type",
              "is_repeat_danmaku", "user_digg", "user_disagree", "reply_count",
              "stat", "user_info",
            ]
            @sem.HONGGUO_EXT_DOC => [
              "envelope", "root_extra", "root_order", "data_extra", "data_order",
              "data_list_extras",
            ]
            _ => []
          }
          for k in known {
            match m.get(k) {
              Some(v) => out.push((k, v))
              None => ()
            }
          }
          let rest : Array[String] = []
          for key in m.keys() {
            let mut is_known = false
            for kk in known {
              if kk == key {
                is_known = true
              }
            }
            if !is_known {
              rest.push(key)
            }
          }
          rest.sort()
          for key in rest {
            match m.get(key) {
              Some(v) => out.push((key, v))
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
/// 在某个专用载荷里按 key 找值（不跨载荷，避免 doc 同名键遮蔽条目字段）
pub fn ext_value(
  exts : Array[@v3.ExtensionPayload],
  payload_type : String,
  key : String,
) -> @jsonlib.Json? {
  for (k, v) in payload_of(exts, payload_type) {
    if k == key {
      return Some(v)
    }
  }
  None
}

///|
/// 在条目级扩展载荷里按键名找值（导出时优先取原值）。DOC 不参与。
pub fn find_in_payloads(
  exts : Array[@v3.ExtensionPayload],
  key : String,
) -> @jsonlib.Json? {
  for pt in [@sem.HONGGUO_EXT_RAW, @sem.HONGGUO_EXT_SIGNALS] {
    for (k, v) in payload_of(exts, pt) {
      if k == key {
        return Some(v)
      }
    }
  }
  None
}

///|
/// doc 扩展（只挂第一条记录）
pub fn doc_extension(doc : Map[String, @jsonlib.Json]) -> @v3.ExtensionPayload? {
  if doc.size() == 0 {
    return None
  }
  Some(hongguo_ext(@sem.HONGGUO_EXT_DOC, obj_of_map(doc).stringify()))
}

///|
/// 从 origin 的 doc 载荷读回 envelope 元数据（导出用）
pub fn read_doc(exts : Array[@v3.ExtensionPayload]) -> Map[String, @jsonlib.Json] {
  let m : Map[String, @jsonlib.Json] = Map([])
  for (k, v) in payload_of(exts, @sem.HONGGUO_EXT_DOC) {
    m[k] = v
  }
  m
}

///|
/// 被跳过条目的扩展：保留原始序位与整个 JSON 值，导出时按原序合并。
pub fn skipped_extension(
  items : Array[(Int, @jsonlib.Json)],
) -> @v3.ExtensionPayload? {
  if items.length() == 0 {
    return None
  }
  let entries : Array[@jsonlib.Json] = []
  for (index, item) in items {
    entries.push(obj_of([("index", json_int(index)), ("item", item)]))
  }
  Some(
    hongguo_ext(
      @sem.HONGGUO_EXT_SKIPPED,
      obj_of([("items", @jsonlib.Json::array(entries))]).stringify(),
    ),
  )
}

///|
/// 读回被跳过条目（原始序位 + 原始 JSON）。
pub fn read_skipped(
  exts : Array[@v3.ExtensionPayload],
) -> Array[(Int, @jsonlib.Json)] {
  let out : Array[(Int, @jsonlib.Json)] = []
  for e in exts {
    if e.payload_type != @sem.HONGGUO_EXT_SKIPPED {
      continue
    }
    let text = try {
      @utf8.decode(e.data)
    } catch {
      _ => ""
    }
    let parsed : Result[@jsonlib.Json, Error] = try {
      Ok(@jsonlib.parse(text, preserve_number_repr=true))
    } catch {
      _ => Err(Failure("bad skipped payload"))
    }
    match parsed {
      Ok(@jsonlib.Json::Object(m)) =>
        match m.get("items") {
          Some(@jsonlib.Json::Array(entries)) =>
            for entry in entries {
              match entry {
                @jsonlib.Json::Object(em) =>
                  match (em.get("index"), em.get("item")) {
                    (Some(@jsonlib.Json::Number(n, ..)), Some(item)) =>
                      out.push((n.to_int(), item))
                    _ => ()
                  }
                _ => ()
              }
            }
          _ => ()
        }
      _ => ()
    }
  }
  out
}

///|
/// 是否存在某载荷键（供 raw 兜底按实际写出的键集判定）
pub fn payload_has_key(
  exts : Array[@v3.ExtensionPayload],
  payload_type : String,
  key : String,
) -> Bool {
  match ext_value(exts, payload_type, key) {
    Some(_) => true
    None => false
  }
}

