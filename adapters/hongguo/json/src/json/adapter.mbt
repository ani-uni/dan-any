// 红果短剧（hongguo / hongguoduanju.com）弹幕 JSON 适配器。
//
// 字段语义与去向见 adapters/hongguo/common/src/sem/sem.mbt 头注释的字段去向总表。
// envelope 判别见 envelopes.mbt，扩展载荷划分见 extensions.mbt。
//
// == 输入 ==
// 1) Web：{isSuccess:true, data:{items:[{offset_time,offset_time_ms,id,content}],...}}
// 2) App：{code:0, data:{data_list:[{comment:{...}}],extra,common_list_info}}
//
// == 保真 ==
// - 原始字节整块内嵌 BlobAttachment（EXACT_BYTE），记录级 Ordinal 定位。
// - 整条原始 item 无条件进 hongguo.raw；原生导出逐字回放。
// - Web 恒 SCROLL_RTL（前端硬编码，不猜其它位置）；App 按官方 0/1/2 枚举。
// - 不发 size_px/opacity/bold/Tag/WeightSignal；digg_count 进 hongguo.signals。
// - `create_timestamp` Unix 秒 → send_time（APK 多处 ×1000 证据）。
// - 空文本弹幕跳过（validate_record 拒绝空内容）→ FieldLoss + PARTIAL。
//
// == 反向转换器 ==
// - item.dan_any="lossy" → LossyReimportRejected
// - item.dan_any=HEX（content_digest 复核通过）→ 无损还原
// - 无 dan_any 字段：原生路径

///|
pub const HONGGUO_JSON_ID : String = "dan_any.adapter.hongguo-json"

///|
const HONGGUO_ADAPTER_VERSION : String = "0.1.0"

///|
/// 红果短剧弹幕 JSON 适配器
#derive(Eq)
pub struct HongguoJsonAdapter {
  /// 媒体标识（series_id / book_id）。由调用方注入；缺省时取响应里的可用标识。
  media_id : String
}

///|
pub fn HongguoJsonAdapter::new() -> Self {
  { media_id: "", }
}

///|
pub fn HongguoJsonAdapter::with_media_id(media_id : String) -> Self {
  { media_id, }
}

///|
/// 深取对象链：map.get(a).get(b)...
fn nested(map : Map[String, @jsonlib.Json], keys : Array[String]) -> Map[String, @jsonlib.Json] {
  let mut cur = map
  for key in keys {
    let next = match cur.get(key) {
      Some(@jsonlib.Json::Object(m)) => m
      _ => return Map([])
    }
    cur = next
  }
  cur
}

///|
/// 取正文：Web content / App common.content.text 或顶层 text
fn content_of(env : HongguoEnvelope, map : Map[String, @jsonlib.Json]) -> String? {
  match env {
    HongguoEnvelope::Web(_) =>
      jstr_opt(map, "content")
    HongguoEnvelope::App(_) => {
      let common = nested(map, ["common"])
      let text = match nested(common, ["content"]).get("text") {
        Some(@jsonlib.Json::String(s)) => Some(s)
        _ => None
      }
      match text {
        Some(s) => Some(s)
        None => jstr_opt(map, "text")
      }
    }
  }
}

