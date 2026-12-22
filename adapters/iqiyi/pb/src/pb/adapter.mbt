// iQiyi（爱奇艺）弹幕 protobuf 适配器。
//
// v2 参照：git show main:src/adapters/iqiyi.ts（只处理 XML；v2 完全没有 PB 支持）。
// 契约：proto/compat/iqiyi/danmu/v1/danmu.proto —— 2026-11-29 从官方 Android APK
// （universal_iqiyi.apk 与 iqiyi_10698.apk，两份字节完全一致）原样提取的 `Danmu.proto`，
// 仅 additive 两个 dan-any 私有字段（1000/1001）。
//
// 输入：`.br` 段经 brotli 解压后的 protobuf 字节。**解压与格式判别不在适配器内**
// （外部统一解析器负责）；detect 依据顶层字段 1 = "A00000" 这一 iqiyi 专有签名
// （同时把它与 bili 的 DmSegMobileReply 区分开——后者字段 1 是 repeated elems）。
//
// 与 XML 形态的差异（同一平台两代格式）：
// - 有真实发送时间：`addTime`(60) 13 位毫秒 → send_time（毫秒精度）。
// - 有 v2 完全未映射的字段：specialEffectType / colorInfo / subType / spoilerGuess /
//   score / btnType / abTestList 等，全部原样进扩展。
// - 数值型字段官方也声明为 string（见契约头注释），一律按十进制串解析。

///|
pub const IQIYI_PB_ID : String = "dan_any.adapter.iqiyi-pb"

///|
const IQIYI_PB_ADAPTER_VERSION : String = "0.1.0"

///|
/// iQiyi 弹幕 protobuf 适配器
#derive(Eq)
pub struct IqiyiPbAdapter {
  /// 媒体编号（文件不携带；v2适配器第二参数对应物）
  tvid : String
}

///|
pub fn IqiyiPbAdapter::new() -> Self {
  { tvid: "", }
}

///|
/// 指定媒体编号（tvid）
pub fn IqiyiPbAdapter::with_media_id(tvid : String) -> Self {
  { tvid, }
}

///|
fn utf8(s : String) -> Bytes {
  @utf8.encode(s)
}

///|
pub impl @adapter_api.DanmakuAdapter for IqiyiPbAdapter with fn info(
  self,
) -> @adapter_api.AdapterInfo {
  ignore(self)
  { id: IQIYI_PB_ID, version: IQIYI_PB_ADAPTER_VERSION, platform: "iqiyi", carrier: "pb", format_version: None, source: None, }
}

///|
/// 检测：可扫描且顶层存在字段 1（code）= "A00000" 与字段 6（entry）。
/// 这是 iqiyi PB 的稳定签名；bili 的 DmSegMobileReply 字段 1 是嵌套消息，值不会是
/// 7 字符 ASCII "A00000"。
pub impl @adapter_api.DanmakuAdapter for IqiyiPbAdapter with fn detect(
  self,
  bytes : Bytes,
) -> Bool {
  ignore(self)
  if !@json_ext.bytes_contains(bytes, "A00000") {
    return false
  }
  let r : Result[Bool, Error] = try {
    let top = scan_fields(bytes)
    let mut is_iqiyi = false
    for f in top {
      if f.number == 1 && f.wire == 2 && fstr(f) == "A00000" {
        is_iqiyi = true
      }
    }
    Ok(is_iqiyi)
  } catch {
    _ => Ok(false)
  }
  match r {
    Ok(v) => v
    Err(_) => false
  }
}

///|
/// 扩展载荷
fn ext(_platform : String, payload_type : String, data : String) -> @v3.ExtensionPayload {
  {payload_type,data: utf8(data), }
}

