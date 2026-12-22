// Method dispatcher matching plugins/analytics plugin_manifest method names.

///| Dispatch one of `"heatmap"`, `"find_peak"`, `"content_stats"`,
///| `"field_stats"`, `"daily_heatmap"` with `key=value\n` option bytes.
pub fn run_analytics_lite(
  records : Array[@model.LiteRecord],
  method_ : String,
  opts_bytes : Bytes,
) -> Result[String, String] {
  let opts = parse_analytics_options(opts_bytes)
  match method_ {
    "heatmap" => heatmap_lite_json(records, opts)
    "find_peak" => find_peak_lite_json(records, opts)
    "content_stats" => content_stats_lite_json(records, opts)
    "field_stats" => field_stats_lite_json(records, opts)
    "daily_heatmap" => daily_heatmap_lite_json(records, opts)
    _ => Err("unknown method: \{method_}")
  }
}
