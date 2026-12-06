// 韩剧TV / 韩小圈（hanjutv）弹幕 JSON 适配器。
//
// 字段语义与去向见 adapters/hanjutv/common/src/sem/sem.mbt 头注释的字段去向总表。
// envelope 判别见 envelopes.mbt，扩展载荷划分见 extensions.mbt。
//
// == 输入：三种 envelope（同构 item）==
// 1) 原始响应 {rescode:0, ts, lastId, nextAxis, more, danmus:[...]}
//    hxqapi.hiyun.tv/api/danmu/playItem/list?pid=&prevId=&fromAxis=&toAxis=&offset=0
// 2) 包一层 {data:{danmus:[...]}}（TV 端解密后形态 / 宿主包装）
// 3) 兜底：根级裸数组（供宿主裁剪后的条目数组）
//
// == 保真 ==
// - 原始字节整块内嵌 BlobAttachment（EXACT_BYTE），记录级 Ordinal 定位。
// - 全部原始标量进扩展 → 无 FieldLoss 时 EXACT_SEMANTIC。
// - 不发 size_px：`fs` 恒为 5，不是像素字号（官方由客户端 seek bar 决定）。
// - 不发 opacity：透明度同样是客户端设置。
// - 不建 Tag：无字幕/高级/交互/直播/保护概念。
// - 不置 send_time：格式里没有任何时间戳字段（`ts` 是服务端响应时刻）。
// - author 留空：格式里既无 uid 也无昵称。
// - 空文本弹幕跳过（validate_record 拒绝空内容）→ FieldLoss + PARTIAL。
// - sc≠ec（渐变）→ FontStyle.gradient 标准两色渐变（2026-12-01 D9），
//   color_argb 取 sc；sc/ec 双原值仍进 hanjutv.style 供逐字节还原。
//
// == 反向转换器（§22/§23/§24）==
// - item.dan_any="lossy" → AdapterError::LossyReimportRejected
// - item.dan_any=HEX（内嵌 DanmakuRecord，content_digest 复核通过）→ 无损还原
// - 无 dan_any 字段：原生路径

///|
pub const HANJUTV_JSON_ID : String = "dan_any.adapter.hanjutv-json"

///|
const HANJUTV_ADAPTER_VERSION : String = "0.1.0"

///|
/// 韩剧TV弹幕 JSON 适配器
#derive(Eq)
pub struct HanjutvJsonAdapter {
  /// 媒体标识（pid）。item 里没有 pid（弹幕接口按 pid 请求，响应不回传），
  /// 故由调用方注入；空串表示未知。
  media_id : String
}

///|
pub fn HanjutvJsonAdapter::new() -> Self {
  { media_id: "", }
}

