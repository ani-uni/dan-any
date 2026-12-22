// Lite-native heatmap and peak detection, mirroring compute_heatmap / find_peak.

const ANALYTICS_ALGO_ID : String = "dan_any.plugin.analytics"

const ANALYTICS_ALGO_VERSION : String = "1"

fn write_algorithm_tail(buf : Buffer) -> Unit {
  buf.write_string_utf8(",\"algorithm_id\":")
  write_json_str(buf, ANALYTICS_ALGO_ID)
  buf.write_string_utf8(",\"algorithm_version\":\"")
  buf.write_string_utf8(ANALYTICS_ALGO_VERSION)
  buf.write_byte(b'"')
}

fn heatmap_json(
  granularity : UInt,
  total_records : UInt,
  filtered_records : UInt,
  points : Array[(UInt, UInt)],
) -> String {
  let buf = Buffer(capacity=256)
  buf.write_string_utf8("{\"granularity_ms\":")
  @model.write_u64_ascii(buf, granularity.to_uint64())
  buf.write_string_utf8(",\"total_records\":")
  @model.write_u64_ascii(buf, total_records.to_uint64())
  buf.write_string_utf8(",\"filtered_records\":")
  @model.write_u64_ascii(buf, filtered_records.to_uint64())
  buf.write_string_utf8(",\"points\":[")
  for i in 0..<points.length() {
    if i > 0 {
      buf.write_byte(b',')
    }
    buf.write_string_utf8("{\"time_ms\":")
    @model.write_u64_ascii(buf, points[i].0.to_uint64())
    buf.write_string_utf8(",\"count\":")
    @model.write_u64_ascii(buf, points[i].1.to_uint64())
    buf.write_byte(b'}')
  }
  buf.write_byte(b']')
  write_algorithm_tail(buf)
  buf.write_byte(b'}')
  @model.decode_utf8_lossy(buf.to_bytes(), 0, buf.to_bytes().length())
}

fn compute_heatmap_points(
  records : Array[@model.LiteRecord],
  opts : LiteAnalyticsOptions,
) -> Result[(UInt, UInt, UInt, Array[(UInt, UInt)]), String] {
  match validate_options(opts) {
    Err(e) => return Err(e)
    Ok(_) => ()
  }
  let total_records = records.length().reinterpret_as_uint()
  let (kept, _) = filter_records(records, opts.filter)
  let filtered_records = kept.length().reinterpret_as_uint()
  let duration = match opts.video_duration_ms {
    Some(v) =>
      if v == 0U {
        return Err("INVALID_VIDEO_DURATION")
      } else {
        v.to_int64()
      }
    None => {
      let mut max_position : UInt = 0U
      for r in kept {
        if r.position_ms > max_position {
          max_position = r.position_ms
        }
      }
      max_position.to_int64()
    }
  }
  let granularity = if opts.granularity_ms == 0U {
    resolve_auto_granularity(duration, opts.target_buckets.to_int64()).to_uint()
  } else {
    opts.granularity_ms
  }
  if total_records == 0U {
    return Ok((granularity, total_records, filtered_records, []))
  }
  let bucket_count = match
    heatmap_bucket_count(
      duration,
      granularity.to_int64(),
      opts.max_buckets.to_int64(),
    ) {
    Some(n) => n.to_int()
    None => return Err("TOO_MANY_BUCKETS")
  }
  let buckets = Array::make(bucket_count, 0U)
  let g = granularity.to_int64()
  for r in kept {
    let pos = r.position_ms.to_int64()
    if pos <= duration {
      let idx = (pos / g).to_int()
      buckets[idx] += 1U
    }
  }
  let points : Array[(UInt, UInt)] = []
  for i in 0..<bucket_count {
    points.push(((i.to_int64() * g).to_uint(), buckets[i]))
  }
  Ok((granularity, total_records, filtered_records, points))
}

///| Time-axis heatmap: dense buckets from 0 to duration, inclusive.
///| JSON: `{"granularity_ms":...,"total_records":...,"filtered_records":...,
///| "points":[{"time_ms":...,"count":...},...],"algorithm_id":...,"algorithm_version":...}`.
pub fn heatmap_lite_json(
  records : Array[@model.LiteRecord],
  opts : LiteAnalyticsOptions,
) -> Result[String, String] {
  match compute_heatmap_points(records, opts) {
    Ok((granularity, total, filtered, points)) =>
      Ok(heatmap_json(granularity, total, filtered, points))
    Err(e) => Err(e)
  }
}

///| Peak bucket (earliest bucket on tie), or `{"time_ms":0,"count":0}` when empty.
///| JSON: `{"time_ms":...,"count":...}`.
pub fn find_peak_lite_json(
  records : Array[@model.LiteRecord],
  opts : LiteAnalyticsOptions,
) -> Result[String, String] {
  match compute_heatmap_points(records, opts) {
    Ok((_, _, _, points)) => {
      let mut time_ms : UInt = 0U
      let mut count : UInt = 0U
      for (t, c) in points {
        if c > count {
          time_ms = t
          count = c
        }
      }
      let buf = Buffer(capacity=48)
      buf.write_string_utf8("{\"time_ms\":")
      @model.write_u64_ascii(buf, count_to_u64(time_ms))
      buf.write_string_utf8(",\"count\":")
      @model.write_u64_ascii(buf, count_to_u64(count))
      buf.write_byte(b'}')
      Ok(@model.decode_utf8_lossy(buf.to_bytes(), 0, buf.to_bytes().length()))
    }
    Err(e) => Err(e)
  }
}
