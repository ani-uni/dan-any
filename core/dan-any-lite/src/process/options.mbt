pub(all) struct LiteTimelineSegment {
  clip_start_ms : UInt
  clip_end_ms : UInt?
  offset_ms : Int64
  scale_ratio : Double
}

pub(all) struct LiteProcessOptions {
  mut clip_start_ms : UInt?
  mut clip_end_ms : UInt?
  mut offset_ms : Int64
  mut scale_ratio : Double?
  mut source_duration_ms : UInt64?
  mut target_duration_ms : UInt64?
  mut negative_policy : String
  mut timeline_segments : Array[LiteTimelineSegment]
  mut blocked_words : String
  mut whitelist : String
  mut keep_whitelist_untouched : Bool
  mut force_rules : Array[(String, String, Bool, String)]
  mut min_likes : Int
  mut script_convert : String
  mut script_convert_custom : Array[(String, String)]
  mut script_convert_regional : Bool
  mut group_bucket_ms : Int
  mut time_point_tolerance_ms : Int
  mut time_window_ms : Int
  mut max_edit_distance : Int
  mut max_cosine : Int
  mut trim_ending : Bool
  mut trim_space : Bool
  mut trim_width : Bool
  mut dedupe : Bool?
  mut sort_by_position : Bool
  mut blacklist_sample_limit : Int
  mut cross_mode : Bool
  mut strip_count_suffix : Bool
  mut append_count_suffix : Bool
  mut count_suffix_format : String
  mut normalize_by_distinct_sources : Bool
  mut aggregate_likes : Bool
  mut inherit_gradient : Bool
  mut like_badge_enabled : Bool
  mut like_min_display : Int
  mut like_hot_threshold : Int
  mut like_platform_hot_thresholds : Map[String, Int]
  mut like_normal_icon : String
  mut like_hot_icon : String
  mut like_separator : String
  mut like_compact : Bool
  mut max_records : Int
  mut fold_top_bottom : Bool
  mut fold_reverse : Bool
  mut color_mode : String
  mut reset_color_rgb : UInt
  mut color_pool : Array[UInt]
  mut preserve_gradient : Bool
  mut only_recolor_white : Bool
  mut force_recolor_platforms : Array[String]
  mut gradient_skin : String
  mut gradient_colors : Array[UInt]
  mut gradient_chance : Double
  mut gradient_cycle_ms : Int
  mut random_seed : UInt64
  mut watermark_text : String
  mut watermark_secret : String
  mut watermark_resource_key : String
  mut watermark_interval_sec : Int
  mut watermark_first_sec : Int
  mut watermark_max : Int
  mut watermark_timestamp_ms : UInt64
  mut watermark_nonce : Int?
  mut watermark_seed : UInt64
}

pub fn LiteProcessOptions::default() -> LiteProcessOptions {
  {
    clip_start_ms: None,
    clip_end_ms: None,
    offset_ms: 0L,
    scale_ratio: None,
    source_duration_ms: None,
    target_duration_ms: None,
    negative_policy: "drop",
    timeline_segments: [],
    blocked_words: "",
    whitelist: "",
    keep_whitelist_untouched: true,
    force_rules: [],
    min_likes: 0,
    script_convert: "",
    script_convert_custom: [],
    script_convert_regional: false,
    group_bucket_ms: 0,
    time_point_tolerance_ms: 0,
    time_window_ms: 0,
    max_edit_distance: 0,
    max_cosine: 100,
    trim_ending: false,
    trim_space: false,
    trim_width: false,
    dedupe: None,
    sort_by_position: false,
    blacklist_sample_limit: 3,
    cross_mode: false,
    strip_count_suffix: false,
    append_count_suffix: false,
    count_suffix_format: "{text}\u{200A}x\u{200A}{count}",
    normalize_by_distinct_sources: false,
    aggregate_likes: false,
    inherit_gradient: false,
    like_badge_enabled: false,
    like_min_display: 5,
    like_hot_threshold: 1000,
    like_platform_hot_thresholds: Map([]),
    like_normal_icon: "♡",
    like_hot_icon: "🔥",
    like_separator: "\u{200A}",
    like_compact: true,
    max_records: 0,
    fold_top_bottom: false,
    fold_reverse: false,
    color_mode: "none",
    reset_color_rgb: 0xFFFFFFU,
    color_pool: [],
    preserve_gradient: true,
    only_recolor_white: true,
    force_recolor_platforms: [],
    gradient_skin: "",
    gradient_colors: [],
    gradient_chance: 0.0,
    gradient_cycle_ms: 60000,
    random_seed: 0UL,
    watermark_text: "",
    watermark_secret: "",
    watermark_resource_key: "",
    watermark_interval_sec: 300,
    watermark_first_sec: 5,
    watermark_max: 200,
    watermark_timestamp_ms: 0UL,
    watermark_nonce: None,
    watermark_seed: 0UL,
  }
}

