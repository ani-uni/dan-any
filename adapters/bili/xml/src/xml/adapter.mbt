// bili 弹幕 XML 适配器（映射规范见 @sem 包头注释与仓库外研究文档）。
//
// v2 参照：src/adapters/bili/xml.ts + grpc.ts BiliCommonParser。
// 保真：原始 XML 字节整块内嵌附件（EXACT_BYTE）；每条 <d> 用 ByteRange 定位；
// mode/pool 原始值、XML 头部进 OriginRecord.extensions（EXACT_SEMANTIC）；
// 时间/非法字段不伪造 → 记录级 semantic PARTIAL + FieldLoss。
//
// 反向转换器导入语义（2026-11-28 定案）：
// - <d dan_any="lossy">：有损转换产物 → AdapterError::LossyReimportRejected（不允许反向还原）
// - <d dan_any="HEX">：内嵌标准 DanmakuRecord（content_digest 复核通过）→ 无损还原，
//   记录 id/语义取内嵌值；p 属性仍作来源定位（origin/locator/扩展照常）
// - 无 dan_any 属性：原生路径
// - 文档级 <dan_any client=".." ... />：产物客户端信息（仅注记）；
//   <danuni> 为 v1/v2 升级标记（键名与 dan_any 分开，无需版本串前缀判别）

///|
pub const BILI_XML_ID : String = "dan_any.adapter.bili-xml"

///|
const XML_ADAPTER_VERSION : String = "0.1.0"

///|
/// XML 默认字号/颜色（v2 defaultUniDM 对齐）
const XML_DEF_FONTSIZE : UInt32 = 25U

///|
const XML_DEF_COLOR : UInt32 = 16777215U // 0xffffff

///|
/// bili XML 适配器
#derive(Eq)
pub struct BiliXmlAdapter {}

///|
pub fn BiliXmlAdapter::new() -> Self {
  BiliXmlAdapter::{ }
}

///|
/// p 属性原始分段（逗号分隔 6-9 段）
pub(all) struct BiliXmlP {
  progress_s : String // p0 秒
  mode_s : String // p1
  fontsize_s : String // p2
  color_s : String // p3
  ctime_s : String // p4 秒
  pool_s : String // p5
  mid_hash : String // p6
  dmid : String // p7
  weight_s : String? // p8（6-8 段旧格式缺失）
}

///|
/// 拆分 p 属性（容忍 6-9 段；空段保留为空串）
fn parse_p_attr(p : String) -> BiliXmlP {
  let segs : Array[String] = []
  let mut cur = ""
  let len = p.length()
  let mut i = 0
  while i < len {
    match p.get_char(i) {
      Some(',') => {
        segs.push(cur)
        cur = ""
      }
      Some(c) => cur = cur + c.to_string()
      None => ()
    }
    i += 1
  }
  segs.push(cur)
  let get = fn(idx : Int32) -> String {
    if idx < segs.length() {
      segs[idx]
    } else {
      ""
    }
  }
  {
    progress_s: get(0),
    mode_s: get(1),
    fontsize_s: get(2),
    color_s: get(3),
    ctime_s: get(4),
    pool_s: get(5),
    mid_hash: get(6),
    dmid: get(7),
    weight_s: if segs.length() >= 9 {
      Some(get(8))
    } else {
      None
    },
  }
}

///|
/// 数字段解析（空串返回 None；非法返回 None）
fn seg_to_int(s : String) -> Int32? {
  if s.trim() == "" {
    return None
  }
  match @sem.parse_int64_str(s) {
    Some(v) =>
      if v >= -2147483648L && v <= 2147483647L {
        Some(v.to_int())
      } else {
        None
      }
    None => None
  }
}

///|
/// JSON 数字字段
fn jnum(n : Int32) -> @json.Json {
  @json.Json::number(n.to_double())
}

///|
/// 扩展载荷构建
fn ext(
  platform : String,
  payload_type : String,
  data : String,
) -> @v3.ExtensionPayload {
  { platform, payload_type, version: 1U, data: @utf8.encode(data), }
}

///|
/// 元信息
pub impl @adapter_api.DanmakuAdapter for BiliXmlAdapter with fn info(self) -> @adapter_api.AdapterInfo {
  ignore(self)
  { id: BILI_XML_ID, version: XML_ADAPTER_VERSION, platform: "bili", carrier: "xml", format_version: None, source: None, }
}

