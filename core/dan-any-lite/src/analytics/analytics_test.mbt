fn opt_bytes(lines : Array[String]) -> Bytes {
  @utf8.encode(lines.join("\n") + "\n")
}

fn ok_of(res : Result[String, String]) -> String {
  match res {
    Ok(s) => s
    Err(e) => abort("expected Ok, got Err: \{e}")
  }
}

fn err_of(res : Result[String, String]) -> String {
  match res {
    Ok(_) => abort("expected Err")
    Err(e) => e
  }
}

fn count_substring(s : String, needle : String) -> Int {
  let b = @utf8.encode(s)
  let nb = @utf8.encode(needle)
  let mut count = 0
  for i in 0..<=(b.length() - nb.length()) {
    let mut ok = true
    for j in 0..<nb.length() {
      if b[i + j] != nb[j] {
        ok = false
        break
      }
    }
    if ok { count += 1 }
  }
  count
}

fn rec(pos : UInt, text : String) -> @model.LiteRecord {
  @model.LiteRecord::new(position_ms=pos, text=text)
}

test "parse_analytics_options defaults" {
  let o = parse_analytics_options(b"")
  assert_eq(o.filter.min_position_ms, None)
  assert_eq(o.filter.max_position_ms, None)
  assert_eq(o.filter.min_send_time_sec, None)
  assert_eq(o.filter.max_send_time_sec, None)
  assert_eq(o.filter.placements, [])
  assert_eq(o.granularity_ms, 1000U)
  assert_eq(o.video_duration_ms, None)
  assert_eq(o.max_buckets, 1000000U)
  assert_eq(o.target_buckets, 400U)
  assert_eq(o.top_n, 10U)
  assert_eq(o.min_count, 1U)
  assert_eq(o.start_date, None)
  assert_eq(o.end_date, None)
  assert_eq(o.tz_offset_seconds, 0)
  assert_eq(o.parse_error, None)
}

test "parse_analytics_options all keys and prefixes" {
  let o = parse_analytics_options(
    opt_bytes([
      "min_position_ms=100",
      "analytics.max_position_ms=5000",
      "filter.min_send_time_sec=1700000000",
      "max_send_time_sec=1700001000",
      "placements=1, 3, 4",
      "granularity_ms=0",
      "video_duration_ms=800",
      "max_buckets=500",
      "target_buckets=100",
      "top_n=3",
      "min_count=2",
      "start_date=2024-01-01",
      "end_date=2024-01-03",
      "tz_offset_seconds=28800",
    ]),
  )
  assert_eq(o.filter.min_position_ms, Some(100U))
  assert_eq(o.filter.max_position_ms, Some(5000U))
  assert_eq(o.filter.min_send_time_sec, Some(1700000000L))
  assert_eq(o.filter.max_send_time_sec, Some(1700001000L))
  assert_eq(o.filter.placements, [1, 3, 4])
  assert_eq(o.granularity_ms, 0U)
  assert_eq(o.video_duration_ms, Some(800U))
  assert_eq(o.max_buckets, 500U)
  assert_eq(o.target_buckets, 100U)
  assert_eq(o.top_n, 3U)
  assert_eq(o.min_count, 2U)
  assert_eq(o.start_date, Some("2024-01-01"))
  assert_eq(o.end_date, Some("2024-01-03"))
  assert_eq(o.tz_offset_seconds, 28800)
  assert_eq(o.parse_error, None)
  assert_eq(parse_analytics_options(b"granularity_ms=250\r\n").granularity_ms, 250U)
  assert_eq(
    parse_analytics_options(opt_bytes(["analytics.filter.min_position_ms=42"])).filter.min_position_ms,
    Some(42U),
  )
}

test "heatmap default granularity and dense buckets" {
  let records = [rec(0U, "a"), rec(500U, "b"), rec(1500U, "c")]
  let json = ok_of(heatmap_lite_json(records, LiteAnalyticsOptions::default()))
  assert_eq(
    json,
    "{\"granularity_ms\":1000,\"total_records\":3,\"filtered_records\":3,\"points\":[{\"time_ms\":0,\"count\":2},{\"time_ms\":1000,\"count\":1}],\"algorithm_id\":\"dan_any.plugin.analytics\",\"algorithm_version\":\"1\"}",
  )
  assert_eq(
    ok_of(heatmap_lite_json([], LiteAnalyticsOptions::default())),
    "{\"granularity_ms\":1000,\"total_records\":0,\"filtered_records\":0,\"points\":[],\"algorithm_id\":\"dan_any.plugin.analytics\",\"algorithm_version\":\"1\"}",
  )
}

