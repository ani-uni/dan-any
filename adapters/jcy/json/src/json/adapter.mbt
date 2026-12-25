// 囧次元（jcy）弹幕 JSON 适配器。
//
// 官方原生客户端（POST /api/bullet/searchForBulletComments）响应：
//   {"code":200,"message":"操作成功","data":[
//     {"time":8,"list":[{"my":false,"content":"文本","color":"#ffffff"}]}
//   ]}
// time 为秒，color 为 #RRGGBB（或 #AARRGGBB），list 项无位置/作者字段。

///|
pub const JCY_JSON_ID : String = "dan_any.adapter.jcy-json"

///|
pub const JCY_PLATFORM : String = "jcy"

///|
const JCY_ADAPTER_VERSION : String = "0.1.0"

///|
pub const JCY_FORMAT : String = "jcy.json"

///|
const JCY_EXT_BULLET : String = "jcy.bullet.extra"

///|
const JCY_DEF_COLOR : UInt32 = 0xFFFFFFFFU

///|
/// 囧次元弹幕 JSON 适配器
#derive(Eq)
pub struct JcyJsonAdapter {
  /// 媒体标识（作品名或视频 ID；响应不回传，由配置注入，
  /// 参与 source_media 与 origin_id_v1 的媒体身份材料）
  media_id : String
}

///|
pub fn JcyJsonAdapter::new() -> Self {
  { media_id: "", }
}

///|
pub fn JcyJsonAdapter::with_media_id(media_id : String) -> Self {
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
  { payload_type, data: utf8(data), }
}

///|
/// list 项：对象且含字符串 content 与 color。
fn looks_like_bullet_item(m : Map[String, @jsonlib.Json]) -> Bool {
  match (m.get("content"), m.get("color")) {
    (Some(@jsonlib.Json::String(_)), Some(@jsonlib.Json::String(_))) => true
    _ => false
  }
}

///|
/// 分组：含 time（数字或字符串）与包含合法 item 的 list 数组。
fn looks_like_bullet_group(j : @jsonlib.Json) -> Bool {
  match j {
    @jsonlib.Json::Object(m) => {
      let time_ok = checked_int64(m.get("time")) is Some(_)
      let list_ok = match m.get("list") {
        Some(@jsonlib.Json::Array(arr)) =>
          arr
          .iter()
          .any(item => {
            match item {
              @jsonlib.Json::Object(im) => looks_like_bullet_item(im)
              _ => false
            }
          })
        _ => false
      }
      time_ok && list_ok
    }
    _ => false
  }
}

///|
fn array_has_bullet_group(arr : Array[@jsonlib.Json]) -> Bool {
  arr.iter().any(j => looks_like_bullet_group(j))
}

