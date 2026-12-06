// DPlayer 弹幕 JSON 适配器。
//
// v2 参照：git show main:src/adapters/dplayer.ts（DplayerAdapter）。
// 官方参照（2026-11-29 逐行核对）：DIYgod/DPlayer `src/js/api.js`（read 消费
// code/data 五元组）、`src/js/utils.js`（number2Type/number2Color）、
// `src/js/danmaku.js`（draw 的 falsy color 缺省 16777215）。
//
// 输入：
//   {"code":0,"data":[[time(秒),type,color,author,text], ...]}
//   （DPlayer v3 服务端 API 响应 / 本地导出；可带 danuni 升级标记或 dan_any 产物标记）
// 字段语义与去向见 adapters/dplayer/common/src/common/common.mbt 头注释的字段去向总表。
//
// 保真：
// - 原始字节整块内嵌 BlobAttachment（EXACT_BYTE），记录级 Ordinal 定位。
// - type/author 原始值进 dplayer.extra 扩展（EXACT_SEMANTIC）。
// - 格式无字号字段（DPlayer 字号由播放器 CSS 决定）→ 不发 size_px（v2 填 25 无依据）。
// - 格式无发送时间字段：v2 填导入时刻，v3 不伪造 → 批级 note（计划 §5.2）。
// - 格式无 weight 字段：不发 WeightSignal。
// - 空文本弹幕跳过（validate_record 拒绝 EMPTY_TEXT）→ FieldLoss + PARTIAL。
// - 非 0/1/2 的 type 不静默折叠：FieldLoss + 原始值进 dplayer.extra。
//
// 反向转换器导入语义（2026-11-29 定案，对齐 §22/§23/§27）：
// - data[i][5]="lossy" → AdapterError::LossyReimportRejected
// - data[i][5]=HEX（内嵌标准 DanmakuRecord，content_digest 复核通过）→
//   无损还原：记录 id/语义取内嵌值；前五段仍作来源定位（origin/扩展照常）
// - 无第 6 段：原生路径（官方 read 只读 [0..4]，第 6 段是天然未知数据位）

///|
pub const DPLAYER_JSON_ID : String = "dan_any.adapter.dplayer-json"

///|
const DPLAYER_ADAPTER_VERSION : String = "0.1.0"

///|
/// DPlayer 弹幕 JSON 适配器
#derive(Eq)
pub struct DplayerJsonAdapter {
  /// 媒体/播放器编号（v2 DplayerAdapter 第二参数 playerID，可空；文件不携带）
  player_id : String
}

///|
pub fn DplayerJsonAdapter::new() -> Self {
  { player_id: "", }
}

