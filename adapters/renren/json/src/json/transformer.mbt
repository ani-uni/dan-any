// 人人视频弹幕 JSON 导出转换器。
//
// 原形态：
// - 静态 CDN 根级裸数组 `[{d,p,a,e}, ...]`（默认导出形态）
// - 动态 `{requestId,code,msg,recordsTotal,data:{danmuList,guide}}`
// 导入动态 envelope 时 doc 扩展记录原形态，导出会重建动态包装；否则导出静态数组。
//
// 三条路由：
// 1. 带 renren 来源且非内嵌还原标记 → 直接还原（原生 p 原串优先）
// 2. 内嵌还原标记 / 无来源 / 跨格式来源 → Embed 内嵌 hex(DanmakuRecord)
// 3. 升级产物有损 / Lossy 模式 → 写 "lossy"，重导入抛 LossyReimportRejected

///|
fn ext_str(exts : Array[@v3.ExtensionPayload], key : String) -> String? {
  match find_in_payloads(exts, key) {
    Some(@jsonlib.Json::String(s)) => Some(s)
    _ => None
  }
}

///|
fn ext_default(exts : Array[@v3.ExtensionPayload], key : String, fallback : String) -> String {
  match ext_str(exts, key) {
    Some(s) => s
    None => fallback
  }
}

///|
fn color_decimal(rec : @v3.DanmakuRecord) -> String {
  match rec.data {
    Some(d) =>
      match d.appearance {
        Some(a) =>
          match a.font {
            Some(f) =>
              match f.color_argb {
                Some(argb) => @sem.rgb_to_decimal(@sem.rgb_of(argb))
                None => @sem.RENREN_DEFAULT_COLOR
              }
            None => @sem.RENREN_DEFAULT_COLOR
          }
        None => @sem.RENREN_DEFAULT_COLOR
      }
    None => @sem.RENREN_DEFAULT_COLOR
  }
}

///|
fn position_seconds(rec : @v3.DanmakuRecord) -> String {
  match rec.data {
    Some(d) =>
      match d.time {
        Some(t) => @sem.position_ms_to_seconds(t.position_ms)
        None => "0.000"
      }
    None => "0.000"
  }
}

