// 5dm 弹幕 JSON 适配器。

///|
pub const FIVEDM_JSON_ID : String = "dan_any.adapter.5dm-json"

///|
pub const FIVEDM_PLATFORM : String = "5dm"

///|
const FIVEDM_ADAPTER_VERSION : String = "0.1.0"

///|
pub const FIVEDM_EXT_EXTRA : String = "5dm.extra"

///|
const FIVEDM_EXT_RESTORED : String = "5dm.restored_carrier"

///|
/// 5dm 弹幕 JSON 适配器
#derive(Eq)
pub struct FiveDmJsonAdapter {
  media_id : String
}

///|
pub fn FiveDmJsonAdapter::new() -> Self {
  { media_id: "" }
}

///|
pub fn FiveDmJsonAdapter::with_media_id(media_id : String) -> Self {
  { media_id, }
}

///|
fn utf8(s : String) -> Bytes {
  @utf8.encode(s)
}

///|
fn bytes_to_string(b : Bytes) -> String raise {
  @utf8.decode(b.clamped_view())
}

///|
fn json_text_opt(jv : @jsonlib.Json?) -> String? {
  match jv {
    Some(@jsonlib.Json::Number(n, repr~)) =>
      match repr {
        Some(r) => Some(r.to_string())
        None => Some(n.to_string())
      }
    Some(@jsonlib.Json::String(s)) => Some(s)
    _ => None
  }
}

///|
fn json_id_text(jv : @jsonlib.Json?) -> String {
  json_text_opt(jv).unwrap_or("")
}

///|
fn valid_user_text(s : String) -> Bool {
  s != "" && s != "0"
}

///|
fn code_is_zero(jv : @jsonlib.Json?) -> Bool {
  match jv {
    None => true
    Some(@jsonlib.Json::Number(n, ..)) => n == 0.0
    Some(@jsonlib.Json::String(s)) => s == "0"
    Some(_) => false
  }
}

///|
fn object_item_looks_5dm(jv : @jsonlib.Json) -> Bool {
  match jv {
    @jsonlib.Json::Object(m) => {
      let has_time = m.get("time") is Some(_) || m.get("progress") is Some(_)
      let has_text = m.get("text") is Some(_) || m.get("content") is Some(_)
      has_time && has_text
    }
    _ => false
  }
}

///|
fn array_item_looks_5dm(jv : @jsonlib.Json) -> Bool {
  match jv {
    @jsonlib.Json::Array(arr) => {
      if arr.length() < 5 {
        return false
      }
      let type_ok = match arr[1] {
        @jsonlib.Json::String(s) =>
          s == "right" || s == "scroll" || s == "top" || s == "bottom"
        _ => false
      }
      let color_ok = match arr[2] {
        @jsonlib.Json::String(s) => s.has_prefix("#") || s.has_prefix("rgb")
        _ => false
      }
      type_ok || color_ok
    }
    _ => false
  }
}

///|
pub impl @adapter_api.DanmakuAdapter for FiveDmJsonAdapter with fn info(
  self,
) -> @adapter_api.AdapterInfo {
  ignore(self)
  {
    id: FIVEDM_JSON_ID,
    version: FIVEDM_ADAPTER_VERSION,
    platform: FIVEDM_PLATFORM,
    carrier: "json",
    format_version: None,
    source: None,
  }
}

///|
pub impl @adapter_api.DanmakuAdapter for FiveDmJsonAdapter with fn detect(
  self,
  bytes : Bytes,
) -> Bool {
  ignore(self)
  let root = match @jsonutil.parse_json_opt(bytes) {
    Some(j) => j
    None => return false
  }
  let root_map = match root {
    @jsonlib.Json::Object(m) => m
    _ => return false
  }
  if root_map.get("comments") is Some(_) {
    return false
  }
  if !code_is_zero(root_map.get("code")) {
    return false
  }
  if root_map.get("records") is Some(@jsonlib.Json::Array(_)) {
    return true
  }
  match root_map.get("data") {
    Some(@jsonlib.Json::Array(arr)) =>
      if arr.is_empty() {
        false
      } else {
        arr
          .iter()
          .any(item =>
            object_item_looks_5dm(item) || array_item_looks_5dm(item)
          )
      }
    _ => false
  }
}

