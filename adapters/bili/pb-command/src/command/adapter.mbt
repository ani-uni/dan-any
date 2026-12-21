// bili command（互动）弹幕适配器。
// 端点：api.bilibili.com/x/v2/dm/web/view（web）/ RPC DM/DmView（APP）→ DmWebViewReply.command_dms。
// 指令类型：#UP# UP主头像 / #LINK# 关联视频 / #ATTENTION# 引导关注 / #VOTE# 互动投票。
//
// 映射（v2 command-grpc.ts 语义对齐 + 指示词修正）：
// - content = command 正文，body Native + TAG_ADVANCED（v2 mode Ext 对齐；v2 额外写
//   attr=[Protect]/weight=11，v3 由 attr 位图与 WeightSignal 承载）
// - command 数据整条进扩展 payload_type="bili.command"（extra JSON 内嵌）
// - TargetRecord 关系（RELATION_INTERACTIVE）留给 Processing，不在 adapter 建
// - view 级元数据（special_dms BAS 专包 URL 等）进 payload_type="bili.view.meta"
// - ctime 为东八区字符串 "YYYY-MM-DD HH:mm:ss"，显式 +08:00 解析；缺失不伪造

///|
pub const BILI_PB_COMMAND_ID : String = "dan_any.adapter.bili-pb-command"

///|
const PB_COMMAND_ADAPTER_VERSION : String = "0.1.0"

///|
/// v2 command 弹幕权重投影常量（对齐 v2 command-grpc.ts weight=11）

///|
#derive(Eq)
pub struct BiliPbCommandAdapter {}