test "heatmap explicit duration, out-of-range and only position zero" {
  let opts = parse_analytics_options(opt_bytes(["video_duration_ms=3000", "granularity_ms=1000"]))
  let records = [rec(1000U, "a"), rec(2000U, "b"), rec(4000U, "c")]
  let json = ok_of(heatmap_lite_json(records, opts))
  assert_true(json.contains("\"points\":[{\"time_ms\":0,\"count\":0},{\"time_ms\":1000,\"count\":1},{\"time_ms\":2000,\"count\":1},{\"time_ms\":3000,\"count\":0}]"))
  assert_true(json.contains("\"total_records\":3,\"filtered_records\":3"))
  assert_eq(
    ok_of(heatmap_lite_json([rec(0U, "a")], LiteAnalyticsOptions::default())),
    "{\"granularity_ms\":1000,\"total_records\":1,\"filtered_records\":1,\"points\":[{\"time_ms\":0,\"count\":1}],\"algorithm_id\":\"dan_any.plugin.analytics\",\"algorithm_version\":\"1\"}",
  )
}

test "heatmap auto granularity matches Full ceil(duration/target_buckets)" {
  let records = [rec(800U, "a")]
  let auto = parse_analytics_options(opt_bytes(["granularity_ms=0"]))
  let json = ok_of(heatmap_lite_json(records, auto))
  assert_true(json.contains("\"granularity_ms\":2,"))
  assert_true(json.contains("\"algorithm_id\":\"dan_any.plugin.analytics\""))
  // ceil(800/400)=2 -> 800/2 + 1 = 401 buckets; last bucket time_ms=800.
  assert_eq(count_substring(json, "\"time_ms\":"), 401)
  assert_true(json.contains("{\"time_ms\":800,\"count\":1}"))
  let auto100 = parse_analytics_options(opt_bytes(["granularity_ms=0", "target_buckets=100"]))
  let json100 = ok_of(heatmap_lite_json(records, auto100))
  assert_true(json100.contains("\"granularity_ms\":8,"))
  assert_eq(count_substring(json100, "\"time_ms\":"), 101)
  assert_true(json100.contains("{\"time_ms\":800,\"count\":1}"))
  let auto_zero_duration = parse_analytics_options(opt_bytes(["granularity_ms=0"]))
  let json0 = ok_of(heatmap_lite_json([rec(0U, "a")], auto_zero_duration))
  assert_true(json0.contains("\"granularity_ms\":1,"))
  assert_eq(
    ok_of(heatmap_lite_json([], parse_analytics_options(opt_bytes(["granularity_ms=0"])))).contains(
      "\"granularity_ms\":1,",
    ),
    true,
  )
}

test "heatmap invalid duration and max_buckets" {
  let zero_dur = parse_analytics_options(opt_bytes(["video_duration_ms=0"]))
  assert_eq(err_of(heatmap_lite_json([], zero_dur)), "INVALID_VIDEO_DURATION")
  let too_many = parse_analytics_options(
    opt_bytes(["granularity_ms=1", "video_duration_ms=10", "max_buckets=2"]),
  )
  assert_eq(err_of(heatmap_lite_json([rec(0U, "a")], too_many)), "TOO_MANY_BUCKETS")
  let enough = parse_analytics_options(
    opt_bytes(["granularity_ms=1", "video_duration_ms=10", "max_buckets=11"]),
  )
  assert_eq(ok_of(heatmap_lite_json([rec(0U, "a")], enough)).contains("\"time_ms\":10,\"count\":0}"), true)
}

