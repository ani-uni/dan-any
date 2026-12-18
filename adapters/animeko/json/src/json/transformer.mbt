// Animeko 弹幕 JSON 导出 Transformer。
//
// 输出形态 = 官方响应同构：
//   {"danmakuList":[{"id","senderId","danmakuInfo":{"playTime","color","text","location"}}],
//    "dan_any":{<产物客户端信息>}}
//
// 规则：
// - `id`：source_danmaku.id 优先，否则记录 id
// - `senderId`：Author.id.id；"anonymous" → 空串
// - `playTime`：position_ms 直写；time 缺失 → 不写该键（不伪造 0）
// - `color`：**优先回放 animeko.raw.danmakuInfo.color 原值**（保 -1 形态）；
//            无原始值时由 color_argb 低 24 位合成
// - `location`：优先回放 animeko.raw.danmakuInfo.location 原串；
//               无原始值时由 placement 回写（SCROLL_LTR 无对应值 → NORMAL，记导出损失）
// - 文本：Text 原样；Native 解码为 UTF-8；RichText 不支持 → 空串（导出损失）
//
// 反向载体（计划 §22/§23）：
// - 原生 animeko 来源（platform/format 都对且非内嵌还原）→ 直接还原，无 dan_any
// - v1/v2 升级产物 + 运行时检出有损 → 强制 dan_any="lossy"
// - 无来源 / 内嵌还原标记 → Embed：dan_any=hex(DanmakuRecord)；Lossy：dan_any="lossy"

///|
pub const ANIMEKO_JSON_TRANSFORMER_ID : String = "dan_any.transformer.animeko-json"

///|
const ANIMEKO_TRANSFORMER_VERSION : String = "0.1.0"

///|
#derive(Eq, Debug)
pub struct AnimekoJsonTransformer {
  embed : @sem.AnimekoEmbedMode
}

///|
pub fn AnimekoJsonTransformer::new() -> Self {
  { embed: @sem.AnimekoEmbedMode::Embed }
}

///|
pub fn AnimekoJsonTransformer::with_options(embed : @sem.AnimekoEmbedMode) -> Self {
  { embed, }
}

///|
pub impl @adapter_api.DanmakuTransformer for AnimekoJsonTransformer with fn info(
  self,
) -> @adapter_api.AdapterInfo {
  ignore(self)
  {
    id: ANIMEKO_JSON_TRANSFORMER_ID,
    version: ANIMEKO_TRANSFORMER_VERSION,
    platform: "animeko", carrier: "json", format_version: None, source: None,
  }
}

///|
fn add(pairs : Array[(String, @jsonlib.Json)], key : String, v : @jsonlib.Json) -> Unit {
  pairs.push((key, v))
}

///|
///|
/// 分片导出会话：状态由闭包捕获（游标 + 原始循环的局部变量），每片最多处理 budget 条记录。
pub struct AnimekoJsonExportSession {
  step_fn : (Int) -> @adapter_api.ExportStep raise
}

///|
pub fn AnimekoJsonExportSession::new(t : AnimekoJsonTransformer, batch : @v3.DanmakuBundle) -> AnimekoJsonExportSession raise {
  AnimekoJsonExportSession::new_with_state(t, batch)
}

