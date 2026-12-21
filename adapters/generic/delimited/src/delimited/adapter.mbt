// 通用分隔文本弹幕适配器：每行 `<时间><分隔符><文本>`（Tab / `|` / 逗号）。

///|
pub const DELIMITED_ADAPTER_ID : String = "dan_any.adapter.generic-delimited"

///|
pub const DELIMITED_ADAPTER_VERSION : String = "0.1.0"

///|
pub const DELIMITED_PLATFORM : String = "generic"

///|
pub const DELIMITED_FORMAT : String = "generic.delimited"

///|
const DELIMITED_DETECT_LINE_LIMIT : Int = 50

///|
#derive(Eq)
pub struct DelimitedAdapter {
  media_id : String
}

///|
pub fn DelimitedAdapter::new() -> Self {
  { media_id: "" }
}

///|
pub fn DelimitedAdapter::with_media_id(media_id : String) -> Self {
  { media_id, }
}

///|
priv struct DelimitedEntry {
  line_index : Int
  position_ms : UInt
  text : String
}

///|
fn is_delimited_space(ch : Char) -> Bool {
  ch == ' ' || ch == '\t' || ch == '\r' || ch == '\n'
}

///|
fn strip_bom_text(text : String) -> String {
  if text.length() > 0 && text.get_char(0) == Some((0xFEFF).unsafe_to_char()) {
    text[1:].to_owned()
  } else {
    text
  }
}

///|
fn first_non_space_char(text : String) -> Char? {
  for ch in text {
    if !is_delimited_space(ch) {
      return Some(ch)
    }
  }
  None
}

///|
fn has_nul_byte(bytes : Bytes) -> Bool {
  for i in 0..<bytes.length() {
    if bytes[i] == b'\x00' {
      return true
    }
  }
  false
}

///|
fn has_binary_magic(bytes : Bytes) -> Bool {
  let len = bytes.length()
  if len >= 2 {
    let b0 = bytes[0].to_int()
    let b1 = bytes[1].to_int()
    if b0 == 0x1F && b1 == 0x8B {
      return true
    }
    if len >= 4 {
      let b2 = bytes[2].to_int()
      let b3 = bytes[3].to_int()
      if b0 == 0x28 && b1 == 0xB5 && b2 == 0x2F && b3 == 0xFD {
        return true
      }
      if b0 == 0x50 &&
        b1 == 0x4B &&
        (b2 == 0x03 || b2 == 0x05 || b2 == 0x07) &&
        (b3 == 0x04 || b3 == 0x06 || b3 == 0x08) {
        return true
      }
    }
  }
  false
}

///|
fn split_first(line : String, sep : String) -> (String, String)? {
  match line.find(sep) {
    Some(i) => {
      let left = line[0:i].trim().to_owned()
      let right = line[i + sep.length():].to_owned()
      Some((left, right))
    }
    None => None
  }
}

///|
fn is_all_digits_text(s : String) -> Bool {
  if s.length() == 0 {
    return false
  }
  for ch in s {
    if ch < '0' || ch > '9' {
      return false
    }
  }
  true
}

///| 逗号分隔行：兼容时钟时间内的千分位逗号（如 `00:01:02,500,text`）。
fn split_comma_line(line : String) -> (String, String)? {
  match line.find(",") {
    None => None
    Some(first) => {
      let time_part = line[0:first]
      let rest = line[first + 1:]
      if time_part.contains(":") {
        match rest.find(",") {
          Some(next) => {
            let frac = rest[0:next].trim()
            if is_all_digits_text(frac.to_owned()) && frac.length() <= 6 {
              let split_at = first + 1 + next
              return Some((
                line[0:split_at].trim().to_owned(),
                line[split_at + 1:].to_owned(),
              ))
            }
          }
          None => {
            let rest_trim = rest.trim()
            if is_all_digits_text(rest_trim.to_owned()) && rest_trim.length() <= 3 {
              return Some((line.trim().to_owned(), ""))
            }
          }
        }
      }
      Some((time_part.trim().to_owned(), rest.to_owned()))
    }
  }
}

///|
fn split_delimited_line(line : String) -> (String, String)? {
  if line.contains("\t") {
    return split_first(line, "\t")
  }
  if line.contains("|") {
    return split_first(line, "|")
  }
  split_comma_line(line)
}

///|
fn parse_uint_text(s : String) -> UInt? {
  let t = s.trim()
  let len = t.length()
  if len == 0 {
    return None
  }
  let mut value = 0U
  let mut i = 0
  while i < len {
    match t.get_char(i) {
      Some(ch) if ch >= '0' && ch <= '9' => {
        let digit = (ch.to_int() - 48).reinterpret_as_uint()
        if value > (4294967295U - digit) / 10U {
          return None
        }
        value = value * 10U + digit
        i += 1
      }
      _ => return None
    }
  }
  Some(value)
}

