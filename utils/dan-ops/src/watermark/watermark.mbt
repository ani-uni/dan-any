///|
const PAYLOAD_VERSION : Int32 = 1

///|
const PAYLOAD_BODY_BYTES : Int32 = 13

///|
const PAYLOAD_MAC_BYTES : Int32 = 5

///|
const PAYLOAD_BYTES : Int32 = 18

///|
const PAYLOAD_ZERO_WIDTH_LENGTH : Int32 = 72

///|
let zero_width_chars : Array[Char] = [
  '\u{200B}', '\u{200C}', '\u{200D}', '\u{2060}',
]

///|
let frame_chars : Array[Int32] = [0, 3, 0, 1]

///|
pub(all) struct DecodedWatermark {
  valid : Bool
  reason : String
  deployment_tag : String
  resource_hash : String
  resource_matched : Bool?
  timestamp_minutes : UInt32
}

///|
fn is_zero_width(c : Char) -> Bool {
  c == '\u{200B}' || c == '\u{200C}' || c == '\u{200D}' || c == '\u{2060}'
}

///|
fn zero_width_index(c : Char) -> Int32? {
  for i in 0..<zero_width_chars.length() {
    if zero_width_chars[i] == c {
      return Some(i)
    }
  }
  None
}

///|
fn utf8_bytes(s : String) -> Bytes {
  @utf8.encode(s)
}

///|
pub fn hmac_sha256(key : Bytes, msg : Bytes) -> Bytes {
  let block_size = 64
  let key_bytes = if key.length() > block_size {
    Bytes::from_array(@crypto.sha256(key))
  } else {
    key
  }
  let key_arr = key_bytes.to_array()
  let inner : Array[Byte] = Array(capacity=block_size + msg.length())
  let outer : Array[Byte] = Array(capacity=block_size + 32)
  for i in 0..<block_size {
    let k = if i < key_arr.length() { key_arr[i].to_int() } else { 0 }
    inner.push((k ^ 0x36).to_byte())
    outer.push((k ^ 0x5C).to_byte())
  }
  for b in msg {
    inner.push(b)
  }
  let inner_hash = @crypto.sha256(Bytes::from_array(inner))
  for b in inner_hash {
    outer.push(b)
  }
  Bytes::from_array(@crypto.sha256(Bytes::from_array(outer)))
}

///|
fn hmac_prefix(key : String, message : String, len : Int32) -> Bytes {
  let mac = hmac_sha256(utf8_bytes(key), utf8_bytes(message))
  Bytes::from_array(mac.to_array()[0:len])
}

///|
fn bytes_hex(bytes : Bytes) -> String {
  @crypto.bytes_to_hex_string(bytes)
}

///|
fn bytes_hex_slice(bytes : Bytes, start : Int32, end : Int32) -> String {
  bytes_hex(Bytes::from_array(bytes.to_array()[start:end]))
}

///|
fn encode_zero_width(bytes : Bytes) -> String {
  let sb = StringBuilder()
  for index in frame_chars {
    sb.write_char(zero_width_chars[index])
  }
  for byte in bytes {
    let b = byte.to_int()
    sb.write_char(zero_width_chars[(b >> 6) & 0x03])
    sb.write_char(zero_width_chars[(b >> 4) & 0x03])
    sb.write_char(zero_width_chars[(b >> 2) & 0x03])
    sb.write_char(zero_width_chars[b & 0x03])
  }
  sb.to_string()
}

///|
fn decode_zero_width_at(chars : Array[Char], start : Int32) -> Array[Byte]? {
  let out : Array[Byte] = []
  let mut i = 0
  while i < PAYLOAD_ZERO_WIDTH_LENGTH {
    let mut byte = 0
    for _ in 0..<4 {
      let idx = zero_width_index(chars[start + i])
      match idx {
        Some(v) => byte = (byte << 2) | v
        None => return None
      }
      i += 1
    }
    out.push(byte.to_byte())
  }
  Some(out)
}

