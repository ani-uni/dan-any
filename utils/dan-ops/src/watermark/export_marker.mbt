///|
const MARKER_MAGIC : String = "DANANY"

///|
const MARKER_SCHEMA_VERSION : String = "1"

///|
const MARKER_SEGMENT_COUNT : Int = 7

///|
const MARKER_CHECK_LENGTH : Int = 8

///|
const MARKER_CHECK_BYTES : Int = 4

///|
const MARKER_UNKNOWN : String = "unknown"

///|
const MARKER_HEX_DIGITS : String = "0123456789abcdef"

///|
#derive(Eq, Debug)
pub(all) struct ExportMarkerInfo {
  schema_ver : Int
  client_ver : String
  mode : String
  transformer : String
  sources : Array[String]
  raw : String
}

///|
pub(all) enum ExportMarkerDecode {
  NotMarker
  Valid(ExportMarkerInfo)
  Corrupted(String)
}

///|
fn is_marker_token_char(c : Char) -> Bool {
  (c >= 'A' && c <= 'Z') ||
  (c >= 'a' && c <= 'z') ||
  (c >= '0' && c <= '9') ||
  c == '.' ||
  c == '_' ||
  c == '+' ||
  c == '-'
}

///|
fn is_marker_hex_char(c : Char) -> Bool {
  (c >= '0' && c <= '9') || (c >= 'a' && c <= 'f')
}

///|
fn is_marker_token(token : String) -> Bool {
  if token.is_empty() {
    return false
  }
  token.iter().all(is_marker_token_char)
}

///|
fn sanitize_marker_token(raw : String) -> String {
  let sb = StringBuilder()
  for c in raw {
    if is_marker_token_char(c) {
      sb.write_char(c)
    } else {
      sb.write_char('-')
    }
  }
  let token = sb.to_string()
  if token.is_empty() {
    MARKER_UNKNOWN
  } else {
    token
  }
}

///|
/// MoonBit 的内置 String 序按长度优先，这里要求字典序（逐字节），故显式比较。
fn marker_token_compare(a : String, b : String) -> Int32 {
  let ca = a.to_array()
  let cb = b.to_array()
  let n = if ca.length() < cb.length() { ca.length() } else { cb.length() }
  for i in 0..<n {
    let x = ca[i].to_int()
    let y = cb[i].to_int()
    if x < y {
      return -1
    }
    if x > y {
      return 1
    }
  }
  if ca.length() < cb.length() {
    -1
  } else if ca.length() > cb.length() {
    1
  } else {
    0
  }
}

///|
fn marker_sources_token(sources : Array[String]) -> String {
  let tokens : Array[String] = []
  for s in sources {
    let token = sanitize_marker_token(s)
    if !tokens.contains(token) {
      tokens.push(token)
    }
  }
  tokens.sort_by(marker_token_compare)
  if tokens.length() == 0 {
    MARKER_UNKNOWN
  } else {
    tokens.join("+")
  }
}

///|
fn marker_check_hex(prefix : String) -> String {
  let digest = @crypto.sha256(@utf8.encode(prefix))
  let sb = StringBuilder()
  for i in 0..<MARKER_CHECK_BYTES {
    let v = digest[i].to_int()
    sb.write_char(MARKER_HEX_DIGITS.get_char(v >> 4).unwrap())
    sb.write_char(MARKER_HEX_DIGITS.get_char(v & 0xF).unwrap())
  }
  sb.to_string()
}

///|
pub fn encode_export_marker(
  client_ver : String,
  mode : String,
  transformer_slug : String,
  sources : Array[String],
) -> String {
  let prefix = "\{MARKER_MAGIC}|\{MARKER_SCHEMA_VERSION}|\{sanitize_marker_token(client_ver)}|\{sanitize_marker_token(mode)}|\{sanitize_marker_token(transformer_slug)}|\{marker_sources_token(sources)}"
  "\{prefix}|\{marker_check_hex(prefix)}"
}

///|
fn decode_marker_sources(token : String) -> Array[String]? {
  if token == MARKER_UNKNOWN {
    return Some([])
  }
  if !is_marker_token(token) {
    return None
  }
  let sources : Array[String] = []
  for part in token.split("+") {
    let source = part.to_owned()
    if !is_marker_token(source) {
      return None
    }
    sources.push(source)
  }
  Some(sources)
}

///|
pub fn decode_export_marker(text : String) -> ExportMarkerDecode {
  let trimmed = text.trim().to_owned()
  if !trimmed.has_prefix("\{MARKER_MAGIC}|") {
    return NotMarker
  }
  let segments : Array[String] = []
  for part in trimmed.split("|") {
    segments.push(part.to_owned())
  }
  let corrupted = fn() -> ExportMarkerDecode {
    Corrupted(trimmed)
  }
  if segments.length() != MARKER_SEGMENT_COUNT ||
    segments[0] != MARKER_MAGIC ||
    segments[1] != MARKER_SCHEMA_VERSION ||
    !is_marker_token(segments[2]) ||
    !is_marker_token(segments[3]) ||
    !is_marker_token(segments[4]) {
    return corrupted()
  }
  let sources = match decode_marker_sources(segments[5]) {
    Some(s) => s
    None => return corrupted()
  }
  let check = segments[6]
  if check.length() != MARKER_CHECK_LENGTH ||
    !check.iter().all(is_marker_hex_char) {
    return corrupted()
  }
  let prefix = segments[0:MARKER_SEGMENT_COUNT - 1].join("|")
  if marker_check_hex(prefix) != check {
    return corrupted()
  }
  Valid({
    schema_ver: 1,
    client_ver: segments[2],
    mode: segments[3],
    transformer: segments[4],
    sources,
    raw: trimmed,
  })
}