pub(all) struct LiteAlignOptions {
  mut reference_index : Int
  mut min_match_ratio : Double
  mut min_effective_ratio : Double
  mut min_consensus_ratio : Double
  mut offset_threshold_ms : Int
  mut bucket_ms : Int
}

pub fn LiteAlignOptions::default() -> LiteAlignOptions {
  let base = @danalign.AlignParams::default()
  {
    reference_index: 0,
    min_match_ratio: base.min_match_ratio,
    min_effective_ratio: base.min_effective_ratio,
    min_consensus_ratio: base.min_consensus_ratio,
    offset_threshold_ms: base.offset_threshold_ms,
    bucket_ms: base.bucket_ms,
  }
}

fn option_raw_val(bytes : Bytes, start : Int, end : Int) -> String {
  @model.decode_utf8_lossy(bytes, start, end)
}

fn ascii_lower_trimmed(val : String) -> String {
  let s = val.trim().to_owned()
  let sb = StringBuilder()
  let mut changed = false
  for c in s {
    if c >= 'A' && c <= 'Z' {
      sb.write_char((c.to_int() + 32).unsafe_to_char())
      changed = true
    } else {
      sb.write_char(c)
    }
  }
  if changed {
    sb.to_string()
  } else {
    s
  }
}

fn option_bool(val : String) -> Bool {
  let s = ascii_lower_trimmed(val)
  s == "1" || s == "true" || s == "yes" || s == "on"
}

fn option_f64(val : String) -> Double {
  let b = @utf8.encode(val)
  @model.parse_f64_bytes(b, 0, b.length())
}

fn option_i64(val : String) -> Int64 {
  let b = @utf8.encode(val)
  @model.parse_i64_bytes(b, 0, b.length())
}

fn parse_u64_bytes(bytes : Bytes, start : Int, end : Int) -> UInt64 {
  let mut i = start
  while i < end && (bytes[i] == b' ' || bytes[i] == b'\t') {
    i += 1
  }
  let mut acc = 0UL
  while i < end {
    let c = bytes[i].to_int()
    if c >= 48 && c <= 57 {
      acc = acc * 10UL + (c - 48).to_uint64()
      i += 1
    } else {
      break
    }
  }
  acc
}

fn option_u64(val : String) -> UInt64 {
  let b = @utf8.encode(val)
  parse_u64_bytes(b, 0, b.length())
}

fn parse_option_rgb(token : String) -> UInt? {
  let t = token.trim().to_owned()
  if t.length() == 0 {
    return None
  }
  let b = @utf8.encode(t)
  let n = b.length()
  if t.has_prefix("#") || t.has_prefix("0x") || t.has_prefix("0X") {
    let h = @model.parse_hex_rgb_bytes(b, 0, n)
    if h >= 0 {
      return Some((h.reinterpret_as_uint()) & 0xFFFFFFU)
    }
    return None
  }
  let mut digits = true
  for k in 0..<n {
    if b[k] < b'0' || b[k] > b'9' {
      digits = false
      break
    }
  }
  if digits {
    let v = @model.parse_i64_bytes(b, 0, n)
    Some((v.to_int().reinterpret_as_uint()) & 0xFFFFFFU)
  } else {
    let h = @model.parse_hex_rgb_str(t)
    if h >= 0 { Some(h.reinterpret_as_uint() & 0xFFFFFFU) } else { None }
  }
}

