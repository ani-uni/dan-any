// 西瓜视频 JSON 导出转换器。
// 三条路由：
// 1. 原生来源且非还原标记 → 整条 raw 回放（raw_replay_ok 逐字段核对，编辑过的按语义覆盖）
// 2. 跨格式/无来源 → 官方键序重建 + dan_any 内嵌 hex(DanmakuRecord)
// 3. 升级有损/Lossy 策略 → dan_any="lossy"，重导入 LossyReimportRejected

///|
#derive(Eq)
pub(all) enum XiguaExportPolicy {
  Default
  Lossy
  Pure
}

///|
priv struct RouteInfo {
  is_native : Bool
  lossy : Bool
}

///|
fn route_of(origin : @v3.OriginRecord?) -> RouteInfo {
  match origin {
    None => { is_native: false, lossy: false }
    Some(o) => {
      let restored = o.extensions.any(e => e.payload_type == @sem.XIGUA_EXT_RESTORED)
      let native = o.platform == @sem.XIGUA_PLATFORM && o.format == "xigua.json" && !restored
      { is_native: native, lossy: @sem.is_upgrade_lossy(o) }
    }
  }
}

///|
/// 数组键值对 → Map（保序覆盖）

///|
fn overlay_pair(pairs : Array[(String, @jsonlib.Json)], key : String, v : @jsonlib.Json) -> Array[(String, @jsonlib.Json)] {
  let out : Array[(String, @jsonlib.Json)] = []
  for p in pairs {
    if p.0 == key {
      out.push((key, v))
    } else {
      out.push(p)
    }
  }
  if !out.any(p => p.0 == key) {
    out.push((key, v))
  }
  out
}

///|
fn position_text(rec : @v3.DanmakuRecord) -> String {
  match rec.data {
    Some(d) =>
      match d.time {
        Some(t) => @sem.position_ms_to_offset(t.position_ms)
        None => "0"
      }
    None => "0"
  }
}

///|
fn color_text(rec : @v3.DanmakuRecord) -> String {
  match rec.data {
    Some(d) =>
      match d.appearance {
        Some(a) =>
          match a.font {
            Some(f) =>
              match f.color_argb {
                Some(c) => @sem.argb_to_text_color(c)
                None => ""
              }
            None => ""
          }
        None => ""
      }
    None => ""
  }
}

///|
fn author_id_text(rec : @v3.DanmakuRecord) -> String {
  match rec.data {
    Some(d) =>
      match d.author {
        Some(a) =>
          match a.id {
            Some(id) => id.id
            None => "0"
          }
        None => "0"
      }
    None => "0"
  }
}


///|
/// 标准 gradient.stops → xigua 的 0xRRGGBB 串数组（供跨格式导出）
fn gradient_colors_text(rec : @v3.DanmakuRecord) -> Array[@jsonlib.Json] {
  let out : Array[@jsonlib.Json] = []
  match rec.data {
    Some(d) =>
      match d.appearance {
        Some(a) =>
          match a.font {
            Some(f) =>
              match f.gradient {
                Some(g) =>
                  for stop in g.stops {
                    out.push(@jsonlib.Json::string(@sem.argb_to_text_color(stop.color_argb)))
                  }
                None => ()
              }
            None => ()
          }
        None => ()
      }
    None => ()
  }
  out
}
///|
/// 跨格式/无来源默认 item（官方 26 键中核心键 + 常用空值键）
fn default_pairs(rec : @v3.DanmakuRecord) -> Array[(String, @jsonlib.Json)] {
  let uid = author_id_text(rec)
  [
    ("danmaku_id", @jsonlib.Json::string(rec.id)),
    ("item_id", @jsonlib.Json::string("")),
    ("text", @jsonlib.Json::string(@text.record_text(rec))),
    ("offset_time", @jsonlib.Json::string(position_text(rec))),
    ("digg_count", @jsonlib.Json::string("0")),
    ("bury_count", @jsonlib.Json::string("0")),
    ("device_id", @jsonlib.Json::string("0")),
    ("user_info", jobj([("user_id", @jsonlib.Json::string(uid))])),
    ("action_status", @jsonlib.Json::number(0.0)),
    ("text_color", @jsonlib.Json::string(color_text(rec))),
    ("text_scale", @jsonlib.Json::number(0.0)),
    ("duration", @jsonlib.Json::string("0")),
    ("show_digg_num", @jsonlib.Json::boolean(false)),
    ("score", @jsonlib.Json::number(0.0)),
    ("position_type", @jsonlib.Json::number(0.0)),
    ("parent_danmaku_id", @jsonlib.Json::string("0")),
    ("gradient_colors", @jsonlib.Json::array(gradient_colors_text(rec))),
    ("danmakuType", @jsonlib.Json::number(0.0)),
  ]
}

