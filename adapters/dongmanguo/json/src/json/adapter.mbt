// 动漫共和国（dongmanguo）弹幕 JSON 适配器。
//
// 官方接口（POST /api/v1/app/client/comment/danmaku；等价于 RDIC 语义 op danmaku.list）解密后的响应：
//   {"timestamp":..., "code":200, "success":true, "msg":"操作成功", "requestId":"...",
//    "data":{"list":[{"id":"...","text":"文本","time":325,"type":0,"color":"#FFFFFF",
//      "author":"...","likes":0,"fontSize":25,"skinId":"0","effect":"",
//      "authorType":"user","isSelf":false,"canReport":false,"canBlock":false,
//      "reportableTarget":true,"liked":null}], "poolKey":"video:...", "total":N}}
// time 为毫秒；type 0=滚动/1=顶部/2=底部/7=高级（文本以 [ 开头并以 ] 结尾时生效）。
// color 支持 #RGB/#ARGB/#RRGGBB/#AARRGGBB；fontSize 为 18/25/36 三档（官方以 25 为基准缩放）。

///|
pub const DONGMANGUO_JSON_ID : String = "dan_any.adapter.dongmanguo-json"

///|
pub const DONGMANGUO_PLATFORM : String = "dongmanguo"

///|
const DONGMANGUO_ADAPTER_VERSION : String = "0.1.0"

///|
pub const DONGMANGUO_FORMAT : String = "dongmanguo.json"

///|
pub const DONGMANGUO_EXT_EXTRA : String = "dongmanguo.extra"

///|
const DONGMANGUO_DEF_COLOR : UInt32 = 0xFFFFFFFFU

///|
const DONGMANGUO_DEF_FONTSIZE : UInt32 = 25U

///|
/// 动漫共和国弹幕 JSON 适配器
#derive(Eq)
pub struct DongmanguoJsonAdapter {
  /// 媒体标识（videoId 或 videoId|playerCode|episodeNum；响应不回传，由配置注入，
  /// 参与 source_media 与 origin_id_v1 的媒体身份材料）
  media_id : String
}

///|
pub fn DongmanguoJsonAdapter::new() -> Self {
  { media_id: "", }
}

