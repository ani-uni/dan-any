// VOD JSON（dmku / yzmplayer 原生格式）适配器。
//
// v2 参照：git show main:src/adapters/vod.ts（VodAdapter / VodTransformer）。
// 一手依据：HuaQiPro/seacms、xymov/xyplayer 的 `dmku/init.php` +
// `class/danmu.class.php` + `yzmplayer.js`（详见 adapters/vod/common 头注释）。
//
// 口径定案（用户 2026-12-01）：以 dmku 原生为准，code 放宽；
// 宽松输入 / 严格输出（code=23、6 位大写 #RRGGBB、整数 px——双方都能解析）。
//
// 保真：
// - 原始字节整块 EXACT_BYTE 附件；记录级 Ordinal 定位。
// - 整行原样进 vod.raw（含 rgb() 原串、第 9 段 user、多余段）。
// - 根 code/name/danum 进 vod.doc；danum 之前的两条系统提示进 vod.skipped。
// - 行[3] cid → source_danmaku（domain=vod）；作者不伪造（v2 忽略该段）。
// - 无 send_time/weight/opacity/bold：不伪造（日期段是展示用 m-d H:i）。

///|
pub const VOD_JSON_ID : String = "dan_any.adapter.vod-json"

///|
const VOD_ADAPTER_VERSION : String = "0.1.0"

///|
/// VOD JSON 适配器（媒体编号来自调用方；文件本身 name 是播放页标题/直链 md5）
#derive(Eq)
pub struct VodJsonAdapter {
  media_id : String
}

///|
pub fn VodJsonAdapter::new() -> Self {
  { media_id: "", }
}

///|
pub fn VodJsonAdapter::with_media_id(media_id : String) -> Self {
  { media_id, }
}

///|
fn bytes_to_string(b : Bytes) -> String raise {
  @utf8.decode(b.clamped_view())
}

///|
pub impl @adapter_api.DanmakuAdapter for VodJsonAdapter with fn info(self) -> @adapter_api.AdapterInfo {
  ignore(self)
  { id: VOD_JSON_ID, version: VOD_ADAPTER_VERSION, platform: "vod", carrier: "json", format_version: None, source: None, }
}

