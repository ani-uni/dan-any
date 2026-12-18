// 腾讯视频（Tencent Video / qqlive）弹幕 protobuf 适配器。
//
// v2 完全没有 PB 支持（`git show main:src/adapters/tencent.ts` 只处理 JSON）。
// 契约：proto/compat/tencent/videodanmaku/v1/videodanmaku.proto —— 2026-11-29 从官方
// APK（TencentVideo_V9.04.90.32548_20563.apk）内的**官方生成代码**重建：
//   classes11/24/25 的 `com.tencent.qqlive.protocol.pb.DMComment`（SquareUp Wire，
//   `encodeWithTag(protoWriter, N, ...)` 显式写出字段号与字段名）
//   classes22 的 `trpc...VideoDanmaku$DMComment`（protobuf-lite，1–43 子集，与之逐条一致）
// 重建正确性已验证：真实线上样本（58 条 / 300 条分片 / 分片索引）**解码再编码逐字节一致**。
//
// 输入（两种 envelope）：
// 1) DMSegment（`/barrage/app/segment/{vid}/{segName}`）：`{comment_list:[DMComment]}`
//    ← 本适配器的主形态（30 秒/片）
// 2) DMCommentListResponse（`/barrage/app/base/{vid}`）：分片索引，无弹幕记录
// 请求带 `Accept-Encoding: gzip` 时响应是 gzip 后的 protobuf；**解压不在适配器内**。
//
// == 保真 ==
// - 原始字节整块内嵌 BlobAttachment（EXACT_BYTE），记录级 Ordinal 定位。
// - **子结构（嵌套 message / repeated message / map）以 protobuf 原始字节 + hex 存进扩展载荷**
//   —— 这是本适配器的关键设计：嵌套结构字段多且官方语义大多未确认（例如
//   `action_info` 的 DMVideoAttentItem 有 15 个字段、`DMPoster` 有 27 个），
//   逐一建模进 JSON 既冗长又容易写错；存原始 protobuf 字节可保证**零信息损失**，
//   导出时直接写回，往返严格无损。
// - 标量字段按语义建模（见 sem.mbt 字段去向总表）。
// - 不生成 WeightSignal（同 JSON 适配器口径）。
//
// == 反向转换器（§22/§23/§27）==
// - DMComment.dan_any_ext(1000)="lossy" → LossyReimportRejected
// - DMComment.dan_any_ext(1000)=hex(DanmakuRecord)（digest 复核通过）→ 无损还原
// - 无载体：原生路径
// - 产物客户端信息写 dan_any_client(1001)，只写首条

///|
pub const TENCENT_PB_ID : String = "dan_any.adapter.tencent-pb"

///|
const TENCENT_PB_ADAPTER_VERSION : String = "0.1.0"

///|
/// 腾讯视频弹幕 PB 适配器
#derive(Eq)
pub struct TencentPbAdapter {
  /// 媒体编号 vid（PB 分片本身不携带；v2 的 TencentAdapter 第二参数）
  media_id : String
}

///|
pub fn TencentPbAdapter::new() -> Self {
  { media_id: "", }
}

///|
/// 指定媒体编号（vid）
pub fn TencentPbAdapter::with_media_id(media_id : String) -> Self {
  { media_id, }
}

///|
fn utf8(s : String) -> Bytes {
  @utf8.encode(s)
}

///|
fn ext(platform : String, payload_type : String, data : String) -> @v3.ExtensionPayload {
  { platform, payload_type, version: 1U, data: utf8(data), }
}

///|
fn jnum(n : Int) -> @jsonlib.Json {
  @jsonlib.Json::number(n.to_double())
}

///|
fn jnum64(n : Int64) -> @jsonlib.Json {
  @jsonlib.Json::number(n.to_double())
}

///|
fn jstr(s : String) -> @jsonlib.Json {
  @jsonlib.Json::string(s)
}

///|
/// 元信息
pub impl @adapter_api.DanmakuAdapter for TencentPbAdapter with fn info(
  self,
) -> @adapter_api.AdapterInfo {
  ignore(self)
  { id: TENCENT_PB_ID, version: TENCENT_PB_ADAPTER_VERSION, platform: "tencent", carrier: "pb", format_version: None, source: None, }
}