///|
/// 取时间：Web offset_time_ms 优先，否则 offset_time×1000；App expand.offset_time（ms）
fn time_of(
  env : HongguoEnvelope,
  map : Map[String, @jsonlib.Json],
  tag : String,
  losses : Array[@v3.FieldLoss],
) -> UInt32? {
  match env {
    HongguoEnvelope::Web(_) => {
      let ms_raw = match map.get("offset_time_ms") {
        Some(v) => value_text(v)
        None => ""
      }
      if ms_raw != "" {
        match @sem.parse_ms_decimal(ms_raw) {
          Some(ms) => return Some(ms)
          None =>
            losses.push({
              field_path: "\{tag}.offset_time_ms",
              reason: "offset_time_ms=\"\{ms_raw}\" 不是 0..4294967295 的毫秒，时间置空",
            })
        }
      }
      let sec_raw = match map.get("offset_time") {
        Some(v) => value_text(v)
        None => ""
      }
      if sec_raw != "" {
        match @sem.parse_int64_str(sec_raw) {
          Some(secs) =>
            match @sem.position_seconds_to_ms(secs) {
              Some(ms) => return Some(ms)
              None =>
                losses.push({
                  field_path: "\{tag}.offset_time",
                  reason: "offset_time 不是 0..4294967 的整数秒，时间置空",
                })
            }
          None =>
            losses.push({
              field_path: "\{tag}.offset_time",
              reason: "offset_time 不是整数秒，时间置空",
            })
        }
      }
      if ms_raw == "" && sec_raw == "" {
        losses.push({ field_path: "\{tag}", reason: "缺 offset_time_ms/offset_time，时间置空" })
      }
      None
    }
    HongguoEnvelope::App(_) => {
      let expand = nested(map, ["expand"])
      let raw = match expand.get("offset_time") {
        Some(v) => value_text(v)
        None => ""
      }
      if raw == "" {
        losses.push({ field_path: "\{tag}.expand.offset_time", reason: "缺 expand.offset_time，时间置空" })
        return None
      }
      match @sem.parse_ms_decimal(raw) {
        Some(ms) => Some(ms)
        None => {
          losses.push({
            field_path: "\{tag}.expand.offset_time",
            reason: "expand.offset_time 不是 0..4294967295 的毫秒，时间置空",
          })
          None
        }
      }
    }
  }
}

///|
/// 取位置：Web 恒滚动；App 按官方 0/1/2
fn placement_of(
  env : HongguoEnvelope,
  map : Map[String, @jsonlib.Json],
  tag : String,
  losses : Array[@v3.FieldLoss],
) -> @v3.Placement {
  match env {
    HongguoEnvelope::Web(_) => @sem.web_placement()
    HongguoEnvelope::App(_) => {
      let expand = nested(map, ["expand"])
      match expand.get("danmaku_position_type") {
        Some(v) =>
          match json_int64_of(v) {
            Some(n) =>
              match @sem.position_of(n) {
                Some(p) => p
                None => {
                  losses.push({
                    field_path: "\{tag}.expand.danmaku_position_type",
                    reason: "danmaku_position_type=\{n} 不是官方 0/1/2，回退滚动（原值在 raw）",
                  })
                  @v3.Placement::PLACEMENT_SCROLL_RTL
                }
              }
            None => {
              losses.push({
                field_path: "\{tag}.expand.danmaku_position_type",
                reason: "danmaku_position_type 非整数，回退滚动（原值在 raw）",
              })
              @v3.Placement::PLACEMENT_SCROLL_RTL
            }
          }
        None => @v3.Placement::PLACEMENT_SCROLL_RTL
      }
    }
  }
}

///|
/// 取发送时间：App create_timestamp（Unix 秒）；Web 载体无此字段
fn send_time_of(
  env : HongguoEnvelope,
  map : Map[String, @jsonlib.Json],
  tag : String,
  losses : Array[@v3.FieldLoss],
) -> @protobuf.Timestamp? {
  match env {
    HongguoEnvelope::Web(_) => None
    HongguoEnvelope::App(_) =>
      match map.get("create_timestamp") {
        Some(v) =>
          match json_int64_of(v) {
            Some(secs) =>
              match @sem.unix_seconds_to_timestamp(secs) {
                Some(ts) => Some(ts)
                None => {
                  losses.push({
                    field_path: "\{tag}.create_timestamp",
                    reason: "create_timestamp=\{secs} 不是 2000..2100 的 Unix 秒，send_time 置空",
                  })
                  None
                }
              }
            None => {
              losses.push({
                field_path: "\{tag}.create_timestamp",
                reason: "create_timestamp 非整数，send_time 置空",
              })
              None
            }
          }
        None => None
      }
  }
}

///|
/// 源弹幕 id：Web id / App comment_id
fn src_id_of(env : HongguoEnvelope, map : Map[String, @jsonlib.Json]) -> String {
  match env {
    HongguoEnvelope::Web(_) =>
      match map.get("id") {
        Some(v) => value_text(v)
        None => ""
      }
    HongguoEnvelope::App(_) =>
      match map.get("comment_id") {
        Some(v) => value_text(v)
        None => ""
      }
  }
}

