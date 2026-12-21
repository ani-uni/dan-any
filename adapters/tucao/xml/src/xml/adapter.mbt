// tucao 弹幕 XML 适配器（映射规范见 adapters/tucao/common/src/sem/sem.mbt 头注释）。
//
// 输入：`GET /index.php?m=mukio&c=index&a=init&playerID=...` 的 XML 响应
//   `<?xml version="1.0" encoding="utf-8"?><i><d p='秒,mode,字号,颜色,发送秒'>正文</d>\n...</i>`
//
// 保真：
// - 原始字节整块内嵌 BlobAttachment（EXACT_BYTE）；每条 <d> 用 ByteRange 定位。
// - p 原串进 tucao.raw（导出原生回放）；文档级 playerID/条数进 tucao.doc。
// - 标准语义：时间 / mode→placement / 字号 / 颜色 / 发送时间 / 正文。
// - 格式无 ID / 作者 / 点赞 / 透明度：record.id 由 Provider 生成，不伪造作者与 weight。
// - 空正文跳过（官网前端跳过空 innerText，validate_record 拒绝 EMPTY_TEXT）→ FieldLoss。
// - 非法字段不伪造：置空 + FieldLoss + 记录级 semantic PARTIAL。
//
// 反向转换器导入语义（对齐 §22/§23/§27）：
// - <d dan_any="lossy"> → AdapterError::LossyReimportRejected
// - <d dan_any=HEX>（content_digest 复核通过）→ 无损还原；p 仍作来源定位
// - 无 dan_any 属性 → 原生路径

///|
pub const TUCAO_XML_ID : String = "dan_any.adapter.tucao-xml"

///|
const XML_FORMAT : String = "tucao.xml"

///|
const XML_ADAPTER_VERSION : String = "0.1.0"

///|
/// tucao 弹幕 XML 适配器
#derive(Eq)
pub struct TucaoXmlAdapter {
  /// 播放器弹幕池标识（playerID，如 "11-4037020-1-0"）。
  /// XML 本身不含媒体编号，由调用方注入；缺省时 source_media 为空。
  player_id : String
}

///|
pub fn TucaoXmlAdapter::new() -> Self {
  { player_id: "", }
}

///|
pub fn TucaoXmlAdapter::with_player_id(player_id : String) -> Self {
  { player_id, }
}

///|
/// JSON 数字字段
fn jnum(n : Int32) -> @json.Json {
  @json.Json::number(n.to_double())
}

///|
/// 扩展载荷构建
fn ext(
  _platform : String,
  payload_type : String,
  data : String,
) -> @v3.ExtensionPayload {
  {payload_type,data: @utf8.encode(data), }
}

///|
/// 元信息
pub impl @adapter_api.DanmakuAdapter for TucaoXmlAdapter with fn info(self) -> @adapter_api.AdapterInfo {
  ignore(self)
  { id: TUCAO_XML_ID, version: XML_ADAPTER_VERSION, platform: "tucao", carrier: "xml", format_version: None, source: None, }
}

///|
/// 检测：<i> 根 + <d> 元素，且不是 bilibili 的带头部 XML（提示性）
pub impl @adapter_api.DanmakuAdapter for TucaoXmlAdapter with fn detect(
  self,
  bytes : Bytes,
) -> Bool {
  ignore(self)
  let r : Result[Bool, Error] = try {
    let text = @utf8.decode(bytes.clamped_view())
    Ok(
      text.contains("<i>") &&
      (
        text.contains("<d ") ||
        text.contains("<d>") ||
        text.contains("<d\n") ||
        text.contains("<i></i>") ||
        text.contains("<i/>") ||
        text.contains("<i />")
      ) &&
      !text.contains("<chatserver>") &&
      !text.contains("<chatid>"),
    )
  } catch {
    _ => Ok(false)
  }
  match r {
    Ok(v) => v
    Err(_) => false
  }
}

///|
/// 文档级扩展数据（批内各记录共享）
fn doc_ext_data(player_id : String, raw_count : Int32) -> String {
  @json_ext.jobj([
    ("player_id", @json.Json::string(player_id)),
    ("raw_count", jnum(raw_count)),
  ]).stringify()
}