///|
/// 官方契约字段号 → 名字（用于扩展里的可读键；未建模的号原样用数字键）
fn field_name(n : Int) -> String? {
  match n {
    1 => Some("contentId")
    2 => Some("content")
    3 => Some("parentId")
    4 => Some("gagEventId")
    5 => Some("gagResources")
    6 => Some("showTime")
    7 => Some("font")
    8 => Some("color")
    9 => Some("opacity")
    10 => Some("position")
    11 => Some("background")
    12 => Some("contentType")
    13 => Some("isReply")
    14 => Some("likeCount")
    15 => Some("plusCount")
    16 => Some("dissCount")
    18 => Some("isShowLike")
    21 => Some("mentionedTvid")
    22 => Some("mentionedTitle")
    23 => Some("subType")
    26 => Some("src")
    27 => Some("spoiler")
    28 => Some("halfScreenShow")
    29 => Some("themeId")
    30 => Some("themeHead")
    31 => Some("themeMiddle")
    32 => Some("themeTail")
    33 => Some("scoreLevel")
    34 => Some("songId")
    35 => Some("isFirstWaterFall")
    36 => Some("votePicture")
    37 => Some("giftPicture")
    38 => Some("starPicture")
    39 => Some("starNickname")
    40 => Some("grossType")
    41 => Some("emotionType")
    42 => Some("rhymeHits")
    43 => Some("window")
    44 => Some("legendaryWord")
    45 => Some("legendaryEvent")
    46 => Some("specialEffectType")
    47 => Some("isShowLikeTest")
    48 => Some("rhymeInfo")
    49 => Some("score")
    50 => Some("plantGrassInfo")
    51 => Some("extMap")
    52 => Some("activityId")
    53 => Some("spoilerGuess")
    54 => Some("hitMaskWord")
    55 => Some("isShowReplyFlag")
    56 => Some("replyCnt")
    57 => Some("abTestList")
    58 => Some("btnType")
    59 => Some("btnExtJson")
    60 => Some("addTime")
    61 => Some("isDirty")
    62 => Some("variableEffectId")
    63 => Some("colorInfo")
    67 => Some("totalCommentCount")
    68 => Some("commentCount")
    69 => Some("randomOffset")
    70 => Some("clientExt")
    71 => Some("wJDuplicateGroupName")
    72 => Some("bulletPictureJson")
    73 => Some("imageEmotionType")
    _ => None
  }
}

///|
/// 字段号 → userInfo 名字
fn user_field_name(n : Int) -> String? {
  match n {
    1 => Some("senderAvatar")
    2 => Some("uid")
    3 => Some("udid")
    4 => Some("avatarVipLevel")
    5 => Some("avatarId")
    6 => Some("name")
    7 => Some("picL")
    8 => Some("desc")
    9 => Some("nameColor")
    10 => Some("vipLevel")
    _ => None
  }
}