///|
fn normalize_second_text(s : String) -> String? {
  let sb = StringBuilder()
  let mut separator_seen = false
  for ch in s {
    if ch == '.' || ch == ',' {
      if separator_seen {
        return None
      }
      separator_seen = true
      sb.write_char('.')
    } else if ch >= '0' && ch <= '9' {
      sb.write_char(ch)
    } else {
      return None
    }
  }
  let out = sb.to_string()
  if out.length() == 0 || out == "." {
    return None
  }
  Some(out)
}

///|
fn parse_clock_time_ms(raw : String) -> UInt? {
  let parts : Array[String] = []
  for part in raw.split(":") {
    parts.push(part.trim().to_owned())
  }
  if parts.length() != 2 && parts.length() != 3 {
    return None
  }
  let (hour, minute, second_text) = if parts.length() == 3 {
    let hour = match parse_uint_text(parts[0]) {
      Some(v) => v
      None => return None
    }
    let minute = match parse_uint_text(parts[1]) {
      Some(v) => v
      None => return None
    }
    (hour, minute, parts[2])
  } else {
    let minute = match parse_uint_text(parts[0]) {
      Some(v) => v
      None => return None
    }
    (0U, minute, parts[1])
  }
  if minute >= 60U {
    return None
  }
  let second_norm = match normalize_second_text(second_text) {
    Some(v) => v
    None => return None
  }
  let second_ms = match @time.decimal_seconds_to_ms(second_norm) {
    Some(v) => v
    None => return None
  }
  if second_ms < 0L || second_ms >= 60000L {
    return None
  }
  let total = hour.to_int64() * 3600000L +
    minute.to_int64() * 60000L +
    second_ms
  if !@time.fits_position_ms(total) {
    return None
  }
  Some(total.to_uint())
}

///|
fn parse_delimited_time_ms(raw : String) -> UInt? {
  let s = raw.trim().to_owned()
  if s.length() == 0 {
    return None
  }
  if s.contains(":") {
    return parse_clock_time_ms(s)
  }
  match @time.decimal_seconds_to_ms(s) {
    Some(ms) =>
      if @time.fits_position_ms(ms) {
        Some(ms.to_uint())
      } else {
        None
      }
    None => None
  }
}

///|
fn looks_like_data_line(line : String) -> Bool {
  match split_delimited_line(line) {
    Some((time_text, text_raw)) =>
      match parse_delimited_time_ms(time_text) {
        Some(_) => text_raw.trim().length() > 0
        None => false
      }
    None => false
  }
}

///| 元信息
pub impl @adapter_api.DanmakuAdapter for DelimitedAdapter with fn info(
  self,
) -> @adapter_api.AdapterInfo {
  ignore(self)
  {
    id: DELIMITED_ADAPTER_ID,
    version: DELIMITED_ADAPTER_VERSION,
    platform: DELIMITED_PLATFORM,
    carrier: "delimited",
    format_version: None,
    source: None,
  }
}

///| 保守格式检测：排除 JSON/XML/ASS/二进制，要求前 50 条有效行占比 ≥ 60%。
pub impl @adapter_api.DanmakuAdapter for DelimitedAdapter with fn detect(
  self,
  bytes : Bytes,
) -> Bool {
  ignore(self)
  if bytes.length() == 0 || has_nul_byte(bytes) || has_binary_magic(bytes) {
    return false
  }
  let decoded : Result[String, Error] = try {
    Ok(@utf8.decode(bytes))
  } catch {
    _ => Err(Failure("invalid utf8"))
  }
  let raw_text = match decoded {
    Ok(text) => text
    Err(_) => return false
  }
  let text = strip_bom_text(raw_text)
  match first_non_space_char(text) {
    Some('{') | Some('[') | Some('<') => return false
    None => return false
    _ => ()
  }
  let mut total_checked = 0
  let mut valid_lines = 0
  for raw_line in text.split("\n") {
    if total_checked >= DELIMITED_DETECT_LINE_LIMIT {
      break
    }
    let line = raw_line.trim().to_owned()
    if line.length() == 0 || line.has_prefix("#") {
      continue
    }
    total_checked += 1
    if looks_like_data_line(line) {
      valid_lines += 1
    }
  }
  valid_lines >= 1 && valid_lines * 10 >= total_checked * 6
}

