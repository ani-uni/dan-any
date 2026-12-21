// 搜狐视频弹幕 JSON 导出转换器。
//
// 原形态：
// - 完整响应 `{msg,ver,status,info:{vid,pct,tt,dfopt,comments,...}}`（默认）
// - info-only `{vid,pct,tt,dfopt,comments,...}`
// 导入时 doc 扩展记录原形态与原始键序，导出按原键序重建。
//
// 三条路由：
// 1. 带 sohu 来源且非内嵌还原标记 → 原生 item 原样回放（raw 优先）
// 2. 内嵌还原标记 / 无来源 / 跨格式来源 → Embed 内嵌 hex(DanmakuRecord)
// 3. 升级产物有损 / Lossy 模式 → 写 "lossy"，重导入抛 LossyReimportRejected

///|
fn color_decimal(rec : @v3.DanmakuRecord) -> String? {
  match rec.data {
    Some(d) =>
      match d.appearance {
        Some(a) =>
          match a.font {
            Some(f) =>
              match f.color_argb {
                Some(argb) => Some(@sem.rgb_to_decimal(@sem.rgb_of(argb)))
                None => None
              }
            None => None
          }
        None => None
      }
    None => None
  }
}

///|
fn position_seconds(rec : @v3.DanmakuRecord) -> Int64 {
  match rec.data {
    Some(d) =>
      match d.time {
        Some(t) => @sem.position_ms_to_seconds_rounded(t.position_ms)
        None => 0L
      }
    None => 0L
  }
}

///|
fn author_id(rec : @v3.DanmakuRecord) -> String {
  match rec.data {
    Some(d) =>
      match d.author {
        Some(a) =>
          match a.id {
            Some(id) => id.id
            None => ""
          }
        None => ""
      }
    None => ""
  }
}

