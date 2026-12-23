pub(all) struct AlignItem {
  position_ms : UInt
  text : String
}

pub(all) struct AlignParams {
  min_match_ratio : Double
  min_effective_ratio : Double
  min_consensus_ratio : Double
  offset_threshold_ms : Int
  bucket_ms : Int
}

pub fn AlignParams::default() -> AlignParams {
  {
    min_match_ratio: 0.8,
    min_effective_ratio: 0.05,
    min_consensus_ratio: 0.15,
    offset_threshold_ms: 1000,
    bucket_ms: 1000,
  }
}

pub(all) struct OffsetEstimate {
  estimated_offset_ms : Int
  votes : Int
  match_count : Int
  match_ratio : Double
  effective_ratio : Double
  consensus_ratio : Double
  should_apply : Bool
}

fn is_align_space(c : Char) -> Bool {
  c == ' ' ||
  c == '\t' ||
  c == '\n' ||
  c == '\r' ||
  c == '\u{000B}' ||
  c == '\u{000C}' ||
  c == '\u{00A0}' ||
  c == '\u{2028}' ||
  c == '\u{2029}' ||
  c == '\u{FEFF}' ||
  c.is_whitespace()
}

fn is_align_punctuation(c : Char) -> Bool {
  match c {
    '.' | ',' | '!' | '?' | '"' | '\'' | '(' | ')' | '{' | '}' | '[' | ']' |
    '<' | '>' | ';' | ':' | '~' | '，' | '。' | '！' | '？' | '、' | '（' | '）' |
    '【' | '】' | '《' | '》' | '；' | '：' | '～' => true
    _ => false
  }
}

fn ascii_lower_char(c : Char) -> Char {
  if c >= 'A' && c <= 'Z' {
    (c.to_int() + 32).unsafe_to_char()
  } else {
    c
  }
}

pub fn normalize_align_text(text : String) -> String {
  let sb = StringBuilder()
  for c in text.to_array() {
    if is_align_space(c) || is_align_punctuation(c) {
      continue
    }
    sb.write_char(ascii_lower_char(c))
  }
  sb.to_string()
}

fn bucket_offset(diff_ms : Int64, bucket_ms : Int) -> Int {
  let unit = if bucket_ms <= 0 { 1 } else { bucket_ms }
  let scaled = diff_ms.to_double() / unit.to_double()
  let rounded = (scaled + 0.5).floor().to_int64() * unit.to_int64()
  rounded.to_int()
}

fn abs_int(v : Int) -> Int {
  if v < 0 {
    -v
  } else {
    v
  }
}

fn empty_estimate() -> OffsetEstimate {
  {
    estimated_offset_ms: 0,
    votes: 0,
    match_count: 0,
    match_ratio: 0.0,
    effective_ratio: 0.0,
    consensus_ratio: 0.0,
    should_apply: false,
  }
}

pub fn estimate_offset(
  ref_items : Array[AlignItem],
  target_items : Array[AlignItem],
  params : AlignParams,
) -> OffsetEstimate {
  if ref_items.length() == 0 || target_items.length() == 0 {
    return empty_estimate()
  }
  let ref_map : Map[String, Int] = Map([])
  for item in ref_items {
    let key = normalize_align_text(item.text)
    if key.length() > 0 {
      match ref_map.get(key) {
        None => ref_map[key] = item.position_ms.reinterpret_as_int()
        Some(prev) =>
          if item.position_ms < prev.reinterpret_as_uint() {
            ref_map[key] = item.position_ms.reinterpret_as_int()
          }
      }
    }
  }
  let counts : Map[Int, Int] = Map([])
  let order : Array[Int] = []
  let mut match_count = 0
  for item in target_items {
    let key = normalize_align_text(item.text)
    match ref_map.get(key) {
      Some(ref_raw) => {
        let ref_time = ref_raw.reinterpret_as_uint()
        match_count += 1
        let diff = item.position_ms.to_int64() - ref_time.to_int64()
        let offset = bucket_offset(diff, params.bucket_ms)
        let cur = match counts.get(offset) {
          Some(v) => v
          None => 0
        }
        if cur == 0 {
          order.push(offset)
        }
        counts[offset] = cur + 1
      }
      None => ()
    }
  }
  let mut best_offset = 0
  let mut max_count = 0
  for offset in order {
    let count = match counts.get(offset) {
      Some(v) => v
      None => 0
    }
    if count > max_count {
      max_count = count
      best_offset = offset
    }
  }
  let min_count = if ref_items.length() < target_items.length() {
    ref_items.length()
  } else {
    target_items.length()
  }
  let match_ratio = match_count.to_double() / min_count.to_double()
  let effective_ratio = max_count.to_double() / min_count.to_double()
  let consensus_ratio = if match_count > 0 {
    max_count.to_double() / match_count.to_double()
  } else {
    0.0
  }
  let should_apply = match_ratio >= params.min_match_ratio &&
    effective_ratio >= params.min_effective_ratio &&
    consensus_ratio >= params.min_consensus_ratio &&
    abs_int(best_offset) >= params.offset_threshold_ms
  {
    estimated_offset_ms: best_offset,
    votes: max_count,
    match_count,
    match_ratio,
    effective_ratio,
    consensus_ratio,
    should_apply,
  }
}