///|
pub fn DongmanguoJsonAdapter::with_media_id(media_id : String) -> Self {
  { media_id, }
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
fn ext(payload_type : String, data : String) -> @v3.ExtensionPayload {
  {
payload_type,
data: utf8(data),
  }
}

///|
/// 小整数（0..0xFFFFFFFF / int32 范围内）JSON 解析；
/// 拒绝超出 10 位的十进制文本，避免 core parse_int64_str 在 Int64 溢出时回绕。
fn checked_int64(jv : @jsonlib.Json?) -> Int64? {
  let raw = match jv {
    Some(@jsonlib.Json::Number(n, repr~)) =>
      match repr {
        Some(r) => r.to_string()
        None =>
          if n >= -9007199254740991.0 &&
            n <= 9007199254740991.0 &&
            n == n.to_int64().to_double() {
            return Some(n.to_int64())
          } else {
            return None
          }
      }
    Some(@jsonlib.Json::String(s)) => s
    _ => return None
  }
  let t = raw.trim().to_owned()
  let len = t.length()
  if len == 0 {
    return None
  }
  let mut i = 0
  match t.get_char(0) {
    Some('-') | Some('+') => i = 1
    _ => ()
  }
  let mut digits = 0
  while i < len {
    match t.get_char(i) {
      Some(c) if c >= '0' && c <= '9' => {
        digits += 1
        i += 1
      }
      _ => return None
    }
  }
  if digits == 0 || digits > 10 {
    return None
  }
  @json_ext.parse_int64_str(t)
}

///|
fn opacity_from_argb(argb : UInt32) -> UInt32? {
  let alpha : UInt32 = (argb >> 24) & 0xFFU
  if alpha < 0xFFU {
    Some((alpha * 100U + 127U) / 255U)
  } else {
    None
  }
}

///|
/// 导出颜色：opacity 与 color_argb 当前 alpha 一致时保留原 ARGB（原生精确回放），
/// 否则按 opacity 百分比换算 alpha 并写回 RGB。
fn effective_color_argb(color_argb : UInt32, opacity : UInt32?) -> UInt32 {
  match opacity {
    None => color_argb
    Some(o) => {
      let same = match opacity_from_argb(color_argb) {
        Some(d) => d == o
        None => o >= 100U
      }
      if same {
        color_argb
      } else {
        let clamped = if o > 100U { 100U } else { o }
        let alpha = (clamped * 255U + 50U) / 100U
        (color_argb & 0x00FFFFFFU) | (alpha << 24)
      }
    }
  }
}

///|
fn hex_digit(ch : Char) -> UInt? {
  let code = ch.to_int()
  if code >= 0x30 && code <= 0x39 {
    Some((code - 0x30).reinterpret_as_uint())
  } else if code >= 0x61 && code <= 0x66 {
    Some((code - 0x61 + 10).reinterpret_as_uint())
  } else if code >= 0x41 && code <= 0x46 {
    Some((code - 0x41 + 10).reinterpret_as_uint())
  } else {
    None
  }
}

///|
/// 解析 hex 颜色（#RGB/#ARGB/#RRGGBB/#AARRGGBB，可省略 #）→ (ARGB, opacity?)。
/// 3/4 位按官方 ColorParser 逐位重复扩展；8 位按 AARRGGBB 解释。
fn parse_hex_argb(s : String) -> (UInt32, UInt32?)? {
  let mut v = s.trim().to_owned()
  if v.has_prefix("#") {
    v = v[1:].to_owned()
  }
  let mut len = v.length()
  if len != 3 && len != 4 && len != 6 && len != 8 {
    return None
  }
  if len == 3 || len == 4 {
    let mut expanded = ""
    let mut j = 0
    while j < len {
      let ch = v[j:j + 1].to_owned()
      expanded = expanded + ch + ch
      j += 1
    }
    v = expanded
    len = v.length()
  }
  let mut r = 0U
  let mut i = 0
  while i < len {
    match v.get_char(i) {
      Some(ch) =>
        match hex_digit(ch) {
          Some(d) => r = (r << 4) | d
          None => return None
        }
      None => return None
    }
    i += 1
  }
  if len == 6 {
    Some((0xFF000000U | r, None))
  } else {
    Some((r, opacity_from_argb(r)))
  }
}

///|
fn type_of_placement(p : @v3.Placement) -> Int32 {
  match p {
    @v3.PLACEMENT_TOP => 1
    @v3.PLACEMENT_BOTTOM => 2
    _ => 0
  }
}

///|
fn is_advanced_text(text : String) -> Bool {
  let t = text.trim().to_owned()
  t.has_prefix("[") && t.has_suffix("]")
}

///|
/// 官方 DanmakuEffect.parseLenient 能识别的特效名（未知值回落 NONE）。
fn is_known_effect(s : String) -> Bool {
  match s.trim().to_owned().to_upper() {
    "GLOW"
    | "RAINBOW"
    | "POP"
    | "SHAKE"
    | "NEON"
    | "TRAIL"
    | "WAVE"
    | "BOUNCE"
    | "BLOOM"
    | "TYPEWRITER"
    | "PULSE"
    | "FLIP3D"
    | "GEM"
    | "NEON_WAVE"
    | "GLOW_TRAIL"
    | "RAINBOW_WAVE" => true
    _ => false
  }
}

///|
/// 弹幕 item 对象：同时有可解析的 time、字符串 text，以及 color/id/fontSize 之一。
fn looks_like_item(m : Map[String, @jsonlib.Json]) -> Bool {
  let time_ok = checked_int64(m.get("time")) is Some(_)
  let text_ok = match m.get("text") {
    Some(@jsonlib.Json::String(_)) => true
    _ => false
  }
  let signature_ok = match m.get("color") {
    Some(@jsonlib.Json::String(_)) => true
    _ =>
      match m.get("id") {
        Some(@jsonlib.Json::Number(_, ..)) | Some(@jsonlib.Json::String(_)) =>
          true
        _ =>
          match m.get("fontSize") {
            Some(@jsonlib.Json::Number(_, ..)) | Some(@jsonlib.Json::String(_)) =>
              true
            _ => false
          }
      }
  }
  time_ok && text_ok && signature_ok
}

///|
fn array_has_item(arr : Array[@jsonlib.Json]) -> Bool {
  arr
  .iter()
  .any(item => {
    match item {
      @jsonlib.Json::Object(m) => looks_like_item(m)
      _ => false
    }
  })
}

///|
/// 找到 list 数组：根对象直接含 list，或经最多 4 层 `.data` 解包后含 list；
/// `.data` 本身为数组时作为裸 list 接受。
fn find_list(root : Map[String, @jsonlib.Json]) -> Array[@jsonlib.Json]? {
  let mut cur = root
  let mut depth = 0
  while depth <= 4 {
    match cur.get("list") {
      Some(@jsonlib.Json::Array(arr)) => return Some(arr)
      _ => ()
    }
    match cur.get("data") {
      Some(@jsonlib.Json::Object(next)) => {
        cur = next
        depth += 1
      }
      Some(@jsonlib.Json::Array(arr)) =>
        if arr.length() == 0 || array_has_item(arr) {
          return Some(arr)
        } else {
          return None
        }
      _ => return None
    }
  }
  None
}

///|
fn detect_structure(root : Map[String, @jsonlib.Json]) -> Bool {
  let mut saw_code = false
  let mut saw_success = false
  let mut saw_msg = false
  let mut cur = root
  let mut depth = 0
  while depth <= 4 {
    if cur.get("code") is Some(_) {
      saw_code = true
    }
    if cur.get("success") is Some(_) {
      saw_success = true
    }
    if cur.get("msg") is Some(_) || cur.get("message") is Some(_) {
      saw_msg = true
    }
    match cur.get("list") {
      Some(@jsonlib.Json::Array(arr)) =>
        if arr.length() > 0 {
          return array_has_item(arr)
        } else {
          // 空列表只在官方信封或带 poolKey/total 的响应对象上命中
          let has_meta = cur.get("poolKey") is Some(_) && cur.get("total") is Some(_)
          return (saw_code && (saw_success || saw_msg)) || has_meta
        }
      _ => ()
    }
    match cur.get("data") {
      Some(@jsonlib.Json::Object(next)) => {
        cur = next
        depth += 1
      }
      Some(@jsonlib.Json::Array(arr)) =>
        if arr.length() > 0 {
          return array_has_item(arr)
        } else {
          return false
        }
      _ => return false
    }
  }
  false
}

///|
/// 原始 item 对象（去除 dan_any 载体）序列化进扩展，供原生导出回放。
fn extra_item_json(map : Map[String, @jsonlib.Json]) -> String {
  let out : Map[String, @jsonlib.Json] = Map([])
  for k in map.keys() {
    if k != @dan_any.DAN_ANY_KEY {
      out[k] = map[k]
    }
  }
  @jsonlib.Json::object(out).stringify()
}

///|
fn import_items(
  self : DongmanguoJsonAdapter,
  bytes : Bytes,
  items : Array[@jsonlib.Json],
  idp : &@identity.RecordIdProvider,
) -> @v3.DanmakuBundle raise {
  let records : Array[@v3.DanmakuRecord] = []
  let origins : Array[@v3.OriginRecord] = []
  let origin_metas : Array[@v3.OriginMeta] = []
  let links : Array[@v3.OriginLink] = []
  let losses : Array[@v3.FieldLoss] = []
  let notes : Array[String] = []
  notes.push("time 为毫秒整数，直取 position_ms")
  notes.push(
    "type 0=滚动/1=顶部/2=底部/7=高级（文本 trim 后以 [ 开头并以 ] 结尾时置 Native+TAG_ADVANCED）；其它值按滚动并记 FieldLoss",
  )
  notes.push(
    "color 支持 #RGB/#ARGB/#RRGGBB/#AARRGGBB；alpha<255 时映射 opacity 百分比；缺失/null 回退 0xFFFFFFFF，非法值回退并记 FieldLoss",
  )
  notes.push(
    "fontSize 18/25/36 三档写入 size_px（官方以 25 为基准缩放 0.72/1/1.44）；缺失/0 视为 25，其它值回退 25 并记 FieldLoss",
  )
  notes.push(
    "effect 为官方识别的特效名，或 skinId 非 \"0\" 时按特殊渲染处理：content Native + TAG_ADVANCED；原始 effect/skinId 保存在 dongmanguo.extra",
  )
  notes.push(
    "author 非空且非 0 时作为 author.id；\"0\"/空视为匿名；authorType/likes/权限/点赞状态等只保留在 dongmanguo.extra",
  )
  notes.push(
    "id 作为平台作用域 ID；缺失时记录 id 由 RecordIdProvider 生成，origin 退化用语义内容摘要 + 同摘要出现次序；适配器内不做重复 ID 去重",
  )
  notes.push(
    "poolKey/total 为响应级元数据，不写入标准语义；导出时 total 按条目数重算",
  )
  let source_media : @v3.MediaIdentifier? = if self.media_id != "" {
    Some({ platform: DONGMANGUO_PLATFORM, media_id: self.media_id, })
  } else {
    None
  }
  let tracker = @identity.DigestOriginTracker::new()
  let mut ordinal = 0
  @progress.begin_import_batch(items.length())
  for item in items {
    @progress.report_advance()
    let current_ordinal = ordinal
    let tag = "data.list[\{current_ordinal}]"
    let losses_before = losses.length()
    ordinal += 1
    let map = match item {
      @jsonlib.Json::Object(m) => m
      _ => {
        losses.push({ field_path: tag, reason: "非对象元素，已跳过", })
        continue
      }
    }
    // ---- 反向转换器：dan_any 内嵌载体 ----
    let dan_any_str = match map.get(@dan_any.DAN_ANY_KEY) {
      Some(@jsonlib.Json::String(s)) => s
      Some(@jsonlib.Json::Null) | None => ""
      Some(_) =>
        raise @adapter_api.AdapterError::MalformedInput(
          "dongmanguo \{tag}.dan_any 字段非字符串（内嵌载体已损坏）",
        )
    }
    match @dan_any.decode_embedded(dan_any_str) {
      @dan_any.DanAnyDecodeResult::Lossy =>
        raise @adapter_api.AdapterError::LossyReimportRejected(
          "dongmanguo \{tag} 有损转换产物不允许反向还原",
        )
      @dan_any.DanAnyDecodeResult::Invalid(reason) =>
        raise @adapter_api.AdapterError::MalformedInput(
          "dongmanguo \{tag} \{reason}",
        )
      @dan_any.DanAnyDecodeResult::Restored(restored) => {
        let _restored_meta_idx = @json_ext.intern_origin_meta(origin_metas, {
          platform: DONGMANGUO_PLATFORM,
          format: DONGMANGUO_FORMAT,
          source_media: if self.media_id != "" { Some({ platform: DONGMANGUO_PLATFORM, media_id: self.media_id }) } else { None },
          adapter_id: DONGMANGUO_JSON_ID,
          adapter_version: DONGMANGUO_ADAPTER_VERSION,
          default_fidelity: None,
          extensions: [],
        })
        let (origin, link) = @dan_any.build_restored_origin(
          platform=DONGMANGUO_PLATFORM,
          format=DONGMANGUO_FORMAT,
          adapter_id=DONGMANGUO_JSON_ID,
          adapter_version=DONGMANGUO_ADAPTER_VERSION,
          restored~,
          media_id=self.media_id,
          ordinal=current_ordinal,
          extra_extensions=[ext(DONGMANGUO_EXT_EXTRA, extra_item_json(map))],
          meta_index=_restored_meta_idx,
        )
        records.push(restored)
        origins.push(origin)
        links.push(link)
        continue
      }
      @dan_any.DanAnyDecodeResult::Empty => ()
    }
    // ---- 时间（毫秒整数）----
    let position_ms : UInt32? = match checked_int64(map.get("time")) {
      Some(v) =>
        if @time.fits_position_ms(v) {
          Some(v.to_uint())
        } else {
          None
        }
      None => None
    }
    let position_ms = match position_ms {
      Some(ms) => ms
      None => {
        losses.push({
          field_path: "\{tag}.time",
          reason: "time 缺失、非整数或越界，已跳过该条",
        })
        continue
      }
    }
    // ---- 文本 ----
    let text = match map.get("text") {
      Some(@jsonlib.Json::String(s)) => s
      _ => {
        losses.push({
          field_path: "\{tag}.text",
          reason: "text 缺失或非字符串，已跳过该条",
        })
        continue
      }
    }
    if text.trim().to_owned() == "" {
      losses.push({
        field_path: "\{tag}.text",
        reason: "空/纯空白文本弹幕已跳过（标准模型拒绝空内容），原始字节保留",
      })
      continue
    }
    // ---- id ----
    let id_str : String = match map.get("id") {
      Some(@jsonlib.Json::Number(_, ..)) | Some(@jsonlib.Json::String(_)) =>
        @json_ext.json_scalar_text(map.get("id")).unwrap_or("")
      Some(@jsonlib.Json::Null) | None => ""
      Some(_) => {
        losses.push({
          field_path: "\{tag}.id",
          reason: "id 类型非法，记录 id 由 RecordIdProvider 生成",
        })
        ""
      }
    }
    // ---- 作者 ----
    let author_raw : String = match map.get("author") {
      Some(@jsonlib.Json::Number(_, ..)) | Some(@jsonlib.Json::String(_)) =>
        @json_ext.json_scalar_text(map.get("author")).unwrap_or("")
      Some(@jsonlib.Json::Null) | None => ""
      Some(_) => {
        losses.push({
          field_path: "\{tag}.author",
          reason: "author 类型非法，按匿名处理",
        })
        ""
      }
    }
    let author_id = if author_raw != "" && author_raw != "0" {
      author_raw
    } else {
      ""
    }
    // ---- 颜色 ----
    let (color_argb, opacity, color_invalid) = match map.get("color") {
      None | Some(@jsonlib.Json::Null) => (DONGMANGUO_DEF_COLOR, None, false)
      Some(@jsonlib.Json::String(s)) =>
        match parse_hex_argb(s) {
          Some(pair) => (pair.0, pair.1, false)
          None => (DONGMANGUO_DEF_COLOR, None, true)
        }
      Some(_) => (DONGMANGUO_DEF_COLOR, None, true)
    }
    if color_invalid {
      losses.push({
        field_path: "\{tag}.color",
        reason: "color 非法，回退 0xFFFFFFFF",
      })
    }
    // ---- 位置 ----
    let (placement, type7_advanced, type_invalid) = match map.get("type") {
      None | Some(@jsonlib.Json::Null) => (@v3.PLACEMENT_SCROLL_RTL, false, false)
      Some(v) =>
        match checked_int64(Some(v)) {
          Some(t) =>
            if t == 0L {
              (@v3.PLACEMENT_SCROLL_RTL, false, false)
            } else if t == 1L {
              (@v3.PLACEMENT_TOP, false, false)
            } else if t == 2L {
              (@v3.PLACEMENT_BOTTOM, false, false)
            } else if t == 7L {
              (@v3.PLACEMENT_SCROLL_RTL, true, false)
            } else {
              (@v3.PLACEMENT_SCROLL_RTL, false, true)
            }
          None => (@v3.PLACEMENT_SCROLL_RTL, false, true)
        }
    }
    if type_invalid {
      losses.push({
        field_path: "\{tag}.type",
        reason: "type 不在 0/1/2/7 内或非法，按滚动处理",
      })
    }
    let advanced = type7_advanced && is_advanced_text(text)
    // ---- 字号 ----
    let (size_px, size_invalid) = match map.get("fontSize") {
      None | Some(@jsonlib.Json::Null) => (DONGMANGUO_DEF_FONTSIZE, false)
      Some(v) =>
        match checked_int64(Some(v)) {
          Some(n) =>
            if n == 0L {
              (DONGMANGUO_DEF_FONTSIZE, false)
            } else if n == 18L || n == 25L || n == 36L {
              (n.to_uint(), false)
            } else {
              (DONGMANGUO_DEF_FONTSIZE, true)
            }
          None => (DONGMANGUO_DEF_FONTSIZE, true)
        }
    }
    if size_invalid {
      losses.push({
        field_path: "\{tag}.fontSize",
        reason: "fontSize 非 18/25/36 档位，按官方 fromWire 回退 25",
      })
    }
    // ---- 特效 / 皮肤 ----
    let effect_active = match map.get("effect") {
      None | Some(@jsonlib.Json::Null) => false
      Some(@jsonlib.Json::String(s)) => is_known_effect(s)
      Some(_) => {
        losses.push({
          field_path: "\{tag}.effect",
          reason: "effect 非字符串，按无特效处理",
        })
        false
      }
    }
    let skin_active = match map.get("skinId") {
      None | Some(@jsonlib.Json::Null) => false
      Some(@jsonlib.Json::String(s)) => {
        let t = s.trim().to_owned()
        t != "" && t != "0"
      }
      Some(@jsonlib.Json::Number(_, ..)) =>
        match @json_ext.json_scalar_text(map.get("skinId")) {
          Some(s) => s != "" && s != "0"
          None => false
        }
      Some(_) => {
        losses.push({
          field_path: "\{tag}.skinId",
          reason: "skinId 类型非法，按无皮肤处理",
        })
        false
      }
    }
    let advanced = advanced || effect_active || skin_active
    let tags : Array[@v3.Tag] = []
    if advanced {
      tags.push(@v3.Tag::TAG_ADVANCED)
    }
    let content_body : @v3.DanmakuContent_Body = if advanced {
      @v3.DanmakuContent_Body::Native(utf8(text))
    } else {
      @v3.DanmakuContent_Body::Text(text)
    }
    // ---- 语义体 ----
    let data : @v3.Danmaku = {
      time: Some({ position_ms, duration_ms: None, }),
      author: if author_id != "" {
        Some({ id: Some({ domain: DONGMANGUO_PLATFORM, id: author_id, }), })
      } else {
        None
      },
      classification: Some({ tags, }),
      appearance: Some({
        placement,
        font: Some({
          size_px: Some(size_px),
          color_argb: Some(color_argb),
          opacity,
          gradient: None,
          bold: None,
        }),
      }),
      content: Some({ body: content_body, }),
      send_time: None,
    }
    let content_digest = @digest.semantic_digest(data)
    let record_id = if id_str != "" {
      id_str
    } else {
      idp.new_record_id()
    }
    let origin_id = @identity.origin_id_v1(
      DONGMANGUO_PLATFORM,
      media_id=self.media_id,
      danmaku_id=if id_str != "" {
        id_str
      } else {
        tracker.next_fallback_danmaku_id(content_digest)
      },
      author_id=author_id,
    )
    records.push({
      id: record_id,
      data: Some(data),
      content_digest: Some(content_digest),
    })
    let extensions : Array[@v3.ExtensionPayload] = []
    let mut _origin_pid = ""
    extensions.push(ext(DONGMANGUO_EXT_EXTRA, extra_item_json(map)))
    if id_str != "" {
      _origin_pid = id_str
    }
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
        platform: DONGMANGUO_PLATFORM,
        format: DONGMANGUO_FORMAT,
        source_media: source_media,
        adapter_id: DONGMANGUO_JSON_ID,
        adapter_version: DONGMANGUO_ADAPTER_VERSION,
        default_fidelity: _default_fid,
        extensions: [],
      })
      let _rec_fid = if _eff_fid == _default_fid { None } else { _eff_fid }
      origins.push({
        id: origin_id,
        meta_index: _meta_idx,
        source_danmaku: if id_str != "" {
        Some({ domain: DONGMANGUO_PLATFORM, id: id_str, })
      } else {
        None
      },
        source_author: if author_id != "" {
        Some({ domain: DONGMANGUO_PLATFORM, id: author_id, })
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
            locator: @v3.RecordLocator_Locator::Ordinal(
              current_ordinal.reinterpret_as_uint(),
            ),
          }),
          raw: None,
        },
      ],
    })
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
    weight_signals: [],
    relations: [],
    merge_groups: [],
    header: None,
    dedupe_report: None,
    origin_metas,
  }
}