///| 导入：原始字节 → DanmakuBundle。
pub impl @adapter_api.DanmakuAdapter for DelimitedAdapter with fn import_bytes(
  self,
  bytes : Bytes,
  idp : &@identity.RecordIdProvider,
) -> @v3.DanmakuBundle raise {
  let raw_text = try @utf8.decode(bytes) catch {
    _ => raise @adapter_api.AdapterError::MalformedInput("delimited 输入不是 UTF-8")
  }
  let text = strip_bom_text(raw_text)
  let lines : Array[String] = []
  for raw_line in text.split("\n") {
    lines.push(raw_line.to_owned())
  }
  let losses : Array[@v3.FieldLoss] = []
  let entries : Array[DelimitedEntry] = []
  @progress.begin_import_batch(lines.length())
  let mut line_index = 0
  for raw_line in lines {
    @progress.report_advance()
    let current_index = line_index
    line_index += 1
    let line = raw_line.trim().to_owned()
    if line.length() == 0 || line.has_prefix("#") {
      continue
    }
    let (time_text, text_raw) = match split_delimited_line(line) {
      Some(v) => v
      None => {
        losses.push({
          field_path: "line:\{current_index}",
          reason: "缺少分隔符（Tab / | / ,），已跳过",
        })
        continue
      }
    }
    let position_ms = match parse_delimited_time_ms(time_text) {
      Some(v) => v
      None => {
        losses.push({
          field_path: "line:\{current_index}.time",
          reason: "时间字段无效或为负（\{time_text}），已跳过",
        })
        continue
      }
    }
    let content_text = text_raw.trim().to_owned()
    if content_text.length() == 0 {
      losses.push({
        field_path: "line:\{current_index}.text",
        reason: "文本为空，已跳过",
      })
      continue
    }
    entries.push({
      line_index: current_index,
      position_ms,
      text: content_text,
    })
  }
  @progress.finish_import_batch()
  if bytes.length() > 0 && entries.length() == 0 {
    raise @adapter_api.AdapterError::MalformedInput(
      "delimited 输入中没有可解析的时间/文本行",
    )
  }
  let records : Array[@v3.DanmakuRecord] = []
  let origins : Array[@v3.OriginRecord] = []
  let origin_metas : Array[@v3.OriginMeta] = []
  let links : Array[@v3.OriginLink] = []
  let semantic_fidelity = if losses.length() > 0 {
    @v3.FIDELITY_PARTIAL
  } else {
    @v3.FIDELITY_EXACT_SEMANTIC
  }
  let source_media : @v3.MediaIdentifier? = if self.media_id != "" {
    Some({ platform: DELIMITED_PLATFORM, media_id: self.media_id })
  } else {
    None
  }
  let origin_tracker = @identity.DigestOriginTracker::new()
  for entry in entries {
    let data : @v3.Danmaku = {
      time: Some({ position_ms: entry.position_ms, duration_ms: None }),
      author: None,
      classification: None,
      appearance: Some({
        placement: @v3.Placement::PLACEMENT_SCROLL_RTL,
        font: Some({
          size_px: None,
          color_argb: Some(0xFFFFFFFFU),
          opacity: None,
          bold: None,
          gradient: None,
        }),
      }),
      content: Some({ body: @v3.DanmakuContent_Body::Text(entry.text) }),
      send_time: None,
    }
    let record_id = idp.new_record_id()
    let content_digest = @digest.semantic_digest(data)
    let record : @v3.DanmakuRecord = {
      id: record_id,
      data: Some(data),
      content_digest: Some(content_digest),
    }
    let issues = @validation.validate_record(record)
    if issues.length() > 0 {
      raise @adapter_api.AdapterError::MalformedInput(
        "delimited 记录验证失败: \{issues[0].code}@\{issues[0].path}",
      )
    }
    records.push(record)
    let origin_id = @identity.origin_id_v1(
      DELIMITED_PLATFORM,
      media_id=self.media_id,
      danmaku_id=origin_tracker.next_fallback_danmaku_id(content_digest),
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
        platform: DELIMITED_PLATFORM,
        format: DELIMITED_FORMAT,
        source_media: source_media,
        adapter_id: DELIMITED_ADAPTER_ID,
        adapter_version: DELIMITED_ADAPTER_VERSION,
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
        extensions: [],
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
              entry.line_index.reinterpret_as_uint(),
            ),
          }),
          raw: None,
        },
      ],
    })
  }
  {
    records,
    origins,
    origin_links: links,
    attachments: [
      { sha256: Bytes::from_array(@crypto.sha256(bytes)), data: bytes },
    ],
    preservation: Some({
      field_losses: losses,
      note: Some("分隔文本仅携带时间与文本；位置固定滚动右→左、白色、无字号/发送时间"),
    }),
    weight_signals: [],
    relations: [],
    merge_groups: [],
    header: None,
    dedupe_report: None,
    origin_metas,
  }
}

///| 带可选配置导入：仅接受 AdapterImportOptions.media_id。
pub impl @adapter_api.DanmakuAdapter for DelimitedAdapter with fn import_bytes_with_config(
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
    Some(id) => DelimitedAdapter::with_media_id(id)
    None => self
  }
  @adapter_api.DanmakuAdapter::import_bytes(target, bytes, idp)
}

///| 统一流式接口：所有 adapter 都以 new_stream(self) 创建有状态会话。
pub impl @adapter_api.StreamParsable for DelimitedAdapter with fn new_stream(
  self,
) -> @adapter_api.ChunkAccumulatingStream {
  @adapter_api.ChunkAccumulatingStream::new(self)
}