///|
priv struct FiveDmParsedItem {
  shape : String
  time : @jsonlib.Json?
  time_path : String
  type_ : @jsonlib.Json?
  type_path : String
  color : @jsonlib.Json?
  user : String
  text : String?
  text_path : String
  id : String
  dan_any : String?
}

///|
fn parse_five_dm_item(
  item : @jsonlib.Json,
  tag : String,
) -> FiveDmParsedItem? raise {
  match item {
    @jsonlib.Json::Array(arr) => {
      if arr.length() < 5 {
        return None
      }
      let dan_any = if arr.length() > 5 {
        match arr[5] {
          @jsonlib.Json::String(s) => Some(s)
          @jsonlib.Json::Null => None
          _ =>
            raise @adapter_api.AdapterError::MalformedInput(
              "5dm \{tag} 内嵌载体非字符串（dan_any 载体已损坏）",
            )
        }
      } else {
        None
      }
      let text = match arr[4] {
        @jsonlib.Json::String(s) => Some(s)
        _ => None
      }
      Some({
        shape: "array",
        time: Some(arr[0]),
        time_path: "\{tag}[0]",
        type_: Some(arr[1]),
        type_path: "\{tag}[1]",
        color: Some(arr[2]),
        user: json_text_opt(Some(arr[3])).unwrap_or(""),
        text,
        text_path: "\{tag}[4]",
        id: "",
        dan_any,
      })
    }
    @jsonlib.Json::Object(m) => {
      let (time, time_path) = match m.get("time") {
        Some(v) => (Some(v), "\{tag}.time")
        None =>
          match m.get("progress") {
            Some(v) => (Some(v), "\{tag}.progress")
            None => (None, "\{tag}.time")
          }
      }
      let (type_, type_path) = match m.get("type") {
        Some(v) => (Some(v), "\{tag}.type")
        None =>
          match m.get("position") {
            Some(v) => (Some(v), "\{tag}.position")
            None => (None, "\{tag}.type")
          }
      }
      let color = match m.get("color") {
        Some(v) => Some(v)
        None => m.get("bcolor")
      }
      let (text, text_path) = match m.get("text") {
        Some(@jsonlib.Json::String(s)) => (Some(s), "\{tag}.text")
        Some(_) => (None, "\{tag}.text")
        None =>
          match m.get("content") {
            Some(@jsonlib.Json::String(s)) => (Some(s), "\{tag}.content")
            _ => (None, "\{tag}.content")
          }
      }
      let user = match m.get("user") {
        Some(v) => json_text_opt(Some(v)).unwrap_or("")
        None =>
          match m.get("author") {
            Some(v) => json_text_opt(Some(v)).unwrap_or("")
            None => ""
          }
      }
      let id_main = json_id_text(m.get("id"))
      let id = if id_main != "" { id_main } else { json_id_text(m.get("cid")) }
      let dan_any = match m.get("dan_any") {
        Some(@jsonlib.Json::String(s)) => Some(s)
        Some(@jsonlib.Json::Null) => None
        Some(_) =>
          raise @adapter_api.AdapterError::MalformedInput(
            "5dm \{tag} dan_any 字段非字符串（内嵌载体已损坏）",
          )
        None => None
      }
      Some({
        shape: "object",
        time,
        time_path,
        type_,
        type_path,
        color,
        user,
        text,
        text_path,
        id,
        dan_any,
      })
    }
    _ => None
  }
}

///|
fn parse_hex_uint(s : String, digits : Int) -> UInt32? {
  if s.length() != digits {
    return None
  }
  let mut v : UInt32 = 0U
  for i in 0..<digits {
    let c = match s.get_char(i) {
      Some(c) => c
      None => return None
    }
    let d : UInt32 = if c >= '0' && c <= '9' {
      (c.to_int() - 48).reinterpret_as_uint()
    } else if c >= 'a' && c <= 'f' {
      (c.to_int() - 87).reinterpret_as_uint()
    } else if c >= 'A' && c <= 'F' {
      (c.to_int() - 55).reinterpret_as_uint()
    } else {
      return None
    }
    v = v * 16U + d
  }
  Some(v)
}

///|
fn parse_rgb_component(s : String) -> UInt32? {
  let t = s.trim().to_owned()
  if t == "" {
    return None
  }
  match @json_ext.parse_int64_str(t) {
    Some(v) if v >= 0L && v <= 255L => Some(v.to_uint())
    _ => None
  }
}

