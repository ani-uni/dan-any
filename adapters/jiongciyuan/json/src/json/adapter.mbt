// 囧次元（jiongciyuan）弹幕 JSON 适配器。
//
// 当前官方原生客户端（POST /api/bullet/searchForBulletComments）响应：
//   {"code":200,"message":"操作成功","data":[
//     {"time":8,"list":[{"my":false,"content":"文本","color":"#ffffff"}]}
//   ]}
// time 为秒，color 为 #RRGGBB（或 #AARRGGBB），list 项无位置/作者字段。
//
// 旧版 /app/danmu 明文响应（兼容保留）：
//   {"code":200,"message":"success","data":{"total":N,"items":[
//     {"id":1,"uid":42,"time_point":12345,"content":"{\"content\":\"..\",\"color\":4294967295,\"type\":0}"}
//   ]}}
// content 为 JSON 字符串：content=文本、color=ARGB 整数（默认 0xFFFFFFFF）、
// type=0 滚动 / 2 顶部 / 4 底部；非 JSON 对象按纯文本 + 默认样式处理。

///|
pub const JIONGCIYUAN_JSON_ID : String = "dan_any.adapter.jiongciyuan-json"

///|
pub const JIONGCIYUAN_PLATFORM : String = "jiongciyuan"

///|
const JIONGCIYUAN_ADAPTER_VERSION : String = "0.1.0"

///|
pub const JIONGCIYUAN_FORMAT : String = "jiongciyuan.json"

///|
pub const JIONGCIYUAN_EXT_EXTRA : String = "jiongciyuan.extra"

///|
const JIONGCIYUAN_EXT_BULLET : String = "jiongciyuan.bullet.extra"

///|
const JIONGCIYUAN_DEF_COLOR : UInt32 = 0xFFFFFFFFU

///|
/// 囧次元弹幕 JSON 适配器
#derive(Eq)
pub struct JiongciyuanJsonAdapter {
  /// 媒体标识（vid/play/part 等媒体身份；响应不回传，由配置注入，
  /// 参与 source_media 与 origin_id_v1 的媒体身份材料）
  media_id : String
}

///|
pub fn JiongciyuanJsonAdapter::new() -> Self {
  { media_id: "", }
}