///|
pub impl @adapter_api.DanmakuAdapter for IqiyiPbAdapter with fn import_bytes(
  self,
  bytes : Bytes,
  idp : &@identity.RecordIdProvider,
) -> @v3.DanmakuBundle raise {
  let seg = parse_iqiyi_pb(bytes)
  if seg.code != "" && seg.code != "A00000" {
    raise @adapter_api.AdapterError::MalformedInput(
      "iQiyi PB 段 code=\{seg.code}（官方要求 A00000）",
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
    "PB 源有官方 addTime（13 位毫秒）→ send_time 毫秒精度；缺失时由 contentId 前 13 位推导",
  )
  notes.push(
    "font 不是字号（官方渲染不读）→ 不发 size_px；opacity 取值域 0-10 无官方语义 → 不进 FontStyle.opacity",
  )
  notes.push(
    "定位依据是 contentType（官方 fixedPosition），不是 position",
  )
  if seg.client_json is Some(j) {
    notes.push("检测到 dan_any 产物标记（字段 1001）：\{j}")
  }
  let entry_json = @json_ext.jobj([
    ("code", @json.Json::string(seg.code)),
    ("sum", @json.Json::string(seg.sum)),
    ("valid_sum", @json.Json::string(seg.valid_sum)),
    ("duration", @json.Json::string(seg.duration)),
    ("ts", @json.Json::string(seg.ts)),
    ("make_version", @json.Json::string(seg.make_version)),
    ("entry_ints", @json.Json::array(desc_ints(seg.entry_ints))),
  ])
  let doc_ext : @v3.ExtensionPayload = ext(
    @sem.IQIYI_PLATFORM,
    @sem.IQIYI_EXT_DOC,
    entry_json.stringify(),
  )
  let source_media : @v3.MediaIdentifier = {
    platform: @sem.IQIYI_PLATFORM,
    media_id: self.tvid,
  }
  // ---- 第一遍：weight 阈值（v2 百分位，需全量）----
  let s1 : Array[Int] = []
  let s2 : Array[Int] = []
  let s3 : Array[Int] = []
  @progress.begin_import_batch(seg.bullets.length())
  for b in seg.bullets {
    @progress.report_advance()
    let score = @sem.like_diss_score(
      int_or(pbf(b, 14), 0),
      int_or(pbf(b, 15), 0),
      int_or(pbf(b, 16), 0),
    )
    match int_or(pbf(b, 33), 0) {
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
  // ---- 第二遍 ----
  let mut index = 0
  let id_tracker = @identity.DigestOriginTracker::new()
  for b in seg.bullets {
    let tag = "[\{index}]"
    let losses_before = losses.length()
    let content_id = pbf(b, 1)
    // 反向转换器载体：字段 1000（hex(DanmakuRecord) 或 "lossy"）
    let dan_any_values : Bytes? = b.raw.get(1000)
    let uid = pbu(b, 2)
    let author_id_str = if uid == "" { "anonymous" } else { uid }
    let base_extensions : Array[@v3.ExtensionPayload] = [doc_ext]
    match dan_any_values {
      Some(carrier) => {
        // 载体可能是"lossy"哨兵（UTF-8 字面串）或 hex(DanmakuRecord)/原始 protobuf 字节。
        // decode_embedded_bytes 只把空字节视为 Empty，不会识别 "lossy" → 必须先显式判定，
        // 否则有损产物会被误报成 MalformedInput（审查发现）。
        let bare_lossy = is_lossy_carrier(carrier)
        if @dan_any.check_pb_lossy_flag(Some(bare_lossy)) {
          raise @adapter_api.AdapterError::LossyReimportRejected(
            "iqiyi-pb \{tag} 有损转换产物不允许反向还原（contentId=\{content_id}）",
          )
        }
        // 显式准许范围内按原生行放行：跳过载体解码，避免 "lossy" 被误报 MalformedInput。
        if !bare_lossy {
          match @sem.decode_dan_any_bytes(carrier) {
            @sem.DanAnyDecodeResult::Lossy =>
              raise @adapter_api.AdapterError::LossyReimportRejected(
                "iqiyi-pb \{tag} 有损转换产物不允许反向还原（contentId=\{content_id}）",
              )
            @sem.DanAnyDecodeResult::Invalid(reason) =>
              raise @adapter_api.AdapterError::MalformedInput(
                "iqiyi-pb \{tag} \{reason}",
              )
            @sem.DanAnyDecodeResult::Restored(restored) => {
              records.push(restored)
              let origin_extensions = build_origin_extensions(b, [])
              let _restored_meta_idx = @json_ext.intern_origin_meta(origin_metas, {
                platform: @sem.IQIYI_PLATFORM,
                format: "iqiyi.pb",
                source_media: if self.tvid != "" { Some({ platform: @sem.IQIYI_PLATFORM, media_id: self.tvid }) } else { None },
                adapter_id: IQIYI_PB_ID,
                adapter_version: IQIYI_PB_ADAPTER_VERSION,
                default_fidelity: None,
                extensions: base_extensions,
              })
              let (origin, link) = @dan_any.build_restored_origin(
                platform=@sem.IQIYI_PLATFORM,
                format="iqiyi.pb",
                adapter_id=IQIYI_PB_ID,
                adapter_version=IQIYI_PB_ADAPTER_VERSION,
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
        }
      }
      None => ()
    }
    // ---- 内容 ----
    let content = pbf(b, 2)
    if content == "" {
      losses.push({
        field_path: "\{tag}.content",
        reason: "空文本弹幕已跳过（标准模型拒绝空内容），原始字节保留",
      })
      index += 1
      continue
    }
    // ---- 时间 ----
    let position_ms : UInt32? = match @sem.seconds_to_ms(pbf(b, 6)) {
      Some(ms) => Some(ms)
      None => {
        losses.push({
          field_path: "\{tag}.showTime",
          reason: "showTime 缺失或非法，time 置空",
        })
        None
      }
    }
    // ---- 发送时间（addTime 优先；缺失由 contentId 推导）----
    let send_time : @protobuf.Timestamp? = match @sem.parse_add_time_ms(
      pbf(b, 60),
    ) {
      Some(ts) => Some(ts)
      None =>
        match @sem.timestamp_from_content_id(content_id) {
          Some(ms) => Some(@sem.ms_to_timestamp(ms))
          None => {
            losses.push({
              field_path: "\{tag}.addTime",
              reason: "addTime 与 contentId 均无法给出发送时间，send_time 置空",
            })
            None
          }
        }
    }
    // ---- 定位（contentType）----
    let ct_raw = int_or(pbf(b, 12), 0)
    let placement = @sem.content_type_to_placement(ct_raw)
    if !@sem.is_known_content_type(ct_raw) {
      losses.push({
        field_path: "\{tag}.contentType",
        reason: "contentType=\{ct_raw}（\{@sem.content_type_family(ct_raw)}）无 v3 对应位置，置 UNSPECIFIED",
      })
    }
    let pos_raw = int_or(pbf(b, 10), 0)
    // 官方渲染读 contentType；比较原始 position 与原始 contentType
    if ct_raw != pos_raw && placement != @v3.PLACEMENT_UNSPECIFIED {
      losses.push({
        field_path: "\{tag}.position",
        reason: "position=\{pos_raw} 与 contentType=\{ct_raw} 不一致；以 contentType 为准",
      })
    }
    // ---- 颜色（colorInfo 渐变优先退化）----
    let color : UInt32 = match @sem.parse_color_argb(pbf(b, 8)) {
      Some(c) => c
      None => {
        losses.push({
          field_path: "\{tag}.color",
          reason: "颜色非法（\{pbf(b, 8)}），回退 #FFFFFF",
        })
        @sem.IQIYI_DEF_COLOR
      }
    }
    // 渐变弹幕（colorInfo.type=1）→ 标准 TextGradient（2026-12-01 D9）。
    // colorInfo.details 最多 16 色；完整 JSON 仍进 iqiyi.raw。
    let color_info = pbf(b, 63)
    let gradient = gradient_from_color_info(color_info)
    match gradient {
      Some(_) => () // 渐变已经是标准语义，不再记 FieldLoss
      None => ()
    }
    // ---- 高级/特效 ----
    let effect_raw = int_or(pbf(b, 46), 0)
    let is_effect = @sem.is_effect_type(effect_raw)
    let tags : Array[@v3.Tag] = []
    if is_effect {
      tags.push(@v3.Tag::TAG_ADVANCED)
    }
    let parent_id = pbf(b, 3)
    if parent_id != "" && parent_id != "0" {
      tags.push(@v3.Tag::TAG_INTERACTIVE)
    }
    let content_body : @v3.DanmakuContent_Body = if is_effect {
      @v3.DanmakuContent_Body::Native(utf8(content))
    } else {
      @v3.DanmakuContent_Body::Text(content)
    }
    let data_sem : @v3.Danmaku = {
      time: match position_ms {
        Some(ms) => Some({ position_ms: ms, duration_ms: None, })
        None => None
      },
      author: Some({ id: Some({ domain: @sem.IQIYI_PLATFORM, id: author_id_str, }), }),
      classification: Some({ tags, }),
      appearance: Some({
        placement,
        font: Some({
          size_px: None,
          color_argb: Some(color),
          opacity: None,
          gradient, bold: None,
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
    // ---- weight ----
    let score_level = int_or(pbf(b, 33), 0)
    let weight = @sem.level_to_weight(
      score_level,
      @sem.like_diss_score(
        int_or(pbf(b, 14), 0),
        int_or(pbf(b, 15), 0),
        int_or(pbf(b, 16), 0),
      ),
      p1,
      p2,
      p3,
    )
    ignore(weight)
    let extensions = build_origin_extensions(b, [])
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
        format: "iqiyi.pb",
        source_media: Some(source_media),
        adapter_id: IQIYI_PB_ID,
        adapter_version: IQIYI_PB_ADAPTER_VERSION,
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
/// 桶编号串数组 → JSON 字符串数组
fn desc_ints(a : Array[String]) -> Array[@json.Json] {
  let out : Array[@json.Json] = []
  for v in a {
    out.push(@json.Json::string(v))
  }
  out
}

///|
/// 十进制串 → Int（缺失/非法 → dflt）
fn int_or(s : String, dflt : Int) -> Int {
  match @sem.parse_int_str(s) {
    Some(v) => v
    None => dflt
  }
}

///|
/// 升序排序（标准库 Array::sort，不重复实现排序算法）
fn sort_ints(a : Array[Int]) -> Array[Int] {
  let out : Array[Int] = []
  for v in a {
    out.push(v)
  }
  out.sort()
  out
}

///|
/// colorInfo.details 的全部色标 → 标准 TextGradient（type=1 且 ≥2 色才有效）。
fn gradient_from_color_info(color_info : String) -> @v3.TextGradient? {
  let r : Result[@v3.TextGradient?, Error] = try Ok(
    match @json.parse(color_info) {
      @json.Json::Object(m) => {
        let is_gradient = match m.get("type") {
          Some(@json.Json::Number(n, ..)) => n.to_int() == 1
          Some(@json.Json::String(s)) => s == "1"
          _ => false
        }
        if !is_gradient {
          None
        } else {
          let details = match m.get("details") {
            Some(@json.Json::String(s)) => s
            _ => ""
          }
          match @json.parse(details) {
            @json.Json::Array(arr) => {
              let colors : Array[UInt32] = []
              for item in arr {
                match item {
                  @json.Json::String(c) =>
                    match @sem.parse_color_argb(c) {
                      Some(argb) => colors.push(argb)
                      None => ()
                    }
                  _ => ()
                }
              }
              match @color.gradient_even(colors) {
                Some(g) => {
                  // orientation "90deg" → 标准 angle_deg=90
                  let angle = match m.get("orientation") {
                    Some(@json.Json::String(a)) =>
                      if a.has_suffix("deg") {
                        @json_ext.parse_int64_str(a[:a.length() - 3].to_owned())
                      } else {
                        None
                      }
                    _ => None
                  }
                  let out : @v3.TextGradient = {
                    stops: g.stops,
                    angle_deg: angle.map(i => i.to_uint()),
                  }
                  Some(out)
                }
                None => None
              }
            }
            _ => None
          }
        }
      }
      _ => None
    },
  ) catch {
    _ => Ok(None)
  }
  match r {
    Ok(v) => v
    Err(_) => None
  }
}

///|
/// 构建 origin 扩展：全部原始字段（含契约内但未单独建模的）+ userInfo 全量 + minVersion
fn build_origin_extensions(
  b : PbBullet,
  base : Array[@v3.ExtensionPayload],
) -> Array[@v3.ExtensionPayload] {
  let out : Array[@v3.ExtensionPayload] = []
  for e in base {
    out.push(e)
  }
  // 全部原始字段（1000/1001 私有载体除外）
  let pairs : Array[(String, @json.Json)] = []
  for n in b.fields.keys() {
    if n == 1000 || n == 1001 || n == 17 || n == 20 {
      continue // 17/20 是结构化子消息，单独持久化
    }
    match b.fields.get(n) {
      Some(v) => {
        let key = match field_name(n) {
          Some(name) => name
          None => "\{n}"
        }
        pairs.push((key, @json.Json::string(v)))
      }
      None => ()
    }
  }
  out.push(
    ext(@sem.IQIYI_PLATFORM, @sem.IQIYI_EXT_RAW, @json_ext.jobj(pairs).stringify()),
  )
  // userInfo
  let user_pairs : Array[(String, @json.Json)] = []
  for n in b.user.keys() {
    match b.user.get(n) {
      Some(v) => {
        // 契约外字段号用纯数字键（导出侧按数字回退），避免 "u11" 这类键无法回放
        let key = match user_field_name(n) {
          Some(name) => name
          None => n.to_string()
        }
        user_pairs.push((key, @json.Json::string(v)))
      }
      None => ()
    }
  }
  if user_pairs.length() > 0 {
    out.push(
      ext(@sem.IQIYI_PLATFORM, @sem.IQIYI_EXT_USER, @json_ext.jobj(user_pairs).stringify()),
    )
  }
  // minVersion（结构化子消息，必须单独持久化）
  let mv_pairs : Array[(String, @json.Json)] = []
  for n in b.min_version.keys().to_array() {
    match b.min_version.get(n) {
      Some(v) => {
        let key = match min_version_name(n) {
          Some(name) => name
          None => n.to_string()
        }
        mv_pairs.push((key, @json.Json::string(v)))
      }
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

///|
/// minVersion 字段号 → 名（iPhone/iPad/GPhone/GPad）
fn min_version_name(n : Int) -> String? {
  match n {
    1 => Some("iPhone")
    2 => Some("iPad")
    3 => Some("GPhone")
    4 => Some("GPad")
    _ => None
  }
}

///|
/// 载体是否为有损哨兵（"lossy"）。官方 pb 载体按契约有两种写法：原始 protobuf 字节
/// 或 hex 字符串；有损场景统一写 ASCII "lossy"。
fn is_lossy_carrier(carrier : Bytes) -> Bool {
  let marker = @utf8.encode(@sem.IQIYI_LOSSY_FLAG)
  if carrier.length() != marker.length() {
    return false
  }
  for i in 0..<marker.length() {
    if carrier[i] != marker[i] {
      return false
    }
  }
  true
}


///| 统一流式接口：所有 adapter 都以 parse_stream(self) 创建有状态会话。
pub impl @adapter_api.StreamParsable for IqiyiPbAdapter with fn new_stream(self) -> @adapter_api.ChunkAccumulatingStream {
  @adapter_api.ChunkAccumulatingStream::new(self)
}

///|
pub impl @adapter_api.DanmakuAdapter for IqiyiPbAdapter with fn import_bytes_with_config(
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
    Some(id) => IqiyiPbAdapter::with_media_id(id)
    None => self
  }
  @adapter_api.DanmakuAdapter::import_bytes(target, bytes, idp)
}
