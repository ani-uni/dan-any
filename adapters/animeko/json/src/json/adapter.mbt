// Animeko 弹幕 JSON 适配器（open-ani/animeko）。
//
// 官方没有弹幕文件格式（全仓库 .kt grep export/import/file 对 danmaku 零命中），
// 唯一有 OpenAPI 文档的线格式是弹幕服务的 REST 响应：
//   GET /v1/danmaku/{episodeId}?maxCount&fromTime&toTime
//   → {"danmakuList":[{"id","senderId","danmakuInfo":{"playTime","color","text","location"}}]}
// maxCount 默认 8000、fromTime 默认 0、toTime 默认 -1（负数=不限）。
// 响应**不含 episodeId**，媒体标识只能由适配器构造参数提供。
//
// 字段语义与去向见 adapters/animeko/common/src/sem/sem.mbt 头注释的总表。
//
// == 保真 ==
// - 原始字节整块内嵌 BlobAttachment（EXACT_BYTE），记录级 Ordinal 定位。
// - 整个原始 item 进 animeko.raw（保 -1 颜色形态与未建模键）→ EXACT_SEMANTIC。
// - 格式无发送时间/字号/透明度/weight：一律不发，不伪造（计划 §5.2）。
// - 空文本、非法 location、非对象元素 → 跳过 + FieldLoss；记录级 PARTIAL。
//
// == 反向转换器（计划 §22/§23）==
// - item.dan_any="lossy" → AdapterError::LossyReimportRejected
// - item.dan_any=HEX（内嵌 DanmakuRecord，content_digest 复核通过）→ 无损还原
// - 无 dan_any 字段：原生路径

///|
pub const ANIMEKO_JSON_ID : String = "dan_any.adapter.animeko-json"

///|
const ANIMEKO_ADAPTER_VERSION : String = "0.1.0"

///|
/// Animeko 弹幕 JSON 适配器
#derive(Eq)
pub struct AnimekoJsonAdapter {
  /// 媒体标识（官方响应不含 episodeId，抓取时由调用方注入；缺省空串）
  media_id : String
}

///|
pub fn AnimekoJsonAdapter::new() -> Self {
  { media_id: "", }
}

///|
/// 指定媒体编号——参与 origin_id_v1 的媒体身份材料
pub fn AnimekoJsonAdapter::with_media_id(media_id : String) -> Self {
  { media_id, }
}

///|
fn utf8(s : String) -> Bytes {
  @utf8.encode(s)
}

///|
fn json_to_int64(jv : @jsonlib.Json?) -> Int64? {
  match jv {
    Some(@jsonlib.Json::Number(n, ..)) =>
      if n >= -9.2233720368547758e18 && n <= 9.2233720368547758e18 {
        Some(n.to_int64())
      } else {
        None
      }
    Some(@jsonlib.Json::String(s)) => @json_ext.parse_int64_str(s)
    _ => None
  }
}

///|
fn jstr_opt(m : Map[String, @jsonlib.Json], key : String) -> String? {
  match m.get(key) {
    Some(@jsonlib.Json::String(s)) => Some(s)
    _ => None
  }
}

///|
fn ext(payload_type : String, data : String) -> @v3.ExtensionPayload {
  { platform: @sem.ANIMEKO_PLATFORM, payload_type, version: 1U, data: utf8(data) }
}

///|
/// 元信息
pub impl @adapter_api.DanmakuAdapter for AnimekoJsonAdapter with fn info(
  self,
) -> @adapter_api.AdapterInfo {
  ignore(self)
  {
    id: ANIMEKO_JSON_ID,
    version: ANIMEKO_ADAPTER_VERSION,
    platform: "animeko", carrier: "json", format_version: None, source: None,
  }
}

///|
/// 检测：官方 envelope 或含 danmakuInfo 的裸数组（判别见 envelope.mbt）
pub impl @adapter_api.DanmakuAdapter for AnimekoJsonAdapter with fn detect(
  self,
  bytes : Bytes,
) -> Bool {
  ignore(self)
  match detect_container(bytes) {
    Some(_) => true
    None => false
  }
}

