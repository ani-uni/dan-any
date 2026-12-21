// 囧次元弹幕 JSON 导出 Transformer。
//
// 输出（官方 /app/danmu 响应同构）：
//   {"dan_any":{client,impl,version,transformer,transformer_version,data},
//    "code":200,"message":"success",
//    "data":{"total":N,"items":[{"id":..,"uid":..,"time_point":..,"content":"<JSON 字符串>"}]}}
// 原生记录按 jiongciyuan.extra 回放 id/uid 与原始 content 字符串（语义未改时），
// 跨格式/恢复记录写 id:null、uid:null 并生成规范 content JSON 及 dan_any 内嵌载体
// （Embed 写 hex，Lossy 写 "lossy"，Pure 省略根与逐条 dan_any）。

///|
pub const JIONGCIYUAN_JSON_TRANSFORMER_ID : String = "dan_any.transformer.jiongciyuan-json"

///|
pub struct JiongciyuanJsonTransformer {
  /// 无源记录或恢复记录的语义转换模式
  embed : @adapter_api.ExportEmbedPolicy
}

///|
pub fn JiongciyuanJsonTransformer::new() -> Self {
  { embed: @adapter_api.ExportEmbedPolicy::Embed, }
}

///|
pub fn JiongciyuanJsonTransformer::with_options(
  embed : @adapter_api.ExportEmbedPolicy,
) -> Self {
  { embed, }
}

///|
pub impl @adapter_api.DanmakuTransformer for JiongciyuanJsonTransformer with fn info(
  self,
) -> @adapter_api.AdapterInfo {
  ignore(self)
  {
    id: JIONGCIYUAN_JSON_TRANSFORMER_ID,
    version: JIONGCIYUAN_ADAPTER_VERSION,
    platform: JIONGCIYUAN_PLATFORM,
    carrier: "json",
    format_version: None,
    source: None,
  }
}

///|
fn record_text(d : @v3.Danmaku) -> String raise {
  match d.content {
    Some(c) =>
      match c.body {
        @v3.DanmakuContent_Body::Text(text) => text
        @v3.DanmakuContent_Body::Native(data) =>
          @utf8.decode(data.clamped_view())
        _ => ""
      }
    None => ""
  }
}

///|
fn record_color(d : @v3.Danmaku) -> (UInt32, UInt32?) {
  let mut color_argb : UInt32 = JIONGCIYUAN_DEF_COLOR
  let mut opacity : UInt32? = None
  match d.appearance {
    Some(a) =>
      match a.font {
        Some(f) => {
          match f.color_argb {
            Some(c) => color_argb = c
            None => ()
          }
          opacity = f.opacity
        }
        None => ()
      }
    None => ()
  }
  (color_argb, opacity)
}

///|
fn record_placement(d : @v3.Danmaku) -> @v3.Placement {
  match d.appearance {
    Some(a) => a.placement
    None => @v3.PLACEMENT_SCROLL_RTL
  }
}

///|
fn record_author_id(d : @v3.Danmaku) -> String? {
  match d.author {
    Some(a) =>
      match a.id {
        Some(id) =>
          if id.domain == JIONGCIYUAN_PLATFORM && id.id != "" && id.id != "0" {
            Some(id.id)
          } else {
            None
          }
        None => None
      }
    None => None
  }
}

///|
fn raw_uid_semantic(m : Map[String, @jsonlib.Json]) -> String? {
  match m.get("uid") {
    Some(@jsonlib.Json::Number(_, ..)) | Some(@jsonlib.Json::String(_)) =>
      match @json_ext.json_scalar_text(m.get("uid")) {
        Some(s) => if s == "" || s == "0" { None } else { Some(s) }
        None => None
      }
    _ => None
  }
}