///|
pub impl @adapter_api.DanmakuAdapter for DongmanguoJsonAdapter with fn info(
  self,
) -> @adapter_api.AdapterInfo {
  ignore(self)
  {
    id: DONGMANGUO_JSON_ID,
    version: DONGMANGUO_ADAPTER_VERSION,
    platform: DONGMANGUO_PLATFORM,
    carrier: "json",
    format_version: None,
    source: None,
  }
}

///|
pub impl @adapter_api.DanmakuAdapter for DongmanguoJsonAdapter with fn detect(
  self,
  bytes : Bytes,
) -> Bool {
  ignore(self)
  if !@json_ext.bytes_contains(bytes, "\"list\"") &&
    !@json_ext.bytes_contains(bytes, "\"text\"") {
    return false
  }
  let result : Result[Bool, Error] = Ok(
    match @jsonlib.parse(bytes_to_string(bytes), preserve_number_repr=true) {
      @jsonlib.Json::Array(arr) => array_has_item(arr)
      @jsonlib.Json::Object(m) => detect_structure(m)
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
pub impl @adapter_api.DanmakuAdapter for DongmanguoJsonAdapter with fn import_bytes(
  self,
  bytes : Bytes,
  idp : &@identity.RecordIdProvider,
) -> @v3.DanmakuBundle raise {
  let root = @jsonlib.parse(bytes_to_string(bytes), preserve_number_repr=true) catch {
    _ =>
      raise @adapter_api.AdapterError::MalformedInput(
        "dongmanguo JSON 解析失败",
      )
  }
  let items : Array[@jsonlib.Json] = match root {
    @jsonlib.Json::Array(arr) => arr
    @jsonlib.Json::Object(m) =>
      match find_list(m) {
        Some(arr) => arr
        None =>
          raise @adapter_api.AdapterError::MalformedInput(
            "缺少 data.list（非动漫共和国弹幕 JSON）",
          )
      }
    _ =>
      raise @adapter_api.AdapterError::MalformedInput(
        "缺少 data.list（非动漫共和国弹幕 JSON）",
      )
  }
  import_items(self, bytes, items, idp)
}

///|
/// 统一流式接口：所有 adapter 都以 parse_stream(self) 创建有状态会话。
pub impl @adapter_api.StreamParsable for DongmanguoJsonAdapter with fn new_stream(
  self,
) -> @adapter_api.ChunkAccumulatingStream {
  @adapter_api.ChunkAccumulatingStream::new(self)
}

///|
pub impl @adapter_api.DanmakuAdapter for DongmanguoJsonAdapter with fn import_bytes_with_config(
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
    Some(id) => DongmanguoJsonAdapter::with_media_id(id)
    None => self
  }
  @adapter_api.DanmakuAdapter::import_bytes(target, bytes, idp)
}