///|
/// 单条记录 → JSON item
fn item_of(rec : @v3.DanmakuRecord, origin : @v3.OriginRecord?, policy : XiguaExportPolicy) -> @jsonlib.Json {
  let route = route_of(origin)
  let raw = match origin {
    Some(o) => raw_item_of(o.extensions)
    None => Map([])
  }
  if policy == XiguaExportPolicy::Lossy || route.lossy {
    let mut pairs = if raw.length() > 0 {
      payload_of(origin.unwrap().extensions, @sem.XIGUA_EXT_RAW)
    } else {
      default_pairs(rec)
    }
    if policy != XiguaExportPolicy::Pure {
      pairs = overlay_pair(pairs, @sem.XIGUA_DAN_ANY_FIELD, @jsonlib.Json::string(@sem.XIGUA_LOSSY_FLAG))
    }
    return jobj(pairs)
  }
  if route.is_native && raw.length() > 0 {
    let mut pairs = payload_of(origin.unwrap().extensions, @sem.XIGUA_EXT_RAW)
    if !raw_replay_ok(rec, raw) {
      pairs = overlay_pair(pairs, "text", @jsonlib.Json::string(@text.record_text(rec)))
      pairs = overlay_pair(pairs, "offset_time", @jsonlib.Json::string(position_text(rec)))
      pairs = overlay_pair(pairs, "text_color", @jsonlib.Json::string(color_text(rec)))
      pairs = overlay_pair(pairs, "danmaku_id", @jsonlib.Json::string(rec.id))
      let uid = author_id_text(rec)
      let mut ui_pairs : Array[(String, @jsonlib.Json)] = []
      for p in pairs {
        if p.0 == "user_info" {
          match p.1 {
            @jsonlib.Json::Object(m) => {
              for key in m.keys() {
                match m.get(key) {
                  Some(v) => ui_pairs.push((key, v))
                  None => ()
                }
              }
            }
            _ => ()
          }
        }
      }
      if ui_pairs.length() > 0 {
        ui_pairs = overlay_pair(ui_pairs, "user_id", @jsonlib.Json::string(uid))
        pairs = overlay_pair(pairs, "user_info", jobj(ui_pairs))
      }
    }
    return jobj(pairs)
  }
  let mut pairs = default_pairs(rec)
  if policy != XiguaExportPolicy::Pure {
    let embedded = try {
      @sem.encode_dan_any(rec)
    } catch {
      _ => @sem.XIGUA_LOSSY_FLAG
    }
    pairs = overlay_pair(pairs, @sem.XIGUA_DAN_ANY_FIELD, @jsonlib.Json::string(embedded))
  }
  jobj(pairs)
}

///|
/// 从 batch 取文档扩展（根键序 + 非条目字段）
fn doc_from_batch(batch : @v3.DanmakuBundle) -> Map[String, @jsonlib.Json] {
  for o in batch.origins {
    for e in o.extensions {
      if e.payload_type == @sem.XIGUA_EXT_DOC {
        let r : Result[@jsonlib.Json, Error] = try {
          Ok(@jsonlib.parse(@utf8.decode(e.data.clamped_view()), preserve_number_repr=true))
        } catch {
          _ => Err(Failure("bad doc"))
        }
        match r {
          Ok(@jsonlib.Json::Object(m)) => return m
          _ => ()
        }
      }
    }
  }
  Map([])
}

///|
/// 取 envelope kind（list / page）。
fn doc_envelope(doc : Map[String, @jsonlib.Json]) -> String {
  if doc.contains("has_more") || doc.contains("next_offset_time") {
    "page"
  } else {
    "list"
  }
}

///|
///|
/// xigua json 弹幕导出转换器。
#derive(Eq)
pub struct XiguaJsonTransformer {}

///|
pub fn XiguaJsonTransformer::new() -> Self {
  XiguaJsonTransformer::{ }
}

