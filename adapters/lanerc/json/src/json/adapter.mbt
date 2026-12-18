// Lanerc 弹幕 JSON 适配器。
//
// 输入：
//   {"old_barrages":[{"id":..,"second":秒,"content":"..","position":0|1|2,"bcolor":".."}],
//    "new_barrages":[...]}
// 也接受经 `.data` 多层包裹的响应；根级数字 code >= 400 视为失败。
// old_barrages/new_barrages 是两套独立 ID 空间：跨桶同 id 可能是不同弹幕，身份取 <bucket>:<id>。

///|
pub const LANERC_JSON_ID : String = "dan_any.adapter.lanerc-json"

///|
pub const LANERC_PLATFORM : String = "lanerc"

///|
const LANERC_ADAPTER_VERSION : String = "0.1.0"

///|
const LANERC_EXT_EXTRA : String = "lanerc.extra"

///|
const LANERC_EXT_RESTORED : String = "lanerc.restored_carrier"

///|
const LANERC_FORMAT : String = "lanerc.json"

///|
const LANERC_DEF_COLOR : UInt32 = 0xFFFFFFFFU

///|
/// Lanerc 弹幕 JSON 适配器
#derive(Eq)
pub struct LanercJsonAdapter {
  /// 媒体标识（文件不携带，来自适配器配置；
  /// 参与 source_media 与 origin_id_v1 的媒体身份材料）
  media_id : String
}

///|
pub fn LanercJsonAdapter::new() -> Self {
  { media_id: "", }
}