///|
/// 指定媒体（播放器）编号——对齐 v2 `DplayerAdapter(json, playerID)` 入参，
/// 参与 origin_id_v1 的媒体身份材料。
pub fn DplayerJsonAdapter::with_media_id(player_id : String) -> Self {
  { player_id, }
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
pub impl @adapter_api.DanmakuAdapter for DplayerJsonAdapter with fn info(
  self,
) -> @adapter_api.AdapterInfo {
  ignore(self)
  { id: DPLAYER_JSON_ID, version: DPLAYER_ADAPTER_VERSION, platform: "dplayer", carrier: "json", format_version: None, source: None, }
}

///|
/// 检测：根为 JSON 对象且 data 是数组（元素为五元组）；comments 形态归 ddplay
pub impl @adapter_api.DanmakuAdapter for DplayerJsonAdapter with fn detect(
  self,
  bytes : Bytes,
) -> Bool {
  ignore(self)
  if !@json_ext.bytes_contains(bytes, "\"data\"") {
    return false
  }
  let result : Result[Bool, Error] = Ok(
    match @jsonlib.parse(bytes_to_string(bytes)) {
      @jsonlib.Json::Object(root) =>
        match root.get("data") {
          Some(@jsonlib.Json::Array(arr)) =>
            match root.get("comments") {
              Some(_) => false
              None => {
                // 至少一个元素是数组（五元组形态）；空数组也接受（合法空导出）
                if arr.is_empty() {
                  true
                } else {
                  match arr[0] {
                    @jsonlib.Json::Array(_) => true
                    _ => false
                  }
                }
              }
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
/// JSON 数值原文（preserve_number_repr 后取 repr；无 repr 回退 Double 最短形态）。
/// DPlayer time 为秒的浮点数，直接用 Double 会丢十进制原文（计划 §5.2 禁止浮点累计）。
fn num_text(jv : @jsonlib.Json) -> String? {
  match jv {
    @jsonlib.Json::Number(n, repr~) =>
      match repr {
        Some(r) => Some(r.to_string())
        None => Some(n.to_string())
      }
    @jsonlib.Json::String(s) => Some(s)
    _ => None
  }
}

///|
/// 五元组段 → 字符串（author 段容忍数值形态）
fn seg_to_text(jv : @jsonlib.Json) -> String {
  match jv {
    @jsonlib.Json::String(s) => s
    @jsonlib.Json::Number(n, repr~) =>
      match repr {
        Some(r) => r.to_string()
        None => n.to_string()
      }
    @jsonlib.Json::True => "true"
    @jsonlib.Json::False => "false"
    _ => ""
  }
}

///|
pub impl @adapter_api.DanmakuAdapter for DplayerJsonAdapter with fn import_bytes(
  self,
  bytes : Bytes,
  idp : &@identity.RecordIdProvider,
) -> @v3.ImportBatch raise {
  // preserve_number_repr=true：秒数与颜色的十进制原文参与精确解析（计划 §5.2）
  let root = @jsonlib.parse(bytes_to_string(bytes), preserve_number_repr=true)
  let root_map = match root {
    @jsonlib.Json::Object(m) => m
    _ => raise @adapter_api.AdapterError::UnsupportedFormat
  }
  // 官方 api.js read：code !== 0 视为失败（data 不可用）
  match root_map.get("code") {
    Some(@jsonlib.Json::Number(n, ..)) =>
      if n.to_int() != 0 {
        raise @adapter_api.AdapterError::MalformedInput(
          "DPlayer 响应 code=\{n.to_int()}（官方 api.js 要求 code=0）",
        )
      }
    Some(@jsonlib.Json::String(s)) =>
      match @common.parse_int64_str(s) {
        Some(v) =>
          if v.to_int() != 0 {
            raise @adapter_api.AdapterError::MalformedInput(
              "DPlayer 响应 code=\{s}（官方 api.js 要求 code=0）",
            )
          }
        None =>
          raise @adapter_api.AdapterError::MalformedInput(
            "DPlayer 响应 code 非数字（\"\{s}\"）",
          )
      }
    _ => () // 本地导出可省略 code
  }
  let data = match root_map.get("data") {
    Some(@jsonlib.Json::Array(arr)) => arr
    _ =>
      raise @adapter_api.AdapterError::MalformedInput(
        "缺少 data 数组（非 DPlayer 弹幕 JSON）",
      )
  }
  let records : Array[@v3.DanmakuRecord] = []
  let origins : Array[@v3.OriginRecord] = []
  let links : Array[@v3.OriginLink] = []
  let losses : Array[@v3.FieldLoss] = []
  let notes : Array[String] = []
  notes.push(
    "data[i][0] 为秒（DPlayer 官方 api.js：time 直接与 media.currentTime 比较），毫秒按最近毫秒半值远离零十进制精确舍入",
  )
  notes.push(
    "官方格式无发送时间字段：v2 会填导入时刻，v3 不伪造 send_time",
  )
  notes.push(
    "官方格式无字号字段（DPlayer 字号由播放器 CSS 决定）：v2 填 defaultUniDM.fontsize=25，v3 不发 size_px",
  )
  // ---- 产物标记 / 升级标记 ----
  if root_map.get(@dan_any.DAN_ANY_KEY) is Some(_) {
    notes.push("检测到 dan_any 产物标记（根级 dan_any 键）：不改变导入行为")
  }
  let upgrade_tip_ext : @v3.ExtensionPayload? = match root_map.get(
    @dan_any.UPGRADE_TIP_KEY,
  ) {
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
      notes.push(
        "检测到 v1/v2 版本标记（danuni tip）：version=\{tip_version} data=\{tip_data}",
      )
      Some(
        ext(
          "danuni",
          @common.DPLAYER_UPGRADE_TIP_TYPE,
          @json_ext.jobj([
            ("meassage", @jsonlib.Json::string(tip_message)),
            ("version", @jsonlib.Json::string(tip_version)),
            ("data", @jsonlib.Json::string(tip_data)),
          ])
          .stringify(),
        ),
      )
    }
    _ => None
  }
  // ---- 媒体标识（playerID；文件不携带，来自适配器配置）----
  let source_media : @v3.MediaIdentifier = {
    platform: @common.DPLAYER_PLATFORM,
    media_id: self.player_id,
  }
  // 文档级身份材料（无平台稳定弹幕 ID；计划 §5.4 允许用定位信息构造：
  // 媒体编号 + 元素序号 → 同一文件同一位置重复导入结果一致）
  notes.push("格式无 weight 字段：v2 填默认 0，v3 不发 WeightSignal")
  let mut index = 0
  for item in data {
    let tag = "[\{index}]"
    let arr = match item {
      @jsonlib.Json::Array(a) => a
      _ => {
        losses.push({
          field_path: "\{tag}",
          reason: "非数组元素（DPlayer 五元组形态），已跳过",
        })
        index += 1
        continue
      }
    }
    if arr.length() < 5 {
      losses.push({
        field_path: "\{tag}",
        reason: "仅 \{arr.length()} 段（DPlayer 需要 时间/类型/颜色/作者/文本 五段），已跳过",
      })
      index += 1
      continue
    }
    if arr.length() > 5 {
      // 第 6 段起为 dan-any 内嵌载体位或野生多余段
      let extra_len = arr.length() - 5
      if arr.length() > 6 {
        notes.push(
          "\{tag} 含 \{extra_len} 段多余数据（DPlayer 官方只读前 5 段），除第 6 段内嵌载体外不作语义解释",
        )
      }
    }
    // ---- 反向转换器：第 6 段内嵌载体 ----
    let dan_any_str = if arr.length() > @common.DPLAYER_DAN_ANY_INDEX {
      match arr[@common.DPLAYER_DAN_ANY_INDEX] {
        @jsonlib.Json::String(s) => s
        @jsonlib.Json::Null => ""
        _ =>
          raise @adapter_api.AdapterError::MalformedInput(
            "dplayer \{tag}[5] 内嵌载体非字符串（dan_any 载体已损坏）",
          )
      }
    } else {
      ""
    }
    let author_raw = seg_to_text(arr[3])
    let author_id_str = if author_raw == "" {
      "anonymous"
    } else {
      author_raw
    }
    let origin_id = @identity.origin_id_v1(
      @common.DPLAYER_PLATFORM,
      media_id=self.player_id,
      danmaku_id="\{index}",
      author_id=author_id_str,
    )
    match @common.decode_dan_any(dan_any_str) {
      @common.DanAnyDecodeResult::Lossy =>
        raise @adapter_api.AdapterError::LossyReimportRejected(
          "dplayer \{tag} 有损转换产物不允许反向还原（author=\{author_id_str}）",
        )
      @common.DanAnyDecodeResult::Invalid(reason) =>
        raise @adapter_api.AdapterError::MalformedInput("dplayer \{tag} \{reason}")
      @common.DanAnyDecodeResult::Restored(restored) => {
        // 无损还原：内嵌记录为权威（id/语义/digest 全取内嵌值）；前五段供来源定位
        let type_raw = match num_text(arr[1]) {
          Some(t) =>
            match @common.parse_int64_str(t) {
              Some(v) => v.to_int()
              None => 0
            }
          None => 0
        }
        records.push(restored)
        let extensions : Array[@v3.ExtensionPayload] = []
        extensions.push(
          ext(
            @common.DPLAYER_PLATFORM,
            @common.DPLAYER_EXT_EXTRA,
            @json_ext.jobj([
              ("type", @jsonlib.Json::number(type_raw.to_double())),
              ("author", @jsonlib.Json::string(author_raw)),
            ])
            .stringify(),
          ),
        )
        match upgrade_tip_ext {
          Some(t) => extensions.push(t)
          None => ()
        }
        origins.push({
          id: origin_id,
          platform: @common.DPLAYER_PLATFORM,
          format: "dplayer.json",
          source_media: Some(source_media),
          source_danmaku: None,
          source_author: Some({ domain: @common.DPLAYER_PLATFORM, id: author_id_str, }),
          adapter_id: DPLAYER_JSON_ID,
          adapter_version: DPLAYER_ADAPTER_VERSION,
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
    // ---- 时间（秒 → 毫秒，十进制精确）----
    let position_ms : UInt32? = match num_text(arr[0]) {
      Some(t) =>
        match @common.parse_decimal_seconds_ms(t) {
          Some(ms) => Some(ms)
          None => {
            losses.push({
              field_path: "\{tag}[0]",
              reason: "时间缺失或非法（\{t}），time 置空",
            })
            None
          }
        }
      None => {
        losses.push({
          field_path: "\{tag}[0]",
          reason: "时间非数值，time 置空",
        })
        None
      }
    }
    // ---- 类型 ----
    let type_val : Int = match num_text(arr[1]) {
      Some(t) =>
        match @common.parse_int64_str(t) {
          Some(v) => v.to_int()
          None => {
            losses.push({
              field_path: "\{tag}[1]",
              reason: "类型非整数（\{t}），按 0（滚动）处理",
            })
            0
          }
        }
      None => {
        losses.push({
          field_path: "\{tag}[1]",
          reason: "类型缺失，按 0（滚动）处理",
        })
        0
      }
    }
    if !@common.is_known_type(type_val) {
      losses.push({
        field_path: "\{tag}[1]",
        reason: "非官方类型值 \{type_val}（DPlayer 仅定义 0/1/2），按滚动处理，原始值保留于 dplayer.extra",
      })
    }
    // ---- 颜色（0xRRGGBB 十进制；0 视为缺省 → 0xFFFFFF，官方 draw 行为）----
    let color : UInt32 = match num_text(arr[2]) {
      Some(t) =>
        match @common.parse_int64_str(t) {
          Some(v) =>
            match @common.to_uint32(v) {
              Some(c) =>
                if c == 0U {
                  @common.DPLAYER_DEF_COLOR
                } else {
                  c
                }
              None => {
                losses.push({
                  field_path: "\{tag}[2]",
                  reason: "颜色越界（\{t}），回退 0xffffff",
                })
                @common.DPLAYER_DEF_COLOR
              }
            }
          None => {
            losses.push({
              field_path: "\{tag}[2]",
              reason: "颜色非整数（\{t}），回退 0xffffff",
            })
            @common.DPLAYER_DEF_COLOR
          }
        }
      None => @common.DPLAYER_DEF_COLOR
    }
    // ---- 内容 ----
    let content = match arr[4] {
      @jsonlib.Json::String(s) => s
      other => seg_to_text(other)
    }
    if content == "" {
      losses.push({
        field_path: "\{tag}[4]",
        reason: "空文本弹幕已跳过（标准模型拒绝空内容），原始字节保留",
      })
      index += 1
      continue
    }
    // ---- 语义体 ----
    let data_sem : @v3.Danmaku = {
      time: match position_ms {
        Some(ms) => Some({ position_ms: ms, duration_ms: None, })
        None => None
      },
      author: Some({ id: Some({ domain: @common.DPLAYER_PLATFORM, id: author_id_str, }), }),
      classification: Some({ tags: [], }),
      appearance: Some({
        placement: @common.type_to_placement(type_val),
        font: Some({
          // 格式无字号字段 → 不发（DPlayer 字号由播放器决定）
          size_px: None,
          color_argb: Some(color),
          opacity: None,
          gradient: None, bold: None,
        }),
      }),
      content: Some({ body: @v3.DanmakuContent_Body::Text(content), }),
      send_time: None,
    }
    let record_id = idp.new_record_id()
    records.push({
      id: record_id,
      data: Some(data_sem),
      content_digest: Some(@digest.semantic_digest(data_sem)),
    })
    // ---- 扩展（type/author 原始值）----
    let extensions : Array[@v3.ExtensionPayload] = []
    extensions.push(
      ext(
        @common.DPLAYER_PLATFORM,
        @common.DPLAYER_EXT_EXTRA,
        @json_ext.jobj([
          ("type", @jsonlib.Json::number(type_val.to_double())),
          ("author", @jsonlib.Json::string(author_raw)),
        ])
        .stringify(),
      ),
    )
    match upgrade_tip_ext {
      Some(t) => extensions.push(t)
      None => ()
    }
    let semantic_fidelity = if losses.iter().any(l => l.field_path == tag || l.field_path.has_prefix(tag + ".") || l.field_path.has_prefix(tag + "[")) {
      @v3.FIDELITY_PARTIAL
    } else {
      @v3.FIDELITY_EXACT_SEMANTIC
    }
    origins.push({
      id: origin_id,
      platform: @common.DPLAYER_PLATFORM,
      format: "dplayer.json",
      source_media: Some(source_media),
      source_danmaku: None,
      source_author: Some({ domain: @common.DPLAYER_PLATFORM, id: author_id_str, }),
      adapter_id: DPLAYER_JSON_ID,
      adapter_version: DPLAYER_ADAPTER_VERSION,
      fidelity: Some({
        byte_fidelity: @v3.FIDELITY_EXACT_BYTE,
        semantic_fidelity,
        note: None,
      }),
      imported_at_ms: None,
      extensions,
    })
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
      { sha256: Bytes::from_array(@crypto.sha256(bytes)), data: bytes, },
    ],
    preservation: Some({ field_losses: losses, note: Some(notes.join("\n")), }),
    weight_signals: [],
    relations: [],
    merge_groups: [],
    dedupe_report: None
  }
}

///| 统一流式接口：所有 adapter 都以 parse_stream(self) 创建有状态会话。
pub impl @adapter_api.StreamParsable for DplayerJsonAdapter with fn new_stream(self) -> @adapter_api.ChunkAccumulatingStream {
  @adapter_api.ChunkAccumulatingStream::new(self)
}

///| 逐 item 单遍解析能力（DPlayer JSON）。
pub fn DplayerJsonAdapter::streaming(self : DplayerJsonAdapter) -> @import_contract.StreamingAdapter {
  {
    carrier: fn() {
      @import_contract.CarrierSpec::JsonItems({
        array_keys: ["data"],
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
        fn(o, ordinal) {
          let author = match o.source_author {
            Some(a) => a.id
            None => ""
          }
          let new_id = @identity.origin_id_v1(
            @common.DPLAYER_PLATFORM,
            media_id=self.player_id,
            danmaku_id="\{ordinal}",
            author_id=author,
          )
          { ..o, id: new_id }
        },
      )
    },
  }
}