test "find_peak tie breaking and empty" {
  let records = [rec(0U, "a"), rec(0U, "b"), rec(1000U, "c"), rec(1000U, "d")]
  assert_eq(
    ok_of(find_peak_lite_json(records, LiteAnalyticsOptions::default())),
    "{\"time_ms\":0,\"count\":2}",
  )
  assert_eq(
    ok_of(find_peak_lite_json([], LiteAnalyticsOptions::default())),
    "{\"time_ms\":0,\"count\":0}",
  )
  let opts = parse_analytics_options(opt_bytes(["granularity_ms=500", "min_position_ms=1000"]))
  assert_eq(
    ok_of(find_peak_lite_json(records, opts)),
    "{\"time_ms\":1000,\"count\":2}",
  )
}

test "content_stats exact text, tie by text asc, min_count and top_n" {
  let records = [
    rec(0U, "b"),
    rec(0U, "b"),
    rec(0U, "a"),
    rec(0U, "a"),
    rec(0U, "c"),
    rec(0U, ""),
  ]
  let json = ok_of(content_stats_lite_json(records, LiteAnalyticsOptions::default()))
  assert_eq(
    json,
    "{\"total_records\":6,\"filtered_records\":6,\"unique_contents\":3,\"entries\":[{\"text\":\"a\",\"count\":2},{\"text\":\"b\",\"count\":2},{\"text\":\"c\",\"count\":1}],\"algorithm_id\":\"dan_any.plugin.analytics\",\"algorithm_version\":\"1\"}",
  )
  let opts = parse_analytics_options(opt_bytes(["min_count=2", "top_n=1"]))
  assert_eq(
    ok_of(content_stats_lite_json(records, opts)),
    "{\"total_records\":6,\"filtered_records\":6,\"unique_contents\":3,\"entries\":[{\"text\":\"a\",\"count\":2}],\"algorithm_id\":\"dan_any.plugin.analytics\",\"algorithm_version\":\"1\"}",
  )
  assert_eq(
    ok_of(content_stats_lite_json([], LiteAnalyticsOptions::default())),
    "{\"total_records\":0,\"filtered_records\":0,\"unique_contents\":0,\"entries\":[],\"algorithm_id\":\"dan_any.plugin.analytics\",\"algorithm_version\":\"1\"}",
  )
  let escaped = ok_of(content_stats_lite_json([rec(0U, "he\"llo\n")], LiteAnalyticsOptions::default()))
  assert_true(escaped.contains("{\"text\":\"he\\\"llo\\n\",\"count\":1}"))
}

test "field_stats distributions, sorting and escaping" {
  let records = [
    @model.LiteRecord::new(placement=3, color_rgb=0xFF0000U, font_size=25, text="a"),
    @model.LiteRecord::new(placement=3, color_rgb=0x0000FFU, font_size=25, author="u2", source_tag="s2"),
    @model.LiteRecord::new(placement=1, color_rgb=0xFF0000U, font_size=30, author="u1", source_tag="s1"),
    @model.LiteRecord::new(placement=2, color_rgb=0x112233U, font_size=25, author="u1", source_tag="s1"),
    @model.LiteRecord::new(placement=2, color_rgb=0x112233U, font_size=30, author="", source_tag=""),
    @model.LiteRecord::new(placement=2, color_rgb=0x112233U, font_size=30, author="", source_tag=""),
  ]
  let json = ok_of(field_stats_lite_json(records, LiteAnalyticsOptions::default()))
  assert_true(json.contains("\"total_records\":6,\"filtered_records\":6"))
  assert_true(json.contains("\"placements\":[{\"key\":2,\"count\":3},{\"key\":3,\"count\":2},{\"key\":1,\"count\":1}]"))
  assert_true(json.contains("\"colors\":[{\"key\":\"#112233\",\"count\":3},{\"key\":\"#ff0000\",\"count\":2},{\"key\":\"#0000ff\",\"count\":1}]"))
  assert_true(json.contains("\"font_sizes\":[{\"key\":25,\"count\":3},{\"key\":30,\"count\":3}]"))
  assert_true(json.contains("\"authors\":[{\"key\":\"u1\",\"count\":2},{\"key\":\"u2\",\"count\":1}]"))
  assert_true(json.contains("\"sources\":[{\"key\":\"s1\",\"count\":2},{\"key\":\"s2\",\"count\":1}]"))
  assert_true(json.contains("\"algorithm_id\":\"dan_any.plugin.analytics\",\"algorithm_version\":\"1\""))
  let opts = parse_analytics_options(opt_bytes(["min_count=2", "top_n=1"]))
  let limited = ok_of(field_stats_lite_json(records, opts))
  assert_true(limited.contains("\"placements\":[{\"key\":2,\"count\":3}]"))
  assert_true(limited.contains("\"font_sizes\":[{\"key\":25,\"count\":3}]"))
  assert_true(limited.contains("\"authors\":[{\"key\":\"u1\",\"count\":2}]"))
  assert_true(limited.contains("\"sources\":[{\"key\":\"s1\",\"count\":2}]"))
}

