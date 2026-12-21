// DanUni v2 PB 适配器（danuni.danmaku.v1.ListDanResponse，格式契约见 v2 仓库）。
// 导入：binpb → DanmakuBundle（extra_v1 自动迁移）；导出：records → binpb。
// 保真：原始 binpb 字节内嵌附件（EXACT_BYTE）；extra JSON 原样进扩展载荷。

///|
pub const DANUNI_V2_PB_ID : String = "dan_any.adapter.danuni-v2-pb"

///|

///|
const PB_ADAPTER_VERSION : String = "0.1.0"

///|
#derive(Eq)
pub struct DanuniV2PbAdapter {
  default_domain : String
}

///|
pub fn DanuniV2PbAdapter::new() -> Self {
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
pub impl @adapter_api.DanmakuAdapter for DanuniV2PbAdapter with fn info(self) {
  ignore(self)
  {
    id: DANUNI_V2_PB_ID,
    version: PB_ADAPTER_VERSION,
    platform: "danuni", carrier: "binpb", format_version: Some("v2"), source: None,
  }
}

///|
/// 检测：尝试整体解码 ListDanResponse 成功即视为候选
pub impl @adapter_api.DanmakuAdapter for DanuniV2PbAdapter with fn detect(
  self,
  bytes : Bytes,
) -> Bool {
  ignore(self)
  let r : Result[Bool, Error] = Ok(
    match @danuniv1.ListDanResponse::read(@lib.BytesReader::from_bytes(bytes)) {
      // 生成的 PB reader 对空字节/无关字节也会成功返回默认值 → 必须要求正向证据
      r => r.danmakus.length() > 0
    },
  ) catch {
    _ => Ok(false)
  }
  match r {
    Ok(v) => v
    Err(_) => false
  }
}

///|
pub impl @adapter_api.DanmakuAdapter for DanuniV2PbAdapter with fn import_bytes(
  self,
  bytes : Bytes,
  idp : &@identity.RecordIdProvider,
) -> @v3.DanmakuBundle raise {
  let resp = @danuniv1.ListDanResponse::read(
    @lib.BytesReader::from_bytes(bytes),
  )
  let records : Array[@v3.DanmakuRecord] = []
  let origins : Array[@v3.OriginRecord] = []
  let origin_metas : Array[@v3.OriginMeta] = []
  let links : Array[@v3.OriginLink] = []
  let signals : Array[@v3.WeightSignal] = []
  let losses : Array[@v3.FieldLoss] = []
  let notes : Array[String] = []
  // v1 检测（v2 DanuniPbAdapter）：任一条目携带 extra_v1
  let is_v1 = resp.danmakus.iter().any(d => d.extra_v1 is Some(_))
  if is_v1 {
    notes.push(
      "检测到 DanUni v1 特征（extra_v1）：DMID 重新生成，extra 迁移",
    )
  }
  let mut index = 0
  @progress.begin_import_batch(resp.danmakus.length())
  for d in resp.danmakus {
    @progress.report_advance()
    let losses_before = losses.length()
    // ---- 枚举数值（PB Mode/Pool 与 JSON 数字编码同映射）----
    let mode = d.mode.to_enum().0.reinterpret_as_int()
    let pool = d.pool.to_enum().0.reinterpret_as_int()
    let attr_names = d.attr
    let fontsize = d.fontsize.reinterpret_as_uint()
    let color = d.color.reinterpret_as_uint()
    let content = d.content
    let soid_str = if d.soid.is_empty() {
      "anonymous@\{self.default_domain}"
    } else {
      d.soid
    }
    let sender_str = if d.sender_id.is_empty() {
      "anonymous@\{self.default_domain}"
    } else {
      d.sender_id
    }
    // extra：优先 v2 extra；extra_v1 → 迁移
    let mut extra_json : @json.Json? = None
    match d.extra {
      Some(s) =>
        match @json.parse(s) {
          parsed => extra_json = Some(parsed)
        }
      None => ()
    }
    match d.extra_v1 {
      Some(s) =>
        match @json.parse(s) {
          @json.Json::Object(m) => {
            // migrateToV2Extra：bili.dmid/mid 数字 → 字符串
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
              field_path: "[\{index}].extra_v1",
              reason: "extra_v1 解析失败，已丢弃",
            })
        }
      None => ()
    }
    // modeExtCheck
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
    let record_id = if is_v1 || d.dmid.is_empty() {
      idp.new_record_id()
    } else {
      d.dmid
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
    let data : @v3.Danmaku = {
      time: Some({ position_ms: d.progress.reinterpret_as_uint(), duration_ms: None, }),
      author: Some({
        id: Some(json_identifier(sender_str, self.default_domain)),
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
      send_time: d.ctime, // PB 直接携带 Timestamp，无损
    }
    records.push({
      id: record_id,
      data: Some(data),
      content_digest: Some(@digest.semantic_digest(data)),
    })
    // ---- 来源与扩展 ----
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
      let attr_arr = []
      for n in attr_names {
        attr_arr.push(@json.Json::string(n))
      }
      extensions.push({
payload_type: "danuni.v2.attr",
data: utf8(@json.Json::array(attr_arr).stringify()),
      })
    }
    match d.platform {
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
      })
      let _default_fid : @v3.FidelitySummary? = match _eff_fid {
        Some(ff) if ff.semantic_fidelity == @v3.FIDELITY_EXACT_SEMANTIC && ff.note is None => Some(ff)
        _ => Some({ byte_fidelity: @v3.FIDELITY_EXACT_BYTE, semantic_fidelity: @v3.FIDELITY_EXACT_SEMANTIC, note: None })
      }
      let _meta_idx = @json_ext.intern_origin_meta(origin_metas, {
        platform: soid_domain,
        format: "danuni.v2.binpb",
        source_media: None,
        adapter_id: DANUNI_V2_PB_ID,
        adapter_version: PB_ADAPTER_VERSION,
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
fn json_identifier(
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
pub impl @adapter_api.StreamParsable for DanuniV2PbAdapter with fn new_stream(self) -> @adapter_api.ChunkAccumulatingStream {
  @adapter_api.ChunkAccumulatingStream::new(self)
}

///|
pub impl @adapter_api.DanmakuAdapter for DanuniV2PbAdapter with fn import_bytes_with_config(
  self,
  bytes : Bytes,
  idp : &@identity.RecordIdProvider,
  config : Bytes,
) -> @v3.DanmakuBundle raise {
  let domain = @adapter_api.decode_default_domain_import_option(
    DANUNI_V2_PB_ID,
    config,
  )
  let target : DanuniV2PbAdapter = match domain {
    Some(d) => { default_domain: d }
    None => self
  }
  @adapter_api.DanmakuAdapter::import_bytes(target, bytes, idp)
}
