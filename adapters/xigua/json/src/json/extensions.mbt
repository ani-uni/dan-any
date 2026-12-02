// xigua item → 扩展载荷划分（整条 raw 无条件保留；专用载荷是命名镜像）。

///|
fn ext(payload_type : String, data : String) -> @v3.ExtensionPayload {
  { platform: @sem.XIGUA_PLATFORM, payload_type, version: 1U, data: @utf8.encode(data) }
}

///|
fn jobj(pairs : Array[(String, @jsonlib.Json)]) -> @jsonlib.Json {
  @json_ext.jobj(pairs)
}

///|
/// 官方 item 26 键的固定顺序（导出稳定，不依赖 Map 哈希序）。
pub fn item_key_order() -> Array[String] {
  [
    "danmaku_id", "item_id", "text", "offset_time", "digg_count", "bury_count",
    "device_id", "user_info", "action_status", "text_color", "text_scale",
    "duration", "show_digg_num", "score", "position_type", "discipulus",
    "digg_style", "avatarTag", "danmakuType", "gradient_colors", "source",
    "couplet_info", "parent_danmaku_id", "skin_type", "collision_type", "move_type",
  ]
}

///|
/// 非作者/非信号键（这些进 raw，不进专用镜像）
fn signal_keys() -> Array[String] {
  [
    "digg_count", "bury_count", "score", "action_status", "text_scale", "duration",
    "show_digg_num", "position_type", "digg_style", "danmakuType", "source",
    "parent_danmaku_id", "skin_type", "collision_type", "move_type",
  ]
}