///|
fn find_frame(chars : Array[Char], start : Int32) -> Int32? {
  let n = chars.length()
  let mut i = start
  while i + 3 < n {
    if chars[i] == zero_width_chars[0] &&
      chars[i + 1] == zero_width_chars[3] &&
      chars[i + 2] == zero_width_chars[0] &&
      chars[i + 3] == zero_width_chars[1] {
      return Some(i)
    }
    i += 1
  }
  None
}

///|
fn read_u32_be(bytes : Bytes, offset : Int32) -> UInt32 {
  (bytes[offset].to_uint() << 24) |
  (bytes[offset + 1].to_uint() << 16) |
  (bytes[offset + 2].to_uint() << 8) |
  bytes[offset + 3].to_uint()
}

///|
fn timestamp_minutes_of(timestamp_ms : Int64) -> UInt32 {
  let mut minutes = timestamp_ms / 60000L
  if timestamp_ms < 0L && timestamp_ms % 60000L != 0L {
    minutes -= 1L
  }
  minutes.to_uint()
}

///|
pub fn sanitize_watermark_text(raw : String) -> String {
  let sb = StringBuilder()
  for c in raw {
    if is_zero_width(c) {
      continue
    }
    let cp = c.to_int()
    if (cp >= 0 && cp <= 0x1F) || cp == 0x7F {
      sb.write_char(' ')
    } else {
      sb.write_char(c)
    }
  }
  sb.to_string().trim().to_owned()
}

///|
pub fn strip_zero_width(text : String) -> String {
  let sb = StringBuilder()
  for c in text {
    if !is_zero_width(c) {
      sb.write_char(c)
    }
  }
  sb.to_string()
}

///|
pub fn build_trace_payload(
  secret : String,
  resource_key : String,
  timestamp_ms : Int64,
  nonce_hi : Byte,
  nonce_lo : Byte,
) -> String {
  if secret.length() == 0 {
    return ""
  }
  let deployment = hmac_prefix(secret, "danmu-watermark:deployment", 2)
  let resource = hmac_prefix(
    secret,
    "danmu-watermark:resource:\{resource_key}",
    4,
  )
  let minutes = timestamp_minutes_of(timestamp_ms)
  let body : Array[Byte] = Array(capacity=PAYLOAD_BYTES)
  body.push(PAYLOAD_VERSION.to_byte())
  for b in deployment {
    body.push(b)
  }
  for shift in [24, 16, 8, 0] {
    body.push(((minutes >> shift) & 0xFFU).to_byte())
  }
  for b in resource {
    body.push(b)
  }
  body.push(nonce_hi)
  body.push(nonce_lo)
  let body_bytes = Bytes::from_array(body)
  let mac = hmac_prefix(
    secret,
    "danmu-watermark:mac:\{bytes_hex(body_bytes)}",
    PAYLOAD_MAC_BYTES,
  )
  for b in mac {
    body.push(b)
  }
  encode_zero_width(Bytes::from_array(body))
}

///|
fn next_xorshift(state : UInt32) -> UInt32 {
  let mut s = state
  s = s ^ (s << 13)
  s = s ^ (s >> 17)
  s = s ^ (s << 5)
  s
}

///|
pub fn obfuscate_visible_text(text : String, seed : UInt32) -> (String, UInt32) {
  let chars = text.to_array()
  let sb = StringBuilder()
  let mut state = if seed == 0U { 0x9E3779B9U } else { seed }
  for i in 0..<chars.length() {
    sb.write_char(chars[i])
    if i != chars.length() - 1 {
      state = next_xorshift(state)
      let r = state.to_double() / 4294967296.0
      let idx = (r * 4.0).to_int()
      sb.write_char(zero_width_chars[idx])
    }
  }
  (sb.to_string(), state)
}