///|
fn parse_rgb_function(t : String) -> UInt32? {
  let is_rgba = t.has_prefix("rgba(")
  let inner = if is_rgba {
    if !t.has_prefix("rgba(") || !t.has_suffix(")") {
      return None
    }
    t[5:t.length() - 1].to_owned()
  } else if t.has_prefix("rgb(") && t.has_suffix(")") {
    t[4:t.length() - 1].to_owned()
  } else {
    return None
  }
  let parts : Array[StringView] = inner.split(",").collect()
  if is_rgba {
    if parts.length() != 4 || parts[3].to_owned().trim().to_owned() == "" {
      return None
    }
  } else if parts.length() != 3 {
    return None
  }
  let r = parse_rgb_component(parts[0].to_owned())
  let g = parse_rgb_component(parts[1].to_owned())
  let b = parse_rgb_component(parts[2].to_owned())
  match (r, g, b) {
    (Some(rv), Some(gv), Some(bv)) =>
      Some(0xFF000000U | (rv << 16) | (gv << 8) | bv)
    _ => None
  }
}

///|
fn parse_five_dm_color_opt(jv : @jsonlib.Json?) -> (UInt32, UInt?)? {
  let j = match jv {
    Some(v) => v
    None => return None
  }
  match j {
    @jsonlib.Json::Number(n, repr~) => {
      let text = match repr {
        Some(r) => r.to_string()
        None => n.to_string()
      }
      match @json_ext.parse_int64_str(text) {
        Some(v) if v >= 0L && v <= 16777215L =>
          Some((@color.rgb_value_to_argb(v), None))
        _ => None
      }
    }
    @jsonlib.Json::String(s) => {
      let t = s.trim().to_owned()
      if t.length() == 7 && t.has_prefix("#") {
        match parse_hex_uint(t[1:].to_owned(), 6) {
          Some(rgb) => Some((0xFF000000U | rgb, None))
          None => None
        }
      } else if t.length() == 9 && t.has_prefix("#") {
        match parse_hex_uint(t[1:].to_owned(), 8) {
          Some(argb) => {
            let alpha : UInt32 = argb >> 24
            let opacity : UInt? = if alpha < 255U {
              Some((alpha * 100U + 127U) / 255U)
            } else {
              None
            }
            Some((argb, opacity))
          }
          None => None
        }
      } else if t.has_prefix("rgb") {
        match parse_rgb_function(t) {
          Some(argb) => Some((argb, None))
          None => None
        }
      } else {
        None
      }
    }
    _ => None
  }
}

///|
fn parse_five_dm_color(jv : @jsonlib.Json?) -> (UInt32, UInt?) {
  match parse_five_dm_color_opt(jv) {
    Some(v) => v
    None => (0xFFFFFFFFU, None)
  }
}

///|
fn parse_type_value(jv : @jsonlib.Json?) -> @v3.Placement? {
  match jv {
    Some(@jsonlib.Json::Number(n, ..)) =>
      if n == 0.0 {
        Some(@v3.PLACEMENT_SCROLL_RTL)
      } else if n == 1.0 {
        Some(@v3.PLACEMENT_TOP)
      } else if n == 2.0 {
        Some(@v3.PLACEMENT_BOTTOM)
      } else {
        None
      }
    Some(@jsonlib.Json::String(s)) =>
      match s {
        "0" | "right" | "scroll" => Some(@v3.PLACEMENT_SCROLL_RTL)
        "1" | "top" => Some(@v3.PLACEMENT_TOP)
        "2" | "bottom" => Some(@v3.PLACEMENT_BOTTOM)
        _ => None
      }
    _ => None
  }
}