///|
/// 整条 item + 专用镜像 + doc 分流。raw 排除 dan_any 载体键。
pub fn build_extensions(
  map : Map[String, @jsonlib.Json],
  base : Array[@v3.ExtensionPayload],
) -> Array[@v3.ExtensionPayload] {
  let out : Array[@v3.ExtensionPayload] = []
  for e in base {
    out.push(e)
  }
  // raw：整条 item 按官方键序 + 未知键字典序，排除 dan_any
  let raw_pairs : Array[(String, @jsonlib.Json)] = []
  for key in item_key_order() {
    if key == @sem.XIGUA_DAN_ANY_FIELD {
      continue
    }
    match map.get(key) {
      Some(v) => raw_pairs.push((key, v))
      None => ()
    }
  }
  let rest : Array[String] = []
  for key in map.keys() {
    if key == @sem.XIGUA_DAN_ANY_FIELD {
      continue
    }
    let mut known = false
    for k in item_key_order() {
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
    match map.get(key) {
      Some(v) => raw_pairs.push((key, v))
      None => ()
    }
  }
  if raw_pairs.length() > 0 {
    out.push(ext(@sem.XIGUA_EXT_RAW, jobj(raw_pairs).stringify()))
  }
  // signals：官方渲染不消费的元数据
  let sig_pairs : Array[(String, @jsonlib.Json)] = []
  for key in signal_keys() {
    match map.get(key) {
      Some(v) => sig_pairs.push((key, v))
      None => ()
    }
  }
  if sig_pairs.length() > 0 {
    out.push(ext(@sem.XIGUA_EXT_SIGNALS, jobj(sig_pairs).stringify()))
  }
  // author：user_info 其余字段（原样对象）
  match map.get("user_info") {
    Some(@jsonlib.Json::Object(ui)) => {
      let pairs : Array[(String, @jsonlib.Json)] = []
      for key in ui.keys() {
        match ui.get(key) {
          Some(v) => pairs.push((key, v))
          None => ()
        }
      }
      if pairs.length() > 0 {
        out.push(ext(@sem.XIGUA_EXT_AUTHOR, jobj(pairs).stringify()))
      }
    }
    _ => ()
  }
  // 标准扩展：平台原始弹幕 ID（danmaku_id，数字或字符串形态均可）。
  match map.get("danmaku_id") {
    Some(@jsonlib.Json::String(s)) if s != "" => {
      out.push(@json_ext.make_platform_id_ext(@sem.XIGUA_PLATFORM, s))
    }
    Some(@jsonlib.Json::Number(n, ..)) => {
      out.push(@json_ext.make_platform_id_ext(@sem.XIGUA_PLATFORM, n.to_string()))
    }
    _ => ()
  }
  out
}

///|
/// 读回 xigua.raw 的整条 item（保持键序）；缺失/坏载荷→空 Map。
pub fn raw_item_of(exts : Array[@v3.ExtensionPayload]) -> Map[String, @jsonlib.Json] {
  for e in exts {
    if e.payload_type == @sem.XIGUA_EXT_RAW {
      let r : Result[@jsonlib.Json, Error] = try {
        Ok(@jsonlib.parse(@utf8.decode(e.data.clamped_view()), preserve_number_repr=true))
      } catch {
        _ => Err(Failure("bad raw"))
      }
      match r {
        Ok(@jsonlib.Json::Object(m)) => return m
        _ => ()
      }
    }
  }
  Map([])
}

///|
/// 扩展载荷 → 键值对（已知键序 + 未知字典序）。
pub fn payload_of(
  exts : Array[@v3.ExtensionPayload],
  payload_type : String,
) -> Array[(String, @jsonlib.Json)] {
  for e in exts {
    if e.payload_type == payload_type {
      let r : Result[@jsonlib.Json, Error] = try {
        Ok(@jsonlib.parse(@utf8.decode(e.data.clamped_view()), preserve_number_repr=true))
      } catch {
        _ => Err(Failure("bad payload"))
      }
      match r {
        Ok(@jsonlib.Json::Object(m)) => {
          let out : Array[(String, @jsonlib.Json)] = []
          let known = if payload_type == @sem.XIGUA_EXT_SIGNALS {
            signal_keys()
          } else {
            item_key_order()
          }
          for key in known {
            match m.get(key) {
              Some(v) => out.push((key, v))
              None => ()
            }
          }
          let rest : Array[String] = []
          for key in m.keys() {
            let mut found = false
            for k in known {
              if k == key {
                found = true
              }
            }
            if !found {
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
        _ => ()
      }
    }
  }
  []
}

///|
/// 文档级扩展：根键序 + 非条目字段。
pub fn doc_extension(doc : Map[String, @jsonlib.Json], order : Array[String]) -> @v3.ExtensionPayload {
  let pairs : Array[(String, @jsonlib.Json)] = []
  for key in order {
    match doc.get(key) {
      Some(v) => pairs.push((key, v))
      None => ()
    }
  }
  ext(@sem.XIGUA_EXT_DOC, jobj(pairs).stringify())
}

///|
/// 跳过条目扩展（按 Ordinal 合并回导出）。
pub fn skipped_extension(skipped : Array[(Int, @jsonlib.Json)]) -> @v3.ExtensionPayload? {
  if skipped.length() == 0 {
    return None
  }
  let pairs : Array[(String, @jsonlib.Json)] = []
  for (index, value) in skipped {
    pairs.push((index.to_string(), value))
  }
  Some(ext(@sem.XIGUA_EXT_SKIPPED, jobj(pairs).stringify()))
}

///|
/// 读回 skipped 条目。
pub fn read_skipped(exts : Array[@v3.ExtensionPayload]) -> Array[(Int, @jsonlib.Json)] {
  for e in exts {
    if e.payload_type == @sem.XIGUA_EXT_SKIPPED {
      let r : Result[@jsonlib.Json, Error] = try {
        Ok(@jsonlib.parse(@utf8.decode(e.data.clamped_view()), preserve_number_repr=true))
      } catch {
        _ => Err(Failure("bad skipped"))
      }
      match r {
        Ok(@jsonlib.Json::Object(m)) => {
          let out : Array[(Int, @jsonlib.Json)] = []
          for key in m.keys() {
            match m.get(key) {
              Some(v) => match @json_ext.parse_int64_str(key) {
                Some(n) => out.push((n.to_int(), v))
                None => ()
              }
              None => ()
            }
          }
          return out
        }
        _ => ()
      }
    }
  }
  []
}

///|
/// raw_replay_ok：逐字段核对标准语义与原始 item 是否一致（防下游编辑丢失）。
pub fn raw_replay_ok(
  rec : @v3.DanmakuRecord,
  raw : Map[String, @jsonlib.Json],
) -> Bool {
  match rec.data {
    None => false
    Some(d) => {
      // 记录身份：编辑过 danmaku_id 必须重生成，不能回放旧 id
      match raw.get("danmaku_id") {
        Some(v) => {
          let raw_id = match v {
            @jsonlib.Json::String(s) => s
            @jsonlib.Json::Number(n, ..) => n.to_string()
            _ => return false
          }
          if raw_id != rec.id {
            return false
          }
        }
        None => ()
      }
      // 正文
      let text = match d.content {
        Some(c) =>
          match c.body {
            @v3.DanmakuContent_Body::Text(s) => s
            _ => ""
          }
        None => ""
      }
      match raw.get("text") {
        Some(@jsonlib.Json::String(s)) => if s != text { return false }
        _ => return false
      }
      // 时间（毫秒串）
      match d.time {
        Some(t) => match raw.get("offset_time") {
          Some(v) => {
            let raw_text = match v {
              @jsonlib.Json::String(s) => s
              @jsonlib.Json::Number(n, ..) => n.to_string()
              _ => return false
            }
            if @sem.position_ms_to_offset(t.position_ms) != raw_text {
              return false
            }
          }
          None => return false
        }
        None => if raw.contains("offset_time") { return false }
      }
      // 颜色
      match d.appearance {
        Some(a) =>
          match a.font {
            Some(f) =>
              match f.color_argb {
                Some(argb) => match raw.get("text_color") {
                  Some(@jsonlib.Json::String(s)) =>
                    if @sem.text_color_to_argb(s) != Some(argb) {
                      return false
                    }
                  _ => return false
                }
                None => ()
              }
            None => ()
          }
        None => ()
      }
      // 作者
      match d.author {
        Some(a) =>
          match a.id {
            Some(id) => match raw.get("user_info") {
              Some(@jsonlib.Json::Object(ui)) => match ui.get("user_id") {
                Some(@jsonlib.Json::String(s)) => if s != id.id { return false }
                Some(@jsonlib.Json::Number(n, ..)) => if n.to_string() != id.id { return false }
                _ => return false
              }
              _ => return false
            }
            None => ()
          }
        None => ()
      }
      true
    }
  }
}