///|
pub fn create_schedule(
  max_time_ms : UInt32,
  interval_sec : Int32,
  first_sec : Int32,
  max_watermarks : Int32,
  seed : UInt32,
) -> (Array[UInt32], UInt32) {
  let targets : Array[UInt32] = []
  let mut state = if seed == 0U { 0x9E3779B9U } else { seed }
  if max_watermarks <= 0 {
    return (targets, state)
  }
  let first_ms = if first_sec < 0 {
    0.0
  } else {
    first_sec.to_double() * 1000.0
  }
  let interval_ms = if interval_sec < 0 {
    0.0
  } else {
    interval_sec.to_double() * 1000.0
  }
  let max_ms = max_time_ms.to_double()
  targets.push(first_ms.to_uint())
  let mut target = first_ms
  while target + interval_ms <= max_ms && targets.length() < max_watermarks {
    state = next_xorshift(state)
    let r = state.to_double() / 4294967296.0
    let jitter = (r * 0.4 - 0.2) * interval_ms
    target = target + interval_ms + jitter
    if target < first_ms || target > max_ms {
      break
    }
    targets.push(target.to_uint())
  }
  (targets, state)
}

///|
pub fn decode_watermark(
  text : String,
  secret : String,
  expected_resource_key~ : String? = None,
) -> DecodedWatermark {
  let key = secret.trim().to_owned()
  if key.length() == 0 {
    return {
      valid: false,
      reason: "missing-secret",
      deployment_tag: "",
      resource_hash: "",
      resource_matched: None,
      timestamp_minutes: 0U,
    }
  }
  let chars = text.to_array()
  let mut cursor = 0
  let mut saw_invalid_signature = false
  while cursor < chars.length() {
    let idx = match find_frame(chars, cursor) {
      Some(i) => i
      None => break
    }
    let payload_start = idx + 4
    if payload_start + PAYLOAD_ZERO_WIDTH_LENGTH > chars.length() {
      cursor = idx + 4
      continue
    }
    let decoded = match decode_zero_width_at(chars, payload_start) {
      Some(bytes) => bytes
      None => {
        cursor = idx + 4
        continue
      }
    }
    if decoded.length() != PAYLOAD_BYTES ||
      decoded[0].to_int() != PAYLOAD_VERSION {
      cursor = idx + 4
      continue
    }
    let body = Bytes::from_array(decoded[0:PAYLOAD_BODY_BYTES])
    let supplied_mac = Bytes::from_array(
      decoded[PAYLOAD_BODY_BYTES:PAYLOAD_BYTES],
    )
    let expected_mac = hmac_prefix(
      key,
      "danmu-watermark:mac:\{bytes_hex(body)}",
      PAYLOAD_MAC_BYTES,
    )
    if supplied_mac != expected_mac {
      saw_invalid_signature = true
      cursor = idx + 4
      continue
    }
    let timestamp_minutes = read_u32_be(body, 3)
    let resource_hash = bytes_hex_slice(body, 7, 11)
    let resource_matched = match expected_resource_key {
      Some(rk) => {
        let expected = hmac_prefix(key, "danmu-watermark:resource:\{rk}", 4)
        Some(resource_hash == bytes_hex(expected))
      }
      None => None
    }
    return {
      valid: true,
      reason: "",
      deployment_tag: bytes_hex_slice(body, 1, 3),
      resource_hash,
      resource_matched,
      timestamp_minutes,
    }
  }
  {
    valid: false,
    reason: if saw_invalid_signature {
      "invalid-signature"
    } else {
      "signature-not-found"
    },
    deployment_tag: "",
    resource_hash: "",
    resource_matched: None,
    timestamp_minutes: 0U,
  }
}

///|
pub fn inject_into_text(
  original : String,
  visible_obfuscated : String,
  payload : String,
  prefix : Bool,
) -> String {
  if prefix {
    "\{visible_obfuscated}\{payload} \{original}"
  } else {
    "\{original} \{visible_obfuscated}\{payload}"
  }
}
