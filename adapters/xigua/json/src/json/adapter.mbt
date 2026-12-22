// 西瓜视频（xigua / ixigua.com）弹幕 JSON 适配器。
// 字段语义与去向见 adapters/xigua/common/src/sem/sem.mbt 头注释字段去向总表。
// 信封判别见 envelopes.mbt，扩展载荷划分见 extensions.mbt。
//
// 输入：{start_time,end_time,count,data[],base_resp,default_input}
//       或 {base_resp,data[],has_more,next_offset_time}（page_list JSON）
// 保真：原始字节整块内嵌附件（EXACT_BYTE），记录级 Ordinal；整条 item 进 xigua.raw。
// 位置恒滚动；text_scale/duration/score/digg_count/parent_danmaku_id 不进标准语义。

///|
pub const XIGUA_JSON_ID : String = "dan_any.adapter.xigua-json"

///|
const XIGUA_ADAPTER_VERSION : String = "0.1.0"

///|
/// xigua JSON 适配器
#derive(Eq)
pub struct XiguaJsonAdapter {
  media_id : String
}

///|
pub fn XiguaJsonAdapter::new() -> Self {
  { media_id: "", }
}

///|
pub fn XiguaJsonAdapter::with_media_id(media_id : String) -> Self {
  { media_id, }
}

///|
/// JSON 值 → 十进制文本（字符串原样，数字用 repr 防 Double 噪声）。
fn value_text(v : @jsonlib.Json) -> String {
  match v {
    @jsonlib.Json::String(s) => s
    @jsonlib.Json::Number(n, repr~) => match repr {
      Some(r) => r
      None => n.to_string()
    }
    _ => ""
  }
}

///|
/// 从 user_info 取 user_id。
fn author_id_of(map : Map[String, @jsonlib.Json]) -> String {
  match map.get("user_info") {
    Some(@jsonlib.Json::Object(ui)) => match ui.get("user_id") {
      Some(v) => value_text(v)
      None => ""
    }
    _ => ""
  }
}

///|
/// media_id：item_id（每条相同），或调用方注入值。
fn media_id_of(map : Map[String, @jsonlib.Json]) -> String {
  match map.get("item_id") {
    Some(v) => value_text(v)
    None => ""
  }
}

pub impl @adapter_api.DanmakuAdapter for XiguaJsonAdapter with fn info(
  self,
) -> @adapter_api.AdapterInfo {
  ignore(self)
  { id: XIGUA_JSON_ID, version: XIGUA_ADAPTER_VERSION, platform: "xigua", carrier: "json", format_version: None, source: None, }
}

pub impl @adapter_api.DanmakuAdapter for XiguaJsonAdapter with fn detect(
  self,
  bytes : Bytes,
) -> Bool {
  ignore(self)
  match detect_envelope(bytes) {
    Some(_) => true
    None => false
  }
}

