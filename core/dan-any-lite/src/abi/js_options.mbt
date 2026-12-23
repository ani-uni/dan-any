// Direct JS object -> per-stage LiteProcessOptions / LiteAlignOptions bridges (zero key=value round-trip).

fn js_num_array_to_u32s(v : @scan.JsVal) -> Array[UInt] {
  let out : Array[UInt] = []
  if !@scan.js_is_array(v) {
    return out
  }
  let n = @scan.js_arr_len(v)
  for i in 0..<n {
    out.push((@scan.js_int(@scan.js_arr_get(v, i), 0) & 0xFFFFFF).reinterpret_as_uint())
  }
  out
}

fn js_str_array(v : @scan.JsVal) -> Array[String] {
  let out : Array[String] = []
  if !@scan.js_is_array(v) {
    return out
  }
  let n = @scan.js_arr_len(v)
  for i in 0..<n {
    let s = @scan.js_str(@scan.js_arr_get(v, i))
    if s.length() > 0 {
      out.push(s)
    }
  }
  out
}

fn js_u64_prop(v : @scan.JsVal, key : String) -> UInt64 {
  let lo = @scan.js_i64_lo_prop(v, key).reinterpret_as_uint().to_uint64()
  let hi = @scan.js_i64_hi_prop(v, key).reinterpret_as_uint().to_uint64()
  (hi << 32) | lo
}

fn js_i64_prop(v : @scan.JsVal, key : String) -> Int64 {
  js_u64_prop(v, key).reinterpret_as_int64()
}

fn fill_timeline_options(o : @process.LiteProcessOptions, v : @scan.JsVal) -> Unit {
  if @scan.js_has_prop(v, "clipStartMs") {
    o.clip_start_ms = Some(@scan.js_int_prop(v, "clipStartMs", 0).reinterpret_as_uint())
  }
  if @scan.js_has_prop(v, "clipEndMs") {
    o.clip_end_ms = Some(@scan.js_int_prop(v, "clipEndMs", 0).reinterpret_as_uint())
  }
  if @scan.js_has_prop(v, "offsetMs") {
    o.offset_ms = js_i64_prop(v, "offsetMs")
  }
  if @scan.js_has_prop(v, "scaleRatio") {
    o.scale_ratio = Some(@scan.js_f64_prop(v, "scaleRatio", 1.0))
  }
  if @scan.js_has_prop(v, "sourceDurationMs") {
    o.source_duration_ms = Some(js_u64_prop(v, "sourceDurationMs"))
  }
  if @scan.js_has_prop(v, "targetDurationMs") {
    o.target_duration_ms = Some(js_u64_prop(v, "targetDurationMs"))
  }
  if @scan.js_has_prop(v, "negativePolicy") {
    o.negative_policy = @scan.js_str_prop(v, "negativePolicy")
  }
  let segs = @scan.js_get(v, "timelineSegments")
  if @scan.js_is_array(segs) {
    let n = @scan.js_arr_len(segs)
    for i in 0..<n {
      let s = @scan.js_arr_get(segs, i)
      if @scan.js_is_object(s) {
        o.timeline_segments.push({
          clip_start_ms: @scan.js_int_prop(s, "clipStartMs", 0).reinterpret_as_uint(),
          clip_end_ms: if @scan.js_has_prop(s, "clipEndMs") {
            Some(@scan.js_int_prop(s, "clipEndMs", 0).reinterpret_as_uint())
          } else {
            None
          },
          offset_ms: @scan.js_f64_prop(s, "offsetMs", 0.0).to_int64(),
          scale_ratio: @scan.js_f64_prop(s, "scaleRatio", 1.0),
        })
      }
    }
  }
}

fn fill_script_convert_options(o : @process.LiteProcessOptions, v : @scan.JsVal) -> Unit {
  if @scan.js_has_prop(v, "scriptConvert") {
    o.script_convert = @scan.js_str_prop(v, "scriptConvert")
  } else if @scan.js_has_prop(v, "direction") {
    o.script_convert = @scan.js_str_prop(v, "direction")
  }
  let sc_custom = if @scan.js_has_prop(v, "scriptConvertCustom") {
    @scan.js_get(v, "scriptConvertCustom")
  } else {
    @scan.js_get(v, "customEntries")
  }
  if @scan.js_is_array(sc_custom) {
    let n = @scan.js_arr_len(sc_custom)
    for i in 0..<n {
      let e = @scan.js_arr_get(sc_custom, i)
      if @scan.js_is_object(e) {
        let f = @scan.js_str_prop(e, "from")
        if f.length() > 0 {
          o.script_convert_custom.push((f, @scan.js_str_prop(e, "to")))
        }
      }
    }
  }
  if @scan.js_has_prop(v, "scriptConvertRegional") {
    o.script_convert_regional = @scan.js_bool_prop(v, "scriptConvertRegional", false)
  } else if @scan.js_has_prop(v, "regional") {
    o.script_convert_regional = @scan.js_bool_prop(v, "regional", false)
  }
}

