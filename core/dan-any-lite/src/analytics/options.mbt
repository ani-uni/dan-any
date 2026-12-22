// Lite-native analytics options, numeric/bounds helpers, calendar-date conversion,
// and compact JSON writers. No protobuf dependencies.

///| Unified placement filter values: 1=scroll_rtl, 2=scroll_ltr, 3=top, 4=bottom.
pub(all) struct LiteStatsFilter {
  mut min_position_ms : UInt?
  mut max_position_ms : UInt?
  mut min_send_time_sec : Int64?
  mut max_send_time_sec : Int64?
  mut placements : Array[Int]
}

///|
pub fn LiteStatsFilter::default() -> LiteStatsFilter {
  {
    min_position_ms: None,
    max_position_ms: None,
    min_send_time_sec: None,
    max_send_time_sec: None,
    placements: [],
  }
}

///| Options shared by all five Lite analytics methods.
///| `granularity_ms = 0` selects auto granularity; `parse_error` carries a
///| validation error from malformed option values to the report functions.
pub(all) struct LiteAnalyticsOptions {
  mut filter : LiteStatsFilter
  mut granularity_ms : UInt
  mut video_duration_ms : UInt?
  mut max_buckets : UInt
  mut target_buckets : UInt
  mut top_n : UInt
  mut min_count : UInt
  mut start_date : String?
  mut end_date : String?
  mut tz_offset_seconds : Int
  mut parse_error : String?
}

///|
pub fn LiteAnalyticsOptions::default() -> LiteAnalyticsOptions {
  {
    filter: LiteStatsFilter::default(),
    granularity_ms: 1000U,
    video_duration_ms: None,
    max_buckets: 1000000U,
    target_buckets: 400U,
    top_n: 10U,
    min_count: 1U,
    start_date: None,
    end_date: None,
    tz_offset_seconds: 0,
    parse_error: None,
  }
}

fn option_raw_val(bytes : Bytes, start : Int, end : Int) -> String {
  @model.decode_utf8_lossy(bytes, start, end)
}

fn parse_strict_i64(s : String) -> Int64? {
  let b = @utf8.encode(s)
  let n = b.length()
  let mut i = 0
  while i < n && (b[i] == b' ' || b[i] == b'\t') {
    i += 1
  }
  let mut end = n
  while end > i && (b[end - 1] == b' ' || b[end - 1] == b'\t') {
    end -= 1
  }
  if i >= end {
    return None
  }
  let mut neg = false
  if b[i] == b'-' {
    neg = true
    i += 1
  } else if b[i] == b'+' {
    i += 1
  }
  if i >= end {
    return None
  }
  let mut acc = 0L
  let max_pos = 9223372036854775807L
  while i < end {
    let c = b[i].to_int()
    if c < 48 || c > 57 {
      return None
    }
    let digit = (c - 48).to_int64()
    let limit = (max_pos - digit) / 10L
    if acc > limit {
      return None
    }
    acc = acc * 10L + digit
    i += 1
  }
  Some(if neg { -acc } else { acc })
}

fn parse_strict_u32(s : String) -> UInt? {
  match parse_strict_i64(s) {
    Some(v) if v >= 0L && v <= 4294967295L => Some(v.to_uint())
    _ => None
  }
}

fn split_comma_list(raw : String) -> Array[String] {
  let out : Array[String] = []
  let chars = raw.to_array()
  let n = chars.length()
  let sb = StringBuilder()
  for i in 0..<=n {
    if i == n || chars[i] == ',' {
      let item = sb.to_string().trim().to_owned()
      if item.length() > 0 {
        out.push(item)
      }
      sb.reset()
    } else {
      sb.write_char(chars[i])
    }
  }
  out
}

fn strip_analytics_prefix(key : String) -> String {
  if key.has_prefix("analytics.") {
    key[10:].to_owned()
  } else if key.has_prefix("filter.") {
    key[7:].to_owned()
  } else {
    key
  }
}

