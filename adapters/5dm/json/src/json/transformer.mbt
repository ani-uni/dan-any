// 5dm 弹幕 JSON 导出转换器。

///|
pub const FIVEDM_JSON_TRANSFORMER_ID : String = "dan_any.transformer.5dm-json"

///|
#derive(Eq, Debug)
pub(all) enum FiveDmEmbedMode {
  Embed
  Lossy
  Pure
}

///|
pub struct FiveDmJsonTransformer {
  embed : FiveDmEmbedMode
}

///|
pub fn FiveDmJsonTransformer::new() -> Self {
  { embed: FiveDmEmbedMode::Embed }
}

///|
pub fn FiveDmJsonTransformer::with_options(embed : FiveDmEmbedMode) -> Self {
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
fn format_seconds_text(ms : UInt32) -> String {
  let sec = ms / 1000U
  let rem = ms % 1000U
  if rem == 0U {
    return sec.to_string()
  }
  let mut frac = rem.to_string()
  while frac.length() < 3 {
    frac = "0" + frac
  }
  let mut end = frac.length()
  while end > 1 && frac.get_char(end - 1) == Some('0') {
    end -= 1
  }
  let mut out = ""
  for i in 0..<end {
    match frac.get_char(i) {
      Some(c) => out = out + c.to_string()
      None => ()
    }
  }
  "\{sec}.\{out}"
}

///|
fn json_seconds(ms : UInt32) -> @jsonlib.Json {
  let text = format_seconds_text(ms)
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
  match ext_map.get("user") {
    Some(@jsonlib.Json::String(s)) => s
    _ =>
      match d.author {
        Some(a) =>
          match a.id {
            Some(id) => if id.id != "" { id.id } else { "0" }
            None => "0"
          }
        None => "0"
      }
  }
}

///|
fn is_native_origin(origin : @v3.OriginRecord?) -> Bool {
  match origin {
    Some(o) => o.platform == FIVEDM_PLATFORM && o.format == "5dm.json"
    None => false
  }
}

///|
/// 分片导出会话：逐条投影到 data 数组，完成后序列化根对象。
pub struct FiveDmJsonExportSession {
  batch : @v3.DanmakuBundle
  embed : FiveDmEmbedMode
  origin_by_record : Map[String, @v3.OriginRecord]
  mut media_id : String
  rows : Array[@jsonlib.Json]
  mut cursor : Int
  total : Int
}

///|
pub fn FiveDmJsonExportSession::new(
  transformer : FiveDmJsonTransformer,
  batch : @v3.DanmakuBundle,
) -> FiveDmJsonExportSession raise {
  let origin_by_record : Map[String, @v3.OriginRecord] = Map([])
  for link in batch.origin_links {
    for att in link.origins {
      for o in batch.origins {
        if o.id == att.origin_id {
          origin_by_record[link.record_id] = o
        }
      }
    }
  }
  {
    batch,
    embed: transformer.embed,
    origin_by_record,
    media_id: "",
    rows: [],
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
        match o.source_media {
          Some(m) =>
            if self.media_id == "" && m.media_id != "" {
              self.media_id = m.media_id
            }
          None => ()
        }
      None => ()
    }
    let ext_map : Map[String, @jsonlib.Json] = match origin {
      Some(o) => @json_ext.read_ext_object(o, FIVEDM_EXT_EXTRA)
      None => Map([])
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
    let has_native_origin = is_native_origin(origin)
    let carrier : String? = if self.embed == FiveDmEmbedMode::Pure {
      None
    } else if has_native_origin {
      match origin {
        Some(o) if @dan_any.is_upgrade_lossy(o) => Some(@dan_any.LOSSY)
        _ => None
      }
    } else {
      match self.embed {
        FiveDmEmbedMode::Embed => Some(@dan_any.encode_embedded(r))
        FiveDmEmbedMode::Lossy => Some(@dan_any.LOSSY)
        FiveDmEmbedMode::Pure => None
      }
    }
    let row : Array[@jsonlib.Json] = [
      json_seconds(position_ms),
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
  }
  if self.cursor < self.total {
    return @adapter_api.ExportStep::Running(self.cursor, self.total)
  }
  let root_pairs : Array[(String, @jsonlib.Json)] = []
  if self.embed != FiveDmEmbedMode::Pure {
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
  let embed = match policy {
    Some(@adapter_api.ExportEmbedPolicy::Lossy) => FiveDmEmbedMode::Lossy
    Some(@adapter_api.ExportEmbedPolicy::Embed) => FiveDmEmbedMode::Embed
    Some(@adapter_api.ExportEmbedPolicy::Pure) => FiveDmEmbedMode::Pure
    None => t.embed
  }
  FiveDmJsonExportSession::new(FiveDmJsonTransformer::with_options(embed), batch)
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