fn fill_detaolu_options(o : @process.LiteProcessOptions, v : @scan.JsVal) -> Unit {
  if @scan.js_has_prop(v, "blockedWords") {
    o.blocked_words = @scan.js_str_prop(v, "blockedWords")
  }
  if @scan.js_has_prop(v, "whitelist") {
    o.whitelist = @scan.js_str_prop(v, "whitelist")
  }
  o.keep_whitelist_untouched = @scan.js_bool_prop(v, "keepWhitelistUntouched", o.keep_whitelist_untouched)
  let rules = @scan.js_get(v, "forceRules")
  if @scan.js_is_array(rules) {
    let n = @scan.js_arr_len(rules)
    for i in 0..<n {
      let r = @scan.js_arr_get(rules, i)
      if @scan.js_is_object(r) {
        let pat = @scan.js_str_prop(r, "pattern")
        if pat.length() > 0 {
          o.force_rules.push((
            pat,
            @scan.js_str_prop(r, "replacement"),
            @scan.js_bool_prop(r, "isRegex", false),
            @scan.js_str_prop(r, "flags"),
          ))
        }
      }
    }
  }
  o.min_likes = @scan.js_int_prop(v, "minLikes", o.min_likes)
  o.group_bucket_ms = @scan.js_int_prop(v, "groupBucketMs", o.group_bucket_ms)
  o.time_point_tolerance_ms = @scan.js_int_prop(v, "timePointToleranceMs", o.time_point_tolerance_ms)
  o.time_window_ms = @scan.js_int_prop(v, "timeWindowMs", o.time_window_ms)
  o.max_edit_distance = @scan.js_int_prop(v, "maxEditDistance", o.max_edit_distance)
  if @scan.js_has_prop(v, "maxCosine") {
    let c = @scan.js_int_prop(v, "maxCosine", 100)
    o.max_cosine = if c < 0 { 0 } else if c > 100 { 100 } else { c }
  }
  o.trim_ending = @scan.js_bool_prop(v, "trimEnding", o.trim_ending)
  o.trim_space = @scan.js_bool_prop(v, "trimSpace", o.trim_space)
  o.trim_width = @scan.js_bool_prop(v, "trimWidth", o.trim_width)
  if @scan.js_has_prop(v, "dedupe") {
    o.dedupe = Some(@scan.js_bool_prop(v, "dedupe", false))
  }
  o.sort_by_position = @scan.js_bool_prop(v, "sortByPosition", o.sort_by_position)
  o.blacklist_sample_limit = @scan.js_int_prop(v, "blacklistSampleLimit", o.blacklist_sample_limit)
  o.cross_mode = @scan.js_bool_prop(v, "crossMode", o.cross_mode)
  o.strip_count_suffix = @scan.js_bool_prop(v, "stripCountSuffix", o.strip_count_suffix)
  o.append_count_suffix = @scan.js_bool_prop(v, "appendCountSuffix", o.append_count_suffix)
  if @scan.js_has_prop(v, "countSuffixFormat") {
    let fmt = @scan.js_str_prop(v, "countSuffixFormat")
    if fmt.length() > 0 {
      o.count_suffix_format = fmt
    }
  }
  o.normalize_by_distinct_sources = @scan.js_bool_prop(v, "normalizeByDistinctSources", o.normalize_by_distinct_sources)
  o.aggregate_likes = @scan.js_bool_prop(v, "aggregateLikes", o.aggregate_likes)
  o.inherit_gradient = @scan.js_bool_prop(v, "inheritGradient", o.inherit_gradient)
}

