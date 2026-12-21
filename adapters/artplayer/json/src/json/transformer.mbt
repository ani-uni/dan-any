// ArtPlayer 弹幕 JSON 导出 Transformer（v2 ArtplayerTransformer 字段序 + 官方 scheme 对齐）。
//
// 输出（沿用 v2 包装对象形态，保留根级产物信息位）：
//   {"dan_any":{"client":"dan-any","impl":"mbt","version":"0.1.0",
//               "transformer":"dan_any.transformer.artplayer-json","transformer_version":"0.1.0","data":"<playerID>"},
//    "danmuku":[{"text":"..","time":T,"mode":0|1|2,"color":"#RRGGBB",
//                "border":B,"style":{..},"id":".."[,"dan_any":".."]}, ...]}
//
// 规则（对齐 v2 ArtplayerTransformer，差异见下）：
// - 字段序：text、time、mode、color、border、style（v2 字面量顺序）+ id（见差异 1）。
// - time：position_ms → 秒的十进制原文（"65"/"65.5"/"65.012"，v2 `progress/1000`）。
// - mode：placement_to_mode（Top→1、Bottom→2、其余→0，对齐 v2）。SCROLL_LTR 与
//   UNSPECIFIED 折叠为 0（插件只认 0/1/2）——格式边界；经 artplayer.extra 有原始
//   mode 时优先还原（与当前 Placement 一致才采用）。
// - color：恒 "#"+6 位大写 hex（v2 `#${color.toString(16).toUpperCase()}` 未补零，
//   "#FF"/"#0" 属缺陷；用户 2026-11-28 baha 同类定案修复）。artplayer.color 原始串
//   仅作证据保留：若原串可解析且与当前 color_argb 一致，则原样写出（保留
//   "#RGB" 简写形态）；否则统一重新格式化为 6 位。
// - border/style：从 artplayer.style 扩展还原（v2 `d.extra?.artplayer?.border/style`）；
//   无扩展时 border=false、style={}（v2 对 undefined 的产物即如此）。
// - id：官方 scheme 的 optional `id`（v2 不写）——v3 写记录 id，便于直接还原时
//   保持记录身份稳定（差异 1）。
// - 产物客户端信息：根级 dan_any 键（core ClientInfo 唯一口径）。
// - 格式边界（不可表达，非静默）：send_time 不进导出；size_px 无载体；
//   SCROLL_LTR 折叠为 mode 0。
//
// 反向转换器（2026-11-29 定案，对齐 §22/§23/§27）：
// - 带 artplayer 来源（OriginRecord.format="artplayer.json"）→ 直接还原，无 dan_any 字段；
//   其中 v1/v2 升级产物 + 运行时检出有损（is_upgrade_lossy）→ 强制 "lossy" 标记
// - 无来源记录 → 语义转换：
//   * Embed（默认）：item.dan_any = hex(序列化 DanmakuRecord)
//   * Lossy：item.dan_any = "lossy"（重导入被 LossyReimportRejected 拒绝）

///|
pub const ARTPLAYER_JSON_TRANSFORMER_ID : String = "dan_any.transformer.artplayer-json"

///|
#derive(Eq, Debug)
pub struct ArtplayerJsonTransformer {
  /// 无 artplayer 来源记录的语义转换模式
  embed : @adapter_api.ExportEmbedPolicy
}

///|
pub fn ArtplayerJsonTransformer::new() -> Self {
  { embed: @adapter_api.ExportEmbedPolicy::Embed, }
}

///|
/// 指定无来源记录的语义转换模式（Embed/Lossy/Pure）
pub fn ArtplayerJsonTransformer::with_options(
  embed : @adapter_api.ExportEmbedPolicy,
) -> Self {
  { embed, }
}

///|
pub impl @adapter_api.DanmakuTransformer for ArtplayerJsonTransformer with fn info(
  self,
) -> @adapter_api.AdapterInfo {
  ignore(self)
  {
    id: ARTPLAYER_JSON_TRANSFORMER_ID,
    version: ARTPLAYER_ADAPTER_VERSION,
    platform: "artplayer", carrier: "json", format_version: None, source: None,
  }
}

///|
///|
/// 分片导出会话：状态由闭包捕获（游标 + 原始循环的局部变量），每片最多处理 budget 条记录。
pub struct ArtplayerJsonExportSession {
  step_fn : (Int) -> @adapter_api.ExportStep raise
}