///|
pub impl @adapter_api.DanmakuTransformer for XiguaJsonTransformer with fn info(
  self,
) -> @adapter_api.AdapterInfo {
  ignore(self)
  {
    id: "dan_any.transformer.xigua-json",
    version: XIGUA_ADAPTER_VERSION,
    platform: "xigua", carrier: "json", format_version: None, source: None,
  }
}

///|
/// 分片导出会话：状态由闭包捕获（游标 + 原始循环的局部变量），每片最多处理 budget 条记录。
pub struct XiguaJsonExportSession {
  step_fn : (Int) -> @adapter_api.ExportStep raise
}

///|
pub fn XiguaJsonExportSession::new_with_state(
  t : XiguaJsonTransformer,
  batch : @v3.DanmakuBundle,
  policy : XiguaExportPolicy,
) -> XiguaJsonExportSession raise {

  let _ = t
  // 媒体标识取来源记录（Transformer 无适配器配置；与导入侧 with_media_id 同源）。
  let mut media_id = ""
  for o in batch.origins {
    match o.source_media {
      Some(m) => if media_id == "" { media_id = m.media_id }
      None => ()
    }
  }
  let doc = doc_from_batch(batch)
  let env_kind = doc_envelope(doc)
  // link/origin/locator 映射
  let link_map : Map[String, String] = Map([])
  let ordinal_map : Map[String, Int] = Map([])
  for l in batch.origin_links {
    match l.origins {
      [] => ()
      first => {
        if !link_map.contains(l.record_id) {
          link_map[l.record_id] = first[0].origin_id
        }
        match first[0].locator {
          Some(r) =>
            match r.locator {
              @v3.RecordLocator_Locator::Ordinal(u) =>
                if !ordinal_map.contains(l.record_id) {
                  ordinal_map[l.record_id] = u.reinterpret_as_int()
                }
              _ => ()
            }
          None => ()
        }
      }
    }
  }
  let origin_by_id : Map[String, @v3.OriginRecord] = Map([])
  let skipped : Array[(Int, @jsonlib.Json)] = []
  for o in batch.origins {
    origin_by_id[o.id] = o
    for s in read_skipped(o.extensions) {
      skipped.push(s)
    }
  }
  let by_index : Map[Int, @jsonlib.Json] = Map([])
  let skipped_trailing : Array[@jsonlib.Json] = []
  for (i, item) in skipped {
    if by_index.contains(i) {
      skipped_trailing.push(item)
    } else {
      by_index[i] = item
    }
  }
  // 冲突追加项：Ordinal 已被占用时按原顺序追加到尾部，绝不因字节相同而静默丢弃。
  let trailing : Array[@jsonlib.Json] = []
  let total = batch.records.length()
  let mut cursor = 0
  let finish = fn() -> Bytes raise {

  for item in skipped_trailing {
    trailing.push(item)
  }
  let sorted : Array[@jsonlib.Json] = []
  let max_index = {
    let mut m = -1
    for k in by_index.keys() {
      if k > m {
        m = k
      }
    }
    m
  }
  for i in 0..=max_index {
    match by_index.get(i) {
      Some(v) => sorted.push(v)
      None => ()
    }
  }
  for item in trailing {
    sorted.push(item)
  }
  let data_json : @jsonlib.Json = @jsonlib.Json::array(sorted)
  let root_pairs : Array[(String, @jsonlib.Json)] = []
  let doc_order = [
    "start_time", "end_time", "count", "data", "base_resp", "default_input",
    "has_more", "next_offset_time", "dan_any",
  ]
  for key in doc_order {
    if key == "data" {
      root_pairs.push((key, data_json))
      continue
    }
    if policy == XiguaExportPolicy::Pure && key == @sem.XIGUA_DAN_ANY_FIELD {
      continue
    }
    match doc.get(key) {
      Some(v) => root_pairs.push((key, v))
      None => ()
    }
  }
  // 自身导出的客户端信息
  if policy != XiguaExportPolicy::Pure {
    let client = @sem.client_info(
      "dan_any.transformer.xigua-json",
      XIGUA_ADAPTER_VERSION,
      media_id,
    )
    root_pairs.push((@sem.XIGUA_DAN_ANY_FIELD, jobj([
      ("client", @jsonlib.Json::string(client.client)),
      ("impl", @jsonlib.Json::string(client.impl_)),
      ("version", @jsonlib.Json::string(client.version)),
      ("transformer", @jsonlib.Json::string(client.transformer)),
      ("transformer_version", @jsonlib.Json::string(client.transformer_version)),
      ("data", @jsonlib.Json::string(client.data)),
    ])))
  }
  if env_kind == "page" && !root_pairs.any(p => p.0 == "has_more") {
    root_pairs.push(("has_more", @jsonlib.Json::boolean(false)))
  }
  let root = jobj(root_pairs)
  @utf8.encode(root.stringify())
  }
  let step_fn = fn(budget : Int) -> @adapter_api.ExportStep raise {
    let limit = if budget <= 0 {
      total
    } else if cursor + budget > total {
      total
    } else {
      cursor + budget
    }
    while cursor < limit {
      let rec = batch.records[cursor]
      cursor = cursor + 1

    @progress.report_advance()
    let oid = link_map.get(rec.id)
    let origin = match oid {
      Some(id) => origin_by_id.get(id)
      None => None
    }
    let idx = match ordinal_map.get(rec.id) {
      Some(i) => i
      None => -1
    }
    let item = item_of(rec, origin, policy)
    if idx >= 0 && !by_index.contains(idx) {
      by_index[idx] = item
    } else {
      trailing.push(item)
    }
    }
    if cursor < total {
      return @adapter_api.ExportStep::Running(cursor, total)
    }
    @adapter_api.ExportStep::Done(finish())
  }
  { step_fn, }
}