///|
/// 从 raw 中找 App 作者 ID（user_info.user_id / user_info.id / creator_id）
fn app_author_id(map : Map[String, @jsonlib.Json]) -> String {
  let user_info = nested(map, ["user_info"])
  for key in ["user_id", "id", "uid", "encode_user_id"] {
    match user_info.get(key) {
      Some(v) => {
        let t = value_text(v)
        if t != "" {
          return t
        }
      }
      None => ()
    }
  }
  match map.get("creator_id") {
    Some(v) => value_text(v)
    None => ""
  }
}

///|
/// App 媒体 ID：group_id / book_id / expand.book_id（Web 载体为空）
fn app_media_id(map : Map[String, @jsonlib.Json]) -> String {
  for key in ["group_id", "book_id", "item_id"] {
    match map.get(key) {
      Some(v) => {
        let t = value_text(v)
        if t != "" {
          return t
        }
      }
      None => ()
    }
  }
  let expand = nested(map, ["expand"])
  match expand.get("book_id") {
    Some(v) => value_text(v)
    None => ""
  }
}

///|
pub impl @adapter_api.DanmakuAdapter for HongguoJsonAdapter with fn info(
  self,
) -> @adapter_api.AdapterInfo {
  ignore(self)
  { id: HONGGUO_JSON_ID, version: HONGGUO_ADAPTER_VERSION, platform: "hongguo", carrier: "json", format_version: None, source: None, }
}

///|
pub impl @adapter_api.DanmakuAdapter for HongguoJsonAdapter with fn detect(
  self,
  bytes : Bytes,
) -> Bool {
  ignore(self)
  match detect_envelope(bytes) {
    Some(_) => true
    None => false
  }
}