test "filters on position, send_time and placements" {
  let records = [
    @model.LiteRecord::new(id="a", position_ms=100U, send_time=1000L, placement=1),
    @model.LiteRecord::new(id="b", position_ms=200U, send_time=2000L, placement=3),
    @model.LiteRecord::new(id="c", position_ms=300U, send_time=0L, placement=4),
  ]
  let opts = parse_analytics_options(
    opt_bytes([
      "min_position_ms=150",
      "max_position_ms=250",
      "min_send_time_sec=1000",
      "max_send_time_sec=2000",
      "placements=3",
    ]),
  )
  let json = ok_of(content_stats_lite_json(records, opts))
  assert_true(json.contains("\"total_records\":3,\"filtered_records\":1"))
  assert_true(json.contains("\"entries\":[]"))
  let no_send_filter = parse_analytics_options(opt_bytes(["min_send_time_sec=1"]))
  assert_eq(
    ok_of(content_stats_lite_json(records, no_send_filter)).contains("\"filtered_records\":2"),
    true,
  )
  let placement_filter = parse_analytics_options(opt_bytes(["placements=1,4"]))
  assert_eq(
    ok_of(heatmap_lite_json(records, placement_filter)).contains("\"filtered_records\":2"),
    true,
  )
}

test "invalid filter and option errors" {
  let inverted_pos = parse_analytics_options(opt_bytes(["min_position_ms=10", "max_position_ms=5"]))
  assert_eq(err_of(heatmap_lite_json([], inverted_pos)), "INVALID_FILTER")
  let inverted_time = parse_analytics_options(
    opt_bytes(["min_send_time_sec=2000", "max_send_time_sec=1000"]),
  )
  assert_eq(err_of(find_peak_lite_json([], inverted_time)), "INVALID_FILTER")
  let bad_placement = parse_analytics_options(opt_bytes(["placements=0"]))
  assert_eq(err_of(content_stats_lite_json([], bad_placement)), "INVALID_FILTER")
  let bad_placement5 = parse_analytics_options(opt_bytes(["placements=5"]))
  assert_eq(err_of(field_stats_lite_json([], bad_placement5)), "INVALID_FILTER")
  let bad_num = parse_analytics_options(opt_bytes(["min_position_ms=abc"]))
  assert_eq(err_of(daily_heatmap_lite_json([], bad_num)), "INVALID_FILTER")
  let top_zero = parse_analytics_options(opt_bytes(["top_n=0"]))
  assert_eq(err_of(content_stats_lite_json([], top_zero)), "INVALID_TOP_N")
  let min_zero = parse_analytics_options(opt_bytes(["min_count=0"]))
  assert_eq(err_of(field_stats_lite_json([], min_zero)), "INVALID_MIN_COUNT")
}

test "daily heatmap timezone offset across midnight and dense zero days" {
  // 1704034800 = 2023-12-31T15:00Z; 1704068400 = 2024-01-01T00:20Z.
  // With +08:00 they fall on 2023-12-31 and 2024-01-01 respectively.
  let records = [
    @model.LiteRecord::new(send_time=1704034800L, text="a"),
    @model.LiteRecord::new(send_time=1704068400L, text="b"),
    @model.LiteRecord::new(send_time=0L, text="no time"),
  ]
  let opts = parse_analytics_options(
    opt_bytes([
      "tz_offset_seconds=28800",
      "start_date=2023-12-31",
      "end_date=2024-01-02",
    ]),
  )
  let json = ok_of(daily_heatmap_lite_json(records, opts))
  assert_eq(
    json,
    "{\"total_records\":3,\"filtered_records\":3,\"records_without_send_time\":1,\"tz_offset_seconds\":28800,\"days\":[{\"date\":\"2023-12-31\",\"count\":1},{\"date\":\"2024-01-01\",\"count\":1},{\"date\":\"2024-01-02\",\"count\":0}],\"algorithm_id\":\"dan_any.plugin.analytics\",\"algorithm_version\":\"1\"}",
  )
  let neg = parse_analytics_options(opt_bytes(["tz_offset_seconds=-18000"]))
  let neg_json = ok_of(daily_heatmap_lite_json(
    [@model.LiteRecord::new(send_time=1704067200L, text="a")],
    neg,
  ))
  assert_true(neg_json.contains("\"tz_offset_seconds\":-18000"))
  assert_true(neg_json.contains("\"days\":[{\"date\":\"2023-12-31\",\"count\":1}]"))
}

