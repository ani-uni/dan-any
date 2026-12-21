// 红果短剧弹幕 JSON 导出转换器。
//
// 原形态：
// - Web：{isSuccess:true, data:{items:[...], has_more, next_cursor,...}}
// - App：{code:0, data:{data_list:[{comment:{...}}],extra,common_list_info}}
// 导入时 doc 扩展记录原形态与原始键序，导出按原键序重建。
//
// 三条路由：
// 1. 带 hongguo 来源且非内嵌还原标记 → 原生 item 原样回放（raw 优先）
// 2. 内嵌还原标记 / 无来源 / 跨格式来源 → Embed 内嵌 hex(DanmakuRecord)
// 3. 升级产物有损 / Lossy 模式 → 写 "lossy"，重导入抛 LossyReimportRejected

///|
fn position_ms(rec : @v3.DanmakuRecord) -> UInt32? {
  match rec.data {
    Some(d) =>
      match d.time {
        Some(t) => Some(t.position_ms)
        None => None
      }
    None => None
  }
}

///|
fn placement_rec(rec : @v3.DanmakuRecord) -> @v3.Placement? {
  match rec.data {
    Some(d) =>
      match d.appearance {
        Some(a) => Some(a.placement)
        None => None
      }
    None => None
  }
}

///|
fn ts_of_rec(rec : @v3.DanmakuRecord) -> @protobuf.Timestamp? {
  match rec.data {
    Some(d) => d.send_time
    None => None
  }
}