fn split_option_list(raw : String) -> Array[String] {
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

fn parse_rgb_list(raw : String) -> Array[UInt] {
  let out : Array[UInt] = []
  for item in split_option_list(raw) {
    match parse_option_rgb(item) {
      Some(c) => out.push(c)
      None => ()
    }
  }
  out
}

fn parse_platform_thresholds(raw : String) -> Map[String, Int] {
  let map : Map[String, Int] = Map([])
  for item in split_option_list(raw) {
    let chars = item.to_array()
    let n = chars.length()
    let sb = StringBuilder()
    let mut eq = -1
    for i in 0..<n {
      if chars[i] == '=' {
        eq = i
        break
      } else {
        sb.write_char(chars[i])
      }
    }
    if eq > 0 {
      let key = sb.to_string().trim().to_owned()
      let vsb = StringBuilder()
      for i in (eq + 1)..<n {
        vsb.write_char(chars[i])
      }
      let v = @model.parse_i64_str(vsb.to_string()).to_int()
      if key.length() > 0 && v >= 0 {
        map[key] = v
      }
    }
  }
  map
}

fn slice_chars(chars : ArrayView[Char], start : Int, end : Int) -> String {
  let sb = StringBuilder()
  for i in start..<end {
    sb.write_char(chars[i])
  }
  sb.to_string()
}

fn find_char_from(chars : ArrayView[Char], start : Int, target : Char) -> Int {
  for i in start..<chars.length() {
    if chars[i] == target {
      return i
    }
  }
  -1
}

fn find_arrow(chars : ArrayView[Char]) -> Int {
  let n = chars.length()
  for i in 0..<n {
    if chars[i] == '=' && i + 1 < n && chars[i + 1] == '>' {
      return i
    }
  }
  -1
}

fn parse_segment_u32(raw : String) -> UInt {
  let v = option_i64(raw)
  if v < 0L {
    0U
  } else if v > 4294967295L {
    4294967295U
  } else {
    v.to_uint()
  }
}

fn parse_timeline_segments(raw : String) -> Array[LiteTimelineSegment] {
  let out : Array[LiteTimelineSegment] = []
  for entry in split_option_list(raw) {
    let chars = entry.to_array()
    let colon = find_char_from(chars, 0, ':')
    if colon <= 0 {
      continue
    }
    let bounds = chars[0:colon]
    let dash = find_char_from(bounds, 0, '-')
    if dash <= 0 {
      continue
    }
    let start = parse_segment_u32(slice_chars(bounds, 0, dash))
    let end_raw = slice_chars(bounds, dash + 1, bounds.length()).trim().to_owned()
    let end_ms = if end_raw.length() > 0 {
      Some(parse_segment_u32(end_raw))
    } else {
      None
    }
    let rest = chars[colon + 1:chars.length()]
    let colon2 = find_char_from(rest, 0, ':')
    let offset_raw = if colon2 >= 0 {
      slice_chars(rest, 0, colon2)
    } else {
      slice_chars(rest, 0, rest.length())
    }
    let scale_raw = if colon2 >= 0 {
      slice_chars(rest, colon2 + 1, rest.length())
    } else {
      ""
    }
    let scale = option_f64(scale_raw)
    let ratio = if scale.is_nan() || scale.is_inf() || scale <= 0.0 {
      1.0
    } else {
      scale
    }
    out.push({
      clip_start_ms: start,
      clip_end_ms: end_ms,
      offset_ms: option_i64(offset_raw),
      scale_ratio: ratio,
    })
  }
  out
}

fn split_custom_entries(raw : String) -> Array[String] {
  let chars = raw.to_array()
  let n = chars.length()
  let out : Array[String] = []
  let sb = StringBuilder()
  let mut i = 0
  while i < n {
    if chars[i] == ';' || (chars[i] == '|' && i + 1 < n && chars[i + 1] == '|') {
      let item = sb.to_string().trim().to_owned()
      if item.length() > 0 {
        out.push(item)
      }
      sb.reset()
      i += if chars[i] == ';' { 1 } else { 2 }
    } else {
      sb.write_char(chars[i])
      i += 1
    }
  }
  let item = sb.to_string().trim().to_owned()
  if item.length() > 0 {
    out.push(item)
  }
  out
}

pub fn parse_custom_pairs(raw : String) -> Array[(String, String)] {
  let out : Array[(String, String)] = []
  for entry in split_custom_entries(raw) {
    let chars = entry.to_array()
    let arrow = find_arrow(chars)
    if arrow > 0 {
      let from = slice_chars(chars, 0, arrow).trim().to_owned()
      let to = slice_chars(chars, arrow + 2, chars.length()).trim().to_owned()
      if from.length() > 0 {
        out.push((from, to))
      }
    }
  }
  out
}

fn parse_force_rules(raw : String) -> Array[(String, String, Bool, String)] {
  let out : Array[(String, String, Bool, String)] = []
  for entry in split_option_delimited(raw, "||") {
    let chars = entry.to_array()
    let arrow = find_arrow(chars)
    if arrow <= 0 {
      continue
    }
    let pat_raw = slice_chars(chars, 0, arrow).trim().to_owned()
    let replacement = slice_chars(chars, arrow + 2, chars.length()).trim().to_owned()
    if pat_raw.length() == 0 {
      continue
    }
    if pat_raw.has_prefix("/") {
      let parsed = @danregex.parse_blocked_word(pat_raw)
      if parsed.is_regex {
        let compiled = @danregex.compile_rule(parsed.pattern, true, flags=parsed.flags)
        if !compiled.invalid_regex {
          out.push((parsed.pattern, replacement, true, parsed.flags))
          continue
        }
      }
    }
    out.push((pat_raw, replacement, false, ""))
  }
  out
}

fn split_option_delimited(raw : String, sep : String) -> Array[String] {
  let chars = raw.to_array()
  let seps = sep.to_array()
  let n = chars.length()
  let m = seps.length()
  let out : Array[String] = []
  let sb = StringBuilder()
  let mut i = 0
  while i < n {
    if i + m <= n {
      let mut matched = true
      for k in 0..<m {
        if chars[i + k] != seps[k] {
          matched = false
          break
        }
      }
      if matched {
        let item = sb.to_string().trim().to_owned()
        if item.length() > 0 {
          out.push(item)
        }
        sb.reset()
        i += m
        continue
      }
    }
    sb.write_char(chars[i])
    i += 1
  }
  let item = sb.to_string().trim().to_owned()
  if item.length() > 0 {
    out.push(item)
  }
  out
}

fn strip_process_prefix(key : String) -> String {
  if key.has_prefix("proc.") {
    key[5:].to_owned()
  } else if key.has_prefix("process.") {
    key[8:].to_owned()
  } else {
    key
  }
}

fn is_process_option_key(key : String) -> Bool {
  match key {
    "clip_start_ms" | "clip_end_ms" | "offset_ms" | "scale_ratio"
    | "source_duration_ms" | "target_duration_ms" | "negative_policy"
    | "timeline_segments" | "blocked_words" | "whitelist" | "keep_whitelist_untouched"
    | "force_rules" | "min_likes" | "script_convert" | "script_convert_custom" | "script_convert_regional"
    | "group_bucket_ms" | "time_point_tolerance_ms" | "time_window_ms"
    | "max_edit_distance" | "max_cosine" | "trim_ending" | "trim_space" | "trim_width"
    | "dedupe"
    | "sort_by_position" | "blacklist_sample_limit" | "cross_mode"
    | "strip_count_suffix" | "append_count_suffix" | "count_suffix_format"
    | "normalize_by_distinct_sources" | "aggregate_likes" | "inherit_gradient"
    | "like_badge_enabled" | "like_min_display" | "like_hot_threshold"
    | "like_platform_hot_thresholds" | "like_normal_icon" | "like_hot_icon"
    | "like_separator" | "like_compact"
    | "max_records" | "fold_top_bottom" | "fold_reverse" | "color_mode"
    | "reset_color_rgb" | "color_pool" | "preserve_gradient" | "only_recolor_white"
    | "force_recolor_platforms" | "gradient_skin" | "gradient_colors"
    | "gradient_chance" | "gradient_cycle_ms" | "random_seed"
    | "watermark_text" | "watermark_secret" | "watermark_resource_key"
    | "watermark_interval_sec" | "watermark_first_sec" | "watermark_max"
    | "watermark_timestamp_ms" | "watermark_nonce" | "watermark_seed" => true
    _ => false
  }
}

fn for_each_process_option(
  bytes : Bytes,
  on_option : (String, String) -> Unit,
) -> Unit {
  let n = bytes.length()
  if n == 0 {
    return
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
          let raw_key = @model.decode_utf8_lossy(bytes, ls, eq)
          let key = strip_process_prefix(raw_key)
          let val = option_raw_val(bytes, eq + 1, le)
          on_option(key, val)
        }
      }
      ls = i + 1
    }
  }
}