///|
fn canonical_decimal_text(s : String) -> String? {
  let n = s.length()
  if n == 0 {
    return None
  }
  let mut i = 0
  let mut int_digits = 0
  let mut frac_digits = 0
  let mut seen_dot = false
  let digits = StringBuilder()
  while i < n {
    let c = match s.get_char(i) {
      Some(c) => c
      None => return None
    }
    if c >= '0' && c <= '9' {
      digits.write_char(c)
      if seen_dot {
        frac_digits += 1
      } else {
        int_digits += 1
      }
    } else if c == '.' && !seen_dot && int_digits > 0 {
      seen_dot = true
    } else {
      return None
    }
    i += 1
  }
  if int_digits == 0 || (seen_dot && frac_digits == 0) {
    return None
  }
  let all = digits.to_string()
  let mut start_idx = 0
  while start_idx < all.length() - 1 && all.get_char(start_idx) == Some('0') {
    start_idx += 1
  }
  let mut end_idx = all.length()
  while end_idx > start_idx + 1 && all.get_char(end_idx - 1) == Some('0') {
    end_idx -= 1
  }
  if end_idx == start_idx + 1 && all.get_char(start_idx) == Some('0') {
    return Some("0")
  }
  let exp = (all.length() - end_idx - frac_digits).to_int64()
  Some("\{all[start_idx:end_idx]}e\{exp.to_string()}")
}
///|
fn parse_meta_record_id(
  mm : Map[String, @jsonlib.Json],
  tag : String,
) -> String? raise {
  match mm.get("id") {
    Some(@jsonlib.Json::Null) => None
    Some(@jsonlib.Json::String(s)) => if s == "" { None } else { Some(s) }
    Some(@jsonlib.Json::Number(n, repr~)) =>
      match repr {
        Some(r) => if r == "" { None } else { Some(r.to_string()) }
        None => Some(n.to_string())
      }
    Some(_) =>
      raise @adapter_api.AdapterError::MalformedInput(
        "\{tag}.id 类型非法",
      )
    None =>
      raise @adapter_api.AdapterError::MalformedInput(
        "\{tag} 缺少官方 id",
      )
  }
}

///|
fn build_extra_payload(parsed : FiveDmParsedItem) -> @v3.ExtensionPayload {
  let type_json = match parsed.type_ {
    Some(v) => v
    None => @jsonlib.Json::null()
  }
  let color_json = match parsed.color {
    Some(v) => v
    None => @jsonlib.Json::null()
  }
  let fields : Array[(String, @jsonlib.Json)] = [
    ("shape", @jsonlib.Json::string(parsed.shape)),
    ("type", type_json),
    ("color", color_json),
    ("user", @jsonlib.Json::string(parsed.user)),
  ]
  @jsonutil.ext_payload(
    FIVEDM_PLATFORM,
    FIVEDM_EXT_EXTRA,
    @json_ext.jobj(fields).stringify(),
  )
}

///|
fn source_media_of(media_id : String) -> @v3.MediaIdentifier? {
  if media_id == "" {
    None
  } else {
    Some({ platform: FIVEDM_PLATFORM, media_id })
  }
}

///|
fn five_dm_origin_id(
  media_id : String,
  source_id : String,
  user : String,
  index : Int,
) -> String {
  let danmaku_id = if source_id != "" { source_id } else { index.to_string() }
  let author_id = if valid_user_text(user) { user } else { "anonymous" }
  @identity.origin_id_v1(
    FIVEDM_PLATFORM,
    media_id~,
    danmaku_id~,
    author_id~,
  )
}

///|
fn build_item_extensions(
  parsed : FiveDmParsedItem,
) -> Array[@v3.ExtensionPayload] {
  let exts : Array[@v3.ExtensionPayload] = [build_extra_payload(parsed)]
  if parsed.id != "" {
    exts.push(@json_ext.make_platform_id_ext(FIVEDM_PLATFORM, parsed.id))
  }
  exts
}