///|
pub fn AnimekoJsonExportSession::new_with_state(t : AnimekoJsonTransformer, batch : @v3.DanmakuBundle) -> AnimekoJsonExportSession raise {

  // record_id → animeko origin（只认 animeko，保留首个）
  let origin_by_record : Map[String, @v3.OriginRecord] = Map([])
  for link in batch.origin_links {
    if origin_by_record.contains(link.record_id) {
      continue
    }
    for att in link.origins {
      for o in batch.origins {
        if o.id == att.origin_id && o.platform == @sem.ANIMEKO_PLATFORM {
          if !origin_by_record.contains(link.record_id) {
            origin_by_record[link.record_id] = o
          }
        }
      }
    }
  }
  let result : Array[@jsonlib.Json] = []
  let total = batch.records.length()
  let mut cursor = 0
  let finish = fn() -> Bytes raise {

  // ---- 媒体编号（客户端信息用）----
  let mut media_id = ""
  for o in batch.origins {
    match o.source_media {
      Some(m) =>
        if media_id == "" && m.media_id != "" {
          media_id = m.media_id
        }
      None => ()
    }
  }
  let root_pairs : Array[(String, @jsonlib.Json)] = [
    ("danmakuList", @jsonlib.Json::array(result)),
  ]
  if t.embed != @sem.AnimekoEmbedMode::Pure {
    let client = @sem.client_info(
      ANIMEKO_JSON_TRANSFORMER_ID,
      ANIMEKO_TRANSFORMER_VERSION,
      media_id,
    )
    let info_fields : Array[(String, @jsonlib.Json)] = []
    for pair in client.fields() {
      info_fields.push((pair.0, @jsonlib.Json::string(pair.1)))
    }
    root_pairs.push((@sem.ANIMEKO_DAN_ANY_FIELD, @json_ext.jobj(info_fields)))
  }
  let root = @json_ext.jobj(root_pairs)
  @utf8.encode(root.stringify())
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
    let origin : @v3.OriginRecord? = origin_by_record.get(r.id)
    let raw : Map[String, @jsonlib.Json] = match origin {
      Some(o) => @json_ext.read_ext_object(o, @sem.ANIMEKO_EXT_RAW)
      None => Map([])
    }
    let raw_info : Map[String, @jsonlib.Json] = match raw.get("danmakuInfo") {
      Some(@jsonlib.Json::Object(m)) => m
      _ => Map([])
    }
    let item : Array[(String, @jsonlib.Json)] = []
    // ---- id ----
    let id_str = match origin {
      Some(o) =>
        match o.source_danmaku {
          Some(sd) =>
            if sd.id != "" {
              sd.id
            } else {
              r.id
            }
          None => r.id
        }
      None => r.id
    }
    add(item, "id", @jsonlib.Json::string(id_str))
    // ---- senderId ----
    let author = match d.author {
      Some(a) =>
        match a.id {
          Some(i) => i.id
          None => ""
        }
      None => ""
    }
    let sender = if author == "anonymous" { "" } else { author }
    add(item, "senderId", @jsonlib.Json::string(sender))
    // ---- danmakuInfo ----
    let info : Array[(String, @jsonlib.Json)] = []
    // playTime
    // 时间缺失（导入时已记 FieldLoss）时**不写该键**：写 0 会把"非法值"变成"真实的 0 毫秒"
    match d.time {
      Some(t) =>
        add(info, "playTime", @jsonlib.Json::number(t.position_ms.to_double()))
      None => ()
    }
    // color：原始值优先
    match raw_info.get("color") {
      Some(v) => add(info, "color", v)
      None =>
        match d.appearance {
          Some(a) =>
            match a.font {
              Some(f) =>
                match f.color_argb {
                  Some(c) =>
                    add(
                      info,
                      "color",
                      @jsonlib.Json::number(@sem.argb_to_color(c).to_double()),
                    )
                  None => ()
                }
              None => ()
            }
          None => ()
        }
    }
    // text
    add(info, "text", @jsonlib.Json::string(@text.content_text(d.content)))
    // location：原始串优先
    match raw_info.get("location") {
      Some(@jsonlib.Json::String(s)) =>
        add(info, "location", @jsonlib.Json::string(s))
      _ => {
        let placement = match d.appearance {
          Some(a) => a.placement
          None => @v3.Placement::PLACEMENT_SCROLL_RTL
        }
        // SCROLL_LTR 在 Animeko 无对应值 → 折叠为 NORMAL（格式边界，已在文件头注明）
        add(
          info,
          "location",
          @jsonlib.Json::string(@sem.placement_to_location(placement)),
        )
      }
    }
    add(item, "danmakuInfo", @json_ext.jobj(info))
    // ---- 反向载体 ----
    let restored = match origin {
      Some(o) =>
        o.extensions.iter().any(e => e.payload_type == @sem.ANIMEKO_EXT_RESTORED)
      None => false
    }
    let upgrade_lossy = match origin {
      Some(o) => @sem.is_upgrade_lossy(o)
      None => false
    }
    // 原生 animeko 来源必须是原生字段来源：平台/格式都对，且不是内嵌还原产物
    let native_animeko = match origin {
      Some(o) =>
        o.platform == @sem.ANIMEKO_PLATFORM &&
        o.format == "animeko.json" &&
        !restored
      None => false
    }
    let needs_carrier = !native_animeko
    if t.embed == @sem.AnimekoEmbedMode::Pure {
      ()
    } else if upgrade_lossy || (needs_carrier && t.embed == @sem.AnimekoEmbedMode::Lossy) {
      add(
        item,
        @sem.ANIMEKO_DAN_ANY_FIELD,
        @jsonlib.Json::string(@sem.ANIMEKO_LOSSY_FLAG),
      )
    } else if needs_carrier {
      add(
        item,
        @sem.ANIMEKO_DAN_ANY_FIELD,
        @jsonlib.Json::string(@sem.encode_dan_any(r)),
      )
    }
    result.push(@json_ext.jobj(item))
    }
    if cursor < total {
      return @adapter_api.ExportStep::Running(cursor, total)
    }
    @adapter_api.ExportStep::Done(finish())
  }
  { step_fn, }
}

///|
pub fn AnimekoJsonExportSession::step(
  self : AnimekoJsonExportSession,
  budget : Int,
) -> @adapter_api.ExportStep raise {
  (self.step_fn)(budget)
}

pub impl @adapter_api.DanmakuTransformer for AnimekoJsonTransformer with fn export_bytes(
  self,
  batch : @v3.DanmakuBundle,
) -> Bytes raise {
  let session = AnimekoJsonExportSession::new(self, batch)
  match session.step(0) {
    @adapter_api.ExportStep::Done(bytes) => bytes
    @adapter_api.ExportStep::Running(_, _) => Bytes::make(0, b'\x00')
  }}

///|
pub fn AnimekoJsonExportSession::new_with_config(
  t : AnimekoJsonTransformer,
  batch : @v3.DanmakuBundle,
  config : Bytes,
) -> AnimekoJsonExportSession raise {
  let policy = @adapter_api.decode_embed_policy_export_option(
    @adapter_api.DanmakuTransformer::info(t).id,
    config,
  )
  let effective = match policy {
    Some(@adapter_api.ExportEmbedPolicy::Lossy) =>
      AnimekoJsonTransformer::with_options(@sem.AnimekoEmbedMode::Lossy)
    Some(@adapter_api.ExportEmbedPolicy::Embed) =>
      AnimekoJsonTransformer::with_options(@sem.AnimekoEmbedMode::Embed)
    Some(@adapter_api.ExportEmbedPolicy::Pure) =>
      AnimekoJsonTransformer::with_options(@sem.AnimekoEmbedMode::Pure)
    None => t
  }
  AnimekoJsonExportSession::new(effective, batch)
}

///|
pub impl @adapter_api.DanmakuTransformer for AnimekoJsonTransformer with fn export_bytes_with_config(
  self,
  batch : @v3.DanmakuBundle,
  config : Bytes,
) -> Bytes raise {
  let session = AnimekoJsonExportSession::new_with_config(self, batch, config)
  match session.step(0) {
    @adapter_api.ExportStep::Done(bytes) => bytes
    @adapter_api.ExportStep::Running(_, _) => Bytes::make(0, b'\x00')
  }
}