///|
pub fn JiongciyuanJsonAdapter::with_media_id(media_id : String) -> Self {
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
/// 新格式 list 项：对象且含字符串 content 与 color。
fn looks_like_bullet_item(m : Map[String, @jsonlib.Json]) -> Bool {
  match (m.get("content"), m.get("color")) {
    (Some(@jsonlib.Json::String(_)), Some(@jsonlib.Json::String(_))) => true
    _ => false
  }
}

///|
/// 新格式分组：含 time（数字或字符串）与包含合法 item 的 list 数组。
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
/// 找到新格式弹幕分组数组：对象经最多 4 层 `.data` 解包后为数组。
fn find_bullet_groups(
  root : Map[String, @jsonlib.Json],
) -> Array[@jsonlib.Json]? {
  let mut cur = root
  let mut depth = 0
  while depth <= 4 {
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
        } else if cur.get("code") is Some(_) && cur.get("message") is Some(_) {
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
/// 元素是否像囧次元弹幕：对象且同时含 time_point 与字符串 content。
fn looks_like_item(m : Map[String, @jsonlib.Json]) -> Bool {
  let has_time = match m.get("time_point") {
    Some(@jsonlib.Json::Number(_, ..)) | Some(@jsonlib.Json::String(_)) => true
    _ => false
  }
  let has_content = match m.get("content") {
    Some(@jsonlib.Json::String(_)) => true
    _ => false
  }
  has_time && has_content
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
fn array_items_detect(arr : Array[@jsonlib.Json]) -> Bool {
  arr.length() > 0 && array_has_item(arr)
}

///|
/// 找到 items 数组：根为裸数组，或对象经最多 4 层 `.data` 解包后含 items 数组。
fn find_items(root : Map[String, @jsonlib.Json]) -> Array[@jsonlib.Json]? {
  let mut cur = root
  let mut depth = 0
  while depth <= 4 {
    match cur.get("items") {
      Some(@jsonlib.Json::Array(arr)) => return Some(arr)
      _ => ()
    }
    match cur.get("data") {
      Some(@jsonlib.Json::Object(next)) => {
        cur = next
        depth += 1
      }
      Some(@jsonlib.Json::Array(arr)) =>
        if array_items_detect(arr) {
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
/// 检测：官方信封 `{code,message,data:{total,items}}`、多层 `.data` 或裸 items 数组。
fn detect_structure(root_obj : Map[String, @jsonlib.Json]) -> Bool {
  let mut saw_code = false
  let mut saw_msg = false
  let mut cur = root_obj
  let mut depth = 0
  while depth <= 4 {
    if cur.get("code") is Some(_) {
      saw_code = true
    }
    if cur.get("message") is Some(_) {
      saw_msg = true
    }
    match cur.get("items") {
      Some(@jsonlib.Json::Array(arr)) =>
        if arr.length() > 0 {
          return array_has_item(arr)
        } else {
          // 空响应仅由带 code/message 的官方信封承担，避免任意分页对象误命中
          return saw_code && saw_msg && cur.get("total") is Some(_)
        }
      _ => ()
    }
    match cur.get("data") {
      Some(@jsonlib.Json::Object(next)) => {
        cur = next
        depth += 1
      }
      Some(@jsonlib.Json::Array(arr)) => return array_items_detect(arr)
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
/// 解析 ARGB 整数：32 位无符号、有符号 int32 负数（二补码）、或 0..0xFFFFFF 不透明 RGB。
/// 返回 (color_argb, opacity?)；无法解析 → None。
fn parse_color_value(jv : @jsonlib.Json?) -> (UInt32, UInt32?)? {
  let v = match checked_int64(jv) {
    Some(v) => v
    None => return None
  }
  let raw : Int64 = if v >= 0L && v <= 4294967295L {
    v
  } else if v < 0L && v >= -2147483648L {
    v + 4294967296L
  } else {
    return None
  }
  let argb : UInt32 = if raw <= 16777215L {
    0xFF000000U | raw.to_uint()
  } else {
    raw.to_uint()
  }
  Some((argb, opacity_from_argb(argb)))
}

///|
/// 解析新格式 hex 颜色（#RRGGBB 或 #AARRGGBB，可省略 #）→ (ARGB, opacity?)。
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
fn placement_of_type(type_int : Int64) -> @v3.Placement {
  if type_int == 2L {
    @v3.PLACEMENT_TOP
  } else if type_int == 4L {
    @v3.PLACEMENT_BOTTOM
  } else {
    @v3.PLACEMENT_SCROLL_RTL
  }
}

///|
fn type_of_placement(p : @v3.Placement) -> Int32 {
  match p {
    @v3.PLACEMENT_TOP => 2
    @v3.PLACEMENT_BOTTOM => 4
    _ => 0
  }
}

///|
priv struct ParsedContent {
  text : String
  color_argb : UInt32
  opacity : UInt32?
  placement : @v3.Placement
  color_invalid : Bool
  type_invalid : Bool
}

///|
/// 解析 item.content 字符串：JSON 对象取其 content/color/type；
/// 非 JSON 对象（解析失败或非对象）回退为纯文本 + 默认白色滚动。
fn parse_content(raw : String) -> ParsedContent {
  let parsed : Result[@jsonlib.Json, Error] = Ok(
    @jsonlib.parse(raw, preserve_number_repr=true),
  ) catch {
    e => Err(e)
  }
  let inner : Map[String, @jsonlib.Json]? = match parsed {
    Ok(@jsonlib.Json::Object(m)) => Some(m)
    _ => None
  }
  match inner {
    Some(m) => {
      let text = match m.get("content") {
        Some(@jsonlib.Json::String(s)) => s
        _ => ""
      }
      let (color_argb, opacity, color_invalid) = match m.get("color") {
        None | Some(@jsonlib.Json::Null) => (JIONGCIYUAN_DEF_COLOR, None, false)
        Some(v) =>
          match parse_color_value(Some(v)) {
            Some(pair) => (pair.0, pair.1, false)
            None => (JIONGCIYUAN_DEF_COLOR, None, true)
          }
      }
      let (placement, type_invalid) = match m.get("type") {
        None | Some(@jsonlib.Json::Null) => (@v3.PLACEMENT_SCROLL_RTL, false)
        Some(v) =>
          match checked_int64(Some(v)) {
            Some(t) =>
              if t == 0L || t == 2L || t == 4L {
                (placement_of_type(t), false)
              } else {
                (@v3.PLACEMENT_SCROLL_RTL, true)
              }
            None => (@v3.PLACEMENT_SCROLL_RTL, true)
          }
      }
      { text, color_argb, opacity, placement, color_invalid, type_invalid, }
    }
    None =>
      {
        text: raw,
        color_argb: JIONGCIYUAN_DEF_COLOR,
        opacity: None,
        placement: @v3.PLACEMENT_SCROLL_RTL,
        color_invalid: false,
        type_invalid: false,
      }
  }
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
/// 新格式扩展载荷：保存原始分组 time 与原始 item（去除 dan_any）。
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
priv enum JiongciyuanShape {
  LegacyItems(Array[@jsonlib.Json])
  BulletGroups(Array[@jsonlib.Json])
}

///|
pub impl @adapter_api.DanmakuAdapter for JiongciyuanJsonAdapter with fn info(
  self,
) -> @adapter_api.AdapterInfo {
  ignore(self)
  {
    id: JIONGCIYUAN_JSON_ID,
    version: JIONGCIYUAN_ADAPTER_VERSION,
    platform: JIONGCIYUAN_PLATFORM,
    carrier: "json",
    format_version: None,
    source: None,
  }
}

///|
pub impl @adapter_api.DanmakuAdapter for JiongciyuanJsonAdapter with fn detect(
  self,
  bytes : Bytes,
) -> Bool {
  ignore(self)
  if !@json_ext.bytes_contains(bytes, "\"time_point\"") &&
    !@json_ext.bytes_contains(bytes, "\"items\"") &&
    !@json_ext.bytes_contains(bytes, "\"list\"") &&
    !@json_ext.bytes_contains(bytes, "\"code\"") {
    return false
  }
  let result : Result[Bool, Error] = Ok(
    match @jsonlib.parse(bytes_to_string(bytes), preserve_number_repr=true) {
      @jsonlib.Json::Array(arr) =>
        array_items_detect(arr) || array_has_bullet_group(arr)
      @jsonlib.Json::Object(m) =>
        detect_structure(m) || detect_bullet_structure(m)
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
pub impl @adapter_api.DanmakuAdapter for JiongciyuanJsonAdapter with fn import_bytes(
  self,
  bytes : Bytes,
  idp : &@identity.RecordIdProvider,
) -> @v3.DanmakuBundle raise {
  let root = @jsonlib.parse(bytes_to_string(bytes), preserve_number_repr=true) catch {
    _ =>
      raise @adapter_api.AdapterError::MalformedInput(
        "jiongciyuan JSON 解析失败",
      )
  }
  let shape : JiongciyuanShape = match root {
    @jsonlib.Json::Array(arr) =>
      if array_has_bullet_group(arr) {
        BulletGroups(arr)
      } else {
        LegacyItems(arr)
      }
    @jsonlib.Json::Object(m) =>
      match find_items(m) {
        Some(arr) => LegacyItems(arr)
        None =>
          match find_bullet_groups(m) {
            Some(groups) => BulletGroups(groups)
            None =>
              raise @adapter_api.AdapterError::MalformedInput(
                "缺少 data.items 或 data 弹幕分组数组（非囧次元弹幕 JSON）",
              )
          }
      }
    _ =>
      raise @adapter_api.AdapterError::MalformedInput(
        "缺少 data.items 或 data 弹幕分组数组（非囧次元弹幕 JSON）",
      )
  }
  let items : Array[@jsonlib.Json] = match shape {
    BulletGroups(groups) =>
      return import_bullet_groups(self, bytes, groups, idp)
    LegacyItems(arr) => arr
  }
  let records : Array[@v3.DanmakuRecord] = []
  let origins : Array[@v3.OriginRecord] = []
  let origin_metas : Array[@v3.OriginMeta] = []
  let links : Array[@v3.OriginLink] = []
  let losses : Array[@v3.FieldLoss] = []
  let notes : Array[String] = []
  notes.push("time_point 为毫秒整数，直取 position_ms")
  notes.push(
    "content 为 JSON 字符串：content 文本、color 32 位 ARGB（默认 4294967295）、type 0=滚动/2=顶部/4=底部；非 JSON 对象按纯文本 + 默认白色滚动导入",
  )
  notes.push(
    "color 允许 0..0xFFFFFF 不透明 RGB 与有符号 int32 负数（二补码）；alpha<255 时映射 opacity 百分比",
  )
  notes.push("uid 非空且非 0 时作为 author.id；缺失/0 视为匿名")
  notes.push(
    "格式无字号、发送时间、weight 字段：不置 size_px/send_time，不发 WeightSignal",
  )
  notes.push(
    "id 作为平台作用域 ID；缺失时记录 id 由 RecordIdProvider 生成，origin 退化用语义内容摘要 + 同摘要出现次序；适配器内不做重复 ID 去重",
  )
  let source_media : @v3.MediaIdentifier? = if self.media_id != "" {
    Some({ platform: JIONGCIYUAN_PLATFORM, media_id: self.media_id, })
  } else {
    None
  }
  let tracker = @identity.DigestOriginTracker::new()
  let mut ordinal = 0
  @progress.begin_import_batch(items.length())
  for item in items {
    @progress.report_advance()
    let current_ordinal = ordinal
    let tag = "items[\{current_ordinal}]"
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
          "jiongciyuan \{tag}.dan_any 字段非字符串（内嵌载体已损坏）",
        )
    }
    match @dan_any.decode_embedded(dan_any_str) {
      @dan_any.DanAnyDecodeResult::Lossy =>
        raise @adapter_api.AdapterError::LossyReimportRejected(
          "jiongciyuan \{tag} 有损转换产物不允许反向还原",
        )
      @dan_any.DanAnyDecodeResult::Invalid(reason) =>
        raise @adapter_api.AdapterError::MalformedInput(
          "jiongciyuan \{tag} \{reason}",
        )
      @dan_any.DanAnyDecodeResult::Restored(restored) => {
        let _restored_meta_idx = @json_ext.intern_origin_meta(origin_metas, {
          platform: JIONGCIYUAN_PLATFORM,
          format: JIONGCIYUAN_FORMAT,
          source_media: if self.media_id != "" { Some({ platform: JIONGCIYUAN_PLATFORM, media_id: self.media_id }) } else { None },
          adapter_id: JIONGCIYUAN_JSON_ID,
          adapter_version: JIONGCIYUAN_ADAPTER_VERSION,
          default_fidelity: None,
          extensions: [],
        })
        let (origin, link) = @dan_any.build_restored_origin(
          platform=JIONGCIYUAN_PLATFORM,
          format=JIONGCIYUAN_FORMAT,
          adapter_id=JIONGCIYUAN_JSON_ID,
          adapter_version=JIONGCIYUAN_ADAPTER_VERSION,
          restored~,
          media_id=self.media_id,
          ordinal=current_ordinal,
          extra_extensions=[ext(JIONGCIYUAN_EXT_EXTRA, extra_item_json(map))],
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
    let position_ms : UInt32? = match checked_int64(map.get("time_point")) {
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
          field_path: "\{tag}.time_point",
          reason: "time_point 缺失、非整数或越界，已跳过该条",
        })
        continue
      }
    }
    // ---- content 字符串 ----
    let raw_content = match map.get("content") {
      Some(@jsonlib.Json::String(s)) => s
      _ => {
        losses.push({
          field_path: "\{tag}.content",
          reason: "content 缺失或非字符串，已跳过该条",
        })
        continue
      }
    }
    let parsed_content = parse_content(raw_content)
    let text = parsed_content.text
    if text.trim().to_owned() == "" {
      losses.push({
        field_path: "\{tag}.content",
        reason: "空/纯空白文本弹幕已跳过（标准模型拒绝空内容），原始字节保留",
      })
      continue
    }
    if parsed_content.color_invalid {
      losses.push({
        field_path: "\{tag}.content.color",
        reason: "color 非法，回退 0xFFFFFFFF",
      })
    }
    if parsed_content.type_invalid {
      losses.push({
        field_path: "\{tag}.content.type",
        reason: "type 不在 0/2/4 内，按滚动处理",
      })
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
    // ---- uid（作者 ID）----
    let uid_raw : String = match map.get("uid") {
      Some(@jsonlib.Json::Number(_, ..)) | Some(@jsonlib.Json::String(_)) =>
        @json_ext.json_scalar_text(map.get("uid")).unwrap_or("")
      Some(@jsonlib.Json::Null) | None => ""
      Some(_) => {
        losses.push({
          field_path: "\{tag}.uid",
          reason: "uid 类型非法，按匿名处理",
        })
        ""
      }
    }
    let author_id = if uid_raw != "" && uid_raw != "0" { uid_raw } else { "" }
    // ---- 语义体 ----
    let data : @v3.Danmaku = {
      time: Some({ position_ms, duration_ms: None, }),
      author: if author_id != "" {
        Some({ id: Some({ domain: JIONGCIYUAN_PLATFORM, id: author_id, }), })
      } else {
        None
      },
      classification: Some({ tags: [], }),
      appearance: Some({
        placement: parsed_content.placement,
        font: Some({
          size_px: None,
          color_argb: Some(parsed_content.color_argb),
          opacity: parsed_content.opacity,
          gradient: None,
          bold: None,
        }),
      }),
      content: Some({ body: @v3.DanmakuContent_Body::Text(text), }),
      send_time: None,
    }
    let content_digest = @digest.semantic_digest(data)
    let record_id = if id_str != "" { id_str } else { idp.new_record_id() }
    let origin_id = @identity.origin_id_v1(
      JIONGCIYUAN_PLATFORM,
      media_id=self.media_id,
      danmaku_id=if id_str != "" {
        id_str
      } else {
        tracker.next_fallback_danmaku_id(content_digest)
      },
      author_id~,
    )
    records.push({
      id: record_id,
      data: Some(data),
      content_digest: Some(content_digest),
    })
    let extensions : Array[@v3.ExtensionPayload] = []
    let mut _origin_pid = ""
    extensions.push(ext(JIONGCIYUAN_EXT_EXTRA, extra_item_json(map)))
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
        platform: JIONGCIYUAN_PLATFORM,
        format: JIONGCIYUAN_FORMAT,
        source_media: source_media,
        adapter_id: JIONGCIYUAN_JSON_ID,
        adapter_version: JIONGCIYUAN_ADAPTER_VERSION,
        default_fidelity: _default_fid,
        extensions: [],
      })
      let _rec_fid = if _eff_fid == _default_fid { None } else { _eff_fid }
      origins.push({
        id: origin_id,
        meta_index: _meta_idx,
        source_danmaku: if id_str != "" {
        Some({ domain: JIONGCIYUAN_PLATFORM, id: id_str, })
      } else {
        None
      },
        source_author: if author_id != "" {
        Some({ domain: JIONGCIYUAN_PLATFORM, id: author_id, })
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
fn import_bullet_groups(
  self : JiongciyuanJsonAdapter,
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
  notes.push("新格式 time 为秒，position_ms = time * 1000")
  notes.push(
    "新格式 list 项仅有 my/content/color（#RRGGBB 或 #AARRGGBB）；无位置/作者/平台 ID，全部按滚动导入，记录 id 由 RecordIdProvider 生成",
  )
  notes.push(
    "color 无效时回退 0xFFFFFFFF 并记 FieldLoss；#AARRGGBB 的 alpha<255 时映射 opacity 百分比",
  )
  notes.push(
    "my 原值保存在 jiongciyuan.bullet.extra，不映射为语义字段",
  )
  notes.push(
    "记录定位 Ordinal 为分组展平后的条目下标；origin 退化用语义内容摘要 + 同摘要出现次序",
  )
  let source_media : @v3.MediaIdentifier? = if self.media_id != "" {
    Some({ platform: JIONGCIYUAN_PLATFORM, media_id: self.media_id, })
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
            "jiongciyuan \{tag}.dan_any 字段非字符串（内嵌载体已损坏）",
          )
      }
      match @dan_any.decode_embedded(dan_any_str) {
        @dan_any.DanAnyDecodeResult::Lossy =>
          raise @adapter_api.AdapterError::LossyReimportRejected(
            "jiongciyuan \{tag} 有损转换产物不允许反向还原",
          )
        @dan_any.DanAnyDecodeResult::Invalid(reason) =>
          raise @adapter_api.AdapterError::MalformedInput(
            "jiongciyuan \{tag} \{reason}",
          )
        @dan_any.DanAnyDecodeResult::Restored(restored) => {
          let _restored_meta_idx = @json_ext.intern_origin_meta(origin_metas, {
            platform: JIONGCIYUAN_PLATFORM,
            format: JIONGCIYUAN_FORMAT,
            source_media: if self.media_id != "" { Some({ platform: JIONGCIYUAN_PLATFORM, media_id: self.media_id }) } else { None },
            adapter_id: JIONGCIYUAN_JSON_ID,
            adapter_version: JIONGCIYUAN_ADAPTER_VERSION,
            default_fidelity: None,
            extensions: [],
          })
          let (origin, link) = @dan_any.build_restored_origin(
            platform=JIONGCIYUAN_PLATFORM,
            format=JIONGCIYUAN_FORMAT,
            adapter_id=JIONGCIYUAN_JSON_ID,
            adapter_version=JIONGCIYUAN_ADAPTER_VERSION,
            restored~,
            media_id=self.media_id,
            ordinal=current_ordinal,
            extra_extensions=[ext(JIONGCIYUAN_EXT_BULLET, bullet_extra)],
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
        None | Some(@jsonlib.Json::Null) => (JIONGCIYUAN_DEF_COLOR, None, false)
        Some(@jsonlib.Json::String(s)) =>
          match parse_hex_argb(s) {
            Some(pair) => (pair.0, pair.1, false)
            None => (JIONGCIYUAN_DEF_COLOR, None, true)
          }
        Some(_) => (JIONGCIYUAN_DEF_COLOR, None, true)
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
        JIONGCIYUAN_PLATFORM,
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
        ext(JIONGCIYUAN_EXT_BULLET, bullet_extra),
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
          Some(ff) if ff.semantic_fidelity == @v3.FIDELITY_EXACT_SEMANTIC && ff.note is None => Some(ff)
          _ => Some({ byte_fidelity: @v3.FIDELITY_EXACT_BYTE, semantic_fidelity: @v3.FIDELITY_EXACT_SEMANTIC, note: None })
        }
        let _meta_idx = @json_ext.intern_origin_meta(origin_metas, {
          platform: JIONGCIYUAN_PLATFORM,
          format: JIONGCIYUAN_FORMAT,
          source_media: source_media,
          adapter_id: JIONGCIYUAN_JSON_ID,
          adapter_version: JIONGCIYUAN_ADAPTER_VERSION,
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
pub impl @adapter_api.StreamParsable for JiongciyuanJsonAdapter with fn new_stream(
  self,
) -> @adapter_api.ChunkAccumulatingStream {
  @adapter_api.ChunkAccumulatingStream::new(self)
}

///|
pub impl @adapter_api.DanmakuAdapter for JiongciyuanJsonAdapter with fn import_bytes_with_config(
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
    Some(id) => JiongciyuanJsonAdapter::with_media_id(id)
    None => self
  }
  @adapter_api.DanmakuAdapter::import_bytes(target, bytes, idp)
}
