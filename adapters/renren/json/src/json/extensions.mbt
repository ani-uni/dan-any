// renren item → 扩展载荷划分。
//
// 原始 `p` **无条件**整段进 renren.raw：它同时承载标准语义与未消费字段，
// 只有原串能保证 p[0]/p[3] 的原始写法、段数、空段和未知段逐字回放。
// 其它载荷只保存命名后的镜像值，供宿主检查，不作为导出主来源。
//
// 载荷互斥：每个源键只进一个载荷。`a` 是作者头像（renren.author），
// `p` 进 raw，`e` 与未知键进 raw；p 内部各段是同一原串的派生视图，
// 因此同时出现在 raw 与 layout/style/signals 是有意的“原值 + 命名镜像”。

///|
fn renren_ext(payload_type : String, data : String) -> @v3.ExtensionPayload {
  { platform: @sem.RENREN_PLATFORM, payload_type, version: 1U, data: utf8(data) }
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
/// 把 item 的全部键分流进专用载荷 + raw 兜底。
fn build_extensions(
  map : Map[String, @jsonlib.Json],
  base : Array[@v3.ExtensionPayload],
) -> Array[@v3.ExtensionPayload] {
  let by_type : Map[String, Array[(String, @jsonlib.Json)]] = Map::new()
  for key in map.keys() {
    match key {
      "d" | "dan_any" => ()
      "a" =>
        match map.get(key) {
          Some(@jsonlib.Json::String(s)) =>
            push_to(by_type, @sem.RENREN_EXT_AUTHOR, "avatar", @jsonlib.Json::string(s))
          Some(v) => push_to(by_type, @sem.RENREN_EXT_RAW, key, v)
          None => ()
        }
      _ =>
        match map.get(key) {
          Some(v) => push_to(by_type, @sem.RENREN_EXT_RAW, key, v)
          None => ()
        }
    }
  }
  // p 的命名镜像（原串已在 raw；缺 p 或非字符串时不生成镜像）
  match jstr_opt(map, "p") {
    Some(p) => {
      let f = @sem.fields_of(p)
      if f.parts.length() > 1 {
        push_to(by_type, @sem.RENREN_EXT_LAYOUT, "type", @jsonlib.Json::string(f.kind))
      }
      if f.parts.length() > 5 {
        push_to(
          by_type,
          @sem.RENREN_EXT_LAYOUT,
          "fixed_type",
          @jsonlib.Json::string(f.fixed_type),
        )
      }
      if f.parts.length() > 2 {
        push_to(
          by_type,
          @sem.RENREN_EXT_STYLE,
          "font_size",
          @jsonlib.Json::string(f.font_size),
        )
      }
      if f.parts.length() > 9 {
        push_to(by_type, @sem.RENREN_EXT_STYLE, "style", @jsonlib.Json::string(f.style))
      }
      if f.parts.length() > 8 {
        push_to(by_type, @sem.RENREN_EXT_SIGNALS, "level", @jsonlib.Json::string(f.level))
      }
      if f.parts.length() > 10 {
        push_to(
          by_type,
          @sem.RENREN_EXT_SIGNALS,
          "like_count",
          @jsonlib.Json::string(f.like_count),
        )
      }
    }
    None => ()
  }
  let out : Array[@v3.ExtensionPayload] = []
  for e in base {
    out.push(e)
  }
  for pt in [
    @sem.RENREN_EXT_RAW,
    @sem.RENREN_EXT_LAYOUT,
    @sem.RENREN_EXT_STYLE,
    @sem.RENREN_EXT_SIGNALS,
    @sem.RENREN_EXT_AUTHOR,
  ] {
    match by_type.get(pt) {
      Some(pairs) =>
        if pairs.length() > 0 {
          out.push(renren_ext(pt, obj_of(pairs).stringify()))
        }
      None => ()
    }
  }
  out
}

///|
/// 动态 envelope 的 doc 扩展（只挂第一条记录）
fn doc_extension(doc : Map[String, @jsonlib.Json]) -> @v3.ExtensionPayload? {
  if doc.size() == 0 {
    return None
  }
  let pairs : Array[(String, @jsonlib.Json)] = []
  for key in [
    "envelope", "requestId", "code", "msg", "recordsTotal", "data_extra",
  ] {
    match doc.get(key) {
      Some(v) => pairs.push((key, v))
      None => ()
    }
  }
  // 未知根级元数据按键名字典序追加
  let rest : Array[String] = []
  for key in doc.keys() {
    let mut known = false
    for k in ["envelope", "requestId", "code", "msg", "recordsTotal", "data_extra"] {
      if k == key {
        known = true
      }
    }
    if !known {
      rest.push(key)
    }
  }
  rest.sort()
  for key in rest {
    match doc.get(key) {
      Some(v) => pairs.push((key, v))
      None => ()
    }
  }
  Some(renren_ext(@sem.RENREN_EXT_DOC, obj_of(pairs).stringify()))
}

///|
/// 取某专用载荷的键值对（导出用）。
/// 顺序确定：已知键序 + 未知键字典序（不用 Map::keys() 自然序）。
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
          let known = match payload_type {
            @sem.RENREN_EXT_RAW => ["p", "e"]
            @sem.RENREN_EXT_LAYOUT => ["type", "fixed_type"]
            @sem.RENREN_EXT_STYLE => ["font_size", "style"]
            @sem.RENREN_EXT_SIGNALS => ["level", "like_count"]
            @sem.RENREN_EXT_AUTHOR => ["avatar"]
            @sem.RENREN_EXT_DOC =>
              ["envelope", "requestId", "code", "msg", "recordsTotal", "data_extra"]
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
/// 被跳过条目的扩展：保留原始序位与整个 JSON 值，导出时按原序合并。
fn skipped_extension(items : Array[(Int, @jsonlib.Json)]) -> @v3.ExtensionPayload? {
  if items.length() == 0 {
    return None
  }
  let entries : Array[@jsonlib.Json] = []
  for (index, item) in items {
    entries.push(obj_of([("index", json_int(index)), ("item", item)]))
  }
  Some(
    renren_ext(
      @sem.RENREN_EXT_SKIPPED,
      obj_of([("items", @jsonlib.Json::array(entries))]).stringify(),
    ),
  )
}

///|
/// 读回被跳过条目（原始序位 + 原始 JSON）。
fn read_skipped(exts : Array[@v3.ExtensionPayload]) -> Array[(Int, @jsonlib.Json)] {
  let out : Array[(Int, @jsonlib.Json)] = []
  for e in exts {
    if e.payload_type != @sem.RENREN_EXT_SKIPPED {
      continue
    }
    let text = try {
      @utf8.decode(e.data)
    } catch {
      _ => ""
    }
    let parsed : Result[@jsonlib.Json, Error] = try {
      Ok(@jsonlib.parse(text))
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
/// 在某个专用载荷里按 key 找值（不跨载荷，避免 doc 的未知同名键遮蔽条目字段）
fn ext_value(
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
/// 在条目级扩展载荷里按键名找值（导出时优先取原值）。
/// DOC 不参与：它是 envelope 元数据，不能遮蔽 p/a/e/avatar 等条目字段。
fn find_in_payloads(
  exts : Array[@v3.ExtensionPayload],
  key : String,
) -> @jsonlib.Json? {
  for pt in [
    @sem.RENREN_EXT_RAW,
    @sem.RENREN_EXT_AUTHOR,
    @sem.RENREN_EXT_LAYOUT,
    @sem.RENREN_EXT_STYLE,
    @sem.RENREN_EXT_SIGNALS,
  ] {
    for (k, v) in payload_of(exts, pt) {
      if k == key {
        return Some(v)
      }
    }
  }
  None
}

///|
/// 从 origin 的 doc 载荷读回动态 envelope 元数据（导出用）
fn read_doc(exts : Array[@v3.ExtensionPayload]) -> Map[String, @jsonlib.Json] {
  let pairs = payload_of(exts, @sem.RENREN_EXT_DOC)
  let m : Map[String, @jsonlib.Json] = Map([])
  for (k, v) in pairs {
    m[k] = v
  }
  m
}
