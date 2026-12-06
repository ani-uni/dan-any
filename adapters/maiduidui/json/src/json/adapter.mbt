// 埋堆堆（maiduidui / mddcloud / TVB 港剧）弹幕 JSON 适配器。
//
// 字段语义与去向见 adapters/maiduidui/common/src/sem/sem.mbt 头注释的字段去向总表。
// envelope 判别见 envelopes.mbt，扩展载荷划分见 extensions.mbt。
//
// == 输入：三种 envelope（同构 item）==
// 1) 原始响应 {msgType:0, msg:"操作成功", data:[{times, barrageList:[...]}, ...]}
//    POST https://mob.mddcloud.com.cn/api/barrage/vodBarrage396.action
// 2) 包一层 {barrageList:[...]}
// 3) 兜底：根级裸数组（供宿主摊平后的条目数组）
//
// == 保真 ==
// - 原始字节整块内嵌 BlobAttachment（EXACT_BYTE），记录级 Ordinal 定位。
// - 全部原始标量进扩展 → 无 FieldLoss 时 EXACT_SEMANTIC。
// - 不发 size_px：渲染字号是固定 dp(18)，用户档位是客户端 seek bar 本地设置。
// - 不发 opacity：DM_ALPHA 同样是客户端设置。
// - 不建 Tag：无字幕/高级/交互/直播/保护概念。
// - 不置 send_time：格式里没有任何时间戳字段（DanmuModel.createTime 声明了但 JSON 不发）。
// - 位置恒为滚动：官方唯一入屏函数只调 createDanmaku(1, ...)，DanmuModel 无位置字段。
// - colorList 双色（barrageUuid=8/9）→ color_argb 取首色 + FieldLoss，
//   全数组进 maiduidui.style（导出可逐字节还原）。
// - 空文本弹幕跳过（validate_record 拒绝空内容）→ FieldLoss + PARTIAL。
// - 重复桶去重：60 秒步进会重叠 4 个桶，按 uuid 去重。
//
// == 反向转换器（§22/§23/§24）==
// - item.dan_any="lossy" → AdapterError::LossyReimportRejected
// - item.dan_any=HEX（内嵌 DanmakuRecord，content_digest 复核通过）→ 无损还原
// - 无 dan_any 字段：原生路径

///|
pub const MAIDUIDUI_JSON_ID : String = "dan_any.adapter.maiduidui-json"

///|
const MAIDUIDUI_ADAPTER_VERSION : String = "0.1.0"

///|
/// 埋堆堆弹幕 JSON 适配器
#derive(Eq)
pub struct MaiduiduiJsonAdapter {
  /// 媒体标识（sactionUuid，即分集 UUID）。item 里虽然有 sactionUuid，
  /// 但它恒等于请求参数、不是弹幕自身属性；由调用方注入以便跨集区分。
  /// 空串表示未知。
  media_id : String
}

///|
pub fn MaiduiduiJsonAdapter::new() -> Self {
  { media_id: "", }
}