///|
/// 仅把规范十进制整数字符串（无空白/加号/前导零，至多 15 位）写为 JSON number，
/// 其它文本原样写字符串，避免重导入时平台 ID/uid 身份漂移。
fn canonical_int_json(s : String) -> @jsonlib.Json {
  let len = s.length()
  if len == 0 {
    return @jsonlib.Json::string(s)
  }
  let mut i = 0
  let mut neg = false
  match s.get_char(0) {
    Some('-') => {
      neg = true
      i = 1
    }
    _ => ()
  }
  let start = i
  if i >= len {
    return @jsonlib.Json::string(s)
  }
  let mut digits = 0
  while i < len {
    match s.get_char(i) {
      Some(c) if c >= '0' && c <= '9' => {
        digits += 1
        i += 1
      }
      _ => return @jsonlib.Json::string(s)
    }
  }
  if digits == 0 || digits > 15 {
    return @jsonlib.Json::string(s)
  }
  if digits > 1 && s.get_char(start) == Some('0') {
    return @jsonlib.Json::string(s)
  }
  if digits == 1 && neg && s.get_char(start) == Some('0') {
    return @jsonlib.Json::string(s)
  }
  match @json_ext.parse_int64_str(s) {
    Some(v) => @jsonlib.Json::number(v.to_double())
    None => @jsonlib.Json::string(s)
  }
}

///|
fn author_uid_json(id : String?) -> @jsonlib.Json {
  match id {
    Some(s) =>
      if s == "" {
        @jsonlib.Json::null()
      } else {
        canonical_int_json(s)
      }
    None => @jsonlib.Json::null()
  }
}

///|
fn raw_id_text(m : Map[String, @jsonlib.Json]) -> String? {
  match m.get("id") {
    Some(@jsonlib.Json::Number(_, ..)) | Some(@jsonlib.Json::String(_)) =>
      match @json_ext.json_scalar_text(m.get("id")) {
        Some(s) => if s == "" { None } else { Some(s) }
        None => None
      }
    _ => None
  }
}

///|
fn current_platform_id(origin : @v3.OriginRecord?) -> String? {
  match origin {
    Some(o) =>
      match o.source_danmaku {
        Some(sd) =>
          if sd.domain == JIONGCIYUAN_PLATFORM && sd.id != "" {
            Some(sd.id)
          } else {
            None
          }
        None => None
      }
    None => None
  }
}

///|
fn native_id_json(
  extra : Map[String, @jsonlib.Json],
  origin : @v3.OriginRecord?,
) -> @jsonlib.Json {
  let raw = raw_id_text(extra)
  let cur = current_platform_id(origin)
  if raw == cur {
    replay_field(extra, "id")
  } else {
    match cur {
      None => @jsonlib.Json::null()
      Some(s) => canonical_int_json(s)
    }
  }
}

///|
fn native_uid_json(
  extra : Map[String, @jsonlib.Json],
  d : @v3.Danmaku,
) -> @jsonlib.Json {
  let cur_author = record_author_id(d)
  if raw_uid_semantic(extra) == cur_author {
    replay_field(extra, "uid")
  } else {
    author_uid_json(cur_author)
  }
}

///|
fn read_jiongciyuan_extra(o : @v3.OriginRecord) -> Map[String, @jsonlib.Json] {
  let mut found : Map[String, @jsonlib.Json] = Map([])
  for e in o.extensions {
    if e.payload_type == JIONGCIYUAN_EXT_EXTRA {
      let r : Result[Unit, Error] = try {
        match
          @jsonlib.parse(
            @utf8.decode(e.data.clamped_view()),
            preserve_number_repr=true,
          ) {
          @jsonlib.Json::Object(m) => found = m
          _ => ()
        }
        Ok(())
      } catch {
        _ => Ok(())
      }
      ignore(r)
    }
  }
  found
}

///|
priv struct BulletExtra {
  item : Map[String, @jsonlib.Json]
}