///| Parse `key=value\n` bytes into Lite analytics options.
///| Accepts optional `analytics.` and `filter.` key prefixes and CRLF lines.
pub fn parse_analytics_options(bytes : Bytes) -> LiteAnalyticsOptions {
  let o = LiteAnalyticsOptions::default()
  let n = bytes.length()
  if n == 0 {
    return o
  }
  let mut ls = 0
  for i in 0..<=n {
    if i == n || bytes[i] == b'\n' {
      let mut le = i
      if le > ls && bytes[le - 1] == b'\r' {
        le -= 1
      }
      if le > ls {
        let mut eq = -1
        for k in ls..<le {
          if bytes[k] == b'=' {
            eq = k
            break
          }
        }
        if eq > ls {
          let key = strip_analytics_prefix(strip_analytics_prefix(
            @model.decode_utf8_lossy(bytes, ls, eq).trim().to_owned(),
          ))
          let val = option_raw_val(bytes, eq + 1, le)
          let trimmed = val.trim().to_owned()
          match key {
            "min_position_ms" => match parse_strict_u32(trimmed) {
              Some(v) => o.filter.min_position_ms = Some(v)
              None => o.parse_error = Some("INVALID_FILTER")
            }
            "max_position_ms" => match parse_strict_u32(trimmed) {
              Some(v) => o.filter.max_position_ms = Some(v)
              None => o.parse_error = Some("INVALID_FILTER")
            }
            "min_send_time_sec" => match parse_strict_i64(trimmed) {
              Some(v) => o.filter.min_send_time_sec = Some(v)
              None => o.parse_error = Some("INVALID_FILTER")
            }
            "max_send_time_sec" => match parse_strict_i64(trimmed) {
              Some(v) => o.filter.max_send_time_sec = Some(v)
              None => o.parse_error = Some("INVALID_FILTER")
            }
            "placements" => {
              let arr : Array[Int] = []
              let mut ok = true
              for item in split_comma_list(trimmed) {
                match parse_strict_i64(item) {
                  Some(v) if v >= 1L && v <= 4L => arr.push(v.to_int())
                  _ => ok = false
                }
              }
              if ok {
                o.filter.placements = arr
              } else {
                o.parse_error = Some("INVALID_FILTER")
              }
            }
            "granularity_ms" => match parse_strict_u32(trimmed) {
              Some(v) => o.granularity_ms = v
              None => o.parse_error = Some("INVALID_OPTION")
            }
            "video_duration_ms" => match parse_strict_u32(trimmed) {
              Some(v) => o.video_duration_ms = Some(v)
              None => o.parse_error = Some("INVALID_OPTION")
            }
            "max_buckets" => match parse_strict_u32(trimmed) {
              Some(v) => o.max_buckets = v
              None => o.parse_error = Some("INVALID_OPTION")
            }
            "target_buckets" => match parse_strict_u32(trimmed) {
              Some(v) => o.target_buckets = v
              None => o.parse_error = Some("INVALID_OPTION")
            }
            "top_n" => match parse_strict_u32(trimmed) {
              Some(v) => o.top_n = v
              None => o.parse_error = Some("INVALID_TOP_N")
            }
            "min_count" => match parse_strict_u32(trimmed) {
              Some(v) => o.min_count = v
              None => o.parse_error = Some("INVALID_MIN_COUNT")
            }
            "start_date" => o.start_date = if trimmed.length() == 0 { None } else { Some(trimmed) }
            "end_date" => o.end_date = if trimmed.length() == 0 { None } else { Some(trimmed) }
            "tz_offset_seconds" => match parse_strict_i64(trimmed) {
              Some(v) if v >= -2147483648L && v <= 2147483647L =>
                o.tz_offset_seconds = v.to_int()
              _ => o.parse_error = Some("INVALID_OPTION")
            }
            _ => ()
          }
        }
      }
      ls = i + 1
    }
  }
  o
}

///| Auto granularity: duration == 0 -> 1ms, else ceil(duration / effective_target).
///| Mirrors `internal/bounds::resolve_auto_granularity`.
pub fn resolve_auto_granularity(duration : Int64, target_buckets : Int64) -> Int64 {
  let target = if target_buckets == 0L { 400L } else { target_buckets }
  if duration == 0L {
    1L
  } else {
    (duration + target - 1L) / target
  }
}

///| Bucket count: duration / granularity + 1, bounded by max_buckets and Int32::MAX.
///| Mirrors `internal/bounds::heatmap_bucket_count`.
pub fn heatmap_bucket_count(
  duration : Int64,
  granularity : Int64,
  max_buckets : Int64,
) -> Int64? {
  let count = duration / granularity + 1L
  if count > max_buckets || count > 2147483647L {
    None
  } else {
    Some(count)
  }
}