fn fill_transform_options(o : @process.LiteProcessOptions, v : @scan.JsVal) -> Unit {
  o.like_badge_enabled = @scan.js_bool_prop(v, "likeBadgeEnabled", o.like_badge_enabled)
  o.like_min_display = @scan.js_int_prop(v, "likeMinDisplay", o.like_min_display)
  o.like_hot_threshold = @scan.js_int_prop(v, "likeHotThreshold", o.like_hot_threshold)
  let plat_map = @scan.js_get(v, "likePlatformHotThresholds")
  if @scan.js_is_object(plat_map) {
    let keys = @scan.js_obj_keys(plat_map)
    let kn = @scan.js_arr_len(keys)
    for i in 0..<kn {
      let k = @scan.js_str(@scan.js_arr_get(keys, i))
      if k.length() > 0 {
        o.like_platform_hot_thresholds[k] = @scan.js_int_prop(plat_map, k, 0)
      }
    }
  }
  if @scan.js_has_prop(v, "likeNormalIcon") {
    o.like_normal_icon = @scan.js_str_prop(v, "likeNormalIcon")
  }
  if @scan.js_has_prop(v, "likeHotIcon") {
    o.like_hot_icon = @scan.js_str_prop(v, "likeHotIcon")
  }
  if @scan.js_has_prop(v, "likeSeparator") {
    o.like_separator = @scan.js_str_prop(v, "likeSeparator")
  }
  o.like_compact = @scan.js_bool_prop(v, "likeCompact", o.like_compact)
  o.max_records = @scan.js_int_prop(v, "maxRecords", o.max_records)
  o.fold_top_bottom = @scan.js_bool_prop(v, "foldTopBottom", o.fold_top_bottom)
  o.fold_reverse = @scan.js_bool_prop(v, "foldReverse", o.fold_reverse)
  if @scan.js_has_prop(v, "colorMode") {
    o.color_mode = @scan.js_str_prop(v, "colorMode")
  }
  if @scan.js_has_prop(v, "resetColorRgb") {
    o.reset_color_rgb = (@scan.js_int_prop(v, "resetColorRgb", 0xFFFFFF) & 0xFFFFFF).reinterpret_as_uint()
  }
  if @scan.js_has_prop(v, "colorPool") {
    o.color_pool = js_num_array_to_u32s(@scan.js_get(v, "colorPool"))
  }
  o.preserve_gradient = @scan.js_bool_prop(v, "preserveGradient", o.preserve_gradient)
  o.only_recolor_white = @scan.js_bool_prop(v, "onlyRecolorWhite", o.only_recolor_white)
  if @scan.js_has_prop(v, "forceRecolorPlatforms") {
    o.force_recolor_platforms = js_str_array(@scan.js_get(v, "forceRecolorPlatforms"))
  }
  if @scan.js_has_prop(v, "gradientSkin") {
    o.gradient_skin = @scan.js_str_prop(v, "gradientSkin")
  }
  if @scan.js_has_prop(v, "gradientColors") {
    o.gradient_colors = js_num_array_to_u32s(@scan.js_get(v, "gradientColors"))
  }
  o.gradient_chance = @scan.js_f64_prop(v, "gradientChance", o.gradient_chance)
  o.gradient_cycle_ms = @scan.js_int_prop(v, "gradientCycleMs", o.gradient_cycle_ms)
  if @scan.js_has_prop(v, "randomSeed") {
    o.random_seed = js_u64_prop(v, "randomSeed")
  }
}