///|
fn read_bullet_extra(o : @v3.OriginRecord) -> BulletExtra? {
  for e in o.extensions {
    if e.payload_type == JIONGCIYUAN_EXT_BULLET {
      let parsed : Result[BulletExtra?, Error] = Ok(
        match
          @jsonlib.parse(
            @utf8.decode(e.data.clamped_view()),
            preserve_number_repr=true,
          ) {
          @jsonlib.Json::Object(m) =>
            match m.get("item") {
              Some(@jsonlib.Json::Object(item)) => Some({ item, })
              _ => None
            }
          _ => None
        },
      ) catch {
        _ => Ok(None)
      }
      match parsed {
        Ok(Some(be)) => return Some(be)
        _ => ()
      }
    }
  }
  None
}

///|
fn has_bullet_extra(o : @v3.OriginRecord) -> Bool {
  o.extensions.iter().any(e => e.payload_type == JIONGCIYUAN_EXT_BULLET)
}

///|
fn has_legacy_extra(o : @v3.OriginRecord) -> Bool {
  o.extensions.iter().any(e => e.payload_type == JIONGCIYUAN_EXT_EXTRA)
}

///|
/// 0xAARRGGBB → `#rrggbb`（小写，官方新格式颜色字符串）。
fn color_to_rgb_hex(c : UInt32) -> String {
  let digits = "0123456789abcdef"
  let mut out = "#"
  for shift in [20, 16, 12, 8, 4, 0] {
    let nib = ((c >> shift) & 15U).reinterpret_as_int()
    out = out + digits[nib:nib + 1].to_owned()
  }
  out
}

///|
fn bullet_color_json(
  raw_item : Map[String, @jsonlib.Json],
  color_argb : UInt32,
  opacity : UInt32?,
) -> @jsonlib.Json {
  let eff = effective_color_argb(color_argb, opacity)
  match raw_item.get("color") {
    Some(@jsonlib.Json::String(raw)) =>
      match parse_hex_argb(raw) {
        Some(pair) =>
          if pair.0 == eff {
            @jsonlib.Json::string(raw)
          } else {
            @jsonlib.Json::string(color_to_rgb_hex(eff))
          }
        None => @jsonlib.Json::string(color_to_rgb_hex(eff))
      }
    _ => @jsonlib.Json::string(color_to_rgb_hex(eff))
  }
}

///|
fn bullet_my_json(raw_item : Map[String, @jsonlib.Json]) -> @jsonlib.Json {
  match raw_item.get("my") {
    Some(@jsonlib.Json::True) => @jsonlib.Json::boolean(true)
    _ => @jsonlib.Json::boolean(false)
  }
}

///|
fn replay_field(m : Map[String, @jsonlib.Json], key : String) -> @jsonlib.Json {
  match m.get(key) {
    Some(v) =>
      match v {
        @jsonlib.Json::String(s) =>
          if s == "" {
            @jsonlib.Json::null()
          } else {
            @jsonlib.Json::string(s)
          }
        @jsonlib.Json::Number(_, ..) => v
        @jsonlib.Json::Null => @jsonlib.Json::null()
        _ => @jsonlib.Json::null()
      }
    None => @jsonlib.Json::null()
  }
}

///|
fn native_time_point_json(
  m : Map[String, @jsonlib.Json],
  position_ms : UInt32,
) -> @jsonlib.Json {
  match m.get("time_point") {
    Some(v) =>
      match checked_int64(Some(v)) {
        Some(n) =>
          if n == position_ms.to_int64() {
            v
          } else {
            @jsonlib.Json::number(position_ms.to_double())
          }
        None => @jsonlib.Json::number(position_ms.to_double())
      }
    None => @jsonlib.Json::number(position_ms.to_double())
  }
}

///|
fn raw_content_matches(
  raw : String,
  text : String,
  color_argb : UInt32,
  opacity : UInt32?,
  placement : @v3.Placement,
) -> Bool {
  let parsed = parse_content(raw)
  parsed.text == text &&
  parsed.color_argb == color_argb &&
  parsed.opacity == opacity &&
  parsed.placement == placement
}