pub fn has_process_options(bytes : Bytes) -> Bool {
  let n = bytes.length()
  if n == 0 {
    return false
  }
  let mut found = false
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
          let raw_key = @model.decode_utf8_lossy(bytes, ls, eq)
          let key = strip_process_prefix(raw_key)
          if key != raw_key || is_process_option_key(key) {
            found = true
          }
        }
      }
      ls = i + 1
    }
  }
  found
}

pub fn parse_process_options(bytes : Bytes) -> LiteProcessOptions {
  let o = LiteProcessOptions::default()
  for_each_process_option(bytes, fn(key, val) {
    match key {
      "clip_start_ms" => {
        let v = option_i64(val)
        if v >= 0L { o.clip_start_ms = Some(v.to_uint()) }
      }
      "clip_end_ms" => {
        let v = option_i64(val)
        if v >= 0L { o.clip_end_ms = Some(v.to_uint()) }
      }
      "offset_ms" => o.offset_ms = option_i64(val)
      "scale_ratio" => o.scale_ratio = Some(option_f64(val))
      "source_duration_ms" => o.source_duration_ms = Some(option_u64(val))
      "target_duration_ms" => o.target_duration_ms = Some(option_u64(val))
      "negative_policy" => o.negative_policy = ascii_lower_trimmed(val)
      "timeline_segments" => o.timeline_segments = parse_timeline_segments(val)
      "blocked_words" => o.blocked_words = val
      "whitelist" => o.whitelist = val
      "keep_whitelist_untouched" => o.keep_whitelist_untouched = option_bool(val)
      "force_rules" => o.force_rules = parse_force_rules(val)
      "min_likes" => o.min_likes = option_i64(val).to_int()
      "script_convert" => {
        let dir = ascii_lower_trimmed(val)
        if dir == "simplified" || dir == "traditional" {
          o.script_convert = dir
        } else {
          o.script_convert = ""
        }
      }
      "script_convert_custom" => o.script_convert_custom = parse_custom_pairs(val)
      "script_convert_regional" => o.script_convert_regional = option_bool(val)
      "group_bucket_ms" => o.group_bucket_ms = option_i64(val).to_int()
      "time_point_tolerance_ms" => o.time_point_tolerance_ms = option_i64(val).to_int()
      "time_window_ms" => o.time_window_ms = option_i64(val).to_int()
      "max_edit_distance" => o.max_edit_distance = option_i64(val).to_int()
      "max_cosine" => {
        let v = option_i64(val).to_int()
        o.max_cosine = if v < 0 { 0 } else if v > 100 { 100 } else { v }
      }
      "trim_ending" => o.trim_ending = option_bool(val)
      "trim_space" => o.trim_space = option_bool(val)
      "trim_width" => o.trim_width = option_bool(val)
      "dedupe" => {
        let s = ascii_lower_trimmed(val)
        if s == "1" || s == "true" {
          o.dedupe = Some(true)
        } else if s == "0" || s == "false" {
          o.dedupe = Some(false)
        }
      }
      "sort_by_position" => o.sort_by_position = option_bool(val)
      "blacklist_sample_limit" => o.blacklist_sample_limit = option_i64(val).to_int()
      "cross_mode" => o.cross_mode = option_bool(val)
      "strip_count_suffix" => o.strip_count_suffix = option_bool(val)
      "append_count_suffix" => o.append_count_suffix = option_bool(val)
      "count_suffix_format" => if val.length() > 0 { o.count_suffix_format = val }
      "normalize_by_distinct_sources" => o.normalize_by_distinct_sources = option_bool(val)
      "aggregate_likes" => o.aggregate_likes = option_bool(val)
      "inherit_gradient" => o.inherit_gradient = option_bool(val)
      "like_badge_enabled" => o.like_badge_enabled = option_bool(val)
      "like_min_display" => o.like_min_display = option_i64(val).to_int()
      "like_hot_threshold" => o.like_hot_threshold = option_i64(val).to_int()
      "like_platform_hot_thresholds" => o.like_platform_hot_thresholds = parse_platform_thresholds(val)
      "like_normal_icon" => o.like_normal_icon = val
      "like_hot_icon" => o.like_hot_icon = val
      "like_separator" => o.like_separator = val
      "like_compact" => o.like_compact = option_bool(val)
      "max_records" => o.max_records = option_i64(val).to_int()
      "fold_top_bottom" => o.fold_top_bottom = option_bool(val)
      "fold_reverse" => o.fold_reverse = option_bool(val)
      "color_mode" => o.color_mode = ascii_lower_trimmed(val)
      "reset_color_rgb" => match parse_option_rgb(val) {
        Some(c) => o.reset_color_rgb = c
        None => ()
      }
      "color_pool" => o.color_pool = parse_rgb_list(val)
      "preserve_gradient" => o.preserve_gradient = option_bool(val)
      "only_recolor_white" => o.only_recolor_white = option_bool(val)
      "force_recolor_platforms" => o.force_recolor_platforms = split_option_list(val)
      "gradient_skin" => o.gradient_skin = val
      "gradient_colors" => o.gradient_colors = parse_rgb_list(val)
      "gradient_chance" => o.gradient_chance = option_f64(val)
      "gradient_cycle_ms" => o.gradient_cycle_ms = option_i64(val).to_int()
      "random_seed" => o.random_seed = option_u64(val)
      "watermark_text" => o.watermark_text = val
      "watermark_secret" => o.watermark_secret = val
      "watermark_resource_key" => o.watermark_resource_key = val
      "watermark_interval_sec" => o.watermark_interval_sec = option_i64(val).to_int()
      "watermark_first_sec" => o.watermark_first_sec = option_i64(val).to_int()
      "watermark_max" => o.watermark_max = option_i64(val).to_int()
      "watermark_timestamp_ms" => o.watermark_timestamp_ms = option_u64(val)
      "watermark_nonce" => o.watermark_nonce = Some(option_i64(val).to_int())
      "watermark_seed" => o.watermark_seed = option_u64(val)
      _ => ()
    }
  })
  o
}

pub fn parse_align_options(bytes : Bytes) -> LiteAlignOptions {
  let o = LiteAlignOptions::default()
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
          let mut raw_key = @model.decode_utf8_lossy(bytes, ls, eq)
          if raw_key.has_prefix("align.") {
            raw_key = raw_key[6:].to_owned()
          }
          let key = strip_process_prefix(raw_key)
          let val = option_raw_val(bytes, eq + 1, le)
          match key {
            "reference_index" | "reference_batch_index" =>
              o.reference_index = option_i64(val).to_int()
            "min_match_ratio" => o.min_match_ratio = option_f64(val)
            "min_effective_ratio" => o.min_effective_ratio = option_f64(val)
            "min_consensus_ratio" => o.min_consensus_ratio = option_f64(val)
            "offset_threshold_ms" => o.offset_threshold_ms = option_i64(val).to_int()
            "bucket_ms" => o.bucket_ms = option_i64(val).to_int()
            _ => ()
          }
        }
      }
      ls = i + 1
    }
  }
  o
}