///|
pub impl @adapter_api.DanmakuAdapter for HongguoJsonAdapter with fn import_bytes(
  self,
  bytes : Bytes,
  idp : &@identity.RecordIdProvider,
) -> @v3.ImportBatch raise {
  let env = match detect_envelope(bytes) {
    Some(e) => e
    None => raise @adapter_api.AdapterError::UnsupportedFormat
  }
  let items = match items_of(env) {
    Some(a) => a
    None => raise @adapter_api.AdapterError::MalformedInput("data.items/data_list 不是数组")
  }
  let doc = doc_of(env)
  let doc_ext = doc_extension(doc)
  let notes : Array[String] = []
  notes.push("Web /api/pc/danmaku（一手）：data.items[] 四键；offset_time_ms 毫秒优先，offset_time 秒兜底")
  notes.push("Web 前端 i.b5090d0011.js 模块 z2a 硬编码 mode=scroll/白/14px，这些不是源字段，不进标准语义")
  notes.push("App 载体字段来自官方 APK 模型：expand.offset_time 毫秒、danmaku_position_type 官方枚举 0=Rolling/1=Bottom/2=Top")
  notes.push("社区实现的 2=top/3=bottom 口径与官方冲突，按用户定案不兼容；未知值回退滚动 + FieldLoss")
  notes.push("create_timestamp 是 Unix 秒：官方 APK 多处 createTimestamp*1000 再交毫秒格式化器；线上 web create_time 10 位串互证")
  notes.push("digg_count 官方只用于 UI 计数（万/亿格式化），无权重公式 → 不发 WeightSignal")
  notes.push("DanmakuTextSize/DanmakuSpeed/danmaku_style 是本地设置/装饰，不随弹幕走 → 不发 size_px/透明度")
  notes.push("整条原始 item（含未知键）无条件进 hongguo.raw，原生导出逐字回放")
  notes.push("Web 前端 start=offset_time_ms+1000 是渲染偏移，不写入标准位置")

  let records : Array[@v3.DanmakuRecord] = []
  let origins : Array[@v3.OriginRecord] = []
  let links : Array[@v3.OriginLink] = []
  let losses : Array[@v3.FieldLoss] = []
  let skipped : Array[(Int, @jsonlib.Json)] = []
  let mut index = 0
  for item in items {
    let tag = "[\{index}]"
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
    // ---- 反向转换器载体 ----
    let dan_any_str = match map.get(@sem.HONGGUO_DAN_ANY_FIELD) {
      Some(@jsonlib.Json::String(s)) => s
      Some(_) =>
        raise @adapter_api.AdapterError::MalformedInput(
          "hongguo \{tag} dan_any 字段非字符串（dan-any 内嵌载体已损坏）",
        )
      None => ""
    }
    match @sem.decode_dan_any(dan_any_str) {
      @sem.DanAnyDecodeResult::Lossy =>
        raise @adapter_api.AdapterError::LossyReimportRejected(
          "hongguo \{tag} 有损转换产物不允许反向还原",
        )
      @sem.DanAnyDecodeResult::Invalid(reason) =>
        raise @adapter_api.AdapterError::MalformedInput("hongguo \{tag} \{reason}")
      @sem.DanAnyDecodeResult::Restored(restored) => {
        let src_id = src_id_of(env, map)
        let origin_id = @identity.origin_id_v1(
          @sem.HONGGUO_PLATFORM,
          media_id=self.media_id,
          danmaku_id=if src_id == "" { restored.id } else { src_id },
          author_id="",
        )
        let restored_tip = hongguo_ext_here(
          @sem.HONGGUO_EXT_RESTORED,
          obj_of([("carrier", @jsonlib.Json::string(@sem.HONGGUO_DAN_ANY_FIELD))]).stringify(),
        )
        let exts = build_extensions(map, [restored_tip])
        if src_id != "" {
          exts.push(@json_ext.make_platform_id_ext(@sem.HONGGUO_PLATFORM, src_id))
        }
        origins.push({
          id: origin_id,
          platform: @sem.HONGGUO_PLATFORM,
          format: "hongguo.json",
          source_media: Some({ platform: @sem.HONGGUO_PLATFORM, media_id: self.media_id }),
          source_danmaku: Some({ domain: @sem.HONGGUO_PLATFORM, id: src_id }),
          source_author: None,
          adapter_id: HONGGUO_JSON_ID,
          adapter_version: HONGGUO_ADAPTER_VERSION,
          fidelity: Some({
            byte_fidelity: @v3.Fidelity::FIDELITY_EXACT_BYTE,
            semantic_fidelity: @v3.Fidelity::FIDELITY_EXACT_SEMANTIC,
            note: Some("标准语义由 dan-any 内嵌无损还原（content_digest 复核通过）"),
          }),
          imported_at_ms: None,
          extensions: exts,
        })
        links.push({
          record_id: restored.id,
          origins: [
            {
              origin_id,
              locator: Some({ locator: @v3.RecordLocator_Locator::Ordinal(index.reinterpret_as_uint()) }),
              raw: None,
            },
          ],
        })
        records.push(restored)
        index += 1
        continue
      }
      @sem.DanAnyDecodeResult::Empty => ()
    }
    // ---- 正文 ----
    let content = match content_of(env, map) {
      Some(s) => s
      None => {
        losses.push({ field_path: "\{tag}", reason: "正文缺失，已跳过该条" })
        skipped.push((index, original))
        index += 1
        continue
      }
    }
    if content.trim() == "" {
      losses.push({
        field_path: tag,
        reason: "空文本弹幕已跳过（标准模型拒绝空内容），原始字节保留",
      })
      skipped.push((index, original))
      index += 1
      continue
    }
    // ---- 时间 / 位置 / 发送时间 ----
    let position_ms = time_of(env, map, tag, losses)
    let placement = placement_of(env, map, tag, losses)
    let send_time = send_time_of(env, map, tag, losses)
    // ---- 作者与 ID ----
    let author_id = match env {
      HongguoEnvelope::Web(_) => ""
      HongguoEnvelope::App(_) => app_author_id(map)
    }
    let author : @v3.Author? = if author_id == "" {
      None
    } else {
      Some({ id: Some({ domain: @sem.HONGGUO_PLATFORM, id: author_id }) })
    }
    let src_id = src_id_of(env, map)
    let record_id = if src_id != "" {
      src_id
    } else {
      losses.push({
        field_path: tag,
        reason: "源弹幕 ID 缺失，记录 id 由 RecordIdProvider 生成（origin 身份不稳定）",
      })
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
        placement,
        font: Some({ size_px: None, color_argb: None, opacity: None, gradient: None, bold: None }),
      }),
      content: Some({ body: @v3.DanmakuContent_Body::Text(content) }),
      send_time,
    }
    records.push({
      id: record_id,
      data: Some(data_sem),
      content_digest: Some(@digest.semantic_digest(data_sem)),
    })
    let media_id = if self.media_id != "" {
      self.media_id
    } else {
      match env {
        HongguoEnvelope::Web(_) => ""
        HongguoEnvelope::App(_) => app_media_id(map)
      }
    }
    let origin_id = @identity.origin_id_v1(
      @sem.HONGGUO_PLATFORM,
      media_id=media_id,
      danmaku_id=if src_id == "" { record_id } else { src_id },
      author_id="",
    )
    let semantic_fidelity = if losses
      .iter()
      .any(l => l.field_path.has_prefix(tag + ".") || l.field_path == tag) {
      @v3.Fidelity::FIDELITY_PARTIAL
    } else {
      @v3.Fidelity::FIDELITY_EXACT_SEMANTIC
    }
    let exts = build_extensions(map, [])
    if src_id != "" {
      exts.push(@json_ext.make_platform_id_ext(@sem.HONGGUO_PLATFORM, src_id))
    }
    origins.push({
      id: origin_id,
      platform: @sem.HONGGUO_PLATFORM,
      format: "hongguo.json",
      source_media: Some({ platform: @sem.HONGGUO_PLATFORM, media_id }),
      source_danmaku: Some({ domain: @sem.HONGGUO_PLATFORM, id: src_id }),
      source_author: if author_id == "" {
        None
      } else {
        Some({ domain: @sem.HONGGUO_PLATFORM, id: author_id })
      },
      adapter_id: HONGGUO_JSON_ID,
      adapter_version: HONGGUO_ADAPTER_VERSION,
      fidelity: Some({
        byte_fidelity: @v3.Fidelity::FIDELITY_EXACT_BYTE,
        semantic_fidelity,
        note: None,
      }),
      imported_at_ms: None,
      extensions: exts,
    })
    links.push({
      record_id,
      origins: [
        {
          origin_id,
          locator: Some({ locator: @v3.RecordLocator_Locator::Ordinal(index.reinterpret_as_uint()) }),
          raw: None,
        },
      ],
    })
    index += 1
  }
  // 文件级元数据与被跳过条目只挂第一条 origin（避免 N 份重复）。
  if origins.length() > 0 {
    match doc_ext {
      Some(d) => origins[0].extensions.push(d)
      None => ()
    }
    match skipped_extension(skipped) {
      Some(s) => origins[0].extensions.push(s)
      None => ()
    }
  }
  {
    records,
    origins,
    origin_links: links,
    attachments: [
      { sha256: Bytes::from_array(@crypto.sha256(bytes)), data: bytes },
    ],
    preservation: Some({ field_losses: losses, note: Some(notes.join("\n")) }),
    weight_signals: [],
    relations: [],
    merge_groups: [],
    dedupe_report: None
  }
}

