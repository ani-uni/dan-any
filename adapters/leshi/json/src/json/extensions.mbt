// leshi item → 扩展载荷划分。
//
// `leshi.raw` 保存**整条原始 item**（官方 16 键 + 未知键），导出以 raw 为主来源。
// `leshi.signals` 是 from/vip/version/region/appid/sappid/platid/type 的命名镜像。
// raw 兜底按「专用载荷实际写出的键集」动态判定：形态不符的值必须落 raw，不静默丢。

///|
fn leshi_ext(payload_type : String, data : String) -> @v3.ExtensionPayload {
  { platform: @sem.LESHI_PLATFORM, payload_type, version: 1U, data: utf8(data) }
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
/// 元数据信号键：官方渲染器完全不读，无 WeightSignal 公式。
fn signal_keys() -> Array[String] {
  ["from", "vip", "version", "region", "appid", "sappid", "platid", "type"]
}

///|
/// 官方 16 键的固定顺序（导出稳定，不依赖 Map 哈希序）
pub fn item_key_order() -> Array[String] {
  [
    "uid", "start", "txt", "color", "font", "type", "position", "addtime",
    "from", "vip", "version", "region", "appid", "sappid", "platid", "_id",
  ]
}

///|
/// 把 item 的全部键分流进专用载荷 + raw 兜底。
pub fn build_extensions(
  map : Map[String, @jsonlib.Json],
  base : Array[@v3.ExtensionPayload],
) -> Array[@v3.ExtensionPayload] {
  let by_type : Map[String, Array[(String, @jsonlib.Json)]] = Map::new()
  for key in signal_keys() {
    match map.get(key) {
      Some(v) => push_to(by_type, @sem.LESHI_EXT_SIGNALS, key, v)
      None => ()
    }
  }
  // raw：整条 item，排除 dan_any 载体键；按仓库惯例整条原文无条件进 raw
  //（保证逐字回放），专用载荷只是命名镜像。
  let raw_pairs : Array[(String, @jsonlib.Json)] = []
  for key in map.keys() {
    if key == @sem.LESHI_DAN_ANY_FIELD {
      continue
    }
    match map.get(key) {
      Some(v) => raw_pairs.push((key, v))
      None => ()
    }
  }
  if raw_pairs.length() > 0 {
    by_type[@sem.LESHI_EXT_RAW] = raw_pairs
  }
  let out : Array[@v3.ExtensionPayload] = []
  for e in base {
    out.push(e)
  }
  for pt in [@sem.LESHI_EXT_RAW, @sem.LESHI_EXT_SIGNALS] {
    match by_type.get(pt) {
      Some(pairs) =>
        if pairs.length() > 0 {
          out.push(leshi_ext(pt, obj_of(pairs).stringify()))
        }
      None => ()
    }
  }
  out
}

///|
/// 读回 `leshi.raw` 的整条 item（保持原始键序）
pub fn raw_item_of(exts : Array[@v3.ExtensionPayload]) -> Map[String, @jsonlib.Json] {
  for e in exts {
    if e.payload_type == @sem.LESHI_EXT_RAW {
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
            @sem.LESHI_EXT_SIGNALS => signal_keys()
            @sem.LESHI_EXT_DOC => ["envelope", "root_extra", "root_order", "data_extra", "data_order"]
            @sem.LESHI_EXT_RAW => item_key_order()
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
  for pt in [@sem.LESHI_EXT_RAW, @sem.LESHI_EXT_SIGNALS] {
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
  Some(leshi_ext(@sem.LESHI_EXT_DOC, obj_of_map(doc).stringify()))
}

///|
/// 从 origin 的 doc 载荷读回 envelope 元数据（导出用）
pub fn read_doc(exts : Array[@v3.ExtensionPayload]) -> Map[String, @jsonlib.Json] {
  let m : Map[String, @jsonlib.Json] = Map([])
  for (k, v) in payload_of(exts, @sem.LESHI_EXT_DOC) {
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
    leshi_ext(
      "leshi.skipped",
      obj_of([("items", @jsonlib.Json::array(entries))]).stringify(),
    ),
  )
}

///|
/// 读回被跳过条目（原始序位 + 原始 JSON）
pub fn read_skipped(
  exts : Array[@v3.ExtensionPayload],
) -> Array[(Int, @jsonlib.Json)] {
  let out : Array[(Int, @jsonlib.Json)] = []
  for e in exts {
    if e.payload_type != "leshi.skipped" {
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