///|
/// 检测：能按 DMSegment 或 DMCommentListResponse 解码，且**至少有一条弹幕或一个分片索引**。
///
/// 强签名说明：DMSegment 只有 `comment_list`（字段 1，repeated message），与 bili 的
/// DmSegMobileReply（字段 1 也是 repeated elems）在 wire 层**形状相同**，所以不能只靠
/// "能解码"判断。这里用**腾讯 DMComment 的内部特征**区分：腾讯每条弹幕必有字段 3
/// （s_content 文本）与字段 39（data_key，形如 "id=<数字>"），而 bili 的 elems 没有
/// 39 号字段。指针做法：解出后检查首条是否有 data_key 前缀。
pub impl @adapter_api.DanmakuAdapter for TencentPbAdapter with fn detect(
  self,
  bytes : Bytes,
) -> Bool {
  ignore(self)
  let result : Result[Bool, Error] = try {
    let seg = @tp.DMSegment::read(@libpb.BytesReader::from_bytes(bytes))
    if seg.comment_list.length() > 0 {
      // **只认 data_key 前缀**。不能加 `|| ddw_comment_id != 0` 兜底：bili 的
      // `DmSegMobileReply.elems` 字段 1 是 repeated DanmakuElem，其 `id`(1) 会映射到
      // 这里的 `ddw_comment_id`，非零即被误判为腾讯（2026-11-29 代码审查 L1）。
      // 腾讯每条弹幕都带 `data_key = "id=<comment_id>"`（线上 9194/9194 条）。
      let first = seg.comment_list[0]
      Ok(first.data_key.has_prefix("id="))
    } else {
      // 索引形态
      let base = @tp.DMCommentListResponse::read(@libpb.BytesReader::from_bytes(bytes))
      Ok(base.segment_index.length() > 0)
    }
  } catch {
    _ => Ok(false)
  }
  match result {
    Ok(v) => v
    Err(_) => false
  }
}

///|
/// 一条记录的导入结果
priv struct PbImportedOne {
  record : @v3.DanmakuRecord
  origin : @v3.OriginRecord
  link : @v3.OriginLink
}

