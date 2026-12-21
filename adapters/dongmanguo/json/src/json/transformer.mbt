// 动漫共和国弹幕 JSON 导出 Transformer。
//
// 输出（官方 /comment/danmaku 响应同构；省略 timestamp/requestId）：
//   {"dan_any":{client,impl,version,transformer,transformer_version,data},
//    "code":200,"success":true,"msg":"操作成功",
//    "data":{"list":[items],"poolKey":"video:<media_id>","total":N}}
// 原生记录按 dongmanguo.extra 回放未改动的平台字段；跨格式/恢复记录从标准语义生成
// 并写 dan_any 内嵌载体（Embed 写 hex，Lossy 写 "lossy"，Pure 省略根与逐条 dan_any）。

///|
pub const DONGMANGUO_JSON_TRANSFORMER_ID : String =
  "dan_any.transformer.dongmanguo-json"

///|
pub struct DongmanguoJsonTransformer {
  /// 无源记录或恢复记录的语义转换模式
  embed : @adapter_api.ExportEmbedPolicy
}

///|
pub fn DongmanguoJsonTransformer::new() -> Self {
  { embed: @adapter_api.ExportEmbedPolicy::Embed, }
}

///|
pub fn DongmanguoJsonTransformer::with_options(
  embed : @adapter_api.ExportEmbedPolicy,
) -> Self {
  { embed, }
}

///|
pub impl @adapter_api.DanmakuTransformer for DongmanguoJsonTransformer with fn info(
  self,
) -> @adapter_api.AdapterInfo {
  ignore(self)
  {
    id: DONGMANGUO_JSON_TRANSFORMER_ID,
    version: DONGMANGUO_ADAPTER_VERSION,
    platform: DONGMANGUO_PLATFORM,
    carrier: "json",
    format_version: None,
    source: None,
  }
}

