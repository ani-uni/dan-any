// DanUni v2 JSON 适配器（映射规范 §1-§7）。
// 导入：DanUni v2 JSON（UniDMObj 数组；v1 特征自动检测并迁移）→ DanmakuBundle。
// 导出：records → DanUni v2 JSON 字符串（全量，非 minify）。
//
// 保真约定：
// - 原始文件字节以 BlobAttachment 内嵌（EXACT_BYTE），locator=Ordinal(i) 定位单条记录。
// - extra/attr/platform 原样进 OriginRecord.extensions（EXACT_SEMANTIC）。
// - v1 progress 秒→毫秒截断、ctime 缺省伪造避免 → semantic PARTIAL + 报告注明。

///|
/// 适配器常量
pub const DANUNI_V2_JSON_ID : String = "dan_any.adapter.danuni-v2-json"

///|

///|
const ADAPTER_VERSION : String = "0.1.0"

///|
/// v2 默认值（对齐 v2 defaultUniDM）
const DEF_FONTSIZE : UInt32 = 25U

///|
const DEF_COLOR : UInt32 = 16777215U // 0xffffff

///|
/// DanUni v2/v1 JSON 适配器
#derive(Eq)
pub struct DanuniV2JsonAdapter {
  /// SOID 缺省时的来源空间（v2 UniID.fromNull → "anonymous@danuni"）
  default_domain : String
}