///|
/// 导入主体
pub impl @adapter_api.DanmakuAdapter for TencentPbAdapter with fn import_bytes(
  self,
  bytes : Bytes,
  idp : &@identity.RecordIdProvider,
) -> @v3.DanmakuBundle raise {
  let notes : Array[String] = []
  notes.push(
    "dw_time_point 单位为毫秒（官方 jl0.d.c() 用 ms 分桶）→ position_ms 整数直取",
  )
  notes.push(
    "弹幕颜色取 str_color_info_json.gradient_colors[0]（官方 ht1.a.i() 只读它）；同结构里的 color 恒为 ffffff",
  )
  notes.push(
    "协议没有 per-comment 的顶部/底部定位枚举：track_type 只区分横向(0)/竖排(1)",
  )
  notes.push(
    "不生成 WeightSignal：show_weight/up_count/content_score/report_like_score 是四个独立信号，官方无合成公式",
  )
  notes.push(
    "嵌套 message 与 repeated/map 字段以 protobuf 原始字节 hex 存进 tencent.* 扩展（零信息损失，导出直接写回）",
  )
  notes.push(
    "PB 是 JSON 载体的严格超集：JSON 版把 vuid 抹空，且没有 colors/barrage_quality/dm_affix/action_info 等字段",
  )
  let seg = @tp.DMSegment::read(@libpb.BytesReader::from_bytes(bytes))
  if seg.comment_list.length() == 0 {
    // ---- 分片索引形态 ----
    let base = @tp.DMCommentListResponse::read(@libpb.BytesReader::from_bytes(bytes))
    let idx : Array[(String, @jsonlib.Json)] = [
      ("total", jnum64(base.total)),
      ("count_to_display", jnum64(base.count_to_display)),
      ("segment_span", jnum64(base.segment_span)),
      ("segment_start", jnum64(base.segment_start)),
      ("check_up_time", jnum64(base.check_up_time)),
    ]
    let segs : Array[@jsonlib.Json] = []
    for key in base.segment_index.keys() {
      match base.segment_index.get(key) {
        Some(v) =>
          segs.push(
            @json_ext.jobj([
              ("index", jnum64(key)),
              ("segment_start", jnum64(v.segment_start)),
              ("segment_name", jstr(v.segment_name)),
            ]),
          )
        None => ()
      }
    }
    // 索引里还带着**头条弹幕**（lead_dm 是完整 DMComment）、emoji 动画列表与全局弹幕，
    // 丢弃它们就是丢真数据（2026-11-29 代码审查 I4）。一律存原始 protobuf 字节 hex。
    let doc_pairs : Array[(String, @jsonlib.Json)] = [
      ("index_fields", @json_ext.jobj(idx)),
      ("segments", @jsonlib.Json::array(segs)),
    ]
    match base.lead_dm {
      Some(v) =>
        doc_pairs.push(
          ("lead_dm_hex", jstr(pb_hex_of_msg(w => @tp.DMComment::write(v, w)))),
        )
      None => ()
    }
    if base.emoji_animate_list.length() > 0 {
      let hs : Array[@jsonlib.Json] = []
      for v in base.emoji_animate_list {
        hs.push(jstr(pb_hex_of_msg(w => @tp.DMEmojiAnimateInfo::write(v, w))))
      }
      doc_pairs.push(("emoji_animate_list", @jsonlib.Json::array(hs)))
    }
    if base.global_dm.length() > 0 {
      let hs : Array[@jsonlib.Json] = []
      for v in base.global_dm {
        hs.push(jstr(pb_hex_of_msg(w => @tp.DMGlobalBarrage::write(v, w))))
      }
      doc_pairs.push(("global_dm", @jsonlib.Json::array(hs)))
    }
    let doc_ext = ext(
      @sem.TENCENT_PLATFORM,
      @sem.TENCENT_EXT_DOC,
      @json_ext.jobj(doc_pairs).stringify(),
    )
    notes.push(
      "输入是分片索引（barrage/app/base）形态：只含分片清单，没有弹幕记录；元数据记录在 tencent.doc 扩展里",
    )
    let origin : @v3.OriginRecord = {
      id: @identity.origin_id_v1(
        @sem.TENCENT_PLATFORM,
        media_id=self.media_id,
        danmaku_id="",
        author_id="anonymous",
      ),
      platform: @sem.TENCENT_PLATFORM,
      format: "tencent.pb",
      source_media: Some({
        platform: @sem.TENCENT_PLATFORM,
        media_id: self.media_id,
      }),
      source_danmaku: None,
      source_author: None,
      adapter_id: TENCENT_PB_ID,
      adapter_version: TENCENT_PB_ADAPTER_VERSION,
      fidelity: Some({
        byte_fidelity: @v3.FIDELITY_EXACT_BYTE,
        semantic_fidelity: @v3.FIDELITY_EXACT_SEMANTIC,
        note: Some("分片索引文档：无弹幕记录"),
      }),
      imported_at_ms: None,
      extensions: [doc_ext],
    }
    return {
      records: [],
      origins: [origin],
      origin_links: [],
      attachments: [
        { sha256: Bytes::from_array(@crypto.sha256(bytes)), data: bytes, },
      ],
      header: None,
      preservation: Some({ field_losses: [], note: Some(notes.join("\n")) }),
      weight_signals: [],
      relations: [],
      merge_groups: [],
    dedupe_report: None
    }
  }
  let source_media : @v3.MediaIdentifier = {
    platform: @sem.TENCENT_PLATFORM,
    media_id: self.media_id,
  }
  let records : Array[@v3.DanmakuRecord] = []
  let origins : Array[@v3.OriginRecord] = []
  let links : Array[@v3.OriginLink] = []
  let losses : Array[@v3.FieldLoss] = []
  let mut index = 0
  @progress.begin_import_batch(seg.comment_list.length())
  for c in seg.comment_list {
    @progress.report_advance()
    let tag = "[\{index}]"
    // ---- 反向转换器载体 ----
    if c.dan_any_ext == @sem.TENCENT_LOSSY_FLAG {
      raise @adapter_api.AdapterError::LossyReimportRejected(
        "tencent PB \{tag} 有损转换产物不允许反向还原（id=\{c.ddw_comment_id}）",
      )
    }
    let restored = @sem.decode_dan_any(c.dan_any_ext)
    match restored {
      @sem.DanAnyDecodeResult::Lossy =>
        raise @adapter_api.AdapterError::LossyReimportRejected(
          "tencent PB \{tag} 有损转换产物不允许反向还原",
        )
      @sem.DanAnyDecodeResult::Invalid(reason) =>
        raise @adapter_api.AdapterError::MalformedInput("tencent PB \{tag} \{reason}")
      @sem.DanAnyDecodeResult::Restored(r) => {
        let id_str = c.ddw_comment_id.to_string()
        let author_id = pb_author_id(c)
        let origin_id = @identity.origin_id_v1(
          @sem.TENCENT_PLATFORM,
          media_id=self.media_id,
          danmaku_id=id_str,
          author_id=author_id,
        )
        let extensions = pb_build_extensions(c, id_str != "", author_id != "anonymous")
        extensions.push(
          ext(
            @sem.TENCENT_PLATFORM,
            @sem.TENCENT_EXT_RESTORED,
            @json_ext.jobj([("carrier", jstr("dan_any_ext"))]).stringify(),
          ),
        )
        if id_str != "0" {
          extensions.push(@json_ext.make_platform_id_ext(@sem.TENCENT_PLATFORM, id_str))
        }
        origins.push({
          id: origin_id,
          platform: @sem.TENCENT_PLATFORM,
          format: "tencent.pb",
          source_media: Some(source_media),
          source_danmaku: Some({ domain: @sem.TENCENT_PLATFORM, id: id_str, }),
          source_author: Some({ domain: @sem.TENCENT_PLATFORM, id: author_id, }),
          adapter_id: TENCENT_PB_ID,
          adapter_version: TENCENT_PB_ADAPTER_VERSION,
          fidelity: Some({
            byte_fidelity: @v3.FIDELITY_EXACT_BYTE,
            semantic_fidelity: @v3.FIDELITY_EXACT_SEMANTIC,
            note: Some("标准语义由 dan-any 内嵌无损还原（content_digest 复核通过）"),
          }),
          imported_at_ms: None,
          extensions,
        })
        links.push({
          record_id: r.id,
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
        records.push(r)
        index += 1
        continue
      }
      @sem.DanAnyDecodeResult::Empty => ()
    }
    // ---- 原生路径 ----
    match pb_import_native(c, tag, index, idp, self.media_id, source_media, losses) {
      Some(x) => {
        records.push(x.record)
        origins.push(x.origin)
        links.push(x.link)
      }
      None => ()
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
    header: None,
    preservation: Some({ field_losses: losses, note: Some(notes.join("\n")) }),
    weight_signals: [],
    relations: [],
    merge_groups: [],
    dedupe_report: None
  }
}

///|
/// 作者 ID：vuid 优先，其次 ddw_uin，最后 anonymous
fn pb_author_id(c : @tp.DMComment) -> String {
  if c.vuid != "" {
    return c.vuid
  }
  if c.ddw_uin != 0L {
    return c.ddw_uin.to_string()
  }
  "anonymous"
}

///|
/// 导入原生路径
fn pb_import_native(
  c : @tp.DMComment,
  tag : String,
  index : Int,
  idp : &@identity.RecordIdProvider,
  media_id : String,
  source_media : @v3.MediaIdentifier,
  losses : Array[@v3.FieldLoss],
) -> PbImportedOne? raise {
  // ---- 内容（空文本跳过）----
  if c.s_content == "" {
    losses.push({
      field_path: "\{tag}.s_content",
      reason: "空文本弹幕已跳过（标准模型拒绝空内容），原始字节保留",
    })
    return None
  }
  let id_str = c.ddw_comment_id.to_string()
  let record_id = if id_str == "0" {
    idp.new_record_id()
  } else {
    id_str
  }
  let author_id = pb_author_id(c)
  let origin_id = @identity.origin_id_v1(
    @sem.TENCENT_PLATFORM,
    media_id=media_id,
    danmaku_id=id_str,
    author_id=author_id,
  )
  // ---- 时间（毫秒）----
  let position_ms : UInt32? = match @sem.ms_to_position_ms(
    c.dw_time_point.to_int64(),
  ) {
    Some(ms) => Some(ms)
    None => {
      losses.push({
        field_path: "\{tag}.dw_time_point",
        reason: "dw_time_point=\{c.dw_time_point} 非法（负数），时间置空",
      })
      None
    }
  }
  // ---- 发送时间（Unix 秒）----
  let send_time : @protobuf.Timestamp? = if c.ddw_post_time > 0L {
    let (secs, nanos) = @sem.unix_secs_to_timestamp(c.ddw_post_time)
    Some({ seconds: secs, nanos, })
  } else {
    losses.push({
      field_path: "\{tag}.ddw_post_time",
      reason: "ddw_post_time 缺失或非正，不伪造 send_time（v2 填导入时刻）",
    })
    None
  }
  // ---- 定位（track_type）----
  let track = c.track_type.to_enum().0.reinterpret_as_int()
  let placement = @sem.track_to_placement(track)
  // 0=横向滚动、1=顶部弹幕（见 sem.mbt 的 TENCENT_TRACK_TOP 证据）都能表达；
  // 其它未知值（线上 138110 条从未出现）→ UNSPECIFIED + FieldLoss，不静默降级。
  if track != 0 && @sem.is_top(track) == false {
    losses.push({
      field_path: "\{tag}.track_type",
      reason: "track_type=\{track} 在 v3 Placement 里没有对应值，置 UNSPECIFIED（原始值保留于 tencent.render）",
    })
  }
  // ---- 颜色（主色 = gradient_colors[0] ?? color；渐变 = gradient_colors 双端）----
  let mut color_argb : UInt32? = None
  let mut gradient : @v3.TextGradient? = None
  if c.str_color_info_json != "" {
    // 主色：parse_primary_color 已按官方顺序（gradient_colors[0] 优先、color 回退）
    match @sem.parse_primary_color(c.str_color_info_json) {
      Some(hex) =>
        match @sem.parse_hex_rgb(hex) {
          Some(col) => color_argb = Some(col)
          None =>
            losses.push({
              field_path: "\{tag}.str_color_info_json",
              reason: "主色=\"\{hex}\" 不是合法 6 位 hex，不置 color_argb",
            })
        }
      None =>
        losses.push({
          field_path: "\{tag}.str_color_info_json",
          reason: "str_color_info_json 不是合法 JSON 对象或没有可用的 gradient_colors/color，不置 color_argb",
        })
    }
    // 渐变：只有两个合法端点且不同才建标准 TextGradient
    match @sem.parse_gradient_pair(c.str_color_info_json) {
      Some((left, right)) =>
        match (@sem.parse_hex_rgb(left), @sem.parse_hex_rgb(right)) {
          (Some(l), Some(r)) =>
            if @sem.is_gradient(l, r) {
              gradient = Some(@color.gradient_two(l, r))
            }
          _ => ()
        }
      None => ()
    }
  }
  // ---- 语义体 ----
  let data_sem : @v3.Danmaku = {
    time: match position_ms {
      Some(ms) => Some({ position_ms: ms, duration_ms: None, })
      None => None
    },
    author: Some({
      id: Some({ domain: @sem.TENCENT_PLATFORM, id: author_id, }),
    }),
    classification: Some({ tags: [], }),
    appearance: Some({
      placement,
      font: Some({
        size_px: None,
        color_argb,
        opacity: None,
        gradient, bold: None,
      }),
    }),
    content: Some({ body: @v3.DanmakuContent_Body::Text(c.s_content) }),
    send_time,
  }
  let record : @v3.DanmakuRecord = {
    id: record_id,
    data: Some(data_sem),
    content_digest: Some(@digest.semantic_digest(data_sem)),
  }
  let extensions = pb_build_extensions(c, id_str != "0", author_id != "anonymous")
  if id_str != "0" {
    extensions.push(@json_ext.make_platform_id_ext(@sem.TENCENT_PLATFORM, id_str))
  }
  let semantic_fidelity = if losses
    .iter()
    .any(l => l.field_path.has_prefix(tag + ".")) {
    @v3.FIDELITY_PARTIAL
  } else {
    @v3.FIDELITY_EXACT_SEMANTIC
  }
  let origin : @v3.OriginRecord = {
    id: origin_id,
    platform: @sem.TENCENT_PLATFORM,
    format: "tencent.pb",
    source_media: Some(source_media),
    source_danmaku: Some({ domain: @sem.TENCENT_PLATFORM, id: id_str, }),
    source_author: Some({ domain: @sem.TENCENT_PLATFORM, id: author_id, }),
    adapter_id: TENCENT_PB_ID,
    adapter_version: TENCENT_PB_ADAPTER_VERSION,
    fidelity: Some({
      byte_fidelity: @v3.FIDELITY_EXACT_BYTE,
      semantic_fidelity,
      note: None,
    }),
    imported_at_ms: None,
    extensions,
  }
  let link : @v3.OriginLink = {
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
  }
  Some({ record, origin, link })
}


///| 统一流式接口：所有 adapter 都以 parse_stream(self) 创建有状态会话。
pub impl @adapter_api.StreamParsable for TencentPbAdapter with fn new_stream(self) -> @adapter_api.ChunkAccumulatingStream {
  @adapter_api.ChunkAccumulatingStream::new(self)
}

///|
pub impl @adapter_api.DanmakuAdapter for TencentPbAdapter with fn import_bytes_with_config(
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
    Some(id) => TencentPbAdapter::with_media_id(id)
    None => self
  }
  @adapter_api.DanmakuAdapter::import_bytes(target, bytes, idp)
}
