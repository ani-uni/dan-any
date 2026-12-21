// Lanerc 弹幕 JSON 导出 Transformer。
//
// 输出：
//   {"dan_any":{client,impl,version,transformer,transformer_version,data},
//    "old_barrages":[...], "new_barrages":[...]}
// 原生 lanerc 记录按 lanerc.extra 还原 bucket/position/bcolor/id；跨格式记录进入
// new_barrages 并按标准语义生成字段，携带 dan_any 内嵌载体（Embed 写 hex，
// Lossy 写 "lossy"，Pure 省略根与逐条 dan_any）。

///|
pub const LANERC_JSON_TRANSFORMER_ID : String = "dan_any.transformer.lanerc-json"

///|
pub struct LanercJsonTransformer {
  /// 无 lanerc 来源记录的语义转换模式
  embed : @adapter_api.ExportEmbedPolicy
}

///|
pub fn LanercJsonTransformer::new() -> Self {
  { embed: @adapter_api.ExportEmbedPolicy::Embed, }
}

///|
/// 指定无来源记录的语义转换模式（Embed/Lossy/Pure）
pub fn LanercJsonTransformer::with_options(
  embed : @adapter_api.ExportEmbedPolicy,
) -> Self {
  { embed, }
}

///|
pub impl @adapter_api.DanmakuTransformer for LanercJsonTransformer with fn info(
  self,
) -> @adapter_api.AdapterInfo {
  ignore(self)
  {
    id: LANERC_JSON_TRANSFORMER_ID,
    version: LANERC_ADAPTER_VERSION,
    platform: LANERC_PLATFORM,
    carrier: "json",
    format_version: None,
    source: None,
  }
}

///|
fn lanerc_json_seconds(ms : UInt32) -> @jsonlib.Json {
  let text = @time.format_seconds_text(ms)
  @jsonlib.Json::number(ms.to_double() / 1000.0, repr=text)
}

///|
fn lanerc_format_argb_hex(argb : UInt32) -> String {
  let digits : Array[Char] = [
    '0', '1', '2', '3', '4', '5', '6', '7', '8', '9', 'A', 'B', 'C', 'D', 'E', 'F',
  ]
  let mut out = "#"
  for shift in [28, 24, 20, 16, 12, 8, 4, 0] {
    out = out + digits[((argb >> shift) & 0xF).reinterpret_as_int()].to_string()
  }
  out
}

///|
fn lanerc_cross_bcolor(d : @v3.Danmaku) -> @jsonlib.Json {
  let mut color_argb : UInt32 = LANERC_DEF_COLOR
  let mut opacity : UInt? = None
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
  let has_alpha = match opacity {
    Some(o) => o < 100U
    None => false
  }
  if has_alpha {
    @jsonlib.Json::string(lanerc_format_argb_hex(color_argb))
  } else {
    @jsonlib.Json::string(@json_ext.format_hex_color(color_argb))
  }
}

///|
fn lanerc_placement_position(d : @v3.Danmaku) -> Int {
  match d.appearance {
    Some(a) =>
      match a.placement {
        @v3.PLACEMENT_TOP => 1
        @v3.PLACEMENT_BOTTOM => 2
        _ => 0
      }
    None => 0
  }
}

///|
/// 分片导出会话：状态由闭包捕获，每片最多处理 budget 条记录。
pub struct LanercJsonExportSession {
  step_fn : (Int) -> @adapter_api.ExportStep raise
}

///|
pub fn LanercJsonExportSession::new(
  t : LanercJsonTransformer,
  batch : @v3.DanmakuBundle,
) -> LanercJsonExportSession raise {
  LanercJsonExportSession::new_with_state(t, batch)
}