///|
pub impl @adapter_api.DanmakuAdapter for AnimekoJsonAdapter with fn import_bytes(
  self,
  bytes : Bytes,
  idp : &@identity.RecordIdProvider,
) -> @v3.ImportBatch raise {
  let container = match detect_container(bytes) {
    Some(c) => c
    None => raise @adapter_api.AdapterError::UnsupportedFormat
  }
  let items = items_of(container)
  let records : Array[@v3.DanmakuRecord] = []
  let origins : Array[@v3.OriginRecord] = []
  let links : Array[@v3.OriginLink] = []
  let losses : Array[@v3.FieldLoss] = []
  let notes : Array[String] = []
  notes.push(
    "playTime 单位为毫秒（DanmakuContent.playTimeMillis 直用）→ position_ms 整数直取；负数/超 uint32 置空",
  )
  notes.push(
    "color 是 RGB Int，渲染端 Color(0xFF000000 or color.toUInt())：-1 与 16777215 都成不透明白 → color_argb = 0xFF000000 | 低24位",
  )
  notes.push(
    "location NORMAL 走 FloatingDanmakuTrack（left() = trackWidth - distanceX，从右向左消失）→ PLACEMENT_SCROLL_RTL",
  )
  notes.push(
    "格式无发送时间字段（DanmakuInfo 无时间戳）：不伪造 send_time（计划 §5.2）",
  )
  notes.push(
    "格式无字号/透明度/粗体（DanmakuStyle 是客户端本地配置，不随弹幕走）：不发 size_px/opacity/bold",
  )
  notes.push(
    "格式无 weight/点赞字段：不发 WeightSignal",
  )
  notes.push(
    "文本换行→空格是渲染层 DanmakuSanitizer 行为（只在播放时调用），不改数据 → v3 保留原文不 trim",
  )
  let mut index = 0
  for item in items {
    let tag = "[\{index}]"
    let map = match item {
      @jsonlib.Json::Object(m) => m
      _ => {
        losses.push({ field_path: "\{tag}", reason: "非对象元素，已跳过" })
        index += 1
        continue
      }
    }
    // ---- 反向转换器载体 ----
    let dan_any_str = match map.get(@sem.ANIMEKO_DAN_ANY_FIELD) {
      Some(@jsonlib.Json::String(s)) => s
      Some(_) =>
        raise @adapter_api.AdapterError::MalformedInput(
          "animeko \{tag} dan_any 字段非字符串（dan-any 内嵌载体已损坏）",
        )
      None => ""
    }
    match @sem.decode_dan_any(dan_any_str) {
      @sem.DanAnyDecodeResult::Lossy =>
        raise @adapter_api.AdapterError::LossyReimportRejected(
          "animeko \{tag} 有损转换产物不允许反向还原",
        )
      @sem.DanAnyDecodeResult::Invalid(reason) =>
        raise @adapter_api.AdapterError::MalformedInput("animeko \{tag} \{reason}")
      @sem.DanAnyDecodeResult::Restored(restored) => {
        records.push(restored)
        let danmaku_id = if restored.id == "" {
          idp.new_record_id()
        } else {
          restored.id
        }
        let author = match restored.data {
          Some(d) =>
            match d.author {
              Some(a) =>
                match a.id {
                  Some(i) => i.id
                  None => "anonymous"
                }
              None => "anonymous"
            }
          None => "anonymous"
        }
        let origin_id = @identity.origin_id_v1(
          @sem.ANIMEKO_PLATFORM,
          media_id=self.media_id,
          danmaku_id=danmaku_id,
          author_id=author,
        )
        origins.push({
          id: origin_id,
          platform: @sem.ANIMEKO_PLATFORM,
          format: "animeko.json",
          source_media: Some({ platform: @sem.ANIMEKO_PLATFORM, media_id: self.media_id }),
          source_danmaku: Some({ domain: @sem.ANIMEKO_PLATFORM, id: danmaku_id }),
          source_author: Some({ domain: @sem.ANIMEKO_PLATFORM, id: author }),
          adapter_id: ANIMEKO_JSON_ID,
          adapter_version: ANIMEKO_ADAPTER_VERSION,
          fidelity: Some({
            byte_fidelity: @v3.Fidelity::FIDELITY_EXACT_BYTE,
            semantic_fidelity: @v3.Fidelity::FIDELITY_EXACT_SEMANTIC,
            note: Some("标准语义由 dan-any 内嵌无损还原（content_digest 复核通过）"),
          }),
          imported_at_ms: None,
          extensions: [
            ext(
              @sem.ANIMEKO_EXT_RESTORED,
              @json_ext.jobj([
                ("carrier", @jsonlib.Json::string(@sem.ANIMEKO_DAN_ANY_FIELD)),
              ]).stringify(),
            ),
          ],
        })
        links.push({
          record_id: restored.id,
          origins: [
            {
              origin_id,
              locator: Some({
                locator: @v3.RecordLocator_Locator::Ordinal(index.reinterpret_as_uint()),
              }),
              raw: None,
            },
          ],
        })
        index += 1
        continue
      }
      @sem.DanAnyDecodeResult::Empty => ()
    }
    // ---- danmakuInfo ----
    let info = match map.get("danmakuInfo") {
      Some(@jsonlib.Json::Object(m)) => m
      _ => {
        losses.push({
          field_path: "\{tag}.danmakuInfo",
          reason: "danmakuInfo 缺失或非对象，已跳过该条",
        })
        index += 1
        continue
      }
    }
    // ---- 文本（空/纯空白跳过：validate_record 拒绝 EMPTY_TEXT）----
    let content = match jstr_opt(info, "text") {
      Some(s) => s
      None => {
        losses.push({
          field_path: "\{tag}.danmakuInfo.text",
          reason: "text 缺失或非字符串，已跳过该条",
        })
        index += 1
        continue
      }
    }
    if content.trim().to_owned() == "" {
      losses.push({
        field_path: "\{tag}.danmakuInfo.text",
        reason: "空文本弹幕已跳过（标准模型拒绝空内容），原始字节保留",
      })
      index += 1
      continue
    }
    // ---- location ----
    let placement = match jstr_opt(info, "location") {
      Some(s) =>
        match @sem.location_to_placement(s) {
          Some(p) => p
          None => {
            losses.push({
              field_path: "\{tag}.danmakuInfo.location",
              reason: "location=\"\{s}\" 非法（只支持 TOP/BOTTOM/NORMAL），已跳过该条",
            })
            index += 1
            continue
          }
        }
      None => {
        losses.push({
          field_path: "\{tag}.danmakuInfo.location",
          reason: "location 缺失或非字符串，已跳过该条",
        })
        index += 1
        continue
      }
    }
    // ---- 时间 ----
    let position_ms : UInt32? = match json_to_int64(info.get("playTime")) {
      Some(v) =>
        match @sem.playtime_to_position_ms(v) {
          Some(ms) => Some(ms)
          None => {
            losses.push({
              field_path: "\{tag}.danmakuInfo.playTime",
              reason: "playTime=\{v} 非法（负数或超毫秒上限），时间置空",
            })
            None
          }
        }
      None => {
        losses.push({
          field_path: "\{tag}.danmakuInfo.playTime",
          reason: "playTime 缺失或非数字，时间置空（不伪造）",
        })
        None
      }
    }
    // ---- 颜色 ----
    let color_argb : UInt32? = match json_to_int64(info.get("color")) {
      Some(v) =>
        if @sem.is_legal_color(v) {
          Some(@sem.color_to_argb(v))
        } else {
          losses.push({
            field_path: "\{tag}.danmakuInfo.color",
            reason: "color=\{v} 越界（只接受 -1 与 0..0xFFFFFF），颜色置空",
          })
          None
        }
      None => {
        losses.push({
          field_path: "\{tag}.danmakuInfo.color",
          reason: "color 缺失或非数字，颜色置空",
        })
        None
      }
    }
    // ---- 身份 ----
    let danmaku_id = match jstr_opt(map, "id") {
      Some(s) =>
        if s != "" {
          s
        } else {
          idp.new_record_id()
        }
      None => idp.new_record_id()
    }
    let author = match jstr_opt(map, "senderId") {
      Some(s) =>
        if s != "" {
          s
        } else {
          "anonymous"
        }
      None => "anonymous"
    }
    // ---- 语义体 ----
    let data_sem : @v3.Danmaku = {
      time: match position_ms {
        Some(ms) => Some({ position_ms: ms, duration_ms: None })
        None => None
      },
      author: Some({ id: Some({ domain: @sem.ANIMEKO_PLATFORM, id: author }) }),
      classification: Some({ tags: [] }),
      appearance: Some({
        placement,
        font: Some({
          size_px: None,
          color_argb,
          opacity: None,
          gradient: None, bold: None,
        }),
      }),
      content: Some({ body: @v3.DanmakuContent_Body::Text(content) }),
      send_time: None,
    }
    records.push({
      id: danmaku_id,
      data: Some(data_sem),
      content_digest: Some(@digest.semantic_digest(data_sem)),
    })
    let origin_id = @identity.origin_id_v1(
      @sem.ANIMEKO_PLATFORM,
      media_id=self.media_id,
      danmaku_id=danmaku_id,
      author_id=author,
    )
    let semantic_fidelity = if losses
      .iter()
      .any(l => l.field_path.has_prefix(tag + ".")) {
      @v3.Fidelity::FIDELITY_PARTIAL
    } else {
      @v3.Fidelity::FIDELITY_EXACT_SEMANTIC
    }
    // 整个原始 item 进 animeko.raw（保 -1 与未建模键）
    let raw_pairs : Array[(String, @jsonlib.Json)] = []
    for key in map.keys() {
      match map.get(key) {
        Some(v) => raw_pairs.push((key, v))
        None => ()
      }
    }
    origins.push({
      id: origin_id,
      platform: @sem.ANIMEKO_PLATFORM,
      format: "animeko.json",
      source_media: Some({ platform: @sem.ANIMEKO_PLATFORM, media_id: self.media_id }),
      source_danmaku: Some({ domain: @sem.ANIMEKO_PLATFORM, id: danmaku_id }),
      source_author: Some({ domain: @sem.ANIMEKO_PLATFORM, id: author }),
      adapter_id: ANIMEKO_JSON_ID,
      adapter_version: ANIMEKO_ADAPTER_VERSION,
      fidelity: Some({
        byte_fidelity: @v3.Fidelity::FIDELITY_EXACT_BYTE,
        semantic_fidelity,
        note: None,
      }),
      imported_at_ms: None,
      extensions: {
        let exts = [ext(@sem.ANIMEKO_EXT_RAW, @json_ext.jobj(raw_pairs).stringify())]
        match jstr_opt(map, "id") {
          Some(s) if s != "" => {
            exts.push(@json_ext.make_platform_id_ext(@sem.ANIMEKO_PLATFORM, s))
          }
          _ => ()
        }
        exts
      },
    })
    links.push({
      record_id: danmaku_id,
      origins: [
        {
          origin_id,
          locator: Some({
            locator: @v3.RecordLocator_Locator::Ordinal(index.reinterpret_as_uint()),
          }),
          raw: None,
        },
      ],
    })
    index += 1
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


///| 统一流式接口：所有 adapter 都以 parse_stream(self) 创建有状态会话。
pub impl @adapter_api.StreamParsable for AnimekoJsonAdapter with fn new_stream(self) -> @adapter_api.ChunkAccumulatingStream {
  @adapter_api.ChunkAccumulatingStream::new(self)
}


///| 逐 item 单遍解析能力。
pub fn AnimekoJsonAdapter::streaming(self : AnimekoJsonAdapter) -> @import_contract.StreamingAdapter {
  {
    carrier: fn() {
      @import_contract.CarrierSpec::JsonItems({
        array_keys: ["danmakuList"],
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