///|
pub fn ArtplayerJsonExportSession::new(t : ArtplayerJsonTransformer, batch : @v3.DanmakuBundle) -> ArtplayerJsonExportSession raise {
  ArtplayerJsonExportSession::new_with_state(t, batch)
}

///|
pub fn ArtplayerJsonExportSession::new_with_state(t : ArtplayerJsonTransformer, batch : @v3.DanmakuBundle) -> ArtplayerJsonExportSession raise {

  let origin_by_record = @dan_any.select_primary_origins(
    batch,
    @common.ARTPLAYER_PLATFORM,
    "artplayer.json",
  )
  let mut player_id = ""
  let danmuku : Array[@jsonlib.Json] = []
  let total = batch.records.length()
  let mut cursor = 0
  let finish = fn() -> Bytes raise {

  let root_pairs : Array[(String, @jsonlib.Json)] = []
  if t.embed != @adapter_api.ExportEmbedPolicy::Pure {
    // ---- 产物客户端信息（根级 dan_any，结构化；core ClientInfo 唯一口径）----
    let info = @common.client_info(
      ARTPLAYER_JSON_TRANSFORMER_ID,
      ARTPLAYER_ADAPTER_VERSION,
      player_id,
    )
    let info_fields : Array[(String, @jsonlib.Json)] = []
    for pair in info.fields() {
      info_fields.push((pair.0, @jsonlib.Json::string(pair.1)))
    }
    root_pairs.push((@dan_any.DAN_ANY_KEY, @json_ext.jobj(info_fields)))
  }
  root_pairs.push(("danmuku", @jsonlib.Json::array(danmuku)))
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
    // ---- 媒体编号（首个带来源媒体的记录）----
    match origin {
      Some(o) =>
        match @json_ext.origin_source_media(batch.origin_metas, o) {
          Some(m) =>
            if player_id == "" && m.media_id != "" {
              player_id = m.media_id
            }
          None => ()
        }
      None => ()
    }
    // ---- 内容 ----
    let content = match d.content {
      Some(c) =>
        match c.body {
          @v3.DanmakuContent_Body::Text(text) => text
          @v3.DanmakuContent_Body::RichText(rich) => {
            let sb = StringBuilder()
            for block in rich.blocks {
              match block.block {
                @v3.RichTextBlock_Block::Text(t) => sb.write_string(t)
                _ => ()
              }
            }
            sb.to_string()
          }
          @v3.DanmakuContent_Body::Native(data) => @utf8.decode(data.clamped_view())
          _ => ""
        }
      None => ""
    }
    // ---- 时间 ----
    let position_ms = match d.time {
      Some(t) => t.position_ms
      None => 0U
    }
    let time_json = @jsonlib.Json::number(
      position_ms.to_double() / 1000.0,
      repr=@common.format_seconds(position_ms),
    )
    // ---- 模式（原始值优先，与当前语义一致才采用）----
    let placement = match d.appearance {
      Some(a) => a.placement
      None => @v3.PLACEMENT_UNSPECIFIED
    }
    let ext_mode : Int? = match origin {
      Some(o) =>
        match @json_ext.read_origin_ext_object(batch.origin_metas, o, @common.ARTPLAYER_EXT_EXTRA).get("mode") {
          Some(@jsonlib.Json::Number(n, ..)) => Some(n.to_int())
          _ => None
        }
      None => None
    }
    let mode = match ext_mode {
      Some(m) =>
        if @common.mode_to_placement(m) == placement {
          m
        } else {
          @common.placement_to_mode(placement)
        }
      None => @common.placement_to_mode(placement)
    }
    // ---- 颜色（原始串可解析且与当前 color_argb 一致 → 保留原形态）----
    let color_argb : UInt32 = match d.appearance {
      Some(a) =>
        match a.font {
          Some(f) =>
            match f.color_argb {
              Some(c) => c
              None => @common.ARTPLAYER_DEF_COLOR
            }
          None => @common.ARTPLAYER_DEF_COLOR
        }
      None => @common.ARTPLAYER_DEF_COLOR
    }
    let raw_color : String? = match origin {
      Some(o) =>
        match @json_ext.read_origin_ext_object(batch.origin_metas, o, @common.ARTPLAYER_EXT_COLOR).get("color") {
          Some(@jsonlib.Json::String(s)) => Some(s)
          _ => None
        }
      None => None
    }
    let color_str = match raw_color {
      Some(s) =>
        match @common.parse_css_hex_color(s) {
          Some(c) if (c & 0xFFFFFFU) == (color_argb & 0xFFFFFFU) => s
          _ => @common.format_hex_color(color_argb)
        }
      None => @common.format_hex_color(color_argb)
    }
    // ---- border / style（artplayer.style 扩展还原；已降级记录不再回放高级样式）----
    let is_downgraded = match d.classification {
      Some(c) => c.tags.contains(@v3.Tag::TAG_DOWNGRADED)
      None => false
    }
    let style_ext = if is_downgraded {
      Map([])
    } else {
      match origin {
        Some(o) => @json_ext.read_origin_ext_object(batch.origin_metas, o, @common.ARTPLAYER_EXT_STYLE)
        None => Map([])
      }
    }
    let border_json : @jsonlib.Json = match style_ext.get("border") {
      Some(@jsonlib.Json::True) => @jsonlib.Json::boolean(true)
      _ => @jsonlib.Json::boolean(false)
    }
    let style_json : @jsonlib.Json = match style_ext.get("style") {
      Some(@jsonlib.Json::Object(_) as o) => o
      _ => @jsonlib.Json::empty_object()
    }
    // ---- 反向转换器 dan_any 字段 ----
    let kind = @dan_any.classify_origin_opt(batch.origin_metas, origin,
      @common.ARTPLAYER_PLATFORM,
      "artplayer.json",
    )
    let action = @dan_any.resolve_carrier_action(origin, kind, t.embed, metas=batch.origin_metas)
    let dan_any_value : String? = match action {
      @dan_any.CarrierAction::Omit => None
      @dan_any.CarrierAction::Embed => Some(@common.encode_dan_any(r))
      @dan_any.CarrierAction::Lossy => Some(@common.ARTPLAYER_LOSSY_FLAG)
    }
    let write_id = match origin {
      Some(o) if @json_ext.origin_platform(batch.origin_metas, o) == @common.ARTPLAYER_PLATFORM &&
        @json_ext.origin_format(batch.origin_metas, o) == "artplayer.json" =>
        (o.source_danmaku is Some(_))
      _ => true
    }
    let fields : Array[(String, @jsonlib.Json)] = [
      ("text", @jsonlib.Json::string(content)),
      ("time", time_json),
      ("mode", @jsonlib.Json::number(mode.to_double())),
      ("color", @jsonlib.Json::string(color_str)),
      ("border", border_json),
      ("style", style_json),
    ]
    if write_id {
      fields.push(("id", @jsonlib.Json::string(r.id)))
    }
    match dan_any_value {
      Some(v) => fields.push((@common.ARTPLAYER_DAN_ANY_FIELD, @jsonlib.Json::string(v)))
      None => ()
    }
    danmuku.push(@json_ext.jobj(fields))
    }
    if cursor < total {
      return @adapter_api.ExportStep::Running(cursor, total)
    }
    @adapter_api.ExportStep::Done(finish())
  }
  { step_fn, }
}