///|
pub fn MaiduiduiJsonAdapter::with_media_id(media_id : String) -> Self {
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
/// 源弹幕 id：uuid（官方 100% 存在，实测全局唯一，直接作记录 id）
fn src_danmaku_id(map : Map[String, @jsonlib.Json]) -> String {
  match jint64_opt(map, "uuid") {
    Some(v) => v.to_string()
    None =>
      match jstr_opt(map, "uuid") {
        Some(s) => s
        None => ""
      }
  }
}

///|
/// colorList → 首色 RGB（官方渲染实际取用的值）
///
/// 必须用 colorList[0] 而非 `color` 字段：`color` 是 `@Deprecated` 冗余字段，
/// barrageUuid=8/9（渐变）时恒为 "#FFFFFF" 占位、与真实首色不同
/// （2 949 条受影响）。
fn first_color_rgb(map : Map[String, @jsonlib.Json]) -> Int64? {
  match map.get("colorList") {
    Some(@jsonlib.Json::Array(a)) =>
      if a.length() == 0 {
        None
      } else {
        match a[0] {
          @jsonlib.Json::String(s) => @sem.parse_hex_rgb(s)
          _ => None
        }
      }
    _ => None
  }
}

///|
/// colorList 长度（判渐变用；非数组 → 0）

///|
pub impl @adapter_api.DanmakuAdapter for MaiduiduiJsonAdapter with fn info(
  self,
) -> @adapter_api.AdapterInfo {
  ignore(self)
  {
    id: MAIDUIDUI_JSON_ID,
    version: MAIDUIDUI_ADAPTER_VERSION,
    platform: "maiduidui", carrier: "json", format_version: None, source: None,
  }
}

///|
/// 检测：三种 envelope 任一命中（判别见 envelopes.mbt；已核对不与其它平台冲突）
pub impl @adapter_api.DanmakuAdapter for MaiduiduiJsonAdapter with fn detect(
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
pub impl @adapter_api.DanmakuAdapter for MaiduiduiJsonAdapter with fn import_bytes(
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
    "位置恒为 SCROLL_RTL：官方唯一入屏函数 DanmuMainView.o 只调 createDanmaku(1,...)，DanmuModel 无位置字段，发送面板无位置选择器（DanmakuFactory 的 FB/FT/L2R 分支是全 App 无调用的上游死代码）",
  )
  notes.push(
    "不发 BOTTOM/TOP：不是信息丢失而是官方本来只有一种形态，故不记 FieldLoss",
  )
  notes.push("times 是秒，position_ms = times × 1000（官方无亚秒精度，桶号即秒）")
  notes.push(
    "不发 size_px：渲染字号是固定 dp(18)，用户字号档位是客户端 DANMU_TEXT_SIZE seek bar 本地设置",
  )
  notes.push("不发 opacity：DM_ALPHA 是客户端 seek bar 本地设置")
  notes.push("不建 Tag：官方无字幕/高级/交互/直播/保护概念")
  notes.push(
    "不置 send_time：格式里没有任何时间戳字段（DanmuModel.createTime 声明了但 JSON 从不发送）",
  )
  notes.push(
    "color_argb 取 colorList[0]：`color` 是 @Deprecated 冗余字段，barrageUuid=8/9（渐变）时恒为 #FFFFFF 占位、与真实首色不同",
  )
  notes.push(
    "colorList 双色是官方配色方案（barrageUuid=8/9，17.6%）：官方 App 上屏也只取首色（DanmuMainView.o 只 set textColor=getStartColorInt()），v3 FontStyle 无渐变位 → 取首色并记 FieldLoss，全数组进 maiduidui.style",
  )
  notes.push(
    "barrageUuid 是配色方案 ID（1..9）而非弹幕类型：DanmuOperateView.x 用它查 DanmuColorModel",
  )
  notes.push(
    "isBarrageEmoji=1 时 content 里的 $$TOKEN$$ 由官方客户端按本地资源表渲染成图/动图；标准侧保留原样占位（不翻译不删），emojiUuidList 与 token 非双射故只作原值",
  )
  notes.push(
    "不发 WeightSignal：likeNum/unLikeNum 是用户点赞/踩计数（与 bili like_count、hanjutv lc、aiyifan good 同性质），官方无换算公式；原值进 maiduidui.signals",
  )
  notes.push(
    "roleUuid/roleName/roleImage 本剧 16811 条恒空：官方渲染为「roleName：content」+ 头像，本剧未启用，故 author 只留 memberUuid",
  )
  notes.push("按 uuid 去重：60 秒步进请求会重叠 4 个桶（窗口 = [times-4, times+55]）")
  // 桶级元数据（官方分片游标）：只保留在 notes 里，不建扩展载荷 ——
  // 它是请求/响应结构而非弹幕属性，导入单条弹幕时无意义。
  let buckets = buckets_of(env)
  if buckets.length() > 0 {
    let mut total = 0
    let mut min_t = 0
    let mut max_t = 0
    let mut first = true
    for (t, c) in buckets {
      total = total + c
      if first {
        min_t = t
        max_t = t
        first = false
      } else {
        if t < min_t {
          min_t = t
        }
        if t > max_t {
          max_t = t
        }
      }
    }
    notes.push(
      "响应桶区间 [\{min_t}, \{max_t}]，共 \{buckets.length()} 桶 / \{total} 条（窗口 = [请求 times-4, 请求 times+55]）",
    )
  }
  let mut index = 0
  let mut doc_written = false
  // 去重集合：同一个 uuid 可能因桶重叠出现两次
  let seen : Map[String, Unit] = Map([])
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
    let dan_any_str = match map.get(@sem.MAIDUIDUI_DAN_ANY_FIELD) {
      Some(@jsonlib.Json::String(s)) => s
      Some(_) =>
        raise @adapter_api.AdapterError::MalformedInput(
          "maiduidui \{tag} dan_any 字段非字符串（dan-any 内嵌载体已损坏）",
        )
      None => ""
    }
    match @sem.decode_dan_any(dan_any_str) {
      @sem.DanAnyDecodeResult::Lossy =>
        raise @adapter_api.AdapterError::LossyReimportRejected(
          "maiduidui \{tag} 有损转换产物不允许反向还原（uuid=\{src_danmaku_id(map)}）",
        )
      @sem.DanAnyDecodeResult::Invalid(reason) =>
        raise @adapter_api.AdapterError::MalformedInput("maiduidui \{tag} \{reason}")
      @sem.DanAnyDecodeResult::Restored(restored) => {
        // 无损还原：内嵌记录为权威（id/语义/digest 全取内嵌值）
        records.push(restored)
        let media = self.media_id
        let danmaku_id = src_danmaku_id(map)
        // 空 uuid 不能塞进 origin_id_v1：否则同文件里多条无 uuid 记录会坍缩成同一个
        // origin id（导出时 origin_by_id 相互覆盖 → 二次导字节分叉）。改用还原记录的 id。
        let origin_id = @identity.origin_id_v1(
          @sem.MAIDUIDUI_PLATFORM,
          media_id=media,
          danmaku_id=if danmaku_id == "" { restored.id } else { danmaku_id },
          author_id="",
        )
        let restored_tip = maiduidui_ext(
          @sem.MAIDUIDUI_EXT_RESTORED,
          @json_ext.jobj([
            ("carrier", @jsonlib.Json::string(@sem.MAIDUIDUI_DAN_ANY_FIELD)),
          ]).stringify(),
        )
        let exts = build_extensions(map, [restored_tip])
        if danmaku_id != "" {
          exts.push(@json_ext.make_platform_id_ext(@sem.MAIDUIDUI_PLATFORM, danmaku_id))
        }
        origins.push({
          id: origin_id,
          platform: @sem.MAIDUIDUI_PLATFORM,
          format: "maiduidui.json",
          source_media: Some({ platform: @sem.MAIDUIDUI_PLATFORM, media_id: media }),
          source_danmaku: Some({ domain: @sem.MAIDUIDUI_PLATFORM, id: danmaku_id }),
          source_author: None,
          adapter_id: MAIDUIDUI_JSON_ID,
          adapter_version: MAIDUIDUI_ADAPTER_VERSION,
          fidelity: Some({
            byte_fidelity: @v3.Fidelity::FIDELITY_EXACT_BYTE,
            semantic_fidelity: @v3.Fidelity::FIDELITY_EXACT_SEMANTIC,
            note: Some("标准语义由 dan-any 内嵌无损还原（content_digest 复核通过）"),
          }),
          imported_at_ms: None,
          extensions: exts,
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
    // ---- 去重（桶重叠）----
    let uid = src_danmaku_id(map)
    if uid != "" {
      if seen.contains(uid) {
        index += 1
        continue
      }
      seen[uid] = ()
    }
    // ---- 内容（空/纯空白跳过）----
    let content = match jstr_opt(map, "content") {
      Some(s) => s
      None => {
        losses.push({ field_path: "\{tag}.content", reason: "content 缺失或非字符串，已跳过该条" })
        index += 1
        continue
      }
    }
    if content.trim().to_owned() == "" {
      losses.push({
        field_path: "\{tag}.content",
        reason: "空文本弹幕已跳过（标准模型拒绝空内容），原始字节保留",
      })
      index += 1
      continue
    }
    // ---- 时间（times 是秒）----
    let position_ms : UInt32? = match jint64_opt(map, "times") {
      Some(t) =>
        match @sem.times_to_position_ms(t) {
          Some(ms) => Some(ms)
          None => {
            losses.push({
              field_path: "\{tag}.times",
              reason: "times=\{t} 非法（负数或换算后超 uint32 毫秒上限），时间置空",
            })
            None
          }
        }
      None => {
        losses.push({ field_path: "\{tag}.times", reason: "times 缺失或非数值，时间置空（不伪造）" })
        None
      }
    }
    // ---- 颜色（colorList[0]）----
    let color_argb : UInt32? = match first_color_rgb(map) {
      Some(rgb) => Some(@sem.rgb_to_argb(@sem.rgb_to_uint(rgb)))
      None => {
        match map.get("colorList") {
          Some(_) =>
            losses.push({
              field_path: "\{tag}.colorList",
              reason: "colorList 首色不是合法 #RRGGBB，颜色不置，原始值保留于 maiduidui.style",
            })
          None => ()
        }
        None
      }
    }
    // 多色渐变 → 标准 TextGradient（2026-12-01 D9）；全数组仍在 maiduidui.style。
    let gradient : @v3.TextGradient? = match map.get("colorList") {
      Some(@jsonlib.Json::Array(a)) => {
        let colors : Array[UInt32] = []
        for item in a {
          match item {
            @jsonlib.Json::String(hex) =>
              match @sem.parse_hex_rgb(hex) {
                Some(rgb) => colors.push(@sem.rgb_to_argb(@sem.rgb_to_uint(rgb)))
                None => ()
              }
            _ => ()
          }
        }
        @color.gradient_even(colors)
      }
      _ => None
    }
    // ---- 计数：likeNum / unLikeNum，**不发 WeightSignal** ----
    for key in ["likeNum", "unLikeNum"] {
      match jint64_opt(map, key) {
        Some(v) =>
          if !@sem.is_valid_counter(v) {
            losses.push({
              field_path: "\{tag}.\{key}",
              reason: "\{key}=\{v} 超出合法计数范围，原始值保留于 maiduidui.raw",
            })
          }
        None => ()
      }
    }
    // ---- 作者：memberUuid ----
    // v3 的 Author 只有 id 一个字段（generated/dan-any-proto/.../danmaku.mbt:153）。
    // roleName 无处安放 → 已进 maiduidui.role 扩展，标准侧不伪造 name。
    let member_uuid = jstr_opt(map, "memberUuid")
    let author : @v3.Author? = match member_uuid {
      Some(id) =>
        if id == "" {
          None
        } else {
          Some({ id: Some({ domain: @sem.MAIDUIDUI_PLATFORM, id }) })
        }
      None => None
    }
    // ---- 语义体 ----
    let data_sem : @v3.Danmaku = {
      time: match position_ms {
        Some(ms) => Some({ position_ms: ms, duration_ms: None })
        None => None
      },
      author,
      // 无字幕/高级/交互/直播/保护概念
      classification: Some({ tags: [] }),
      appearance: Some({
        placement: @sem.placement_of(),
        font: Some({
          // 字号是固定 dp(18) + 客户端档位，不是弹幕字段
          size_px: None,
          color_argb,
          // 透明度是客户端设置
          opacity: None,
          gradient, bold: None,
        }),
      }),
      content: Some({
        // 纯文本；`$$TOKEN$$` 原样保留（只有官方客户端资源表能渲染成图）
        body: @v3.DanmakuContent_Body::Text(content),
      }),
      // 格式无任何时间戳字段
      send_time: None,
    }
    // uuid 是官方稳定 ID（实测全局唯一）→ 直接作记录 id 并参与 origin_id_v1 材料
    let record_id = if uid != "" {
      uid
    } else {
      losses.push({
        field_path: "\{tag}.uuid",
        reason: "uuid 缺失，记录 id 由 RecordIdProvider 生成（origin 身份不稳定）",
      })
      idp.new_record_id()
    }
    records.push({
      id: record_id,
      data: Some(data_sem),
      content_digest: Some(@digest.semantic_digest(data_sem)),
    })
    let origin_id = @identity.origin_id_v1(
      @sem.MAIDUIDUI_PLATFORM,
      media_id=self.media_id,
      // 缺 uuid 时用 Provider 生成的记录 id 兜底，避免 origin id 坍缩
      danmaku_id=if uid == "" { record_id } else { uid },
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
    if uid != "" {
      exts.push(@json_ext.make_platform_id_ext(@sem.MAIDUIDUI_PLATFORM, uid))
    }
    origins.push({
      id: origin_id,
      platform: @sem.MAIDUIDUI_PLATFORM,
      format: "maiduidui.json",
      source_media: Some({ platform: @sem.MAIDUIDUI_PLATFORM, media_id: self.media_id }),
      source_danmaku: Some({ domain: @sem.MAIDUIDUI_PLATFORM, id: uid }),
      source_author: match member_uuid {
        Some(id) =>
          if id == "" {
            None
          } else {
            Some({ domain: @sem.MAIDUIDUI_PLATFORM, id })
          }
        None => None
      },
      adapter_id: MAIDUIDUI_JSON_ID,
      adapter_version: MAIDUIDUI_ADAPTER_VERSION,
      fidelity: Some({
        byte_fidelity: @v3.Fidelity::FIDELITY_EXACT_BYTE,
        semantic_fidelity,
        note: None,
      }),
      imported_at_ms: None,
      extensions: exts,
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
  let _ = doc_written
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
pub impl @adapter_api.StreamParsable for MaiduiduiJsonAdapter with fn new_stream(self) -> @adapter_api.ChunkAccumulatingStream {
  @adapter_api.ChunkAccumulatingStream::new(self)
}


///| 逐 item 单遍解析能力。
pub fn MaiduiduiJsonAdapter::streaming(self : MaiduiduiJsonAdapter) -> @import_contract.StreamingAdapter {
  {
    carrier: fn() {
      @import_contract.CarrierSpec::JsonItems({
        array_keys: ["barrageList"],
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
