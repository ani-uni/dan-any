// 西瓜视频 JSON 导出转换器。
// 三条路由：
// 1. 原生来源且非还原标记 → 整条 raw 回放（raw_replay_ok 逐字段核对，编辑过的按语义覆盖）
// 2. 跨格式/无来源 → 官方键序重建 + dan_any 内嵌 hex(DanmakuRecord)
// 3. 升级有损/Lossy 策略 → dan_any="lossy"，重导入 LossyReimportRejected

///|
/// 数组键值对 → Map（保序覆盖）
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
/// 官方弹幕 ID：仅原生来源且 source_danmaku 非空时写出；否则空串（adapter 解析为空 = 无官方 ID）。
fn official_danmaku_id(metas : Array[@v3.OriginMeta], origin : @v3.OriginRecord?) -> String {
  match origin {
    Some(o) =>
      match @dan_any.classify_origin(metas, o, @sem.XIGUA_PLATFORM, "xigua.json") {
        @dan_any.OriginKind::Native =>
          match o.source_danmaku {
            Some(sd) if sd.id != "" => sd.id
            _ => ""
          }
        _ => ""
      }
    None => ""
  }
}

///|
/// 跨格式/无来源默认 item（官方 26 键中核心键 + 常用空值键）
fn default_pairs(
  metas : Array[@v3.OriginMeta],
  rec : @v3.DanmakuRecord,
  origin : @v3.OriginRecord?,
) -> Array[(String, @jsonlib.Json)] {
  let uid = author_id_text(rec)
  [
    ("danmaku_id", @jsonlib.Json::string(official_danmaku_id(metas, origin))),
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
fn item_of(
  metas : Array[@v3.OriginMeta],
  rec : @v3.DanmakuRecord,
  origin : @v3.OriginRecord?,
  policy : @adapter_api.ExportEmbedPolicy,
) -> @jsonlib.Json {
  let kind = @dan_any.classify_origin_opt(metas, origin,
    @sem.XIGUA_PLATFORM,
    "xigua.json",
  )
  let action = @dan_any.resolve_carrier_action(origin, kind, policy, metas~)
  let raw = match origin {
    Some(o) => raw_item_of(o.extensions)
    None => Map([])
  }
  if kind is @dan_any.OriginKind::Native {
    if action is @dan_any.CarrierAction::Lossy {
      let mut pairs = if raw.length() > 0 {
        match origin {
          Some(o) => payload_of(o.extensions, @sem.XIGUA_EXT_RAW)
          None => default_pairs(metas, rec, origin)
        }
      } else {
        default_pairs(metas, rec, origin)
      }
      pairs = overlay_pair(
        pairs,
        @sem.XIGUA_DAN_ANY_FIELD,
        @jsonlib.Json::string(@sem.XIGUA_LOSSY_FLAG),
      )
      return jobj(pairs)
    }
    if raw.length() > 0 {
      let mut pairs = match origin {
        Some(o) => payload_of(o.extensions, @sem.XIGUA_EXT_RAW)
        None => default_pairs(metas, rec, origin)
      }
      if !raw_replay_ok(rec, raw) {
        pairs = overlay_pair(pairs, "text", @jsonlib.Json::string(@text.record_text(rec)))
        pairs = overlay_pair(pairs, "offset_time", @jsonlib.Json::string(position_text(rec)))
        pairs = overlay_pair(pairs, "text_color", @jsonlib.Json::string(color_text(rec)))
        pairs = overlay_pair(
          pairs,
          "danmaku_id",
          @jsonlib.Json::string(official_danmaku_id(metas, origin)),
        )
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
    return jobj(default_pairs(metas, rec, origin))
  }
  let mut pairs = default_pairs(metas, rec, origin)
  match action {
    @dan_any.CarrierAction::Embed => {
      let embedded = try {
        @sem.encode_dan_any(rec)
      } catch {
        _ => @sem.XIGUA_LOSSY_FLAG
      }
      pairs = overlay_pair(pairs, @sem.XIGUA_DAN_ANY_FIELD, @jsonlib.Json::string(embedded))
    }
    @dan_any.CarrierAction::Lossy =>
      pairs = overlay_pair(
        pairs,
        @sem.XIGUA_DAN_ANY_FIELD,
        @jsonlib.Json::string(@sem.XIGUA_LOSSY_FLAG),
      )
    @dan_any.CarrierAction::Omit => ()
  }
  jobj(pairs)
}

///|
fn doc_of_extensions(
  exts : Array[@v3.ExtensionPayload],
) -> Map[String, @jsonlib.Json]? {
  for e in exts {
    if e.payload_type == @sem.XIGUA_EXT_DOC {
      let r : Result[@jsonlib.Json, Error] = try {
        Ok(@jsonlib.parse(@utf8.decode(e.data.clamped_view()), preserve_number_repr=true))
      } catch {
        _ => Err(Failure("bad doc"))
      }
      match r {
        Ok(@jsonlib.Json::Object(m)) => return Some(m)
        _ => ()
      }
    }
  }
  None
}

///|
/// 主来源文档扩展（按记录顺序，未挂接来源兜底）
fn doc_from_batch(
  batch : @v3.DanmakuBundle,
  selected : Map[String, @v3.OriginRecord],
) -> Map[String, @jsonlib.Json] {
  for rec in batch.records {
    match selected.get(rec.id) {
      Some(o) =>
        match doc_of_extensions(o.extensions) {
          Some(m) => return m
          None => ()
        }
      None => ()
    }
  }
  let attached : Map[String, Bool] = Map([])
  for link in batch.origin_links {
    for att in link.origins {
      attached[att.origin_id] = true
    }
  }
  for o in batch.origins {
    if !attached.contains(o.id) {
      match doc_of_extensions(o.extensions) {
        Some(m) => return m
        None => ()
      }
    }
  }
  Map([])
}

///|
/// 主来源跳过条目（按记录顺序，未挂接来源兜底）
fn skipped_from_batch(
  batch : @v3.DanmakuBundle,
  selected : Map[String, @v3.OriginRecord],
) -> Array[(Int, @jsonlib.Json)] {
  let out : Array[(Int, @jsonlib.Json)] = []
  let seen : Map[String, Bool] = Map([])
  for rec in batch.records {
    match selected.get(rec.id) {
      Some(o) =>
        if !seen.contains(o.id) {
          seen[o.id] = true
          for s in read_skipped(o.extensions) {
            out.push(s)
          }
        }
      None => ()
    }
  }
  if out.length() > 0 {
    return out
  }
  let attached : Map[String, Bool] = Map([])
  for link in batch.origin_links {
    for att in link.origins {
      attached[att.origin_id] = true
    }
  }
  for o in batch.origins {
    if !attached.contains(o.id) {
      for s in read_skipped(o.extensions) {
        out.push(s)
      }
    }
  }
  out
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
/// xigua json 弹幕导出转换器。
#derive(Eq)
pub struct XiguaJsonTransformer {
  embed : @adapter_api.ExportEmbedPolicy
}

///|
pub fn XiguaJsonTransformer::new() -> Self {
  { embed: @adapter_api.ExportEmbedPolicy::Embed }
}

///|
pub fn XiguaJsonTransformer::with_options(
  embed : @adapter_api.ExportEmbedPolicy,
) -> Self {
  { embed, }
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
  policy : @adapter_api.ExportEmbedPolicy,
) -> XiguaJsonExportSession raise {

  let _ = t
  let selected = @dan_any.select_primary_origins(
    batch,
    @sem.XIGUA_PLATFORM,
    "xigua.json",
  )
  // 媒体标识取主来源记录（Transformer 无适配器配置；与导入侧 with_media_id 同源）。
  let mut media_id = ""
  for rec in batch.records {
    match selected.get(rec.id) {
      Some(o) =>
        if media_id == "" {
          match @json_ext.origin_source_media(batch.origin_metas, o) {
            Some(m) => media_id = m.media_id
            None => ()
          }
        }
      None => ()
    }
  }
  let doc = doc_from_batch(batch, selected)
  let env_kind = doc_envelope(doc)
  let ordinal_map : Map[String, Int] = Map([])
  for l in batch.origin_links {
    let target_id = match selected.get(l.record_id) {
      Some(o) => Some(o.id)
      None =>
        match l.origins {
          [] => None
          first => Some(first[0].origin_id)
        }
    }
    match target_id {
      Some(oid) =>
        for att in l.origins {
          if att.origin_id == oid {
            match att.locator {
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
      None => ()
    }
  }
  let skipped = skipped_from_batch(batch, selected)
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
    if policy == @adapter_api.ExportEmbedPolicy::Pure &&
      key == @sem.XIGUA_DAN_ANY_FIELD {
      continue
    }
    match doc.get(key) {
      Some(v) => root_pairs.push((key, v))
      None =>
        if key == "base_resp" && policy == @adapter_api.ExportEmbedPolicy::Pure {
          root_pairs.push((key, jobj([("status_code", @jsonlib.Json::number(0.0))])))
        }
    }
  }
  // 自身导出的客户端信息
  if policy != @adapter_api.ExportEmbedPolicy::Pure {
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
    let origin : @v3.OriginRecord? = selected.get(rec.id)
    let idx = match ordinal_map.get(rec.id) {
      Some(i) => i
      None => -1
    }
    let item = item_of(batch.origin_metas, rec, origin, policy)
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
  XiguaJsonExportSession::new_with_state(t, batch, t.embed)
}

pub impl @adapter_api.DanmakuTransformer for XiguaJsonTransformer with fn export_bytes(
  self,
  batch : @v3.DanmakuBundle,
) -> Bytes raise {
  XiguaJsonTransformer::export_with_policy(self, batch, self.embed)
}

///|
pub fn XiguaJsonTransformer::export_with_policy(
  self : XiguaJsonTransformer,
  batch : @v3.DanmakuBundle,
  policy : @adapter_api.ExportEmbedPolicy,
) -> Bytes raise {
  export_with_policy(self, batch, policy)
}

///|
fn export_with_policy(
  t : XiguaJsonTransformer,
  batch : @v3.DanmakuBundle,
  policy : @adapter_api.ExportEmbedPolicy,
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
    Some(p) => p
    None => t.embed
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
