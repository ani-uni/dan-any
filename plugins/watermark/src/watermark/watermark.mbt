///| 弹幕水印注入、校验与剥离插件（独立可选）。

pub const PLUGIN_ID : String = "dan_any.plugin.watermark"

pub const ALGORITHM_VERSION : String = "1"

///| 标准 Provenance 扩展类型：注入时的溯源签名载荷。
pub const WATERMARK_EXT_TRACE : String = "dan_any.watermark.trace"

///| 标准 Provenance 扩展类型：验真回写的签名载荷。
pub const WATERMARK_EXT_VERIFIED : String = "dan_any.watermark.verified"

///| 水印 OriginMeta 的平台与格式标识。
pub const WATERMARK_META_PLATFORM : String = "dan_any"

pub const WATERMARK_META_FORMAT : String = "watermark.v1"

const VERIFIED_META_FORMAT : String = "watermark.verified.v1"

const MAX_WATERMARK_TEXT_CHARS : Int = 60

const DEFAULT_INTERVAL_SEC : Int = 300

const MIN_INTERVAL_SEC : Int = 30

const MAX_INTERVAL_SEC : Int = 1800

const DEFAULT_FIRST_SEC : Int = 5

const DEFAULT_MAX_WATERMARKS : Int = 200

///| 输出：注入水印后的批次 + 统计报告
pub(all) struct WatermarkInjectOutcome {
  batch : @v3.DanmakuBundle
  report : @v3.WatermarkInjectReport
}

///| 输出：剥离水印后的批次 + 统计报告
pub(all) struct WatermarkStripOutcome {
  batch : @v3.DanmakuBundle
  report : @v3.WatermarkStripReport
}

priv struct Candidate {
  index : Int
  text : String
  position_ms : UInt
}

///| 记录位置毫秒（缺失视为 0）
fn position_of(r : @v3.DanmakuRecord) -> UInt {
  match r.data {
    Some(d) =>
      match d.time {
        Some(t) => t.position_ms
        None => 0U
      }
    None => 0U
  }
}

///| 取记录的 Text 内容体（RichText/Native/缺失返回 None）
fn record_text(r : @v3.DanmakuRecord) -> String? {
  match r.data {
    Some(d) =>
      match d.content {
        Some(c) =>
          match c.body {
            @v3.DanmakuContent_Body::Text(text) => Some(text)
            _ => None
          }
        None => None
      }
    None => None
  }
}

///| 截断到指定码点数
fn truncate_chars(text : String, limit : Int) -> String {
  let chars = text.to_array()
  if chars.length() <= limit {
    return text
  }
  let sb = StringBuilder()
  for i in 0..<limit {
    sb.write_char(chars[i])
  }
  sb.to_string()
}

///| 间隔秒：0 回退默认值，范围夹到 [30, 1800]
fn resolve_interval(sec : UInt) -> Int {
  if sec == 0U {
    DEFAULT_INTERVAL_SEC
  } else if sec < MIN_INTERVAL_SEC.reinterpret_as_uint() {
    MIN_INTERVAL_SEC
  } else if sec > MAX_INTERVAL_SEC.reinterpret_as_uint() {
    MAX_INTERVAL_SEC
  } else {
    sec.reinterpret_as_int()
  }
}

///| 首个水印秒：0 回退默认值
fn resolve_first_sec(sec : UInt) -> Int {
  if sec == 0U {
    DEFAULT_FIRST_SEC
  } else if sec > 2147483647U {
    2147483647
  } else {
    sec.reinterpret_as_int()
  }
}

///| 最大水印数：0 回退默认值
fn resolve_max_watermarks(count : UInt) -> Int {
  if count == 0U {
    DEFAULT_MAX_WATERMARKS
  } else if count > 2147483647U {
    2147483647
  } else {
    count.reinterpret_as_int()
  }
}

///| 记录替换 Text 内容体并重算 content_digest，不修改输入
fn with_text(r : @v3.DanmakuRecord, text : String) -> @v3.DanmakuRecord {
  match r.data {
    Some(d) =>
      match d.content {
        Some(_) => {
          let new_content : @v3.DanmakuContent = {
            body: @v3.DanmakuContent_Body::Text(text),
          }
          let new_data : @v3.Danmaku = { ..d, content: Some(new_content) }
          let digest = @digest.semantic_digest(new_data)
          { ..r, data: Some(new_data), content_digest: Some(digest) }
        }
        None => r
      }
    None => r
  }
}

///| xorshift32 状态推进（0 回退固定种子）
fn next_xorshift32(state : UInt) -> UInt {
  let mut s = if state == 0U { 0x9E3779B9U } else { state }
  s = s ^ (s << 13)
  s = s ^ (s >> 17)
  s = s ^ (s << 5)
  s
}