///|
/// 检测：根为 JSON 对象且 danmuku 是数组（v2 的严格 Zod 检测会漏掉真实
/// dmku 的 rgb()/小数 px 数据，这里按 Android 检查器的宽松口径）
pub impl @adapter_api.DanmakuAdapter for VodJsonAdapter with fn detect(
  self,
  bytes : Bytes,
) -> Bool {
  ignore(self)
  if !@json_ext.bytes_contains(bytes, "\"danmuku\"") || !@json_ext.bytes_contains(bytes, "\"danum\"") {
    return false
  }
  let result : Result[Bool, Error] = Ok(
    match @jsonlib.parse(bytes_to_string(bytes)) {
      @jsonlib.Json::Object(root) =>
        // 审查 I3：artplayer 也用 danmuku 键但无 danum；vod 检测必须要求 danum
        match (root.get("danmuku"), root.get("danum")) {
          (Some(@jsonlib.Json::Array(_)), Some(_)) => true
          _ => false
        }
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
fn ext(payload_type : String, data : String) -> @v3.ExtensionPayload {
  {
payload_type,
data: @utf8.encode(data),
  }
}

///|
/// JSON 元素 → 字符串段（颜色 rgb()/hex、mode、cid、文本等都可能是字符串或数字）
fn seg_text(jv : @jsonlib.Json) -> String {
  match jv {
    @jsonlib.Json::String(s) => s
    @jsonlib.Json::Number(n, repr~) =>
      match repr {
        Some(r) => r.to_string()
        None => n.to_string()
      }
    @jsonlib.Json::True => "true"
    @jsonlib.Json::False => "false"
    @jsonlib.Json::Null => ""
    _ => ""
  }
}

///|
/// 整行 → 原始 JSON 数组文本（vod.raw 原样保留，不重排）
fn raw_line(arr : Array[@jsonlib.Json]) -> String {
  @jsonlib.Json::array(arr).stringify()
}

///|
pub impl @adapter_api.DanmakuAdapter for VodJsonAdapter with fn import_bytes(
  self,
  bytes : Bytes,
  idp : &@identity.RecordIdProvider,
) -> @v3.DanmakuBundle raise {
  let root = @jsonlib.parse(bytes_to_string(bytes), preserve_number_repr=true)
  let root_map = match root {
    @jsonlib.Json::Object(m) => m
    _ => raise @adapter_api.AdapterError::UnsupportedFormat
  }
  let danmuku = match root_map.get("danmuku") {
    Some(@jsonlib.Json::Array(arr)) => arr
    _ =>
      raise @adapter_api.AdapterError::MalformedInput("缺少 danmuku 数组")
  }
  let records : Array[@v3.DanmakuRecord] = []
  let origins : Array[@v3.OriginRecord] = []
  let origin_metas : Array[@v3.OriginMeta] = []
  let links : Array[@v3.OriginLink] = []
  let losses : Array[@v3.FieldLoss] = []
  let notes : Array[String] = []
  notes.push(
    "以 dmku（dmku/init.php + yzmplayer.js）原生语义为准：code 任意值/缺失均接受（仅 note），严格输出 code=23",
  )
  notes.push(
    "danum 之前的行为系统提示（dmku array_unshift），不进入标准语义；danum=0 时全跳过（修正 v2 slice(-0) bug）",
  )
  notes.push(
    "行[3] 是 dmku 的 cid（弹幕 id），不是发送者；不伪造 Author",
  )
  notes.push(
    "行[6] 日期是 m-d H:i 展示串，不是发送时间；不发 send_time/WeightSignal",
  )
  // ---- 文档级元数据（vod.doc，只挂第一条 origin）----
  let doc_ext_data = @json_ext.jobj([
    ("code", root_map.get("code").unwrap_or(@jsonlib.Json::null())),
    (
      "name",
      @jsonlib.Json::string(
        match root_map.get("name") {
          Some(@jsonlib.Json::String(s)) => s
          _ => ""
        },
      ),
    ),
    ("danum", root_map.get("danum").unwrap_or(@jsonlib.Json::null())),
  ]).stringify()
  // ---- 版本/产物标记 ----
  if root_map.get(@dan_any.DAN_ANY_KEY) is Some(_) {
    notes.push(
      "检测到 dan_any 产物标记（根级 dan_any 键）：不改变导入行为",
    )
  }
  let upgrade_tip_ext : @v3.ExtensionPayload? = match
    root_map.get(@dan_any.UPGRADE_TIP_KEY) {
    Some(@jsonlib.Json::Object(tip)) => {
      let tip_message = match tip.get("meassage") {
        Some(@jsonlib.Json::String(s)) => s
        _ => ""
      }
      let tip_version = match tip.get("version") {
        Some(@jsonlib.Json::String(s)) => s
        _ => ""
      }
      let tip_data = match tip.get("data") {
        Some(@jsonlib.Json::String(s)) => s
        _ => ""
      }
      notes.push(
        "检测到 v1/v2 版本标记（danuni tip）：version=\{tip_version} data=\{tip_data}",
      )
      Some(
        ext(
          @common.VOD_UPGRADE_TIP_TYPE,
          @json_ext.jobj([
            ("meassage", @jsonlib.Json::string(tip_message)),
            ("version", @jsonlib.Json::string(tip_version)),
            ("data", @jsonlib.Json::string(tip_data)),
          ]).stringify(),
        ),
      )
    }
    _ => None
  }
  // ---- danum 尾部切割：前 (length-danum) 条是系统提示 ----
  let total = danmuku.length()
  let danum = match root_map.get("danum") {
    Some(@jsonlib.Json::Number(n, ..)) => n.to_int()
    Some(@jsonlib.Json::String(s)) =>
      match @json_ext.parse_int64_str(s) {
        Some(v) => v.to_int()
        None => total
      }
    _ => total
  }
  let skip_count = if danum <= 0 {
    total // danum=0 → 全跳过（v2 bug 修正）
  } else if danum < total {
    total - danum
  } else {
    0
  }
  let skipped : Array[@jsonlib.Json] = []
  // 审查 I1：doc/skipped 挂到「第一条真正产出的 origin」，与 index==skip_count 解耦；
  // 首条真实行非法（非数组/短行/空文本）时后续合法行仍须携带文档级元数据。
  let tracker = @identity.DigestOriginTracker::new()
  let mut doc_attached = false
  let mut index = 0
  @progress.begin_import_batch(danmuku.length())
  for item in danmuku {
    @progress.report_advance()
    let tag = "[\{index}]"
    let losses_before = losses.length()
    let arr = match item {
      @jsonlib.Json::Array(a) => a
      _ => {
        losses.push({ field_path: tag, reason: "非数组元素，已跳过", })
        index += 1
        continue
      }
    }
    let line_text = raw_line(arr)
    if index < skip_count {
      skipped.push(@jsonlib.Json::string(line_text))
      index += 1
      continue
    }
    if arr.length() < 5 {
      losses.push({
        field_path: tag,
        reason: "不足 5 段（时间/模式/颜色/cid/文本），已跳过",
      })
      index += 1
      continue
    }
    // ---- 内嵌载体：行[9]（dmku 只读 [0..7]，v2 rest(any) 接受）----
    let dan_any_str = if arr.length() > @common.VOD_DAN_ANY_INDEX {
      match arr[@common.VOD_DAN_ANY_INDEX] {
        @jsonlib.Json::String(s) => s
        @jsonlib.Json::Null => ""
        _ => ""
      }
    } else {
      ""
    }
    let time_raw = seg_text(arr[0])
    let mode_raw = seg_text(arr[1])
    let color_raw = seg_text(arr[2])
    let cid_raw = seg_text(arr[3])
    let content = seg_text(arr[4])
    let font_raw = if arr.length() > 7 { seg_text(arr[7]) } else { "" }
    match @common.decode_dan_any(dan_any_str) {
      @common.DanAnyDecodeResult::Lossy =>
        raise @adapter_api.AdapterError::LossyReimportRejected(
          "vod \{tag} 有损转换产物不允许反向还原",
        )
      @common.DanAnyDecodeResult::Invalid(reason) =>
        raise @adapter_api.AdapterError::MalformedInput("vod \{tag} \{reason}")
      @common.DanAnyDecodeResult::Restored(restored) => {
        let exts : Array[@v3.ExtensionPayload] = [
          ext(@common.VOD_EXT_RAW, line_text),
        ]
        match upgrade_tip_ext {
          Some(t) => exts.push(t)
          None => ()
        }
        records.push(restored)
        let _restored_meta_idx = @json_ext.intern_origin_meta(origin_metas, {
          platform: @common.VOD_PLATFORM,
          format: "vod.json",
          source_media: if self.media_id != "" { Some({ platform: @common.VOD_PLATFORM, media_id: self.media_id }) } else { None },
          adapter_id: VOD_JSON_ID,
          adapter_version: VOD_ADAPTER_VERSION,
          default_fidelity: None,
          extensions: [],
        })
        let (origin, link) = @dan_any.build_restored_origin(
          platform=@common.VOD_PLATFORM,
          format="vod.json",
          adapter_id=VOD_JSON_ID,
          adapter_version=VOD_ADAPTER_VERSION,
          restored=restored,
          media_id=self.media_id,
          ordinal=index,
          extra_extensions=exts,
          meta_index=_restored_meta_idx,
        )
        origins.push(origin)
        links.push(link)
        index += 1
        continue
      }
      @common.DanAnyDecodeResult::Empty => ()
    }
    // ---- 时间 ----
    let position_ms = match @common.parse_seconds_ms(time_raw) {
      Some(ms) => Some(ms)
      None => {
        losses.push({
          field_path: "\{tag}[0]",
          reason: "时间非法（\{time_raw}），time 置空",
        })
        None
      }
    }
    // ---- 模式 ----
    if !@common.is_known_mode(mode_raw) {
      losses.push({
        field_path: "\{tag}[1]",
        reason: "非 dmku mode（\{mode_raw}），按 v2 回退滚动，原值保留于 vod.raw",
      })
    }
    // ---- 颜色 ----
    let color_argb = match @common.parse_color(color_raw) {
      Some(c) => Some(c)
      None => {
        losses.push({
          field_path: "\{tag}[2]",
          reason: "颜色非法（\{color_raw}），颜色置空",
        })
        None
      }
    }
    // ---- 字号 ----
    let size_px = if font_raw == "" {
      None
    } else {
      match @common.parse_font_size(font_raw) {
        Some(px) => {
          if font_raw != "\{px}px" {
            losses.push({
              field_path: "\{tag}[7]",
              reason: "字号 \{font_raw} 非整数 px，四舍五入为 \{px}px（原值保留于 vod.raw）",
            })
          }
          Some(px)
        }
        None => {
          losses.push({
            field_path: "\{tag}[7]",
            reason: "字号非法（\{font_raw}），字号置空",
          })
          None
        }
      }
    }
    // ---- 内容 ----
    if content.trim() == "" {
      losses.push({
        field_path: "\{tag}[4]",
        reason: "空文本弹幕已跳过（标准模型拒绝空内容）",
      })
      index += 1
      continue
    }
    let placement = @common.mode_to_placement(mode_raw)
    let data_sem : @v3.Danmaku = {
      time: match position_ms {
        Some(ms) => Some({ position_ms: ms, duration_ms: None, })
        None => None
      },
      author: None,
      classification: Some({ tags: [], }),
      appearance: Some({
        placement,
        font: Some({
          size_px,
          color_argb,
          opacity: None,
          gradient: None,
          bold: None,
        }),
      }),
      content: Some({ body: @v3.DanmakuContent_Body::Text(content), }),
      send_time: None,
    }
    let content_digest = @digest.semantic_digest(data_sem)
    let record_id = idp.new_record_id()
    records.push({
      id: record_id,
      data: Some(data_sem),
      content_digest: Some(content_digest),
    })
    let semantic_fidelity = if losses.length() > losses_before {
      @v3.FIDELITY_PARTIAL
    } else {
      @v3.FIDELITY_EXACT_SEMANTIC
    }
    let exts : Array[@v3.ExtensionPayload] = [
      ext(@common.VOD_EXT_RAW, line_text),
    ]
    match upgrade_tip_ext {
      Some(t) => exts.push(t)
      None => ()
    }
    if !doc_attached {
      doc_attached = true
      exts.push(ext(@common.VOD_EXT_DOC, doc_ext_data))
      exts.push(
        ext(@common.VOD_EXT_SKIPPED, @jsonlib.Json::array(skipped).stringify()),
      )
    }
    let _origin_pid = cid_raw
    let origin_danmaku_id = if cid_raw == "" {
      tracker.next_fallback_danmaku_id(content_digest)
    } else {
      cid_raw
    }
    let origin_id = @identity.origin_id_v1(
      @common.VOD_PLATFORM,
      media_id=self.media_id,
      danmaku_id=origin_danmaku_id,
      author_id="",
    )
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
        platform: @common.VOD_PLATFORM,
        format: "vod.json",
        source_media: Some({
        platform: @common.VOD_PLATFORM,
        media_id: self.media_id,
      }),
        adapter_id: VOD_JSON_ID,
        adapter_version: VOD_ADAPTER_VERSION,
        default_fidelity: _default_fid,
        extensions: [],
      })
      let _rec_fid = if _eff_fid == _default_fid { None } else { _eff_fid }
      origins.push({
        id: origin_id,
        meta_index: _meta_idx,
        source_danmaku: if cid_raw == "" {
        None
      } else {
        Some({ domain: @common.VOD_PLATFORM, id: cid_raw, })
      },
        source_author: None,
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
  // 审查 I1 / I2：danum=0（全跳过）或所有真实行非法时没有 origin 承载 doc/skipped，
  // 导出便无法恢复系统提示。补一个不挂 record 的 synthetic origin 仅携带文档级载荷。
  if !doc_attached {
    let doc_exts : Array[@v3.ExtensionPayload] = [
      ext(@common.VOD_EXT_DOC, doc_ext_data),
      ext(@common.VOD_EXT_SKIPPED, @jsonlib.Json::array(skipped).stringify()),
    ]
    match upgrade_tip_ext {
      Some(t) => doc_exts.push(t)
      None => ()
    }
    {
      let _eff_fid : @v3.FidelitySummary? = Some({
        byte_fidelity: @v3.FIDELITY_EXACT_BYTE,
        semantic_fidelity: @v3.FIDELITY_EXACT_SEMANTIC,
        note: Some(
          "文档级 synthetic origin：仅承载 vod.doc/vod.skipped（无记录）",
        ),
      })
      let _default_fid : @v3.FidelitySummary? = match _eff_fid {
        Some(ff) if ff.semantic_fidelity == @v3.FIDELITY_EXACT_SEMANTIC && ff.note is None => Some(ff)
        _ => Some({ byte_fidelity: @v3.FIDELITY_EXACT_BYTE, semantic_fidelity: @v3.FIDELITY_EXACT_SEMANTIC, note: None })
      }
      let _meta_idx = @json_ext.intern_origin_meta(origin_metas, {
        platform: @common.VOD_PLATFORM,
        format: "vod.json",
        source_media: Some({
        platform: @common.VOD_PLATFORM,
        media_id: self.media_id,
      }),
        adapter_id: VOD_JSON_ID,
        adapter_version: VOD_ADAPTER_VERSION,
        default_fidelity: _default_fid,
        extensions: [],
      })
      let _rec_fid = if _eff_fid == _default_fid { None } else { _eff_fid }
      origins.push({
        id: @identity.origin_id_v1(
        @common.VOD_PLATFORM,
        media_id=self.media_id,
        danmaku_id="__doc__",
        author_id="",
      ),
        meta_index: _meta_idx,
        source_danmaku: None,
        source_author: None,
        fidelity: _rec_fid,
        imported_at_ms: None,
        extensions: doc_exts,
        platform_id: "",
      })
    }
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
pub impl @adapter_api.StreamParsable for VodJsonAdapter with fn new_stream(self) -> @adapter_api.ChunkAccumulatingStream {
  @adapter_api.ChunkAccumulatingStream::new(self)
}

///|
pub impl @adapter_api.DanmakuAdapter for VodJsonAdapter with fn import_bytes_with_config(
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
    Some(id) => VodJsonAdapter::with_media_id(id)
    None => self
  }
  @adapter_api.DanmakuAdapter::import_bytes(target, bytes, idp)
}
