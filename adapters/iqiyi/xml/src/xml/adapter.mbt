// iQiyi（爱奇艺）弹幕 XML 适配器。
//
// v2 参照：git show main:src/adapters/iqiyi.ts（IqiyiAdapter）。
// 官方参照（2026-11-29）：PC 播放器 `barrage.17.114.js`（BarrageType 枚举 /
// contentType 定位 / validateAndFormatColor / normalizeEffect / parseBarrageColor）
// + Android APK `Danmu.proto`（字段名与编号唯一权威来源）。
//
// 输入：`.z` 段经 zlib 解压后的明文 XML（`<danmu><code/><data><entry><int/><list/>
// <bulletInfo>…</bulletInfo></list></entry></data><sum/><validSum/><duration/><ts/>
// <makeVersion/></danmu>`）。**解压与格式判别不在本适配器内**（外部统一解析器负责）。
// 字段语义与去向见 ../common（adapters/iqiyi/common/src/sem/sem.mbt）头注释的字段去向总表。
//
// 保真：
// - 原始字节整块内嵌 BlobAttachment（EXACT_BYTE），记录级 ByteRange 定位。
// - 全部原始字段值（实体解码前后各一份）进扩展载荷 → EXACT_SEMANTIC。
// - `font` 不是字号 → 不发 size_px（官方渲染不读该字段）；`opacity`(0-10) 无官方语义
//   → 不进 FontStyle.opacity（v3 尺度为 0-100）。两者原值都保留在扩展里。
// - `contentType` 越界（305/10/未知）→ PLACEMENT_UNSPECIFIED + FieldLoss（不静默折叠）。
// - 空文本弹幕跳过（validate_record 拒绝 EMPTY_TEXT）→ FieldLoss + PARTIAL。
// - send_time：旧 XML 无 `addTime` 字段，用 contentId 前 13 位（毫秒时间戳）推导，
//   并在 note 注明来源；contentId 不可解析时置空，绝不用导入时刻伪造。
//
// 反向转换器（语义对齐计划 §22/§23/§27）：每条 <bulletInfo> 内的 <danAny> 子元素为
// 载体（官方解析器只按名取已知元素，未知元素被忽略）——"lossy" 或 hex(DanmakuRecord)。

///|
pub const IQIYI_XML_ID : String = "dan_any.adapter.iqiyi-xml"

///|
const IQIYI_XML_ADAPTER_VERSION : String = "0.1.0"

///|
/// iQiyi 弹幕 XML 适配器
#derive(Eq)
pub struct IqiyiXmlAdapter {
  /// 媒体编号（v2 IqiyiAdapter 第二参数 tvid，可空；文件不携带）
  tvid : String
}

///|
pub fn IqiyiXmlAdapter::new() -> Self {
  { tvid: "", }
}