///|
/// 以原始 content 对象为底（保留未知键）写回规范 content/color/type。
fn content_json_string(
  text : String,
  color_argb : UInt32,
  opacity : UInt32?,
  placement : @v3.Placement,
  raw_opt : String?,
) -> String {
  let out : Map[String, @jsonlib.Json] = Map([])
  match raw_opt {
    Some(raw) => {
      let r : Result[Unit, Error] = try {
        match @jsonlib.parse(raw, preserve_number_repr=true) {
          @jsonlib.Json::Object(m) =>
            for k in m.keys() {
              out[k] = m[k]
            }
          _ => ()
        }
        Ok(())
      } catch {
        _ => Ok(())
      }
      ignore(r)
    }
    None => ()
  }
  let effective_argb = effective_color_argb(color_argb, opacity)
  out["content"] = @jsonlib.Json::string(text)
  out["color"] = @jsonlib.Json::number(effective_argb.to_double())
  out["type"] = @jsonlib.Json::number(type_of_placement(placement).to_double())
  @jsonlib.Json::object(out).stringify()
}

///|
fn native_content_json_string(
  m : Map[String, @jsonlib.Json],
  text : String,
  color_argb : UInt32,
  opacity : UInt32?,
  placement : @v3.Placement,
) -> String {
  match m.get("content") {
    Some(@jsonlib.Json::String(raw)) =>
      if raw_content_matches(raw, text, color_argb, opacity, placement) {
        raw
      } else {
        content_json_string(text, color_argb, opacity, placement, Some(raw))
      }
    _ => content_json_string(text, color_argb, opacity, placement, None)
  }
}

///|
/// 分片导出会话：状态由闭包捕获，每片最多处理 budget 条记录。
pub struct JiongciyuanJsonExportSession {
  step_fn : (Int32) -> @adapter_api.ExportStep raise
}

///|
pub fn JiongciyuanJsonExportSession::new(
  t : JiongciyuanJsonTransformer,
  batch : @v3.DanmakuBundle,
) -> JiongciyuanJsonExportSession raise {
  JiongciyuanJsonExportSession::new_with_state(t, batch)
}

