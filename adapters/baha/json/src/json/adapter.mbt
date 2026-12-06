// 巴哈姆特動畫瘋（Baha / ani.gamer.com.tw）弹幕 JSON 适配器。
//
// v2 参照：git show main:src/adapters/baha.ts（BahaAdapter / BahaTransformer）。
// 输入：{"data":{"danmu":[{"sn","text","time","color","size","position","userid"}],
//        "totalCount":N}}（+ 可选 danuni tip）。
// 字段语义与去向见 adapters/baha/common/src/common/common.mbt 头注释的字段去向总表。
//
// 保真：
// - 原始字节整块内嵌 BlobAttachment（EXACT_BYTE），记录级 Ordinal 定位。
// - sn/userid/size/position/color 原始值进扩展（baha.extra / baha.origin_position /
//   baha.raw_color，v2 ExtraBaha 对齐）→ EXACT_SEMANTIC。
// - 格式无发送时间字段：v2 填导入时刻，v3 不伪造 → 批级 note（计划 §5.2）。
// - 格式无 weight/pool/attr：不发 WeightSignal、无 tag（不伪造）。
// - 空文本弹幕跳过（validate_record 会拒绝 EMPTY_TEXT）→ FieldLoss + 记录级 PARTIAL。
// - 非法 size/position/color/time 不静默折叠：FieldLoss + 原始值仍进扩展。
//
// 反向转换器导入语义（2026-11-28 定案，对齐 §22/§23）：
// - danmu.dan_any="lossy"（有损转换标记）→ AdapterError::LossyReimportRejected
// - danmu.dan_any=HEX（内嵌标准 DanmakuRecord，content_digest 复核通过）→
//   无损还原：记录 id/语义取内嵌值；sn/userid 仍作来源定位（origin/扩展照常）
// - 无 dan_any 字段：原生路径

///|
pub const BAHA_JSON_ID : String = "dan_any.adapter.baha-json"

///|
const BAHA_ADAPTER_VERSION : String = "0.1.0"

///|
/// Baha 動畫瘋弹幕 JSON 适配器
#derive(Eq)
pub struct BahaJsonAdapter {
  /// 媒体标识（v2 BahaAdapter 第二参数 `sn`，是"动画集数 sn"而非弹幕 sn；
  /// 文件本身不携带集数编号，从 ajax/danmu 接口抓取时由调用方注入，缺省空串）
  media_id : String
}

///|
pub fn BahaJsonAdapter::new() -> Self {
  { media_id: "", }
}

///|
/// 指定媒体（集数）编号——对齐 v2 `BahaAdapter(json, sn)` 入参，
/// 参与 origin_id_v1 的媒体身份材料。
pub fn BahaJsonAdapter::with_media_id(media_id : String) -> Self {
  { media_id, }
}

///|
fn bytes_to_string(b : Bytes) -> String raise {
  @utf8.decode(b.clamped_view())
}

///|
fn utf8(s : String) -> Bytes {
  @utf8.encode(s)
}

///|
/// 元信息
pub impl @adapter_api.DanmakuAdapter for BahaJsonAdapter with fn info(
  self,
) -> @adapter_api.AdapterInfo {
  ignore(self)
  { id: BAHA_JSON_ID, version: BAHA_ADAPTER_VERSION, platform: "baha", carrier: "json", format_version: None, source: None, }
}

///|
/// 检测：根为 JSON 对象且 data.danmu 是数组（提示性，解析仍可能失败）
pub impl @adapter_api.DanmakuAdapter for BahaJsonAdapter with fn detect(
  self,
  bytes : Bytes,
) -> Bool {
  ignore(self)
  if !@json_ext.bytes_contains(bytes, "\"danmu\"") {
    return false
  }
  let result : Result[Bool, Error] = Ok(
    match @jsonlib.parse(bytes_to_string(bytes)) {
      @jsonlib.Json::Object(root) =>
        match root.get("data") {
          Some(@jsonlib.Json::Object(data)) =>
            match data.get("danmu") {
              Some(@jsonlib.Json::Array(_)) => true
              _ => false
            }
          _ => false
        }
      _ => false
    },
  ) catch {
    _ => Ok(false)
  }
  match result {
    Ok(v) => v
    Err(_) => false
  }
}

