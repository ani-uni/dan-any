// 5dm 弹幕 JSON 导出转换器。

///|
pub const FIVEDM_JSON_TRANSFORMER_ID : String = "dan_any.transformer.5dm-json"

///|
pub struct FiveDmJsonTransformer {
  embed : @adapter_api.ExportEmbedPolicy
}

///|
pub fn FiveDmJsonTransformer::new() -> Self {
  { embed: @adapter_api.ExportEmbedPolicy::Embed }
}

///|
pub fn FiveDmJsonTransformer::with_options(
  embed : @adapter_api.ExportEmbedPolicy,
) -> Self {
  { embed, }
}

///|
pub impl @adapter_api.DanmakuTransformer for FiveDmJsonTransformer with fn info(
  self,
) -> @adapter_api.AdapterInfo {
  ignore(self)
  {
    id: FIVEDM_JSON_TRANSFORMER_ID,
    version: FIVEDM_ADAPTER_VERSION,
    platform: FIVEDM_PLATFORM,
    carrier: "json",
    format_version: None,
    source: None,
  }
}

///|
fn json_seconds(ms : UInt32) -> @jsonlib.Json {
  let text = @time.format_seconds_text(ms)
  @jsonlib.Json::number(ms.to_double() / 1000.0, repr=text)
}

///|
fn placement_to_type(p : @v3.Placement) -> Int {
  match p {
    @v3.PLACEMENT_TOP => 1
    @v3.PLACEMENT_BOTTOM => 2
    _ => 0
  }
}

///|
fn export_type_json(
  ext_map : Map[String, @jsonlib.Json],
  placement : @v3.Placement,
) -> @jsonlib.Json {
  let fallback = @jsonlib.Json::number(
    placement_to_type(placement).to_double(),
  )
  match ext_map.get("type") {
    Some(j) =>
      match parse_type_value(Some(j)) {
        Some(p) => if p == placement { j } else { fallback }
        None => fallback
      }
    None => fallback
  }
}

///|
fn export_color_json(
  ext_map : Map[String, @jsonlib.Json],
  color_argb : UInt32?,
) -> @jsonlib.Json {
  let fallback = match color_argb {
    Some(c) => @jsonlib.Json::number((c & 0xFFFFFFU).to_double())
    None => @jsonlib.Json::number(16777215.0)
  }
  match ext_map.get("color") {
    Some(j) =>
      match color_argb {
        Some(c) =>
          match parse_five_dm_color_opt(Some(j)) {
            Some((argb, _)) => if argb == c { j } else { fallback }
            None => fallback
          }
        None => fallback
      }
    None => fallback
  }
}

///|
fn export_user(
  ext_map : Map[String, @jsonlib.Json],
  d : @v3.Danmaku,
) -> String {
  let canonical_id : String? = match d.author {
    Some(a) =>
      match a.id {
        Some(id) => if valid_user_text(id.id) { Some(id.id) } else { None }
        None => None
      }
    None => None
  }
  let canonical = match canonical_id {
    Some(id) => id
    None => "0"
  }
  match ext_map.get("user") {
    Some(@jsonlib.Json::String(s)) => {
      let extra_id : String? = if valid_user_text(s) { Some(s) } else { None }
      match (extra_id, canonical_id) {
        (None, None) => s
        (Some(a), Some(b)) => if a == b { s } else { canonical }
        _ => canonical
      }
    }
    _ => canonical
  }
}

///|
fn is_canonical_uint_text(id : String) -> Bool {
  let n = id.length()
  if n == 0 || n > 15 {
    return false
  }
  if n > 1 && id.get_char(0) == Some('0') {
    return false
  }
  for i in 0..<n {
    match id.get_char(i) {
      Some(c) if c >= '0' && c <= '9' => ()
      _ => return false
    }
  }
  true
}

///|
fn export_record_id_json(id : String) -> @jsonlib.Json {
  if is_canonical_uint_text(id) {
    match @json_ext.parse_int64_str(id) {
      Some(v) if v >= 0L && v.to_string() == id =>
        @jsonlib.Json::number(v.to_double(), repr=id)
      _ => @jsonlib.Json::string(id)
    }
  } else {
    @jsonlib.Json::string(id)
  }
}

///|
fn official_5dm_source_id(
  origin : @v3.OriginRecord?,
  kind : @dan_any.OriginKind,
) -> String? {
  match kind {
    @dan_any.OriginKind::Native =>
      match origin {
        Some(o) =>
          match o.source_danmaku {
            Some(sd) =>
              if sd.domain == FIVEDM_PLATFORM && sd.id != "" {
                Some(sd.id)
              } else {
                None
              }
            None => None
          }
        None => None
      }
    _ => None
  }
}

///|
/// 分片导出会话：逐条投影到 data 数组，完成后序列化根对象。
pub struct FiveDmJsonExportSession {
  batch : @v3.DanmakuBundle
  embed : @adapter_api.ExportEmbedPolicy
  origin_by_record : Map[String, @v3.OriginRecord]
  mut media_id : String
  rows : Array[@jsonlib.Json]
  records_rows : Array[@jsonlib.Json]
  mut cursor : Int
  total : Int
}

///|
pub fn FiveDmJsonExportSession::new(
  transformer : FiveDmJsonTransformer,
  batch : @v3.DanmakuBundle,
) -> FiveDmJsonExportSession raise {
  let origin_by_record = @dan_any.select_primary_origins(
    batch,
    FIVEDM_PLATFORM,
    "5dm.json",
  )
  {
    batch,
    embed: transformer.embed,
    origin_by_record,
    media_id: "",
    rows: [],
    records_rows: [],
    cursor: 0,
    total: batch.records.length(),
  }
}