///|
fn JiongciyuanJsonExportSession::new_with_state(
  t : JiongciyuanJsonTransformer,
  batch : @v3.DanmakuBundle,
) -> JiongciyuanJsonExportSession raise {
  let origin_by_record = @dan_any.select_primary_origins(
    batch,
    JIONGCIYUAN_PLATFORM,
    JIONGCIYUAN_FORMAT,
  )
  let mut media_id = "0"
  let items : Array[@jsonlib.Json] = []
  let bullet_groups : Array[(Int64, Array[@jsonlib.Json])] = []
  let total = batch.records.length()
  let mut cursor = 0
  let mut saw_bullet = false
  let mut saw_legacy = false
  for r in batch.records {
    match origin_by_record.get(r.id) {
      Some(o) => {
        if has_bullet_extra(o) {
          saw_bullet = true
        }
        if has_legacy_extra(o) {
          saw_legacy = true
        }
      }
      None => ()
    }
  }
  let bullet_style = saw_bullet && !saw_legacy
  let finish = fn() -> Bytes raise {
    let root_pairs : Array[(String, @jsonlib.Json)] = []
    if t.embed != @adapter_api.ExportEmbedPolicy::Pure {
      let info = @dan_any.ClientInfo::for_transformer(
        JIONGCIYUAN_JSON_TRANSFORMER_ID,
        JIONGCIYUAN_ADAPTER_VERSION,
        media_id,
      )
      let info_fields : Array[(String, @jsonlib.Json)] = []
      for pair in info.fields() {
        info_fields.push((pair.0, @jsonlib.Json::string(pair.1)))
      }
      root_pairs.push((@dan_any.DAN_ANY_KEY, @json_ext.jobj(info_fields)))
    }
    root_pairs.push(("code", @jsonlib.Json::number(200.0)))
    if bullet_style {
      root_pairs.push(("message", @jsonlib.Json::string("操作成功")))
      let group_json : Array[@jsonlib.Json] = []
      for (sec, list) in bullet_groups {
        group_json.push(
          @json_ext.jobj([
            ("time", @jsonlib.Json::number(sec.to_double())),
            ("list", @jsonlib.Json::array(list)),
          ]),
        )
      }
      root_pairs.push(("data", @jsonlib.Json::array(group_json)))
    } else {
      root_pairs.push(("message", @jsonlib.Json::string("success")))
      let data_fields : Array[(String, @jsonlib.Json)] = [
        ("total", @jsonlib.Json::number(items.length().to_double())),
        ("items", @jsonlib.Json::array(items)),
      ]
      root_pairs.push(("data", @json_ext.jobj(data_fields)))
    }
    utf8(@json_ext.jobj(root_pairs).stringify())
  }
  let step_fn = fn(budget : Int32) -> @adapter_api.ExportStep raise {
    let limit = if budget <= 0 {
      total
    } else if cursor + budget > total {
      total
    } else {
      cursor + budget
    }
    while cursor < limit {
      let r = batch.records[cursor]
      cursor = cursor + 1
      @progress.report_advance()
      let d = match r.data {
        Some(d) => d
        None => continue
      }
      let origin = origin_by_record.get(r.id)
      match origin {
        Some(o) =>
          match @json_ext.origin_source_media(batch.origin_metas, o) {
            Some(m) =>
              if media_id == "0" && m.media_id != "" {
                media_id = m.media_id
              }
            None => ()
          }
        None => ()
      }
      let kind = @dan_any.classify_origin_opt(batch.origin_metas, origin,
        JIONGCIYUAN_PLATFORM,
        JIONGCIYUAN_FORMAT,
      )
      let is_native = kind is @dan_any.OriginKind::Native
      let extra = if is_native && !bullet_style {
        match origin {
          Some(o) => read_jiongciyuan_extra(o)
          None => Map([])
        }
      } else {
        Map([])
      }
      let bullet_raw : Map[String, @jsonlib.Json]? = if bullet_style {
        match origin {
          Some(o) =>
            match read_bullet_extra(o) {
              Some(be) => Some(be.item)
              None => None
            }
          None => None
        }
      } else {
        None
      }
      let text = record_text(d)
      let (color_argb, opacity) = record_color(d)
      let placement = record_placement(d)
      let position_ms = match d.time {
        Some(t) => t.position_ms
        None => 0U
      }
      let carrier = @dan_any.resolve_carrier_action(origin, kind, t.embed, metas=batch.origin_metas)
      if bullet_style {
        let item_map : Map[String, @jsonlib.Json] = Map([])
        match bullet_raw {
          Some(raw) =>
            for k in raw.keys() {
              if k != "my" &&
                k != "content" &&
                k != "color" &&
                k != @dan_any.DAN_ANY_KEY {
                item_map[k] = raw[k]
              }
            }
          None => ()
        }
        item_map["my"] = match bullet_raw {
          Some(raw) => bullet_my_json(raw)
          None => @jsonlib.Json::boolean(false)
        }
        item_map["content"] = @jsonlib.Json::string(text)
        item_map["color"] = match bullet_raw {
          Some(raw) => bullet_color_json(raw, color_argb, opacity)
          None =>
            @jsonlib.Json::string(
              color_to_rgb_hex(effective_color_argb(color_argb, opacity)),
            )
        }
        match carrier {
          @dan_any.CarrierAction::Embed =>
            item_map[@dan_any.DAN_ANY_KEY] = @jsonlib.Json::string(
              @dan_any.encode_embedded(r),
            )
          @dan_any.CarrierAction::Lossy =>
            item_map[@dan_any.DAN_ANY_KEY] = @jsonlib.Json::string(
              @dan_any.LOSSY,
            )
          @dan_any.CarrierAction::Omit => ()
        }
        let item_json = @jsonlib.Json::object(item_map)
        let sec = position_ms.to_int64() / 1000L
        let mut placed = false
        for bucket in bullet_groups {
          if bucket.0 == sec {
            bucket.1.push(item_json)
            placed = true
            break
          }
        }
        if !placed {
          let list : Array[@jsonlib.Json] = [item_json]
          bullet_groups.push((sec, list))
        }
      } else {
        let id_json = if is_native {
          native_id_json(extra, origin)
        } else {
          @jsonlib.Json::null()
        }
        let uid_json = if is_native {
          native_uid_json(extra, d)
        } else {
          @jsonlib.Json::null()
        }
        let time_point_json = if is_native {
          native_time_point_json(extra, position_ms)
        } else {
          @jsonlib.Json::number(position_ms.to_double())
        }
        let content_json = if is_native {
          @jsonlib.Json::string(
            native_content_json_string(
              extra, text, color_argb, opacity, placement,
            ),
          )
        } else {
          @jsonlib.Json::string(
            content_json_string(text, color_argb, opacity, placement, None),
          )
        }
        let item_map : Map[String, @jsonlib.Json] = Map([])
        if is_native {
          for k in extra.keys() {
            if k != "id" &&
              k != "uid" &&
              k != "time_point" &&
              k != "content" &&
              k != @dan_any.DAN_ANY_KEY {
              item_map[k] = extra[k]
            }
          }
        }
        item_map["id"] = id_json
        item_map["uid"] = uid_json
        item_map["time_point"] = time_point_json
        item_map["content"] = content_json
        match carrier {
          @dan_any.CarrierAction::Embed =>
            item_map[@dan_any.DAN_ANY_KEY] = @jsonlib.Json::string(
              @dan_any.encode_embedded(r),
            )
          @dan_any.CarrierAction::Lossy =>
            item_map[@dan_any.DAN_ANY_KEY] = @jsonlib.Json::string(
              @dan_any.LOSSY,
            )
          @dan_any.CarrierAction::Omit => ()
        }
        items.push(@jsonlib.Json::object(item_map))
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
pub fn JiongciyuanJsonExportSession::step(
  self : JiongciyuanJsonExportSession,
  budget : Int32,
) -> @adapter_api.ExportStep raise {
  (self.step_fn)(budget)
}

///|
pub impl @adapter_api.DanmakuTransformer for JiongciyuanJsonTransformer with fn export_bytes(
  self,
  batch : @v3.DanmakuBundle,
) -> Bytes raise {
  let session = JiongciyuanJsonExportSession::new(self, batch)
  match session.step(0) {
    @adapter_api.ExportStep::Done(bytes) => bytes
    @adapter_api.ExportStep::Running(_, _) => Bytes::make(0, b'\x00')
  }
}

///|
pub fn JiongciyuanJsonExportSession::new_with_config(
  t : JiongciyuanJsonTransformer,
  batch : @v3.DanmakuBundle,
  config : Bytes,
) -> JiongciyuanJsonExportSession raise {
  let policy = @adapter_api.decode_embed_policy_export_option(
    @adapter_api.DanmakuTransformer::info(t).id,
    config,
  )
  let effective = match policy {
    Some(p) => JiongciyuanJsonTransformer::with_options(p)
    None => t
  }
  JiongciyuanJsonExportSession::new(effective, batch)
}

///|
pub impl @adapter_api.DanmakuTransformer for JiongciyuanJsonTransformer with fn export_bytes_with_config(
  self,
  batch : @v3.DanmakuBundle,
  config : Bytes,
) -> Bytes raise {
  let session = JiongciyuanJsonExportSession::new_with_config(
    self, batch, config,
  )
  match session.step(0) {
    @adapter_api.ExportStep::Done(bytes) => bytes
    @adapter_api.ExportStep::Running(_, _) => Bytes::make(0, b'\x00')
  }
}