///|
pub fn XiguaJsonExportSession::step(
  self : XiguaJsonExportSession,
  budget : Int,
) -> @adapter_api.ExportStep raise {
  (self.step_fn)(budget)
}

///|
pub fn XiguaJsonExportSession::new(t : XiguaJsonTransformer, batch : @v3.DanmakuBundle) -> XiguaJsonExportSession raise {
  XiguaJsonExportSession::new_with_state(t, batch, XiguaExportPolicy::Default)
}

pub impl @adapter_api.DanmakuTransformer for XiguaJsonTransformer with fn export_bytes(
  self,
  batch : @v3.DanmakuBundle,
) -> Bytes raise {
  XiguaJsonTransformer::export_with_policy(self, batch, XiguaExportPolicy::Default)
}

///|
pub fn XiguaJsonTransformer::export_with_policy(
  self : XiguaJsonTransformer,
  batch : @v3.DanmakuBundle,
  policy : XiguaExportPolicy,
) -> Bytes raise {
  export_with_policy(self, batch, policy)
}

///|
fn export_with_policy(
  t : XiguaJsonTransformer,
  batch : @v3.DanmakuBundle,
  policy : XiguaExportPolicy,
) -> Bytes raise {
  let session = XiguaJsonExportSession::new_with_state(t, batch, policy)
  match session.step(0) {
    @adapter_api.ExportStep::Done(bytes) => bytes
    @adapter_api.ExportStep::Running(_, _) => Bytes::make(0, b'\x00')
  }}

///|
pub fn XiguaJsonExportSession::new_with_config(
  t : XiguaJsonTransformer,
  batch : @v3.DanmakuBundle,
  config : Bytes,
) -> XiguaJsonExportSession raise {
  let policy_opt = @adapter_api.decode_embed_policy_export_option(
    @adapter_api.DanmakuTransformer::info(t).id,
    config,
  )
  let policy = match policy_opt {
    Some(@adapter_api.ExportEmbedPolicy::Lossy) => XiguaExportPolicy::Lossy
    Some(@adapter_api.ExportEmbedPolicy::Pure) => XiguaExportPolicy::Pure
    _ => XiguaExportPolicy::Default
  }
  XiguaJsonExportSession::new_with_state(t, batch, policy)
}

///|
pub impl @adapter_api.DanmakuTransformer for XiguaJsonTransformer with fn export_bytes_with_config(
  self,
  batch : @v3.DanmakuBundle,
  config : Bytes,
) -> Bytes raise {
  let session = XiguaJsonExportSession::new_with_config(self, batch, config)
  match session.step(0) {
    @adapter_api.ExportStep::Done(bytes) => bytes
    @adapter_api.ExportStep::Running(_, _) => Bytes::make(0, b'\x00')
  }
}