///|
/// 小工具：构造 hongguo 扩展（本文件定义一次，transformer 复用）
fn hongguo_ext_here(payload_type : String, data : String) -> @v3.ExtensionPayload {
  { platform: @sem.HONGGUO_PLATFORM, payload_type, version: 1U, data: utf8(data) }
}


///| 统一流式接口：所有 adapter 都以 parse_stream(self) 创建有状态会话。
pub impl @adapter_api.StreamParsable for HongguoJsonAdapter with fn new_stream(self) -> @adapter_api.ChunkAccumulatingStream {
  @adapter_api.ChunkAccumulatingStream::new(self)
}


///| 逐 item 单遍解析能力。
pub fn HongguoJsonAdapter::streaming(self : HongguoJsonAdapter) -> @import_contract.StreamingAdapter {
  {
    carrier: fn() {
      @import_contract.CarrierSpec::JsonItems({
        array_keys: ["items", "data_list"],
      })
    },
    parse_context: fn(prefix : Bytes) -> @import_contract.ImportContext? {
      @import_contract.json_context(
        prefix,
        fn(mini : Bytes, idp : &@identity.RecordIdProvider) -> @v3.ImportBatch? {
          let adapter : &@adapter_api.DanmakuAdapter = self
          let r : Result[@v3.ImportBatch, Error] = try Ok(
            adapter.import_bytes(mini, idp),
          ) catch {
            e => Err(e)
          }
          match r {
            Ok(b) => Some(b)
            Err(_) => None
          }
        },
        fn(_n) { false },
        fn(o, _ordinal) { o },
      )
    },
  }
}
