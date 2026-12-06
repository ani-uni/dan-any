// 人人视频（renren / rrmj.plus）弹幕 JSON 适配器。
//
// 字段语义与去向见 adapters/renren/common/src/sem/sem.mbt 头注释的字段去向总表。
// envelope 判别见 envelopes.mbt，扩展载荷划分见 extensions.mbt。
//
// == 输入：两种官方形态 ==
// 1) 静态 CDN 裸数组：[{d,p,a,e}, ...]
// 2) 动态列表：{requestId,code,msg,recordsTotal,data:{danmuList:[...],guide}}
//    以及宿主剥出的必要等价包装。
//
// == 保真 ==
// - 原始字节整块内嵌 BlobAttachment（EXACT_BYTE），记录级 Ordinal 定位。
// - `p` 原串无条件进 renren.raw，原生导出逐字回放。
// - 标准位置恒 SCROLL_RTL：当前官方 Web 只实现滚动，p[1]/p[5] 被解析但不消费。
// - 不发 size_px/opacity/Tag/WeightSignal；p[2]/p[5]/p[8]/p[9]/p[10] 原值保留。
// - p[4]（前端变量名 createTime，13 位毫秒）→ send_time；非法/0 不伪造。
// - 空文本弹幕跳过（validate_record 拒绝空内容）→ FieldLoss + PARTIAL。
//
// == 反向转换器 ==
// - item.dan_any="lossy" → LossyReimportRejected
// - item.dan_any=HEX（content_digest 复核通过）→ 无损还原
// - 无 dan_any 字段：原生路径

///|
pub const RENREN_JSON_ID : String = "dan_any.adapter.renren-json"

///|
const RENREN_ADAPTER_VERSION : String = "0.1.0"

///|
/// 人人视频弹幕 JSON 适配器
#derive(Eq)
pub struct RenrenJsonAdapter {
  /// 媒体标识（episodeId / sid）。由调用方注入以便跨集区分。
  media_id : String
}

///|
pub fn RenrenJsonAdapter::new() -> Self {
  { media_id: "", }
}

///|
pub fn RenrenJsonAdapter::with_media_id(media_id : String) -> Self {
  { media_id, }
}

///|
/// 源弹幕 id：p[7]（字符串形态，绝不经过 Double）
pub fn src_danmaku_id(p : String) -> String {
  @sem.fields_of(p).danmu_id
}

///|
pub impl @adapter_api.DanmakuAdapter for RenrenJsonAdapter with fn info(
  self,
) -> @adapter_api.AdapterInfo {
  ignore(self)
  { id: RENREN_JSON_ID, version: RENREN_ADAPTER_VERSION, platform: "renren", carrier: "json", format_version: None, source: None, }
}