///|
pub fn FiveDmJsonExportSession::step(
  self : FiveDmJsonExportSession,
  budget : Int,
) -> @adapter_api.ExportStep raise {
  let limit = if budget <= 0 {
    self.total
  } else if self.cursor + budget > self.total {
    self.total
  } else {
    self.cursor + budget
  }
  while self.cursor < limit {
    let r = self.batch.records[self.cursor]
    self.cursor = self.cursor + 1
    @progress.report_advance()
    let d = match r.data {
      Some(d) => d
      None => continue
    }
    let origin = self.origin_by_record.get(r.id)
    match origin {
      Some(o) =>
        match @json_ext.origin_source_media(self.batch.origin_metas, o) {
          Some(m) =>
            if self.media_id == "" && m.media_id != "" {
              self.media_id = m.media_id
            }
          None => ()
        }
      None => ()
    }
    let kind = @dan_any.classify_origin_opt(self.batch.origin_metas, origin, FIVEDM_PLATFORM, "5dm.json")
    let is_native_5dm = kind is @dan_any.OriginKind::Native
    let ext_map : Map[String, @jsonlib.Json] = if is_native_5dm {
      match origin {
        Some(o) => @json_ext.read_origin_ext_object(self.batch.origin_metas, o, FIVEDM_EXT_EXTRA)
        None => Map([])
      }
    } else {
      Map([])
    }
    let position_ms = match d.time {
      Some(t) => t.position_ms
      None => 0U
    }
    let placement = match d.appearance {
      Some(a) => a.placement
      None => @v3.PLACEMENT_UNSPECIFIED
    }
    let color_argb : UInt32? = match d.appearance {
      Some(a) =>
        match a.font {
          Some(f) => f.color_argb
          None => None
        }
      None => None
    }
    let content = @text.content_text(d.content)
    let carrier : String? = match @dan_any.resolve_carrier_action(
      origin,
      kind,
      self.embed, metas=self.batch.origin_metas) {
      @dan_any.CarrierAction::Embed => Some(@dan_any.encode_embedded(r))
      @dan_any.CarrierAction::Lossy => Some(@dan_any.LOSSY)
      @dan_any.CarrierAction::Omit => None
    }
    let time_json = json_seconds(position_ms)
    let row : Array[@jsonlib.Json] = [
      time_json,
      export_type_json(ext_map, placement),
      export_color_json(ext_map, color_argb),
      @jsonlib.Json::string(export_user(ext_map, d)),
      @jsonlib.Json::string(content),
    ]
    match carrier {
      Some(v) => row.push(@jsonlib.Json::string(v))
      None => ()
    }
    self.rows.push(@jsonlib.Json::array(row))
    let record_id_json = match official_5dm_source_id(origin, kind) {
      Some(id) => export_record_id_json(id)
      None => @jsonlib.Json::null()
    }
    self.records_rows.push(
      @json_ext.jobj([
        ("id", record_id_json),
        ("time", time_json),
        ("text", @jsonlib.Json::string(content)),
      ]),
    )
  }
  if self.cursor < self.total {
    return @adapter_api.ExportStep::Running(self.cursor, self.total)
  }
  let root_pairs : Array[(String, @jsonlib.Json)] = []
  if self.embed != @adapter_api.ExportEmbedPolicy::Pure {
    let info = @dan_any.ClientInfo::for_transformer(
      FIVEDM_JSON_TRANSFORMER_ID,
      FIVEDM_ADAPTER_VERSION,
      self.media_id,
    )
    let info_fields : Array[(String, @jsonlib.Json)] = []
    for pair in info.fields() {
      info_fields.push((pair.0, @jsonlib.Json::string(pair.1)))
    }
    root_pairs.push((@dan_any.DAN_ANY_KEY, @json_ext.jobj(info_fields)))
  }
  root_pairs.push(("code", @jsonlib.Json::number(0.0)))
  root_pairs.push(("records", @jsonlib.Json::array(self.records_rows)))
  root_pairs.push(("data", @jsonlib.Json::array(self.rows)))
  let root = @json_ext.jobj(root_pairs)
  @adapter_api.ExportStep::Done(utf8(root.stringify()))
}

///|
pub fn FiveDmJsonExportSession::new_with_config(
  t : FiveDmJsonTransformer,
  batch : @v3.DanmakuBundle,
  config : Bytes,
) -> FiveDmJsonExportSession raise {
  let policy = @adapter_api.decode_embed_policy_export_option(
    @adapter_api.DanmakuTransformer::info(t).id,
    config,
  )
  let effective = match policy {
    Some(p) => FiveDmJsonTransformer::with_options(p)
    None => t
  }
  FiveDmJsonExportSession::new(effective, batch)
}

///|
pub impl @adapter_api.DanmakuTransformer for FiveDmJsonTransformer with fn export_bytes(
  self,
  batch : @v3.DanmakuBundle,
) -> Bytes raise {
  let session = FiveDmJsonExportSession::new(self, batch)
  match session.step(0) {
    @adapter_api.ExportStep::Done(bytes) => bytes
    @adapter_api.ExportStep::Running(_, _) => Bytes::make(0, b'\x00')
  }
}

///|
pub impl @adapter_api.DanmakuTransformer for FiveDmJsonTransformer with fn export_bytes_with_config(
  self,
  batch : @v3.DanmakuBundle,
  config : Bytes,
) -> Bytes raise {
  let session = FiveDmJsonExportSession::new_with_config(self, batch, config)
  match session.step(0) {
    @adapter_api.ExportStep::Done(bytes) => bytes
    @adapter_api.ExportStep::Running(_, _) => Bytes::make(0, b'\x00')
  }
}