///|
/// 找到弹幕分组数组：对象经最多 4 层 `.data` 解包后为数组。
fn find_bullet_groups(
  root : Map[String, @jsonlib.Json],
) -> Array[@jsonlib.Json]? {
  let mut saw_code = false
  let mut saw_msg = false
  let mut cur = root
  let mut depth = 0
  while depth <= 4 {
    if cur.get("code") is Some(_) {
      saw_code = true
    }
    if cur.get("message") is Some(_) {
      saw_msg = true
    }
    match cur.get("data") {
      Some(@jsonlib.Json::Object(next)) => {
        cur = next
        depth += 1
      }
      Some(@jsonlib.Json::Array(arr)) =>
        if arr.length() > 0 {
          if array_has_bullet_group(arr) {
            return Some(arr)
          } else {
            return None
          }
        } else if saw_code && saw_msg {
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
fn detect_bullet_structure(root : Map[String, @jsonlib.Json]) -> Bool {
  let mut saw_code = false
  let mut saw_msg = false
  let mut cur = root
  let mut depth = 0
  while depth <= 4 {
    if cur.get("code") is Some(_) {
      saw_code = true
    }
    if cur.get("message") is Some(_) {
      saw_msg = true
    }
    match cur.get("data") {
      Some(@jsonlib.Json::Object(next)) => {
        cur = next
        depth += 1
      }
      Some(@jsonlib.Json::Array(arr)) =>
        if arr.length() > 0 {
          return array_has_bullet_group(arr)
        } else {
          return saw_code && saw_msg
        }
      _ => return false
    }
  }
  false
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
/// 解析 hex 颜色（#RRGGBB 或 #AARRGGBB，可省略 #）→ (ARGB, opacity?)。
fn parse_hex_argb(s : String) -> (UInt32, UInt32?)? {
  let mut v = s.trim().to_owned()
  if v.has_prefix("#") {
    v = v[1:].to_owned()
  }
  let len = v.length()
  if len != 6 && len != 8 {
    return None
  }
  let mut r = 0U
  let mut i = 0
  while i < len {
    let d = match v.get_char(i) {
      Some(ch) => {
        let code = ch.to_int()
        if code >= 0x30 && code <= 0x39 {
          Some(code - 0x30)
        } else if code >= 0x61 && code <= 0x66 {
          Some(code - 0x61 + 10)
        } else if code >= 0x41 && code <= 0x46 {
          Some(code - 0x41 + 10)
        } else {
          None
        }
      }
      None => None
    }
    match d {
      Some(x) => r = (r << 4) | x.reinterpret_as_uint()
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
/// 扩展载荷：保存原始分组 time 与原始 item（去除 dan_any）。
fn bullet_extra_json(
  time_jv : @jsonlib.Json?,
  map : Map[String, @jsonlib.Json],
) -> String {
  let item_out : Map[String, @jsonlib.Json] = Map([])
  for k in map.keys() {
    if k != @dan_any.DAN_ANY_KEY {
      item_out[k] = map[k]
    }
  }
  let out : Map[String, @jsonlib.Json] = Map([])
  out["time"] = match time_jv {
    Some(v) => v
    None => @jsonlib.Json::null()
  }
  out["item"] = @jsonlib.Json::object(item_out)
  @jsonlib.Json::object(out).stringify()
}

///|
pub impl @adapter_api.DanmakuAdapter for JcyJsonAdapter with fn info(self) -> @adapter_api.AdapterInfo {
  ignore(self)
  {
    id: JCY_JSON_ID,
    version: JCY_ADAPTER_VERSION,
    platform: JCY_PLATFORM,
    carrier: "json",
    format_version: None,
    source: None,
  }
}

///|
pub impl @adapter_api.DanmakuAdapter for JcyJsonAdapter with fn detect(
  self,
  bytes : Bytes,
) -> Bool {
  ignore(self)
  if !@json_ext.bytes_contains(bytes, "\"list\"") &&
    !@json_ext.bytes_contains(bytes, "\"code\"") {
    return false
  }
  let result : Result[Bool, Error] = Ok(
    match @jsonlib.parse(bytes_to_string(bytes), preserve_number_repr=true) {
      @jsonlib.Json::Array(arr) => array_has_bullet_group(arr)
      @jsonlib.Json::Object(m) => detect_bullet_structure(m)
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
pub impl @adapter_api.DanmakuAdapter for JcyJsonAdapter with fn import_bytes(
  self,
  bytes : Bytes,
  idp : &@identity.RecordIdProvider,
) -> @v3.DanmakuBundle raise {
  let root = @jsonlib.parse(bytes_to_string(bytes), preserve_number_repr=true) catch {
    _ =>
      raise @adapter_api.AdapterError::MalformedInput("jcy JSON 解析失败")
  }
  let groups : Array[@jsonlib.Json] = match root {
    @jsonlib.Json::Array(arr) =>
      if array_has_bullet_group(arr) {
        arr
      } else {
        raise @adapter_api.AdapterError::MalformedInput(
          "缺少 data 弹幕分组数组（非囧次元弹幕 JSON）",
        )
      }
    @jsonlib.Json::Object(m) =>
      match find_bullet_groups(m) {
        Some(groups) => groups
        None =>
          raise @adapter_api.AdapterError::MalformedInput(
            "缺少 data 弹幕分组数组（非囧次元弹幕 JSON）",
          )
      }
    _ =>
      raise @adapter_api.AdapterError::MalformedInput(
        "缺少 data 弹幕分组数组（非囧次元弹幕 JSON）",
      )
  }
  import_groups(self, bytes, groups, idp)
}

///|
fn import_groups(
  self : JcyJsonAdapter,
  bytes : Bytes,
  groups : Array[@jsonlib.Json],
  idp : &@identity.RecordIdProvider,
) -> @v3.DanmakuBundle raise {
  let records : Array[@v3.DanmakuRecord] = []
  let origins : Array[@v3.OriginRecord] = []
  let origin_metas : Array[@v3.OriginMeta] = []
  let links : Array[@v3.OriginLink] = []
  let losses : Array[@v3.FieldLoss] = []
  let notes : Array[String] = []
  notes.push("time 为秒，position_ms = time * 1000")
  notes.push(
    "list 项仅有 my/content/color（#RRGGBB 或 #AARRGGBB）；无位置/作者/平台 ID，全部按滚动导入，记录 id 由 RecordIdProvider 生成",
  )
  notes.push(
    "color 无效时回退 0xFFFFFFFF 并记 FieldLoss；#AARRGGBB 的 alpha<255 时映射 opacity 百分比",
  )
  notes.push("my 原值保存在 jcy.bullet.extra，不映射为语义字段")
  notes.push(
    "记录定位 Ordinal 为分组展平后的条目下标；origin 退化用语义内容摘要 + 同摘要出现次序",
  )
  let source_media : @v3.MediaIdentifier? = if self.media_id != "" {
    Some({ platform: JCY_PLATFORM, media_id: self.media_id, })
  } else {
    None
  }
  let tracker = @identity.DigestOriginTracker::new()
  let mut total_items = 0
  for group in groups {
    match group {
      @jsonlib.Json::Object(gm) =>
        match gm.get("list") {
          Some(@jsonlib.Json::Array(arr)) => total_items += arr.length()
          _ => ()
        }
      _ => ()
    }
  }
  @progress.begin_import_batch(total_items)
  let mut ordinal = 0
  let mut gi = 0
  while gi < groups.length() {
    let g_index = gi
    gi += 1
    let group = groups[g_index]
    let group_map = match group {
      @jsonlib.Json::Object(m) => m
      _ => {
        losses.push({
          field_path: "data[\{g_index}]",
          reason: "非对象分组，已跳过",
        })
        continue
      }
    }
    let group_time_jv = group_map.get("time")
    let list = match group_map.get("list") {
      Some(@jsonlib.Json::Array(arr)) => arr
      _ => {
        losses.push({
          field_path: "data[\{g_index}].list",
          reason: "list 缺失或非数组，已跳过该组",
        })
        continue
      }
    }
    let mut ii = 0
    while ii < list.length() {
      @progress.report_advance()
      let current_ordinal = ordinal
      let tag = "data[\{g_index}].list[\{ii}]"
      let item_j = list[ii]
      ii += 1
      ordinal += 1
      let losses_before = losses.length()
      let map = match item_j {
        @jsonlib.Json::Object(m) => m
        _ => {
          losses.push({
            field_path: tag,
            reason: "非对象元素，已跳过",
          })
          continue
        }
      }
      let bullet_extra = bullet_extra_json(group_time_jv, map)
      // ---- 反向转换器：dan_any 内嵌载体 ----
      let dan_any_str = match map.get(@dan_any.DAN_ANY_KEY) {
        Some(@jsonlib.Json::String(s)) => s
        Some(@jsonlib.Json::Null) | None => ""
        Some(_) =>
          raise @adapter_api.AdapterError::MalformedInput(
            "jcy \{tag}.dan_any 字段非字符串（内嵌载体已损坏）",
          )
      }
      match @dan_any.decode_embedded(dan_any_str) {
        @dan_any.DanAnyDecodeResult::Lossy =>
          raise @adapter_api.AdapterError::LossyReimportRejected(
            "jcy \{tag} 有损转换产物不允许反向还原",
          )
        @dan_any.DanAnyDecodeResult::Invalid(reason) =>
          raise @adapter_api.AdapterError::MalformedInput(
            "jcy \{tag} \{reason}",
          )
        @dan_any.DanAnyDecodeResult::Restored(restored) => {
          let _restored_meta_idx = @json_ext.intern_origin_meta(origin_metas, {
            platform: JCY_PLATFORM,
            format: JCY_FORMAT,
            source_media: if self.media_id != "" {
              Some({ platform: JCY_PLATFORM, media_id: self.media_id, })
            } else {
              None
            },
            adapter_id: JCY_JSON_ID,
            adapter_version: JCY_ADAPTER_VERSION,
            default_fidelity: None,
            extensions: [],
          })
          let (origin, link) = @dan_any.build_restored_origin(
            platform=JCY_PLATFORM,
            format=JCY_FORMAT,
            adapter_id=JCY_JSON_ID,
            adapter_version=JCY_ADAPTER_VERSION,
            restored~,
            media_id=self.media_id,
            ordinal=current_ordinal,
            extra_extensions=[ext(JCY_EXT_BULLET, bullet_extra)],
            meta_index=_restored_meta_idx,
          )
          records.push(restored)
          origins.push(origin)
          links.push(link)
          continue
        }
        @dan_any.DanAnyDecodeResult::Empty => ()
      }
      // ---- 时间（秒 → 毫秒）----
      let position_ms : UInt32? = match checked_int64(group_time_jv) {
        Some(v) =>
          if @time.fits_position_ms(v * 1000L) {
            Some((v * 1000L).to_uint())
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
            reason: "time 缺失、非整数秒或越界，已跳过该条",
          })
          continue
        }
      }
      // ---- content ----
      let text = match map.get("content") {
        Some(@jsonlib.Json::String(s)) => s
        _ => {
          losses.push({
            field_path: "\{tag}.content",
            reason: "content 缺失或非字符串，已跳过该条",
          })
          continue
        }
      }
      if text.trim().to_owned() == "" {
        losses.push({
          field_path: "\{tag}.content",
          reason: "空/纯空白文本弹幕已跳过（标准模型拒绝空内容），原始字节保留",
        })
        continue
      }
      // ---- color ----
      let (color_argb, opacity, color_invalid) = match map.get("color") {
        None | Some(@jsonlib.Json::Null) => (JCY_DEF_COLOR, None, false)
        Some(@jsonlib.Json::String(s)) =>
          match parse_hex_argb(s) {
            Some(pair) => (pair.0, pair.1, false)
            None => (JCY_DEF_COLOR, None, true)
          }
        Some(_) => (JCY_DEF_COLOR, None, true)
      }
      if color_invalid {
        losses.push({
          field_path: "\{tag}.color",
          reason: "color 非法，回退 0xFFFFFFFF",
        })
      }
      // ---- 语义体 ----
      let data : @v3.Danmaku = {
        time: Some({ position_ms, duration_ms: None, }),
        author: None,
        classification: Some({ tags: [], }),
        appearance: Some({
          placement: @v3.PLACEMENT_SCROLL_RTL,
          font: Some({
            size_px: None,
            color_argb: Some(color_argb),
            opacity,
            gradient: None,
            bold: None,
          }),
        }),
        content: Some({ body: @v3.DanmakuContent_Body::Text(text), }),
        send_time: None,
      }
      let content_digest = @digest.semantic_digest(data)
      let record_id = idp.new_record_id()
      let origin_id = @identity.origin_id_v1(
        JCY_PLATFORM,
        media_id=self.media_id,
        danmaku_id=tracker.next_fallback_danmaku_id(content_digest),
        author_id="",
      )
      records.push({
        id: record_id,
        data: Some(data),
        content_digest: Some(content_digest),
      })
      let extensions : Array[@v3.ExtensionPayload] = [
        ext(JCY_EXT_BULLET, bullet_extra),
      ]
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
          Some(ff) if ff.semantic_fidelity == @v3.FIDELITY_EXACT_SEMANTIC &&
            ff.note is None => Some(ff)
          _ =>
            Some({
              byte_fidelity: @v3.FIDELITY_EXACT_BYTE,
              semantic_fidelity: @v3.FIDELITY_EXACT_SEMANTIC,
              note: None,
            })
        }
        let _meta_idx = @json_ext.intern_origin_meta(origin_metas, {
          platform: JCY_PLATFORM,
          format: JCY_FORMAT,
          source_media,
          adapter_id: JCY_JSON_ID,
          adapter_version: JCY_ADAPTER_VERSION,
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
          extensions,
          platform_id: "",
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
/// 统一流式接口：所有 adapter 都以 parse_stream(self) 创建有状态会话。
pub impl @adapter_api.StreamParsable for JcyJsonAdapter with fn new_stream(self) -> @adapter_api.ChunkAccumulatingStream {
  @adapter_api.ChunkAccumulatingStream::new(self)
}

///|
pub impl @adapter_api.DanmakuAdapter for JcyJsonAdapter with fn import_bytes_with_config(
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
    Some(id) => JcyJsonAdapter::with_media_id(id)
    None => self
  }
  @adapter_api.DanmakuAdapter::import_bytes(target, bytes, idp)
}