fn fill_watermark_options(o : @process.LiteProcessOptions, v : @scan.JsVal) -> Unit {
  if @scan.js_has_prop(v, "watermarkText") {
    o.watermark_text = @scan.js_str_prop(v, "watermarkText")
  } else if @scan.js_has_prop(v, "text") {
    o.watermark_text = @scan.js_str_prop(v, "text")
  }
  if @scan.js_has_prop(v, "watermarkSecret") {
    o.watermark_secret = @scan.js_str_prop(v, "watermarkSecret")
  } else if @scan.js_has_prop(v, "secret") {
    o.watermark_secret = @scan.js_str_prop(v, "secret")
  }
  if @scan.js_has_prop(v, "watermarkResourceKey") {
    o.watermark_resource_key = @scan.js_str_prop(v, "watermarkResourceKey")
  } else if @scan.js_has_prop(v, "resourceKey") {
    o.watermark_resource_key = @scan.js_str_prop(v, "resourceKey")
  }
  if @scan.js_has_prop(v, "watermarkIntervalSec") {
    o.watermark_interval_sec = @scan.js_int_prop(v, "watermarkIntervalSec", o.watermark_interval_sec)
  } else if @scan.js_has_prop(v, "intervalSec") {
    o.watermark_interval_sec = @scan.js_int_prop(v, "intervalSec", o.watermark_interval_sec)
  }
  if @scan.js_has_prop(v, "watermarkFirstSec") {
    o.watermark_first_sec = @scan.js_int_prop(v, "watermarkFirstSec", o.watermark_first_sec)
  } else if @scan.js_has_prop(v, "firstSec") {
    o.watermark_first_sec = @scan.js_int_prop(v, "firstSec", o.watermark_first_sec)
  }
  if @scan.js_has_prop(v, "watermarkMax") {
    o.watermark_max = @scan.js_int_prop(v, "watermarkMax", o.watermark_max)
  } else if @scan.js_has_prop(v, "max") {
    o.watermark_max = @scan.js_int_prop(v, "max", o.watermark_max)
  }
  if @scan.js_has_prop(v, "watermarkTimestampMs") {
    o.watermark_timestamp_ms = js_u64_prop(v, "watermarkTimestampMs")
  } else if @scan.js_has_prop(v, "timestampMs") {
    o.watermark_timestamp_ms = js_u64_prop(v, "timestampMs")
  }
  if @scan.js_has_prop(v, "watermarkNonce") {
    o.watermark_nonce = Some(@scan.js_int_prop(v, "watermarkNonce", 0))
  } else if @scan.js_has_prop(v, "nonce") {
    o.watermark_nonce = Some(@scan.js_int_prop(v, "nonce", 0))
  }
  if @scan.js_has_prop(v, "watermarkSeed") {
    o.watermark_seed = js_u64_prop(v, "watermarkSeed")
  } else if @scan.js_has_prop(v, "seed") {
    o.watermark_seed = js_u64_prop(v, "seed")
  }
}

pub fn js_to_timeline_options(v : @scan.JsVal) -> @process.LiteProcessOptions {
  let o = @process.LiteProcessOptions::default()
  if @scan.js_is_object(v) {
    fill_timeline_options(o, v)
  }
  o
}

pub fn js_to_script_convert_options(v : @scan.JsVal) -> @process.LiteProcessOptions {
  let o = @process.LiteProcessOptions::default()
  if @scan.js_is_object(v) {
    fill_script_convert_options(o, v)
  }
  o
}

pub fn js_to_detaolu_options(v : @scan.JsVal) -> @process.LiteProcessOptions {
  let o = @process.LiteProcessOptions::default()
  if @scan.js_is_object(v) {
    fill_detaolu_options(o, v)
  }
  o
}

pub fn js_to_transform_options(v : @scan.JsVal) -> @process.LiteProcessOptions {
  let o = @process.LiteProcessOptions::default()
  if @scan.js_is_object(v) {
    fill_transform_options(o, v)
  }
  o
}

pub fn js_to_watermark_options(v : @scan.JsVal) -> @process.LiteProcessOptions {
  let o = @process.LiteProcessOptions::default()
  if @scan.js_is_object(v) {
    fill_watermark_options(o, v)
  }
  o
}

pub fn js_to_process_options(v : @scan.JsVal) -> @process.LiteProcessOptions {
  let o = @process.LiteProcessOptions::default()
  if @scan.js_is_object(v) {
    fill_timeline_options(o, v)
    fill_script_convert_options(o, v)
    fill_detaolu_options(o, v)
    fill_transform_options(o, v)
    fill_watermark_options(o, v)
  }
  o
}

pub fn js_to_align_options(v : @scan.JsVal) -> @process.LiteAlignOptions {
  let o = @process.LiteAlignOptions::default()
  if !@scan.js_is_object(v) {
    return o
  }
  if @scan.js_has_prop(v, "referenceIndex") {
    o.reference_index = @scan.js_int_prop(v, "referenceIndex", 0)
  } else if @scan.js_has_prop(v, "referenceBatchIndex") {
    o.reference_index = @scan.js_int_prop(v, "referenceBatchIndex", 0)
  }
  o.min_match_ratio = @scan.js_f64_prop(v, "minMatchRatio", o.min_match_ratio)
  o.min_effective_ratio = @scan.js_f64_prop(v, "minEffectiveRatio", o.min_effective_ratio)
  o.min_consensus_ratio = @scan.js_f64_prop(v, "minConsensusRatio", o.min_consensus_ratio)
  o.offset_threshold_ms = @scan.js_int_prop(v, "offsetThresholdMs", o.offset_threshold_ms)
  o.bucket_ms = @scan.js_int_prop(v, "bucketMs", o.bucket_ms)
  o
}