///|
/// 指定媒体编号（tvid）——对齐 v2 `IqiyiAdapter(xml, tvid)` 入参，
/// 参与 origin_id_v1 的媒体身份材料。
pub fn IqiyiXmlAdapter::with_media_id(tvid : String) -> Self {
  { tvid, }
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
pub impl @adapter_api.DanmakuAdapter for IqiyiXmlAdapter with fn info(self) -> @adapter_api.AdapterInfo {
  ignore(self)
  { id: IQIYI_XML_ID, version: IQIYI_XML_ADAPTER_VERSION, platform: "iqiyi", carrier: "xml", format_version: None, source: None, }
}

///|
/// 检测：已解压明文里同时出现 <danmu 与 bulletInfo（提示性；仍以解析为准）
pub impl @adapter_api.DanmakuAdapter for IqiyiXmlAdapter with fn detect(
  self,
  bytes : Bytes,
) -> Bool {
  ignore(self)
  let r : Result[Bool, Error] = Ok(
    match bytes_to_string(bytes) {
      s => {
        let head = if s.length() > 4096 {
          s[:4096].to_owned()
        } else {
          s
        }
        contains_sub(head, "<danmu") && contains_sub(head, "bulletInfo")
      }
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
/// 朴素子串包含判断（不依赖 String::find 的签名差异）
fn contains_sub(hay : String, needle : String) -> Bool {
  let hn = hay.length()
  let nn = needle.length()
  if nn == 0 {
    return true
  }
  if nn > hn {
    return false
  }
  let mut i = 0
  while i + nn <= hn {
    let mut k = 0
    let mut ok = true
    while k < nn {
      match hay.get_char(i + k) {
        Some(a) =>
          match needle.get_char(k) {
            Some(b) =>
              if a != b {
                ok = false
                break
              }
            None => {
              ok = false
              break
            }
          }
        None => {
          ok = false
          break
        }
      }
      k += 1
    }
    if ok {
      return true
    }
    i += 1
  }
  false
}

///|
/// 扩展载荷构建
fn ext(
  _platform : String,
  payload_type : String,
  data : String,
) -> @v3.ExtensionPayload {
  {payload_type,data: utf8(data), }
}

///|
/// 取 bullet 字段文本（缺失 → ""）
fn f(b : IqiyiXmlBullet, name : String) -> String {
  match b.fields.get(name) {
    Some(v) => v
    None => ""
  }
}

///|
/// 取 user 子元素文本（缺失 → ""）
fn fu(b : IqiyiXmlBullet, name : String) -> String {
  match b.user.get(name) {
    Some(v) => v
    None => ""
  }
}

///|
/// 全部原始字段 → JSON（实体解码后的值；未单独建模的字段全在此）

///|
pub impl @adapter_api.DanmakuAdapter for IqiyiXmlAdapter with fn import_bytes(
  self,
  bytes : Bytes,
  idp : &@identity.RecordIdProvider,
) -> @v3.DanmakuBundle raise {
  let doc = parse_iqiyi_xml(bytes)
  if doc.code != "" && doc.code != "A00000" {
    raise @adapter_api.AdapterError::MalformedInput(
      "iQiyi 响应 code=\{doc.code}（官方要求 A00000）",
    )
  }
  let records : Array[@v3.DanmakuRecord] = []
  let origins : Array[@v3.OriginRecord] = []
  let origin_metas : Array[@v3.OriginMeta] = []
  let links : Array[@v3.OriginLink] = []
  let signals : Array[@v3.WeightSignal] = []
  let losses : Array[@v3.FieldLoss] = []
  let notes : Array[String] = []
  notes.push(
    "XML 源无 addTime 字段：send_time 由 contentId 前 13 位（毫秒时间戳）推导；不可解析时置空，绝不用导入时刻伪造",
  )
  notes.push(
    "font 不是字号（官方渲染不读该字段，实为样式组合 ID）→ 不发 size_px；opacity 取值域 0-10 无官方语义 → 不进 FontStyle.opacity",
  )
  notes.push(
    "定位依据是 contentType（官方 fixedPosition），不是 position；两者不一致时记 FieldLoss",
  )
  // ---- 词法归一化修复（非严格 XML 的输入）：不静默，逐项上报 ----
  if doc.repair_note != "" {
    notes.push(
      "XML 词法归一化：\{doc.repair_note}（原始字节仍由 EXACT_BYTE 附件完整保留）",
    )
  }
  // ---- 产物标记 / 升级标记 ----
  if doc.client_tag is Some(tag) {
    notes.push(
      "检测到 dan_any 产物标记（<dan_any>）：client=\{tag.client} impl=\{tag.impl_} version=\{tag.version} transformer=\{tag.transformer} \{tag.transformer_version}",
    )
  }
  let upgrade_tip_ext : @v3.ExtensionPayload? = match doc.danuni_tip {
    Some(tip) => {
      notes.push(
        "检测到 dan-any v1/v2 版本标记（danuni tip）：version=\{tip.version} data=\{tip.data}；运行时检出有损的记录反向导出将带显式有损标记",
      )
      Some(
        ext(
          "danuni",
          @sem.IQIYI_UPGRADE_TIP_TYPE,
          @json_ext.jobj([
            ("meassage", @json.Json::string(tip.meassage)),
            ("version", @json.Json::string(tip.version)),
            ("data", @json.Json::string(tip.data)),
          ]).stringify(),
        ),
      )
    }
    None => None
  }
  // ---- 段级文档元数据 ----
  let doc_ext : @v3.ExtensionPayload = ext(
    @sem.IQIYI_PLATFORM,
    @sem.IQIYI_EXT_DOC,
    @json_ext.jobj([
      ("code", @json.Json::string(doc.code)),
      ("sum", @json.Json::string(doc.sum)),
      ("valid_sum", @json.Json::string(doc.valid_sum)),
      ("duration", @json.Json::string(doc.duration)),
      ("ts", @json.Json::string(doc.ts)),
      ("make_version", @json.Json::string(doc.make_version)),
    ]).stringify(),
  )
  // ---- 媒体标识 ----
  let source_media : @v3.MediaIdentifier = {
    platform: @sem.IQIYI_PLATFORM,
    media_id: self.tvid,
  }
  // ---- 第一遍：收集各 scoreLevel 档的 like/diss 净分（v2 百分位阈值需要全量）----
  let s1 : Array[Int32] = []
  let s2 : Array[Int32] = []
  let s3 : Array[Int32] = []
  @progress.begin_import_batch(doc.bullets.length())
  for b in doc.bullets {
    @progress.report_advance()
    let score = @sem.like_diss_score(
      int_or(f(b, "likeCount"), 0),
      int_or(f(b, "plusCount"), 0),
      int_or(f(b, "dissCount"), 0),
    )
    match int_or(f(b, "scoreLevel"), 0) {
      1 => s1.push(score)
      2 => s2.push(score)
      3 => s3.push(score)
      _ => ()
    }
  }
  @progress.finish_import_batch()
  let p1 = @sem.percentile_950(sort_ints(s1))
  let p2 = @sem.percentile_950(sort_ints(s2))
  let p3 = @sem.percentile_950(sort_ints(s3))
  // ---- 第二遍：逐条映射 ----
  let mut index = 0
  let id_tracker = @identity.DigestOriginTracker::new()
  for b in doc.bullets {
    let tag = "[\{index}]"
    let losses_before = losses.length()
    let content_id = f(b, "contentId")
    // ---- 反向转换器载体 ----
    let dan_any_str = match b.fields.get("danAny") {
      Some(s) => s
      None => ""
    }
    let uid = fu(b, "uid")
    let author_id_str = if uid == "" { "anonymous" } else { uid }
    let base_extensions : Array[@v3.ExtensionPayload] = []
    base_extensions.push(doc_ext)
    match upgrade_tip_ext {
      Some(t) => base_extensions.push(t)
      None => ()
    }
    match @sem.decode_dan_any(dan_any_str) {
      @sem.DanAnyDecodeResult::Lossy =>
        raise @adapter_api.AdapterError::LossyReimportRejected(
          "iqiyi \{tag} 有损转换产物不允许反向还原（contentId=\{content_id}）",
        )
      @sem.DanAnyDecodeResult::Invalid(reason) =>
        raise @adapter_api.AdapterError::MalformedInput(
          "iqiyi \{tag} \{reason}",
        )
      @sem.DanAnyDecodeResult::Restored(restored) => {
        records.push(restored)
        let origin_extensions = restore_origin_extensions(b, [])
        let _restored_meta_idx = @json_ext.intern_origin_meta(origin_metas, {
          platform: @sem.IQIYI_PLATFORM,
          format: "iqiyi.xml",
          source_media: if self.tvid != "" { Some({ platform: @sem.IQIYI_PLATFORM, media_id: self.tvid }) } else { None },
          adapter_id: IQIYI_XML_ID,
          adapter_version: IQIYI_XML_ADAPTER_VERSION,
          default_fidelity: None,
          extensions: base_extensions,
        })
        let (origin, link) = @dan_any.build_restored_origin(
          platform=@sem.IQIYI_PLATFORM,
          format="iqiyi.xml",
          adapter_id=IQIYI_XML_ID,
          adapter_version=IQIYI_XML_ADAPTER_VERSION,
          restored~,
          media_id=self.tvid,
          ordinal=index,
          locator=Some({
            locator: @v3.RecordLocator_Locator::ByteRange({
              offset: b.byte_offset.to_uint64(),
              length: b.byte_length.to_uint64(),
            }),
          }),
          extra_extensions=origin_extensions,
          meta_index=_restored_meta_idx,
        )
        origins.push(origin)
        links.push(link)
        index += 1
        continue
      }
      @sem.DanAnyDecodeResult::Empty => ()
    }
    // ---- 内容 ----
    let content = f(b, "content")
    if content == "" {
      losses.push({
        field_path: "\{tag}.content",
        reason: "空文本弹幕已跳过（标准模型拒绝空内容），原始字节保留",
      })
      index += 1
      continue
    }
    // ---- 时间（showTime 整数秒 → 毫秒）----
    let position_ms : UInt32? = match @sem.seconds_to_ms(f(b, "showTime")) {
      Some(ms) => Some(ms)
      None => {
        losses.push({
          field_path: "\{tag}.showTime",
          reason: "showTime 缺失或非法（\{f(b, "showTime")}），time 置空",
        })
        None
      }
    }
    // ---- 发送时间（contentId 前 13 位）----
    let send_time : @protobuf.Timestamp? = match
      @sem.timestamp_from_content_id(content_id) {
      Some(ms) => Some(@sem.ms_to_timestamp(ms))
      None => {
        losses.push({
          field_path: "\{tag}.contentId",
          reason: "contentId 无法推导发送时间，send_time 置空",
        })
        None
      }
    }
    // ---- 定位（contentType 为准）----
    let ct_raw = int_or(f(b, "contentType"), 0)
    let placement = @sem.content_type_to_placement(ct_raw)
    if !@sem.is_known_content_type(ct_raw) {
      losses.push({
        field_path: "\{tag}.contentType",
        reason: "contentType=\{ct_raw}（\{@sem.content_type_family(ct_raw)}）无 v3 对应位置，置 UNSPECIFIED，原始值保留于 iqiyi.extra",
      })
    }
    // position 与 contentType 不一致（官方渲染读 contentType）
    let pos_raw = int_or(f(b, "position"), 0)
    // 官方渲染读 contentType；比较原始 position 与原始 contentType
    // （之前拿规范化 placement 反过来比 position，导致 8/8 误报、0/8 漏报）
    if ct_raw != pos_raw && placement != @v3.PLACEMENT_UNSPECIFIED {
      losses.push({
        field_path: "\{tag}.position",
        reason: "position=\{pos_raw} 与 contentType=\{ct_raw} 不一致；v3 以 contentType 为准，原值保留于 iqiyi.position",
      })
    }
    // ---- 颜色（严格 6 位 hex；非法回退 0xFFFFFF）----
    let color : UInt32 = match @sem.parse_color_argb(f(b, "color")) {
      Some(c) => c
      None => {
        losses.push({
          field_path: "\{tag}.color",
          reason: "颜色非法（\{f(b, "color")}），回退 #FFFFFF（官方 validateAndFormatColor 同行为）",
        })
        @sem.IQIYI_DEF_COLOR
      }
    }
    // ---- 高级/特效（specialEffectType ∈ 1/2/3）----
    let effect_raw = int_or(f(b, "specialEffectType"), 0)
    let is_effect = @sem.is_effect_type(effect_raw)
    let tags : Array[@v3.Tag] = []
    if is_effect {
      tags.push(@v3.Tag::TAG_ADVANCED)
    }
    // 回复关系：parentId ≠ 0 → 交互弹幕（关系由 Processing 建，adapter 只打 tag）
    let parent_id = f(b, "parentId")
    if parent_id != "" && parent_id != "0" {
      tags.push(@v3.Tag::TAG_INTERACTIVE)
    }
    let content_body : @v3.DanmakuContent_Body = if is_effect {
      // 高级弹幕：原始文本进 Native（自带渲染语义），同时保留原文可读
      @v3.DanmakuContent_Body::Native(utf8(content))
    } else {
      @v3.DanmakuContent_Body::Text(content)
    }
    // ---- 语义体 ----
    let data_sem : @v3.Danmaku = {
      time: match position_ms {
        Some(ms) => Some({ position_ms: ms, duration_ms: None, })
        None => None
      },
      author: Some({
        id: Some({ domain: @sem.IQIYI_PLATFORM, id: author_id_str, }),
      }),
      classification: Some({ tags, }),
      appearance: Some({
        placement,
        font: Some({
          // 格式的 font 不是字号；官方字号来自用户设置 → 不发 size_px
          size_px: None,
          color_argb: Some(color),
          // opacity 0-10 无官方语义，v3 尺度是 0-100 → 不发
          opacity: None,
          gradient: None, bold: None,
        }),
      }),
      content: Some({ body: content_body, }),
      send_time,
    }
    let record_id = idp.new_record_id()
    let content_digest = @digest.semantic_digest(data_sem)
    let identity_cid = if content_id != "" {
      content_id
    } else {
      id_tracker.next_fallback_danmaku_id(content_digest)
    }
    let origin_id = @identity.origin_id_v1(
      @sem.IQIYI_PLATFORM,
      media_id=self.tvid,
      danmaku_id=identity_cid,
      author_id=author_id_str,
    )
    records.push({
      id: record_id,
      data: Some(data_sem),
      content_digest: Some(content_digest),
    })
    // ---- weight（v2 阈值表）----
    let like_count = int_or(f(b, "likeCount"), 0)
    let plus_count = int_or(f(b, "plusCount"), 0)
    let diss_count = int_or(f(b, "dissCount"), 0)
    let score_level = int_or(f(b, "scoreLevel"), 0)
    let weight = @sem.level_to_weight(
      score_level,
      @sem.like_diss_score(like_count, plus_count, diss_count),
      p1,
      p2,
      p3,
    )
    ignore(weight)
    // ---- 扩展 ----
    let extensions = restore_origin_extensions(b, [])
    let _origin_pid = content_id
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
        platform: @sem.IQIYI_PLATFORM,
        format: "iqiyi.xml",
        source_media: Some(source_media),
        adapter_id: IQIYI_XML_ID,
        adapter_version: IQIYI_XML_ADAPTER_VERSION,
        default_fidelity: _default_fid,
        extensions: base_extensions,
      })
      let _rec_fid = if _eff_fid == _default_fid { None } else { _eff_fid }
      origins.push({
        id: origin_id,
        meta_index: _meta_idx,
        source_danmaku: if content_id != "" {
        Some({ domain: @sem.IQIYI_PLATFORM, id: content_id })
      } else {
        None
      },
        source_author: Some({ domain: @sem.IQIYI_PLATFORM, id: author_id_str, }),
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
            locator: @v3.RecordLocator_Locator::ByteRange({
              offset: b.byte_offset.to_uint64(),
              length: b.byte_length.to_uint64(),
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
    header: None,
    dedupe_report: None,
    origin_metas,
  }
}

///|
/// 十进制串 → Int（缺失/非法 → dflt）
fn int_or(s : String, dflt : Int32) -> Int32 {
  match @sem.parse_int_str(s) {
    Some(v) => v
    None => dflt
  }
}

///|
/// 升序排序（标准库 Array::sort，不重复实现排序算法）
fn sort_ints(a : Array[Int32]) -> Array[Int32] {
  let out : Array[Int32] = []
  for v in a {
    out.push(v)
  }
  out.sort()
  out
}

///|
/// 构建 origin 扩展（原始字段全量保留）
fn restore_origin_extensions(
  b : IqiyiXmlBullet,
  base : Array[@v3.ExtensionPayload],
) -> Array[@v3.ExtensionPayload] {
  let out : Array[@v3.ExtensionPayload] = []
  for e in base {
    out.push(e)
  }
  // 全部原始字段（含未建模字段 + danAny 载体除外）
  let raw_pairs : Array[(String, @json.Json)] = []
  for k in b.fields.keys() {
    if k == "danAny" {
      continue
    }
    match b.fields.get(k) {
      Some(v) => raw_pairs.push((k, @json.Json::string(v)))
      None => ()
    }
  }
  out.push(
    ext(@sem.IQIYI_PLATFORM, @sem.IQIYI_EXT_RAW, @json_ext.jobj(raw_pairs).stringify()),
  )
  // userInfo 全量
  let user_pairs : Array[(String, @json.Json)] = []
  for k in b.user.keys() {
    match b.user.get(k) {
      Some(v) => user_pairs.push((k, @json.Json::string(v)))
      None => ()
    }
  }
  if user_pairs.length() > 0 {
    out.push(
      ext(
        @sem.IQIYI_PLATFORM,
        @sem.IQIYI_EXT_USER,
        @json_ext.jobj(user_pairs).stringify(),
      ),
    )
  }
  // minVersion（结构化子元素，必须单独持久化，否则往返丢失）
  let mv_pairs : Array[(String, @json.Json)] = []
  for k in b.min_version.keys().to_array() {
    match b.min_version.get(k) {
      Some(v) => mv_pairs.push((k, @json.Json::string(v)))
      None => ()
    }
  }
  if mv_pairs.length() > 0 {
    out.push(
      ext(
        @sem.IQIYI_PLATFORM,
        @sem.IQIYI_EXT_MIN_VERSION,
        @json_ext.jobj(mv_pairs).stringify(),
      ),
    )
  }
  out
}


///| 统一流式接口：所有 adapter 都以 parse_stream(self) 创建有状态会话。
pub impl @adapter_api.StreamParsable for IqiyiXmlAdapter with fn new_stream(self) -> @adapter_api.ChunkAccumulatingStream {
  @adapter_api.ChunkAccumulatingStream::new(self)
}

///|
pub impl @adapter_api.DanmakuAdapter for IqiyiXmlAdapter with fn import_bytes_with_config(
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
    Some(id) => IqiyiXmlAdapter::with_media_id(id)
    None => self
  }
  @adapter_api.DanmakuAdapter::import_bytes(target, bytes, idp)
}
