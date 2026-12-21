// bili up（创作中心弹幕管理）弹幕适配器。
// 端点：api.bilibili.com/x/v2/dm/search?oid={cid}&type=1&keyword=&order=ctime&sort=desc
//       &pn=1&ps=50&cp_filter=false（Origin: member.bilibili.com，需 SESSDATA；JSON 非 PB）。
// 字段契约：v2 up.ts DM_JSON_BiliUp + issue #1347（attrs 位号串）+ 播放器 thumbup/detail 行形态交叉实证
// （见仓库外研究文档 §6/§7c）。
//
// 映射要点：
// - attrs（1-based 位号逗号串）→ @attr.parse_creator_attr → tags 标准投影；原始串进 bili.attr
// - mid（明文）→ Author.id{domain="bili"}（mid_hash 也保留在 bili.up 扩展）
// - color hex 字符串（"ffffff"）→ RGB888；非法回退白 + 报告
// - like_count/user_like：v2 无换算公式——不发明；原始值整行保留在 bili.up 扩展，不发 WeightSignal
// - 整行 JSON 原样进 payload_type="bili.up"（EXACT_SEMANTIC）
// - state/self_seen 等治理语义不进标准 tags（计划 §13.11），仅扩展承载

///|
pub const BILI_JSON_UP_ID : String = "dan_any.adapter.bili-json-up"

///|
const JSON_UP_ADAPTER_VERSION : String = "0.1.0"

///|
const UP_DEF_FONTSIZE : UInt32 = 25U

///|
const UP_DEF_COLOR : UInt32 = 16777215U

///|
#derive(Eq)
pub struct BiliJsonUpAdapter {}