///|
pub impl @adapter_api.DanmakuAdapter for FiveDmJsonAdapter with fn import_bytes(
  self,
  bytes : Bytes,
  idp : &@identity.RecordIdProvider,
) -> @v3.DanmakuBundle raise {
  let text = bytes_to_string(bytes)
  let root = try @jsonlib.parse(text, preserve_number_repr=true) catch {
    e =>
      raise @adapter_api.AdapterError::MalformedInput(
        "5dm JSON 解析失败: \{e}",
      )
  }
  let root_map = match root {
    @jsonlib.Json::Object(m) => m
    _ => raise @adapter_api.AdapterError::UnsupportedFormat
  }
  if !code_is_zero(root_map.get("code")) {
    raise @adapter_api.AdapterError::MalformedInput(
      "5dm 响应 code 非 0（要求 code=0 / \"0\"）",
    )
  }
  let records_arr : Array[@jsonlib.Json]? = match root_map.get("records") {
    Some(@jsonlib.Json::Array(arr)) => Some(arr)
    Some(@jsonlib.Json::Null) | None => None
    Some(_) =>
      raise @adapter_api.AdapterError::MalformedInput(
        "5dm records 非数组",
      )
  }
  let (items, meta_records) = match root_map.get("data") {
    Some(@jsonlib.Json::Array(arr)) => (arr, records_arr)
    Some(@jsonlib.Json::Null) | None =>
      match records_arr {
        Some(arr) => (arr, None)
        None =>
          raise @adapter_api.AdapterError::MalformedInput(
            "5dm JSON 缺少 data/records 数组",
          )
      }
    Some(_) =>
      raise @adapter_api.AdapterError::MalformedInput(
        "5dm data 非数组",
      )
  }
  match meta_records {
    Some(meta) =>
      if meta.length() != items.length() {
        raise @adapter_api.AdapterError::MalformedInput(
          "5dm records 与 data 长度不一致（\{meta.length()} vs \{items.length()}）",
        )
      }
    None => ()
  }
  let records : Array[@v3.DanmakuRecord] = []
  let origins : Array[@v3.OriginRecord] = []
  let links : Array[@v3.OriginLink] = []
  let losses : Array[@v3.FieldLoss] = []
  let notes : Array[String] = []
  notes.push(
    "5dm 弹幕 JSON：官方 data 五元组与 records 元数据按序号配对（records 提供官方 id），同时兼容 data-only/records-only 与对象条目",
  )
  notes.push(
    "格式无发送时间/字号/weight 字段：不伪造 send_time/size_px/weight_signals",
  )
  if root_map.get(@dan_any.DAN_ANY_KEY) is Some(_) {
    notes.push("检测到 dan_any 产物标记（根级 dan_any 键）：不改变导入行为")
  }
  let source_media = source_media_of(self.media_id)
  let emitted_ids : Map[String, Bool] = Map([])
  let mut index = 0
  @progress.begin_import_batch(items.length())
  for item in items {
    @progress.report_advance()
    let tag = "[\{index}]"
    let loss_before = losses.length()
    // 先校验 records[i] 的对象形态与 ID 字段，再解析 data[i]（避免坏 data 跳过后漏检 records）
    let meta_entry : (String?, Map[String, @jsonlib.Json])? = match meta_records {
      Some(arr) =>
        match arr[index] {
          @jsonlib.Json::Object(mm) =>
            Some((parse_meta_record_id(mm, "5dm records[\{index}]"), mm))
          _ =>
            raise @adapter_api.AdapterError::MalformedInput(
              "5dm records[\{index}] 非对象",
            )
        }
      None => None
    }
    let parsed = match parse_five_dm_item(item, tag) {
      Some(p) => p
      None => {
        losses.push({
          field_path: tag,
          reason: "条目形态非法（需 5 段数组或对象），已跳过",
        })
        index += 1
        continue
      }
    }
    // 官方响应：data[i] 与 records[i] 同序对应，records[i].id 是该条官方弹幕 ID
    let parsed = match meta_entry {
      Some((meta_id, mm)) => {
        // data 字段本身非法时交给后续条级 FieldLoss 跳过；仅对双方均可解析的值比较对齐
        let data_time_ok = match json_text_opt(parsed.time) {
          Some(a) =>
            match @time.decimal_seconds_to_ms(a) {
              None => true
              Some(_) =>
                match json_text_opt(mm.get("time")) {
                  Some(b) =>
                    match @time.decimal_seconds_to_ms(b) {
                      None => false
                      Some(_) =>
                        match (canonical_decimal_text(a), canonical_decimal_text(b)) {
                          (Some(ca), Some(cb)) => ca == cb
                          _ => false
                        }
                    }
                  None => false
                }
            }
          None => true
        }
        let data_text_ok = match parsed.text {
          Some(a) =>
            match mm.get("text") {
              Some(@jsonlib.Json::String(b)) => a == b
              _ => false
            }
          None => true
        }
        if !data_time_ok || !data_text_ok {
          raise @adapter_api.AdapterError::MalformedInput(
            "5dm records[\{index}] 与 data[\{index}] 的 time/text 不一致",
          )
        }
        match meta_id {
          Some(id) => {
            if parsed.id != "" && parsed.id != id {
              raise @adapter_api.AdapterError::MalformedInput(
                "5dm records[\{index}].id 与 data[\{index}].id 冲突",
              )
            }
            if parsed.id == "" {
              { ..parsed, id }
            } else {
              parsed
            }
          }
          None =>
            if parsed.id != "" {
              raise @adapter_api.AdapterError::MalformedInput(
                "5dm records[\{index}].id 为空但 data[\{index}] 自带 id",
              )
            } else {
              parsed
            }
        }
      }
      None => parsed
    }
    // ---- 反向转换器：内嵌载体 ----
    let dan_any_str = match parsed.dan_any {
      Some(s) => s
      None => ""
    }
    match @dan_any.decode_embedded(dan_any_str) {
      @dan_any.DanAnyDecodeResult::Lossy =>
        raise @adapter_api.AdapterError::LossyReimportRejected(
          "5dm \{tag} 有损转换产物不允许反向还原",
        )
      @dan_any.DanAnyDecodeResult::Invalid(reason) =>
        raise @adapter_api.AdapterError::MalformedInput("5dm \{tag} \{reason}")
      @dan_any.DanAnyDecodeResult::Restored(restored) => {
        if emitted_ids.contains(restored.id) {
          losses.push({
            field_path: "\{tag}.dan_any",
            reason: "内嵌恢复记录 id 与已导入记录重复（\{restored.id}），已跳过该条",
          })
          index += 1
          continue
        }
        emitted_ids[restored.id] = true
        records.push(restored)
        let origin_id = @identity.origin_id_v1(
          FIVEDM_PLATFORM,
          media_id=self.media_id,
          danmaku_id="restored:\{restored.id}",
          author_id="anonymous",
        )
        let restored_exts = [build_extra_payload(parsed)]
        restored_exts.push({
          platform: FIVEDM_PLATFORM,
          payload_type: FIVEDM_EXT_RESTORED,
          version: 1U,
          data: @utf8.encode("{\"carrier\":\"dan_any\"}"),
        })
        origins.push({
          id: origin_id,
          platform: FIVEDM_PLATFORM,
          format: "5dm.json",
          source_media,
          source_danmaku: None,
          source_author: None,
          adapter_id: FIVEDM_JSON_ID,
          adapter_version: FIVEDM_ADAPTER_VERSION,
          fidelity: Some({
            byte_fidelity: @v3.FIDELITY_EXACT_BYTE,
            semantic_fidelity: @v3.FIDELITY_EXACT_SEMANTIC,
            note: Some("标准语义由 dan-any 内嵌无损还原（content_digest 复核通过）"),
          }),
          imported_at_ms: None,
          extensions: restored_exts,
        })
        links.push({
          record_id: restored.id,
          origins: [
            {
              origin_id,
              locator: Some({
                locator: @v3.RecordLocator_Locator::Ordinal(
                  index.reinterpret_as_uint(),
                ),
              }),
              raw: None,
            },
          ],
        })
        index += 1
        continue
      }
      @dan_any.DanAnyDecodeResult::Empty => ()
    }
    // ---- 时间 ----
    let position_ms : UInt? = match json_text_opt(parsed.time) {
      Some(t) =>
        match @time.decimal_seconds_to_ms(t) {
          Some(ms) =>
            if @time.fits_position_ms(ms) {
              Some(ms.to_uint())
            } else {
              losses.push({
                field_path: parsed.time_path,
                reason: "时间超出 uint32 毫秒范围，已跳过该条",
              })
              None
            }
          None => {
            losses.push({
              field_path: parsed.time_path,
              reason: "时间缺失或非法（\{t}），已跳过该条",
            })
            None
          }
        }
      None => {
        losses.push({
          field_path: parsed.time_path,
          reason: "时间缺失或非数值，已跳过该条",
        })
        None
      }
    }
    let position_ms = match position_ms {
      Some(ms) => ms
      None => {
        index += 1
        continue
      }
    }
    // ---- 内容 ----
    let content = match parsed.text {
      Some(s) =>
        if s.trim().to_owned() == "" {
          losses.push({
            field_path: parsed.text_path,
            reason: "空文本弹幕已跳过（标准模型拒绝空内容），原始字节保留",
          })
          index += 1
          continue
        } else {
          s
        }
      None => {
        losses.push({
          field_path: parsed.text_path,
          reason: "文本缺失或非字符串，已跳过该条",
        })
        index += 1
        continue
      }
    }
    // ---- 类型 ----
    let placement = match parse_type_value(parsed.type_) {
      Some(p) => p
      None => {
        losses.push({
          field_path: parsed.type_path,
          reason: "非常规 type 值，按滚动处理，原始值保留于 5dm.extra",
        })
        @v3.PLACEMENT_SCROLL_RTL
      }
    }
    // ---- 颜色 ----
    let (color, opacity) = parse_five_dm_color(parsed.color)
    // ---- 作者 ----
    let has_user = valid_user_text(parsed.user)
    let author : @v3.Author? = if has_user {
      Some({ id: Some({ domain: FIVEDM_PLATFORM, id: parsed.user }) })
    } else {
      None
    }
    let record_id = if parsed.id != "" {
      parsed.id
    } else {
      idp.new_record_id()
    }
    let data_sem : @v3.Danmaku = {
      time: Some({ position_ms, duration_ms: None }),
      author,
      classification: Some({ tags: [] }),
      appearance: Some({
        placement,
        font: Some({
          size_px: None,
          color_argb: Some(color),
          opacity,
          gradient: None,
          bold: None,
        }),
      }),
      content: Some({ body: @v3.DanmakuContent_Body::Text(content) }),
      send_time: None,
    }
    if emitted_ids.contains(record_id) {
      losses.push({
        field_path: "\{tag}.id",
        reason: "记录 id 与已导入记录重复（\{record_id}），已跳过该条",
      })
      index += 1
      continue
    }
    emitted_ids[record_id] = true
    let emitted_index = records.length()
    records.push({
      id: record_id,
      data: Some(data_sem),
      content_digest: Some(@digest.semantic_digest(data_sem)),
    })
    let origin_id = five_dm_origin_id(
      self.media_id,
      parsed.id,
      parsed.user,
      emitted_index,
    )
    let source_danmaku : @v3.Identifier? = if parsed.id != "" {
      Some({ domain: FIVEDM_PLATFORM, id: parsed.id })
    } else {
      None
    }
    let source_author : @v3.Identifier? = if has_user {
      Some({ domain: FIVEDM_PLATFORM, id: parsed.user })
    } else {
      None
    }
    let semantic_fidelity = if losses.length() > loss_before {
      @v3.FIDELITY_PARTIAL
    } else {
      @v3.FIDELITY_EXACT_SEMANTIC
    }
    origins.push({
      id: origin_id,
      platform: FIVEDM_PLATFORM,
      format: "5dm.json",
      source_media,
      source_danmaku,
      source_author,
      adapter_id: FIVEDM_JSON_ID,
      adapter_version: FIVEDM_ADAPTER_VERSION,
      fidelity: Some({
        byte_fidelity: @v3.FIDELITY_EXACT_BYTE,
        semantic_fidelity,
        note: None,
      }),
      imported_at_ms: None,
      extensions: build_item_extensions(parsed),
    })
    links.push({
      record_id,
      origins: [
        {
          origin_id,
          locator: Some({
            locator: @v3.RecordLocator_Locator::Ordinal(
              index.reinterpret_as_uint(),
            ),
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
      { sha256: Bytes::from_array(@crypto.sha256(bytes)), data: bytes },
    ],
    preservation: Some({
      field_losses: losses,
      note: Some(notes.join("\n")),
    }),
    weight_signals: [],
    relations: [],
    merge_groups: [],
    header: None,
    dedupe_report: None,
  }
}

///|
pub impl @adapter_api.StreamParsable for FiveDmJsonAdapter with fn new_stream(
  self,
) -> @adapter_api.ChunkAccumulatingStream {
  @adapter_api.ChunkAccumulatingStream::new(self)
}

///|
pub impl @adapter_api.DanmakuAdapter for FiveDmJsonAdapter with fn import_bytes_with_config(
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
    Some(id) => FiveDmJsonAdapter::with_media_id(id)
    None => self
  }
  @adapter_api.DanmakuAdapter::import_bytes(target, bytes, idp)
}