///|
/// 检测：含 <i> 根且含 <d> 元素（提示性）
pub impl @adapter_api.DanmakuAdapter for BiliXmlAdapter with fn detect(
  self,
  bytes : Bytes,
) -> Bool {
  ignore(self)
  let r : Result[Bool, Error] = try {
    let text = @utf8.decode(bytes.clamped_view())
    Ok(
      text.contains("<i>") &&
      (text.contains("<d ") || text.contains("<d>") || text.contains("<d\n")),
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
pub impl @adapter_api.DanmakuAdapter for BiliXmlAdapter with fn import_bytes(
  self,
  bytes : Bytes,
  idp : &@identity.RecordIdProvider,
) -> @v3.ImportBatch raise {
  ignore(self)
  let doc = parse_bili_xml(bytes)
  let records : Array[@v3.DanmakuRecord] = []
  let origins : Array[@v3.OriginRecord] = []
  let links : Array[@v3.OriginLink] = []
  let signals : Array[@v3.WeightSignal] = []
  let losses : Array[@v3.FieldLoss] = []
  let header = stream_header_of(doc)
  let notes = stream_header_notes(doc)
  let media_id = header.media_id
  let source_media = header.source_media
  let header_ext_data = header.header_ext_data
  let upgrade_tip_ext = header.upgrade_tip_ext
  let mut index = 0
  for d in doc.danmakus {
    let pp = parse_p_attr(d.p)
    let tag = "[\{index}]"
    // ---- 反向转换器：dan_any 属性处理 ----
    match @sem.decode_dan_any(d.dan_any) {
      @sem.DanAnyDecodeResult::Lossy =>
        raise @adapter_api.AdapterError::LossyReimportRejected(
          "XML \{tag} 有损转换产物不允许反向还原（dmid=\{pp.dmid}）",
        )
      @sem.DanAnyDecodeResult::Invalid(reason) =>
        raise @adapter_api.AdapterError::MalformedInput("XML \{tag} \{reason}")
      @sem.DanAnyDecodeResult::Restored(restored) => {
        // 无损还原：内嵌记录为权威；p 供来源定位
        let record_id = restored.id
        let origin_id = @identity.origin_id_v1(
          @sem.BILI_PLATFORM,
          media_id~,
          danmaku_id=pp.dmid,
          author_id=pp.mid_hash,
        )
        records.push(restored)
        let extensions : Array[@v3.ExtensionPayload] = []
        extensions.push(
          ext(
            @sem.BILI_PLATFORM,
            "bili.origin_mode",
            @json_ext.jobj([
              ("mode", jnum(seg_to_int(pp.mode_s).unwrap_or(1))),
              ("pool", jnum(seg_to_int(pp.pool_s).unwrap_or(0))),
            ]).stringify(),
          ),
        )
        extensions.push(
          ext(@sem.BILI_PLATFORM, "bili.xml.header", header_ext_data),
        )
        match upgrade_tip_ext {
          Some(t) => extensions.push(t)
          None => ()
        }
        if pp.dmid != "" && pp.dmid != "0" {
          extensions.push(@json_ext.make_platform_id_ext(@sem.BILI_PLATFORM, pp.dmid))
        }
        // 还原路径：p[8] 为导出填充（如 "0"）时不发信号——weight 是内嵌记录的 sidecar，不入内嵌
        origins.push({
          id: origin_id,
          platform: @sem.BILI_PLATFORM,
          format: "bili.xml",
          source_media,
          source_danmaku: Some({ domain: @sem.BILI_PLATFORM, id: pp.dmid, }),
          source_author: if pp.mid_hash != "" {
            Some({ domain: @sem.BILI_PLATFORM, id: pp.mid_hash, })
          } else {
            None
          },
          adapter_id: BILI_XML_ID,
          adapter_version: XML_ADAPTER_VERSION,
          fidelity: Some({
            byte_fidelity: @v3.FIDELITY_EXACT_BYTE,
            semantic_fidelity: @v3.FIDELITY_EXACT_SEMANTIC,
            note: Some(
              "标准语义由 dan-any 内嵌无损还原（content_digest 复核通过）",
            ),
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
        continue
      }
      @sem.DanAnyDecodeResult::Empty => ()
    }
    // ---- 时间（未知/非法不伪造 → time None + PARTIAL）----
    let position_ms : UInt32? = match
      @sem.parse_decimal_seconds_ms(pp.progress_s) {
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
    let mode = match seg_to_int(pp.mode_s) {
      Some(m) => m
      None => {
        losses.push({
          field_path: "\{tag}.p[1]",
          reason: "mode 缺失或非法，按 1（滚动）处理",
        })
        1
      }
    }
    let is_advanced = mode == 7 || mode == 8 || mode == 9
    // ---- 字号/颜色 ----
    let fontsize = match seg_to_int(pp.fontsize_s) {
      Some(v) => v.reinterpret_as_uint()
      None => {
        losses.push({
          field_path: "\{tag}.p[2]",
          reason: "字号缺失或非法，回退 25",
        })
        XML_DEF_FONTSIZE
      }
    }
    let color : UInt32 = match seg_to_int(pp.color_s) {
      Some(v) if v >= 0 && v <= 16777215 => @sem.rgb_to_argb(v.reinterpret_as_uint())
      _ => {
        losses.push({
          field_path: "\{tag}.p[3]",
          reason: "颜色缺失/非法/负数，回退 0xFFFFFFFF",
        })
        @sem.rgb_to_argb(XML_DEF_COLOR)
      }
    }
    // ---- ctime（秒；0/空 视为未知）----
    let send_time : @protobuf.Timestamp? = match
      @sem.parse_int64_str(pp.ctime_s) {
      Some(sec) if sec != 0L => Some(@sem.ts_from_seconds(sec))
      _ => {
        losses.push({
          field_path: "\{tag}.p[4]",
          reason: "发送时间缺失/为 0，不伪造 send_time",
        })
        None
      }
    }
    // ---- pool ----
    let pool = match seg_to_int(pp.pool_s) {
      Some(p) => p
      None => {
        losses.push({
          field_path: "\{tag}.p[5]",
          reason: "pool 缺失或非法，按普通池处理",
        })
        0
      }
    }
    let known_pool = pool >= 0 && pool <= 3
    if !known_pool {
      losses.push({
        field_path: "\{tag}.p[5]",
        reason: "非标 pool=\{pool}（无 tag 投影），原始值保留在 origin_mode 扩展",
      })
    }
    // ---- 作者 ----
    let author_id : @v3.Identifier? = if pp.mid_hash == "" {
      None
    } else {
      Some({ domain: @sem.BILI_PLATFORM, id: pp.mid_hash, })
    }
    // ---- 身份 ----
    // dmid=p[7]；"" 与 "0" 都是分享站重导出产物里常见的占位符（dandanplay 的
    // bili 格式 XML 每条都写 "0"），不是可靠弹幕 ID。这类记录改用 idp 生成
    // record_id，且不写 dan_any.platform_id，避免 import_dedupe 把不同弹幕
    // 按同一占位键塌成一条（进而 O(n²) 合并）。原始 p 字节仍由附件完整保留。
    let dmid = pp.dmid
    let has_reliable_dmid = dmid != "" && dmid != "0"
    let record_id = if has_reliable_dmid { dmid } else { idp.new_record_id() }
    let identity_dmid = if has_reliable_dmid { dmid } else { "" }
    let origin_id = @identity.origin_id_v1(
      @sem.BILI_PLATFORM,
      media_id~,
      danmaku_id=identity_dmid,
      author_id=pp.mid_hash,
    )
    // ---- 语义体 ----
    let tags = @sem.pool_to_tags(pool)
    let content_body : @v3.DanmakuContent_Body = if is_advanced {
      tags.push(@v3.Tag::TAG_ADVANCED)
      @v3.DanmakuContent_Body::Native(@utf8.encode(d.text))
    } else if mode >= 1 && mode <= 6 {
      @v3.DanmakuContent_Body::Text(d.text)
    } else {
      // 未知 mode：按普通弹幕处理并记录
      losses.push({
        field_path: "\{tag}.p[1]",
        reason: "未知 mode=\{mode}，按滚动弹幕处理",
      })
      @v3.DanmakuContent_Body::Text(d.text)
    }
    let data : @v3.Danmaku = {
      time: match position_ms {
        Some(ms) => Some({ position_ms: ms, duration_ms: None, })
        None => None
      },
      author: match author_id {
        Some(a) => Some({ id: Some(a), })
        None => None
      },
      classification: Some({ tags, }),
      appearance: Some({
        placement: @sem.mode_to_placement(mode),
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
    records.push({
      id: record_id,
      data: Some(data),
      content_digest: Some(@digest.semantic_digest(data)),
    })
    // ---- 扩展（mode/pool 原始值 + XML 头部）----
    let extensions : Array[@v3.ExtensionPayload] = []
    extensions.push(
      ext(
        @sem.BILI_PLATFORM,
        "bili.origin_mode",
        @json_ext.jobj([("mode", jnum(mode)), ("pool", jnum(pool))]).stringify(),
      ),
    )
    match pp.weight_s {
      Some(w) => {
        let weight_json = match seg_to_int(w) {
          Some(v) => jnum(v)
          None => @json.Json::string(w)
        }
        extensions.push(ext(
          @sem.BILI_PLATFORM,
          @sem.BILI_EXT_SIGNALS,
          @json_ext.jobj([("weight", weight_json), ("weight_raw", @json.Json::string(w))]).stringify(),
        ))
      }
      None => ()
    }
    extensions.push(ext(@sem.BILI_PLATFORM, "bili.xml.header", header_ext_data))
    match upgrade_tip_ext {
      Some(t) => extensions.push(t)
      None => ()
    }
    if has_reliable_dmid {
      extensions.push(@json_ext.make_platform_id_ext(@sem.BILI_PLATFORM, dmid))
    }
    // ---- 来源 ----
    let semantic_fidelity = if losses
      .iter()
      .any(l => l.field_path.contains(tag)) {
      @v3.FIDELITY_PARTIAL
    } else {
      @v3.FIDELITY_EXACT_SEMANTIC
    }
    origins.push({
      id: origin_id,
      platform: @sem.BILI_PLATFORM,
      format: "bili.xml",
      source_media,
      source_danmaku: Some({ domain: @sem.BILI_PLATFORM, id: dmid, }),
      source_author: author_id,
      adapter_id: BILI_XML_ID,
      adapter_version: XML_ADAPTER_VERSION,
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
    dedupe_report: None
  }
}


///| 统一流式接口：所有 adapter 都以 parse_stream(self) 创建有状态会话。
pub impl @adapter_api.StreamParsable for BiliXmlAdapter with fn new_stream(self) -> @adapter_api.ChunkAccumulatingStream {
  @adapter_api.ChunkAccumulatingStream::new(self)
}

// ---------------------------------------------------------------------------
// P1：逐 item 单遍解析（import_session 的 StreamingAdapter）。
//
// 每个 item 复用 import_bytes（真实 header + 单条 item + </i>）得到单条映射，
// 再把 locator 从 mini-doc 相对偏移 rebase 到归一化输入绝对偏移、把损失路径
// 的 [0] 改成全局序号。这样映射语义与 Whole 兜底共享同一份实现。

priv struct BiliStreamHeader {
  media_id : String
  source_media : @v3.MediaIdentifier?
  header_ext_data : String
  upgrade_tip_ext : @v3.ExtensionPayload?
}

fn stream_header_of(doc : BiliXmlDoc) -> BiliStreamHeader {
  let media_id = doc.chatid
  let source_media : @v3.MediaIdentifier? = if media_id == "" {
    None
  } else {
    Some({ platform: @sem.BILI_PLATFORM, media_id, })
  }
  let header_ext_data = @json_ext.jobj([
    ("chatserver", @json.Json::string(doc.chatserver)),
    ("mission", @json.Json::string(doc.mission)),
    ("maxlimit", @json.Json::string(doc.maxlimit)),
    ("state", @json.Json::string(doc.state)),
    ("real_name", @json.Json::string(doc.real_name)),
    ("source", @json.Json::string(doc.source)),
  ]).stringify()
  let upgrade_tip_ext : @v3.ExtensionPayload? = match doc.danuni_tip {
    Some(tip) =>
      Some(
        ext(
          "danuni",
          @sem.DAN_ANY_UPGRADE_TIP_TYPE,
          @json_ext.jobj([
            ("meassage", @json.Json::string(tip.meassage)),
            ("version", @json.Json::string(tip.version)),
            ("data", @json.Json::string(tip.data)),
          ]).stringify(),
        ),
      )
    None => None
  }
  { media_id, source_media, header_ext_data, upgrade_tip_ext }
}

fn stream_header_notes(doc : BiliXmlDoc) -> Array[String] {
  let notes : Array[String] = []
  notes.push("XML p[0] 为秒（6 位小数），毫秒按最近毫秒半值远离零精确舍入")
  notes.push("XML 发送时间 p[4] 为秒级源：send_time 归一 nanos=0")
  if doc.repair_note != "" {
    notes.push(
      "XML 词法归一化：\{doc.repair_note}（原始字节仍由 EXACT_BYTE 附件完整保留）",
    )
  }
  if doc.client_tag is Some(tag) {
    notes.push(
      "检测到 dan_any 产物标记（<dan_any>）：client=\{tag.client} impl=\{tag.impl_} version=\{tag.version} transformer=\{tag.transformer} \{tag.transformer_version}",
    )
  }
  if doc.danuni_tip is Some(tip) {
    notes.push(
      "检测到 dan-any v1/v2 版本标记（danuni tip）：version=\{tip.version} data=\{tip.data}；运行时检出有损的记录反向导出将带显式有损标记",
    )
  }
  notes
}

fn rebased_link_for(
  links : Array[@v3.OriginLink],
  origin_id : String,
  item_offset : Int,
  header_len : Int,
) -> @v3.OriginLink? {
  for l in links {
    let mut found = false
    for a in l.origins {
      if a.origin_id == origin_id {
        found = true
      }
    }
    if found {
      let atts : Array[@v3.OriginAttachment] = []
      for a in l.origins {
        let rebased = match a.locator {
          Some(loc) =>
            match loc.locator {
              @v3.RecordLocator_Locator::ByteRange(br) => {
                let rel = br.offset.to_int() - header_len
                let abs = if rel >= 0 { item_offset + rel } else { item_offset }
                {
                  ..a,
                  locator: Some({
                    locator: @v3.RecordLocator_Locator::ByteRange({
                      offset: abs.to_uint64(),
                      length: br.length,
                    }),
                  }),
                }
              }
              _ => a
            }
          None => a
        }
        atts.push(rebased)
      }
      return Some({ record_id: l.record_id, origins: atts })
    }
  }
  None
}

///| 逐 item 单遍解析能力（bili XML）。
pub fn BiliXmlAdapter::streaming(self : BiliXmlAdapter) -> @import_contract.StreamingAdapter {
  ignore(self)
  {
    carrier: fn() {
      @import_contract.CarrierSpec::XmlItems({
        open_marker: "<d ",
        close_marker: "</d>",
      })
    },
    parse_context: fn(header_bytes : Bytes) -> @import_contract.ImportContext? {
      let r : Result[@import_contract.ImportContext, String] = try {
        let header_text = @utf8.decode(header_bytes.clamped_view())
        let trimmed = header_text.trim_end()
        let closed = if trimmed.has_suffix("</i>") {
          header_text
        } else {
          header_text + "</i>"
        }
        let doc = parse_bili_xml_str(closed)
        let notes = stream_header_notes(doc)
        let header_len = header_bytes.length()
        Ok({
          notes,
          map_item: fn(
            item : @import_contract.ItemView,
            idp : &@identity.RecordIdProvider,
            sink : &@import_contract.BatchSink,
          ) -> String? {
            let adapter : &@adapter_api.DanmakuAdapter = BiliXmlAdapter::new()
            let batch = try {
              let item_text = @utf8.decode(item.bytes.clamped_view())
              let mini = header_text + item_text + "</i>"
              adapter.import_bytes(@utf8.encode(mini), idp)
            } catch {
              e => return Some(e.to_string())
            }
            match batch.preservation {
              Some(p) => {
                for loss in p.field_losses {
                  let path = if loss.field_path.has_prefix("[0]") {
                    "[\{item.ordinal}]" + loss.field_path[3:].to_owned()
                  } else {
                    loss.field_path
                  }
                  sink.push_loss({ field_path: path, reason: loss.reason })
                }
              }
              None => ()
            }
            for rec in batch.records {
              sink.push_record(rec)
            }
            for sig in batch.weight_signals {
              sink.push_signal(sig)
            }
            let tag = "[\{item.ordinal}]"
            let has_loss = sink.has_loss(tag)
            for o in batch.origins {
              let o2 = match o.fidelity {
                Some(f) =>
                  match f.note {
                    Some(_) => o
                    None => {
                      let sem = if has_loss {
                        @v3.FIDELITY_PARTIAL
                      } else {
                        @v3.FIDELITY_EXACT_SEMANTIC
                      }
                      { ..o, fidelity: Some({ ..f, semantic_fidelity: sem, }) }
                    }
                  }
                None => o
              }
              match rebased_link_for(
                batch.origin_links,
                o.id,
                item.offset,
                header_len,
              ) {
                Some(link) => sink.push_origin(o2, link)
                None => ()
              }
            }
            None
          },
          finalize: None,
        })
      } catch {
        e => Err(e.to_string())
      }
      match r {
        Ok(c) => Some(c)
        Err(_) => None
      }
    },
  }
}