///|
fn send_time_of(rec : @v3.DanmakuRecord) -> @protobuf.Timestamp? {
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
      match @dan_any.classify_origin(metas, o, @sem.SOHU_PLATFORM, "sohu.json") {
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
fn num_int(v : Int64) -> @jsonlib.Json {
  @jsonlib.Json::number(v.to_double())
}

///|
fn num_of_ts(ts : @protobuf.Timestamp) -> @jsonlib.Json {
  @jsonlib.Json::number(ts.seconds.to_double() + ts.nanos.to_double() / 1000000000.0)
}

///|
fn num_from_decimal(raw : String) -> @jsonlib.Json {
  match @sem.decimal_seconds_to_timestamp(raw) {
    Some(ts) => num_of_ts(ts)
    None => @jsonlib.Json::number(0.0)
  }
}

///|
/// 媒体标识：官方 vid 是数字；非纯数字时保留字符串。
fn vid_json(media_id : String) -> @jsonlib.Json {
  match @sem.parse_int64_str(media_id) {
    Some(v) => num_int(v)
    None => @jsonlib.Json::string(media_id)
  }
}

///|
/// signals 里的整数原值（缺失/非数字 → 默认）

///|
fn signal_json(exts : Array[@v3.ExtensionPayload], key : String) -> @jsonlib.Json {
  match ext_value(exts, @sem.SOHU_EXT_SIGNALS, key) {
    Some(v) => v
    None => num_int(0L)
  }
}

///|
fn author_text(exts : Array[@v3.ExtensionPayload], key : String) -> String {
  match ext_value(exts, @sem.SOHU_EXT_AUTHOR, key) {
    Some(@jsonlib.Json::String(s)) => s
    _ => ""
  }
}

///|
/// 原生导出的 `i`：raw 原值优先（保留字符串/数字形态）
fn id_json(
  metas : Array[@v3.OriginMeta],
  exts : Array[@v3.ExtensionPayload],
  origin : @v3.OriginRecord?,
) -> @jsonlib.Json {
  let sid = source_id(metas, origin)
  match ext_value(exts, @sem.SOHU_EXT_RAW, "i") {
    Some(v) =>
      if value_text(v) == sid {
        v
      } else {
        @jsonlib.Json::string(sid)
      }
    None => @jsonlib.Json::string(sid)
  }
}

///|
/// 原生导出的 `uid`：raw 原值优先（保留字符串/数字形态）
fn uid_json(
  exts : Array[@v3.ExtensionPayload],
  rec : @v3.DanmakuRecord,
) -> @jsonlib.Json? {
  let uid = author_id(rec)
  match ext_value(exts, @sem.SOHU_EXT_RAW, "uid") {
    Some(v) =>
      if value_text(v) == uid {
        Some(v)
      } else if uid == "" {
        None
      } else {
        Some(@jsonlib.Json::string(uid))
      }
    None => if uid == "" { None } else { Some(@jsonlib.Json::string(uid)) }
  }
}

///|
/// `t` 原值：原生记录优先 raw；跨格式按官方默认重建。
fn t_json(
  rec : @v3.DanmakuRecord,
  exts : Array[@v3.ExtensionPayload],
  default_color : String,
  is_native : Bool,
) -> @jsonlib.Json {
  if is_native {
    match ext_value(exts, @sem.SOHU_EXT_RAW, "t") {
      Some(v) => return v
      None => return @jsonlib.Json::string("df")
    }
  }
  match color_decimal(rec) {
    Some(c) =>
      if c == default_color {
        @jsonlib.Json::string("df")
      } else {
        obj_of([
          ("c", @jsonlib.Json::string(c)),
          ("s", @jsonlib.Json::string(@sem.SOHU_DEFAULT_SIZE)),
          ("m", @jsonlib.Json::string(@sem.SOHU_DEFAULT_MODE)),
          ("p", @jsonlib.Json::string(@sem.SOHU_DEFAULT_PLACE)),
          ("l", @jsonlib.Json::string(@sem.SOHU_DEFAULT_LINE)),
        ])
      }
    None => @jsonlib.Json::string("df")
  }
}

///|
/// 原生导出的 created：raw 优先；缺失时由 send_time 重建。
fn created_json(
  rec : @v3.DanmakuRecord,
  exts : Array[@v3.ExtensionPayload],
  is_native : Bool,
) -> @jsonlib.Json {
  if is_native {
    match ext_value(exts, @sem.SOHU_EXT_RAW, "created") {
      Some(v) => return v
      None => ()
    }
  }
  match send_time_of(rec) {
    Some(ts) => @jsonlib.Json::string(@sem.timestamp_to_decimal_seconds(ts))
    None => @jsonlib.Json::string("0.000")
  }
}

///|
/// 原生导出的 dd：raw 优先；缺失时与 created 同值。
fn dd_json(
  rec : @v3.DanmakuRecord,
  exts : Array[@v3.ExtensionPayload],
  is_native : Bool,
) -> @jsonlib.Json {
  if is_native {
    match ext_value(exts, @sem.SOHU_EXT_RAW, "dd") {
      Some(v) => return v
      None => ()
    }
  }
  match ext_value(exts, @sem.SOHU_EXT_RAW, "created") {
    Some(@jsonlib.Json::String(s)) => num_from_decimal(s)
    _ =>
      match send_time_of(rec) {
        Some(ts) => num_of_ts(ts)
        None => @jsonlib.Json::number(0.0)
      }
  }
}

///|
/// 原生 item：以 raw 为底，按记录覆盖 c/v/i/uid；其它键（含 t/created/dd）保留原值。
fn native_item(
  metas : Array[@v3.OriginMeta],
  rec : @v3.DanmakuRecord,
  origin : @v3.OriginRecord?,
  exts : Array[@v3.ExtensionPayload],
) -> @jsonlib.Json {
  let out = raw_item_of(exts)
  out["c"] = @jsonlib.Json::string(@text.record_text(rec))
  // v：记录有标准时间才覆盖；raw 里非法/缺失的 v 原样保留（不把“超界”改写成 0）
  let has_time = match rec.data {
    Some(d) =>
      match d.time {
        Some(_) => true
        None => false
      }
    None => false
  }
  if has_time {
    out["v"] = num_int(position_seconds(rec))
  }
  // i 是身份锚点：仅原生来源且有官方 ID 时写出；无官方 ID 写空串，不把本地记录 id 当平台 ID
  out["i"] = id_json(metas, exts, origin)
  // uid：raw 原值优先（保留空串/非字符串/数字形态）；raw 缺失且无作者时不补
  match uid_json(exts, rec) {
    Some(v) => out["uid"] = v
    None => ()
  }
  // t/created/dd 不补：raw 缺失就保持缺失，原生导出不伪造 key
  obj_of_map(out)
}

///|
/// 跨格式 item：按官方 15 键顺序重建。
fn rebuilt_item(
  metas : Array[@v3.OriginMeta],
  rec : @v3.DanmakuRecord,
  origin : @v3.OriginRecord?,
  exts : Array[@v3.ExtensionPayload],
  default_color : String,
  is_native : Bool,
) -> @jsonlib.Json {
  let created = created_json(rec, exts, is_native)
  let created_text = match created {
    @jsonlib.Json::String(s) => s
    _ => "0.000"
  }
  let dd = dd_json(rec, exts, is_native)
  let uid = author_id(rec)
  let sid = source_id(metas, origin)
  obj_of([
    ("dd", dd),
    ("uid", @jsonlib.Json::string(uid)),
    ("c", @jsonlib.Json::string(@text.record_text(rec))),
    ("star", signal_json(exts, "star")),
    ("t", t_json(rec, exts, default_color, is_native)),
    ("v", num_int(position_seconds(rec))),
    ("created", @jsonlib.Json::string(created_text)),
    ("name", @jsonlib.Json::string(author_text(exts, "name"))),
    ("i", @jsonlib.Json::string(sid)),
    ("photo", @jsonlib.Json::string(author_text(exts, "photo"))),
    ("fcount", signal_json(exts, "fcount")),
    ("roleType", signal_json(exts, "roleType")),
    ("roleId", signal_json(exts, "roleId")),
    ("userVip", signal_json(exts, "userVip")),
    ("type", signal_json(exts, "type")),
  ])
}

///|
/// 导出单条记录为官方 item。
fn item_of(
  metas : Array[@v3.OriginMeta],
  rec : @v3.DanmakuRecord,
  origin : @v3.OriginRecord?,
  policy : @adapter_api.ExportEmbedPolicy,
  default_color : String,
) -> @jsonlib.Json raise {
  let kind = @dan_any.classify_origin_opt(metas, origin,
    @sem.SOHU_PLATFORM,
    "sohu.json",
  )
  let is_native = kind is @dan_any.OriginKind::Native
  let exts = match origin {
    Some(o) => o.extensions
    None => []
  }
  // 原生 origin 但 raw 缺失/损坏时退回官方 15 键重建（不让半截 item 流出去）
  let base = if is_native && raw_item_of(exts).length() > 0 {
    native_item(metas, rec, origin, exts)
  } else {
    rebuilt_item(metas, rec, origin, exts, default_color, is_native)
  }
  match base {
    @jsonlib.Json::Object(m) => {
      match @dan_any.resolve_carrier_action(origin, kind, policy, metas~) {
        @dan_any.CarrierAction::Omit => ()
        @dan_any.CarrierAction::Lossy =>
          m[@sem.SOHU_DAN_ANY_FIELD] = @jsonlib.Json::string(@sem.SOHU_LOSSY_FLAG)
        @dan_any.CarrierAction::Embed =>
          m[@sem.SOHU_DAN_ANY_FIELD] = @jsonlib.Json::string(
            @sem.encode_dan_any(rec),
          )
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
fn default_dfopt() -> @jsonlib.Json {
  obj_of([
    ("c", @jsonlib.Json::string(@sem.SOHU_DEFAULT_COLOR)),
    ("s", @jsonlib.Json::string(@sem.SOHU_DEFAULT_SIZE)),
    ("m", @jsonlib.Json::string(@sem.SOHU_DEFAULT_MODE)),
    ("p", @jsonlib.Json::string(@sem.SOHU_DEFAULT_PLACE)),
    ("l", @jsonlib.Json::string(@sem.SOHU_DEFAULT_LINE)),
  ])
}

///|
/// 按原始键序重建 info 对象；`comments` 位置放条目数组。
fn build_info(
  info_extra : Map[String, @jsonlib.Json],
  order : Array[String],
  items : Array[@jsonlib.Json],
  media_id : String,
  strip_dan_any : Bool,
) -> @jsonlib.Json {
  let pairs : Array[(String, @jsonlib.Json)] = []
  let mut comments_written = false
  for key in order {
    if key == "comments" {
      pairs.push((key, @jsonlib.Json::array(items)))
      comments_written = true
      continue
    }
    if strip_dan_any && key == @sem.SOHU_DAN_ANY_FIELD {
      continue
    }
    match info_extra.get(key) {
      Some(v) => pairs.push((key, v))
      None => ()
    }
  }
  // info_extra 里不在 order 的键，按键名字典序追加
  let rest : Array[String] = []
  for key in info_extra.keys() {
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
    if strip_dan_any && key == @sem.SOHU_DAN_ANY_FIELD {
      continue
    }
    match info_extra.get(key) {
      Some(v) => pairs.push((key, v))
      None => ()
    }
  }
  if order.length() > 0 {
    if !comments_written && items.length() > 0 {
      pairs.push(("comments", @jsonlib.Json::array(items)))
    }
    return obj_of(pairs)
  }
  // 无 doc（跨格式批次）：官方默认 info
  let defaults : Array[(String, @jsonlib.Json)] = [
    ("vid", vid_json(media_id)),
    ("pct", num_int(2L)),
    ("tt", num_int(items.length().to_int64())),
    ("dfopt", default_dfopt()),
    ("comments", @jsonlib.Json::array(items)),
    ("dfd", @jsonlib.Json::number(0.0)),
    ("pg", @jsonlib.Json::boolean(false)),
    ("dg", @jsonlib.Json::string("db")),
    ("th", num_int(0L)),
    ("count", num_int(0L)),
    ("time_interval", num_int(5L)),
    ("begin", num_int(0L)),
    ("end", num_int(0L)),
  ]
  obj_of(defaults)
}

///|
/// 按原始键序重建完整响应根对象。
fn build_root(
  doc : Map[String, @jsonlib.Json],
  info_json : @jsonlib.Json,
  strip_dan_any : Bool,
) -> @jsonlib.Json {
  let root_extra = doc_object(doc, "root_extra")
  let order = doc_root_order(doc)
  if order.length() == 0 {
    return obj_of([
      ("msg", @jsonlib.Json::string("ok")),
      ("ver", @jsonlib.Json::string("201707")),
      ("status", num_int(1L)),
      ("info", info_json),
    ])
  }
  let pairs : Array[(String, @jsonlib.Json)] = []
  let mut info_written = false
  for key in order {
    if key == "info" {
      pairs.push((key, info_json))
      info_written = true
      continue
    }
    if strip_dan_any && key == @sem.SOHU_DAN_ANY_FIELD {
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
    if strip_dan_any && key == @sem.SOHU_DAN_ANY_FIELD {
      continue
    }
    match root_extra.get(key) {
      Some(v) => pairs.push((key, v))
      None => ()
    }
  }
  if !info_written {
    pairs.push(("info", info_json))
  }
  obj_of(pairs)
}

///|
///|
/// sohu json 弹幕导出转换器。
#derive(Eq)
pub struct SohuJsonTransformer {
  embed : @adapter_api.ExportEmbedPolicy
}

///|
pub fn SohuJsonTransformer::new() -> Self {
  { embed: @adapter_api.ExportEmbedPolicy::Embed }
}

///|
pub fn SohuJsonTransformer::with_options(
  embed : @adapter_api.ExportEmbedPolicy,
) -> Self {
  { embed, }
}

///|
pub impl @adapter_api.DanmakuTransformer for SohuJsonTransformer with fn info(
  self,
) -> @adapter_api.AdapterInfo {
  ignore(self)
  {
    id: "dan_any.transformer.sohu-json",
    version: SOHU_ADAPTER_VERSION,
    platform: "sohu", carrier: "json", format_version: None, source: None,
  }
}

///|
///|
/// 分片导出会话：状态由闭包捕获（游标 + 原始循环的局部变量），每片最多处理 budget 条记录。
pub struct SohuJsonExportSession {
  step_fn : (Int) -> @adapter_api.ExportStep raise
}

///|
pub fn SohuJsonExportSession::new_with_state(
  t : SohuJsonTransformer,
  batch : @v3.DanmakuBundle,
) -> SohuJsonExportSession raise {

  let origin_by_record = @dan_any.select_primary_origins(
    batch,
    @sem.SOHU_PLATFORM,
    "sohu.json",
  )
  let primary_origins = primary_origins_in_order(batch, origin_by_record)
  let extraction_origins : Array[@v3.OriginRecord] = []
  for o in primary_origins {
    extraction_origins.push(o)
  }
  for o in unattached_origins_in_batch(batch) {
    extraction_origins.push(o)
  }
  // 媒体标识取来源记录（Transformer 无适配器配置；与导入侧 with_media_id 同源）。
  let mut media_id = ""
  for o in extraction_origins {
    match @json_ext.origin_source_media(batch.origin_metas, o) {
      Some(m) => if media_id == "" && m.media_id != "" { media_id = m.media_id }
      None => ()
    }
  }
  let doc = doc_from_batch(batch, origin_by_record)
  let default_color = match doc_dfopt_color(doc) {
    Some(c) => c
    None => @sem.SOHU_DEFAULT_COLOR
  }
  let ordinal_map : Map[String, Int] = Map([])
  for l in batch.origin_links {
    match origin_by_record.get(l.record_id) {
      Some(primary) => {
        for att in l.origins {
          if att.origin_id == primary.id {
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
      }
      None => ()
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
    // 多分片合并时 Ordinal 会从 0 重新开始；冲突条目保留到尾部，绝不静默丢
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
  let info_extra = doc_object(doc, "info_extra")
  let info_order = doc_info_order(doc)
  let strip = t.embed == @adapter_api.ExportEmbedPolicy::Pure
  let info = build_info(info_extra, info_order, item_json, media_id, strip)
  let root = if doc_envelope(doc) == "info" {
    info
  } else {
    build_root(doc, info, strip)
  }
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
    let item = item_of(batch.origin_metas, rec, origin, t.embed, default_color)
    match ordinal_map.get(rec.id) {
      Some(i) => {
        // 多分片合并时 Ordinal 冲突：后来者追加到尾部，绝不静默丢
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
pub fn SohuJsonExportSession::step(
  self : SohuJsonExportSession,
  budget : Int,
) -> @adapter_api.ExportStep raise {
  (self.step_fn)(budget)
}

///|
pub fn SohuJsonExportSession::new(t : SohuJsonTransformer, batch : @v3.DanmakuBundle) -> SohuJsonExportSession raise {
  SohuJsonExportSession::new_with_state(t, batch)
}

pub impl @adapter_api.DanmakuTransformer for SohuJsonTransformer with fn export_bytes(
  self,
  batch : @v3.DanmakuBundle,
) -> Bytes raise {
  export_batch(self, batch)
}

///|
/// 指定策略导出（Lossy 用于“强制有损”路径）
pub fn SohuJsonTransformer::export_with_policy(
  self : SohuJsonTransformer,
  batch : @v3.DanmakuBundle,
  policy : @adapter_api.ExportEmbedPolicy,
) -> Bytes raise {
  ignore(self)
  export_batch(SohuJsonTransformer::with_options(policy), batch)
}

///|
/// 文档里的响应级默认色（info.dfopt.c）；缺失/空串 → None
fn doc_dfopt_color(doc : Map[String, @jsonlib.Json]) -> String? {
  let info = doc_object(doc, "info_extra")
  match info.get("dfopt") {
    Some(@jsonlib.Json::Object(d)) =>
      match jstr_opt(d, "c") {
        Some(c) => if c.trim() == "" { None } else { Some(c) }
        None => None
      }
    _ => None
  }
}

///|
fn export_batch(
  t : SohuJsonTransformer,
  batch : @v3.DanmakuBundle,
) -> Bytes raise {
  let session = SohuJsonExportSession::new(t, batch)
  match session.step(0) {
    @adapter_api.ExportStep::Done(bytes) => bytes
    @adapter_api.ExportStep::Running(_, _) => Bytes::make(0, b'\x00')
  }
}

///|
pub fn SohuJsonExportSession::new_with_config(
  t : SohuJsonTransformer,
  batch : @v3.DanmakuBundle,
  config : Bytes,
) -> SohuJsonExportSession raise {
  let policy = @adapter_api.decode_embed_policy_export_option(
    @adapter_api.DanmakuTransformer::info(t).id,
    config,
  )
  let effective = match policy {
    Some(p) => SohuJsonTransformer::with_options(p)
    None => t
  }
  SohuJsonExportSession::new(effective, batch)
}

///|
pub impl @adapter_api.DanmakuTransformer for SohuJsonTransformer with fn export_bytes_with_config(
  self,
  batch : @v3.DanmakuBundle,
  config : Bytes,
) -> Bytes raise {
  let session = SohuJsonExportSession::new_with_config(self, batch, config)
  match session.step(0) {
    @adapter_api.ExportStep::Done(bytes) => bytes
    @adapter_api.ExportStep::Running(_, _) => Bytes::make(0, b'\x00')
  }
}
