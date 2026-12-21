// 咪咕视频（migu / miguvideo）弹幕 JSON 适配器。
//
// 字段语义与去向见 adapters/migu/common/src/sem/sem.mbt 头注释的字段去向总表。
// envelope 判别见 envelopes.mbt，扩展载荷划分见 extensions.mbt。
//
// == 输入：三种 envelope（同构 item）==
// 1) 原始响应 {"code":200,"body":{"result":[...]}}（AES 解密后）
// 2) 包一层 {"result":[...]}
// 3) 兜底：根级裸数组（宿主摊平后的条目数组）
//
// == 保真 ==
// - 原始字节整块内嵌 BlobAttachment（EXACT_BYTE），记录级 Ordinal 定位。
// - 全部原始标量进扩展 → 无 FieldLoss 时 EXACT_SEMANTIC。
// - 不发 size_px：响应 textsize 不被官方渲染读取，客户端本地字号档位才是真的。
// - 不发 opacity：customOpacity 是客户端本地设置。
// - 不建 Tag：无字幕/高级/交互/直播/保护概念。
// - 渐变（colorList 长度 ≥2）→ color_argb 取首色 + FieldLoss，全数组进 migu.style。
// - 空文本弹幕跳过（validate_record 拒绝空内容）→ FieldLoss + PARTIAL。
//
// == 反向转换器（§22/§23/§24）==
// - item.dan_any="lossy" → AdapterError::LossyReimportRejected
// - item.dan_any=HEX（内嵌 DanmakuRecord，content_digest 复核通过）→ 无损还原
// - 无 dan_any 字段：原生路径

///|
pub const MIGU_JSON_ID : String = "dan_any.adapter.migu-json"

///|
const MIGU_ADAPTER_VERSION : String = "0.1.0"

///|
/// 咪咕弹幕 JSON 适配器
#derive(Eq)
pub struct MiguJsonAdapter {
  /// 媒体标识（numid / pId）。由调用方注入以便跨集区分。空串表示未知。
  media_id : String
}

///|
pub fn MiguJsonAdapter::new() -> Self {
  { media_id: "", }
}

///|
pub fn MiguJsonAdapter::with_media_id(media_id : String) -> Self {
  { media_id, }
}

///|
fn utf8(s : String) -> Bytes {
  @utf8.encode(s)
}

///|
fn jstr_opt(m : Map[String, @jsonlib.Json], key : String) -> String? {
  match m.get(key) {
    Some(@jsonlib.Json::String(s)) => Some(s)
    _ => None
  }
}

///|
/// 数值（Number）→ Int64（含大数保护）
fn jint64_opt(m : Map[String, @jsonlib.Json], key : String) -> Int64? {
  match m.get(key) {
    Some(@jsonlib.Json::Number(n, ..)) =>
      if n >= -9.2233720368547758e18 && n <= 9.2233720368547758e18 {
        Some(n.to_int64())
      } else {
        None
      }
    _ => None
  }
}

///|
/// 源弹幕 id：commentId（官方 100% 存在，稳定 ID）。数字串与字符串都接受。
fn src_danmaku_id(map : Map[String, @jsonlib.Json]) -> String {
  match jstr_opt(map, "commentId") {
    Some(s) => s
    None =>
      match jint64_opt(map, "commentId") {
        Some(v) => v.to_string()
        None => ""
      }
  }
}

///|
/// `type` 的字符串形态（官方是字符串 "4"/"5"/"6"/"0"）。
fn type_str(map : Map[String, @jsonlib.Json]) -> String {
  match jstr_opt(map, "type") {
    Some(s) => s
    None =>
      match jint64_opt(map, "type") {
        Some(v) => v.to_string()
        None => ""
      }
  }
}

///|
/// 颜色：textcolor 原值 → RGB。
/// 官方规则（DMK_Util）：空或 "FFFFFF" → `#FBFFFF`（即 RGB 0xFBFFFF）；
/// 其它值补 # 后解析。这里直接走 parse_color（同时接受带/不带 #）。
fn color_rgb(map : Map[String, @jsonlib.Json]) -> Int64? {
  let raw = match jstr_opt(map, "textcolor") {
    Some(s) => s
    None => return None
  }
  // 官方 DMK_Util.convertChatMessage 原文：
  //   if (TextUtils.isEmpty(textcolor) || TextUtils.equals(textcolor, "FFFFFF")) textcolor = "#FBFFFF"
  // 注意官方只匹配**不带 # 的 "FFFFFF"**，带 # 的 "#FFFFFF" 走正常解析（保持纯白）。
  if raw == "" || raw == "FFFFFF" {
    return @sem.parse_color(@sem.MIGU_DEFAULT_COLOR)
  }
  match @sem.parse_color(raw) {
    Some(v) => Some(v)
    None => None
  }
}