///|
/// 扩展载荷构建
fn ext(platform : String, payload_type : String, data : String) -> @v3.ExtensionPayload {
  { platform, payload_type, version: 1U, data: utf8(data), }
}

///|
/// JSON 数值 → Int64（容忍数值与数字字符串两种形态；Baha 官方为 number）
fn json_to_int64(jv : @jsonlib.Json?) -> Int64? {
  match jv {
    Some(@jsonlib.Json::Number(n, ..)) =>
      if n >= -9.2233720368547758e18 && n <= 9.2233720368547758e18 {
        Some(n.to_int64())
      } else {
        None
      }
    Some(@jsonlib.Json::String(s)) => @common.parse_int64_str(s)
    _ => None
  }
}

///|
/// JSON 数值原样透传（扩展载荷用；缺失时回退 0）
fn json_number_or_zero(jv : @jsonlib.Json?) -> @jsonlib.Json {
  match jv {
    Some(@jsonlib.Json::Number(_, ..)) => jv.unwrap()
    Some(@jsonlib.Json::String(_)) => jv.unwrap()
    _ => @jsonlib.Json::number(0.0)
  }
}

///|
pub impl @adapter_api.DanmakuAdapter for BahaJsonAdapter with fn import_bytes(
  self,
  bytes : Bytes,
  idp : &@identity.RecordIdProvider,
) -> @v3.ImportBatch raise {
  let root = @jsonlib.parse(bytes_to_string(bytes))
  let root_map = match root {
    @jsonlib.Json::Object(m) => m
    _ => raise @adapter_api.AdapterError::UnsupportedFormat
  }
  let data_map = match root_map.get("data") {
    Some(@jsonlib.Json::Object(m)) => m
    _ =>
      raise @adapter_api.AdapterError::MalformedInput(
        "缺少 data 对象（非 Baha 動畫瘋弹幕 JSON）",
      )
  }
  let danmu = match data_map.get("danmu") {
    Some(@jsonlib.Json::Array(arr)) => arr
    _ => raise @adapter_api.AdapterError::MalformedInput("缺少 data.danmu 数组")
  }
  let records : Array[@v3.DanmakuRecord] = []
  let origins : Array[@v3.OriginRecord] = []
  let links : Array[@v3.OriginLink] = []
  let losses : Array[@v3.FieldLoss] = []
  let notes : Array[String] = []
  notes.push("time 单位为 100ms（接口注释 time/10=秒），position_ms = time*100（v2 同算法）")
  notes.push("格式无发送时间字段：v2 会填导入时刻，v3 不伪造 send_time")
  notes.push("格式无 weight/pool/attr 概念：v3 不发 WeightSignal、不打 tag（不伪造）")
  // ---- 版本/产物标记：两个键各司其职（不再靠 version 串前缀猜测）----
  // * 根级 danuni：v1/v2 升级产物（v2 DanUniConvertTip 原样）→ 每条 origin 挂
  //   dan_any.upgrade.tip 扩展，运行时检出有损则反向导出强制 lossy（§23）
  // * 根级 dan_any：v3 自身产物客户端信息（结构化）→ 仅 preservation note 注记，
  //   不挂升级扩展、不触发 lossy 强制（§24 产品标记口径）
  let mut upgrade_tip_ext : @v3.ExtensionPayload? = None
  // 输入是否 dan-any 自身产物（v2 升级产物或 v3 导出）：决定 3001 上限告警是否适用
  let mut from_dan_any : Bool = false
  match root_map.get("dan_any") {
    Some(@jsonlib.Json::Object(_)) => {
      from_dan_any = true
      notes.push("检测到 dan_any 产物标记（根级 dan_any 键）：不改变导入行为")
    }
    _ => ()
  }
  match root_map.get("danuni") {
    Some(@jsonlib.Json::Object(tip)) => {
      let tip_message = match tip.get("meassage") {
        Some(@jsonlib.Json::String(s)) => s
        _ => ""
      }
      let tip_version = match tip.get("version") {
        Some(@jsonlib.Json::String(s)) => s
        _ => ""
      }
      let tip_data = match tip.get("data") {
        Some(@jsonlib.Json::String(s)) => s
        _ => ""
      }
      from_dan_any = true
      let tip_json = @json_ext.jobj([
        ("meassage", @jsonlib.Json::string(tip_message)),
        ("version", @jsonlib.Json::string(tip_version)),
        ("data", @jsonlib.Json::string(tip_data)),
      ])
      notes.push(
        "检测到 v1/v2 版本标记（danuni tip）：version=\{tip_version} data=\{tip_data}；运行时检出有损的记录反向导出将带显式有损标记",
      )
      upgrade_tip_ext = Some(
        ext("danuni", @common.DAN_ANY_UPGRADE_TIP_TYPE, tip_json.stringify()),
      )
    }
    _ => ()
  }
  // ---- 媒体标识（集数编号；文件不携带，来自适配器配置）----
  let source_media : @v3.MediaIdentifier = {
    platform: @common.BAHA_PLATFORM,
    media_id: self.media_id,
  }
  // ---- totalCount（v2 不读；与实际条数不符仅 note）----
  // 实测（2026-11-28，3001 条真实样本）官方服务端有 3001 条硬上限：热门集数
  // totalCount 恒报 3001、limit 无法突破、offset/page 被忽略，且截断带采样性质
  // （同一集 geo=TW 与 geo=TW,HK 的 3001 条有 48 条不同）。
  //
  // **适用范围（用户 2026-11-28 定案）**：该限制只描述官方源的行为，因此
  // **仅在导入非 dan-any 产物（无根级 danuni 标记）时**才提示；dan-any 自己的产物
  // （v3 导出或 v2 升级产物）的 totalCount 是真实条数，不受此限制，也不报该告警。
  match json_to_int64(data_map.get("totalCount")) {
    Some(v) => {
      if v.to_int() != danmu.length() {
        notes.push(
          "data.totalCount=\{v} 与 danmu 实际条数 \{danmu.length()} 不一致（v2 不校验，v3 仅记 note）",
        )
      }
      if !from_dan_any && v >= @common.BAHA_SERVER_DANMU_CAP {
        notes.push(
          "totalCount=\{v} 达到官方服务端 \{@common.BAHA_SERVER_DANMU_CAP} 条硬上限：本集弹幕可能被截断（热门集数按采样凑满上限），totalCount 不可当作真实总数，请勿据此判断数据完整性",
        )
      }
    }
    None => ()
  }
  let mut index = 0
  // 官方发送端 60 字节文本上限的**纯提示**计数：只统计，绝不截断/拆分/拒绝
  let mut over_text_limit = 0
  for item in danmu {
    let tag = "[\{index}]"
    let map = match item {
      @jsonlib.Json::Object(m) => m
      _ => {
        losses.push({ field_path: "\{tag}", reason: "非对象元素，已跳过" })
        index += 1
        continue
      }
    }
    // ---- sn（平台稳定 ID → 记录 id 与来源身份材料；v2 extra.baha.sn）----
    let sn_raw = map.get("sn")
    let sn_str = match json_to_int64(sn_raw) {
      Some(v) if v > 0L => v.to_string()
      Some(_) => "" // sn=0/负数：Baha 无此类有效弹幕 ID（v2 导出缺 sn 时也发 0）
      None => ""
    }
    let record_id = if sn_str == "" {
      idp.new_record_id()
    } else {
      sn_str
    }
    // ---- 反向转换器：dan_any 内嵌字段分发（§22/§23，内嵌记录为权威）----
    let dan_any_str = match map.get(@common.BAHA_DAN_ANY_FIELD) {
      Some(@jsonlib.Json::String(s)) => s
      Some(_) =>
        raise @adapter_api.AdapterError::MalformedInput(
          "baha \{tag} dan_any 字段非字符串（dan-any 内嵌载体已损坏）",
        )
      None => ""
    }
    match @common.decode_dan_any(dan_any_str) {
      @common.DanAnyDecodeResult::Lossy =>
        raise @adapter_api.AdapterError::LossyReimportRejected(
          "baha \{tag} 有损转换产物不允许反向还原（sn=\{sn_str}）",
        )
      @common.DanAnyDecodeResult::Invalid(reason) =>
        raise @adapter_api.AdapterError::MalformedInput("baha \{tag} \{reason}")
      @common.DanAnyDecodeResult::Restored(restored) => {
        // 无损还原：内嵌记录为权威（id/语义/digest 全取内嵌值）
        let restore_userid = match map.get("userid") {
          Some(@jsonlib.Json::String(s)) => s
          _ => ""
        }
        let restore_author = if restore_userid == "" {
          "anonymous"
        } else {
          restore_userid
        }
        let restore_size = match json_to_int64(map.get("size")) {
          Some(v) => v.to_int()
          None => 1
        }
        let restore_position = match json_to_int64(map.get("position")) {
          Some(v) => v.to_int()
          None => 0
        }
        let restore_color = match map.get("color") {
          Some(@jsonlib.Json::String(s)) => s
          _ => ""
        }
        let origin_id = @identity.origin_id_v1(
          @common.BAHA_PLATFORM,
          media_id=self.media_id,
          danmaku_id=sn_str,
          author_id=restore_author,
        )
        records.push(restored)
        let extensions : Array[@v3.ExtensionPayload] = []
        extensions.push(
          ext(
            @common.BAHA_PLATFORM,
            @common.BAHA_EXT_ORIGIN_POSITION,
            @json_ext.jobj([("position", @jsonlib.Json::number(restore_position.to_double()))]).stringify(),
          ),
        )
        extensions.push(
          ext(
            @common.BAHA_PLATFORM,
            @common.BAHA_EXT_EXTRA,
            @json_ext.jobj([
              ("sn", json_number_or_zero(sn_raw)),
              ("userid", @jsonlib.Json::string(restore_userid)),
              ("size", @jsonlib.Json::number(restore_size.to_double())),
            ])
            .stringify(),
          ),
        )
        extensions.push(
          ext(
            @common.BAHA_PLATFORM,
            @common.BAHA_EXT_RAW_COLOR,
            @json_ext.jobj([("color", @jsonlib.Json::string(restore_color))]).stringify(),
          ),
        )
        match upgrade_tip_ext {
          Some(t) => extensions.push(t)
          None => ()
        }
        if sn_str != "" {
          extensions.push(@json_ext.make_platform_id_ext(@common.BAHA_PLATFORM, sn_str))
        }
        origins.push({
          id: origin_id,
          platform: @common.BAHA_PLATFORM,
          format: "baha.json",
          source_media: Some(source_media),
          source_danmaku: Some({ domain: @common.BAHA_PLATFORM, id: sn_str, }),
          source_author: Some({ domain: @common.BAHA_PLATFORM, id: restore_author, }),
          adapter_id: BAHA_JSON_ID,
          adapter_version: BAHA_ADAPTER_VERSION,
          fidelity: Some({
            byte_fidelity: @v3.FIDELITY_EXACT_BYTE,
            semantic_fidelity: @v3.FIDELITY_EXACT_SEMANTIC,
            note: Some("标准语义由 dan-any 内嵌无损还原（content_digest 复核通过）"),
          }),
          imported_at_ms: None,
          extensions,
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
      @common.DanAnyDecodeResult::Empty => ()
    }
    // ---- 内容 ----
    let content = match map.get("text") {
      Some(@jsonlib.Json::String(s)) => s
      _ => {
        losses.push({
          field_path: "\{tag}.text",
          reason: "text 缺失或非字符串，已跳过该条",
        })
        index += 1
        continue
      }
    }
    if content == "" {
      // validate_record 会拒绝空文本（EMPTY_TEXT）——跳过并记录，原始字节兜底
      losses.push({
        field_path: "\{tag}.text",
        reason: "空文本弹幕已跳过（标准模型拒绝空内容），原始字节保留",
      })
      index += 1
      continue
    }
    // ---- 官方发送端 60 字节上限：**仅统计用于提示**，不截断不拆分不拒绝 ----
    // 播放器等消费者从不检查该限制，因此标准语义按原样保留全文。
    if @common.utf8_byte_len(content) > @common.BAHA_SERVER_TEXT_MAX_BYTES {
      over_text_limit += 1
    }
    // ---- 出现时间（time 单位 100ms）----
    let position_ms : UInt32? = match json_to_int64(map.get("time")) {
      Some(v) =>
        match @common.time_units_to_ms(v) {
          Some(ms) => Some(ms)
          None => {
            losses.push({
              field_path: "\{tag}.time",
              reason: "time=\{v} 非法（负数或超出毫秒上限），时间置空",
            })
            None
          }
        }
      None => {
        losses.push({
          field_path: "\{tag}.time",
          reason: "time 缺失或非数字，时间置空",
        })
        None
      }
    }
    // ---- 位置 ----
    let position = match json_to_int64(map.get("position")) {
      Some(v) => v.to_int()
      None => -1
    }
    let placement = match @common.position_to_placement(position) {
      Some(p) => Some(p)
      None => {
        losses.push({
          field_path: "\{tag}.position",
          reason: "position=\{position} 不在 0/1/2 范围内（v2 静默折叠为滚动，v3 置 UNSPECIFIED）",
        })
        None
      }
    }
    // ---- 字号 ----
    let size = match json_to_int64(map.get("size")) {
      Some(v) => v.to_int()
      None => 1
    }
    let fontsize = match @common.size_to_fontsize(size) {
      Some(px) => px
      None => {
        losses.push({
          field_path: "\{tag}.size",
          reason: "size=\{size} 不在 0/1/2 范围内，字号回退 25px（原始值保留于 baha.extra）",
        })
        @common.BAHA_DEF_FONTSIZE
      }
    }
    // ---- 颜色 ----
    let color_raw = match map.get("color") {
      Some(@jsonlib.Json::String(s)) => s
      _ => ""
    }
    let color : UInt32 = match @common.parse_hex_color(color_raw) {
      Some(c) => c
      None => {
        losses.push({
          field_path: "\{tag}.color",
          reason: "color=\"\{color_raw}\" 非 6 位 hex，回退 0xFFFFFF（原串保留于 baha.raw_color）",
        })
        @common.BAHA_DEF_COLOR
      }
    }
    // ---- 用户 ID（v2 UniID.fromUnknown：空 → anonymous@baha）----
    let userid = match map.get("userid") {
      Some(@jsonlib.Json::String(s)) => s
      _ => ""
    }
    let author_id_str = if userid == "" {
      "anonymous"
    } else {
      userid
    }
    // ---- 语义体 ----
    let data : @v3.Danmaku = {
      time: match position_ms {
        Some(ms) => Some({ position_ms: ms, duration_ms: None, })
        None => None
      },
      author: Some({ id: Some({ domain: @common.BAHA_PLATFORM, id: author_id_str, }), }),
      classification: Some({ tags: [] }),
      appearance: Some({
        placement: match placement {
          Some(p) => p
          None => @v3.PLACEMENT_UNSPECIFIED
        },
        font: Some({
          size_px: Some(fontsize),
          color_argb: Some(color),
          opacity: None,
          gradient: None, bold: None,
        }),
      }),
      content: Some({ body: @v3.DanmakuContent_Body::Text(content) }),
      // 格式无发送时间字段——不伪造（计划 §5.2）
      send_time: None,
    }
    records.push({
      id: record_id,
      data: Some(data),
      content_digest: Some(@digest.semantic_digest(data)),
    })
    // ---- 扩展（sn/userid/size 原始值 + position + color 原串）----
    let extensions : Array[@v3.ExtensionPayload] = []
    extensions.push(
      ext(
        @common.BAHA_PLATFORM,
        @common.BAHA_EXT_EXTRA,
        @json_ext.jobj([
          ("sn", json_number_or_zero(sn_raw)),
          ("userid", @jsonlib.Json::string(userid)),
          ("size", @jsonlib.Json::number(size.to_double())),
        ])
        .stringify(),
      ),
    )
    extensions.push(
      ext(
        @common.BAHA_PLATFORM,
        @common.BAHA_EXT_ORIGIN_POSITION,
        @json_ext.jobj([("position", @jsonlib.Json::number(position.to_double()))]).stringify(),
      ),
    )
    extensions.push(
      ext(
        @common.BAHA_PLATFORM,
        @common.BAHA_EXT_RAW_COLOR,
        @json_ext.jobj([("color", @jsonlib.Json::string(color_raw))]).stringify(),
      ),
    )
    match upgrade_tip_ext {
      Some(t) => extensions.push(t)
      None => ()
    }
    // ---- 来源 ----
    let origin_id = @identity.origin_id_v1(
      @common.BAHA_PLATFORM,
      media_id=self.media_id,
      danmaku_id=sn_str,
      author_id=author_id_str,
    )
    let semantic_fidelity = if losses.iter().any(l => l.field_path == tag || l.field_path.has_prefix(tag + ".")) {
      @v3.FIDELITY_PARTIAL
    } else {
      @v3.FIDELITY_EXACT_SEMANTIC
    }
    if sn_str != "" {
      extensions.push(@json_ext.make_platform_id_ext(@common.BAHA_PLATFORM, sn_str))
    }
    origins.push({
      id: origin_id,
      platform: @common.BAHA_PLATFORM,
      format: "baha.json",
      source_media: Some(source_media),
      source_danmaku: Some({ domain: @common.BAHA_PLATFORM, id: sn_str, }),
      source_author: Some({ domain: @common.BAHA_PLATFORM, id: author_id_str, }),
      adapter_id: BAHA_JSON_ID,
      adapter_version: BAHA_ADAPTER_VERSION,
      fidelity: Some({ byte_fidelity: @v3.FIDELITY_EXACT_BYTE, semantic_fidelity, note: None }),
      imported_at_ms: None,
      extensions,
    })
    links.push({
      record_id,
      origins: [
        {
          origin_id,
          locator: Some({ locator: @v3.RecordLocator_Locator::Ordinal(index.reinterpret_as_uint()), }),
          raw: None,
        },
      ],
    })
    index += 1
  }
  // ---- 官方源限制提示（纯提示，不影响任何转换行为）----
  // 详见 common.BAHA_SERVER_DANMU_CAP / BAHA_SERVER_TEXT_MAX_BYTES 注释。
  if over_text_limit > 0 {
    notes.push(
      "有 \{over_text_limit} 条弹幕超过官方发送端 \{@common.BAHA_SERVER_TEXT_MAX_BYTES} 字节文本上限：仅为提示，标准语义已按原样完整保留（未截断、未拆分）——弹幕播放器等消费者不检查该限制",
    )
  }
  {
    records,
    origins,
    origin_links: links,
    attachments: [
      { sha256: Bytes::from_array(@crypto.sha256(bytes)), data: bytes, },
    ],
    preservation: Some({ field_losses: losses, note: Some(notes.join("\n")) }),
    weight_signals: [],
    relations: [],
    merge_groups: [],
    dedupe_report: None
  }
}


///| 统一流式接口：所有 adapter 都以 parse_stream(self) 创建有状态会话。
pub impl @adapter_api.StreamParsable for BahaJsonAdapter with fn new_stream(self) -> @adapter_api.ChunkAccumulatingStream {
  @adapter_api.ChunkAccumulatingStream::new(self)
}


///| 逐 item 单遍解析能力。
pub fn BahaJsonAdapter::streaming(self : BahaJsonAdapter) -> @import_contract.StreamingAdapter {
  {
    carrier: fn() {
      @import_contract.CarrierSpec::JsonItems({
        array_keys: ["danmu"],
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