///|
fn create_time(rec : @v3.DanmakuRecord) -> String {
  match rec.data {
    Some(d) =>
      match d.send_time {
        Some(ts) => @sem.timestamp_to_create_time(ts)
        None => "0"
      }
    None => "0"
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
/// 官方弹幕 ID：仅原生来源且 source_danmaku 非空时写出；否则空串（adapter 解析为空 = 无官方 ID）。
fn source_id(metas : Array[@v3.OriginMeta], origin : @v3.OriginRecord?) -> String {
  match origin {
    Some(o) =>
      match @dan_any.classify_origin(metas, o, @sem.RENREN_PLATFORM, "renren.json") {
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
/// 非原生记录按官方 11 段格式重建 p。
/// 默认值取当前官方样本观察值（type=1/fontSize=25/颜色白色/fixedType=0/
/// level=0/style=0/likeCount=0）；跨格式语义无法表达的部分由 dan_any 内嵌保留。
fn build_p(
  metas : Array[@v3.OriginMeta],
  rec : @v3.DanmakuRecord,
  exts : Array[@v3.ExtensionPayload],
  origin : @v3.OriginRecord?,
) -> String {
  let parts : Array[String] = [
    position_seconds(rec),
    ext_default(exts, "type", @sem.RENREN_DEFAULT_TYPE),
    ext_default(exts, "font_size", @sem.RENREN_DEFAULT_FONT_SIZE),
    color_decimal(rec),
    create_time(rec),
    ext_default(exts, "fixed_type", @sem.RENREN_DEFAULT_FIXED_TYPE),
    author_id(rec),
    source_id(metas, origin),
    ext_default(exts, "level", @sem.RENREN_DEFAULT_LEVEL),
    ext_default(exts, "style", @sem.RENREN_DEFAULT_STYLE),
    ext_default(exts, "like_count", @sem.RENREN_DEFAULT_LIKE_COUNT),
  ]
  @sem.join_p(parts)
}

///|
/// 原生 p 是否仍与标准语义一致（防下游编辑被旧 raw 覆盖）。
/// 逐字段核对 p[0] 时间 / p[3] 颜色 / p[4] 发送时间 / p[6] 作者 / p[7] 源 ID。
fn p_replay_ok(
  metas : Array[@v3.OriginMeta],
  raw_p : @jsonlib.Json,
  rec : @v3.DanmakuRecord,
  origin : @v3.OriginRecord?,
) -> Bool {
  let p = match raw_p {
    @jsonlib.Json::String(s) => s
    _ => return false
  }
  let fields = @sem.fields_of(p)
  // 畸形/短 p 属于原始证据：保持原样回放（不重建），不做编辑一致性判断
  if fields.parts.length() != 11 {
    return true
  }
  if fields.seconds != position_seconds(rec) ||
    fields.color != color_decimal(rec) ||
    fields.create_time != create_time(rec) ||
    fields.author_id != author_id(rec) ||
    fields.danmu_id != source_id(metas, origin) {
    return false
  }
  true
}

///|
/// 导出单条记录为 `{d,p,a,e}` 对象（键序对齐官方样本）。
fn item_of(
  metas : Array[@v3.OriginMeta],
  rec : @v3.DanmakuRecord,
  origin : @v3.OriginRecord?,
  policy : @adapter_api.ExportEmbedPolicy,
) -> Array[(String, @jsonlib.Json)] raise {
  let kind = @dan_any.classify_origin_opt(metas, origin,
    @sem.RENREN_PLATFORM,
    "renren.json",
  )
  let is_native = kind is @dan_any.OriginKind::Native
  let exts = match origin {
    Some(o) => o.extensions
    None => []
  }
  let out : Array[(String, @jsonlib.Json)] = []
  // d
  out.push(("d", @jsonlib.Json::string(@text.record_text(rec))))
  // p：原生记录优先整段原值（保留字符串/畸形形态与缺失）；非原生重建 11 段
  if is_native {
    match ext_value(exts, @sem.RENREN_EXT_RAW, "p") {
      // 编辑过的标准字段必须重生成 p（否则旧 raw 覆盖编辑）
      // 非字符串 p 是畸形原始证据：原样回放
      Some(v) if !(v is @jsonlib.Json::String(_)) => out.push(("p", v))
      Some(v) =>
        if p_replay_ok(metas, v, rec, origin) {
          out.push(("p", v))
        } else {
          out.push(("p", @jsonlib.Json::string(build_p(metas, rec, exts, origin))))
        }
      None => ()
    }
  } else {
    out.push(("p", @jsonlib.Json::string(build_p(metas, rec, exts, origin))))
  }
  // a/e：原生记录原值优先（含空串/畸形形态/缺失）；跨格式写官方空串
  if is_native {
    match ext_value(exts, @sem.RENREN_EXT_AUTHOR, "avatar") {
      Some(v) => out.push(("a", v))
      None =>
        match ext_value(exts, @sem.RENREN_EXT_RAW, "a") {
          Some(v) => out.push(("a", v))
          None => ()
        }
    }
    match ext_value(exts, @sem.RENREN_EXT_RAW, "e") {
      Some(v) => out.push(("e", v))
      None => ()
    }
  } else {
    out.push(("a", @jsonlib.Json::string("")))
    out.push(("e", @jsonlib.Json::string("")))
  }
  // 未建模的额外顶层键原样回放（p/a/e/d 已处理，跳过）
  for pt in [@sem.RENREN_EXT_RAW] {
    for (k, v) in payload_of(exts, pt) {
      if k == "p" || k == "e" || k == "a" || k == "d" || k == @sem.RENREN_DAN_ANY_FIELD {
        continue
      }
      if !pair_contains(out, k) {
        out.push((k, v))
      }
    }
  }
  // 载体标记
  match @dan_any.resolve_carrier_action(origin, kind, policy, metas~) {
    @dan_any.CarrierAction::Omit => ()
    @dan_any.CarrierAction::Lossy =>
      out.push(
        (
          @sem.RENREN_DAN_ANY_FIELD,
          @jsonlib.Json::string(@sem.RENREN_LOSSY_FLAG),
        ),
      )
    @dan_any.CarrierAction::Embed =>
      out.push(
        (
          @sem.RENREN_DAN_ANY_FIELD,
          @jsonlib.Json::string(@sem.encode_dan_any(rec)),
        ),
      )
  }
  out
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
/// 动态 envelope 的根对象
fn dynamic_root(
  doc : Map[String, @jsonlib.Json],
  items : Array[@jsonlib.Json],
  kind : String,
  strip_dan_any : Bool,
) -> @jsonlib.Json {
  let pairs : Array[(String, @jsonlib.Json)] = []
  if kind == "wrapped_list" || kind == "wrapped" {
    // 根级 danmuList 形态：保留原根级元数据，再写 danmuList
    let rest : Array[String] = []
    for key in doc.keys() {
      if key == "envelope" || key == "data_extra" {
        continue
      }
      rest.push(key)
    }
    rest.sort()
    for key in rest {
      if strip_dan_any && key == @sem.RENREN_DAN_ANY_FIELD {
        continue
      }
      match doc.get(key) {
        Some(v) => pairs.push((key, v))
        None => ()
      }
    }
    pairs.push(("danmuList", @jsonlib.Json::array(items)))
    return obj_of(pairs)
  }
  if kind == "wrapped_data" {
    // `data` 数组形态：保留根级元数据，data 仍是数组
    let rest : Array[String] = []
    for key in doc.keys() {
      if key == "envelope" || key == "data_extra" {
        continue
      }
      rest.push(key)
    }
    rest.sort()
    for key in rest {
      if strip_dan_any && key == @sem.RENREN_DAN_ANY_FIELD {
        continue
      }
      match doc.get(key) {
        Some(v) => pairs.push((key, v))
        None => ()
      }
    }
    pairs.push(("data", @jsonlib.Json::array(items)))
    return obj_of(pairs)
  }
  // 官方动态形态：固定根级关键字段顺序，再附加未知根级键
  for key in ["requestId", "code", "msg", "recordsTotal"] {
    match doc.get(key) {
      Some(v) => pairs.push((key, v))
      None => ()
    }
  }
  let root_known = ["envelope", "data_extra", "requestId", "code", "msg", "recordsTotal"]
  let rest : Array[String] = []
  for key in doc.keys() {
    let mut known = false
    for k in root_known {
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
    if strip_dan_any && key == @sem.RENREN_DAN_ANY_FIELD {
      continue
    }
    match doc.get(key) {
      Some(v) => pairs.push((key, v))
      None => ()
    }
  }
  // data：danmuList 在前，data_extra 内 guide 等在后
  let data_pairs : Array[(String, @jsonlib.Json)] = [
    ("danmuList", @jsonlib.Json::array(items)),
  ]
  let data_extra = match doc.get("data_extra") {
    Some(@jsonlib.Json::Object(m)) => Some(m)
    _ => None
  }
  match data_extra {
    Some(m) => {
      for key in ["guide"] {
        match m.get(key) {
          Some(v) => data_pairs.push((key, v))
          None => ()
        }
      }
      let extra_rest : Array[String] = []
      for key in m.keys() {
        if key != "guide" {
          extra_rest.push(key)
        }
      }
      extra_rest.sort()
      for key in extra_rest {
        match m.get(key) {
          Some(v) => data_pairs.push((key, v))
          None => ()
        }
      }
    }
    None => ()
  }
  pairs.push(("data", obj_of(data_pairs)))
  obj_of(pairs)
}

///|
///|
/// renren json 弹幕导出转换器。
#derive(Eq)
pub struct RenrenJsonTransformer {
  embed : @adapter_api.ExportEmbedPolicy
}

///|
pub fn RenrenJsonTransformer::new() -> Self {
  { embed: @adapter_api.ExportEmbedPolicy::Embed }
}

///|
pub fn RenrenJsonTransformer::with_options(
  embed : @adapter_api.ExportEmbedPolicy,
) -> Self {
  { embed, }
}

///|
pub impl @adapter_api.DanmakuTransformer for RenrenJsonTransformer with fn info(
  self,
) -> @adapter_api.AdapterInfo {
  ignore(self)
  {
    id: "dan_any.transformer.renren-json",
    version: RENREN_ADAPTER_VERSION,
    platform: "renren", carrier: "json", format_version: None, source: None,
  }
}

///|
///|
/// 分片导出会话：状态由闭包捕获（游标 + 原始循环的局部变量），每片最多处理 budget 条记录。
pub struct RenrenJsonExportSession {
  step_fn : (Int) -> @adapter_api.ExportStep raise
}

///|
pub fn RenrenJsonExportSession::new_with_state(
  t : RenrenJsonTransformer,
  batch : @v3.DanmakuBundle,
) -> RenrenJsonExportSession raise {

  let origin_by_record = @dan_any.select_primary_origins(
    batch,
    @sem.RENREN_PLATFORM,
    "renren.json",
  )
  let primary_origins = primary_origins_in_order(batch, origin_by_record)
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
  for (i, item) in skipped {
    by_index[i] = item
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
  let doc = doc_from_batch(batch, origin_by_record)
  let kind = doc_envelope(doc)
  let strip_dan_any = t.embed == @adapter_api.ExportEmbedPolicy::Pure
  let root = if kind == "dynamic" || kind.has_prefix("wrapped") {
    dynamic_root(doc, item_json, kind, strip_dan_any)
  } else {
    @jsonlib.Json::array(item_json)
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
    let item = obj_of(item_of(batch.origin_metas, rec, origin, t.embed))
    match ordinal_map.get(rec.id) {
      Some(i) => {
        if !by_index.contains(i) {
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
pub fn RenrenJsonExportSession::step(
  self : RenrenJsonExportSession,
  budget : Int,
) -> @adapter_api.ExportStep raise {
  (self.step_fn)(budget)
}

///|
pub fn RenrenJsonExportSession::new(t : RenrenJsonTransformer, batch : @v3.DanmakuBundle) -> RenrenJsonExportSession raise {
  RenrenJsonExportSession::new_with_state(t, batch)
}

pub impl @adapter_api.DanmakuTransformer for RenrenJsonTransformer with fn export_bytes(
  self,
  batch : @v3.DanmakuBundle,
) -> Bytes raise {
  export_batch(self, batch)
}

///|
/// 指定策略导出（Lossy 用于“强制有损”路径）
pub fn RenrenJsonTransformer::export_with_policy(
  self : RenrenJsonTransformer,
  batch : @v3.DanmakuBundle,
  policy : @adapter_api.ExportEmbedPolicy,
) -> Bytes raise {
  ignore(self)
  export_batch(RenrenJsonTransformer::with_options(policy), batch)
}

///|
fn export_batch(
  t : RenrenJsonTransformer,
  batch : @v3.DanmakuBundle,
) -> Bytes raise {
  let session = RenrenJsonExportSession::new(t, batch)
  match session.step(0) {
    @adapter_api.ExportStep::Done(bytes) => bytes
    @adapter_api.ExportStep::Running(_, _) => Bytes::make(0, b'\x00')
  }
}

///|
pub fn RenrenJsonExportSession::new_with_config(
  t : RenrenJsonTransformer,
  batch : @v3.DanmakuBundle,
  config : Bytes,
) -> RenrenJsonExportSession raise {
  let policy = @adapter_api.decode_embed_policy_export_option(
    @adapter_api.DanmakuTransformer::info(t).id,
    config,
  )
  let effective = match policy {
    Some(p) => RenrenJsonTransformer::with_options(p)
    None => t
  }
  RenrenJsonExportSession::new(effective, batch)
}

///|
pub impl @adapter_api.DanmakuTransformer for RenrenJsonTransformer with fn export_bytes_with_config(
  self,
  batch : @v3.DanmakuBundle,
  config : Bytes,
) -> Bytes raise {
  let session = RenrenJsonExportSession::new_with_config(self, batch, config)
  match session.step(0) {
    @adapter_api.ExportStep::Done(bytes) => bytes
    @adapter_api.ExportStep::Running(_, _) => Bytes::make(0, b'\x00')
  }
}