///| 单条记录的上游来源集合（去重、排除本插件自身来源）。
priv struct UpstreamProvenance {
  origin_ids : Array[String]
  source_platforms : Array[String]
  source_media_ids : Array[String]
  source_danmaku_ids : Array[String]
}

///| 追加去重字符串。
fn push_unique(out : Array[String], value : String) -> Unit {
  if value.length() == 0 || out.contains(value) {
    return
  }
  out.push(value)
}

///| 沿 OriginLink → OriginRecord → OriginMeta 采集记录的上游来源。
fn collect_upstream(
  batch : @v3.DanmakuBundle,
  record_id : String,
) -> UpstreamProvenance {
  let origin_ids : Array[String] = []
  let source_platforms : Array[String] = []
  let source_media_ids : Array[String] = []
  let source_danmaku_ids : Array[String] = []
  let origins : Map[String, @v3.OriginRecord] = Map([])
  for o in batch.origins {
    if !origins.contains(o.id) {
      origins[o.id] = o
    }
  }
  for link in batch.origin_links {
    if link.record_id != record_id {
      continue
    }
    for att in link.origins {
      let origin : @v3.OriginRecord? = match origins.get(att.origin_id) {
        Some(v) => Some(v)
        None => None
      }
      let is_watermark = match origin {
        Some(o) => {
          let idx = o.meta_index.reinterpret_as_int()
          idx >= 0 && idx < batch.origin_metas.length() &&
          (batch.origin_metas[idx].platform == WATERMARK_META_PLATFORM ||
           batch.origin_metas[idx].platform == PLUGIN_ID)
        }
        None => false
      }
      if is_watermark {
        continue
      }
      push_unique(origin_ids, att.origin_id)
      match origin {
        Some(o) => {
          let idx = o.meta_index.reinterpret_as_int()
          let platform = if idx >= 0 && idx < batch.origin_metas.length() {
            batch.origin_metas[idx].platform
          } else {
            ""
          }
          if platform != WATERMARK_META_PLATFORM && platform != PLUGIN_ID {
            push_unique(source_platforms, platform)
          }
          if idx >= 0 && idx < batch.origin_metas.length() {
            match batch.origin_metas[idx].source_media {
              Some(m) => push_unique(source_media_ids, m.media_id)
              None => ()
            }
          }
          if o.platform_id.length() > 0 {
            push_unique(source_danmaku_ids, o.platform_id)
          } else {
            match o.source_danmaku {
              Some(m) => push_unique(source_danmaku_ids, m.id)
              None => ()
            }
          }
        }
        None => ()
      }
    }
  }
  {
    origin_ids,
    source_platforms,
    source_media_ids,
    source_danmaku_ids,
  }
}

///| 上游来源是否存在。
fn has_upstream(up : UpstreamProvenance) -> Bool {
  up.origin_ids.length() > 0 || up.source_platforms.length() > 0 ||
  up.source_media_ids.length() > 0 || up.source_danmaku_ids.length() > 0
}

///| 从记录的上游来源派生规范资源键；无上游时返回 None。
fn derive_upstream_resource_key(
  batch : @v3.DanmakuBundle,
  record_id : String,
) -> String? {
  let origins : Map[String, @v3.OriginRecord] = Map([])
  for o in batch.origins {
    if !origins.contains(o.id) {
      origins[o.id] = o
    }
  }
  for link in batch.origin_links {
    if link.record_id != record_id {
      continue
    }
    for att in link.origins {
      let o : @v3.OriginRecord? = match origins.get(att.origin_id) {
        Some(v) => Some(v)
        None => None
      }
      match o {
        Some(origin) => {
          let idx = origin.meta_index.reinterpret_as_int()
          if idx >= 0 && idx < batch.origin_metas.length() {
            let meta = batch.origin_metas[idx]
            if meta.platform.length() > 0 && meta.platform != WATERMARK_META_PLATFORM &&
              meta.platform != PLUGIN_ID {
              match meta.source_media {
                Some(m) if m.media_id.length() > 0 =>
                  return Some("\{meta.platform}:\{m.media_id}")
                _ => ()
              }
              return Some(meta.platform)
            }
          }
        }
        None => ()
      }
    }
  }
  let up = collect_upstream(batch, record_id)
  if has_upstream(up) && up.origin_ids.length() > 0 {
    Some(up.origin_ids[0])
  } else {
    None
  }
}