///|
pub fn HanjutvJsonAdapter::with_media_id(media_id : String) -> Self {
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
/// 数值（Number）→ Double；字符串数字不接（官方发数字）

///|
/// 数值（Number）→ Int64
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
/// 数值（Number）→ Int
fn jint_opt(m : Map[String, @jsonlib.Json], key : String) -> Int? {
  match jint64_opt(m, key) {
    Some(v) => Some(v.to_int())
    None => None
  }
}

///|
/// 源弹幕 id：did（官方 100% 存在，实测全局唯一，直接作记录 id）
fn src_danmaku_id(map : Map[String, @jsonlib.Json]) -> String {
  match jint64_opt(map, "did") {
    Some(v) => v.to_string()
    None =>
      match jstr_opt(map, "did") {
        Some(s) => s
        None => ""
      }
  }
}

///|
pub impl @adapter_api.DanmakuAdapter for HanjutvJsonAdapter with fn info(
  self,
) -> @adapter_api.AdapterInfo {
  ignore(self)
  {
    id: HANJUTV_JSON_ID,
    version: HANJUTV_ADAPTER_VERSION,
    platform: "hanjutv", carrier: "json", format_version: None, source: None,
  }
}

///|
/// 检测：三种 envelope 任一命中（判别见 envelopes.mbt；已核对不与其它平台冲突）
pub impl @adapter_api.DanmakuAdapter for HanjutvJsonAdapter with fn detect(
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
pub impl @adapter_api.DanmakuAdapter for HanjutvJsonAdapter with fn import_bytes(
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
  let records : Array[@v3.DanmakuRecord] = []
  let origins : Array[@v3.OriginRecord] = []
  let links : Array[@v3.OriginLink] = []
  let losses : Array[@v3.FieldLoss] = []
  let notes : Array[String] = []
  notes.push(
    "tp 1→SCROLL_RTL、2→TOP（证据：DanmakuFlameMaster 只有 R2L/FT/FB/L2R；APK 发送面板只有滚动/顶部图标；dango 与 danmu_api 独立实现同结论；tp=2 仅 4.6%）",
  )
  notes.push("不发 BOTTOM：实测 65 371 条中 tp 从未取 1/2 之外的值，底部弹幕无证据")
  notes.push("t 已是毫秒，直取为 position_ms（不像 second 需要 ×1000）")
  notes.push(
    "不发 size_px：fs 恒为 5，不是像素字号（DanmakuFlameMaster 的 textSize 由客户端 danmaku_settings_size_seek_bar 决定）",
  )
  notes.push("不发 opacity：透明度是客户端 danmaku_settings_alpha_seek_bar 本地设置")
  notes.push("不建 Tag：官方无字幕/高级/交互/直播/保护概念（DFM 只有三类位置）")
  notes.push("不置 send_time：格式没有任何时间戳字段（ts 是服务端响应时刻）")
  notes.push("author 留空：格式既无 uid 也无昵称，不伪造人造身份")
  notes.push(
    "sc/ec 是起止双色：sc≠ec 为官方渐变色弹幕（0.35%），v3 FontStyle 无渐变位 → color_argb 取 sc 并记 FieldLoss；双原值进 hanjutv.style",
  )
  notes.push(
    "不发 WeightSignal：lc 是用户点赞计数（与 bili like_count 同性质，官方无换算公式）；lc/qua/bc 原值进 hanjutv.signals",
  )
  let doc_ext : @v3.ExtensionPayload = hanjutv_ext(
    @sem.HANJUTV_EXT_DOC,
    obj_of(doc_to_pairs(doc_of(env))).stringify(),
  )
  let mut index = 0
  // doc 是**文件级**元数据：只挂在第一条成功落库的记录上。
  // 不能按 index==0 判断 —— 首元素可能因非对象/空文本被跳过（continue 前已 index+=1），
  // 那样 doc 就永远挂不上，rescode/ts/lastId/nextAxis/more 静默丢失。
  let mut doc_written = false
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
    let dan_any_str = match map.get(@sem.HANJUTV_DAN_ANY_FIELD) {
      Some(@jsonlib.Json::String(s)) => s
      Some(_) =>
        raise @adapter_api.AdapterError::MalformedInput(
          "hanjutv \{tag} dan_any 字段非字符串（dan-any 内嵌载体已损坏）",
        )
      None => ""
    }
    match @sem.decode_dan_any(dan_any_str) {
      @sem.DanAnyDecodeResult::Lossy =>
        raise @adapter_api.AdapterError::LossyReimportRejected(
          "hanjutv \{tag} 有损转换产物不允许反向还原（did=\{src_danmaku_id(map)}）",
        )
      @sem.DanAnyDecodeResult::Invalid(reason) =>
        raise @adapter_api.AdapterError::MalformedInput("hanjutv \{tag} \{reason}")
      @sem.DanAnyDecodeResult::Restored(restored) => {
        // 无损还原：内嵌记录为权威（id/语义/digest 全取内嵌值）
        records.push(restored)
        let media = self.media_id
        let danmaku_id = src_danmaku_id(map)
        // 空 did 不能塞进 origin_id_v1：否则同文件里多条无 did 记录会坍缩成同一个
        // origin id（导出时 origin_by_id 相互覆盖 → 二次导字节分叉）。改用还原记录的 id。
        let origin_id = @identity.origin_id_v1(
          @sem.HANJUTV_PLATFORM,
          media_id=media,
          danmaku_id=if danmaku_id == "" { restored.id } else { danmaku_id },
          author_id="",
        )
        let restored_tip = hanjutv_ext(
          @sem.HANJUTV_EXT_RESTORED,
          @json_ext.jobj([
            ("carrier", @jsonlib.Json::string(@sem.HANJUTV_DAN_ANY_FIELD)),
          ]).stringify(),
        )
        let extensions = build_extensions(
          map,
          if doc_written { [restored_tip] } else { [doc_ext, restored_tip] },
        )
        if danmaku_id != "" {
          extensions.push(@json_ext.make_platform_id_ext(@sem.HANJUTV_PLATFORM, danmaku_id))
        }
        origins.push({
          id: origin_id,
          platform: @sem.HANJUTV_PLATFORM,
          format: "hanjutv.json",
          source_media: Some({ platform: @sem.HANJUTV_PLATFORM, media_id: media }),
          source_danmaku: Some({ domain: @sem.HANJUTV_PLATFORM, id: danmaku_id }),
          source_author: None,
          adapter_id: HANJUTV_JSON_ID,
          adapter_version: HANJUTV_ADAPTER_VERSION,
          fidelity: Some({
            byte_fidelity: @v3.Fidelity::FIDELITY_EXACT_BYTE,
            semantic_fidelity: @v3.Fidelity::FIDELITY_EXACT_SEMANTIC,
            note: Some("标准语义由 dan-any 内嵌无损还原（content_digest 复核通过）"),
          }),
          imported_at_ms: None,
          // restored_tip 每条都要（它是 per-record 载体标记）；doc 只挂首条
          extensions,
        })
        doc_written = true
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
    // ---- 内容（空/纯空白跳过）----
    let content = match jstr_opt(map, "con") {
      Some(s) => s
      None => {
        losses.push({ field_path: "\{tag}.con", reason: "con 缺失或非字符串，已跳过该条" })
        index += 1
        continue
      }
    }
    if content.trim().to_owned() == "" {
      losses.push({
        field_path: "\{tag}.con",
        reason: "空文本弹幕已跳过（标准模型拒绝空内容），原始字节保留",
      })
      index += 1
      continue
    }
    // ---- 时间（t 已是毫秒）----
    let position_ms : UInt32? = match jint64_opt(map, "t") {
      Some(t) =>
        match @sem.t_to_position_ms(t) {
          Some(ms) => Some(ms)
          None => {
            losses.push({
              field_path: "\{tag}.t",
              reason: "t=\{t} 非法（负数或超 uint32 毫秒上限），时间置空",
            })
            None
          }
        }
      None => {
        losses.push({ field_path: "\{tag}.t", reason: "t 缺失或非数值，时间置空（不伪造）" })
        None
      }
    }
    // ---- 位置（tp）----
    let tp_raw : Int? = jint_opt(map, "tp")
    let placement = match tp_raw {
      Some(tp) =>
        if @sem.is_observed_tp(tp) {
          @sem.tp_to_placement(tp)
        } else {
          losses.push({
            field_path: "\{tag}.tp",
            reason: "tp=\{tp} 不在实测的 1/2 两值内，按滚动处理",
          })
          @sem.tp_to_placement(tp)
        }
      None => {
        losses.push({ field_path: "\{tag}.tp", reason: "tp 缺失或非数值，按滚动处理" })
        @v3.Placement::PLACEMENT_SCROLL_RTL
      }
    }
    // ---- 颜色（sc 起始色 / ec 结束色）----
    let sc_raw : Int64? = jint64_opt(map, "sc")
    let ec_raw : Int64? = jint64_opt(map, "ec")
    let color_argb : UInt32? = match sc_raw {
      Some(sc) =>
        if @sem.is_valid_rgb(sc) {
          Some(@sem.rgb_to_argb(@sem.rgb_to_uint(sc)))
        } else {
          losses.push({
            field_path: "\{tag}.sc",
            reason: "sc=\{sc} 不是合法 24 位 RGB，颜色不置，原始值保留于 hanjutv.raw",
          })
          None
        }
      None => {
        match map.get("sc") {
          Some(_) =>
            losses.push({
              field_path: "\{tag}.sc",
              reason: "sc 非数值（形态不符），颜色不置，原始值保留于 hanjutv.raw",
            })
          None => ()
        }
        None
      }
    }
    // 渐变色弹幕：sc≠ec → 标准 TextGradient（2026-12-01 D9）。
    // 渐变现已是标准语义，不再记 FieldLoss；sc/ec 原值仍进 hanjutv.style 供逐字节回放。
    let gradient : @v3.TextGradient? = match (sc_raw, ec_raw) {
      (Some(sc), Some(ec)) =>
        if @sem.is_gradient(sc, ec) && @sem.is_valid_rgb(sc) && @sem.is_valid_rgb(ec) {
          Some(@color.gradient_two(
            @sem.rgb_to_argb(@sem.rgb_to_uint(sc)),
            @sem.rgb_to_argb(@sem.rgb_to_uint(ec)),
          ))
        } else {
          None
        }
      _ => None
    }
    // ---- lc：点赞计数，**不发 WeightSignal**（对齐 bili 的 like_count 处理）----
    // 非法值（负数/超 uint32）记损失；合法值已由 build_extensions 放进 hanjutv.signals。
    match jint64_opt(map, "lc") {
      Some(lc) =>
        if !@sem.is_valid_counter(lc) {
          losses.push({
            field_path: "\{tag}.lc",
            reason: "lc=\{lc} 超出合法计数范围，原始值保留于 hanjutv.raw",
          })
        }
      None => ()
    }
    // ---- 语义体 ----
    let data_sem : @v3.Danmaku = {
      time: match position_ms {
        Some(ms) => Some({ position_ms: ms, duration_ms: None })
        None => None
      },
      // 格式里既无 uid 也无昵称 → 不建 author（不伪造人造身份）
      author: None,
      // 无字幕/高级/交互/直播/保护概念
      classification: Some({ tags: [] }),
      appearance: Some({
        placement,
        font: Some({
          // fs 恒为 5，不是像素字号；由客户端档位决定
          size_px: None,
          color_argb,
          // 透明度是客户端设置
          opacity: None,
          gradient, bold: None,
        }),
      }),
      content: Some({
        // 纯文本（实测无 HTML 标签，官方客户端按纯文本渲染）
        body: @v3.DanmakuContent_Body::Text(content),
      }),
      // 格式无任何时间戳字段
      send_time: None,
    }
    // did 是官方稳定 ID（实测全局唯一）→ 直接作记录 id 并参与 origin_id_v1 材料
    let did = src_danmaku_id(map)
    let record_id = if did != "" {
      did
    } else {
      losses.push({
        field_path: "\{tag}.did",
        reason: "did 缺失，记录 id 由 RecordIdProvider 生成（origin 身份不稳定）",
      })
      idp.new_record_id()
    }
    records.push({
      id: record_id,
      data: Some(data_sem),
      content_digest: Some(@digest.semantic_digest(data_sem)),
    })
    let origin_id = @identity.origin_id_v1(
      @sem.HANJUTV_PLATFORM,
      media_id=self.media_id,
      // 缺 did 时用 Provider 生成的记录 id 兜底，避免 origin id 坍缩
      danmaku_id=if did == "" { record_id } else { did },
      author_id="",
    )
    let semantic_fidelity = if losses
      .iter()
      .any(l => l.field_path.has_prefix(tag + ".")) {
      @v3.Fidelity::FIDELITY_PARTIAL
    } else {
      @v3.Fidelity::FIDELITY_EXACT_SEMANTIC
    }
    let extensions = build_extensions(map, if doc_written { [] } else { [doc_ext] })
    if did != "" {
      extensions.push(@json_ext.make_platform_id_ext(@sem.HANJUTV_PLATFORM, did))
    }
    origins.push({
      id: origin_id,
      platform: @sem.HANJUTV_PLATFORM,
      format: "hanjutv.json",
      source_media: Some({ platform: @sem.HANJUTV_PLATFORM, media_id: self.media_id }),
      source_danmaku: Some({ domain: @sem.HANJUTV_PLATFORM, id: did }),
      source_author: None,
      adapter_id: HANJUTV_JSON_ID,
      adapter_version: HANJUTV_ADAPTER_VERSION,
      fidelity: Some({
        byte_fidelity: @v3.Fidelity::FIDELITY_EXACT_BYTE,
        semantic_fidelity,
        note: None,
      }),
      imported_at_ms: None,
      // doc 只挂在第一条成功落库的记录上，避免 N 份重复游标
      extensions,
    })
    doc_written = true
    links.push({
      record_id,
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
pub impl @adapter_api.StreamParsable for HanjutvJsonAdapter with fn new_stream(self) -> @adapter_api.ChunkAccumulatingStream {
  @adapter_api.ChunkAccumulatingStream::new(self)
}


///| 逐 item 单遍解析能力。
pub fn HanjutvJsonAdapter::streaming(self : HanjutvJsonAdapter) -> @import_contract.StreamingAdapter {
  {
    carrier: fn() {
      @import_contract.CarrierSpec::JsonItems({
        array_keys: ["danmus"],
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