///| Days from civil date (Howard Hinnant's days_from_civil algorithm).
fn days_from_civil(year : Int64, month : Int64, day : Int64) -> Int64 {
  let y = if month <= 2L { year - 1L } else { year }
  let era = (if y >= 0L { y } else { y - 399L }) / 400L
  let yoe = y - era * 400L
  let mp = if month > 2L { month - 3L } else { month + 9L }
  let doy = (153L * mp + 2L) / 5L + day - 1L
  let doe = yoe * 365L + yoe / 4L - yoe / 100L + doy
  era * 146097L + doe - 719468L
}

///| Civil date from unix day (Howard Hinnant's civil_from_days algorithm).
fn civil_from_days(day : Int64) -> (Int64, Int64, Int64) {
  let z = day + 719468L
  let era = (if z >= 0L { z } else { z - 146096L }) / 146097L
  let doe = z - era * 146097L
  let yoe = (doe - doe / 1460L + doe / 36524L - doe / 146096L) / 365L
  let y = yoe + era * 400L
  let doy = doe - (365L * yoe + yoe / 4L - yoe / 100L)
  let mp = (5L * doy + 2L) / 153L
  let d = doy - (153L * mp + 2L) / 5L + 1L
  let m = if mp < 10L { mp + 3L } else { mp - 9L }
  (if m <= 2L { y + 1L } else { y }, m, d)
}

fn is_leap_year(y : Int64) -> Bool {
  (y % 4L == 0L && y % 100L != 0L) || y % 400L == 0L
}

fn days_in_month(y : Int64, m : Int64) -> Int64 {
  match m {
    1L | 3L | 5L | 7L | 8L | 10L | 12L => 31L
    4L | 6L | 9L | 11L => 30L
    2L => if is_leap_year(y) { 29L } else { 28L }
    _ => 0L
  }
}

fn all_ascii_digits(s : String, start : Int, end : Int) -> Bool {
  let b = @utf8.encode(s)
  if end > b.length() || start < 0 || start > end {
    return false
  }
  for i in start..<end {
    if b[i] < b'0' || b[i] > b'9' {
      return false
    }
  }
  true
}

fn parse_date(s : String) -> Int64? {
  if s.length() != 10 || s[4] != '-' || s[7] != '-' {
    return None
  }
  if !all_ascii_digits(s, 0, 4) || !all_ascii_digits(s, 5, 7) ||
    !all_ascii_digits(s, 8, 10) {
    return None
  }
  let y = @model.parse_i64_str(s[:4].to_owned())
  let m = @model.parse_i64_str(s[5:7].to_owned())
  let d = @model.parse_i64_str(s[8:10].to_owned())
  if m < 1L || m > 12L || d < 1L || d > days_in_month(y, m) {
    return None
  }
  Some(days_from_civil(y, m, d))
}

fn write_padded_number(buf : Buffer, val : Int64, width : Int) -> Unit {
  let tmp : FixedArray[Byte] = FixedArray::make(24, b'0')
  let mut v = val
  let mut neg = false
  if v < 0L {
    neg = true
    v = -v
  }
  let mut pos = 24
  while v > 0L {
    pos -= 1
    tmp[pos] = (48 + (v % 10L).to_int()).to_byte()
    v = v / 10L
  }
  let digit_len = 24 - pos
  for _ in digit_len..<width {
    buf.write_byte(b'0')
  }
  if neg {
    buf.write_byte(b'-')
  }
  for i in pos..<24 {
    buf.write_byte(tmp[i])
  }
}

fn format_date(day : Int64) -> String {
  let (y, m, d) = civil_from_days(day)
  let buf = Buffer(capacity=12)
  write_padded_number(buf, y, 4)
  buf.write_byte(b'-')
  write_padded_number(buf, m, 2)
  buf.write_byte(b'-')
  write_padded_number(buf, d, 2)
  @model.decode_utf8_lossy(buf.to_bytes(), 0, buf.to_bytes().length())
}

fn floor_div(a : Int64, b : Int64) -> Int64 {
  if a >= 0L {
    a / b
  } else {
    (a - b + 1L) / b
  }
}

fn write_json_i64(buf : Buffer, v : Int64) -> Unit {
  if v < 0L {
    buf.write_byte(b'-')
    @model.write_u64_ascii(buf, (-v).reinterpret_as_uint64())
  } else {
    @model.write_u64_ascii(buf, v.reinterpret_as_uint64())
  }
}

fn write_json_str(buf : Buffer, s : String) -> Unit {
  @model.write_json_escaped(buf, s)
}

fn count_to_u64(count : UInt) -> UInt64 {
  count.to_uint64()
}