///|
pub fn ArtplayerJsonExportSession::step(
  self : ArtplayerJsonExportSession,
  budget : Int,
) -> @adapter_api.ExportStep raise {
  (self.step_fn)(budget)
}

pub impl @adapter_api.DanmakuTransformer for ArtplayerJsonTransformer with fn export_bytes(
  self,
  batch : @v3.DanmakuBundle,
) -> Bytes raise {
  let session = ArtplayerJsonExportSession::new(self, batch)
  match session.step(0) {
    @adapter_api.ExportStep::Done(bytes) => bytes
    @adapter_api.ExportStep::Running(_, _) => Bytes::make(0, b'\x00')
  }}

///|
pub fn ArtplayerJsonExportSession::new_with_config(
  t : ArtplayerJsonTransformer,
  batch : @v3.DanmakuBundle,
  config : Bytes,
) -> ArtplayerJsonExportSession raise {
  let policy = @adapter_api.decode_embed_policy_export_option(
    @adapter_api.DanmakuTransformer::info(t).id,
    config,
  )
  let effective = match policy {
    Some(p) => ArtplayerJsonTransformer::with_options(p)
    None => t
  }
  ArtplayerJsonExportSession::new(effective, batch)
}

///|
pub impl @adapter_api.DanmakuTransformer for ArtplayerJsonTransformer with fn export_bytes_with_config(
  self,
  batch : @v3.DanmakuBundle,
  config : Bytes,
) -> Bytes raise {
  let session = ArtplayerJsonExportSession::new_with_config(self, batch, config)
  match session.step(0) {
    @adapter_api.ExportStep::Done(bytes) => bytes
    @adapter_api.ExportStep::Running(_, _) => Bytes::make(0, b'\x00')
  }
}