///| 按上游来源派生资源键（显式配置优先，调用方保证 config.resource_key 为空）。
fn derive_resource_key(
  batch : @v3.DanmakuBundle,
  config : @v3.WatermarkInjectConfig,
  record_id : String,
) -> String {
  if config.resource_key != "" {
    return config.resource_key
  }
  if config.derive_resource_from_origin.unwrap_or(true) == false {
    return config.resource_key
  }
  match derive_upstream_resource_key(batch, record_id) {
    Some(key) => key
    None => "unknown"
  }
}

///| 字节 → 两位小写十六进制。
fn byte_hex(b : Byte) -> String {
  let digits = "0123456789abcdef"
  let v = b.to_int()
  "\{digits[v / 16]}\{digits[v % 16]}"
}

///| 生成 HMAC 前缀的十六进制文本（与 @wm 载荷中的资源/部署标签一致）。
fn hmac_hex(secret : String, message : String, len : Int) -> String {
  let mac = @wm.hmac_sha256(@utf8.encode(secret), @utf8.encode(message))
  @crypto.bytes_to_hex_string(Bytes::from_array(mac.to_array()[0:len]))
}

///| 字符串数组 → JSON 数组。
fn json_strings(values : Array[String]) -> @json.Json {
  @json.Json::array(values.map(s => @json.Json::string(s)))
}

///| 构造 watermark.trace / watermark.verified 扩展的 JSON 载荷。
fn watermark_ext_json(
  deployment_tag : String,
  resource_hash : String,
  resource_key : String,
  timestamp_minutes : UInt,
  source_platforms : Array[String],
  source_media_ids : Array[String],
  source_origin_ids : Array[String],
  original_digest_hex : String,
  matched : Bool?,
) -> String {
  let fields : Array[(String, @json.Json)] = [
    ("deployment_tag", @json.Json::string(deployment_tag)),
    ("resource_hash", @json.Json::string(resource_hash)),
    ("resource_key", @json.Json::string(resource_key)),
    (
      "timestamp_minutes",
      @json.Json::number(timestamp_minutes.reinterpret_as_int().to_double()),
    ),
    ("source_platforms", json_strings(source_platforms)),
    ("source_media_ids", json_strings(source_media_ids)),
    ("source_origin_ids", json_strings(source_origin_ids)),
    ("original_digest_hex", @json.Json::string(original_digest_hex)),
  ]
  match matched {
    Some(v) => fields.push(("resource_matched", @json.Json::boolean(v)))
    None => ()
  }
  @json_ext.jobj(fields).stringify()
}

///| 从扩展 JSON 读取字符串字段。
fn ext_string(obj : Map[String, @json.Json], key : String) -> String {
  match @json_ext.jstr(obj, key) {
    Some(s) => s
    None => ""
  }
}

///| 从扩展 JSON 读取非负整数字段。
fn ext_uint(obj : Map[String, @json.Json], key : String) -> UInt {
  match @json_ext.jint(obj, key) {
    Some(n) if n >= 0 => n.reinterpret_as_uint()
    _ => 0U
  }
}