///|
/// 指定媒体编号（参与 origin_id_v1 的 media_id）
pub fn LanercJsonAdapter::with_media_id(media_id : String) -> Self {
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
/// 扩展载荷构建
fn ext(platform : String, payload_type : String, data : String) -> @v3.ExtensionPayload {
  { platform, payload_type, version: 1U, data: utf8(data), }
}

///|
/// 当前对象是否含 old_barrages / new_barrages 数组
fn has_barrage_array(map : Map[String, @jsonlib.Json]) -> Bool {
  match map.get("old_barrages") {
    Some(@jsonlib.Json::Array(_)) => true
    _ =>
      match map.get("new_barrages") {
        Some(@jsonlib.Json::Array(_)) => true
        _ => false
      }
  }
}

///|
/// 向上最多展开 4 层 `.data` 对象，找到含弹幕数组的对象
fn unwrap_lanerc(root : Map[String, @jsonlib.Json]) -> Map[String, @jsonlib.Json]? {
  let mut cur = root
  let mut depth = 0
  while depth <= 4 {
    if has_barrage_array(cur) {
      return Some(cur)
    }
    match cur.get("data") {
      Some(@jsonlib.Json::Object(next)) => {
        cur = next
        depth += 1
      }
      _ => return None
    }
  }
  None
}

///|
/// 元信息
pub impl @adapter_api.DanmakuAdapter for LanercJsonAdapter with fn info(
  self,
) -> @adapter_api.AdapterInfo {
  ignore(self)
  {
    id: LANERC_JSON_ID,
    version: LANERC_ADAPTER_VERSION,
    platform: LANERC_PLATFORM,
    carrier: "json",
    format_version: None,
    source: None,
  }
}

///|
/// 检测：JSON 对象（或最多 4 层 `.data` 解包后的对象）含 old_barrages/new_barrages 数组
pub impl @adapter_api.DanmakuAdapter for LanercJsonAdapter with fn detect(
  self,
  bytes : Bytes,
) -> Bool {
  ignore(self)
  if !@json_ext.bytes_contains(bytes, "\"old_barrages\"") &&
    !@json_ext.bytes_contains(bytes, "\"new_barrages\"") {
    return false
  }
  let result : Result[Bool, Error] = Ok(
    match @jsonlib.parse(bytes_to_string(bytes)) {
      @jsonlib.Json::Object(root) =>
        match unwrap_lanerc(root) {
          Some(_) => true
          None => false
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
fn raw_json_or_null(
  map : Map[String, @jsonlib.Json],
  key : String,
) -> @jsonlib.Json {
  match map.get(key) {
    Some(v) => v
    None => @jsonlib.Json::null()
  }
}

///|
fn bucket_scoped_id(bucket : String, id_str : String) -> String {
  if id_str == "" {
    ""
  } else {
    "\{bucket}:\{id_str}"
  }
}

///|
fn json_id_text(jv : @jsonlib.Json?) -> String {
  match jv {
    Some(@jsonlib.Json::Number(n, repr~)) =>
      match repr {
        Some(r) => r.to_string()
        None => n.to_string()
      }
    Some(@jsonlib.Json::String(s)) => s
    _ => ""
  }
}

///|
fn parse_hex_digits(body : String) -> UInt32? {
  if body.is_empty() {
    return None
  }
  let mut v : UInt32 = 0U
  for ch in body {
    let code = ch.to_int()
    let d : UInt32 = if code >= 0x30 && code <= 0x39 {
      (code - 0x30).reinterpret_as_uint()
    } else if code >= 0x61 && code <= 0x66 {
      (code - 0x57).reinterpret_as_uint()
    } else if code >= 0x41 && code <= 0x46 {
      (code - 0x37).reinterpret_as_uint()
    } else {
      return None
    }
    v = v * 16U + d
  }
  Some(v)
}

///|
fn bcolor_from_argb(argb : UInt32) -> (UInt32, UInt?) {
  let alpha : UInt32 = (argb >> 24) & 0xFFU
  let opacity : UInt? = if alpha < 0xFFU {
    Some((alpha * 100U + 127U) / 255U)
  } else {
    None
  }
  (argb, opacity)
}

///|
/// bcolor 解析：`#AARRGGBB`/8-hex、`#RRGGBB`/6-hex、0..0xFFFFFF 数字
fn parse_bcolor(jv : @jsonlib.Json?) -> (UInt32, UInt?)? {
  match jv {
    Some(@jsonlib.Json::String(s)) => {
      let t = s.trim().to_owned()
      if t == "" {
        return None
      }
      let body = if t.has_prefix("#") {
        t[1:].to_owned()
      } else {
        t
      }
      if body.length() == 8 {
        match parse_hex_digits(body) {
          Some(argb) => Some(bcolor_from_argb(argb))
          None => None
        }
      } else if body.length() == 6 {
        match parse_hex_digits(body) {
          Some(rgb) => Some((0xFF000000U | rgb, None))
          None => None
        }
      } else {
        None
      }
    }
    Some(@jsonlib.Json::Number(n, ..)) =>
      if n >= 0.0 &&
        n <= 16777215.0 &&
        n == n.to_int().to_double() {
        let rgb : UInt32 = n.to_int().reinterpret_as_uint()
        Some((0xFF000000U | rgb, None))
      } else {
        None
      }
    _ => None
  }
}

///|
/// second 十进制秒 → position_ms（数字持 repr，或字符串；非法/越界 → None）
fn parse_second_ms(jv : @jsonlib.Json?) -> UInt32? {
  let text : String? = match jv {
    Some(@jsonlib.Json::Number(n, repr~)) =>
      match repr {
        Some(r) => Some(r.to_string())
        None => Some(n.to_string())
      }
    Some(@jsonlib.Json::String(s)) => Some(s)
    _ => None
  }
  match text {
    Some(s) =>
      match @time.decimal_seconds_to_ms(s) {
        Some(ms) =>
          if @time.fits_position_ms(ms) {
            Some(ms.to_uint())
          } else {
            None
          }
        None => None
      }
    None => None
  }
}

///|
fn placement_of_position(
  map : Map[String, @jsonlib.Json],
  tag : String,
  losses : Array[@v3.FieldLoss],
) -> @v3.Placement {
  match map.get("position") {
    Some(@jsonlib.Json::Number(n, ..)) =>
      if n == 0.0 {
        @v3.PLACEMENT_SCROLL_RTL
      } else if n == 1.0 {
        @v3.PLACEMENT_TOP
      } else if n == 2.0 {
        @v3.PLACEMENT_BOTTOM
      } else {
        losses.push({
          field_path: "\{tag}.position",
          reason: "position=\{n} 不在 0/1/2 内，按滚动处理",
        })
        @v3.PLACEMENT_SCROLL_RTL
      }
    Some(@jsonlib.Json::String(s)) =>
      match @json_ext.parse_int64_str(s) {
        Some(v) =>
          if v == 0L {
            @v3.PLACEMENT_SCROLL_RTL
          } else if v == 1L {
            @v3.PLACEMENT_TOP
          } else if v == 2L {
            @v3.PLACEMENT_BOTTOM
          } else {
            losses.push({
              field_path: "\{tag}.position",
              reason: "position=\{s} 不在 0/1/2 内，按滚动处理",
            })
            @v3.PLACEMENT_SCROLL_RTL
          }
        None => {
          losses.push({
            field_path: "\{tag}.position",
            reason: "position=\"\{s}\" 非法，按滚动处理",
          })
          @v3.PLACEMENT_SCROLL_RTL
        }
      }
    Some(@jsonlib.Json::Null) | None => @v3.PLACEMENT_SCROLL_RTL
    Some(_) => {
      losses.push({
        field_path: "\{tag}.position",
        reason: "position 类型非法，按滚动处理",
      })
      @v3.PLACEMENT_SCROLL_RTL
    }
  }
}

///|
pub impl @adapter_api.DanmakuAdapter for LanercJsonAdapter with fn import_bytes(
  self,
  bytes : Bytes,
  idp : &@identity.RecordIdProvider,
) -> @v3.DanmakuBundle raise {
  let root = try @jsonlib.parse(
    bytes_to_string(bytes),
    preserve_number_repr=true,
  ) catch {
    _ => raise @adapter_api.AdapterError::MalformedInput("lanerc JSON 解析失败")
  }
  let root_map = match root {
    @jsonlib.Json::Object(m) => m
    _ => raise @adapter_api.AdapterError::UnsupportedFormat
  }
  match root_map.get("code") {
    Some(@jsonlib.Json::Number(n, ..)) =>
      if n >= 400.0 {
        raise @adapter_api.AdapterError::MalformedInput(
          "lanerc 响应 code=\{n.to_int()}（>=400）",
        )
      }
    _ => ()
  }
  let target = match unwrap_lanerc(root_map) {
    Some(m) => m
    None =>
      raise @adapter_api.AdapterError::MalformedInput(
        "缺少 old_barrages/new_barrages 数组（非 Lanerc 弹幕 JSON）",
      )
  }
  let old_items : Array[@jsonlib.Json] = match target.get("old_barrages") {
    Some(@jsonlib.Json::Array(arr)) => arr
    _ => []
  }
  let new_items : Array[@jsonlib.Json] = match target.get("new_barrages") {
    Some(@jsonlib.Json::Array(arr)) => arr
    _ => []
  }
  let records : Array[@v3.DanmakuRecord] = []
  let origins : Array[@v3.OriginRecord] = []
  let links : Array[@v3.OriginLink] = []
  let losses : Array[@v3.FieldLoss] = []
  let notes : Array[String] = []
  notes.push(
    "second 为秒（十进制精确解析、最近毫秒半值远离零）",
  )
  notes.push("格式无发送时间字段：v3 不伪造 send_time")
  notes.push("格式无 weight 字段：不发 WeightSignal")
  notes.push("格式无字号字段：不发 size_px")
  notes.push("bcolor 官方为 #AARRGGBB（实测 alpha 恒 ff）；另容忍 #RRGGBB/8-hex/6-hex 与 0..0xFFFFFF 数字，alpha<255 映射为 opacity")
  notes.push("old_barrages/new_barrages 为独立 ID 空间，身份采用 <bucket>:<id>，跨桶同 id 不去重")
  if target.get("dan_any") is Some(_) {
    notes.push("检测到 dan_any 产物标记（根级 dan_any 键）：不改变导入行为")
  }
  let source_media : @v3.MediaIdentifier? = if self.media_id != "" {
    Some({ platform: LANERC_PLATFORM, media_id: self.media_id })
  } else {
    None
  }
  let seen_ids : Map[String, Bool] = Map([])
  let emitted_ids : Map[String, Bool] = Map([])
  let buckets : Array[(String, String, Array[@jsonlib.Json])] = [
    ("old", "old_barrages", old_items),
    ("new", "new_barrages", new_items),
  ]
  let mut ordinal = 0
  @progress.begin_import_batch(old_items.length() + new_items.length())
  for spec in buckets {
    let bucket = spec.0
    let field_name = spec.1
    let items = spec.2
    let mut local_index = 0
    for item in items {
      @progress.report_advance()
      let tag = "\{field_name}[\{local_index}]"
      let current_ordinal = ordinal
      ordinal += 1
      local_index += 1
      let map = match item {
        @jsonlib.Json::Object(m) => m
        _ => {
          losses.push({
            field_path: "\{tag}",
            reason: "非对象元素，已跳过",
          })
          continue
        }
      }
      let id_str = json_id_text(map.get("id"))
      let identity = bucket_scoped_id(bucket, id_str)
      let extra_json = @json_ext.jobj([
        ("bucket", @jsonlib.Json::string(bucket)),
        ("position", raw_json_or_null(map, "position")),
        ("bcolor", raw_json_or_null(map, "bcolor")),
        ("id", raw_json_or_null(map, "id")),
      ])
      .stringify()
      let origin_id = @identity.origin_id_v1(
        LANERC_PLATFORM,
        media_id=self.media_id,
        danmaku_id=if identity != "" { identity } else { records.length().to_string() },
        author_id="anonymous",
      )
      // ---- 反向转换器：dan_any 内嵌字段（内嵌记录为权威）----
      let dan_any_str = match map.get("dan_any") {
        Some(@jsonlib.Json::String(s)) => s
        Some(@jsonlib.Json::Null) | None => ""
        Some(_) =>
          raise @adapter_api.AdapterError::MalformedInput(
            "lanerc \{tag}.dan_any 字段非字符串（内嵌载体已损坏）",
          )
      }
      match @dan_any.decode_embedded(dan_any_str) {
        @dan_any.DanAnyDecodeResult::Lossy =>
          raise @adapter_api.AdapterError::LossyReimportRejected(
            "lanerc \{tag} 有损转换产物不允许反向还原（id=\{id_str}）",
          )
        @dan_any.DanAnyDecodeResult::Invalid(reason) =>
          raise @adapter_api.AdapterError::MalformedInput(
            "lanerc \{tag} \{reason}",
          )
        @dan_any.DanAnyDecodeResult::Restored(restored) => {
          if emitted_ids.contains(restored.id) {
            losses.push({
              field_path: "\{tag}.dan_any",
              reason: "内嵌恢复记录 id 与已导入记录重复（\{restored.id}），已跳过该条",
            })
            continue
          }
          emitted_ids[restored.id] = true
          records.push(restored)
          let restored_origin_id = @identity.origin_id_v1(
            LANERC_PLATFORM,
            media_id=self.media_id,
            danmaku_id="restored:\{restored.id}",
            author_id="anonymous",
          )
          let extensions : Array[@v3.ExtensionPayload] = []
          extensions.push(ext(LANERC_PLATFORM, LANERC_EXT_EXTRA, extra_json))
          extensions.push(
            ext(LANERC_PLATFORM, LANERC_EXT_RESTORED, "{\"carrier\":\"dan_any\"}"),
          )
          origins.push({
            id: restored_origin_id,
            platform: LANERC_PLATFORM,
            format: LANERC_FORMAT,
            source_media,
            source_danmaku: None,
            source_author: Some({ domain: LANERC_PLATFORM, id: "anonymous" }),
            adapter_id: LANERC_JSON_ID,
            adapter_version: LANERC_ADAPTER_VERSION,
            fidelity: Some({
              byte_fidelity: @v3.FIDELITY_EXACT_BYTE,
              semantic_fidelity: @v3.FIDELITY_EXACT_SEMANTIC,
              note: Some(
                "标准语义由 dan-any 内嵌无损还原（content_digest 复核通过）",
              ),
            }),
            imported_at_ms: None,
            extensions,
          })
          links.push({
            record_id: restored.id,
            origins: [
              {
                origin_id: restored_origin_id,
                locator: Some({
                  locator: @v3.RecordLocator_Locator::Ordinal(
                    current_ordinal.reinterpret_as_uint(),
                  ),
                }),
                raw: None,
              },
            ],
          })
          continue
        }
        @dan_any.DanAnyDecodeResult::Empty => ()
      }
      if identity != "" && seen_ids.contains(identity) {
        losses.push({
          field_path: "\{tag}.id",
          reason: "同桶内重复 id（\{identity}），已跳过该条",
        })
        continue
      }
      // ---- second（秒）----
      let position_ms = match parse_second_ms(map.get("second")) {
        Some(ms) => ms
        None => {
          losses.push({
            field_path: "\{tag}.second",
            reason: "second 缺失、非法或为负，已跳过该条",
          })
          continue
        }
      }
      // ---- content ----
      let content = match map.get("content") {
        Some(@jsonlib.Json::String(s)) => s.trim().to_owned()
        _ => {
          losses.push({
            field_path: "\{tag}.content",
            reason: "content 缺失或非字符串，已跳过该条",
          })
          continue
        }
      }
      if content == "" {
        losses.push({
          field_path: "\{tag}.content",
          reason: "空/纯空白文本弹幕已跳过（标准模型拒绝空内容），原始字节保留",
        })
        continue
      }
      // ---- position ----
      let placement = placement_of_position(map, tag, losses)
      // ---- bcolor ----
      let (color_argb, opacity) = match parse_bcolor(map.get("bcolor")) {
        Some(pair) => pair
        None => {
          match map.get("bcolor") {
            Some(@jsonlib.Json::Null) | None => ()
            Some(_) =>
              losses.push({
                field_path: "\{tag}.bcolor",
                reason: "bcolor 非法，回退 0xFFFFFFFF",
              })
          }
          (LANERC_DEF_COLOR, None)
        }
      }
      // ---- 语义体 ----
      let data : @v3.Danmaku = {
        time: Some({ position_ms, duration_ms: None }),
        author: Some({ id: Some({ domain: LANERC_PLATFORM, id: "anonymous" }) }),
        classification: Some({ tags: [] }),
        appearance: Some({
          placement,
          font: Some({
            size_px: None,
            color_argb: Some(color_argb),
            opacity,
            gradient: None,
            bold: None,
          }),
        }),
        content: Some({ body: @v3.DanmakuContent_Body::Text(content) }),
        send_time: None,
      }
      let record_id = if identity != "" {
        identity
      } else {
        idp.new_record_id()
      }
      if emitted_ids.contains(record_id) {
        losses.push({
          field_path: "\{tag}.id",
          reason: "记录 id 与已导入记录重复（\{record_id}），已跳过该条",
        })
        continue
      }
      if identity != "" {
        seen_ids[identity] = true
      }
      emitted_ids[record_id] = true
      records.push({
        id: record_id,
        data: Some(data),
        content_digest: Some(@digest.semantic_digest(data)),
      })
      let extensions : Array[@v3.ExtensionPayload] = []
      extensions.push(ext(LANERC_PLATFORM, LANERC_EXT_EXTRA, extra_json))
      if identity != "" {
        extensions.push(
          @json_ext.make_platform_id_ext(LANERC_PLATFORM, identity),
        )
      }
      let semantic_fidelity = if losses
        .iter()
        .any(l => l.field_path == tag || l.field_path.has_prefix(tag + ".")) {
        @v3.FIDELITY_PARTIAL
      } else {
        @v3.FIDELITY_EXACT_SEMANTIC
      }
      origins.push({
        id: origin_id,
        platform: LANERC_PLATFORM,
        format: LANERC_FORMAT,
        source_media,
        source_danmaku: if identity != "" {
          Some({ domain: LANERC_PLATFORM, id: identity })
        } else {
          None
        },
        source_author: Some({ domain: LANERC_PLATFORM, id: "anonymous" }),
        adapter_id: LANERC_JSON_ID,
        adapter_version: LANERC_ADAPTER_VERSION,
        fidelity: Some({
          byte_fidelity: @v3.FIDELITY_EXACT_BYTE,
          semantic_fidelity,
          note: None,
        }),
        imported_at_ms: None,
        extensions,
      })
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
      {
        sha256: Bytes::from_array(@crypto.sha256(bytes)),
        data: bytes,
      },
    ],
    preservation: Some({
      field_losses: losses,
      note: Some(notes.join("\n")),
    }),
    weight_signals: [],
    relations: [],
    merge_groups: [],
    header: None,
    dedupe_report: None
  }
}

///| 统一流式接口：所有 adapter 都以 parse_stream(self) 创建有状态会话。
pub impl @adapter_api.StreamParsable for LanercJsonAdapter with fn new_stream(
  self,
) -> @adapter_api.ChunkAccumulatingStream {
  @adapter_api.ChunkAccumulatingStream::new(self)
}

///|
pub impl @adapter_api.DanmakuAdapter for LanercJsonAdapter with fn import_bytes_with_config(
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
    Some(id) => LanercJsonAdapter::with_media_id(id)
    None => self
  }
  @adapter_api.DanmakuAdapter::import_bytes(target, bytes, idp)
}
