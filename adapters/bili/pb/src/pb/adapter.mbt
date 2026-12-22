// bili PB 分段弹幕适配器（DmSegMobileReply：普通弹幕 + mode 7/8/9 高级/代码/BAS + BAS 专包）。
// 端点：api.bilibili.com/x/v2/dm/web/seg.so（wbi 版 /x/v2/dm/wbi/web/seg.so；
// APP /x/v2/dm/list/seg.so；历史 /x/v2/dm/web/history/seg.so；BAS 专包同构）。
//
// 保真：原始响应字节整块内嵌附件（EXACT_BYTE，runtime 丢弃的未知字段由 Raw 兜底）；
// mode/pool/attr 原始值进扩展载荷（EXACT_SEMANTIC）；Reply 级元数据进 bili.seg.meta。

///|
pub const BILI_PB_ID : String = "dan_any.adapter.bili-pb"

///|
const PB_ADAPTER_VERSION : String = "0.1.0"

///|
/// bili PB 分段弹幕适配器
#derive(Eq)
pub struct BiliPbAdapter {}

///|
pub fn BiliPbAdapter::new() -> Self {
  BiliPbAdapter::{ }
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
fn jnum(n : Int) -> @json.Json {
  @json.Json::number(n.to_double())
}

///|
fn jnum64(n : Int64) -> @json.Json {
  @json.Json::number(n.to_double())
}

///|
fn ext(_platform : String, payload_type : String, data : String) -> @v3.ExtensionPayload {
  {payload_type,data: utf8(data), }
}

///|
pub impl @adapter_api.DanmakuAdapter for BiliPbAdapter with fn info(
  self,
) -> @adapter_api.AdapterInfo {
  ignore(self)
  { id: BILI_PB_ID, version: PB_ADAPTER_VERSION, platform: "bili", carrier: "pb", format_version: None, source: None, }
}

///|
/// 检测：DmSegMobileReply 可解码且 elems 非空（提示性；command/view 响应 elems 为空）
pub impl @adapter_api.DanmakuAdapter for BiliPbAdapter with fn detect(
  self,
  bytes : Bytes,
) -> Bool {
  ignore(self)
  let r : Result[Bool, Error] = Ok(
    match @bilidm.DmSegMobileReply::read(@lib.BytesReader::from_bytes(bytes)) {
      reply => reply.elems.length() > 0 || reply.state != 0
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
pub impl @adapter_api.DanmakuAdapter for BiliPbAdapter with fn import_bytes(
  self,
  bytes : Bytes,
  idp : &@identity.RecordIdProvider,
) -> @v3.DanmakuBundle raise {
  ignore(self)
  let reply = @bilidm.DmSegMobileReply::read(@lib.BytesReader::from_bytes(bytes))
  let records : Array[@v3.DanmakuRecord] = []
  let origins : Array[@v3.OriginRecord] = []
  let origin_metas : Array[@v3.OriginMeta] = []
  let links : Array[@v3.OriginLink] = []
  let signals : Array[@v3.WeightSignal] = []
  let losses : Array[@v3.FieldLoss] = []
  let notes : Array[String] = []
  notes.push("bili PB 发送时间 ctime 为秒级源：send_time 归一 nanos=0")
  notes.push("proto3 runtime 丢弃未知字段——原始响应字节已整块内嵌附件兜底（EXACT_BYTE）")
  notes.push("like_count(field 15) 为 APP 端读法；web 播放器实际走 x/v2/dm/thumbup API")
  match reply.dan_any_client {
    Some(v) if v != "" =>
      notes.push("检测到 dan_any 产物标记（dan_any_client）：\{v}")
    _ => ()
  }
  // ---- Reply 级元数据扩展（批内共享同一份内容）----
  let meta_fields : Array[(String, @json.Json)] = [("state", jnum(reply.state))]
  if reply.segment_rules.length() > 0 {
    let rules : Array[@json.Json] = []
    for r in reply.segment_rules {
      rules.push(jnum64(r))
    }
    meta_fields.push(("segment_rules", @json.Json::array(rules)))
  }
  if reply.colorful_src.length() > 0 {
    let srcs : Array[@json.Json] = []
    for c in reply.colorful_src {
      srcs.push(
        @json_ext.jobj([
          ("type", jnum(c.type_.to_enum().0.reinterpret_as_int())),
          ("src", @json.Json::string(c.src)),
        ]),
      )
    }
    meta_fields.push(("colorful_src", @json.Json::array(srcs)))
  }
  let seg_meta_ext = ext(
    @sem.BILI_PLATFORM,
    "bili.seg.meta",
    @json_ext.jobj(meta_fields).stringify(),
  )
  let source_media : @v3.MediaIdentifier? = {
    // oid 以首个 elem 为准（分片内同 oid；跨片导入应分批）
    let mut oid = 0L
    @progress.begin_import_batch(reply.elems.length())
    for e in reply.elems {
      @progress.report_advance()
      if oid == 0L && e.oid != 0L {
        oid = e.oid
      }
    }
    @progress.finish_import_batch()
    if oid != 0L {
      Some({ platform: @sem.BILI_PLATFORM, media_id: oid.to_string(), })
    } else {
      None
    }
  }
  let mut index = 0
  let id_tracker = @identity.DigestOriginTracker::new()
  let default_fid : @v3.FidelitySummary? = Some({
    byte_fidelity: @v3.FIDELITY_EXACT_BYTE,
    semantic_fidelity: @v3.FIDELITY_EXACT_SEMANTIC,
    note: None,
  })
  let mut shared_meta_idx : UInt? = None
  let default_origin_mode_ext : @v3.ExtensionPayload = {
    payload_type: "bili.origin_mode",
    data: b"{\"mode\":1,\"pool\":0}",
  }
  for e in reply.elems {
    let tag = "[\{index}]"
    let losses_before = losses.length()
    // ---- 反向转换器：dan-any 私有扩展处理 ----
    if @dan_any.check_pb_lossy_flag(e.dan_any_lossy) {
      raise @adapter_api.AdapterError::LossyReimportRejected(
        "PB \{tag} 有损转换产物不允许反向还原（dmid=\{e.id_str}）",
      )
    }
    match e.dan_any_ext {
      Some(bytes) =>
        match @sem.decode_dan_any_bytes(bytes) {
          @sem.DanAnyDecodeResult::Restored(restored) => {
            // 无损还原：内嵌记录为权威；行字段供来源定位
            records.push(restored)
            let extensions : Array[@v3.ExtensionPayload] = []
            extensions.push(
              if e.mode == 1 && e.pool == 0 {
                default_origin_mode_ext
              } else {
                ext(
                  @sem.BILI_PLATFORM,
                  "bili.origin_mode",
                  "{\"mode\":\{e.mode},\"pool\":\{e.pool}}",
                )
              },
            )
            if e.attr != 0 {
              extensions.push(
                ext(
                  @sem.BILI_PLATFORM,
                  "bili.attr",
                  "{\"attr\":\{e.attr}}",
                ),
              )
            }
            if e.weight > 0 {
              extensions.push(ext(
                @sem.BILI_PLATFORM,
                @sem.BILI_EXT_SIGNALS,
                @json_ext.jobj([("weight", jnum(e.weight))]).stringify(),
              ))
            }
            let restored_media_id : String = match source_media {
              Some(m) => m.media_id
              None => ""
            }
            let _restored_meta_idx = @json_ext.intern_origin_meta(origin_metas, {
              platform: @sem.BILI_PLATFORM,
              format: "bili.pb",
              source_media: if restored_media_id != "" { Some({ platform: @sem.BILI_PLATFORM, media_id: restored_media_id }) } else { None },
              adapter_id: BILI_PB_ID,
              adapter_version: PB_ADAPTER_VERSION,
              default_fidelity: None,
              extensions: [seg_meta_ext],
            })
            let (origin, link) = @dan_any.build_restored_origin(
              platform=@sem.BILI_PLATFORM,
              format="bili.pb",
              adapter_id=BILI_PB_ID,
              adapter_version=PB_ADAPTER_VERSION,
              restored~,
              media_id=restored_media_id,
              ordinal=index,
              extra_extensions=extensions,
              meta_index=_restored_meta_idx,
            )
            origins.push(origin)
            links.push(link)
            index += 1
            continue
          }
          @sem.DanAnyDecodeResult::Invalid(reason) =>
            raise @adapter_api.AdapterError::MalformedInput("PB \{tag} \{reason}")
          _ => () // Empty / lossy 位并存畸形：按原生行继续（防御）
        }
      None => ()
    }
    // ---- 身份 ----
    // id_str 为空时回退数字 id；两者都为空才交由 Provider 生成（避免 id=0 时记录 id 变 "0"）
    let dmid_str = if e.id_str != "" {
      e.id_str
    } else if e.id != 0L {
      e.id.to_string()
    } else {
      ""
    }
    let has_reliable_dmid = dmid_str != "" && dmid_str != "0"
    let record_id = if has_reliable_dmid {
      dmid_str
    } else {
      idp.new_record_id()
    }
    // ---- 时间 ----
    let position_ms : UInt32? = if e.progress < 0 {
      losses.push({ field_path: "\{tag}.progress", reason: "progress 为负，time 置空", })
      None
    } else if e.progress > 2147483647 {
      raise @adapter_api.AdapterError::UnsupportedFeature(
        "\{tag}.progress 超出 uint32 范围（计划 §5.2 显式报错）",
      )
    } else {
      Some(e.progress.reinterpret_as_uint())
    }
    let send_time : @protobuf.Timestamp? = if e.ctime != 0L {
      Some(@sem.ts_from_seconds(e.ctime))
    } else {
      losses.push({ field_path: "\{tag}.ctime", reason: "ctime 缺失，不伪造 send_time", })
      None
    }
    // ---- mode / pool ----
    let mode = e.mode
    let is_advanced = mode == 7 || mode == 8 || mode == 9
    let tags = @sem.pool_to_tags(e.pool)
    if e.pool < 0 || e.pool > 3 {
      losses.push({
        field_path: "\{tag}.pool",
        reason: "非标 pool=\{e.pool}（无 tag 投影），原始值保留在 origin_mode 扩展",
      })
    }
    // ---- attr（三段规则：标准投影 + 原始值进扩展）----
    let bits = @attr.AttrBits::from_raw(e.attr)
    for t in bits.to_v3_tags() {
      tags.push(t)
    }
    if bits.has_unknown() {
      notes.push(
        "\{tag} attr 含未命名置位 bit \{bits.unknown_bits.map(fn(b) { b.to_string() }).join(",")}（原始值已完整保留）",
      )
    }
    // ---- 语义体 ----
    let content_body : @v3.DanmakuContent_Body = if is_advanced {
      tags.push(@v3.Tag::TAG_ADVANCED)
      @v3.DanmakuContent_Body::Native(utf8(e.content))
    } else {
      if mode >= 1 && mode <= 6 {
        @v3.DanmakuContent_Body::Text(e.content)
      } else {
        losses.push({
          field_path: "\{tag}.mode",
          reason: "未知 mode=\{mode}，按滚动弹幕处理",
        })
        @v3.DanmakuContent_Body::Text(e.content)
      }
    }
    let data : @v3.Danmaku = {
      time: match position_ms {
        Some(ms) => Some({ position_ms: ms, duration_ms: None, })
        None => None
      },
      author: if e.mid_hash != "" {
        Some({ id: Some({ domain: @sem.BILI_PLATFORM, id: e.mid_hash, }), })
      } else {
        None
      },
      classification: Some({ tags, }),
      appearance: Some({
        placement: @sem.mode_to_placement(mode),
        font: Some({
          size_px: Some(e.fontsize.reinterpret_as_uint()),
          color_argb: Some(@sem.rgb_to_argb(e.color)),
          opacity: None,
          gradient: None, bold: None,
        }),
      }),
      content: Some({ body: content_body, }),
      send_time,
    }
    let content_digest = @digest.semantic_digest(data)
    let identity_dmid = if has_reliable_dmid {
      dmid_str
    } else {
      id_tracker.next_fallback_danmaku_id(content_digest)
    }
    let origin_id = @identity.origin_id_v1(
      @sem.BILI_PLATFORM,
      media_id=identity_dmid,
      author_id=e.mid_hash,
    )
    records.push({
      id: record_id,
      data: Some(data),
      content_digest: Some(content_digest),
    })
    // ---- 扩展载荷 ----
    let extensions : Array[@v3.ExtensionPayload] = []
    let mut _origin_pid = ""
    extensions.push(
      if e.mode == 1 && e.pool == 0 {
        default_origin_mode_ext
      } else {
        ext(
          @sem.BILI_PLATFORM,
          "bili.origin_mode",
          "{\"mode\":\{e.mode},\"pool\":\{e.pool}}",
        )
      },
    )
    if e.attr != 0 {
      extensions.push(
        ext(
          @sem.BILI_PLATFORM,
          "bili.attr",
          "{\"attr\":\{e.attr}}",
        ),
      )
    }
    let elem_fields : Array[(String, @json.Json)] = []
    if e.like_count != 0L {
      elem_fields.push(("like_count", jnum64(e.like_count)))
    }
    if e.action != "" {
      elem_fields.push(("action", @json.Json::string(e.action)))
    }
    if e.animation != "" {
      elem_fields.push(("animation", @json.Json::string(e.animation)))
    }
    if e.extra != "" {
      elem_fields.push(("extra", @json.Json::string(e.extra)))
    }
    if e.type_ != 0 {
      elem_fields.push(("type", jnum(e.type_)))
    }
    if e.dm_from.to_enum().0.reinterpret_as_int() != 0 {
      elem_fields.push(("dm_from", jnum(e.dm_from.to_enum().0.reinterpret_as_int())))
    }
    if elem_fields.length() > 0 {
      extensions.push(
        ext(@sem.BILI_PLATFORM, "bili.elem", @json_ext.jobj(elem_fields).stringify()),
      )
    }
    if has_reliable_dmid {
      _origin_pid = dmid_str
    }
    // ---- 来源 ----
    let semantic_fidelity = if losses.length() > losses_before {
      @v3.FIDELITY_PARTIAL
    } else {
      @v3.FIDELITY_EXACT_SEMANTIC
    }
    let _meta_idx = match shared_meta_idx {
      Some(idx) => idx
      None => {
        let idx = @json_ext.intern_origin_meta(origin_metas, {
          platform: @sem.BILI_PLATFORM,
          format: "bili.pb",
          source_media: source_media,
          adapter_id: BILI_PB_ID,
          adapter_version: PB_ADAPTER_VERSION,
          default_fidelity: default_fid,
          extensions: [seg_meta_ext],
        })
        shared_meta_idx = Some(idx)
        idx
      }
    }
    let _rec_fid : @v3.FidelitySummary? = if semantic_fidelity == @v3.FIDELITY_EXACT_SEMANTIC {
      None
    } else {
      Some({
        byte_fidelity: @v3.FIDELITY_EXACT_BYTE,
        semantic_fidelity,
        note: None,
      })
    }
    origins.push({
      id: origin_id,
      meta_index: _meta_idx,
      source_danmaku: if has_reliable_dmid {
        Some({ domain: @sem.BILI_PLATFORM, id: dmid_str })
      } else {
        None
      },
      source_author: if e.mid_hash != "" {
        Some({ domain: @sem.BILI_PLATFORM, id: e.mid_hash, })
      } else {
        None
      },
      fidelity: _rec_fid,
      imported_at_ms: None,
      extensions: extensions,
      platform_id: _origin_pid,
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
    weight_signals: signals,
    relations: [],
    merge_groups: [],
    header: None,
    dedupe_report: None,
    origin_metas,
  }
}


///| 统一流式接口：所有 adapter 都以 parse_stream(self) 创建有状态会话。
pub impl @adapter_api.StreamParsable for BiliPbAdapter with fn new_stream(self) -> @adapter_api.ChunkAccumulatingStream {
  @adapter_api.ChunkAccumulatingStream::new(self)
}