///| 注入水印。
pub fn inject_watermarks(
  batch : @v3.DanmakuBundle,
  config : @v3.WatermarkInjectConfig,
) -> WatermarkInjectOutcome {
  let input_count = batch.records.length().reinterpret_as_uint()
  let sanitized = @wm.sanitize_watermark_text(config.text)
  if sanitized.char_length() < 2 {
    let report : @v3.WatermarkInjectReport = {
      input_count,
      injected_count: 0U,
      has_signature: false,
      algorithm_id: PLUGIN_ID,
      algorithm_version: ALGORITHM_VERSION,
      provenance_origins_added: 0U,
    }
    return { batch, report }
  }
  let watermark_text = truncate_chars(sanitized, MAX_WATERMARK_TEXT_CHARS)
  let candidates : Array[Candidate] = []
  for i in 0..<batch.records.length() {
    let r = batch.records[i]
    match record_text(r) {
      Some(text) =>
        if text.length() > 0 {
          candidates.push({
            index: i,
            text,
            position_ms: position_of(r),
          })
        }
      None => ()
    }
  }
  candidates.sort_by(fn(a, b) {
    if a.position_ms < b.position_ms {
      -1
    } else if a.position_ms > b.position_ms {
      1
    } else if a.index < b.index {
      -1
    } else if a.index > b.index {
      1
    } else {
      0
    }
  })
  let timestamp_ms = config.timestamp_ms.unwrap_or(0UL)
  let random_seed = config.random_seed.unwrap_or(0UL)
  let ts_lo = timestamp_ms.to_uint()
  let rs_lo = random_seed.to_uint()
  let nonce_value : UInt = match config.nonce {
    Some(n) => n & 0xFFFFU
    None => {
      let mixed = rs_lo ^ ts_lo
      ((mixed >> 8) ^ mixed) & 0xFFFFU
    }
  }
  let nonce_hi = ((nonce_value >> 8) & 0xFFU).to_byte()
  let nonce_lo = (nonce_value & 0xFFU).to_byte()
  let seed = ((nonce_hi.to_uint() << 8) | nonce_lo.to_uint()) ^ ts_lo ^ rs_lo
  let mut max_time_ms : UInt = 0U
  for cand in candidates {
    if cand.position_ms > max_time_ms {
      max_time_ms = cand.position_ms
    }
  }
  let interval_sec = resolve_interval(config.interval_sec)
  let first_sec = resolve_first_sec(config.first_sec)
  let max_watermarks = resolve_max_watermarks(config.max_watermarks)
  let (targets, sched_state) = @wm.create_schedule(
    max_time_ms,
    interval_sec,
    first_sec,
    max_watermarks,
    seed,
  )
  let record_keys : Array[String] = Array::make(batch.records.length(), "")
  for i in 0..<batch.records.length() {
    record_keys[i] = derive_resource_key(batch, config, batch.records[i].id)
  }
  let payloads : Array[String] = Array::make(batch.records.length(), "")
  for i in 0..<batch.records.length() {
    payloads[i] = @wm.build_trace_payload(
      config.secret,
      record_keys[i],
      timestamp_ms.reinterpret_as_int64(),
      nonce_hi,
      nonce_lo,
    )
  }
  let replacements : Array[String?] = Array::make(batch.records.length(), None)
  let injected_indices : Array[Int] = []
  let used : Array[Bool] = Array::make(candidates.length(), false)
  let mut prng_state = sched_state
  for ti in 0..<targets.length() {
    let target = targets[ti]
    let mut picked : Int? = None
    for ci in 0..<candidates.length() {
      if used[ci] {
        continue
      }
      if candidates[ci].position_ms >= target {
        picked = Some(ci)
        break
      }
    }
    if picked is None && ti == 0 {
      for ci in 0..<candidates.length() {
        if !used[ci] {
          picked = Some(ci)
          break
        }
      }
    }
    match picked {
      Some(ci) => {
        used[ci] = true
        let cand = candidates[ci]
        let (visible, after_obf) = @wm.obfuscate_visible_text(
          watermark_text,
          prng_state,
        )
        prng_state = next_xorshift32(after_obf)
        let prefix = (prng_state & 1U) == 0U
        let injected = @wm.inject_into_text(
          cand.text,
          visible,
          payloads[cand.index],
          prefix,
        )
        replacements[cand.index] = Some(injected)
        injected_indices.push(cand.index)
      }
      None => ()
    }
  }
  let injected_count = injected_indices.length().reinterpret_as_uint()
  let record_provenance = config.record_provenance.unwrap_or(true)
  let records : Array[@v3.DanmakuRecord] = []
  for i in 0..<batch.records.length() {
    let r = batch.records[i]
    match replacements[i] {
      Some(text) => records.push(with_text(r, text))
      None => records.push(r)
    }
  }
  let out_batch : @v3.DanmakuBundle = { ..batch, records }
  let mut provenance_origins_added : UInt = 0U
  if record_provenance && injected_count > 0U {
    let origin_metas = batch.origin_metas.copy()
    let wm_meta_idx = origin_metas.length().reinterpret_as_uint()
    origin_metas.push({
      platform: WATERMARK_META_PLATFORM,
      format: WATERMARK_META_FORMAT,
      source_media: None,
      adapter_id: PLUGIN_ID,
      adapter_version: ALGORITHM_VERSION,
      default_fidelity: Some({
        byte_fidelity: @v3.FIDELITY_PARTIAL,
        semantic_fidelity: @v3.FIDELITY_EXACT_SEMANTIC,
        note: Some("watermark injected"),
      }),
      extensions: [],
    })
    let origins = batch.origins.copy()
    let origin_links = batch.origin_links.copy()
    for i in injected_indices {
      let r = batch.records[i]
      let up = collect_upstream(batch, r.id)
      let resource_key = record_keys[i]
      let deployment_tag = hmac_hex(
        config.secret,
        "danmu-watermark:deployment",
        2,
      )
      let resource_hash = hmac_hex(
        config.secret,
        "danmu-watermark:resource:\{resource_key}",
        4,
      )
      let original_digest_hex = match r.content_digest {
        Some(d) => @crypto.bytes_to_hex_string(d.value)
        None => ""
      }
      let timestamp_minutes = (timestamp_ms.reinterpret_as_int64() / 60000L).to_uint()
      let nonce_hex = "\{byte_hex(nonce_hi)}\{byte_hex(nonce_lo)}"
      let origin_id = @identity.origin_id_v1(
        WATERMARK_META_PLATFORM,
        danmaku_id="\{r.id}:\{timestamp_minutes}:\{nonce_hex}",
      )
      let ext_data = watermark_ext_json(
        deployment_tag,
        resource_hash,
        resource_key,
        timestamp_minutes,
        up.source_platforms,
        up.source_media_ids,
        up.origin_ids,
        original_digest_hex,
        None,
      )
      origins.push({
        id: origin_id,
        meta_index: wm_meta_idx,
        source_danmaku: None,
        source_author: None,
        fidelity: None,
        imported_at_ms: Some(config.timestamp_ms.unwrap_or(0UL)),
        extensions: [{ payload_type: WATERMARK_EXT_TRACE, data: @utf8.encode(ext_data) }],
        platform_id: "",
      })
      let attachment : @v3.OriginAttachment = {
        origin_id,
        locator: None,
        raw: None,
      }
      let mut link_idx : Int? = None
      for li in 0..<origin_links.length() {
        if origin_links[li].record_id == r.id {
          link_idx = Some(li)
          break
        }
      }
      match link_idx {
        Some(li) => {
          let link = origin_links[li]
          let links = link.origins.copy()
          links.push(attachment)
          origin_links[li] = { ..link, origins: links }
        }
        None => origin_links.push({ record_id: r.id, origins: [attachment] })
      }
      provenance_origins_added += 1U
    }
    let preservation = match batch.preservation {
      Some(p) => {
        let losses = p.field_losses.copy()
        losses.push({ field_path: "content.text", reason: "watermark_injected" })
        Some({ ..p, field_losses: losses })
      }
      None =>
        Some({
          field_losses: [{ field_path: "content.text", reason: "watermark_injected" }],
          note: None,
        })
    }
    let out_batch_prov : @v3.DanmakuBundle = {
      ..out_batch,
      origin_metas,
      origins,
      origin_links,
      preservation,
    }
    let report : @v3.WatermarkInjectReport = {
      input_count,
      injected_count,
      has_signature: config.secret.length() > 0,
      algorithm_id: PLUGIN_ID,
      algorithm_version: ALGORITHM_VERSION,
      provenance_origins_added,
    }
    return { batch: out_batch_prov, report }
  }
  let report : @v3.WatermarkInjectReport = {
    input_count,
    injected_count,
    has_signature: config.secret.length() > 0,
    algorithm_id: PLUGIN_ID,
    algorithm_version: ALGORITHM_VERSION,
    provenance_origins_added,
  }
  { batch: out_batch, report }
}