pub impl @adapter_api.DanmakuAdapter for XiguaJsonAdapter with fn import_bytes(
  self,
  bytes : Bytes,
  idp : &@identity.RecordIdProvider,
) -> @v3.DanmakuBundle raise {
  let env = match detect_import_envelope(bytes) {
    Some(e) => e
    None => raise @adapter_api.AdapterError::UnsupportedFormat
  }
  let items = match items_of(env, bytes) {
    Some(a) => a
    None => raise @adapter_api.AdapterError::MalformedInput("data 不是数组或 null")
  }
  let doc = doc_fields(bytes)
  let order = doc_key_order(bytes)
  let doc_ext = doc_extension(doc, order)
  let notes : Array[String] = [
    "官方 Web（pc-3004.pretty.js:4394-4404）只读 danmaku_id/text/offset_time/digg_count/action_status/parent_danmaku_id/user_info.user_id；字号/透明度/速度/区域是全局设置",
    "引擎 danmu.js（engine-6961.pretty.js:1147）mode 只认 top/bottom，其余一律滚动；发送端 position_type=0 硬编码 → 位置恒 SCROLL_RTL",
    "官方 APK 9.8.2 模型：text_color 是 0xRRGGBB 字符串（真实上屏），text_scale(float) 无渲染消费点、score 无权重公式 → 不发 size_px/WeightSignal",
    "position_type 枚举值被编译期内联、线上样本全 0 → 不猜位置、不兼容社区口径",
    "parent_danmaku_id 官方 Web 只作 UI 回复标记、引擎不消费 → 不建 DanmakuRelation",
    "count 常大于 data.length（线上 2335 vs 2297），不当条数",
  ]

  let records : Array[@v3.DanmakuRecord] = []
  let origins : Array[@v3.OriginRecord] = []
  let origin_metas : Array[@v3.OriginMeta] = []
  let links : Array[@v3.OriginLink] = []
  let losses : Array[@v3.FieldLoss] = []
  let skipped : Array[(Int, @jsonlib.Json)] = []
  let origin_tracker = @identity.DigestOriginTracker::new()
  let mut index = 0
  @progress.begin_import_batch(items.length())
  for item in items {
    @progress.report_advance()
    let tag = "[\{index}]"
    let losses_before = losses.length()
    let original = item
    let map = match item {
      @jsonlib.Json::Object(m) => m
      _ => {
        losses.push({ field_path: tag, reason: "非对象元素，已跳过" })
        skipped.push((index, original))
        index += 1
        continue
      }
    }
    // 反向转换器载体
    let dan_any_str = match map.get(@sem.XIGUA_DAN_ANY_FIELD) {
      Some(@jsonlib.Json::String(s)) => s
      Some(_) =>
        raise @adapter_api.AdapterError::MalformedInput(
          "xigua \{tag} dan_any 字段非字符串（内嵌载体已损坏）",
        )
      None => ""
    }
    match @sem.decode_dan_any(dan_any_str) {
      @sem.DanAnyDecodeResult::Lossy =>
        raise @adapter_api.AdapterError::LossyReimportRejected("xigua \{tag} 有损转换产物不允许反向还原")
      @sem.DanAnyDecodeResult::Invalid(reason) =>
        raise @adapter_api.AdapterError::MalformedInput("xigua \{tag} \{reason}")
      @sem.DanAnyDecodeResult::Restored(restored) => {
        let media = if self.media_id != "" { self.media_id } else { media_id_of(map) }
        let exts = build_extensions(map, [])
        let _restored_meta_idx = @json_ext.intern_origin_meta(origin_metas, {
          platform: @sem.XIGUA_PLATFORM,
          format: "xigua.json",
          source_media: if media != "" { Some({ platform: @sem.XIGUA_PLATFORM, media_id: media }) } else { None },
          adapter_id: XIGUA_JSON_ID,
          adapter_version: XIGUA_ADAPTER_VERSION,
          default_fidelity: None,
          extensions: [],
        })
        let (origin, link) = @dan_any.build_restored_origin(
          platform=@sem.XIGUA_PLATFORM,
          format="xigua.json",
          adapter_id=XIGUA_JSON_ID,
          adapter_version=XIGUA_ADAPTER_VERSION,
          restored~,
          media_id=media,
          ordinal=index,
          extra_extensions=exts,
          meta_index=_restored_meta_idx,
        )
        origins.push(origin)
        links.push(link)
        records.push(restored)
        index += 1
        continue
      }
      @sem.DanAnyDecodeResult::Empty => ()
    }
    // 正文
    let content = match map.get("text") {
      Some(@jsonlib.Json::String(s)) => s
      _ => {
        losses.push({ field_path: "\{tag}.text", reason: "正文缺失或非字符串，已跳过" })
        skipped.push((index, original))
        index += 1
        continue
      }
    }
    if content.trim() == "" {
      losses.push({ field_path: "\{tag}.text", reason: "空文本弹幕已跳过（标准模型拒绝空内容），原始字节保留" })
      skipped.push((index, original))
      index += 1
      continue
    }
    // 时间（毫秒）
    let position_ms = match map.get("offset_time") {
      Some(@jsonlib.Json::Number(n, ..)) => {
        let i = n.to_int64()
        match @sem.offset_i64_to_position_ms(i) {
          Some(ms) =>
            if i.to_double() == n {
              Some(ms)
            } else {
              losses.push({ field_path: "\{tag}.offset_time", reason: "offset_time 不是整数毫秒，时间置空" })
              None
            }
          None => {
            losses.push({ field_path: "\{tag}.offset_time", reason: "offset_time 不是 0..4294967295 的毫秒，时间置空" })
            None
          }
        }
      }
      Some(v) => {
        let text = value_text(v)
        match @sem.offset_ms_to_position_ms(text) {
          Some(ms) => Some(ms)
          None => {
            losses.push({ field_path: "\{tag}.offset_time", reason: "offset_time 不是 0..4294967295 的毫秒，时间置空" })
            None
          }
        }
      }
      None => {
        losses.push({ field_path: "\{tag}.offset_time", reason: "缺 offset_time，时间置空" })
        None
      }
    }
    // 颜色
    let color_argb = match map.get("text_color") {
      Some(@jsonlib.Json::String(s)) if s != "" =>
        match @sem.text_color_to_argb(s) {
          Some(c) => Some(c)
          None => {
            losses.push({ field_path: "\{tag}.text_color", reason: "text_color 不是 0xRRGGBB，颜色置空（原文在 raw）" })
            None
          }
        }
      _ => None
    }
    // 多色渐变 → 标准 TextGradient（2026-12-01 D9）。
    let gradient : @v3.TextGradient? = match map.get("gradient_colors") {
      Some(@jsonlib.Json::Array(a)) => {
        let colors : Array[UInt32] = []
        for j in a {
          match j {
            @jsonlib.Json::String(s) =>
              match @sem.text_color_to_argb(s) {
                Some(c) => colors.push(c)
                None => ()
              }
            _ => ()
          }
        }
        @color.gradient_even(colors)
      }
      _ => None
    }
    let author_id = author_id_of(map)
    let author : @v3.Author? = if author_id == "" {
      None
    } else {
      Some({ id: Some({ domain: @sem.XIGUA_PLATFORM, id: author_id }) })
    }
    let src_id = match map.get("danmaku_id") {
      Some(v) => value_text(v)
      None => ""
    }
    let record_id = if src_id != "" {
      src_id
    } else {
      losses.push({ field_path: tag, reason: "源弹幕 ID 缺失，记录 id 由 RecordIdProvider 生成" })
      idp.new_record_id()
    }
    let data_sem : @v3.Danmaku = {
      time: match position_ms {
        Some(ms) => Some({ position_ms: ms, duration_ms: None })
        None => None
      },
      author,
      classification: Some({ tags: [] }),
      appearance: Some({
        placement: @sem.placement_scroll(),
        font: Some({ size_px: None, color_argb, opacity: None, gradient, bold: None }),
      }),
      content: Some({ body: @v3.DanmakuContent_Body::Text(content) }),
      send_time: None,
    }
    let content_digest = @digest.semantic_digest(data_sem)
    let media = if self.media_id != "" { self.media_id } else { media_id_of(map) }
    let origin_id = @identity.origin_id_v1(
      @sem.XIGUA_PLATFORM,
      media_id=media,
      danmaku_id=if src_id == "" {
        origin_tracker.next_fallback_danmaku_id(content_digest)
      } else {
        src_id
      },
      author_id="",
    )
    records.push({
      id: record_id,
      data: Some(data_sem),
      content_digest: Some(content_digest),
    })
    let semantic_fidelity = if losses.length() > losses_before {
      @v3.Fidelity::FIDELITY_PARTIAL
    } else {
      @v3.Fidelity::FIDELITY_EXACT_SEMANTIC
    }
    {
      let _eff_fid : @v3.FidelitySummary? = Some({
        byte_fidelity: @v3.Fidelity::FIDELITY_EXACT_BYTE,
        semantic_fidelity,
        note: None,
      })
      let _default_fid : @v3.FidelitySummary? = match _eff_fid {
        Some(ff) if ff.semantic_fidelity == @v3.FIDELITY_EXACT_SEMANTIC && ff.note is None => Some(ff)
        _ => Some({ byte_fidelity: @v3.FIDELITY_EXACT_BYTE, semantic_fidelity: @v3.FIDELITY_EXACT_SEMANTIC, note: None })
      }
      let _meta_idx = @json_ext.intern_origin_meta(origin_metas, {
        platform: @sem.XIGUA_PLATFORM,
        format: "xigua.json",
        source_media: Some({ platform: @sem.XIGUA_PLATFORM, media_id: media }),
        adapter_id: XIGUA_JSON_ID,
        adapter_version: XIGUA_ADAPTER_VERSION,
        default_fidelity: _default_fid,
        extensions: [],
      })
      let _rec_fid = if _eff_fid == _default_fid { None } else { _eff_fid }
      origins.push({
        id: origin_id,
        meta_index: _meta_idx,
        source_danmaku: if src_id == "" {
        None
      } else {
        Some({ domain: @sem.XIGUA_PLATFORM, id: src_id })
      },
        source_author: if author_id == "" { None } else { Some({ domain: @sem.XIGUA_PLATFORM, id: author_id }) },
        fidelity: _rec_fid,
        imported_at_ms: None,
        extensions: build_extensions(map, []),
        platform_id: src_id,
      })
    }
    links.push({
      record_id,
      origins: [{
        origin_id,
        locator: Some({ locator: @v3.RecordLocator_Locator::Ordinal(index.reinterpret_as_uint()) }),
        raw: None,
      }],
    })
    index += 1
  }
  @progress.finish_import_batch()
  if origins.length() > 0 {
    origins[0].extensions.push(doc_ext)
    match skipped_extension(skipped) {
      Some(s) => origins[0].extensions.push(s)
      None => ()
    }
  }
  {
    records,
    origins,
    origin_links: links,
    attachments: [{ sha256: Bytes::from_array(@crypto.sha256(bytes)), data: bytes }],
    header: None,
    preservation: Some({ field_losses: losses, note: Some(notes.join("\n")) }),
    weight_signals: [],
    relations: [],
    merge_groups: [],
    dedupe_report: None,
    origin_metas,
  }
}


///| 统一流式接口：所有 adapter 都以 parse_stream(self) 创建有状态会话。
pub impl @adapter_api.StreamParsable for XiguaJsonAdapter with fn new_stream(self) -> @adapter_api.ChunkAccumulatingStream {
  @adapter_api.ChunkAccumulatingStream::new(self)
}

///|
pub impl @adapter_api.DanmakuAdapter for XiguaJsonAdapter with fn import_bytes_with_config(
  self,
  bytes : Bytes,
  idp : &@identity.RecordIdProvider,
  config : Bytes,
) -> @v3.DanmakuBundle raise {
  let media_id = @adapter_api.decode_media_id_import_option(
    @adapter_api.DanmakuAdapter::info(self).id,
    config,
  )
  let target = match media_id {
    Some(id) => XiguaJsonAdapter::with_media_id(id)
    None => self
  }
  @adapter_api.DanmakuAdapter::import_bytes(target, bytes, idp)
}