///|
/// colorList 首色（渐变时取首色，与 textcolor 可能不同）
fn color_list_first(map : Map[String, @jsonlib.Json]) -> String? {
  match jstr_opt(map, "colorList") {
    Some(s) => {
      let parts = @sem.split_color_list(s)
      if parts.length() > 0 {
        Some(parts[0])
      } else {
        None
      }
    }
    None => None
  }
}

///|
/// colorList 长度（判渐变）

///|
pub impl @adapter_api.DanmakuAdapter for MiguJsonAdapter with fn info(
  self,
) -> @adapter_api.AdapterInfo {
  ignore(self)
  { id: MIGU_JSON_ID, version: MIGU_ADAPTER_VERSION, platform: "migu", carrier: "json", format_version: None, source: None, }
}

///|
/// 检测：三种 envelope 任一命中（判别见 envelopes.mbt）
pub impl @adapter_api.DanmakuAdapter for MiguJsonAdapter with fn detect(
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
pub impl @adapter_api.DanmakuAdapter for MiguJsonAdapter with fn import_bytes(
  self,
  bytes : Bytes,
  idp : &@identity.RecordIdProvider,
) -> @v3.DanmakuBundle raise {
  let env = match detect_envelope(bytes) {
    Some(e) => e
    None => raise @adapter_api.AdapterError::UnsupportedFormat
  }
  let items = match items_of(env) {
    Some(a) => a
    None => raise @adapter_api.AdapterError::MalformedInput("无法从 envelope 提取条目数组")
  }
  let records : Array[@v3.DanmakuRecord] = []
  let origins : Array[@v3.OriginRecord] = []
  let origin_metas : Array[@v3.OriginMeta] = []
  let links : Array[@v3.OriginLink] = []
  let losses : Array[@v3.FieldLoss] = []
  let notes : Array[String] = []
  notes.push("playtime 是整秒（30 秒分片内绝对秒），position_ms = playtime × 1000")
  notes.push("type 位置映射：4→BOTTOM、5→TOP、其余（6/0/未知）→SCROLL_RTL（APK WrapChatMsg.getType 原文）")
  notes.push("textcolor 空或 FFFFFF 按官方 DMK_Util 归一化为 #FBFFFF")
  notes.push("不发 size_px：响应 textsize 不被官方渲染读取，客户端本地字号档位才是真的")
  notes.push("不发 opacity：customOpacity 是客户端本地设置")
  notes.push("不建 Tag：官方无字幕/高级/交互/直播/保护概念")
  notes.push("不发 WeightSignal：praiseCount 是点赞计数，官方无换算公式；原值进 migu.signals")
  notes.push("渐变 colorList 多色真实上屏（官网 CSS linear-gradient + APK LinearGradient），v3 单色模型取首色 + FieldLoss")
  notes.push("tsl 是毫秒墙钟发送时间 → send_time；ts 是 15 位语义未知串，只作原值")
  let mut index = 0
  let origin_tracker = @identity.DigestOriginTracker::new()
  @progress.begin_import_batch(items.length())
  for item in items {
    @progress.report_advance()
    let tag = "[\{index}]"
    let losses_before = losses.length()
    let map = match item {
      @jsonlib.Json::Object(m) => m
      _ => {
        losses.push({ field_path: "\{tag}", reason: "非对象元素，已跳过" })
        index += 1
        continue
      }
    }
    // ---- 反向转换器载体 ----
    let dan_any_str = match map.get(@sem.MIGU_DAN_ANY_FIELD) {
      Some(@jsonlib.Json::String(s)) => s
      Some(_) =>
        raise @adapter_api.AdapterError::MalformedInput(
          "migu \{tag} dan_any 字段非字符串（dan-any 内嵌载体已损坏）",
        )
      None => ""
    }
    match @sem.decode_dan_any(dan_any_str) {
      @sem.DanAnyDecodeResult::Lossy =>
        raise @adapter_api.AdapterError::LossyReimportRejected(
          "migu \{tag} 有损转换产物不允许反向还原（commentId=\{src_danmaku_id(map)}）",
        )
      @sem.DanAnyDecodeResult::Invalid(reason) =>
        raise @adapter_api.AdapterError::MalformedInput("migu \{tag} \{reason}")
      @sem.DanAnyDecodeResult::Restored(restored) => {
        records.push(restored)
        let media = self.media_id
        let exts = build_extensions(map, [])
        let _restored_meta_idx = @json_ext.intern_origin_meta(origin_metas, {
          platform: @sem.MIGU_PLATFORM,
          format: "migu.json",
          source_media: if media != "" { Some({ platform: @sem.MIGU_PLATFORM, media_id: media }) } else { None },
          adapter_id: MIGU_JSON_ID,
          adapter_version: MIGU_ADAPTER_VERSION,
          default_fidelity: None,
          extensions: [],
        })
        let (origin, link) = @dan_any.build_restored_origin(
          platform=@sem.MIGU_PLATFORM,
          format="migu.json",
          adapter_id=MIGU_JSON_ID,
          adapter_version=MIGU_ADAPTER_VERSION,
          restored~,
          media_id=media,
          ordinal=index,
          extra_extensions=exts,
          meta_index=_restored_meta_idx,
        )
        origins.push(origin)
        links.push(link)
        index += 1
        continue
      }
      @sem.DanAnyDecodeResult::Empty => ()
    }
    // ---- 内容（空/纯空白跳过）----
    let content = match jstr_opt(map, "msg") {
      Some(s) => s
      None => {
        losses.push({ field_path: "\{tag}.msg", reason: "msg 缺失或非字符串，已跳过该条" })
        index += 1
        continue
      }
    }
    if content.trim().to_owned() == "" {
      losses.push({
        field_path: "\{tag}.msg",
        reason: "空文本弹幕已跳过（标准模型拒绝空内容），原始字节保留",
      })
      index += 1
      continue
    }
    // ---- 时间（playtime 是秒）----
    let position_ms : UInt32? = match jint64_opt(map, "playtime") {
      Some(t) =>
        match @sem.playtime_to_position_ms(t) {
          Some(ms) => Some(ms)
          None => {
            losses.push({
              field_path: "\{tag}.playtime",
              reason: "playtime=\{t} 非法（负数或换算后超 uint32 毫秒上限），时间置空",
            })
            None
          }
        }
      None => {
        match jstr_opt(map, "playtime") {
          Some(s) =>
            match @json_ext.parse_int64_str(s) {
              Some(t) =>
                match @sem.playtime_to_position_ms(t) {
                  Some(ms) => Some(ms)
                  None => {
                    losses.push({
                      field_path: "\{tag}.playtime",
                      reason: "playtime 字符串值 \{s} 换算后超范围，时间置空",
                    })
                    None
                  }
                }
              None => {
                losses.push({ field_path: "\{tag}.playtime", reason: "playtime 字符串非数值，时间置空" })
                None
              }
            }
          None => {
            losses.push({ field_path: "\{tag}.playtime", reason: "playtime 缺失，时间置空（不伪造）" })
            None
          }
        }
      }
    }
    // ---- 位置（type）----
    let placement = @sem.placement_of(type_str(map))
    // ---- 颜色 ----
    // 渐变弹幕（colorList 长度 ≥2）真实上屏渐变，v3 单色模型取首色 + FieldLoss。
    // 无 colorList 时用 textcolor（官方默认 #FBFFFF）。
    let color_argb : UInt32? =
      match color_list_first(map) {
        Some(c) =>
          match @sem.parse_color(c) {
            Some(rgb) => Some(@sem.rgb_value_to_argb(rgb))
            None =>
              match color_rgb(map) {
                Some(rgb) => Some(@sem.rgb_value_to_argb(rgb))
                None => None
              }
          }
        None =>
          match color_rgb(map) {
            Some(rgb) => Some(@sem.rgb_value_to_argb(rgb))
            None => None
          }
      }
    // 多色渐变 → 标准 TextGradient（2026-12-01 D9）；官方方向坐标 0,0→1,0
    // 即水平向右（angle_deg=90），原始方向坐标仍保留在 migu.style。
    let gradient : @v3.TextGradient? = match jstr_opt(map, "colorList") {
      Some(s) => {
        let colors : Array[UInt32] = []
        for hex in @sem.split_color_list(s) {
          match @sem.parse_color(hex) {
            Some(rgb) => colors.push(@sem.rgb_value_to_argb(rgb))
            None => ()
          }
        }
        match @color.gradient_even(colors) {
          Some(g) => Some(@v3.TextGradient::{ stops: g.stops, angle_deg: Some(90U) })
          None => None
        }
      }
      None => None
    }
    // ---- 发送时间（tsl 毫秒墙钟）----
    let send_time : @protobuf.Timestamp? = match jint64_opt(map, "tsl") {
      Some(tsl) =>
        match @sem.tsl_to_timestamp(tsl) {
          Some(ts) => Some(ts)
          None => {
            losses.push({ field_path: "\{tag}.tsl", reason: "tsl=\{tsl} 超出合理墙钟范围，send_time 置空" })
            None
          }
        }
      None =>
        match jstr_opt(map, "tsl") {
          Some(s) =>
            match @json_ext.parse_int64_str(s) {
              Some(tsl) =>
                match @sem.tsl_to_timestamp(tsl) {
                  Some(ts) => Some(ts)
                  None => None
                }
              None => None
            }
          None => None
        }
    }
    // ---- 计数 / 标志（不发 WeightSignal）----
    match jint64_opt(map, "praiseCount") {
      Some(v) =>
        if !@sem.is_valid_counter(v) {
          losses.push({
            field_path: "\{tag}.praiseCount",
            reason: "praiseCount=\{v} 超出合法计数范围，原始值保留于 migu.raw",
          })
        }
      None => ()
    }
    // ---- 作者 / 记录 ID ----
    let uid = jstr_opt(map, "uid").unwrap_or("")
    let author : @v3.Author? = if uid == "" {
      None
    } else {
      Some({ id: Some({ domain: @sem.MIGU_PLATFORM, id: uid }) })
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
        font: Some({
          size_px: None,
          color_argb,
          opacity: None,
          gradient, bold: None,
        }),
      }),
      content: Some({ body: @v3.DanmakuContent_Body::Text(content) }),
      send_time,
    }
    let src_id = src_danmaku_id(map)
    let record_id = if src_id != "" {
      src_id
    } else {
      losses.push({
        field_path: "\{tag}.commentId",
        reason: "commentId 缺失，记录 id 由 RecordIdProvider 生成（origin 身份不稳定）",
      })
      idp.new_record_id()
    }
    let content_digest = @digest.semantic_digest(data_sem)
    records.push({
      id: record_id,
      data: Some(data_sem),
      content_digest: Some(content_digest),
    })
    let origin_danmaku_id = if src_id != "" {
      src_id
    } else {
      origin_tracker.next_fallback_danmaku_id(content_digest)
    }
    let origin_id = @identity.origin_id_v1(
      @sem.MIGU_PLATFORM,
      media_id=self.media_id,
      danmaku_id=origin_danmaku_id,
      author_id="",
    )
    let semantic_fidelity = if losses.length() > losses_before {
      @v3.Fidelity::FIDELITY_PARTIAL
    } else {
      @v3.Fidelity::FIDELITY_EXACT_SEMANTIC
    }
    let exts = build_extensions(map, [])
    let _origin_pid = src_id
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
        platform: @sem.MIGU_PLATFORM,
        format: "migu.json",
        source_media: Some({ platform: @sem.MIGU_PLATFORM, media_id: self.media_id }),
        adapter_id: MIGU_JSON_ID,
        adapter_version: MIGU_ADAPTER_VERSION,
        default_fidelity: _default_fid,
        extensions: [],
      })
      let _rec_fid = if _eff_fid == _default_fid { None } else { _eff_fid }
      origins.push({
        id: origin_id,
        meta_index: _meta_idx,
        source_danmaku: if src_id != "" {
        Some({ domain: @sem.MIGU_PLATFORM, id: src_id })
      } else {
        None
      },
        source_author: if uid == "" {
        None
      } else {
        Some({ domain: @sem.MIGU_PLATFORM, id: uid })
      },
        fidelity: _rec_fid,
        imported_at_ms: None,
        extensions: exts,
        platform_id: _origin_pid,
      })
    }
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
  @progress.finish_import_batch()
  {
    records,
    origins,
    origin_links: links,
    attachments: [
      { sha256: Bytes::from_array(@crypto.sha256(bytes)), data: bytes },
    ],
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
pub impl @adapter_api.StreamParsable for MiguJsonAdapter with fn new_stream(self) -> @adapter_api.ChunkAccumulatingStream {
  @adapter_api.ChunkAccumulatingStream::new(self)
}

///|
pub impl @adapter_api.DanmakuAdapter for MiguJsonAdapter with fn import_bytes_with_config(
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
    Some(id) => MiguJsonAdapter::with_media_id(id)
    None => self
  }
  @adapter_api.DanmakuAdapter::import_bytes(target, bytes, idp)
}