///| 校验时由调用方覆盖资源键（用于按上游派生键复验）。
fn decode_for_key(
  text : String,
  secret : String,
  expected_resource_key : String?,
) -> @wm.DecodedWatermark {
  @wm.decode_watermark(text, secret, expected_resource_key=expected_resource_key)
}

///| 校验水印：扫描全部 Text 记录，不修改输入。
pub fn verify_watermarks(
  batch : @v3.DanmakuBundle,
  config : @v3.WatermarkVerifyConfig,
) -> @v3.WatermarkVerifyReport {
  let (_, report) = verify_watermarks_with_bundle(batch, config)
  report
}

///| 校验水印，并可按需回写验真 Provenance 到输出 bundle。
pub fn verify_watermarks_with_bundle(
  batch : @v3.DanmakuBundle,
  config : @v3.WatermarkVerifyConfig,
) -> (@v3.DanmakuBundle?, @v3.WatermarkVerifyReport) {
  let matches : Array[@v3.WatermarkMatch] = []
  let mut scanned_count : UInt = 0U
  let mut invalid_signature_count : UInt = 0U
  let mut provenance_matched_count : UInt = 0U
  let mut provenance_mismatch_count : UInt = 0U
  let origins : Map[String, @v3.OriginRecord] = Map([])
  for o in batch.origins {
    if !origins.contains(o.id) {
      origins[o.id] = o
    }
  }
  for r in batch.records {
    match record_text(r) {
      Some(text) => {
        scanned_count += 1U
        let up = collect_upstream(batch, r.id)
        let expected_key = match config.expected_resource_key {
          Some(k) => Some(k)
          None =>
            if has_upstream(up) {
              match derive_upstream_resource_key(batch, r.id) {
                Some(k) => Some(k)
                None => None
              }
            } else {
              None
            }
        }
        let decoded = decode_for_key(text, config.secret, expected_key)
        if decoded.valid {
          let mut trace : @v3.ExtensionPayload? = None
          for link in batch.origin_links {
            if link.record_id != r.id {
              continue
            }
            for att in link.origins {
              match origins.get(att.origin_id) {
                Some(o) =>
                  for ext in o.extensions {
                    if ext.payload_type == WATERMARK_EXT_TRACE {
                      trace = Some(ext)
                    }
                  }
                None => ()
              }
            }
          }
          let mut has_watermark_provenance = false
          let mut provenance_consistent : Bool? = None
          match trace {
            Some(ext) => {
              has_watermark_provenance = true
              let mut obj : Map[String, @json.Json] = Map([])
              let parse_res : Result[Unit, Error] = try {
                match @json.parse(@utf8.decode(ext.data.clamped_view())) {
                  @json.Json::Object(m) => obj = m
                  _ => ()
                }
                Ok(())
              } catch {
                _ => Ok(())
              }
              ignore(parse_res)
              let consistent =
                ext_string(obj, "deployment_tag") == decoded.deployment_tag &&
                ext_string(obj, "resource_hash") == decoded.resource_hash &&
                ext_uint(obj, "timestamp_minutes") == decoded.timestamp_minutes
              provenance_consistent = Some(consistent)
              if consistent {
                provenance_matched_count += 1U
              } else {
                provenance_mismatch_count += 1U
              }
            }
            None => ()
          }
          matches.push({
            record_id: r.id,
            deployment_tag: decoded.deployment_tag,
            resource_hash: decoded.resource_hash,
            resource_matched: if expected_key is Some(_) {
              decoded.resource_matched
            } else {
              None
            },
            timestamp_minutes: decoded.timestamp_minutes,
            origin_ids: up.origin_ids,
            source_platforms: up.source_platforms,
            source_media_ids: up.source_media_ids,
            source_danmaku_ids: up.source_danmaku_ids,
            has_watermark_provenance,
            provenance_consistent,
          })
        } else if decoded.reason == "invalid-signature" {
          invalid_signature_count += 1U
        }
      }
      None => ()
    }
  }
  let valid_count = matches.length().reinterpret_as_uint()
  let report : @v3.WatermarkVerifyReport = {
    scanned_count,
    valid_count,
    invalid_signature_count,
    matches: matches.copy(),
    algorithm_id: PLUGIN_ID,
    algorithm_version: ALGORITHM_VERSION,
    provenance_matched_count,
    provenance_mismatch_count,
  }
  if config.attach_verified_provenance.unwrap_or(false) == false || valid_count == 0U {
    return (None, report)
  }
  let origin_metas = batch.origin_metas.copy()
  let verified_meta_idx = origin_metas.length().reinterpret_as_uint()
  origin_metas.push({
    platform: WATERMARK_META_PLATFORM,
    format: VERIFIED_META_FORMAT,
    source_media: None,
    adapter_id: PLUGIN_ID,
    adapter_version: ALGORITHM_VERSION,
    default_fidelity: None,
    extensions: [],
  })
  let origins_out = batch.origins.copy()
  let origin_links = batch.origin_links.copy()
  for m in matches {
    let origin_id = @identity.origin_id_v1(
      WATERMARK_META_PLATFORM,
      danmaku_id="verified:\{m.record_id}:\{m.timestamp_minutes}:\{m.deployment_tag}",
    )
    let ext_data = watermark_ext_json(
      m.deployment_tag,
      m.resource_hash,
      derive_upstream_resource_key(batch, m.record_id).unwrap_or(""),
      m.timestamp_minutes,
      m.source_platforms,
      m.source_media_ids,
      m.origin_ids,
      "",
      m.resource_matched,
    )
    origins_out.push({
      id: origin_id,
      meta_index: verified_meta_idx,
      source_danmaku: None,
      source_author: None,
      fidelity: None,
      imported_at_ms: None,
      extensions: [{ payload_type: WATERMARK_EXT_VERIFIED, data: @utf8.encode(ext_data) }],
      platform_id: "",
    })
    let attachment : @v3.OriginAttachment = {
      origin_id,
      locator: None,
      raw: None,
    }
    let mut link_idx : Int? = None
    for li in 0..<origin_links.length() {
      if origin_links[li].record_id == m.record_id {
        link_idx = Some(li)
        break
      }
    }
    match link_idx {
      Some(li) => {
        let link = origin_links[li]
        let links = link.origins.copy()
        links.push(attachment)
        origin_links[li] = { ..link, origins: links }
      }
      None => origin_links.push({ record_id: m.record_id, origins: [attachment] })
    }
  }
  let updated : @v3.DanmakuBundle = {
    ..batch,
    origin_metas,
    origins: origins_out,
    origin_links,
  }
  (Some(updated), report)
}

