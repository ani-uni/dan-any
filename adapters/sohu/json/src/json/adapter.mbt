// 搜狐视频（sohu / tv.sohu.com）弹幕 JSON 适配器。
//
// 字段语义与去向见 adapters/sohu/common/src/sem/sem.mbt 头注释的字段去向总表。
// envelope 判别见 envelopes.mbt，扩展载荷划分见 extensions.mbt。
//
// == 输入 ==
// 1) 完整响应：{msg,ver,status,info:{vid,pct,tt,dfopt,comments,...}}
// 2) info-only：{vid,pct,tt,dfopt,comments,...}
// 官方空分片没有 `comments` 键。
//
// == 保真 ==
// - 原始字节整块内嵌 BlobAttachment（EXACT_BYTE），记录级 Ordinal 定位。
// - 整条原始 item 无条件进 sohu.raw；原生导出逐字回放（含 t 的三种形态、dd 精度）。
// - 标准位置恒 SCROLL_RTL：官方 Web/App 当前都只实现滚动；t.p/t.m/t.s/t.l 不消费。
// - 不发 size_px/opacity/Tag/WeightSignal；fcount/star/role 原值进 sohu.signals。
// - `v` 整数秒 → position_ms；`created` 十进制秒 → send_time；非法/越界不伪造。
// - 空文本弹幕跳过（validate_record 拒绝空内容）→ FieldLoss + PARTIAL。
//
// == 反向转换器 ==
// - item.dan_any="lossy" → LossyReimportRejected
// - item.dan_any=HEX（content_digest 复核通过）→ 无损还原
// - 无 dan_any 字段：原生路径

///|
pub const SOHU_JSON_ID : String = "dan_any.adapter.sohu-json"

///|
const SOHU_ADAPTER_VERSION : String = "0.1.0"

///|
/// 搜狐视频弹幕 JSON 适配器
#derive(Eq)
pub struct SohuJsonAdapter {
  /// 媒体标识（vid）。由调用方注入；缺省时取响应里的 info.vid。
  media_id : String
}

///|
pub fn SohuJsonAdapter::new() -> Self {
  { media_id: "", }
}

///|
pub fn SohuJsonAdapter::with_media_id(media_id : String) -> Self {
  { media_id, }
}

///|
/// JSON 值 → 文本（字符串原样；数字优先用原始 repr，避免 Double 丢精度）
fn value_text(v : @jsonlib.Json) -> String {
  match v {
    @jsonlib.Json::String(s) => s
    @jsonlib.Json::Number(_, repr=Some(r)) => r
    @jsonlib.Json::Number(n, ..) => n.to_string()
    _ => ""
  }
}

///|
/// JSON 数字 → Int64（仅接受整数值）
fn json_int64_of(v : @jsonlib.Json) -> Int64? {
  match v {
    @jsonlib.Json::Number(n, ..) => {
      let i = n.to_int64()
      if i.to_double() == n {
        Some(i)
      } else {
        None
      }
    }
    _ => None
  }
}

///|
/// 源弹幕 id：`i`（官方是 19 位字符串；App 模型是 long，数字也接受）
pub fn src_danmaku_id(map : Map[String, @jsonlib.Json]) -> String {
  match map.get("i") {
    Some(v) => value_text(v)
    None => ""
  }
}

///|
/// 响应级默认颜色：info.dfopt.c（空串/缺失 → None）
fn dfopt_color_of(info : Map[String, @jsonlib.Json]) -> String? {
  match info.get("dfopt") {
    Some(@jsonlib.Json::Object(d)) =>
      match jstr_opt(d, "c") {
        Some(c) => if c.trim() == "" { None } else { Some(c) }
        None => None
      }
    _ => None
  }
}

///|
/// 响应级 vid（数字/字符串）
fn info_vid(info : Map[String, @jsonlib.Json]) -> String {
  match info.get("vid") {
    Some(v) => value_text(v)
    None => ""
  }
}

