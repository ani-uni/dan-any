// Lite-native daily heatmap: local calendar day from send_time + tz_offset_seconds.
// Outputs a dense day sequence (including zero-count days) in YYYY-MM-DD form.

fn write_daily_report(
  total : UInt,
  filtered : UInt,
  without_send_time : UInt,
  tz_offset_seconds : Int,
  days : Array[(String, UInt)],
) -> String {
  let buf = Buffer(capacity=256)
  write_count_header(buf, total, filtered)
  buf.write_string_utf8(",\"records_without_send_time\":")
  @model.write_u64_ascii(buf, without_send_time.to_uint64())
  buf.write_string_utf8(",\"tz_offset_seconds\":")
  write_json_i64(buf, tz_offset_seconds.to_int64())
  buf.write_string_utf8(",\"days\":[")
  for i in 0..<days.length() {
    if i > 0 {
      buf.write_byte(b',')
    }
    buf.write_string_utf8("{\"date\":")
    write_json_str(buf, days[i].0)
    buf.write_string_utf8(",\"count\":")
    @model.write_u64_ascii(buf, days[i].1.to_uint64())
    buf.write_byte(b'}')
  }
  buf.write_byte(b']')
  write_algorithm_tail(buf)
  buf.write_byte(b'}')
  @model.decode_utf8_lossy(buf.to_bytes(), 0, buf.to_bytes().length())
}

///| Daily heatmap by local calendar day.
///| `start_date`/`end_date` are inclusive `YYYY-MM-DD` bounds; omitted bounds
///| come from the min/max day of valid records. `tz_offset_seconds` shifts
///| `send_time` (in seconds) before civil-from-days conversion (default 0 = UTC).
///| JSON: `{"total_records":...,"filtered_records":...,"records_without_send_time":...,
///| "tz_offset_seconds":...,"days":[{"date":"YYYY-MM-DD","count":...},...],
///| "algorithm_id":...,"algorithm_version":...}`.
pub fn daily_heatmap_lite_json(
  records : Array[@model.LiteRecord],
  opts : LiteAnalyticsOptions,
) -> Result[String, String] {
  match validate_options(opts) {
    Err(e) => return Err(e)
    Ok(_) => ()
  }
  let explicit_start = match opts.start_date {
    Some(s) => match parse_date(s) {
      Some(day) => Some(day)
      None => return Err("INVALID_DATE")
    }
    None => None
  }
  let explicit_end = match opts.end_date {
    Some(s) => match parse_date(s) {
      Some(day) => Some(day)
      None => return Err("INVALID_DATE")
    }
    None => None
  }
  match (explicit_start, explicit_end) {
    (Some(a), Some(b)) => if a > b {
      return Err("INVALID_DATE_RANGE")
    }
    _ => ()
  }
  let total = records.length().reinterpret_as_uint()
  let (kept, _) = filter_records(records, opts.filter)
  let filtered = kept.length().reinterpret_as_uint()
  let offset = opts.tz_offset_seconds.to_int64()
  let counts : Map[Int64, UInt] = Map([])
  let mut min_day : Int64? = None
  let mut max_day : Int64? = None
  let mut without_send_time : UInt = 0U
  for r in kept {
    if r.send_time <= 0L {
      without_send_time += 1U
      continue
    }
    let day = floor_div(r.send_time + offset, 86400L)
    let before_start = match explicit_start {
      Some(v) => day < v
      None => false
    }
    let after_end = match explicit_end {
      Some(v) => day > v
      None => false
    }
    if before_start || after_end {
      continue
    }
    inc_int64(counts, day)
    min_day = match min_day {
      Some(v) => Some(if day < v { day } else { v })
      None => Some(day)
    }
    max_day = match max_day {
      Some(v) => Some(if day > v { day } else { v })
      None => Some(day)
    }
  }
  let start_day = match explicit_start {
    Some(v) => v
    None => match min_day {
      Some(v) => v
      None =>
        return Ok(write_daily_report(
          total,
          filtered,
          without_send_time,
          opts.tz_offset_seconds,
          [],
        ))
    }
  }
  let end_day = match explicit_end {
    Some(v) => v
    None => match max_day {
      Some(v) => v
      None => start_day
    }
  }
  if end_day < start_day {
    return Err("INVALID_DATE_RANGE")
  }
  let days : Array[(String, UInt)] = []
  let mut d = start_day
  while d <= end_day {
    let count = match counts.get(d) {
      Some(c) => c
      None => 0U
    }
    days.push((format_date(d), count))
    d += 1L
  }
  Ok(write_daily_report(
    total,
    filtered,
    without_send_time,
    opts.tz_offset_seconds,
    days,
  ))
}

fn inc_int64(map : Map[Int64, UInt], key : Int64) -> Unit {
  match map.get(key) {
    Some(c) => map[key] = c + 1U
    None => map[key] = 1U
  }
}