///|
pub fn DanuniV2JsonAdapter::new() -> Self {
  { default_domain: "danuni", }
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
pub impl @adapter_api.DanmakuAdapter for DanuniV2JsonAdapter with fn info(self) {
  ignore(self)
  { id: DANUNI_V2_JSON_ID, version: ADAPTER_VERSION, platform: "danuni", carrier: "json", format_version: Some("v2"), source: None, }
}

///|
/// 检测：根为 JSON 数组，且至少一个对象带 v2/v1 独有字段
/// （`SOID`/`senderID`/`progress`/`pool`/`attr`/`DMID`/`extraStr`）。
/// 空数组也算候选（合法空集合）；但任意裸数组——dplayer / artplayer / animeko——
/// 不再被误判为本格式。
pub impl @adapter_api.DanmakuAdapter for DanuniV2JsonAdapter with fn detect(
  self,
  bytes : Bytes,
) -> Bool {
  ignore(self)
  if !@json_ext.bytes_contains(bytes, "\"SOID\"") && !@json_ext.bytes_contains(bytes, "\"senderID\"") {
    return false
  }
  let result : Result[Bool, Error] = Ok(
    match @json.parse(bytes_to_string(bytes)) {
      @json.Json::Array(arr) =>
        arr.length() == 0 || arr.any(item => {
          match item {
            @json.Json::Object(m) =>
              ["SOID", "senderID", "progress", "pool", "attr", "DMID", "extraStr"]
                .any(k => m.contains(k))
            _ => false
          }
        })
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
pub impl @adapter_api.DanmakuAdapter for DanuniV2JsonAdapter with fn import_bytes(
  self,
  bytes : Bytes,
  idp : &@identity.RecordIdProvider,
) -> @v3.DanmakuBundle raise {
  let root = @json.parse(bytes_to_string(bytes))
  let items = match root {
    @json.Json::Array(arr) => arr
    _ => raise @adapter_api.AdapterError::UnsupportedFormat
  }
  let records : Array[@v3.DanmakuRecord] = []
  let origins : Array[@v3.OriginRecord] = []
  let origin_metas : Array[@v3.OriginMeta] = []
  let links : Array[@v3.OriginLink] = []
  let signals : Array[@v3.WeightSignal] = []
  let losses : Array[@v3.FieldLoss] = []
  let notes : Array[String] = []
  // v1 检测（v2 isV1UniObj）：progress 非整数 或 extraStr 存在
  let is_v1 = items
    .iter()
    .any(item => {
      match item {
        @json.Json::Object(map) => {
          let progress_is_v1 = match map.get("progress") {
            Some(@json.Json::Number(n, ..)) =>
              n != n.to_int().to_double() && n >= 0.0 && n < 100000.0
            _ => false
          }
          progress_is_v1 || map.contains("extraStr")
        }
        _ => false
      }
    })
  if is_v1 {
    notes.push(
      "检测到 DanUni v1 格式：progress 秒→毫秒截断迁移，DMID 重新生成",
    )
  }
  let mut index = 0
  @progress.begin_import_batch(items.length())
  for item in items {
    @progress.report_advance()
    let losses_before = losses.length()
    let map = match item {
      @json.Json::Object(m) => m
      _ => {
        losses.push({
          field_path: "[\{index}]",
          reason: "非对象元素，已跳过",
        })
        index += 1
        continue
      }
    }
    // ---- 读取 v2 字段（缺省回填 defaultUniDM）----
    let progress_n = match map.get("progress") {
      Some(@json.Json::Number(n, ..)) => n
      _ => 0.0
    }
    let progress_ms : Int = if is_v1 && progress_n > 0.0 {
      @common.migrate_v1_progress(progress_n)
    } else {
      progress_n.to_int()
    }
    // 负数与 uint32 溢出必须显式拒绝（Double::to_int 饱和、Int32::to_uint 回绕）
    let progress_ms_valid : Int = if (progress_ms.to_int64() >= 0L && progress_ms.to_int64() <= 4294967295L) {
      progress_ms
    } else {
      losses.push({
        field_path: "[\{index}].progress",
        reason: "progress=\{progress_n} 超出 uint32 毫秒范围，时间置空（不截断/不回绕）",
      })
      0
    }
    let mode = match map.get("mode") {
      Some(@json.Json::Number(n, ..)) => n.to_int()
      _ => 0
    }
    let pool = match map.get("pool") {
      Some(@json.Json::Number(n, ..)) => n.to_int()
      _ => 0
    }
    let attr_names : Array[String] = match map.get("attr") {
      Some(@json.Json::Array(arr)) =>
        arr.iter().filter_map(j => if j is @json.Json::String(s) { Some(s) } else { None }).collect()
      _ => []
    }
    let fontsize = match map.get("fontsize") {
      Some(@json.Json::Number(n, ..)) => n.to_uint()
      _ => DEF_FONTSIZE
    }
    let color = match map.get("color") {
      Some(@json.Json::Number(n, ..)) => n.to_uint()
      _ => DEF_COLOR
    }
    let content = match map.get("content") {
      Some(@json.Json::String(s)) => s
      _ => ""
    }
    let soid_str = match map.get("SOID") {
      Some(@json.Json::String(s)) => s
      _ => "anonymous@\{self.default_domain}"
    }
    let sender_str = match map.get("senderID") {
      Some(@json.Json::String(s)) => s
      _ => "anonymous@\{self.default_domain}"
    }
    let dmid = match map.get("DMID") {
      Some(@json.Json::String(s)) => Some(s)
      _ => None
    }
    let platform = match map.get("platform") {
      Some(@json.Json::String(s)) => Some(s)
      _ => None // null 或缺省
    }
    // extra（v2 对象）与 extraStr（v1 字符串）
    let mut extra_json : @json.Json? = match map.get("extra") {
      Some(e) =>
        match e {
          @json.Json::Null => None
          other => Some(other)
        }
      None => None
    }
    match map.get("extraStr") {
      Some(@json.Json::String(s)) =>
        // v1 extraStr → v2 extra（bili.dmid/mid 数字→字符串，等价 migrateToV2Extra）
        match @json.parse(s) {
          @json.Json::Object(m) => {
            let fixed : Map[String, @json.Json] = Map([])
            for k, v in m {
              if k == "bili" {
                match v {
                  @json.Json::Object(bili) => {
                    let b2 : Map[String, @json.Json] = Map([])
                    for bk, bv in bili {
                      if bk == "dmid" || bk == "mid" {
                        match bv {
                          @json.Json::Number(n, ..) =>
                            b2[bk] = @json.Json::string(n.to_string())
                          other => b2[bk] = other
                        }
                      } else {
                        b2[bk] = bv
                      }
                    }
                    fixed[k] = @json.Json::object(b2)
                  }
                  other => fixed[k] = other
                }
              } else {
                fixed[k] = v
              }
            }
            extra_json = Some(@json.Json::object(fixed))
          }
          _ =>
            losses.push({
              field_path: "[\{index}].extraStr",
              reason: "extraStr 解析失败，已丢弃",
            })
        }
      _ => ()
    }
    // ---- modeExtCheck（v2 等价）：高级数据但 mode≠Ext → 强制 Ext ----
    let mut final_mode = mode
    if @common.mode_ext_check(mode, extra_json) {
      final_mode = 4
      notes.push("[\{index}] modeExtCheck 强制 Ext")
    }
    // ---- 身份 ----
    let (soid_id, soid_domain) = match @common.parse_uni_id(soid_str) {
      Some(pair) => pair
      None => (soid_str, self.default_domain)
    }
    let record_id = match dmid {
      Some(id) =>
        if is_v1 {
          idp.new_record_id() // v1 不信任存量 DMID（映射规范 §7）
        } else {
          id
        }
      None => idp.new_record_id()
    }
    // origin_id 必须按单条弹幕区分：SOID 是视频级共享标识，若用它建 origin_id，
    // 同视频的全部弹幕共用一个 OriginRecord，import_dedupe 的 origins_by_id 会
    // 塌成一个 primary_origin，导致严格去重仍把它们全部合并。
    let origin_id = @identity.origin_id_v1(soid_domain, danmaku_id=record_id)
    // ---- 语义体 ----
    let content_body = if final_mode == 4 {
      @v3.DanmakuContent_Body::Native(utf8(content))
    } else {
      @v3.DanmakuContent_Body::Text(content)
    }
    let tags = @common.tags_from_pool_attr(pool, attr_names)
    if final_mode == 4 {
      tags.push(@v3.Tag::TAG_ADVANCED)
    }
    let send_time = match map.get("ctime") {
      Some(jv) =>
        match jv {
          @json.Json::Null => None
          _ =>
            match @common.parse_ctime(jv) {
              Some(ts) => Some(ts)
              None => {
                losses.push({
                  field_path: "[\{index}].ctime",
                  reason: "ctime 无法解析（支持数字秒/毫秒、\"123n\"、ISO8601 UTC），发送时间丢失",
                })
                None
              }
            }
        }
      None => {
        // v2 导入时对缺省 ctime 取 now——v3 不伪造时间（计划 §5.2），语义视为损失
        losses.push({
          field_path: "[\{index}].ctime",
          reason: "ctime 缺省：v2 会填入导入时刻，v3 不伪造，发送时间缺失",
        })
        None
      }
    }
    let data : @v3.Danmaku = {
      time: if progress_n >= 0.0 && progress_n <= 4294967295.0 {
        Some({ position_ms: progress_ms_valid.reinterpret_as_uint(), duration_ms: None, })
      } else {
        None
      },
      author: Some({
        id: Some(sender_identifier(sender_str, self.default_domain)),
      }),
      classification: Some({ tags, }),
      appearance: Some({
        placement: @common.mode_to_placement(final_mode),
        font: Some({
          size_px: Some(fontsize),
          color_argb: Some(color),
          opacity: None,
          gradient: None, bold: None,
        }),
      }),
      content: Some({ body: content_body, }),
      send_time,
    }
    let digest = @digest.semantic_digest(data)
    records.push({
      id: record_id,
      data: Some(data),
      content_digest: Some(digest),
    })
    // ---- 来源 ----
    let extensions : Array[@v3.ExtensionPayload] = []
    let mut _origin_pid = ""
    match extra_json {
      Some(e) =>
        extensions.push({
payload_type: "danuni.v2.extra",
data: utf8(e.stringify()),
        })
      None => ()
    }
    if attr_names.length() > 0 {
      extensions.push({
payload_type: "danuni.v2.attr",
data: utf8(json_string_array(attr_names)),
      })
    }
    match platform {
      Some(p) =>
        extensions.push({
payload_type: "danuni.v2.platform",
data: utf8(p),
        })
      None => ()
    }
    let semantic_fidelity = if losses.length() > losses_before {
      @v3.FIDELITY_PARTIAL
    } else {
      @v3.FIDELITY_EXACT_SEMANTIC
    }
    // 严格去重键必须用单条弹幕 ID（DMID）；SOID 是视频级共享标识，若用它做
    // platform_id，同一视频的所有弹幕会被 import_dedupe 塌成一条。
    // v1 无可靠 DMID 时 record_id 是 idp 生成的 UUID，同样可用；SOID 仍由
    // source_danmaku 保留，导出时据此还原。
    _origin_pid = record_id
    {
      let _eff_fid : @v3.FidelitySummary? = Some({
          byte_fidelity: @v3.FIDELITY_EXACT_BYTE,
          semantic_fidelity,
          note: None,
        }, // 原始文件以内嵌附件保留
      )
      let _default_fid : @v3.FidelitySummary? = match _eff_fid {
        Some(ff) if ff.semantic_fidelity == @v3.FIDELITY_EXACT_SEMANTIC && ff.note is None => Some(ff)
        _ => Some({ byte_fidelity: @v3.FIDELITY_EXACT_BYTE, semantic_fidelity: @v3.FIDELITY_EXACT_SEMANTIC, note: None })
      }
      let _meta_idx = @json_ext.intern_origin_meta(origin_metas, {
        platform: soid_domain,
        format: "danuni.v2.json",
        source_media: None,
        adapter_id: DANUNI_V2_JSON_ID,
        adapter_version: ADAPTER_VERSION,
        default_fidelity: _default_fid,
        extensions: [],
      })
      let _rec_fid = if _eff_fid == _default_fid { None } else { _eff_fid }
      origins.push({
        id: origin_id,
        meta_index: _meta_idx,
        source_danmaku: Some({ domain: soid_domain, id: soid_id, }),
        source_author: None,
        fidelity: _rec_fid,
        imported_at_ms: None,
        extensions: extensions,
        platform_id: _origin_pid,
      })
    }
    links.push({
      record_id,
      origins: [
        {
          origin_id,
          locator: Some({
            locator: @v3.RecordLocator_Locator::Ordinal(index.reinterpret_as_uint()),
          }),
          raw: None, // 记录级切片由文件级附件 + ordinal 定位
        },
      ],
    })
    match map.get("weight") {
      Some(@json.Json::Number(n, ..)) =>
        extensions.push({
payload_type: "danuni.v2.signals",
data: utf8(@json_ext.jobj([("weight", @json.Json::number(n))]).stringify()),
        })
      _ => ()
    }
    index += 1
  }
  @progress.finish_import_batch()
  {
    records,
    origins,
    origin_links: links,
    attachments: [
      { sha256: Bytes::from_array(@crypto.sha256(bytes)), data: bytes, },
    ],
    preservation: Some({ field_losses: losses, note: Some(notes.join("\n")), }),
    weight_signals: signals,
    relations: [],
    merge_groups: [],
    header: None,
    dedupe_report: None,
    origin_metas,
  }
}

///|
/// 字符串数组 → JSON 数组文本
fn json_string_array(items : Array[String]) -> String {
  let arr = []
  for n in items {
    arr.push(@json.Json::string(n))
  }
  @json.Json::array(arr).stringify()
}

///|
fn sender_identifier(
  sender_str : String,
  default_domain : String,
) -> @v3.Identifier {
  let (id, domain) = match @common.parse_uni_id(sender_str) {
    Some(pair) => pair
    None => (sender_str, default_domain)
  }
  { domain, id, }
}


///| 统一流式接口：所有 adapter 都以 parse_stream(self) 创建有状态会话。
pub impl @adapter_api.StreamParsable for DanuniV2JsonAdapter with fn new_stream(self) -> @adapter_api.ChunkAccumulatingStream {
  @adapter_api.ChunkAccumulatingStream::new(self)
}

///|
pub impl @adapter_api.DanmakuAdapter for DanuniV2JsonAdapter with fn import_bytes_with_config(
  self,
  bytes : Bytes,
  idp : &@identity.RecordIdProvider,
  config : Bytes,
) -> @v3.DanmakuBundle raise {
  let domain = @adapter_api.decode_default_domain_import_option(
    DANUNI_V2_JSON_ID,
    config,
  )
  let target : DanuniV2JsonAdapter = match domain {
    Some(d) => { default_domain: d }
    None => self
  }
  @adapter_api.DanmakuAdapter::import_bytes(target, bytes, idp)
}