///|
fn read_lanerc_extra(o : @v3.OriginRecord) -> Map[String, @jsonlib.Json] {
  let mut found : Map[String, @jsonlib.Json] = Map([])
  for e in o.extensions {
    if e.payload_type == LANERC_EXT_EXTRA {
      let r : Result[Unit, Error] = try {
        match @jsonlib.parse(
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
fn LanercJsonExportSession::new_with_state(
  t : LanercJsonTransformer,
  batch : @v3.DanmakuBundle,
) -> LanercJsonExportSession raise {
  let origin_by_record = @dan_any.select_primary_origins(
    batch,
    LANERC_PLATFORM,
    LANERC_FORMAT,
  )
  let mut media_id = "0"
  let old_items : Array[@jsonlib.Json] = []
  let new_items : Array[@jsonlib.Json] = []
  let total = batch.records.length()
  let mut cursor = 0
  let finish = fn() -> Bytes raise {
    let root_pairs : Array[(String, @jsonlib.Json)] = []
    if t.embed != @adapter_api.ExportEmbedPolicy::Pure {
      let info = @dan_any.ClientInfo::for_transformer(
        LANERC_JSON_TRANSFORMER_ID,
        LANERC_ADAPTER_VERSION,
        media_id,
      )
      let info_fields : Array[(String, @jsonlib.Json)] = []
      for pair in info.fields() {
        info_fields.push((pair.0, @jsonlib.Json::string(pair.1)))
      }
      root_pairs.push((@dan_any.DAN_ANY_KEY, @json_ext.jobj(info_fields)))
    }
    root_pairs.push(("old_barrages", @jsonlib.Json::array(old_items)))
    root_pairs.push(("new_barrages", @jsonlib.Json::array(new_items)))
    let root = @json_ext.jobj(root_pairs)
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
      let content = match d.content {
        Some(c) =>
          match c.body {
            @v3.DanmakuContent_Body::Text(text) => text
            @v3.DanmakuContent_Body::Native(data) =>
              @utf8.decode(data.clamped_view())
            _ => ""
          }
        None => ""
      }
      let position_ms = match d.time {
        Some(t) => t.position_ms
        None => 0U
      }
      let second_json = lanerc_json_seconds(position_ms)
      let kind = @dan_any.classify_origin_opt(batch.origin_metas, origin,
        LANERC_PLATFORM,
        LANERC_FORMAT,
      )
      let mut bucket = "new"
      let mut position_json = @jsonlib.Json::number(
        lanerc_placement_position(d).to_double(),
      )
      let mut bcolor_json = lanerc_cross_bcolor(d)
      let mut id_json = @jsonlib.Json::null()
      let is_native_lanerc = kind is @dan_any.OriginKind::Native
      if is_native_lanerc {
        let extra = match origin {
          Some(o) => read_lanerc_extra(o)
          None => Map([])
        }
        match extra.get("bucket") {
          Some(@jsonlib.Json::String(s)) =>
            if s == "old" {
              bucket = "old"
            } else {
              bucket = "new"
            }
          _ => ()
        }
        match extra.get("position") {
          Some(@jsonlib.Json::Null) | None => ()
          Some(v) => position_json = v
        }
        match extra.get("bcolor") {
          Some(@jsonlib.Json::Null) | None => ()
          Some(v) => bcolor_json = v
        }
        match extra.get("id") {
          Some(@jsonlib.Json::Null) | None => id_json = @jsonlib.Json::null()
          Some(v) =>
            match v {
              @jsonlib.Json::String(s) =>
                id_json = if s == "" {
                  @jsonlib.Json::null()
                } else {
                  @jsonlib.Json::string(s)
                }
              @jsonlib.Json::Number(_, ..) => id_json = v
              _ => id_json = @jsonlib.Json::null()
            }
        }
      }
      let dan_any_json : @jsonlib.Json? = match @dan_any.resolve_carrier_action(
        origin,
        kind,
        t.embed, metas=batch.origin_metas) {
        @dan_any.CarrierAction::Embed =>
          Some(@jsonlib.Json::string(@dan_any.encode_embedded(r)))
        @dan_any.CarrierAction::Lossy =>
          Some(@jsonlib.Json::string(@dan_any.LOSSY))
        @dan_any.CarrierAction::Omit => None
      }
      let fields : Array[(String, @jsonlib.Json)] = [
        ("id", id_json),
        ("second", second_json),
        ("content", @jsonlib.Json::string(content)),
        ("position", position_json),
        ("bcolor", bcolor_json),
      ]
      match dan_any_json {
        Some(v) => fields.push((@dan_any.DAN_ANY_KEY, v))
        None => ()
      }
      let item = @json_ext.jobj(fields)
      if bucket == "old" {
        old_items.push(item)
      } else {
        new_items.push(item)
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
pub fn LanercJsonExportSession::step(
  self : LanercJsonExportSession,
  budget : Int,
) -> @adapter_api.ExportStep raise {
  (self.step_fn)(budget)
}

///|
pub impl @adapter_api.DanmakuTransformer for LanercJsonTransformer with fn export_bytes(
  self,
  batch : @v3.DanmakuBundle,
) -> Bytes raise {
  let session = LanercJsonExportSession::new(self, batch)
  match session.step(0) {
    @adapter_api.ExportStep::Done(bytes) => bytes
    @adapter_api.ExportStep::Running(_, _) => Bytes::make(0, b'\x00')
  }
}

///|
pub fn LanercJsonExportSession::new_with_config(
  t : LanercJsonTransformer,
  batch : @v3.DanmakuBundle,
  config : Bytes,
) -> LanercJsonExportSession raise {
  let policy = @adapter_api.decode_embed_policy_export_option(
    @adapter_api.DanmakuTransformer::info(t).id,
    config,
  )
  let effective = match policy {
    Some(p) => LanercJsonTransformer::with_options(p)
    None => t
  }
  LanercJsonExportSession::new(effective, batch)
}

///|
pub impl @adapter_api.DanmakuTransformer for LanercJsonTransformer with fn export_bytes_with_config(
  self,
  batch : @v3.DanmakuBundle,
  config : Bytes,
) -> Bytes raise {
  let session = LanercJsonExportSession::new_with_config(self, batch, config)
  match session.step(0) {
    @adapter_api.ExportStep::Done(bytes) => bytes
    @adapter_api.ExportStep::Running(_, _) => Bytes::make(0, b'\x00')
  }
}
