// 乐视视频（leshi / le.com）弹幕 JSON 适配器。
//
// 字段语义与去向见 adapters/leshi/common/src/sem/sem.mbt 头注释的字段去向总表。
// envelope 判别见 envelopes.mbt，扩展载荷划分见 extensions.mbt。
//
// == 输入 ==
// `{code:200,data:{list:[16 键 item...],user:[]}}`（纯 JSON 或 `vjs_N(...)` JSONP）
//
// == 保真 ==
// - 原始字节整块内嵌 BlobAttachment（EXACT_BYTE），记录级 Ordinal 定位。
// - 整条原始 item 无条件进 leshi.raw；原生导出逐字回放。
// - 官方渲染器只用 start/txt/color/font/position；其余 11 键进 leshi.signals + raw。
// - 位置 1=顶/3=底/其余（含 2/4）=滚；font 档位→CSS 像素记 FieldLoss；
//   color 大小写双写原样保留；addtime Unix 秒 → send_time。
//
// == 反向转换器 ==
// - item.dan_any="lossy" → LossyReimportRejected
// - item.dan_any=HEX（content_digest 复核通过）→ 无损还原
// - 无 dan_any 字段：原生路径

///|
pub const LESHI_JSON_ID : String = "dan_any.adapter.leshi-json"

///|
const LESHI_ADAPTER_VERSION : String = "0.1.0"

///|
/// 乐视视频弹幕 JSON 适配器
#derive(Eq)
pub struct LeshiJsonAdapter {
  /// 媒体标识（vid）。由调用方注入；响应本身不含 vid，不伪造。
  media_id : String
}

///|
pub fn LeshiJsonAdapter::new() -> Self {
  { media_id: "", }
}

///|
pub fn LeshiJsonAdapter::with_media_id(media_id : String) -> Self {
  { media_id, }
}

///|
/// 数字或十进制数字串 → Int64（start/position/uid/addtime 两形态都接受）
fn int_like(v : @jsonlib.Json?) -> Int64? {
  match v {
    Some(@jsonlib.Json::Number(n, ..)) => {
      let i = n.to_int64()
      if i.to_double() == n { Some(i) } else { None }
    }
    Some(@jsonlib.Json::String(s)) => {
      let t = s.trim()
      if t == "" {
        return None
      }
      let mut v : Int64 = 0L
      for ch in t {
        let code = ch.to_int()
        if code < 0x30 || code > 0x39 {
          return None
        }
        let digit = (code - 0x30).to_int64()
        // 先检查再乘：避免长串回绕成小合法值绕过 uint32 边界检查
        if v > 922337203685477580L ||
          (v == 922337203685477580L && digit > 7L) {
          return None
        }
        v = v * 10L + digit
      }
      Some(v)
    }
    _ => None
  }
}

///|
/// 浮点秒字段 → (秒, 纳秒)。线上 start 可能是整数或带 3 位小数的数字。
fn start_decimal(map : Map[String, @jsonlib.Json]) -> (Int64, Int64)? {
  match map.get("start") {
    Some(@jsonlib.Json::Number(n, ..)) => {
      // 保留最多 3 位毫秒：用原始 repr（@jsonlib.parse 已开启 preserve_number_repr）
      // 直接乘 1000 取整，避免 Double  RepresentationNoise。
      let ms = (n * 1000.0).round().to_int64()
      if ms < 0L {
        None
      } else {
        Some((ms / 1000L, (ms % 1000L) * 1000000L))
      }
    }
    Some(@jsonlib.Json::String(s)) => @sem.parse_seconds_decimal(s)
    _ => None
  }
}

///|
/// 取 record id：官方 _id 是 19 位十进制串，非法则回退 idp
fn src_id_of(map : Map[String, @jsonlib.Json]) -> String {
  match jstr_opt(map, "_id") {
    Some(s) =>
      if s.length() == 19 {
        for ch in s {
          let code = ch.to_int()
          if code < 0x30 || code > 0x39 {
            return ""
          }
        }
        s
      } else {
        ""
      }
    None =>
      match map.get("_id") {
        Some(@jsonlib.Json::Number(n, ..)) =>
          if n >= 1.0 && n <= 9999999999999999999.0 {
            n.to_int64().to_string()
          } else {
            ""
          }
        _ => ""
      }
  }
}

///|
/// 小工具：构造 leshi 扩展（本文件定义一次，transformer 复用）
fn leshi_ext_here(payload_type : String, data : String) -> @v3.ExtensionPayload {
  { platform: @sem.LESHI_PLATFORM, payload_type, version: 1U, data: utf8(data) }
}

///|
pub impl @adapter_api.DanmakuAdapter for LeshiJsonAdapter with fn info(
  self,
) -> @adapter_api.AdapterInfo {
  ignore(self)
  { id: LESHI_JSON_ID, version: LESHI_ADAPTER_VERSION, platform: "leshi", carrier: "json", format_version: None, source: None, }
}