///|
/// 跨生态 mode 说明汇总（用于批级 note；不改变逐条语义）
fn cross_mode_summary(modes : Map[Int32, Int32]) -> String {
  let parts : Array[String] = []
  for mode in [0, 2, 3, 4, 5, 6, 7] {
    match modes.get(mode) {
      Some(n) =>
        if n > 0 {
          match @sem.mode_cross_ecosystem_note(mode) {
            Some(reason) => parts.push("mode=\{mode}×\{n}：\{reason}")
            None => ()
          }
        }
      None => ()
    }
  }
  parts.join("；")
}

///|
pub impl @adapter_api.DanmakuAdapter for TucaoXmlAdapter with fn import_bytes(
  self,
  bytes : Bytes,
  idp : &@identity.RecordIdProvider,
) -> @v3.DanmakuBundle raise {
  let doc = parse_tucao_xml(bytes)
  let records : Array[@v3.DanmakuRecord] = []
  let origins : Array[@v3.OriginRecord] = []
  let origin_metas : Array[@v3.OriginMeta] = []
  let links : Array[@v3.OriginLink] = []
  let losses : Array[@v3.FieldLoss] = []
  let notes : Array[String] = []
  notes.push(
    "XML p 恒 5 段：秒出现时间,mode,字号,十进制 RGB,Unix 发送秒（2026-11-30 实测 4546/4546）",
  )
  notes.push(
    "mode 双口径：官网 Web 1/2/3=滚动/顶/底；官方 App 1/4/5/6/7=滚动/底/顶/L2R/特殊；" +
    "本适配器取并集，原始 p 原样进 tucao.raw",
  )
  notes.push(
    "格式无单条 ID / 作者 ID / 点赞：record.id 由 Provider 生成，不伪造 author 与 WeightSignal",
  )
  if doc.repair_note != "" {
    notes.push(
      "XML 词法归一化：\{doc.repair_note}（原始字节仍由 EXACT_BYTE 附件完整保留）",
    )
  }
  match doc.client_tag {
    Some(tag) =>
      notes.push(
        "检测到 dan_any 产物标记：client=\{tag.client} impl=\{tag.impl_} version=\{tag.version} transformer=\{tag.transformer} \{tag.transformer_version}",
      )
    None => ()
  }
  let media_id = self.player_id
  let source_media : @v3.MediaIdentifier? = if media_id == "" {
    None
  } else {
    Some({ platform: @sem.TUCAO_PLATFORM, media_id, })
  }
  let doc_ext = doc_ext_data(media_id, doc.danmakus.length())
  let mode_counts : Map[Int32, Int32] = Map([])
  let origin_tracker = @identity.DigestOriginTracker::new()
  let mut index = 0
  @progress.begin_import_batch(doc.danmakus.length())
  for d in doc.danmakus {
    @progress.report_advance()
    let tag = "[\{index}]"
    let losses_before = losses.length()
    match @sem.decode_dan_any(d.dan_any) {
      @sem.DanAnyDecodeResult::Lossy =>
        raise @adapter_api.AdapterError::LossyReimportRejected(
          "XML \{tag} 有损转换产物不允许反向还原",
        )
      @sem.DanAnyDecodeResult::Invalid(reason) =>
        raise @adapter_api.AdapterError::MalformedInput("XML \{tag} \{reason}")
      @sem.DanAnyDecodeResult::Restored(restored) => {
        // 无损还原：内嵌记录为权威；p 只作来源定位
        records.push(restored)
        let extensions : Array[@v3.ExtensionPayload] = []
        extensions.push(
          ext(
            @sem.TUCAO_PLATFORM,
            @sem.TUCAO_EXT_RAW,
            @json_ext.jobj([("p", @json.Json::string(d.p))]).stringify(),
          ),
        )
        extensions.push(ext(@sem.TUCAO_PLATFORM, @sem.TUCAO_EXT_DOC, doc_ext))
        let _restored_meta_idx = @json_ext.intern_origin_meta(origin_metas, {
          platform: @sem.TUCAO_PLATFORM,
          format: XML_FORMAT,
          source_media: if media_id != "" { Some({ platform: @sem.TUCAO_PLATFORM, media_id: media_id }) } else { None },
          adapter_id: TUCAO_XML_ID,
          adapter_version: XML_ADAPTER_VERSION,
          default_fidelity: None,
          extensions: [],
        })
        let (origin, link) = @dan_any.build_restored_origin(
          platform=@sem.TUCAO_PLATFORM,
          format=XML_FORMAT,
          adapter_id=TUCAO_XML_ID,
          adapter_version=XML_ADAPTER_VERSION,
          restored~,
          media_id=media_id,
          locator=Some({
            locator: @v3.RecordLocator_Locator::ByteRange({
              offset: d.byte_offset.to_uint64(),
              length: d.byte_length.to_uint64(),
            }),
          }),
          extra_extensions=extensions,
          meta_index=_restored_meta_idx,
        )
        origins.push(origin)
        links.push(link)
        index += 1
        continue
      }
      @sem.DanAnyDecodeResult::Empty => ()
    }
    // ---- 空正文：跳过（官网前端与 validate_record 一致拒绝）----
    if d.text.trim() == "" {
      losses.push({
        field_path: "\{tag}.text",
        reason: "空正文：官网前端跳过空 innerText，validate_record 拒绝空文本；原始字节由附件保留",
      })
      index += 1
      continue
    }
    let (pp, extra) = split_tucao_p(d.p)
    if extra.length() > 0 {
      notes.push(
        "XML \{tag} p 有 \{extra.length()} 个额外段（>5），原值保留在 tucao.raw",
      )
    }
    // ---- 时间 ----
    let position_ms : UInt32? = match @sem.parse_decimal_seconds_ms(pp.time_s) {
      Some(ms) => Some(ms)
      None => {
        losses.push({
          field_path: "\{tag}.p[0]",
          reason: "出现时间缺失或非法，time 置空",
        })
        None
      }
    }
    // ---- mode ----
    let mode : Int32 = match @json_ext.parse_int64_str(pp.mode_s) {
      Some(m) if m >= -2147483648L && m <= 2147483647L => m.to_int()
      _ => {
        losses.push({
          field_path: "\{tag}.p[1]",
          reason: "mode 缺失或非法，按 1（滚动）处理",
        })
        1
      }
    }
    let known_mode = mode >= 0 && mode <= 7
    if !known_mode {
      losses.push({
        field_path: "\{tag}.p[1]",
        reason: "未知 mode=\{mode}，按滚动处理（原始值保留在 tucao.raw）",
      })
    }
    mode_counts[mode] = match mode_counts.get(mode) {
      Some(n) => n + 1
      None => 1
    }
    // ---- 字号 ----
    let size_px : UInt32? = match @json_ext.parse_int64_str(pp.size_s) {
      Some(v) if v > 0L && v <= 4294967295L => Some(v.to_uint())
      _ => {
        losses.push({
          field_path: "\{tag}.p[2]",
          reason: "字号缺失/非正/越界，size_px 置空",
        })
        None
      }
    }
    // ---- 颜色 ----
    let color_rgb : UInt32? = match @sem.parse_rgb_decimal(pp.color_s) {
      Some(v) => Some(v)
      None => {
        losses.push({
          field_path: "\{tag}.p[3]",
          reason: "颜色缺失/非十进制/超出 0xFFFFFF，color_argb 置空",
        })
        None
      }
    }
    // ---- 发送时间（Unix 秒）----
    let send_time : @protobuf.Timestamp? = match
      @json_ext.parse_int64_str(pp.addtime_s) {
      Some(sec) if sec > 0L => Some(@sem.ts_from_seconds(sec))
      _ => {
        losses.push({
          field_path: "\{tag}.p[4]",
          reason: "发送时间缺失/为 0/非法，不伪造 send_time",
        })
        None
      }
    }
    // ---- 身份 ----
    let record_id = idp.new_record_id()
    // ---- 语义体 ----
    let tags : Array[@v3.Tag] = []
    let content_body : @v3.DanmakuContent_Body = if mode == 7 {
      tags.push(@v3.Tag::TAG_ADVANCED)
      @v3.DanmakuContent_Body::Native(@utf8.encode(d.text))
    } else {
      @v3.DanmakuContent_Body::Text(d.text)
    }
    let data : @v3.Danmaku = {
      time: match position_ms {
        Some(ms) => Some({ position_ms: ms, duration_ms: None, })
        None => None
      },
      author: None,
      classification: Some({ tags, }),
      appearance: Some({
        placement: @sem.mode_to_placement(mode),
        font: Some({
          size_px,
          color_argb: match color_rgb {
            Some(rgb) => Some(@sem.rgb_to_argb(rgb))
            None => None
          },
          opacity: None,
          bold: None,
          gradient: None,
        }),
      }),
      content: Some({ body: content_body, }),
      send_time,
    }
    let content_digest = @digest.semantic_digest(data)
    let origin_id = @identity.origin_id_v1(
      @sem.TUCAO_PLATFORM,
      media_id~,
      danmaku_id=origin_tracker.next_fallback_danmaku_id(content_digest),
      author_id="",
    )
    records.push({
      id: record_id,
      data: Some(data),
      content_digest: Some(content_digest),
    })
    // ---- 扩展 ----
    let extensions : Array[@v3.ExtensionPayload] = []
    extensions.push(
      ext(
        @sem.TUCAO_PLATFORM,
        @sem.TUCAO_EXT_RAW,
        @json_ext.jobj([("p", @json.Json::string(d.p))]).stringify(),
      ),
    )
    extensions.push(ext(@sem.TUCAO_PLATFORM, @sem.TUCAO_EXT_DOC, doc_ext))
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
        platform: @sem.TUCAO_PLATFORM,
        format: XML_FORMAT,
        source_media: source_media,
        adapter_id: TUCAO_XML_ID,
        adapter_version: XML_ADAPTER_VERSION,
        default_fidelity: _default_fid,
        extensions: [],
      })
      let _rec_fid = if _eff_fid == _default_fid { None } else { _eff_fid }
      origins.push({
        id: origin_id,
        meta_index: _meta_idx,
        source_danmaku: None,
        source_author: None,
        fidelity: _rec_fid,
        imported_at_ms: None,
        extensions: extensions,
        platform_id: "",
      })
    }
    links.push({
      record_id,
      origins: [
        {
          origin_id,
          locator: Some({
            locator: @v3.RecordLocator_Locator::ByteRange({
              offset: d.byte_offset.to_uint64(),
              length: d.byte_length.to_uint64(),
            }),
          }),
          raw: None,
        },
      ],
    })
    index += 1
  }
  @progress.finish_import_batch()
  let cross = cross_mode_summary(mode_counts)
  if cross != "" {
    notes.push("跨生态 mode 解释：\{cross}")
  }
  {
    records,
    origins,
    origin_links: links,
    attachments: [
      { sha256: Bytes::from_array(@crypto.sha256(bytes)), data: bytes, },
    ],
    header: None,
    preservation: Some({ field_losses: losses, note: Some(notes.join("\n")), }),
    weight_signals: [],
    relations: [],
    merge_groups: [],
    dedupe_report: None,
    origin_metas,
  }
}


///| 统一流式接口：所有 adapter 都以 parse_stream(self) 创建有状态会话。
pub impl @adapter_api.StreamParsable for TucaoXmlAdapter with fn new_stream(self) -> @adapter_api.ChunkAccumulatingStream {
  @adapter_api.ChunkAccumulatingStream::new(self)
}

///|
pub impl @adapter_api.DanmakuAdapter for TucaoXmlAdapter with fn import_bytes_with_config(
  self,
  bytes : Bytes,
  idp : &@identity.RecordIdProvider,
  config : Bytes,
) -> @v3.DanmakuBundle raise {
  let media_id = @adapter_api.decode_media_id_import_option(
    @adapter_api.DanmakuAdapter::info(self).id,
    config,
  )
  let target = match media_id {
    Some(id) => TucaoXmlAdapter::with_player_id(id)
    None => self
  }
  @adapter_api.DanmakuAdapter::import_bytes(target, bytes, idp)
}