///| 剥离单条记录中的零宽字符并重算摘要（未变化时原样返回）
fn strip_record(r : @v3.DanmakuRecord) -> (@v3.DanmakuRecord, Bool) {
  let data = match r.data {
    Some(d) => d
    None => return (r, false)
  }
  let content = match data.content {
    Some(c) => c
    None => return (r, false)
  }
  match content.body {
    @v3.DanmakuContent_Body::Text(text) => {
      let stripped = @wm.strip_zero_width(text)
      if stripped == text {
        (r, false)
      } else {
        (with_text(r, stripped), true)
      }
    }
    @v3.DanmakuContent_Body::RichText(rich) => {
      let blocks : Array[@v3.RichTextBlock] = []
      let mut changed = false
      for block in rich.blocks {
        match block.block {
          @v3.RichTextBlock_Block::Text(text) => {
            let stripped = @wm.strip_zero_width(text)
            if stripped != text {
              blocks.push({
                block: @v3.RichTextBlock_Block::Text(stripped),
              })
              changed = true
            } else {
              blocks.push(block)
            }
          }
          _ => blocks.push(block)
        }
      }
      if !changed {
        return (r, false)
      }
      let new_rich : @v3.RichText = @v3.RichText::{ blocks: blocks }
      let new_content : @v3.DanmakuContent = {
        body: @v3.DanmakuContent_Body::RichText(new_rich),
      }
      let new_data : @v3.Danmaku = { ..data, content: Some(new_content) }
      let digest = @digest.semantic_digest(new_data)
      ({ ..r, data: Some(new_data), content_digest: Some(digest) }, true)
    }
    _ => (r, false)
  }
}