///|
pub impl @adapter_api.DanmakuAdapter for SohuJsonAdapter with fn info(
  self,
) -> @adapter_api.AdapterInfo {
  ignore(self)
  { id: SOHU_JSON_ID, version: SOHU_ADAPTER_VERSION, platform: "sohu", carrier: "json", format_version: None, source: None, }
}

///|
pub impl @adapter_api.DanmakuAdapter for SohuJsonAdapter with fn detect(
  self,
  bytes : Bytes,
) -> Bool {
  ignore(self)
  match detect_envelope(bytes) {
    Some(_) => true
    None => false
  }
}

///|
pub impl @adapter_api.DanmakuAdapter for SohuJsonAdapter with fn import_bytes(
  self,
  bytes : Bytes,
  idp : &@identity.RecordIdProvider,
) -> @v3.DanmakuBundle raise {
  let env = match detect_envelope(bytes) {
    Some(e) => e
    None => raise @adapter_api.AdapterError::UnsupportedFormat
  }
  let items = match items_of(env) {
    Some(a) => a
    None => raise @adapter_api.AdapterError::MalformedInput("info.comments 不是数组")
  }
  let info = info_object(env)
  let doc = doc_of(env)
  let doc_ext = doc_extension(doc)
  let dfopt_color = dfopt_color_of(info)
  let media_id = if self.media_id != "" {
    self.media_id
  } else {
    info_vid(info)
  }
  let records : Array[@v3.DanmakuRecord] = []
  let origins : Array[@v3.OriginRecord] = []
  let origin_metas : Array[@v3.OriginMeta] = []
  let links : Array[@v3.OriginLink] = []
  let losses : Array[@v3.FieldLoss] = []
  let notes : Array[String] = []
  let skipped : Array[(Int, @jsonlib.Json)] = []
  notes.push(
    "响应体：{msg,ver,status,info:{vid,pct,tt,dfopt,comments,dfd,pg,dg,th,count,time_interval,begin,end}}；空分片无 comments",
  )
  notes.push(
    "条目 15 键：dd/uid/c/star/t/v/created/name/i/photo/fcount/roleType/roleId/userVip/type（官方 Web 与 App 数据模型一致）",
  )
  notes.push(
    "v 是整数秒 → position_ms = v*1000；App 的 (v+1) 秒补偿是客户端行为，不写入标准语义",
  )
  notes.push(
    "created 是 Unix 秒 + 3 位小数（dd 是同值的 number）→ send_time；官方客户端不用于渲染但数据可解释",
  )
  notes.push(
    "颜色按官方规则：t == \"df\" → info.dfopt.c；否则 t.c（对象或 JSON 字符串对象）",
  )
  notes.push(
    "标准位置恒 SCROLL_RTL：官方 Web 渲染器与 App 解析器都不读 t.p/t.m/t.s/t.l；App 发送端无条件写 p=t/m=l/s=m/l=n，p=t 是默认值不是顶部",
  )
  notes.push(
    "不发 size_px：条目级 t.s 不被消费，字号来自响应级 dfopt.s + 用户全局设置",
  )
  notes.push(
    "不发 WeightSignal：fcount 是点赞数（官方无公式）；fcount/star/userVip/roleType/roleId/type 原值进 sohu.signals",
  )
  notes.push(
    "不建 Tag：无高级/交互/保护弹幕证据；模板弹幕（App type=9）所需的 templateId 不在 Web 响应中",
  )
  notes.push("整条原始 item（含 t 的三种形态与未知键）无条件进 sohu.raw，原生导出逐字回放")
  notes.push("recommend_comments 不导入为记录（无真实样本可验证），整段保留在 sohu.doc")
  notes.push("空文本弹幕跳过但原始字节完整保留；被跳过条目按原始序位存 sohu.skipped")
  notes.push("颜色 0 视为未设置（App u0(0) 映射默认色；Web 退回继承色），原值仍在 raw")
  notes.push("空分片没有记录可承载 sohu.doc，导出回落为默认空响应；原始字节在附件")
  notes.push("跨分片重复的 i 由宿主去重（本适配器只处理单个响应）")
  notes.push("缺 i 的原生条目导出写空串（不把本地记录 id 当作官方 i）")
  let mut index = 0
  let origin_tracker = @identity.DigestOriginTracker::new()
  @progress.begin_import_batch(items.length())
  for item in items {
    @progress.report_advance()
    let tag = "[\{index}]"
    let losses_before = losses.length()
    let original = item
    let map = match item {
      @jsonlib.Json::Object(m) => m
      _ => {
        losses.push({ field_path: "\{tag}", reason: "非对象元素，已跳过" })
        skipped.push((index, original))
        index += 1
        continue
      }
    }
    // ---- 反向转换器载体 ----
    let dan_any_str = match map.get(@sem.SOHU_DAN_ANY_FIELD) {
      Some(@jsonlib.Json::String(s)) => s
      Some(_) =>
        raise @adapter_api.AdapterError::MalformedInput(
          "sohu \{tag} dan_any 字段非字符串（dan-any 内嵌载体已损坏）",
        )
      None => ""
    }
    match @sem.decode_dan_any(dan_any_str) {
      @sem.DanAnyDecodeResult::Lossy => {
        let lossy_id = src_danmaku_id(map)
        raise @adapter_api.AdapterError::LossyReimportRejected(
          "sohu \{tag} 有损转换产物不允许反向还原（danmakuId=\{lossy_id}）",
        )
      }
      @sem.DanAnyDecodeResult::Invalid(reason) =>
        raise @adapter_api.AdapterError::MalformedInput("sohu \{tag} \{reason}")
      @sem.DanAnyDecodeResult::Restored(restored) => {
        let exts = build_extensions(map, [])
        let _restored_meta_idx = @json_ext.intern_origin_meta(origin_metas, {
          platform: @sem.SOHU_PLATFORM,
          format: "sohu.json",
          source_media: if media_id != "" { Some({ platform: @sem.SOHU_PLATFORM, media_id: media_id }) } else { None },
          adapter_id: SOHU_JSON_ID,
          adapter_version: SOHU_ADAPTER_VERSION,
          default_fidelity: None,
          extensions: [],
        })
        let (origin, link) = @dan_any.build_restored_origin(
          platform=@sem.SOHU_PLATFORM,
          format="sohu.json",
          adapter_id=SOHU_JSON_ID,
          adapter_version=SOHU_ADAPTER_VERSION,
          restored~,
          media_id=media_id,
          ordinal=index,
          extra_extensions=exts,
          meta_index=_restored_meta_idx,
        )
        origins.push(origin)
        links.push(link)
        records.push(restored)
        index += 1
        continue
      }
      @sem.DanAnyDecodeResult::Empty => ()
    }
    // ---- 正文 ----
    let content = match jstr_opt(map, "c") {
      Some(s) => s
      None => {
        losses.push({
          field_path: "\{tag}.c",
          reason: "c 缺失或非字符串，已跳过该条",
        })
        skipped.push((index, original))
        index += 1
        continue
      }
    }
    if content.trim() == "" {
      losses.push({
        field_path: "\{tag}.c",
        reason: "空文本弹幕已跳过（标准模型拒绝空内容），原始字节保留",
      })
      skipped.push((index, original))
      index += 1
      continue
    }
    // ---- 时间（v 整数秒）----
    let position_ms : UInt32? = match map.get("v") {
      Some(v) =>
        match json_int64_of(v) {
          Some(secs) =>
            match @sem.position_seconds_to_ms(secs) {
              Some(ms) => Some(ms)
              None => {
                losses.push({
                  field_path: "\{tag}.v",
                  reason: "v 不是 0..4294967 的整数秒，时间置空",
                })
                None
              }
            }
          None => {
            losses.push({
              field_path: "\{tag}.v",
              reason: "v 不是整数秒，时间置空",
            })
            None
          }
        }
      None => {
        losses.push({ field_path: "\{tag}.v", reason: "v 缺失，时间置空" })
        None
      }
    }
    // ---- 颜色（t.c / dfopt.c）----
    let opts = parse_t_options(map)
    let color_argb : UInt32? = match color_of_options(opts, dfopt_color) {
      Some(raw) =>
        match @sem.parse_color(raw) {
          // 官方 App 把 0 颜色映射为默认色（u0(0) → -1）；Web 也会退回继承色。
          // 因此 0 视为“未设置”，不当作黑色；原值仍在 raw。
          Some(rgb) =>
            if rgb == 0L {
              None
            } else {
              Some(@sem.rgb_value_to_argb(rgb))
            }
          None => {
            losses.push({
              field_path: "\{tag}.t.c",
              reason: "颜色 \"\{raw}\" 非法（非十进制 RGB / #RRGGBB），颜色置空（原值仍在 raw）",
            })
            None
          }
        }
      None => None
    }
    // t 形态非法时记录（颜色仍回退 dfopt.c）
    if opts.form == "invalid" {
      losses.push({
        field_path: "\{tag}.t",
        reason: "t 既不是 \"df\"、对象，也不是 JSON 字符串对象；颜色回退 info.dfopt.c",
      })
    }
    // t 是对象/JSON 字符串对象但 c 不是字符串 → 回退 dfopt.c（原值在 raw）
    if opts.form == "object" || opts.form == "json_string" {
      match opts.fields.get("c") {
        Some(@jsonlib.Json::String(_)) | None => ()
        Some(_) =>
          losses.push({
            field_path: "\{tag}.t.c",
            reason: "t.c 不是字符串；颜色回退 info.dfopt.c（原值仍在 raw）",
          })
      }
    }
    // ---- 发送时间（created 十进制秒；dd 同值兜底）----
    let send_time : @protobuf.Timestamp? = match jstr_opt(map, "created") {
      Some(raw) =>
        if raw.trim() == "" {
          None
        } else {
          match @sem.decimal_seconds_to_timestamp(raw) {
            Some(ts) => Some(ts)
            None => {
              losses.push({
                field_path: "\{tag}.created",
                reason: "created=\"\{raw}\" 不是 2000..2100 的 Unix 秒，send_time 置空",
              })
              None
            }
          }
        }
      None =>
        match map.get("dd") {
          Some(v) => {
            let raw = value_text(v)
            if raw == "" {
              None
            } else {
              match @sem.decimal_seconds_to_timestamp(raw) {
                Some(ts) => Some(ts)
                None => {
                  losses.push({
                    field_path: "\{tag}.dd",
                    reason: "dd=\"\{raw}\" 不是合理 Unix 秒，send_time 置空",
                  })
                  None
                }
              }
            }
          }
          None => None
        }
    }
    // ---- 作者（uid）----
    let author_id = match map.get("uid") {
      Some(v) => value_text(v)
      None => ""
    }
    let author : @v3.Author? = if author_id == "" {
      None
    } else {
      Some({ id: Some({ domain: @sem.SOHU_PLATFORM, id: author_id }) })
    }
    // ---- 记录 ID（i）----
    let src_id = src_danmaku_id(map)
    let record_id = if src_id != "" {
      src_id
    } else {
      losses.push({
        field_path: "\{tag}.i",
        reason: "i 弹幕 ID 缺失，记录 id 由 RecordIdProvider 生成（origin 身份不稳定）",
      })
      idp.new_record_id()
    }
    let data_sem : @v3.Danmaku = {
      time: match position_ms {
        Some(ms) => Some({ position_ms: ms, duration_ms: None })
        None => None
      },
      author,
      classification: Some({ tags: [] }),
      appearance: Some({
        placement: @sem.placement_of(),
        font: Some({
          size_px: None,
          color_argb,
          opacity: None,
          gradient: None, bold: None,
        }),
      }),
      content: Some({ body: @v3.DanmakuContent_Body::Text(content) }),
      send_time,
    }
    let content_digest = @digest.semantic_digest(data_sem)
    records.push({
      id: record_id,
      data: Some(data_sem),
      content_digest: Some(content_digest),
    })
    let origin_danmaku_id = if src_id != "" {
      src_id
    } else {
      origin_tracker.next_fallback_danmaku_id(content_digest)
    }
    let origin_id = @identity.origin_id_v1(
      @sem.SOHU_PLATFORM,
      media_id=media_id,
      danmaku_id=origin_danmaku_id,
      author_id="",
    )
    let semantic_fidelity = if losses.length() > losses_before {
      @v3.Fidelity::FIDELITY_PARTIAL
    } else {
      @v3.Fidelity::FIDELITY_EXACT_SEMANTIC
    }
    let exts = build_extensions(map, [])
    let _origin_pid = src_id
    {
      let _eff_fid : @v3.FidelitySummary? = Some({
        byte_fidelity: @v3.Fidelity::FIDELITY_EXACT_BYTE,
        semantic_fidelity,
        note: None,
      })
      let _default_fid : @v3.FidelitySummary? = match _eff_fid {
        Some(ff) if ff.semantic_fidelity == @v3.FIDELITY_EXACT_SEMANTIC && ff.note is None => Some(ff)
        _ => Some({ byte_fidelity: @v3.FIDELITY_EXACT_BYTE, semantic_fidelity: @v3.FIDELITY_EXACT_SEMANTIC, note: None })
      }
      let _meta_idx = @json_ext.intern_origin_meta(origin_metas, {
        platform: @sem.SOHU_PLATFORM,
        format: "sohu.json",
        source_media: Some({ platform: @sem.SOHU_PLATFORM, media_id }),
        adapter_id: SOHU_JSON_ID,
        adapter_version: SOHU_ADAPTER_VERSION,
        default_fidelity: _default_fid,
        extensions: [],
      })
      let _rec_fid = if _eff_fid == _default_fid { None } else { _eff_fid }
      origins.push({
        id: origin_id,
        meta_index: _meta_idx,
        source_danmaku: if src_id != "" {
        Some({ domain: @sem.SOHU_PLATFORM, id: src_id })
      } else {
        None
      },
        source_author: if author_id == "" {
        None
      } else {
        Some({ domain: @sem.SOHU_PLATFORM, id: author_id })
      },
        fidelity: _rec_fid,
        imported_at_ms: None,
        extensions: exts,
        platform_id: _origin_pid,
      })
    }
    links.push({
      record_id,
      origins: [
        {
          origin_id,
          locator: Some({ locator: @v3.RecordLocator_Locator::Ordinal(index.reinterpret_as_uint()) }),
          raw: None,
        },
      ],
    })
    index += 1
  }
  @progress.finish_import_batch()
  // 文件级元数据与被跳过条目只挂第一条 origin（避免 N 份重复）。
  if origins.length() > 0 {
    match doc_ext {
      Some(d) => origins[0].extensions.push(d)
      None => ()
    }
    match skipped_extension(skipped) {
      Some(s) => origins[0].extensions.push(s)
      None => ()
    }
  }
  {
    records,
    origins,
    origin_links: links,
    attachments: [
      { sha256: Bytes::from_array(@crypto.sha256(bytes)), data: bytes },
    ],
    header: None,
    preservation: Some({ field_losses: losses, note: Some(notes.join("\n")) }),
    weight_signals: [],
    relations: [],
    merge_groups: [],
    dedupe_report: None,
    origin_metas,
  }
}


///| 统一流式接口：所有 adapter 都以 parse_stream(self) 创建有状态会话。
pub impl @adapter_api.StreamParsable for SohuJsonAdapter with fn new_stream(self) -> @adapter_api.ChunkAccumulatingStream {
  @adapter_api.ChunkAccumulatingStream::new(self)
}

///|
pub impl @adapter_api.DanmakuAdapter for SohuJsonAdapter with fn import_bytes_with_config(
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
    Some(id) => SohuJsonAdapter::with_media_id(id)
    None => self
  }
  @adapter_api.DanmakuAdapter::import_bytes(target, bytes, idp)
}