test "daily heatmap implicit range with dense zero-filled days" {
  let records = [
    @model.LiteRecord::new(send_time=1704067200L, text="a"),
    @model.LiteRecord::new(send_time=1704326400L, text="b"),
  ]
  let json = ok_of(daily_heatmap_lite_json(records, LiteAnalyticsOptions::default()))
  assert_true(json.contains("\"records_without_send_time\":0,\"tz_offset_seconds\":0"))
  assert_true(json.contains("{\"date\":\"2024-01-01\",\"count\":1},{\"date\":\"2024-01-02\",\"count\":0},{\"date\":\"2024-01-03\",\"count\":0},{\"date\":\"2024-01-04\",\"count\":1}"))
  assert_eq(
    ok_of(daily_heatmap_lite_json([], LiteAnalyticsOptions::default())).contains("\"days\":[]"),
    true,
  )
}

test "daily heatmap invalid dates and inverted range" {
  let bad = parse_analytics_options(opt_bytes(["start_date=2024-02-30"]))
  assert_eq(err_of(daily_heatmap_lite_json([], bad)), "INVALID_DATE")
  let bad_leap = parse_analytics_options(opt_bytes(["end_date=2023-02-29"]))
  assert_eq(err_of(daily_heatmap_lite_json([], bad_leap)), "INVALID_DATE")
  let bad_format = parse_analytics_options(opt_bytes(["start_date=2024/01/01"]))
  assert_eq(err_of(daily_heatmap_lite_json([], bad_format)), "INVALID_DATE")
  let inverted = parse_analytics_options(
    opt_bytes(["start_date=2024-01-03", "end_date=2024-01-01"]),
  )
  assert_eq(err_of(daily_heatmap_lite_json([], inverted)), "INVALID_DATE_RANGE")
  let leap_ok = parse_analytics_options(opt_bytes(["start_date=2024-02-29", "end_date=2024-02-29"]))
  assert_eq(
    ok_of(daily_heatmap_lite_json([], leap_ok)).contains("\"days\":[{\"date\":\"2024-02-29\",\"count\":0}]"),
    true,
  )
}

test "run_analytics_lite dispatches all five methods" {
  let records = [
    @model.LiteRecord::new(position_ms=0U, send_time=1704067200L, text="hi", placement=3),
  ]
  assert_eq(
    ok_of(run_analytics_lite(records, "heatmap", b"")),
    ok_of(heatmap_lite_json(records, LiteAnalyticsOptions::default())),
  )
  assert_eq(
    ok_of(run_analytics_lite(records, "find_peak", b"")),
    ok_of(find_peak_lite_json(records, LiteAnalyticsOptions::default())),
  )
  assert_eq(
    ok_of(run_analytics_lite(records, "content_stats", b"")),
    ok_of(content_stats_lite_json(records, LiteAnalyticsOptions::default())),
  )
  assert_eq(
    ok_of(run_analytics_lite(records, "field_stats", b"")),
    ok_of(field_stats_lite_json(records, LiteAnalyticsOptions::default())),
  )
  assert_eq(
    ok_of(run_analytics_lite(records, "daily_heatmap", opt_bytes(["start_date=2024-01-01"]))),
    ok_of(daily_heatmap_lite_json(
      records,
      parse_analytics_options(opt_bytes(["start_date=2024-01-01"])),
    )),
  )
  assert_eq(err_of(run_analytics_lite(records, "unknown", b"")), "unknown method: unknown")
}