///| 剥离 Text 与 RichText 中的零宽水印字符，不修改输入。
pub fn strip_watermarks(
  batch : @v3.DanmakuBundle,
) -> WatermarkStripOutcome {
  let input_count = batch.records.length().reinterpret_as_uint()
  let records : Array[@v3.DanmakuRecord] = []
  let mut stripped_count : UInt = 0U
  for r in batch.records {
    let (new_r, changed) = strip_record(r)
    records.push(new_r)
    if changed {
      stripped_count += 1U
    }
  }
  let out_batch = if stripped_count == 0U {
    batch
  } else {
    let updated : @v3.DanmakuBundle = { ..batch, records }
    updated
  }
  let report : @v3.WatermarkStripReport = {
    input_count,
    stripped_count,
    algorithm_id: PLUGIN_ID,
    algorithm_version: ALGORITHM_VERSION,
  }
  { batch: out_batch, report }
}

///| 构造错误响应（其余字段用默认值）。
fn error_response(status : @v3.PluginStatus, message : String) -> @v3.PluginResponse {
  @v3.PluginResponse::{ ..Default::default(), status, error: message }
}

///| 解包 protobuf 字节 → 消息（解码错误包装成 Result）。
fn[T : @lib.Read] decode_message(bytes : Bytes) -> Result[T, Error] {
  try Ok(@lib.Read::read(@lib.BytesReader::from_bytes(bytes))) catch {
    e => Err(e)
  }
}

///| 消息 → protobuf 字节（编码失败返回 None）。
fn[T : @lib.Write] encode_message(msg : T) -> Bytes? {
  let buf : @buffer.Buffer = Buffer()
  let r : Result[Unit, Error] = try Ok(msg.write(buf)) catch { e => Err(e) }
  match r {
    Ok(_) => Some(buf.to_bytes())
    Err(_) => None
  }
}

///| 插件能力声明。
pub fn plugin_manifest() -> @v3.PluginManifest {
  @v3.PluginManifest::PluginManifest(PLUGIN_ID, "0.1.0", [
    @v3.PluginMethodSpec::PluginMethodSpec(
      "inject",
      "dan_any.v3.DanmakuBundle",
      "dan_any.v3.WatermarkInjectConfig",
      "dan_any.v3.WatermarkInjectReport",
      true,
      false,
    ),
    @v3.PluginMethodSpec::PluginMethodSpec(
      "verify",
      "dan_any.v3.DanmakuBundle",
      "dan_any.v3.WatermarkVerifyConfig",
      "dan_any.v3.WatermarkVerifyReport",
      true,
      false,
    ),
    @v3.PluginMethodSpec::PluginMethodSpec(
      "strip",
      "dan_any.v3.DanmakuBundle",
      "",
      "dan_any.v3.WatermarkStripReport",
      true,
      false,
    ),
  ])
}

///| 解包输入批次；失败返回错误响应。
fn decode_batch(
  req : @v3.PluginRequest,
) -> Result[@v3.DanmakuBundle, @v3.PluginResponse] {
  let res : Result[@v3.DanmakuBundle, Error] = decode_message(req.payload)
  match res {
    Ok(v) => Ok(v)
    Err(_) => Err(
      error_response(
        @v3.PluginStatus::PLUGIN_STATUS_BAD_INPUT,
        "batch decode failed",
      ),
    )
  }
}

