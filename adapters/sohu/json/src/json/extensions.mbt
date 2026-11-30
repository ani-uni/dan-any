// sohu item → 扩展载荷划分。
//
// `sohu.raw` 保存**整条原始 item**（15 键 + 未知键），这样 `t` 的 `"df"` 字符串、
// 对象、以及 App 端可能出现的 JSON 字符串三种形态都能逐字回放，未知键也不会丢。
// `sohu.style` / `sohu.signals` / `sohu.author` 只是命名镜像，供宿主检查；
// 导出以 `sohu.raw` 为主来源。

///|
fn sohu_ext(payload_type : String, data : String) -> @v3.ExtensionPayload {
  { platform: @sem.SOHU_PLATFORM, payload_type, version: 1U, data: utf8(data) }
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
/// `t` 选项的形态与解析结果
pub(all) struct SohuTOptions {
  form : String // "df" | "object" | "json_string" | "missing" | "invalid"
  fields : Map[String, @jsonlib.Json]
}

///|
/// 解析 `t`：
/// - `"df"` → form=df（颜色取 info.dfopt.c）
/// - 对象 → form=object
/// - 以 `{` 开头的字符串 → 再解析一层 JSON（App 端模型里 t 是 String）
/// - 缺失 / 其它 → missing/invalid
pub fn parse_t_options(map : Map[String, @jsonlib.Json]) -> SohuTOptions {
  match map.get("t") {
    Some(@jsonlib.Json::Object(m)) => { form: "object", fields: m }
    Some(@jsonlib.Json::String(s)) =>
      if s == "df" {
        { form: "df", fields: Map([]) }
      } else if s.has_prefix("{") {
        let parsed : Result[Map[String, @jsonlib.Json], Error] = try {
          match @jsonlib.parse(s) {
            @jsonlib.Json::Object(m) => Ok(m)
            _ => Err(Failure("not object"))
          }
        } catch {
          _ => Err(Failure("bad json"))
        }
        match parsed {
          Ok(m) => { form: "json_string", fields: m }
          Err(_) => { form: "invalid", fields: Map([]) }
        }
      } else {
        { form: "invalid", fields: Map([]) }
      }
    None => { form: "missing", fields: Map([]) }
    Some(_) => { form: "invalid", fields: Map([]) }
  }
}

///|
/// 按官方规则取颜色原值：
/// - `t == "df"` → `dfopt.c`
/// - `t` 是对象 / JSON 字符串对象 → 其 `c`；缺失时回退 `dfopt.c`
/// - `t` 缺失 → `dfopt.c`
/// - `t` 非法 → `dfopt.c`（同时由适配器记 FieldLoss）
pub fn effective_color(
  map : Map[String, @jsonlib.Json],
  dfopt_color : String?,
) -> String? {
  color_of_options(parse_t_options(map), dfopt_color)
}

///|
/// 已解析的选项 → 颜色原值（避免重复 parse `t`）。
pub fn color_of_options(
  opts : SohuTOptions,
  dfopt_color : String?,
) -> String? {
  if opts.form == "df" || opts.form == "missing" || opts.form == "invalid" {
    return dfopt_color
  }
  match jstr_opt(opts.fields, "c") {
    Some(c) => Some(c)
    None => dfopt_color
  }
}

///|
/// 把 item 的全部键分流进专用载荷 + raw 兜底。
pub fn build_extensions(
  map : Map[String, @jsonlib.Json],
  base : Array[@v3.ExtensionPayload],
) -> Array[@v3.ExtensionPayload] {
  let by_type : Map[String, Array[(String, @jsonlib.Json)]] = Map::new()
  // raw：整条 item，排除 dan_any 载体键
  let raw_pairs : Array[(String, @jsonlib.Json)] = []
  for key in map.keys() {
    if key == @sem.SOHU_DAN_ANY_FIELD {
      continue
    }
    match map.get(key) {
      Some(v) => raw_pairs.push((key, v))
      None => ()
    }
  }
  if raw_pairs.length() > 0 {
    by_type[@sem.SOHU_EXT_RAW] = raw_pairs
  }
  // style：t 的命名镜像
  let opts = parse_t_options(map)
  match opts.form {
    "df" | "missing" | "invalid" =>
      push_to(
        by_type,
        @sem.SOHU_EXT_STYLE,
        "form",
        @jsonlib.Json::string(opts.form),
      )
    _ => {
      push_to(
        by_type,
        @sem.SOHU_EXT_STYLE,
        "form",
        @jsonlib.Json::string(opts.form),
      )
      for key in ["c", "s", "m", "p", "l", "vip"] {
        match opts.fields.get(key) {
          Some(v) => push_to(by_type, @sem.SOHU_EXT_STYLE, key, v)
          None => ()
        }
      }
    }
  }
  // signals：点赞与角色
  for key in ["fcount", "star", "userVip", "roleType", "roleId", "type"] {
    match map.get(key) {
      Some(v) => push_to(by_type, @sem.SOHU_EXT_SIGNALS, key, v)
      None => ()
    }
  }
  // author：旧昵称/头像
  for key in ["name", "photo"] {
    match map.get(key) {
      Some(@jsonlib.Json::String(s)) =>
        push_to(by_type, @sem.SOHU_EXT_AUTHOR, key, @jsonlib.Json::string(s))
      Some(v) => push_to(by_type, @sem.SOHU_EXT_RAW, key, v)
      None => ()
    }
  }
  let out : Array[@v3.ExtensionPayload] = []
  for e in base {
    out.push(e)
  }
  for pt in [
    @sem.SOHU_EXT_RAW,
    @sem.SOHU_EXT_STYLE,
    @sem.SOHU_EXT_SIGNALS,
    @sem.SOHU_EXT_AUTHOR,
  ] {
    match by_type.get(pt) {
      Some(pairs) =>
        if pairs.length() > 0 {
          out.push(sohu_ext(pt, obj_of(pairs).stringify()))
        }
      None => ()
    }
  }
  out
}

///|
/// 读回 `sohu.raw` 的整条 item（保持原始键序）。
pub fn raw_item_of(exts : Array[@v3.ExtensionPayload]) -> Map[String, @jsonlib.Json] {
  for e in exts {
    if e.payload_type == @sem.SOHU_EXT_RAW {
      let text = try {
        @utf8.decode(e.data)
      } catch {
        _ => ""
      }
      let parsed : Result[@jsonlib.Json, Error] = try {
        Ok(@jsonlib.parse(text))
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
        Ok(@jsonlib.parse(text))
      } catch {
        _ => Err(Failure("bad payload"))
      }
      match parsed {
        Ok(@jsonlib.Json::Object(m)) => {
          let out : Array[(String, @jsonlib.Json)] = []
          let known = match payload_type {
            @sem.SOHU_EXT_STYLE => ["form", "c", "s", "m", "p", "l", "vip"]
            @sem.SOHU_EXT_SIGNALS => [
              "fcount", "star", "userVip", "roleType", "roleId", "type",
            ]
            @sem.SOHU_EXT_AUTHOR => ["name", "photo"]
            @sem.SOHU_EXT_DOC => [
              "envelope",
              "root_extra",
              "info_extra",
              "root_order",
              "info_order",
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
/// 在某个专用载荷里按 key 找值（不跨载荷，避免 doc 的未知同名键遮蔽条目字段）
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
/// 在条目级扩展载荷里按键名找值（导出时优先取原值）。
/// DOC 不参与：它是 envelope 元数据，不能遮蔽条目字段。
pub fn find_in_payloads(
  exts : Array[@v3.ExtensionPayload],
  key : String,
) -> @jsonlib.Json? {
  for pt in [
    @sem.SOHU_EXT_RAW,
    @sem.SOHU_EXT_STYLE,
    @sem.SOHU_EXT_SIGNALS,
    @sem.SOHU_EXT_AUTHOR,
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
/// doc 扩展（只挂第一条记录）
pub fn doc_extension(doc : Map[String, @jsonlib.Json]) -> @v3.ExtensionPayload? {
  if doc.size() == 0 {
    return None
  }
  Some(sohu_ext(@sem.SOHU_EXT_DOC, obj_of_map(doc).stringify()))
}

///|
/// 从 origin 的 doc 载荷读回 envelope 元数据（导出用）
pub fn read_doc(exts : Array[@v3.ExtensionPayload]) -> Map[String, @jsonlib.Json] {
  let m : Map[String, @jsonlib.Json] = Map([])
  for (k, v) in payload_of(exts, @sem.SOHU_EXT_DOC) {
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
    sohu_ext(
      @sem.SOHU_EXT_SKIPPED,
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
    if e.payload_type != @sem.SOHU_EXT_SKIPPED {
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