///|
pub impl @adapter_api.DanmakuAdapter for RenrenJsonAdapter with fn detect(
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
pub impl @adapter_api.DanmakuAdapter for RenrenJsonAdapter with fn import_bytes(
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
    None => raise @adapter_api.AdapterError::MalformedInput("无法从 envelope 提取条目数组")
  }
  let doc = doc_of(env)
  let doc_ext = doc_extension(doc)
  let records : Array[@v3.DanmakuRecord] = []
  let origins : Array[@v3.OriginRecord] = []
  let links : Array[@v3.OriginLink] = []
  let losses : Array[@v3.FieldLoss] = []
  let notes : Array[String] = []
  let skipped : Array[(Int, @jsonlib.Json)] = []
  notes.push(
    "p 是 11 段 CSV：0 秒、1 type、2 fontSize、3 十进制颜色、4 createTime(ms)、5 fixedType、6 authorId、7 danmuId、8 level、9 style、10 likeCount（当前官方 Web 解析器命名）",
  )
  notes.push(
    "标准位置恒 SCROLL_RTL：当前官方 Web 只实现滚动轨道，p[1]/p[5] 被解析但不参与渲染；不把未证实值猜成顶部/底部",
  )
  notes.push("p[0] 秒按十进制精确换算为 position_ms；不经 Double")
  notes.push(
    "p[4] 是前端变量 createTime 的 13 位毫秒时间戳 → send_time；0/越界不伪造",
  )
  notes.push(
    "不发 size_px：p[2] 被解析但未应用，字号来自用户全局设置；不发 opacity（格式无此字段且透明度是本地设置）",
  )
  notes.push(
    "不发 WeightSignal：p[10] 是点赞计数，官方无换算公式；p[8]/p[10] 原值进 renren.signals",
  )
  notes.push(
    "不建 Tag：p[9] 未参与渲染，当前无高级/交互/保护弹幕证据；VIP 金色是颜色值派生效果",
  )
  notes.push("a 是头像 URL（样本多空），v3 Author 无头像位 → renren.author.avatar")
  notes.push("e 语义未知（样本全空），不猜，原值进 renren.raw")
  notes.push(
    "p 原串无条件进 renren.raw；p1/p2/p5/p8/p9/p10 的命名镜像分别进 layout/style/signals",
  )
  notes.push("空文本弹幕跳过但原始字节完整保留")
  notes.push(
    "被跳过的空文本/非对象条目按原始序位存 renren.skipped，导出时合并回原位置",
  )
  let mut index = 0
  for item in items {
    let tag = "[\{index}]"
    let original = item
    let map = match item {
      @jsonlib.Json::Object(m) => m
      _ => {
        losses.push({ field_path: "\{tag}", reason: "非对象元素，已跳过" })
        skipped.push((index, original))
        index += 1
        continue
      }
    }
    // ---- 反向转换器载体 ----
    let dan_any_str = match map.get(@sem.RENREN_DAN_ANY_FIELD) {
      Some(@jsonlib.Json::String(s)) => s
      Some(_) =>
        raise @adapter_api.AdapterError::MalformedInput(
          "renren \{tag} dan_any 字段非字符串（dan-any 内嵌载体已损坏）",
        )
      None => ""
    }
    match @sem.decode_dan_any(dan_any_str) {
      @sem.DanAnyDecodeResult::Lossy => {
        let lossy_id = src_danmaku_id(jstr_opt(map, "p").unwrap_or(""))
        raise @adapter_api.AdapterError::LossyReimportRejected(
          "renren \{tag} 有损转换产物不允许反向还原（danmuId=\{lossy_id}）",
        )
      }
      @sem.DanAnyDecodeResult::Invalid(reason) =>
        raise @adapter_api.AdapterError::MalformedInput("renren \{tag} \{reason}")
      @sem.DanAnyDecodeResult::Restored(restored) => {
        let p = jstr_opt(map, "p").unwrap_or("")
        let danmaku_id = src_danmaku_id(p)
        let origin_id = @identity.origin_id_v1(
          @sem.RENREN_PLATFORM,
          media_id=self.media_id,
          danmaku_id=if danmaku_id == "" { restored.id } else { danmaku_id },
          author_id="",
        )
        let restored_tip = renren_ext(
          @sem.RENREN_EXT_RESTORED,
          @json_ext.jobj([("carrier", @jsonlib.Json::string(@sem.RENREN_DAN_ANY_FIELD))]).stringify(),
        )
        let exts = build_extensions(map, [restored_tip])
        if danmaku_id != "" {
          exts.push(@json_ext.make_platform_id_ext(@sem.RENREN_PLATFORM, danmaku_id))
        }
        origins.push({
          id: origin_id,
          platform: @sem.RENREN_PLATFORM,
          format: "renren.json",
          source_media: Some({ platform: @sem.RENREN_PLATFORM, media_id: self.media_id }),
          source_danmaku: Some({ domain: @sem.RENREN_PLATFORM, id: danmaku_id }),
          source_author: None,
          adapter_id: RENREN_JSON_ID,
          adapter_version: RENREN_ADAPTER_VERSION,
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
    let content = match jstr_opt(map, "d") {
      Some(s) => s
      None => {
        losses.push({
          field_path: "\{tag}.d",
          reason: "d 缺失或非字符串，已跳过该条",
        })
        skipped.push((index, original))
        index += 1
        continue
      }
    }
    if content.trim().to_owned() == "" {
      losses.push({
        field_path: "\{tag}.d",
        reason: "空文本弹幕已跳过（标准模型拒绝空内容），原始字节保留",
      })
      skipped.push((index, original))
      index += 1
      continue
    }
    // ---- p 字段 ----
    let p = match jstr_opt(map, "p") {
      Some(s) => s
      None => {
        losses.push({
          field_path: "\{tag}.p",
          reason: "p 缺失或非字符串，时间/颜色/作者/ID 无法解析（原值仍在 raw）",
        })
        ""
      }
    }
    let f = @sem.fields_of(p)
    // ---- 时间（p[0] 秒）----
    let position_ms : UInt32? = if p == "" {
      None
    } else {
      match @sem.seconds_to_position_ms(f.seconds) {
        Some(ms) => Some(ms)
        None => {
          losses.push({
            field_path: "\{tag}.p[0]",
            reason: "p[0]=\"{f.seconds}\" 非法（负数/非数字/超 uint32 毫秒上限），时间置空",
          })
          None
        }
      }
    }
    // ---- 颜色（p[3] 十进制 RGB）----
    let color_argb : UInt32? = if p == "" {
      None
    } else {
      match @sem.parse_rgb_decimal(f.color) {
        Some(rgb) => Some(@sem.rgb_value_to_argb(rgb))
        None => {
          losses.push({
            field_path: "\{tag}.p[3]",
            reason: "p[3]=\"{f.color}\" 不是 0..16777215 的十进制 RGB，颜色置空（原值仍在 raw）",
          })
          None
        }
      }
    }
    // ---- 发送时间（p[4] 毫秒时间戳）----
    let send_time : @protobuf.Timestamp? = if f.create_time == "" || f.create_time == "0" {
      None
    } else {
      match @sem.create_time_to_timestamp(f.create_time) {
        Some(ts) => Some(ts)
        None => {
          losses.push({
            field_path: "\{tag}.p[4]",
            reason: "p[4]=\"{f.create_time}\" 不是合理毫秒墙钟时间，send_time 置空",
          })
          None
        }
      }
    }
    // ---- 作者（p[6]）与记录 ID（p[7]）----
    let author_id = f.author_id
    let author : @v3.Author? = if author_id == "" {
      None
    } else {
      Some({ id: Some({ domain: @sem.RENREN_PLATFORM, id: author_id }) })
    }
    let src_id = f.danmu_id
    let record_id = if src_id != "" {
      src_id
    } else {
      losses.push({
        field_path: "\{tag}.p[7]",
        reason: "p[7] 弹幕 ID 缺失，记录 id 由 RecordIdProvider 生成（origin 身份不稳定）",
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
        placement: @sem.placement_of(),
        font: Some({
          size_px: None,
          color_argb,
          opacity: None,
          gradient: None, bold: None,
        }),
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
      @sem.RENREN_PLATFORM,
      media_id=self.media_id,
      danmaku_id=if src_id == "" { record_id } else { src_id },
      author_id="",
    )
    let semantic_fidelity = if losses
      .iter()
      .any(l => l.field_path.has_prefix(tag + ".")) {
      @v3.Fidelity::FIDELITY_PARTIAL
    } else {
      @v3.Fidelity::FIDELITY_EXACT_SEMANTIC
    }
    let exts = build_extensions(map, [])
    if src_id != "" {
      exts.push(@json_ext.make_platform_id_ext(@sem.RENREN_PLATFORM, src_id))
    }
    origins.push({
      id: origin_id,
      platform: @sem.RENREN_PLATFORM,
      format: "renren.json",
      source_media: Some({ platform: @sem.RENREN_PLATFORM, media_id: self.media_id }),
      source_danmaku: Some({ domain: @sem.RENREN_PLATFORM, id: src_id }),
      source_author: if author_id == "" {
        None
      } else {
        Some({ domain: @sem.RENREN_PLATFORM, id: author_id })
      },
      adapter_id: RENREN_JSON_ID,
      adapter_version: RENREN_ADAPTER_VERSION,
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


///| 统一流式接口：所有 adapter 都以 parse_stream(self) 创建有状态会话。
pub impl @adapter_api.StreamParsable for RenrenJsonAdapter with fn new_stream(self) -> @adapter_api.ChunkAccumulatingStream {
  @adapter_api.ChunkAccumulatingStream::new(self)
}


///| 逐 item 单遍解析能力。
pub fn RenrenJsonAdapter::streaming(self : RenrenJsonAdapter) -> @import_contract.StreamingAdapter {
  {
    carrier: fn() {
      @import_contract.CarrierSpec::JsonItems({
        array_keys: ["danmuList", "data"],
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