///| inject 方法处理。
fn run_inject(req : @v3.PluginRequest) -> @v3.PluginResponse {
  let batch = match decode_batch(req) {
    Ok(v) => v
    Err(resp) => return resp
  }
  let config : @v3.WatermarkInjectConfig = if req.config.length() == 0 {
    Default::default()
  } else {
    let r : Result[@v3.WatermarkInjectConfig, Error] = decode_message(
      req.config,
    )
    match r {
      Ok(v) => v
      Err(_) =>
        return error_response(
          @v3.PluginStatus::PLUGIN_STATUS_BAD_INPUT,
          "config decode failed",
        )
    }
  }
  let outcome = inject_watermarks(batch, config)
  let batch_bytes = match encode_message(outcome.batch) {
    Some(v) => v
    None =>
      return error_response(
        @v3.PluginStatus::PLUGIN_STATUS_INTERNAL,
        "batch encode failed",
      )
  }
  let report_bytes = match encode_message(outcome.report) {
    Some(v) => v
    None =>
      return error_response(
        @v3.PluginStatus::PLUGIN_STATUS_INTERNAL,
        "report encode failed",
      )
  }
  @v3.PluginResponse::{
    ..Default::default(),
    status: @v3.PluginStatus::PLUGIN_STATUS_OK,
    output_bundle: batch_bytes,
    report: report_bytes,
  }
}

///| verify 方法处理。
fn run_verify(req : @v3.PluginRequest) -> @v3.PluginResponse {
  let batch = match decode_batch(req) {
    Ok(v) => v
    Err(resp) => return resp
  }
  let config : @v3.WatermarkVerifyConfig = if req.config.length() == 0 {
    Default::default()
  } else {
    let r : Result[@v3.WatermarkVerifyConfig, Error] = decode_message(
      req.config,
    )
    match r {
      Ok(v) => v
      Err(_) =>
        return error_response(
          @v3.PluginStatus::PLUGIN_STATUS_BAD_INPUT,
          "config decode failed",
        )
    }
  }
  let (updated_bundle, report) = verify_watermarks_with_bundle(batch, config)
  let report_bytes = match encode_message(report) {
    Some(v) => v
    None =>
      return error_response(
        @v3.PluginStatus::PLUGIN_STATUS_INTERNAL,
        "report encode failed",
      )
  }
  let output_bundle = match updated_bundle {
    Some(b) =>
      match encode_message(b) {
        Some(v) => v
        None =>
          return error_response(
            @v3.PluginStatus::PLUGIN_STATUS_INTERNAL,
            "bundle encode failed",
          )
      }
    None => b""
  }
  @v3.PluginResponse::{
    ..Default::default(),
    status: @v3.PluginStatus::PLUGIN_STATUS_OK,
    output_bundle,
    report: report_bytes,
  }
}

///| strip 方法处理。
fn run_strip(req : @v3.PluginRequest) -> @v3.PluginResponse {
  let batch = match decode_batch(req) {
    Ok(v) => v
    Err(resp) => return resp
  }
  let outcome = strip_watermarks(batch)
  let batch_bytes = match encode_message(outcome.batch) {
    Some(v) => v
    None =>
      return error_response(
        @v3.PluginStatus::PLUGIN_STATUS_INTERNAL,
        "batch encode failed",
      )
  }
  let report_bytes = match encode_message(outcome.report) {
    Some(v) => v
    None =>
      return error_response(
        @v3.PluginStatus::PLUGIN_STATUS_INTERNAL,
        "report encode failed",
      )
  }
  @v3.PluginResponse::{
    ..Default::default(),
    status: @v3.PluginStatus::PLUGIN_STATUS_OK,
    output_bundle: batch_bytes,
    report: report_bytes,
  }
}

///| 统一插件入口：method 为 inject / verify / strip。
pub fn run_plugin(req : @v3.PluginRequest) -> @v3.PluginResponse {
  if req.plugin_id != PLUGIN_ID {
    return error_response(
      @v3.PluginStatus::PLUGIN_STATUS_UNKNOWN_PLUGIN,
      "unknown plugin_id: \{req.plugin_id}",
    )
  }
  match req.method_ {
    "inject" => run_inject(req)
    "verify" => run_verify(req)
    "strip" => run_strip(req)
    _ =>
      error_response(
        @v3.PluginStatus::PLUGIN_STATUS_UNKNOWN_METHOD,
        "unknown method: \{req.method_}",
      )
  }
}