///|
/// 官方弹幕 ID：仅原生来源且 source_danmaku 非空时写出；否则空串（adapter 解析为空 = 无官方 ID）。
fn source_id(metas : Array[@v3.OriginMeta], origin : @v3.OriginRecord?) -> String {
  match origin {
    Some(o) =>
      match @dan_any.classify_origin(metas, o, @sem.HONGGUO_PLATFORM, "hongguo.json") {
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
/// 原生 item 的字段是否仍与标准语义一致（防下游编辑被旧 raw 覆盖）。
/// 逐字段核对：正文、时间、位置（App）、源 ID、send_time（App）。
fn raw_replay_ok(
  metas : Array[@v3.OriginMeta],
  env_kind : String,
  raw : Map[String, @jsonlib.Json],
  rec : @v3.DanmakuRecord,
  origin : @v3.OriginRecord?,
) -> Bool {
  if value_text_of(raw.get("content")) != @text.record_text(rec) &&
    value_text_of(nested_of(raw, ["common", "content"]).get("text")) != @text.record_text(rec) {
    return false
  }
  let time_field = if env_kind == "web" {
    value_text_of(raw.get("offset_time_ms"))
  } else {
    value_text_of(nested_of(raw, ["expand"]).get("offset_time"))
  }
  match position_ms(rec) {
    Some(ms) =>
      if time_field != @sem.fmt_ms(ms) {
        return false
      }
    None => if time_field != "" {
      return false
    }
  }
  if env_kind == "app" {
    match placement_rec(rec) {
      Some(p) =>
        match @sem.placement_to_position(p) {
          Some(n) =>
            if value_text_of(nested_of(raw, ["expand"]).get("danmaku_position_type")) != n.to_string() {
              return false
            }
          None => return false
        }
      None => ()
    }
    match ts_of_rec(rec) {
      Some(ts) =>
        if value_text_of(raw.get("create_timestamp")) != @sem.timestamp_to_unix_seconds(ts).to_string() {
          return false
        }
      None => ()
    }
  }
  let raw_sid = if env_kind == "web" {
    value_text_of(raw.get("id"))
  } else {
    value_text_of(raw.get("comment_id"))
  }
  if raw_sid != source_id(metas, origin) {
    return false
  }
  true
}

///|
fn value_text_of(v : @jsonlib.Json?) -> String {
  match v {
    Some(j) => value_text(j)
    None => ""
  }
}

///|
fn nested_of(map : Map[String, @jsonlib.Json], keys : Array[String]) -> Map[String, @jsonlib.Json] {
  let mut cur = map
  for key in keys {
    let next = match cur.get(key) {
      Some(@jsonlib.Json::Object(m)) => m
      _ => return Map([])
    }
    cur = next
  }
  cur
}

///|
/// 原生 item：以 raw 为底，逐字段核对一致才回放（编辑过的按语义重生成）。
fn native_item(
  metas : Array[@v3.OriginMeta],
  env_kind : String,
  rec : @v3.DanmakuRecord,
  origin : @v3.OriginRecord?,
  exts : Array[@v3.ExtensionPayload],
) -> @jsonlib.Json {
  let raw = raw_item_of(exts)
  if raw.length() > 0 && raw_replay_ok(metas, env_kind, raw, rec, origin) {
    return obj_of_map(raw)
  }
  // 语义重生成（raw 损坏或已被编辑）：以 raw 为底覆盖映射字段，其余未知键保留。
  let out = raw
  if env_kind == "web" {
    out["content"] = @jsonlib.Json::string(@text.record_text(rec))
    match position_ms(rec) {
      Some(ms) => out["offset_time_ms"] = @jsonlib.Json::string(@sem.fmt_ms(ms))
      None => ()
    }
    out["id"] = @jsonlib.Json::string(source_id(metas, origin))
  } else {
    let common = nested_of(out, ["common", "content"])
    if common.length() > 0 {
      common["text"] = @jsonlib.Json::string(@text.record_text(rec))
    } else {
      out["text"] = @jsonlib.Json::string(@text.record_text(rec))
    }
    let expand = nested_of(out, ["expand"])
    if expand.length() > 0 {
      match position_ms(rec) {
        Some(ms) => expand["offset_time"] = @jsonlib.Json::number(ms.to_double())
        None => ()
      }
      match placement_rec(rec) {
        Some(p) =>
          match @sem.placement_to_position(p) {
            Some(n) => expand["danmaku_position_type"] = @jsonlib.Json::number(n.to_double())
            None => ()
          }
        None => ()
      }
    }
    out["comment_id"] = @jsonlib.Json::string(source_id(metas, origin))
    match ts_of_rec(rec) {
      Some(ts) => out["create_timestamp"] = @jsonlib.Json::number(@sem.timestamp_to_unix_seconds(ts).to_double())
      None => ()
    }
  }
  obj_of_map(out)
}

///|
/// 跨格式 item：按官方键序重建（Web 4 键；App 最小 comment 形态）。
fn rebuilt_item(
  metas : Array[@v3.OriginMeta],
  env_kind : String,
  rec : @v3.DanmakuRecord,
  origin : @v3.OriginRecord?,
) -> @jsonlib.Json {
  let sid = source_id(metas, origin)
  if env_kind == "web" {
    let ms_num = match position_ms(rec) {
      Some(v) => v
      None => 0U
    }
    let ms = @sem.fmt_ms(ms_num)
    obj_of([
      ("offset_time", @jsonlib.Json::string((ms_num.to_int64() / 1000L).to_string())),
      ("offset_time_ms", @jsonlib.Json::string(ms)),
      ("id", @jsonlib.Json::string(sid)),
      ("content", @jsonlib.Json::string(@text.record_text(rec))),
    ])
  } else {
    let pos = match position_ms(rec) {
      Some(v) => v
      None => 0U
    }
    let position = match placement_rec(rec) {
      Some(p) =>
        match @sem.placement_to_position(p) {
          Some(n) => @jsonlib.Json::number(n.to_double())
          None => @jsonlib.Json::number(0.0)
        }
      None => @jsonlib.Json::number(0.0)
    }
    let expand = obj_of([
      ("offset_time", @jsonlib.Json::number(pos.to_double())),
      ("danmaku_position_type", position),
    ])
    let content = obj_of([("text", @jsonlib.Json::string(@text.record_text(rec)))])
    let common = obj_of([("content", content)])
    let pairs : Array[(String, @jsonlib.Json)] = [
      ("comment_id", @jsonlib.Json::string(sid)),
      ("common", common),
      ("expand", expand),
    ]
    match ts_of_rec(rec) {
      Some(ts) => pairs.push(("create_timestamp", @jsonlib.Json::number(@sem.timestamp_to_unix_seconds(ts).to_double())))
      None => ()
    }
    obj_of(pairs)
  }
}

///|
/// 导出单条记录为官方 item。
fn item_of(
  metas : Array[@v3.OriginMeta],
  env_kind : String,
  rec : @v3.DanmakuRecord,
  origin : @v3.OriginRecord?,
  policy : @adapter_api.ExportEmbedPolicy,
) -> @jsonlib.Json raise {
  let kind = @dan_any.classify_origin_opt(metas, origin,
    @sem.HONGGUO_PLATFORM,
    "hongguo.json",
  )
  let exts = match origin {
    Some(o) => o.extensions
    None => []
  }
  let base = if kind is @dan_any.OriginKind::Native && raw_item_of(exts).length() > 0 {
    native_item(metas, env_kind, rec, origin, exts)
  } else {
    rebuilt_item(metas, env_kind, rec, origin)
  }
  match base {
    @jsonlib.Json::Object(m) => {
      match @dan_any.resolve_carrier_action(origin, kind, policy, metas~) {
        @dan_any.CarrierAction::Omit => ()
        @dan_any.CarrierAction::Lossy =>
          m[@sem.HONGGUO_DAN_ANY_FIELD] = @jsonlib.Json::string(@sem.HONGGUO_LOSSY_FLAG)
        @dan_any.CarrierAction::Embed =>
          m[@sem.HONGGUO_DAN_ANY_FIELD] = @jsonlib.Json::string(@sem.encode_dan_any(rec))
      }
      obj_of_map(m)
    }
    _ => base
  }
}

///|
fn primary_origins_in_order(
  batch : @v3.DanmakuBundle,
  selected : Map[String, @v3.OriginRecord],
) -> Array[@v3.OriginRecord] {
  let out : Array[@v3.OriginRecord] = []
  for r in batch.records {
    match selected.get(r.id) {
      Some(o) => out.push(o)
      None => ()
    }
  }
  out
}

///|
fn unattached_origins_in_batch(
  batch : @v3.DanmakuBundle,
) -> Array[@v3.OriginRecord] {
  let attached : Map[String, Bool] = Map([])
  for link in batch.origin_links {
    for att in link.origins {
      attached[att.origin_id] = true
    }
  }
  let out : Array[@v3.OriginRecord] = []
  for o in batch.origins {
    if !attached.contains(o.id) {
      out.push(o)
    }
  }
  out
}

///|
/// 从选中主来源取 doc 扩展（无主来源时回退未挂载来源）
fn doc_from_batch(
  batch : @v3.DanmakuBundle,
  selected : Map[String, @v3.OriginRecord],
) -> Map[String, @jsonlib.Json] {
  let candidates = primary_origins_in_order(batch, selected)
  for o in unattached_origins_in_batch(batch) {
    candidates.push(o)
  }
  for o in candidates {
    let d = read_doc(o.extensions)
    if d.length() > 0 {
      return d
    }
  }
  Map([])
}

///|
/// 按原始键序重建 data 对象；条目数组放在原位。
fn build_data(
  data_extra : Map[String, @jsonlib.Json],
  order : Array[String],
  item_key : String,
  items : Array[@jsonlib.Json],
  doc : Map[String, @jsonlib.Json],
) -> @jsonlib.Json {
  let pairs : Array[(String, @jsonlib.Json)] = []
  let mut items_written = false
  for key in order {
    if key == item_key {
      pairs.push((key, @jsonlib.Json::array(items)))
      items_written = true
      continue
    }
    match data_extra.get(key) {
      Some(v) => pairs.push((key, v))
      None => ()
    }
  }
  let rest : Array[String] = []
  for key in data_extra.keys() {
    let mut known = false
    for k in order {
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
    match data_extra.get(key) {
      Some(v) => pairs.push((key, v))
      None => ()
    }
  }
  if order.length() > 0 {
    if !items_written {
      pairs.push((item_key, @jsonlib.Json::array(items)))
    }
    return obj_of(pairs)
  }
  // 无 doc（跨格式批次）：官方默认 data
  if doc_is_app(doc) {
    obj_of([
      ("data_list", @jsonlib.Json::array(items)),
      ("extra", obj_of([("next_query_danmaku_list_time", @jsonlib.Json::number(30000.0))])),
      ("common_list_info", obj_of([("cursor", @jsonlib.Json::string("")), ("has_more", @jsonlib.Json::boolean(false))])),
    ])
  } else {
    obj_of([
      ("items", @jsonlib.Json::array(items)),
      ("has_more", @jsonlib.Json::boolean(false)),
      ("next_query_time_ms", @jsonlib.Json::string("60000")),
      ("next_offset", @jsonlib.Json::number(0.0)),
    ])
  }
}

///|
fn doc_is_app(doc : Map[String, @jsonlib.Json]) -> Bool {
  match doc.get("envelope") {
    Some(@jsonlib.Json::String(s)) => s == "app"
    _ => false
  }
}

///|
/// 按原始键序重建根对象。
fn build_root(
  doc : Map[String, @jsonlib.Json],
  env_kind : String,
  data_json : @jsonlib.Json,
  strip_dan_any : Bool,
) -> @jsonlib.Json {
  let root_extra = doc_object(doc, "root_extra")
  let order = doc_root_order(doc)
  if order.length() == 0 {
    if env_kind == "app" {
      return obj_of([
        ("code", @jsonlib.Json::number(0.0)),
        ("message", @jsonlib.Json::string("success")),
        ("data", data_json),
      ])
    }
    return obj_of([
      ("isSuccess", @jsonlib.Json::boolean(true)),
      ("data", data_json),
    ])
  }
  let pairs : Array[(String, @jsonlib.Json)] = []
  let mut data_written = false
  for key in order {
    if key == "data" {
      pairs.push((key, data_json))
      data_written = true
      continue
    }
    if strip_dan_any && key == @sem.HONGGUO_DAN_ANY_FIELD {
      continue
    }
    match root_extra.get(key) {
      Some(v) => pairs.push((key, v))
      None => ()
    }
  }
  let rest : Array[String] = []
  for key in root_extra.keys() {
    let mut known = false
    for k in order {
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
    if strip_dan_any && key == @sem.HONGGUO_DAN_ANY_FIELD {
      continue
    }
    match root_extra.get(key) {
      Some(v) => pairs.push((key, v))
      None => ()
    }
  }
  if !data_written {
    pairs.push(("data", data_json))
  }
  obj_of(pairs)
}

///|
/// 红果短剧弹幕 JSON 导出转换器。
#derive(Eq)
pub struct HongguoJsonTransformer {
  embed : @adapter_api.ExportEmbedPolicy
}

///|
pub fn HongguoJsonTransformer::new() -> Self {
  { embed: @adapter_api.ExportEmbedPolicy::Embed }
}

///|
pub fn HongguoJsonTransformer::with_options(
  embed : @adapter_api.ExportEmbedPolicy,
) -> Self {
  { embed, }
}

///|
pub impl @adapter_api.DanmakuTransformer for HongguoJsonTransformer with fn info(
  self,
) -> @adapter_api.AdapterInfo {
  ignore(self)
  {
    id: "dan_any.transformer.hongguo-json",
    version: HONGGUO_ADAPTER_VERSION,
    platform: "hongguo", carrier: "json", format_version: None, source: None,
  }
}

///|
///|
/// 分片导出会话：状态由闭包捕获（游标 + 原始循环的局部变量），每片最多处理 budget 条记录。
pub struct HongguoJsonExportSession {
  step_fn : (Int) -> @adapter_api.ExportStep raise
}

///|
pub fn HongguoJsonExportSession::new_with_state(
  t : HongguoJsonTransformer,
  batch : @v3.DanmakuBundle,
  policy : @adapter_api.ExportEmbedPolicy,
) -> HongguoJsonExportSession raise {

  ignore(t)
  let origin_by_record = @dan_any.select_primary_origins(
    batch,
    @sem.HONGGUO_PLATFORM,
    "hongguo.json",
  )
  let primary_origins = primary_origins_in_order(batch, origin_by_record)
  let doc = doc_from_batch(batch, origin_by_record)
  let env_kind = match doc_envelope(doc) {
    "app" => "app"
    _ => "web"
  }
  let item_key = if env_kind == "app" { "data_list" } else { "items" }
  let ordinal_map : Map[String, Int] = Map([])
  for l in batch.origin_links {
    match l.origins {
      [] => ()
      first =>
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
  let skipped : Array[(Int, @jsonlib.Json)] = []
  let seen_primary : Map[String, Bool] = Map([])
  for o in primary_origins {
    if !seen_primary.contains(o.id) {
      seen_primary[o.id] = true
      for s in read_skipped(o.extensions) {
        skipped.push(s)
      }
    }
  }
  if skipped.length() == 0 {
    for o in unattached_origins_in_batch(batch) {
      for s in read_skipped(o.extensions) {
        skipped.push(s)
      }
    }
  }
  let by_index : Map[Int, @jsonlib.Json] = Map([])
  let mut max_index = -1
  let skipped_trailing : Array[@jsonlib.Json] = []
  for (i, item) in skipped {
    if by_index.contains(i) {
      skipped_trailing.push(item)
    } else {
      by_index[i] = item
    }
    if i > max_index {
      max_index = i
    }
  }
  let trailing : Array[@jsonlib.Json] = []
  let total = batch.records.length()
  let mut cursor = 0
  let finish = fn() -> Bytes raise {

  let item_json : Array[@jsonlib.Json] = []
  let mut i = 0
  while i <= max_index {
    match by_index.get(i) {
      Some(item) => item_json.push(item)
      None => ()
    }
    i = i + 1
  }
  for item in trailing {
    item_json.push(item)
  }
  for item in skipped_trailing {
    item_json.push(item)
  }
  // App：data_list 元素需要把 doc 里保存的非 comment 键合回
  let final_items = if env_kind == "app" {
    let extras = doc_data_list_extras(doc)
    let out : Array[@jsonlib.Json] = []
    let mut idx = 0
    while idx < item_json.length() {
      let item = item_json[idx]
      if idx < extras.length() {
        match extras[idx] {
          @jsonlib.Json::Object(em) =>
            match (em.get("extra"), em.get("order")) {
              (Some(@jsonlib.Json::Object(extra)), Some(@jsonlib.Json::Array(order))) => {
                let pairs : Array[(String, @jsonlib.Json)] = []
                for k in order {
                  match k {
                    @jsonlib.Json::String(key) =>
                      if key == "comment" {
                        pairs.push((key, item))
                      } else {
                        match extra.get(key) {
                          Some(v) => pairs.push((key, v))
                          None => ()
                        }
                      }
                    _ => ()
                  }
                }
                out.push(obj_of(pairs))
              }
              _ => out.push(obj_of([("comment", item)]))
            }
          _ => out.push(obj_of([("comment", item)]))
        }
      } else {
        out.push(obj_of([("comment", item)]))
      }
      idx += 1
    }
    out
  } else {
    item_json
  }
  let data = build_data(doc_object(doc, "data_extra"), doc_data_order(doc), item_key, final_items, doc)
  let root = build_root(doc, env_kind, data, policy is @adapter_api.ExportEmbedPolicy::Pure)
  utf8(root.stringify())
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
    let origin : @v3.OriginRecord? = origin_by_record.get(rec.id)
    let item = item_of(batch.origin_metas, env_kind, rec, origin, policy)
    match ordinal_map.get(rec.id) {
      Some(i) => {
        if by_index.contains(i) {
          trailing.push(item)
        } else {
          by_index[i] = item
        }
        if i > max_index {
          max_index = i
        }
      }
      None => trailing.push(item)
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
pub fn HongguoJsonExportSession::step(
  self : HongguoJsonExportSession,
  budget : Int,
) -> @adapter_api.ExportStep raise {
  (self.step_fn)(budget)
}

///|
pub fn HongguoJsonExportSession::new(t : HongguoJsonTransformer, batch : @v3.DanmakuBundle) -> HongguoJsonExportSession raise {
  HongguoJsonExportSession::new_with_state(t, batch, t.embed)
}

pub impl @adapter_api.DanmakuTransformer for HongguoJsonTransformer with fn export_bytes(
  self,
  batch : @v3.DanmakuBundle,
) -> Bytes raise {
  HongguoJsonTransformer::export_with_policy(self, batch, self.embed)
}

///|
/// 指定策略导出（Lossy 用于"强制有损"路径）
pub fn HongguoJsonTransformer::export_with_policy(
  self : HongguoJsonTransformer,
  batch : @v3.DanmakuBundle,
  policy : @adapter_api.ExportEmbedPolicy,
) -> Bytes raise {
  export_with_policy(self, batch, policy)
}

///|
fn export_with_policy(
  t : HongguoJsonTransformer,
  batch : @v3.DanmakuBundle,
  policy : @adapter_api.ExportEmbedPolicy,
) -> Bytes raise {
  let session = HongguoJsonExportSession::new_with_state(t, batch, policy)
  match session.step(0) {
    @adapter_api.ExportStep::Done(bytes) => bytes
    @adapter_api.ExportStep::Running(_, _) => Bytes::make(0, b'\x00')
  }}

///|
/// 未使用参数哨兵（media_id 由调用方注入，导出不强制使用）

///|
pub fn HongguoJsonExportSession::new_with_config(
  t : HongguoJsonTransformer,
  batch : @v3.DanmakuBundle,
  config : Bytes,
) -> HongguoJsonExportSession raise {
  let policy_opt = @adapter_api.decode_embed_policy_export_option(
    @adapter_api.DanmakuTransformer::info(t).id,
    config,
  )
  let policy = match policy_opt {
    Some(p) => p
    None => t.embed
  }
  HongguoJsonExportSession::new_with_state(t, batch, policy)
}

///|
pub impl @adapter_api.DanmakuTransformer for HongguoJsonTransformer with fn export_bytes_with_config(
  self,
  batch : @v3.DanmakuBundle,
  config : Bytes,
) -> Bytes raise {
  let session = HongguoJsonExportSession::new_with_config(self, batch, config)
  match session.step(0) {
    @adapter_api.ExportStep::Done(bytes) => bytes
    @adapter_api.ExportStep::Running(_, _) => Bytes::make(0, b'\x00')
  }
}