///|
pub fn BiliPbCommandAdapter::new() -> Self {
  BiliPbCommandAdapter::{ }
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
/// >2^53 的 Int64 走 Double 会丢失精度（官方 id 实测 42087546390839299），
/// 扩展载荷里一律以十进制字符串保留原值。
fn jnum64(n : Int64) -> @json.Json {
  @json.Json::string(n.to_string())
}

///|
fn ext(_platform : String, payload_type : String, data : String) -> @v3.ExtensionPayload {
  {payload_type,data: utf8(data), }
}

///|
/// CommandDm → JSON（extra 字符串尽量解析为对象内嵌）
fn command_to_json(c : @bilidm.CommandDm) -> @json.Json {
  let extra_jv : @json.Json = if c.extra == "" {
    @json.Json::string("")
  } else {
    let r : Result[@json.Json, Error] = try Ok(@json.parse(c.extra)) catch {
      _ => Ok(@json.Json::string(c.extra))
    }
    match r {
      Ok(v) => v
      Err(_) => @json.Json::string(c.extra)
    }
  }
  @json_ext.jobj([
    ("id", jnum64(c.id)),
    ("oid", jnum64(c.oid)),
    ("mid", jnum64(c.mid)),
    ("command", @json.Json::string(c.command)),
    ("content", @json.Json::string(c.content)),
    ("progress", jnum(c.progress)),
    ("ctime", @json.Json::string(c.ctime)),
    ("mtime", @json.Json::string(c.mtime)),
    ("extra", extra_jv),
    ("id_str", @json.Json::string(c.id_str)),
    ("type", jnum(c.type_)),
    ("auto_create", @json.Json::boolean(c.auto_create)),
    ("count_down", jnum(c.count_down)),
    ("attr", jnum(c.attr)),
  ])
}

///|
pub impl @adapter_api.DanmakuAdapter for BiliPbCommandAdapter with fn info(
  self,
) -> @adapter_api.AdapterInfo {
  ignore(self)
  {
    id: BILI_PB_COMMAND_ID,
    version: PB_COMMAND_ADAPTER_VERSION,
    platform: "bili", carrier: "pb", format_version: None, source: Some("command"),
  }
}

///|
/// 检测：DmWebViewReply 可解码且 command_dms/special_dms 非空
pub impl @adapter_api.DanmakuAdapter for BiliPbCommandAdapter with fn detect(
  self,
  bytes : Bytes,
) -> Bool {
  ignore(self)
  let r : Result[Bool, Error] = Ok(
    match @bilidm.DmWebViewReply::read(@lib.BytesReader::from_bytes(bytes)) {
      v => v.command_dms.length() > 0 || v.special_dms.length() > 0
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
pub impl @adapter_api.DanmakuAdapter for BiliPbCommandAdapter with fn import_bytes(
  self,
  bytes : Bytes,
  idp : &@identity.RecordIdProvider,
) -> @v3.DanmakuBundle raise {
  ignore(self)
  let view = @bilidm.DmWebViewReply::read(@lib.BytesReader::from_bytes(bytes))
  let records : Array[@v3.DanmakuRecord] = []
  let origins : Array[@v3.OriginRecord] = []
  let origin_metas : Array[@v3.OriginMeta] = []
  let links : Array[@v3.OriginLink] = []
  let signals : Array[@v3.WeightSignal] = []
  let losses : Array[@v3.FieldLoss] = []
  let notes : Array[String] = []
  notes.push("command ctime 为东八区墙钟字符串：显式 +08:00 解析为 UTC，秒级精度 nanos=0")
  notes.push("TargetRecord 交互关系（#LINK#/#VOTE# 目标）留给 Processing，不在 adapter 建")
  notes.push("special_dms（BAS/代码专包 URL）在 view.meta 扩展；专包本体请另行用 seg 适配器导入")
  // ---- view 级元数据扩展 ----
  let specials : Array[@json.Json] = []
  for s in view.special_dms {
    specials.push(@json.Json::string(s))
  }
  let view_meta_ext = ext(
    @sem.BILI_PLATFORM,
    "bili.view.meta",
    @json_ext.jobj([
      ("state", jnum(view.state)),
      ("count", @json.Json::string(view.count.to_string())),
      ("special_dms", @json.Json::array(specials)),
    ])
    .stringify(),
  )
  let mut index = 0
  let id_tracker = @identity.DigestOriginTracker::new()
  @progress.begin_import_batch(view.command_dms.length())
  for c in view.command_dms {
    @progress.report_advance()
    let tag = "[\{index}]"
    let losses_before = losses.length()
    // ---- 身份 ----
    let dmid_str = if c.id_str != "" {
      c.id_str
    } else if c.id != 0L {
      c.id.to_string()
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
    let position_ms : UInt32? = if c.progress < 0 {
      losses.push({ field_path: "\{tag}.progress", reason: "progress 为负，time 置空", })
      None
    } else {
      Some(c.progress.reinterpret_as_uint())
    }
    let send_time : @protobuf.Timestamp? = match @sem.parse_creator_ctime(c.ctime) {
      Some(ts) => Some(ts)
      None => {
        losses.push({
          field_path: "\{tag}.ctime",
          reason: "ctime 缺失或格式不符（期望 \"YYYY-MM-DD HH:mm:ss\" 东八区），不伪造 send_time",
        })
        None
      }
    }
    // ---- attr 位图 ----
    let bits = @attr.AttrBits::from_raw(c.attr)
    let tags = bits.to_v3_tags()
    if bits.has_unknown() {
      notes.push("\{tag} attr 含未命名置位（原始值已保留在 command 扩展）")
    }
    tags.push(@v3.Tag::TAG_ADVANCED)
    // ---- 语义体 ----
    let data : @v3.Danmaku = {
      time: match position_ms {
        Some(ms) => Some({ position_ms: ms, duration_ms: None, })
        None => None
      },
      author: if c.mid != 0L {
        Some({ id: Some({ domain: @sem.BILI_PLATFORM, id: c.mid.to_string(), }), })
      } else {
        None
      },
      classification: Some({ tags, }),
      appearance: Some({
        placement: @v3.PLACEMENT_UNSPECIFIED, // command 卡片位置由 extra 坐标表达
        font: Some({
          size_px: Some(25U),
          color_argb: Some(@sem.rgb_to_argb(16777215U)),
          opacity: None,
          gradient: None, bold: None,
        }),
      }),
      content: Some({ body: @v3.DanmakuContent_Body::Native(utf8(c.content)), }),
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
      media_id=c.oid.to_string(),
      danmaku_id=identity_dmid,
      author_id=c.mid.to_string(),
    )
    records.push({
      id: record_id,
      data: Some(data),
      content_digest: Some(content_digest),
    })
    // ---- 扩展 ----
    let extensions : Array[@v3.ExtensionPayload] = []
    let mut _origin_pid = ""
    extensions.push(
      ext(
        @sem.BILI_PLATFORM,
        "bili.command",
        command_to_json(c).stringify(),
      ),
    )
    if c.attr != 0 {
      extensions.push(
        ext(
          @sem.BILI_PLATFORM,
          "bili.attr",
          @json_ext.jobj([("attr", jnum(c.attr))]).stringify(),
        ),
      )
    }
    extensions.push(view_meta_ext)
    if has_reliable_dmid {
      _origin_pid = dmid_str
    }
    // ---- 来源 ----
    let semantic_fidelity = if losses.length() > losses_before {
      @v3.FIDELITY_PARTIAL
    } else {
      @v3.FIDELITY_EXACT_SEMANTIC
    }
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
        platform: @sem.BILI_PLATFORM,
        format: "bili.command",
        source_media: if c.oid != 0L {
        Some({ platform: @sem.BILI_PLATFORM, media_id: c.oid.to_string(), })
      } else {
        None
      },
        adapter_id: BILI_PB_COMMAND_ID,
        adapter_version: PB_COMMAND_ADAPTER_VERSION,
        default_fidelity: _default_fid,
        extensions: [],
      })
      let _rec_fid = if _eff_fid == _default_fid { None } else { _eff_fid }
      origins.push({
        id: origin_id,
        meta_index: _meta_idx,
        source_danmaku: if has_reliable_dmid {
        Some({ domain: @sem.BILI_PLATFORM, id: dmid_str })
      } else {
        None
      },
        source_author: if c.mid != 0L {
        Some({ domain: @sem.BILI_PLATFORM, id: c.mid.to_string(), })
      } else {
        None
      },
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


///| 统一流式接口：所有 adapter 都以 parse_stream(self) 创建有状态会话。
pub impl @adapter_api.StreamParsable for BiliPbCommandAdapter with fn new_stream(self) -> @adapter_api.ChunkAccumulatingStream {
  @adapter_api.ChunkAccumulatingStream::new(self)
}