///|
pub fn BiliJsonUpAdapter::new() -> Self {
  BiliJsonUpAdapter::{ }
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
fn ext(_platform : String, payload_type : String, data : String) -> @v3.ExtensionPayload {
  {payload_type,data: utf8(data), }
}

///|
/// JSON 字段便捷读取
fn jstr(m : Map[String, @json.Json], key : String) -> String? {
  match m.get(key) {
    Some(@json.Json::String(s)) => Some(s)
    _ => None
  }
}

///|
fn jint(m : Map[String, @json.Json], key : String) -> Int? {
  match m.get(key) {
    Some(@json.Json::Number(n, ..)) => Some(n.to_int())
    _ => None
  }
}

///|
fn jint64(m : Map[String, @json.Json], key : String) -> Int64? {
  match m.get(key) {
    Some(@json.Json::Number(n, ..)) => Some(n.to_int64())
    _ => None
  }
}

///|
pub impl @adapter_api.DanmakuAdapter for BiliJsonUpAdapter with fn info(
  self,
) -> @adapter_api.AdapterInfo {
  ignore(self)
  { id: BILI_JSON_UP_ID, version: JSON_UP_ADAPTER_VERSION, platform: "bili", carrier: "json", format_version: None, source: Some("up"), }
}

///|
/// 检测：JSON 根对象含 data 对象（提示性；导入时校验 code/result）
pub impl @adapter_api.DanmakuAdapter for BiliJsonUpAdapter with fn detect(
  self,
  bytes : Bytes,
) -> Bool {
  ignore(self)
  if !@json_ext.bytes_contains(bytes, "\"data\"") {
    return false
  }
  let r : Result[Bool, Error] = try {
    match @json.parse(bytes_to_string(bytes)) {
      @json.Json::Object(m) =>
        Ok(match m.get("data") {
          Some(@json.Json::Object(_)) => true
          _ => false
        })
      _ => Ok(false)
    }
  } catch {
    _ => Ok(false)
  }
  match r {
    Ok(v) => v
    Err(_) => false
  }
}

///|
pub impl @adapter_api.DanmakuAdapter for BiliJsonUpAdapter with fn import_bytes(
  self,
  bytes : Bytes,
  idp : &@identity.RecordIdProvider,
) -> @v3.DanmakuBundle raise {
  ignore(self)
  let root = @json.parse(bytes_to_string(bytes))
  let root_map = match root {
    @json.Json::Object(m) => m
    _ => raise @adapter_api.AdapterError::UnsupportedFormat
  }
  // API 状态检查（code != 0 显式报错）
  match jint(root_map, "code") {
    Some(0) => ()
    Some(code) => {
      let msg = match jstr(root_map, "message") {
        Some(m) => m
        None => ""
      }
      raise @adapter_api.AdapterError::MalformedInput(
        "创作中心 API 返回 code=\{code} message=\{msg}（登录态/权限问题请检查 SESSDATA）",
      )
    }
    None => ()
  }
  let data = match root_map.get("data") {
    Some(@json.Json::Object(m)) => m
    _ => raise @adapter_api.AdapterError::MalformedInput("缺少 data 对象")
  }
  let result = match data.get("result") {
    Some(@json.Json::Array(arr)) => arr
    _ => raise @adapter_api.AdapterError::MalformedInput("缺少 data.result 数组")
  }
  let records : Array[@v3.DanmakuRecord] = []
  let origins : Array[@v3.OriginRecord] = []
  let origin_metas : Array[@v3.OriginMeta] = []
  let links : Array[@v3.OriginLink] = []
  let signals : Array[@v3.WeightSignal] = []
  let losses : Array[@v3.FieldLoss] = []
  let notes : Array[String] = []
  notes.push("up 源发送时间 ctime 为秒级：send_time 归一 nanos=0")
  notes.push("like_count/user_like 无 v2 换算公式——不发明权重；原始值整行保留在 bili.up 扩展")
  let mut index = 0
  let id_tracker = @identity.DigestOriginTracker::new()
  @progress.begin_import_batch(result.length())
  for item in result {
    @progress.report_advance()
    let tag = "[\{index}]"
    let losses_before = losses.length()
    let m = match item {
      @json.Json::Object(m) => m
      _ => {
        losses.push({ field_path: "\{tag}", reason: "result 非对象元素，已跳过", })
        index += 1
        continue
      }
    }
    // ---- 身份 ----
    let dmid = match jstr(m, "id_str") {
      Some(s) => s
      None =>
        match jint64(m, "id") {
          Some(v) => v.to_string()
          None => ""
        }
    }
    let has_reliable_dmid = dmid != "" && dmid != "0"
    let record_id = if has_reliable_dmid {
      dmid
    } else {
      idp.new_record_id()
    }
    let mid = match jint64(m, "mid") {
      Some(v) => v.to_string()
      None => ""
    }
    let oid = match jint64(m, "oid") {
      Some(v) => v.to_string()
      None => ""
    }
    // ---- 时间 ----
    let position_ms : UInt32? = match jint(m, "progress") {
      Some(v) if v >= 0 && v <= 2147483647 => Some(v.reinterpret_as_uint())
      Some(_) => {
        losses.push({ field_path: "\{tag}.progress", reason: "progress 越界，time 置空", })
        None
      }
      None => {
        losses.push({ field_path: "\{tag}.progress", reason: "progress 缺失，time 置空", })
        None
      }
    }
    let send_time : @protobuf.Timestamp? = match jint64(m, "ctime") {
      Some(sec) if sec != 0L => Some(@sem.ts_from_seconds(sec))
      _ => {
        losses.push({ field_path: "\{tag}.ctime", reason: "ctime 缺失，不伪造 send_time", })
        None
      }
    }
    // ---- mode / pool ----
    let mode = match jint(m, "mode") {
      Some(v) => v
      None => 1
    }
    let pool = match jint(m, "pool") {
      Some(v) => v
      None => 0
    }
    let is_advanced = mode == 7 || mode == 8 || mode == 9
    if pool < 0 || pool > 3 {
      losses.push({
        field_path: "\{tag}.pool",
        reason: "非标 pool=\{pool}（无 tag 投影），原始值保留在 up 扩展",
      })
    }
    // ---- attrs 位号串 ----
    let bits = match jstr(m, "attrs") {
      Some(s) => @attr.parse_creator_attr(s)
      None => @attr.AttrBits::from_raw(0)
    }
    let tags = @sem.pool_to_tags(pool)
    for t in bits.to_v3_tags() {
      tags.push(t)
    }
    // ---- 内容与外观 ----
    let content = match jstr(m, "msg") {
      Some(s) => s
      None => {
        losses.push({ field_path: "\{tag}.msg", reason: "msg 缺失，内容为空", })
        ""
      }
    }
    let fontsize : UInt = match jint(m, "fontsize") {
      Some(v) if v > 0 => v.reinterpret_as_uint()
      _ => UP_DEF_FONTSIZE
    }
    let color : UInt = match jstr(m, "color") {
      Some(hex) =>
        match @sem.parse_hex_color(hex) {
          Some(v) => @sem.rgb_to_argb(v)
          None => {
            losses.push({
              field_path: "\{tag}.color",
              reason: "颜色 \"\{hex}\" 非法，回退 0xffffff",
            })
            @sem.rgb_to_argb(UP_DEF_COLOR)
          }
        }
      None => {
        losses.push({ field_path: "\{tag}.color", reason: "color 缺失，回退 0xffffff", })
        @sem.rgb_to_argb(UP_DEF_COLOR)
      }
    }
    // ---- 语义体 ----
    if is_advanced {
      tags.push(@v3.Tag::TAG_ADVANCED)
    }
    let content_body : @v3.DanmakuContent_Body = if is_advanced {
      @v3.DanmakuContent_Body::Native(utf8(content))
    } else {
      @v3.DanmakuContent_Body::Text(content)
    }
    let data : @v3.Danmaku = {
      time: match position_ms {
        Some(ms) => Some({ position_ms: ms, duration_ms: None, })
        None => None
      },
      author: if mid != "" {
        Some({ id: Some({ domain: @sem.BILI_PLATFORM, id: mid, }), })
      } else {
        None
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
    let content_digest = @digest.semantic_digest(data)
    let identity_dmid = if has_reliable_dmid {
      dmid
    } else {
      id_tracker.next_fallback_danmaku_id(content_digest)
    }
    let origin_id = @identity.origin_id_v1(
      @sem.BILI_PLATFORM,
      media_id=oid,
      danmaku_id=identity_dmid,
      author_id=mid,
    )
    records.push({
      id: record_id,
      data: Some(data),
      content_digest: Some(content_digest),
    })
    // ---- 扩展（整行原样 + attrs 原始串）----
    let extensions : Array[@v3.ExtensionPayload] = []
    let mut _origin_pid = ""
    extensions.push(
      ext(
        @sem.BILI_PLATFORM,
        "bili.up",
        @json.Json::object(m).stringify(),
      ),
    )
    if bits.raw != 0 {
      extensions.push(
        ext(
          @sem.BILI_PLATFORM,
          "bili.attr",
          @json_ext.jobj([("attrs", @json.Json::string(bits.to_creator_attr_string()))])
            .stringify(),
        ),
      )
    }
    if has_reliable_dmid {
      _origin_pid = dmid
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
        format: "bili.up",
        source_media: if oid != "" {
        Some({ platform: @sem.BILI_PLATFORM, media_id: oid, })
      } else {
        None
      },
        adapter_id: BILI_JSON_UP_ID,
        adapter_version: JSON_UP_ADAPTER_VERSION,
        default_fidelity: _default_fid,
        extensions: [],
      })
      let _rec_fid = if _eff_fid == _default_fid { None } else { _eff_fid }
      origins.push({
        id: origin_id,
        meta_index: _meta_idx,
        source_danmaku: if has_reliable_dmid {
        Some({ domain: @sem.BILI_PLATFORM, id: dmid })
      } else {
        None
      },
        source_author: if mid != "" {
        Some({ domain: @sem.BILI_PLATFORM, id: mid, })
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
pub impl @adapter_api.StreamParsable for BiliJsonUpAdapter with fn new_stream(self) -> @adapter_api.ChunkAccumulatingStream {
  @adapter_api.ChunkAccumulatingStream::new(self)
}