///|
fn record_color(d : @v3.Danmaku) -> (UInt32, UInt32?) {
  let mut color_argb : UInt32 = DONGMANGUO_DEF_COLOR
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
fn record_size_px(d : @v3.Danmaku) -> UInt32? {
  match d.appearance {
    Some(a) =>
      match a.font {
        Some(f) => f.size_px
        None => None
      }
    None => None
  }
}

///|
fn record_author_id(d : @v3.Danmaku) -> String? {
  match d.author {
    Some(a) =>
      match a.id {
        Some(id) =>
          if id.domain == DONGMANGUO_PLATFORM && id.id != "" && id.id != "0" {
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
fn record_advanced(d : @v3.Danmaku) -> Bool {
  match d.classification {
    Some(c) =>
      c.tags.contains(@v3.Tag::TAG_ADVANCED) &&
      !c.tags.contains(@v3.Tag::TAG_DOWNGRADED)
    None => false
  }
}

///|
/// 官方字号档位只有 18/25/36；其它标准 size_px 按官方 fromWire 回退 Medium=25。
fn size_to_wire(size_px : UInt32?) -> UInt32 {
  match size_px {
    Some(18U) => 18U
    Some(25U) => 25U
    Some(36U) => 36U
    _ => DONGMANGUO_DEF_FONTSIZE
  }
}

///|
/// 0xAARRGGBB → 官方颜色字符串：不透明写 #RRGGBB，否则写 #AARRGGBB（大写）。
fn color_to_hex(argb : UInt32) -> String {
  let digits = "0123456789ABCDEF"
  let alpha : UInt32 = (argb >> 24) & 0xFFU
  let mut out = "#"
  let shifts : Array[Int] = if alpha == 0xFFU {
    [20, 16, 12, 8, 4, 0]
  } else {
    [28, 24, 20, 16, 12, 8, 4, 0]
  }
  for shift in shifts {
    let nib = ((argb >> shift) & 15U).reinterpret_as_int()
    out = out + digits[nib:nib + 1].to_owned()
  }
  out
}

///|
fn scalar_text_of(m : Map[String, @jsonlib.Json], key : String) -> String? {
  match m.get(key) {
    Some(@jsonlib.Json::Number(_, ..)) | Some(@jsonlib.Json::String(_)) =>
      @json_ext.json_scalar_text(m.get(key))
    _ => None
  }
}

///|
fn raw_id_text(m : Map[String, @jsonlib.Json]) -> String? {
  match scalar_text_of(m, "id") {
    Some(s) => if s == "" { None } else { Some(s) }
    None => None
  }
}

///|
fn raw_author_semantic(m : Map[String, @jsonlib.Json]) -> String? {
  match scalar_text_of(m, "author") {
    Some(s) => if s == "" || s == "0" { None } else { Some(s) }
    None => None
  }
}

///|
fn current_platform_id(origin : @v3.OriginRecord?) -> String? {
  match origin {
    Some(o) =>
      match o.source_danmaku {
        Some(sd) =>
          if sd.domain == DONGMANGUO_PLATFORM && sd.id != "" {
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
fn raw_skin_active(m : Map[String, @jsonlib.Json]) -> Bool {
  match scalar_text_of(m, "skinId") {
    Some(s) => {
      let t = s.trim().to_owned()
      t != "" && t != "0"
    }
    None => false
  }
}

///|
fn is_known_key(k : String) -> Bool {
  if k == @dan_any.DAN_ANY_KEY {
    return true
  }
  match k {
    "id"
    | "text"
    | "time"
    | "type"
    | "color"
    | "author"
    | "likes"
    | "fontSize"
    | "skinId"
    | "effect"
    | "authorType"
    | "isSelf"
    | "canReport"
    | "canBlock"
    | "reportableTarget"
    | "liked" => true
    _ => false
  }
}

///|
/// 读 origin 的 dongmanguo.extra（保 number repr）。
fn read_dongmanguo_extra(o : @v3.OriginRecord) -> Map[String, @jsonlib.Json] {
  let mut found : Map[String, @jsonlib.Json] = Map([])
  for e in o.extensions {
    if e.payload_type == DONGMANGUO_EXT_EXTRA {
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
fn build_item(
  r : @v3.DanmakuRecord,
  d : @v3.Danmaku,
  origin : @v3.OriginRecord?,
  is_native : Bool,
  extra : Map[String, @jsonlib.Json],
  carrier : @dan_any.CarrierAction,
  text : String,
  position_ms : UInt32,
  color_argb : UInt32,
  opacity : UInt32?,
  placement : @v3.Placement,
  size_px : UInt32?,
  advanced : Bool,
) -> @jsonlib.Json raise {
  let item_map : Map[String, @jsonlib.Json] = Map([])
  // 保留平台未知键（已知键由下面按语义重建）
  for k in extra.keys() {
    if !is_known_key(k) {
      item_map[k] = extra[k]
    }
  }
  let cur_id = if is_native {
    match current_platform_id(origin) {
      Some(s) => s
      None => ""
    }
  } else {
    ""
  }
  let raw_id = match raw_id_text(extra) {
    Some(s) => s
    None => ""
  }
  if raw_id == cur_id {
    match extra.get("id") {
      Some(v) => item_map["id"] = v
      None => item_map["id"] = @jsonlib.Json::string("")
    }
  } else {
    item_map["id"] = @jsonlib.Json::string(cur_id)
  }
  let cur_author = if is_native {
    match record_author_id(d) {
      Some(s) => s
      None => ""
    }
  } else {
    ""
  }
  let raw_author = match raw_author_semantic(extra) {
    Some(s) => s
    None => ""
  }
  if raw_author == cur_author {
    match extra.get("author") {
      Some(v) => item_map["author"] = v
      None => item_map["author"] = @jsonlib.Json::string("")
    }
  } else {
    item_map["author"] = @jsonlib.Json::string(cur_author)
  }
  item_map["text"] = @jsonlib.Json::string(text)
  // 时间：语义未变时保留原 number/string 形态
  item_map["time"] = match extra.get("time") {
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
  let current_type7_advanced = advanced &&
    placement is @v3.PLACEMENT_SCROLL_RTL &&
    is_advanced_text(text)
  let current_type_num : Int64 = if current_type7_advanced {
    7L
  } else {
    type_of_placement(placement).to_int64()
  }
  let raw_type_num : Int64? = match extra.get("type") {
    None | Some(@jsonlib.Json::Null) => Some(0L)
    Some(v) => checked_int64(Some(v))
  }
  let replay_raw_type = match raw_type_num {
    Some(n) if n == current_type_num => true
    // type=7 但文本不带 [] 时官方按普通滚动处理；保留原始 7 保持原生形态
    Some(7L) if current_type_num == 0L && !advanced && !is_advanced_text(text) =>
      true
    _ => false
  }
  if replay_raw_type {
    match extra.get("type") {
      Some(v) => item_map["type"] = v
      None =>
        if current_type_num != 0L {
          item_map["type"] = @jsonlib.Json::number(current_type_num.to_double())
        }
    }
  } else {
    item_map["type"] = @jsonlib.Json::number(current_type_num.to_double())
  }
  let eff = effective_color_argb(color_argb, opacity)
  item_map["color"] = match extra.get("color") {
    Some(@jsonlib.Json::String(raw)) =>
      match parse_hex_argb(raw) {
        Some(pair) =>
          if effective_color_argb(pair.0, pair.1) == eff {
            @jsonlib.Json::string(raw)
          } else {
            @jsonlib.Json::string(color_to_hex(eff))
          }
        None => @jsonlib.Json::string(color_to_hex(eff))
      }
    _ => @jsonlib.Json::string(color_to_hex(eff))
  }
  let wire_size = size_to_wire(size_px)
  item_map["fontSize"] = match extra.get("fontSize") {
    Some(v) =>
      match checked_int64(Some(v)) {
        Some(n) =>
          if n == 0L || n == wire_size.to_int64() {
            if n == wire_size.to_int64() {
              v
            } else {
              @jsonlib.Json::number(wire_size.to_double())
            }
          } else {
            @jsonlib.Json::number(wire_size.to_double())
          }
        None => @jsonlib.Json::number(wire_size.to_double())
      }
    None => @jsonlib.Json::number(wire_size.to_double())
  }
  item_map["likes"] = match extra.get("likes") {
    Some(v) => v
    None => @jsonlib.Json::number(0.0)
  }
  // effect：原生特效仅在当前仍标记 advanced 时保留；否则清空，避免重导入回加强制高级语义
  match extra.get("effect") {
    Some(@jsonlib.Json::String(s)) =>
      if is_known_effect(s) {
        if advanced {
          item_map["effect"] = @jsonlib.Json::string(s)
        }
      } else {
        item_map["effect"] = @jsonlib.Json::string(s)
      }
    Some(v) => item_map["effect"] = v
    None => ()
  }
  // skinId：原生皮肤仅在当前仍标记 advanced 时保留；否则写 "0"
  if raw_skin_active(extra) && !advanced {
    item_map["skinId"] = @jsonlib.Json::string("0")
  } else {
    match extra.get("skinId") {
      Some(v) => item_map["skinId"] = v
      None => item_map["skinId"] = @jsonlib.Json::string("0")
    }
  }
  item_map["authorType"] = match extra.get("authorType") {
    Some(v) => v
    None => @jsonlib.Json::string("user")
  }
  item_map["isSelf"] = match extra.get("isSelf") {
    Some(v) => v
    None => @jsonlib.Json::boolean(false)
  }
  item_map["canReport"] = match extra.get("canReport") {
    Some(v) => v
    None => @jsonlib.Json::boolean(false)
  }
  item_map["canBlock"] = match extra.get("canBlock") {
    Some(v) => v
    None => @jsonlib.Json::boolean(false)
  }
  item_map["reportableTarget"] = match extra.get("reportableTarget") {
    Some(v) => v
    None => @jsonlib.Json::boolean(false)
  }
  match extra.get("liked") {
    Some(v) => item_map["liked"] = v
    None => ()
  }
  match carrier {
    @dan_any.CarrierAction::Embed =>
      item_map[@dan_any.DAN_ANY_KEY] = @jsonlib.Json::string(
        @dan_any.encode_embedded(r),
      )
    @dan_any.CarrierAction::Lossy =>
      item_map[@dan_any.DAN_ANY_KEY] = @jsonlib.Json::string(@dan_any.LOSSY)
    @dan_any.CarrierAction::Omit => ()
  }
  @jsonlib.Json::object(item_map)
}

///|
/// 分片导出会话：状态由闭包捕获，每片最多处理 budget 条记录。
pub struct DongmanguoJsonExportSession {
  step_fn : (Int32) -> @adapter_api.ExportStep raise
}

///|
pub fn DongmanguoJsonExportSession::new(
  t : DongmanguoJsonTransformer,
  batch : @v3.DanmakuBundle,
) -> DongmanguoJsonExportSession raise {
  DongmanguoJsonExportSession::new_with_state(t, batch)
}

///|
fn DongmanguoJsonExportSession::new_with_state(
  t : DongmanguoJsonTransformer,
  batch : @v3.DanmakuBundle,
) -> DongmanguoJsonExportSession raise {
  let origin_by_record = @dan_any.select_primary_origins(
    batch,
    DONGMANGUO_PLATFORM,
    DONGMANGUO_FORMAT,
  )
  let mut media_id = "0"
  let items : Array[@jsonlib.Json] = []
  let total = batch.records.length()
  let mut cursor = 0
  let finish = fn() -> Bytes raise {
    let root_pairs : Array[(String, @jsonlib.Json)] = []
    if t.embed != @adapter_api.ExportEmbedPolicy::Pure {
      let info = @dan_any.ClientInfo::for_transformer(
        DONGMANGUO_JSON_TRANSFORMER_ID,
        DONGMANGUO_ADAPTER_VERSION,
        media_id,
      )
      let info_fields : Array[(String, @jsonlib.Json)] = []
      for pair in info.fields() {
        info_fields.push((pair.0, @jsonlib.Json::string(pair.1)))
      }
      root_pairs.push((@dan_any.DAN_ANY_KEY, @json_ext.jobj(info_fields)))
    }
    root_pairs.push(("code", @jsonlib.Json::number(200.0)))
    root_pairs.push(("success", @jsonlib.Json::boolean(true)))
    root_pairs.push(("msg", @jsonlib.Json::string("操作成功")))
    let data_fields : Array[(String, @jsonlib.Json)] = [
      ("list", @jsonlib.Json::array(items)),
      ("poolKey", @jsonlib.Json::string("video:" + media_id)),
      ("total", @jsonlib.Json::number(items.length().to_double())),
    ]
    root_pairs.push(("data", @json_ext.jobj(data_fields)))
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
        DONGMANGUO_PLATFORM,
        DONGMANGUO_FORMAT,
      )
      let is_native = kind is @dan_any.OriginKind::Native
      let extra = if is_native {
        match origin {
          Some(o) => read_dongmanguo_extra(o)
          None => Map([])
        }
      } else {
        Map([])
      }
      let text = @text.record_text(r)
      let (color_argb, opacity) = record_color(d)
      let placement = record_placement(d)
      let position_ms = match d.time {
        Some(t) => t.position_ms
        None => 0U
      }
      let carrier = @dan_any.resolve_carrier_action(origin, kind, t.embed, metas=batch.origin_metas)
      items.push(
        build_item(
          r,
          d,
          origin,
          is_native,
          extra,
          carrier,
          text,
          position_ms,
          color_argb,
          opacity,
          placement,
          record_size_px(d),
          record_advanced(d),
        ),
      )
    }
    if cursor < total {
      return @adapter_api.ExportStep::Running(cursor, total)
    }
    @adapter_api.ExportStep::Done(finish())
  }
  { step_fn, }
}

///|
pub fn DongmanguoJsonExportSession::step(
  self : DongmanguoJsonExportSession,
  budget : Int32,
) -> @adapter_api.ExportStep raise {
  (self.step_fn)(budget)
}

///|
pub impl @adapter_api.DanmakuTransformer for DongmanguoJsonTransformer with fn export_bytes(
  self,
  batch : @v3.DanmakuBundle,
) -> Bytes raise {
  let session = DongmanguoJsonExportSession::new(self, batch)
  match session.step(0) {
    @adapter_api.ExportStep::Done(bytes) => bytes
    @adapter_api.ExportStep::Running(_, _) => Bytes::make(0, b'\x00')
  }
}

///|
pub fn DongmanguoJsonExportSession::new_with_config(
  t : DongmanguoJsonTransformer,
  batch : @v3.DanmakuBundle,
  config : Bytes,
) -> DongmanguoJsonExportSession raise {
  let policy = @adapter_api.decode_embed_policy_export_option(
    @adapter_api.DanmakuTransformer::info(t).id,
    config,
  )
  let effective = match policy {
    Some(p) => DongmanguoJsonTransformer::with_options(p)
    None => t
  }
  DongmanguoJsonExportSession::new(effective, batch)
}

///|
pub impl @adapter_api.DanmakuTransformer for DongmanguoJsonTransformer with fn export_bytes_with_config(
  self,
  batch : @v3.DanmakuBundle,
  config : Bytes,
) -> Bytes raise {
  let session = DongmanguoJsonExportSession::new_with_config(self, batch, config)
  match session.step(0) {
    @adapter_api.ExportStep::Done(bytes) => bytes
    @adapter_api.ExportStep::Running(_, _) => Bytes::make(0, b'\x00')
  }
}