///|
pub impl @adapter_api.DanmakuAdapter for LeshiJsonAdapter with fn detect(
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
pub impl @adapter_api.DanmakuAdapter for LeshiJsonAdapter with fn import_bytes(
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
    None => raise @adapter_api.AdapterError::MalformedInput("data.list 不是数组")
  }
  let doc = doc_of(env)
  let doc_ext = doc_extension(doc)
  let notes : Array[String] = []
  notes.push("hd-my.le.com/danmu/list（一手）：code=200 + data.list 16 键 item；官方 player.js getTotalData 用 start=currentTime+5, amount=2000，无 end 参数")
  notes.push("官方 insertItem 只消费 start/txt/color/font/position：1 顶/3 底/其余（含 2/4）滚；data.user 恒空且 bundle 不读，不进标准语义")
  notes.push("mapFontsize l=24px/m=20px/s=18px 是官方 CSS 值，非数据模型字段 → size_px 记 FieldLoss")
  notes.push("color 6 位 hex 大小写原样保留（样本 ffffff/FFFFFF 双写）；000000 官方 UI 改白但标准语义保留黑并发 FieldLoss")
  notes.push("addtime 是 Unix 秒（1795960009=2026-11-29 13:46:49 UTC），进 send_time nanos=0，bundle 无时区逻辑")
  notes.push("from/vip/version/region/appid/sappid/platid/type 官方渲染器完全不读 → leshi.signals，不发 WeightSignal/Tag")
  notes.push("社区 danmu_api 的 start/end、[leshi] 后缀、font=25 不采纳；冲突以官方 JS 为准")
  notes.push("整条原始 item（含未知键）无条件进 leshi.raw，原生导出逐字回放")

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
    let dan_any_str = match map.get(@sem.LESHI_DAN_ANY_FIELD) {
      Some(@jsonlib.Json::String(s)) => s
      Some(_) =>
        raise @adapter_api.AdapterError::MalformedInput(
          "leshi \{tag} dan_any 字段非字符串（dan-any 内嵌载体已损坏）",
        )
      None => ""
    }
    match @sem.decode_dan_any(dan_any_str) {
      @sem.DanAnyDecodeResult::Lossy =>
        raise @adapter_api.AdapterError::LossyReimportRejected(
          "leshi \{tag} 有损转换产物不允许反向还原",
        )
      @sem.DanAnyDecodeResult::Invalid(reason) =>
        raise @adapter_api.AdapterError::MalformedInput("leshi \{tag} \{reason}")
      @sem.DanAnyDecodeResult::Restored(restored) => {
        let src_id = src_id_of(map)
        let origin_id = @identity.origin_id_v1(
          @sem.LESHI_PLATFORM,
          media_id=self.media_id,
          danmaku_id=if src_id == "" { restored.id } else { src_id },
          author_id="",
        )
        let restored_tip = leshi_ext_here(
          @sem.LESHI_EXT_RESTORED,
          obj_of([("carrier", @jsonlib.Json::string(@sem.LESHI_DAN_ANY_FIELD))]).stringify(),
        )
        let exts = build_extensions(map, [restored_tip])
        if src_id != "" {
          exts.push(@json_ext.make_platform_id_ext(@sem.LESHI_PLATFORM, src_id))
        }
        origins.push({
          id: origin_id,
          platform: @sem.LESHI_PLATFORM,
          format: "leshi.json",
          source_media: Some({ platform: @sem.LESHI_PLATFORM, media_id: self.media_id }),
          source_danmaku: Some({ domain: @sem.LESHI_PLATFORM, id: src_id }),
          source_author: None,
          adapter_id: LESHI_JSON_ID,
          adapter_version: LESHI_ADAPTER_VERSION,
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
    let content = match jstr_opt(map, "txt") {
      Some(s) => s
      None => {
        losses.push({ field_path: tag, reason: "txt 正文缺失，已跳过该条" })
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
    // ---- 时间（浮点秒，先判上限再乘） ----
    let dec = start_decimal(map)
    let position_ms = match dec {
      Some((sec, nanos)) =>
        match @sem.seconds_to_ms(sec, nanos) {
          Some(ms) => Some(ms)
          None => {
            losses.push({
              field_path: "\{tag}.start",
              reason: "start 播放秒超出 0..4294967295 毫秒，时间置空（不回绕）",
            })
            None
          }
        }
      None => {
        losses.push({
          field_path: "\{tag}.start",
          reason: "start 不是合法十进制播放秒，时间置空",
        })
        None
      }
    }
    // ---- 位置 ----
    let pos_raw = match int_like(map.get("position")) {
      Some(p) => p
      None => {
        losses.push({
          field_path: "\{tag}.position",
          reason: "position 非法，按官方 else 分支回退滚动",
        })
        4L
      }
    }
    let placement = @sem.position_of(pos_raw)
    if pos_raw != 1L && pos_raw != 2L && pos_raw != 3L && pos_raw != 4L {
      losses.push({
        field_path: "\{tag}.position",
        reason: "position=\{pos_raw} 非官方 1/2/3/4，按官方 else 分支滚动",
      })
    }
    // ---- 颜色 ----
    let color_argb : UInt32? = match jstr_opt(map, "color") {
      Some(s) =>
        match @sem.hex_color_to_argb(s) {
          Some(c) => {
            if s == "000000" {
              losses.push({
                field_path: "\{tag}.color",
                reason: "color=000000 官方 UI 渲染为白，标准语义保留黑并记 FieldLoss",
              })
            }
            Some(c)
          }
          None => {
            losses.push({
              field_path: "\{tag}.color",
              reason: "color=\"\{s}\" 不是 6 位 hex，颜色置空",
            })
            None
          }
        }
      None => {
        losses.push({ field_path: "\{tag}.color", reason: "color 缺失，颜色置空" })
        None
      }
    }
    // ---- 字号（官方 CSS 档位，非数据字段） ----
    let size_px : UInt32? = match jstr_opt(map, "font") {
      Some(s) =>
        match @sem.font_to_px(s) {
          Some(px) => {
            losses.push({
              field_path: "\{tag}.font",
              reason: "font=\"\{s}\" 档位→\{px}px 来自官方 CSS mapFontsize，非数据模型字段",
            })
            Some(px)
          }
          None => {
            losses.push({
              field_path: "\{tag}.font",
              reason: "font=\"\{s}\" 非官方 s/m/l 档位，字号置空",
            })
            None
          }
        }
      None => {
        losses.push({ field_path: "\{tag}.font", reason: "font 缺失，字号置空" })
        None
      }
    }
    // ---- 发送时间（Unix 秒） ----
    let send_time = match int_like(map.get("addtime")) {
      Some(sec) =>
        match @sem.unix_seconds_to_timestamp(sec) {
          Some(ts) => Some(ts)
          None => {
            losses.push({
              field_path: "\{tag}.addtime",
              reason: "addtime 不在 2000..2100 Unix 秒范围，send_time 置空",
            })
            None
          }
        }
      None => {
        losses.push({ field_path: "\{tag}.addtime", reason: "addtime 非法，send_time 置空" })
        None
      }
    }
    // ---- 作者与 ID ----
    let uid_raw = match int_like(map.get("uid")) {
      Some(uid) => uid.to_string()
      None => ""
    }
    let author : @v3.Author? = if uid_raw == "" || uid_raw == "0" {
      None
    } else {
      Some({ id: Some({ domain: @sem.LESHI_PLATFORM, id: uid_raw }) })
    }
    let src_id = src_id_of(map)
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
        font: Some({ size_px, color_argb, opacity: None, gradient: None, bold: None }),
      }),
      content: Some({ body: @v3.DanmakuContent_Body::Text(content) }),
      send_time,
    }
    records.push({
      id: record_id,
      data: Some(data_sem),
      content_digest: Some(@digest.semantic_digest(data_sem)),
    })
    let origin_id = @identity.origin_id_v1(
      @sem.LESHI_PLATFORM,
      media_id=self.media_id,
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
      exts.push(@json_ext.make_platform_id_ext(@sem.LESHI_PLATFORM, src_id))
    }
    origins.push({
      id: origin_id,
      platform: @sem.LESHI_PLATFORM,
      format: "leshi.json",
      source_media: Some({ platform: @sem.LESHI_PLATFORM, media_id: self.media_id }),
      source_danmaku: Some({ domain: @sem.LESHI_PLATFORM, id: src_id }),
      source_author: if author_id_of(author) == "" {
        None
      } else {
        Some({ domain: @sem.LESHI_PLATFORM, id: author_id_of(author) })
      },
      adapter_id: LESHI_JSON_ID,
      adapter_version: LESHI_ADAPTER_VERSION,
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
/// 从 Author 里取 id（用于 origin.source_author）
fn author_id_of(author : @v3.Author?) -> String {
  match author {
    Some({ id: Some(ident) }) => ident.id
    _ => ""
  }
}


///| 统一流式接口：所有 adapter 都以 parse_stream(self) 创建有状态会话。
pub impl @adapter_api.StreamParsable for LeshiJsonAdapter with fn new_stream(self) -> @adapter_api.ChunkAccumulatingStream {
  @adapter_api.ChunkAccumulatingStream::new(self)
}


///| 逐 item 单遍解析能力。
pub fn LeshiJsonAdapter::streaming(self : LeshiJsonAdapter) -> @import_contract.StreamingAdapter {
  {
    carrier: fn() {
      @import_contract.CarrierSpec::JsonItems({
        array_keys: ["list"],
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
