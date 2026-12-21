// 乐视视频 JSON 导出转换器。
//
// 原形态：`{code:200,data:{list:[16 键 item...],user:[]}}`（纯 JSON 或 JSONP 抓包）；
// 导入时 doc 扩展记录根/data 键序，导出按原键序重建纯 JSON（不伪造 callback）。
//
// 三条路由：
// 1. 带 leshi 来源且非内嵌还原标记 → 原生 item 原样回放（raw 优先，raw_replay_ok 逐字段核对）
// 2. 内嵌还原标记 / 无来源 / 跨格式来源 → Embed 内嵌 hex(DanmakuRecord)
// 3. 升级产物有损 / Lossy 模式 → 写 "lossy"，重导入抛 LossyReimportRejected

///|
/// 标准语义 position_ms → 浮点秒串（保留 3 位毫秒）
fn start_text(rec : @v3.DanmakuRecord) -> String {
  match rec.data {
    Some(d) =>
      match d.time {
        Some(t) => @sem.fmt_seconds(t.position_ms.to_int64() / 1000L, (t.position_ms.to_int64() % 1000L) * 1000000L)
        None => "0"
      }
    None => "0"
  }
}

///|
/// 标准语义 author.id → uid 串
fn uid_text(rec : @v3.DanmakuRecord) -> String {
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
/// 标准语义 color_argb → 6 位 hex（小写）
fn color_text(rec : @v3.DanmakuRecord) -> String {
  match rec.data {
    Some(d) =>
      match d.appearance {
        Some(a) =>
          match a.font {
            Some(f) =>
              match f.color_argb {
                Some(c) => @sem.argb_to_hex(c)
                None => "FFFFFF"
              }
            None => "FFFFFF"
          }
        None => "FFFFFF"
      }
    None => "FFFFFF"
  }
}

///|
/// 标准语义 size_px → font 档位
fn font_text(rec : @v3.DanmakuRecord) -> String {
  match rec.data {
    Some(d) =>
      match d.appearance {
        Some(a) =>
          match a.font {
            Some(f) =>
              match f.size_px {
                Some(px) =>
                  match @sem.px_to_font(px) {
                    Some(s) => s
                    None => "m"
                  }
                None => "m"
              }
            None => "m"
          }
        None => "m"
      }
    None => "m"
  }
}

///|
/// 标准语义 placement → position 数字文本
fn position_text(rec : @v3.DanmakuRecord) -> String {
  match rec.data {
    Some(d) =>
      match d.appearance {
        Some(a) => @sem.placement_to_position(a.placement).to_string()
        None => "4"
      }
    None => "4"
  }
}

///|
/// 标准语义 send_time → Unix 秒串
fn addtime_text(rec : @v3.DanmakuRecord) -> String {
  match rec.data {
    Some(d) =>
      match d.send_time {
        Some(ts) => @sem.timestamp_to_unix_seconds(ts).to_string()
        None => "0"
      }
    None => "0"
  }
}

///|
/// 官方弹幕 ID：仅原生来源且 source_danmaku 非空时写出；否则空串（adapter 解析为空 = 无官方 ID）。
fn official_id(metas : Array[@v3.OriginMeta], origin : @v3.OriginRecord?) -> String {
  match origin {
    Some(o) =>
      match @dan_any.classify_origin(metas, o, @sem.LESHI_PLATFORM, "leshi.json") {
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
/// JSON 值 → 文本（字符串原样；数字优先用原始 repr，避免 Double 丢精度）
fn value_text_of(v : @jsonlib.Json?) -> String {
  match v {
    Some(@jsonlib.Json::String(s)) => s
    Some(@jsonlib.Json::Number(_, repr=Some(r))) => r
    Some(@jsonlib.Json::Number(n, ..)) => n.to_string()
    _ => ""
  }
}

///|
/// 原生 raw 回放前逐字段核对（防编辑后旧 raw 覆盖新语义）。
/// 只核对我们映射到标准语义的 8 个键；其余 8 键始终从 raw 保留。
fn raw_replay_ok(
  metas : Array[@v3.OriginMeta],
  raw : Map[String, @jsonlib.Json],
  rec : @v3.DanmakuRecord,
  origin : @v3.OriginRecord?,
) -> Bool {
  if value_text_of(raw.get("txt")) != @text.record_text(rec) {
    return false
  }
  if value_text_of(raw.get("start")) != start_text(rec) {
    return false
  }
  if value_text_of(raw.get("position")) != position_text(rec) {
    return false
  }
  // 颜色按 ARGB 数值比较（官方样本大小写双写，字符串相等会误判为已编辑）
  let raw_color_ok = match value_text_of(raw.get("color")) {
    "" => false
    s =>
      match @sem.hex_color_to_argb(s) {
        Some(c) =>
          match rec.data {
            Some(d) =>
              match d.appearance {
                Some(a) =>
                  match a.font {
                    Some(f) =>
                      match f.color_argb {
                        Some(rc) => c == rc
                        None => false
                      }
                    None => false
                  }
                None => false
              }
            None => false
          }
        None => false
      }
  }
  if !raw_color_ok {
    return false
  }
  if value_text_of(raw.get("font")) != font_text(rec) {
    return false
  }
  if value_text_of(raw.get("addtime")) != addtime_text(rec) {
    return false
  }
  if value_text_of(raw.get("_id")) != official_id(metas, origin) {
    return false
  }
  if value_text_of(raw.get("uid")) != uid_text(rec) {
    return false
  }
  true
}

///|
/// 从 raw 复制所有键，按官方 16 键顺序；未知键字典序追加。
fn raw_pairs(raw : Map[String, @jsonlib.Json]) -> Array[(String, @jsonlib.Json)] {
  let out : Array[(String, @jsonlib.Json)] = []
  for key in item_key_order() {
    match raw.get(key) {
      Some(v) => out.push((key, v))
      None => ()
    }
  }
  let known = item_key_order()
  let rest : Array[String] = []
  for key in raw.keys() {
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
    match raw.get(key) {
      Some(v) => out.push((key, v))
      None => ()
    }
  }
  out
}

///|
/// 覆盖一对键值（保持键序，已存在则替换，否则追加）
fn overlay_pair(
  pairs : Array[(String, @jsonlib.Json)],
  key : String,
  v : @jsonlib.Json,
) -> Unit {
  for i in 0..<pairs.length() {
    if pairs[i].0 == key {
      pairs[i] = (key, v)
      return ()
    }
  }
  pairs.push((key, v))
}

///|
/// 生成一条导出 item
fn item_of(
  metas : Array[@v3.OriginMeta],
  rec : @v3.DanmakuRecord,
  origin : @v3.OriginRecord?,
  policy : @adapter_api.ExportEmbedPolicy,
) -> @jsonlib.Json {
  let kind = @dan_any.classify_origin_opt(metas, origin,
    @sem.LESHI_PLATFORM,
    "leshi.json",
  )
  let raw = match origin {
    Some(o) => raw_item_of(o.extensions)
    None => Map([])
  }
  let action = @dan_any.resolve_carrier_action(origin, kind, policy, metas~)
  match action {
    @dan_any.CarrierAction::Lossy => {
      let pairs = if raw.length() > 0 {
        raw_pairs(raw)
      } else {
        default_pairs(metas, rec, origin)
      }
      overlay_pair(pairs, @sem.LESHI_DAN_ANY_FIELD, @jsonlib.Json::string(@sem.LESHI_LOSSY_FLAG))
      obj_of(pairs)
    }
    @dan_any.CarrierAction::Embed => {
      let pairs = default_pairs(metas, rec, origin)
      overlay_pair(pairs, @sem.LESHI_DAN_ANY_FIELD, @jsonlib.Json::string(try {
        @sem.encode_dan_any(rec)
      } catch {
        _ => "lossy"
      }))
      obj_of(pairs)
    }
    @dan_any.CarrierAction::Omit =>
      if kind is @dan_any.OriginKind::Native && raw.length() > 0 {
        let pairs = raw_pairs(raw)
        if !raw_replay_ok(metas, raw, rec, origin) {
          // 逐字段按标准语义覆盖；其余 8 键保留原值（含颜色大小写原串在一致时保留）
          overlay_pair(pairs, "uid", @jsonlib.Json::string(uid_text(rec)))
          overlay_pair(pairs, "start", json_number_text(start_text(rec)))
          overlay_pair(pairs, "txt", @jsonlib.Json::string(@text.record_text(rec)))
          overlay_pair(pairs, "color", @jsonlib.Json::string(color_text(rec)))
          overlay_pair(pairs, "font", @jsonlib.Json::string(font_text(rec)))
          overlay_pair(pairs, "position", json_number_text(position_text(rec)))
          overlay_pair(pairs, "addtime", json_number_text(addtime_text(rec)))
          overlay_pair(pairs, "_id", @jsonlib.Json::string(official_id(metas, origin)))
        }
        obj_of(pairs)
      } else {
        obj_of(default_pairs(metas, rec, origin))
      }
  }
}

///|
/// 数值文本 → Json::Number（保留最短原文，避免 Double 噪声）
fn json_number_text(s : String) -> @jsonlib.Json {
  let parsed : Result[@jsonlib.Json, Error] = try {
    Ok(@jsonlib.parse(s, preserve_number_repr=true))
  } catch {
    _ => Err(Failure("bad number"))
  }
  match parsed {
    Ok(v) => v
    Err(_) => @jsonlib.Json::string(s)
  }
}

///|
/// 跨格式/无来源时的默认 16 键 item
fn default_pairs(
  metas : Array[@v3.OriginMeta],
  rec : @v3.DanmakuRecord,
  origin : @v3.OriginRecord?,
) -> Array[(String, @jsonlib.Json)] {
  [
    ("uid", @jsonlib.Json::string(uid_text(rec))),
    ("start", json_number_text(start_text(rec))),
    ("txt", @jsonlib.Json::string(@text.record_text(rec))),
    ("color", @jsonlib.Json::string(color_text(rec))),
    ("font", @jsonlib.Json::string(font_text(rec))),
    ("type", @jsonlib.Json::string("txt")),
    ("position", json_number_text(position_text(rec))),
    ("addtime", json_number_text(addtime_text(rec))),
    ("from", json_int(1)),
    ("vip", json_int(0)),
    ("version", @jsonlib.Json::string("0")),
    ("region", @jsonlib.Json::string("CN")),
    ("appid", json_int(0)),
    ("sappid", json_int(0)),
    ("platid", json_int(0)),
    ("_id", @jsonlib.Json::string(official_id(metas, origin))),
  ]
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
/// 按 doc 的 data_extra/data_order 重建 data 对象
fn build_data(doc : Map[String, @jsonlib.Json], items : Array[@jsonlib.Json]) -> @jsonlib.Json {
  let extra = match doc.get("data_extra") {
    Some(@jsonlib.Json::Object(m)) => m
    _ => Map([])
  }
  let order = match doc.get("data_order") {
    Some(@jsonlib.Json::Array(a)) => a
    _ => []
  }
  let pairs : Array[(String, @jsonlib.Json)] = []
  let mut items_written = false
  for k in order {
    match k {
      @jsonlib.Json::String("list") => {
        pairs.push(("list", @jsonlib.Json::array(items)))
        items_written = true
      }
      @jsonlib.Json::String(key) =>
        match extra.get(key) {
          Some(v) => pairs.push((key, v))
          None => ()
        }
      _ => ()
    }
  }
  if !items_written {
    pairs.push(("list", @jsonlib.Json::array(items)))
  }
  if !pairs.iter().any(p => p.0 == "user") {
    pairs.push(("user", @jsonlib.Json::array([])))
  }
  obj_of(pairs)
}

///|
/// 按 doc 的 root_extra/root_order 重建根对象
fn build_root(
  doc : Map[String, @jsonlib.Json],
  data : @jsonlib.Json,
  strip_dan_any : Bool,
) -> @jsonlib.Json {
  let extra = match doc.get("root_extra") {
    Some(@jsonlib.Json::Object(m)) => m
    _ => Map([])
  }
  let order = match doc.get("root_order") {
    Some(@jsonlib.Json::Array(a)) => a
    _ => []
  }
  let pairs : Array[(String, @jsonlib.Json)] = []
  let mut data_written = false
  for k in order {
    match k {
      @jsonlib.Json::String("data") => {
        pairs.push(("data", data))
        data_written = true
      }
      @jsonlib.Json::String(key) =>
        if strip_dan_any && key == @sem.LESHI_DAN_ANY_FIELD {
          ()
        } else {
          match extra.get(key) {
            Some(v) => pairs.push((key, v))
            None => ()
          }
        }
      _ => ()
    }
  }
  if !data_written {
    pairs.push(("code", json_int(200)))
    pairs.push(("data", data))
  }
  obj_of(pairs)
}

///|
///|
/// leshi json 弹幕导出转换器。
#derive(Eq)
pub struct LeshiJsonTransformer {
  embed : @adapter_api.ExportEmbedPolicy
}

///|
pub fn LeshiJsonTransformer::new() -> Self {
  { embed: @adapter_api.ExportEmbedPolicy::Embed }
}

///|
pub fn LeshiJsonTransformer::with_options(
  embed : @adapter_api.ExportEmbedPolicy,
) -> Self {
  { embed, }
}

///|
pub impl @adapter_api.DanmakuTransformer for LeshiJsonTransformer with fn info(
  self,
) -> @adapter_api.AdapterInfo {
  ignore(self)
  {
    id: "dan_any.transformer.leshi-json",
    version: LESHI_ADAPTER_VERSION,
    platform: "leshi", carrier: "json", format_version: None, source: None,
  }
}

///|
///|
/// 分片导出会话：状态由闭包捕获（游标 + 原始循环的局部变量），每片最多处理 budget 条记录。
pub struct LeshiJsonExportSession {
  step_fn : (Int) -> @adapter_api.ExportStep raise
}

///|
pub fn LeshiJsonExportSession::new_with_state(
  t : LeshiJsonTransformer,
  batch : @v3.DanmakuBundle,
  policy : @adapter_api.ExportEmbedPolicy,
) -> LeshiJsonExportSession raise {

  let _ = t
  let origin_by_record = @dan_any.select_primary_origins(
    batch,
    @sem.LESHI_PLATFORM,
    "leshi.json",
  )
  let primary_origins = primary_origins_in_order(batch, origin_by_record)
  let doc = doc_from_batch(batch, origin_by_record)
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

  let items : Array[@jsonlib.Json] = []
  let mut i = 0
  while i <= max_index {
    match by_index.get(i) {
      Some(item) => items.push(item)
      None => ()
    }
    i = i + 1
  }
  for item in trailing {
    items.push(item)
  }
  for item in skipped_trailing {
    items.push(item)
  }
  let data = build_data(doc, items)
  utf8(build_root(doc, data, policy is @adapter_api.ExportEmbedPolicy::Pure).stringify())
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
    let item = item_of(batch.origin_metas, rec, origin, policy)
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
pub fn LeshiJsonExportSession::step(
  self : LeshiJsonExportSession,
  budget : Int,
) -> @adapter_api.ExportStep raise {
  (self.step_fn)(budget)
}

///|
pub fn LeshiJsonExportSession::new(t : LeshiJsonTransformer, batch : @v3.DanmakuBundle) -> LeshiJsonExportSession raise {
  LeshiJsonExportSession::new_with_state(t, batch, t.embed)
}

pub impl @adapter_api.DanmakuTransformer for LeshiJsonTransformer with fn export_bytes(
  self,
  batch : @v3.DanmakuBundle,
) -> Bytes raise {
  LeshiJsonTransformer::export_with_policy(self, batch, self.embed)
}

///|
/// 指定策略导出（Lossy 用于"强制有损"路径）
pub fn LeshiJsonTransformer::export_with_policy(
  self : LeshiJsonTransformer,
  batch : @v3.DanmakuBundle,
  policy : @adapter_api.ExportEmbedPolicy,
) -> Bytes raise {
  export_with_policy(self, batch, policy)
}

///|
fn export_with_policy(
  t : LeshiJsonTransformer,
  batch : @v3.DanmakuBundle,
  policy : @adapter_api.ExportEmbedPolicy,
) -> Bytes raise {
  let session = LeshiJsonExportSession::new_with_state(t, batch, policy)
  match session.step(0) {
    @adapter_api.ExportStep::Done(bytes) => bytes
    @adapter_api.ExportStep::Running(_, _) => Bytes::make(0, b'\x00')
  }}

///|
pub fn LeshiJsonExportSession::new_with_config(
  t : LeshiJsonTransformer,
  batch : @v3.DanmakuBundle,
  config : Bytes,
) -> LeshiJsonExportSession raise {
  let policy_opt = @adapter_api.decode_embed_policy_export_option(
    @adapter_api.DanmakuTransformer::info(t).id,
    config,
  )
  let policy = match policy_opt {
    Some(p) => p
    None => t.embed
  }
  LeshiJsonExportSession::new_with_state(t, batch, policy)
}

///|
pub impl @adapter_api.DanmakuTransformer for LeshiJsonTransformer with fn export_bytes_with_config(
  self,
  batch : @v3.DanmakuBundle,
  config : Bytes,
) -> Bytes raise {
  let session = LeshiJsonExportSession::new_with_config(self, batch, config)
  match session.step(0) {
    @adapter_api.ExportStep::Done(bytes) => bytes
    @adapter_api.ExportStep::Running(_, _) => Bytes::make(0, b'\x00')
  }
}
