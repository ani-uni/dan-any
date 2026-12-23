fn has_valid_ratio(ratio : Double) -> Bool {
  !ratio.is_nan() && !ratio.is_inf() && ratio > 0.0
}

pub(all) struct LiteBlacklistRuleStats {
  pattern : String
  hit_count : Int
  samples : Array[String]
}

pub(all) struct LiteProcessReport {
  input_count : Int
  timeline_kept_count : Int
  script_converted : Int
  filtered_count : Int
  grouped_count : Int
  output_count : Int
  sampled_dropped : Int
  placement_folded : Int
  color_changed : Int
  gradient_changed : Int
  like_badges_applied : Int
  watermarks_injected : Int
  blacklist_hits : Array[LiteBlacklistRuleStats]
  invalid_patterns : Array[String]
}

fn ratio_from_durations(
  source_ms : UInt64?,
  target_ms : UInt64?,
) -> Double {
  match (source_ms, target_ms) {
    (Some(src), Some(dst)) =>
      if src > 0UL && dst > 0UL {
        dst.to_double() / src.to_double()
      } else {
        1.0
      }
    _ => 1.0
  }
}

fn effective_scale_ratio(opts : LiteProcessOptions) -> Double {
  match opts.scale_ratio {
    Some(ratio) =>
      if has_valid_ratio(ratio) {
        ratio
      } else {
        ratio_from_durations(opts.source_duration_ms, opts.target_duration_ms)
      }
    None => ratio_from_durations(opts.source_duration_ms, opts.target_duration_ms)
  }
}

fn clamp_negative_policy(opts : LiteProcessOptions) -> Bool {
  let p = ascii_lower_trimmed(opts.negative_policy)
  p == "clamp" || p == "clamp_zero" || p == "timeline_negative_clamp_zero"
}

fn timeline_shift_raw(scaled : Double, offset : Int64) -> Int64 {
  let base : Int64 = if scaled >= 9223372036854775000.0 {
    9223372036854775807L
  } else if scaled <= -9223372036854775000.0 {
    -9223372036854775807L
  } else {
    scaled.to_int64()
  }
  if base == 9223372036854775807L && offset >= 0L {
    9223372036854775807L
  } else if base == -9223372036854775807L && offset <= 0L {
    -9223372036854775807L
  } else {
    base + offset
  }
}

fn segment_scale_ratio(scale : Double) -> Double {
  if !scale.is_nan() && !scale.is_inf() && scale > 0.0 {
    scale
  } else {
    1.0
  }
}

pub fn apply_timeline_lite(
  records : Array[@model.LiteRecord],
  opts : LiteProcessOptions,
) -> Array[@model.LiteRecord] {
  let ratio = effective_scale_ratio(opts)
  let clip_start = opts.clip_start_ms.unwrap_or(0U)
  let clip_end = opts.clip_end_ms.unwrap_or(4294967295U)
  let offset = opts.offset_ms
  let clamp_neg = clamp_negative_policy(opts)
  let segments = opts.timeline_segments
  let out : Array[@model.LiteRecord] = []
  for r in records {
    let original = r.position_ms
    if segments.length() > 0 {
      let mut matched : LiteTimelineSegment? = None
      for seg in segments {
        let end = seg.clip_end_ms.unwrap_or(4294967295U)
        if original >= seg.clip_start_ms && original <= end {
          matched = Some(seg)
          break
        }
      }
      match matched {
        None => continue
        Some(seg) => {
          let scaled = ((original - seg.clip_start_ms).to_double() *
            segment_scale_ratio(seg.scale_ratio)).round()
          let raw = timeline_shift_raw(scaled, seg.offset_ms)
          if raw < 0L {
            if clamp_neg {
              out.push(if original != 0U { { ..r, position_ms: 0U } } else { r })
            }
          } else if raw > 4294967295L {
            out.push(
              if original != 4294967295U {
                { ..r, position_ms: 4294967295U }
              } else {
                r
              },
            )
          } else {
            let pos = raw.to_uint()
            out.push(if pos != original { { ..r, position_ms: pos } } else { r })
          }
        }
      }
      continue
    }
    if original < clip_start || original > clip_end {
      continue
    }
    let scaled = (original.to_double() * ratio).round()
    let raw = timeline_shift_raw(scaled, offset)
    if raw < 0L {
      if clamp_neg {
        if original != 0U {
          out.push({ ..r, position_ms: 0U })
        } else {
          out.push(r)
        }
      }
    } else if raw > 4294967295L {
      if original != 4294967295U {
        out.push({ ..r, position_ms: 4294967295U })
      } else {
        out.push(r)
      }
    } else {
      let pos = raw.to_uint()
      if pos != original {
        out.push({ ..r, position_ms: pos })
      } else {
        out.push(r)
      }
    }
  }
  out
}

fn compile_rule_list_lite(raw : String) -> Array[@danregex.CompiledRule] {
  let rules : Array[@danregex.CompiledRule] = []
  for segment in @danregex.split_blocked_words(raw) {
    let parsed = @danregex.parse_blocked_word(segment)
    rules.push(
      @danregex.compile_rule(parsed.pattern, parsed.is_regex, flags=parsed.flags),
    )
  }
  rules
}

fn rule_matches_lite(
  text : String,
  rules : Array[@danregex.CompiledRule],
) -> Bool {
  for rule in rules {
    if rule.pattern.length() > 0 && rule.matches(text) {
      return true
    }
  }
  false
}

fn filter_blocked_words_with_stats_lite(
  records : Array[@model.LiteRecord],
  opts : LiteProcessOptions,
) -> (Array[@model.LiteRecord], Array[LiteBlacklistRuleStats], Array[String]) {
  let invalid_patterns : Array[String] = []
  let whitelist_rules = compile_rule_list_lite(opts.whitelist)
  for rule in whitelist_rules {
    if rule.invalid_regex {
      invalid_patterns.push(rule.pattern)
    }
  }
  let rules = compile_rule_list_lite(opts.blocked_words)
  for rule in rules {
    if rule.invalid_regex {
      invalid_patterns.push(rule.pattern)
    }
  }
  if rules.length() == 0 && opts.min_likes <= 0 {
    return (records, [], invalid_patterns)
  }
  let sample_limit = if opts.blacklist_sample_limit > 0 {
    opts.blacklist_sample_limit
  } else {
    0
  }
  let hit_counts : Array[Int] = Array::make(rules.length(), 0)
  let hit_samples : Array[Array[String]] = Array::makei(rules.length(), fn(_) { [] })
  let out : Array[@model.LiteRecord] = []
  for r in records {
    if opts.min_likes > 0 && r.like_count < opts.min_likes {
      continue
    }
    if opts.keep_whitelist_untouched &&
      rule_matches_lite(r.text, whitelist_rules) {
      out.push(r)
      continue
    }
    let mut blocked = false
    for i in 0..<rules.length() {
      if rules[i].matches(r.text) {
        blocked = true
        hit_counts[i] += 1
        if hit_samples[i].length() < sample_limit {
          hit_samples[i].push(r.text)
        }
      }
    }
    if !blocked {
      out.push(r)
    }
  }
  let hits : Array[LiteBlacklistRuleStats] = []
  for i in 0..<rules.length() {
    hits.push({
      pattern: rules[i].pattern,
      hit_count: hit_counts[i],
      samples: hit_samples[i],
    })
  }
  (out, hits, invalid_patterns)
}

pub fn filter_blocked_words_lite(
  records : Array[@model.LiteRecord],
  opts : LiteProcessOptions,
) -> Array[@model.LiteRecord] {
  filter_blocked_words_with_stats_lite(records, opts).0
}

priv struct LiteGroup {
  members : Array[@model.LiteRecord]
  mut earliest_pos : UInt
}

fn sort_records_by_position_lite(
  records : Array[@model.LiteRecord],
) -> Array[@model.LiteRecord] {
  let n = records.length()
  let indexed : Array[(Int, @model.LiteRecord)] = Array::makei(n, fn(i) { (i, records[i]) })
  indexed.sort_by(fn(a, b) {
    let pa = a.1.position_ms
    let pb = b.1.position_ms
    if pa < pb { -1 }
    else if pa > pb { 1 }
    else if a.0 < b.0 { -1 }
    else if a.0 > b.0 { 1 }
    else { 0 }
  })
  let out : Array[@model.LiteRecord] = []
  for item in indexed {
    out.push(item.1)
  }
  out
}

fn should_dedupe_lite(opts : LiteProcessOptions) -> Bool {
  match opts.dedupe {
    Some(v) => v
    None =>
      opts.group_bucket_ms > 0 || opts.time_point_tolerance_ms > 0 ||
      opts.time_window_ms > 0
  }
}

fn join_source_tags(tags : Array[String]) -> String {
  if tags.length() == 0 {
    return ""
  }
  let sb = StringBuilder()
  for i in 0..<tags.length() {
    if i > 0 {
      sb.write_string("＆")
    }
    sb.write_string(tags[i])
  }
  sb.to_string()
}

pub fn group_dedupe_lite(
  records : Array[@model.LiteRecord],
  opts : LiteProcessOptions,
) -> Array[@model.LiteRecord] {
  if !should_dedupe_lite(opts) {
    return if opts.sort_by_position {
      sort_records_by_position_lite(records)
    } else {
      records
    }
  }
  if uses_advanced_dedupe_lite(opts) {
    return group_dedupe_advanced_lite(records, opts)
  }
  let prepped : Array[@model.LiteRecord] = []
  if opts.strip_count_suffix {
    for r in records {
      let stripped = @danformat.strip_count_suffix(r.text)
      if stripped != r.text {
        prepped.push({ ..r, text: stripped })
      } else {
        prepped.push(r)
      }
    }
  } else {
    for r in records {
      prepped.push(r)
    }
  }
  let bucket_ms = if opts.group_bucket_ms > 0 {
    opts.group_bucket_ms.reinterpret_as_uint()
  } else {
    0U
  }
  let tolerance : Int64 = if opts.time_point_tolerance_ms > 0 {
    opts.time_point_tolerance_ms.to_int64()
  } else {
    0L
  }
  let use_time_point_groups = bucket_ms == 0U && tolerance > 0L
  let ordered = if use_time_point_groups || opts.sort_by_position {
    sort_records_by_position_lite(prepped)
  } else {
    prepped
  }
  let groups : Array[LiteGroup] = []
  let buckets : Map[String, Int] = Map([])
  let mut tp_group = 0
  let mut prev_pos : UInt = 0U
  for i in 0..<ordered.length() {
    let r = ordered[i]
    let base_key = if opts.cross_mode {
      "\{r.text.length()}:\{r.text}"
    } else {
      "\{r.text.length()}:\{r.text}|\{r.placement}"
    }
    let key = if use_time_point_groups {
      if i > 0 && (r.position_ms - prev_pos).to_int64() > tolerance {
        tp_group += 1
      }
      prev_pos = r.position_ms
      "tp\{tp_group}|\{base_key}"
    } else if bucket_ms > 0U {
      "\{base_key}@\{r.position_ms / bucket_ms}"
    } else {
      base_key
    }
    match buckets.get(key) {
      Some(gi) => {
        let g = groups[gi]
        g.members.push(r)
        if r.position_ms < g.earliest_pos {
          g.earliest_pos = r.position_ms
        }
      }
      None => {
        let gi = groups.length()
        groups.push({ members: [r], earliest_pos: r.position_ms })
        buckets[key] = gi
      }
    }
  }
  finalize_lite_groups(groups, opts)
}

fn finalize_lite_groups(
  groups : Array[LiteGroup],
  opts : LiteProcessOptions,
) -> Array[@model.LiteRecord] {
  let group_order : Array[Int] = Array::makei(groups.length(), fn(i) { i })
  group_order.sort_by(fn(a, b) {
    let pa = groups[a].earliest_pos
    let pb = groups[b].earliest_pos
    if pa < pb { -1 }
    else if pa > pb { 1 }
    else if a < b { -1 }
    else if a > b { 1 }
    else { 0 }
  })
  let out : Array[@model.LiteRecord] = []
  for gi in group_order {
    let g = groups[gi]
    let mut first = g.members[0]
    for m in g.members {
      if m.position_ms < first.position_ms {
        first = m
      }
    }
    let member_count = g.members.length()
    let mut source_tag = first.source_tag
    let mut display_count = member_count
    if opts.normalize_by_distinct_sources {
      let seen : Map[String, Int] = Map([])
      let tags : Array[String] = []
      for m in g.members {
        if m.source_tag.length() > 0 && !seen.contains(m.source_tag) {
          seen[m.source_tag] = 1
          tags.push(m.source_tag)
        }
      }
      let distinct = if tags.length() == 0 { 1 } else { tags.length() }
      let v = (member_count.to_double() / distinct.to_double()).round().to_int()
      display_count = if v < 1 { 1 } else { v }
      source_tag = join_source_tags(tags)
    }
    let text = if opts.append_count_suffix &&
      member_count > 1 &&
      display_count > 1 {
      @danformat.format_count_suffix(
        first.text,
        display_count,
        opts.count_suffix_format,
      )
    } else {
      first.text
    }
    let like_count = if opts.aggregate_likes {
      let mut sum = 0
      let mut any = false
      for m in g.members {
        if m.like_count >= 0 {
          sum += m.like_count
          any = true
        }
      }
      if any { sum } else { first.like_count }
    } else {
      first.like_count
    }
    let mut grad_end = first.grad_end_rgb
    if opts.inherit_gradient {
      for m in g.members {
        if m.grad_end_rgb >= 0 {
          grad_end = m.grad_end_rgb
          break
        }
      }
    }
    let flags = if grad_end >= 0 {
      first.flags | @model.FLAG_HAS_GRADIENT
    } else {
      first.flags & (0xFFFFFFFFU ^ @model.FLAG_HAS_GRADIENT)
    }
    out.push(
      {
        ..first,
        position_ms: g.earliest_pos,
        text,
        source_tag,
        like_count,
        grad_end_rgb: grad_end,
        flags,
      },
    )
  }
  out
}

fn uses_advanced_dedupe_lite(opts : LiteProcessOptions) -> Bool {
  opts.time_window_ms > 0 || opts.max_edit_distance > 0 || opts.max_cosine < 100 ||
    opts.whitelist.trim().length() > 0 || !opts.force_rules.is_empty() ||
    opts.trim_ending || opts.trim_space || opts.trim_width
}

fn normalize_compare_text_lite(s : String, opts : LiteProcessOptions) -> String {
  let mut out = s
  if opts.trim_width {
    let sb = StringBuilder()
    for ch in out {
      let cp = ch.to_int()
      if cp >= 0xFF01 && cp <= 0xFF5E {
        sb.write_char((cp - 0xFEE0).to_char().unwrap_or(ch))
      } else {
        sb.write_char(ch)
      }
    }
    out = sb.to_string()
  }
  if opts.trim_space {
    let sb = StringBuilder()
    let mut pending = false
    for ch in out {
      if ch == ' ' || ch == '\t' || ch == '\n' || ch == '\r' {
        pending = true
      } else {
        if pending && sb.to_string().length() > 0 {
          sb.write_char(' ')
        }
        pending = false
        sb.write_char(ch)
      }
    }
    out = sb.to_string()
  }
  if opts.trim_ending {
    let chars = out.to_array()
    let mut end = chars.length()
    while end > 0 {
      let c = chars[end - 1]
      if c == '。' || c == '.' || c == '！' || c == '!' || c == '～' ||
        c == '~' || c == '，' || c == ',' {
        end -= 1
      } else {
        break
      }
    }
    let sb = StringBuilder()
    for i in 0..<end {
      sb.write_char(chars[i])
    }
    out = sb.to_string()
  }
  out
}

fn replace_all_literal(s : String, old : String, rep : String) -> String {
  let old_len = old.length()
  if old_len == 0 || !s.contains(old) {
    return s
  }
  let sb = StringBuilder()
  let mut pos = 0
  let n = s.length()
  while pos < n {
    match s[pos:].find(old) {
      Some(rel) => {
        sb.write_substring(s, pos, rel)
        sb.write_string(rep)
        pos += rel + old_len
      }
      None => {
        sb.write_substring(s, pos, n - pos)
        break
      }
    }
  }
  sb.to_string()
}

fn apply_force_rules_lite(s : String, opts : LiteProcessOptions) -> String {
  let mut out = s
  for (pattern, replacement, is_regex, flags) in opts.force_rules {
    if pattern.length() == 0 {
      continue
    }
    if is_regex {
      let compiled = @danregex.compile_rule(pattern, true, flags=flags)
      match compiled.regex {
        Some(re) =>
          if re.is_match(out) {
            out = re.replace_all(out, replacement)
          }
        None => ()
      }
    } else {
      out = replace_all_literal(out, pattern, replacement)
    }
  }
  out
}

fn prepare_compare_text_lite(s : String, opts : LiteProcessOptions) -> String {
  let stripped = if opts.strip_count_suffix {
    @danformat.strip_count_suffix(s)
  } else {
    s
  }
  apply_force_rules_lite(normalize_compare_text_lite(stripped, opts), opts)
}

fn edit_distance_lite(a : String, b : String, limit : Int) -> Int {
  let ac = a.to_array()
  let bc = b.to_array()
  let n = ac.length()
  let m = bc.length()
  if n > m + limit || m > n + limit {
    return limit + 1
  }
  let prev : Array[Int] = Array::makei(m + 1, fn(i) { i })
  let curr : Array[Int] = Array::make(m + 1, 0)
  for i in 1..=n {
    curr[0] = i
    let ca = ac[i - 1]
    for j in 1..=m {
      let cost = if ca == bc[j - 1] { 0 } else { 1 }
      let v1 = curr[j - 1] + 1
      let v2 = prev[j] + 1
      let v3 = prev[j - 1] + cost
      let mut best = if v1 < v2 { v1 } else { v2 }
      if v3 < best {
        best = v3
      }
      curr[j] = best
    }
    for j in 0..=m {
      prev[j] = curr[j]
    }
  }
  prev[m]
}

fn build_2gram_vec_lite(s : String) -> (Map[UInt64, UInt], UInt) {
  let vec : Map[UInt64, UInt] = Map([])
  let mut prev : UInt64 = 0UL
  let mut has_prev = false
  for ch in s {
    let cur = ch.to_int().to_uint64()
    if has_prev {
      let key = (prev << 32) | cur
      vec[key] = match vec.get(key) {
        Some(v) => v + 1U
        None => 1U
      }
    }
    prev = cur
    has_prev = true
  }
  let mut sq : UInt = 0U
  for _, cnt in vec {
    sq += cnt * cnt
  }
  (vec, sq)
}

fn cosine_2gram_lite(
  va : Map[UInt64, UInt],
  na : UInt,
  vb : Map[UInt64, UInt],
  nb : UInt,
) -> Int {
  if na == 0U || nb == 0U {
    return 0
  }
  let (small, large) = if va.length() <= vb.length() {
    (va, vb)
  } else {
    (vb, va)
  }
  let mut dot : UInt = 0U
  for g, cnt in small {
    match large.get(g) {
      Some(c2) => dot += cnt * c2
      None => ()
    }
  }
  if dot == 0U {
    return 0
  }
  let lhs = 10000UL * dot.to_uint64() * dot.to_uint64()
  let rhs = na.to_uint64() * nb.to_uint64()
  let sq = lhs / rhs
  let mut lo : UInt = 0U
  let mut hi : UInt = 100U
  while lo < hi {
    let mid = (lo + hi + 1U) / 2U
    let m64 = mid.to_uint64()
    if m64 * m64 <= sq {
      lo = mid
    } else {
      hi = mid - 1U
    }
  }
  lo.reinterpret_as_int()
}

priv struct LiteClusterFeat {
  norm : String
  pos : UInt
  mode : Int32
  grams : Map[UInt64, UInt]
  gram_norm_sq : UInt
}

fn make_cluster_feat_lite(
  r : @model.LiteRecord,
  opts : LiteProcessOptions,
) -> LiteClusterFeat {
  let norm = prepare_compare_text_lite(r.text, opts)
  let (grams, gram_norm_sq) = if opts.max_cosine < 100 {
    build_2gram_vec_lite(norm)
  } else {
    (Map([]), 0U)
  }
  { norm, pos: r.position_ms, mode: r.placement, grams, gram_norm_sq }
}

fn similar_feat_lite(
  a : LiteClusterFeat,
  b : LiteClusterFeat,
  opts : LiteProcessOptions,
) -> Bool {
  if a.norm == b.norm {
    return true
  }
  if opts.max_edit_distance > 0 &&
    edit_distance_lite(a.norm, b.norm, opts.max_edit_distance) <=
    opts.max_edit_distance {
    return true
  }
  if opts.max_cosine < 100 &&
    cosine_2gram_lite(
      a.grams,
      a.gram_norm_sq,
      b.grams,
      b.gram_norm_sq,
    ) >= opts.max_cosine {
    return true
  }
  false
}

priv struct LiteAdvCluster {
  members : Array[@model.LiteRecord]
  feats : Array[LiteClusterFeat]
  mut earliest_pos : UInt
  group_id : Int
}

fn adv_cluster_insert(
  clusters : Array[LiteAdvCluster],
  r : @model.LiteRecord,
  fr : LiteClusterFeat,
  whitelist_hit : Bool,
  opts : LiteProcessOptions,
  bucket_ms : UInt,
  restrict_group : Bool,
  group_id : Int,
) -> Unit {
  if whitelist_hit {
    clusters.push({ members: [r], feats: [fr], earliest_pos: r.position_ms, group_id })
    return
  }
  let mut target = -1
  let pos_i64 = fr.pos.to_int64()
  let window_i64 = opts.time_window_ms.to_int64()
  for i in 0..<clusters.length() {
    let c = clusters[i]
    if restrict_group && c.group_id != group_id {
      continue
    }
    let last_pos = c.feats[c.feats.length() - 1].pos
    if !restrict_group {
      if bucket_ms > 0U {
        if fr.pos / bucket_ms != last_pos / bucket_ms {
          continue
        }
        if opts.time_window_ms > 0 &&
          pos_i64 - last_pos.to_int64() > window_i64 {
          continue
        }
      } else if pos_i64 - last_pos.to_int64() > window_i64 {
        continue
      }
    }
    for fm in c.feats {
      if !opts.cross_mode && fm.mode != fr.mode {
        continue
      }
      if similar_feat_lite(fm, fr, opts) {
        target = i
        break
      }
    }
    if target >= 0 {
      break
    }
  }
  if target >= 0 {
    let c = clusters[target]
    c.members.push(r)
    c.feats.push(fr)
    if r.position_ms < c.earliest_pos {
      c.earliest_pos = r.position_ms
    }
  } else {
    clusters.push({
      members: [r],
      feats: [fr],
      earliest_pos: r.position_ms,
      group_id: if restrict_group { group_id } else { 0 },
    })
  }
}

fn sort_records_and_feats_lite(
  records : Array[@model.LiteRecord],
  feats : Array[LiteClusterFeat],
) -> (Array[@model.LiteRecord], Array[LiteClusterFeat]) {
  let n = records.length()
  let order : Array[Int] = Array::makei(n, fn(i) { i })
  order.sort_by(fn(a, b) {
    let pa = records[a].position_ms
    let pb = records[b].position_ms
    if pa < pb { -1 }
    else if pa > pb { 1 }
    else if a < b { -1 }
    else if a > b { 1 }
    else { 0 }
  })
  let out_r : Array[@model.LiteRecord] = []
  let out_f : Array[LiteClusterFeat] = []
  for i in order {
    out_r.push(records[i])
    out_f.push(feats[i])
  }
  (out_r, out_f)
}

fn group_dedupe_advanced_lite(
  records : Array[@model.LiteRecord],
  opts : LiteProcessOptions,
) -> Array[@model.LiteRecord] {
  let prepped : Array[@model.LiteRecord] = []
  if opts.strip_count_suffix {
    for r in records {
      let stripped = @danformat.strip_count_suffix(r.text)
      if stripped != r.text {
        prepped.push({ ..r, text: stripped })
      } else {
        prepped.push(r)
      }
    }
  } else {
    for r in records {
      prepped.push(r)
    }
  }
  let feats : Array[LiteClusterFeat] = []
  for r in prepped {
    feats.push(make_cluster_feat_lite(r, opts))
  }
  let whitelist_rules = compile_rule_list_lite(opts.whitelist)
  let bucket_ms = if opts.group_bucket_ms > 0 {
    opts.group_bucket_ms.reinterpret_as_uint()
  } else {
    0U
  }
  let tolerance = if opts.time_point_tolerance_ms > 0 {
    opts.time_point_tolerance_ms.to_int64()
  } else {
    0L
  }
  let tolerance_mode = opts.time_window_ms <= 0 && bucket_ms == 0U && tolerance > 0L
  let clusters : Array[LiteAdvCluster] = []
  if tolerance_mode {
    let (ordered, ordered_feats) = sort_records_and_feats_lite(prepped, feats)
    let mut gid = 0
    let mut has_prev = false
    let mut prev_pos : UInt = 0U
    for i in 0..<ordered.length() {
      let pos = ordered[i].position_ms
      if has_prev && (pos.to_int64() - prev_pos.to_int64()) > tolerance {
        gid += 1
      }
      prev_pos = pos
      has_prev = true
      let whitelisted = opts.keep_whitelist_untouched &&
        rule_matches_lite(ordered[i].text, whitelist_rules)
      adv_cluster_insert(
        clusters, ordered[i], ordered_feats[i], whitelisted, opts, 0U, true, gid,
      )
    }
  } else {
    let ordered = if opts.time_window_ms > 0 || opts.sort_by_position {
      sort_records_and_feats_lite(prepped, feats)
    } else {
      (prepped, feats)
    }
    for i in 0..<ordered.0.length() {
      let whitelisted = opts.keep_whitelist_untouched &&
        rule_matches_lite(ordered.0[i].text, whitelist_rules)
      adv_cluster_insert(
        clusters,
        ordered.0[i],
        ordered.1[i],
        whitelisted,
        opts,
        bucket_ms,
        false,
        0,
      )
    }
  }
  let groups : Array[LiteGroup] = []
  for c in clusters {
    groups.push({ members: c.members, earliest_pos: c.earliest_pos })
  }
  finalize_lite_groups(groups, opts)
}

fn apply_like_badges_count_lite(
  records : Array[@model.LiteRecord],
  opts : LiteProcessOptions,
) -> (Array[@model.LiteRecord], Int) {
  if !opts.like_badge_enabled {
    return (records, 0)
  }
  let out : Array[@model.LiteRecord] = []
  let mut applied = 0
  for r in records {
    let threshold = match opts.like_platform_hot_thresholds.get(r.source_tag) {
      Some(v) => v
      None => opts.like_hot_threshold
    }
    match @danformat.format_like_badge(
      r.like_count,
      opts.like_min_display,
      threshold,
      opts.like_normal_icon,
      opts.like_hot_icon,
      opts.like_separator,
      opts.like_compact,
    ) {
      Some(badge) => {
        out.push({ ..r, text: "\{r.text}\{badge}" })
        applied += 1
      }
      None => out.push(r)
    }
  }
  (out, applied)
}

pub fn apply_like_badges_lite(
  records : Array[@model.LiteRecord],
  opts : LiteProcessOptions,
) -> Array[@model.LiteRecord] {
  apply_like_badges_count_lite(records, opts).0
}

priv struct Xorshift64Star {
  mut state : UInt64
}

fn new_xorshift64(seed : UInt64) -> Xorshift64Star {
  let s = if seed == 0UL { 0x9E3779B97F4A7C15UL } else { seed }
  { state: s }
}

fn Xorshift64Star::next_u64(self : Xorshift64Star) -> UInt64 {
  let mut x = self.state
  x = x ^ (x >> 12)
  x = x ^ (x << 25)
  x = x ^ (x >> 27)
  self.state = x
  x * 0x2545F4914F6CDD1DUL
}

fn Xorshift64Star::next_unit(self : Xorshift64Star) -> Double {
  let top = self.next_u64() >> 11
  top.to_double() / 9007199254740992.0
}

pub fn sample_records_lite(
  records : Array[@model.LiteRecord],
  max_records : Int,
) -> Array[@model.LiteRecord] {
  let total = records.length()
  if max_records <= 0 || max_records >= total || total == 0 {
    return records
  }
  let order : Array[Int] = Array::makei(total, fn(i) { i })
  order.sort_by(fn(a, b) {
    let pa = records[a].position_ms
    let pb = records[b].position_ms
    if pa < pb { -1 }
    else if pa > pb { 1 }
    else if a < b { -1 }
    else if a > b { 1 }
    else { 0 }
  })
  let out : Array[@model.LiteRecord] = []
  for i in 0..<max_records {
    let raw = (i.to_int64() * total.to_int64() / max_records.to_int64()).to_int()
    let idx = if raw < 0 { 0 } else if raw >= total { total - 1 } else { raw }
    out.push(records[order[idx]])
  }
  out
}

fn resolve_gradient_stops(opts : LiteProcessOptions) -> Array[UInt] {
  if opts.gradient_colors.length() > 0 {
    return opts.gradient_colors
  }
  let skin = opts.gradient_skin.trim().to_owned()
  if skin.length() > 0 {
    match @danformat.resolve_gradient_skin(skin) {
      Some(stops) => return stops
      None => ()
    }
  }
  []
}

priv struct DisplayTransformStats {
  sampled_dropped : Int
  placement_folded : Int
  color_changed : Int
  gradient_changed : Int
}

fn apply_display_transform_with_stats_lite(
  records : Array[@model.LiteRecord],
  opts : LiteProcessOptions,
) -> (Array[@model.LiteRecord], DisplayTransformStats) {
  let sampled = sample_records_lite(records, opts.max_records)
  let sampled_dropped = records.length() - sampled.length()
  let mut placement_folded = 0
  let mut color_changed = 0
  let mut gradient_changed = 0
  let mode = ascii_lower_trimmed(opts.color_mode)
  let stops = resolve_gradient_stops(opts)
  let rng = new_xorshift64(opts.random_seed)
  let chance = if opts.gradient_chance.is_nan() {
    0.0
  } else if opts.gradient_chance < 0.0 {
    0.0
  } else if opts.gradient_chance > 1.0 {
    1.0
  } else {
    opts.gradient_chance
  }
  let out : Array[@model.LiteRecord] = []
  for r in sampled {
    let mut placement = r.placement
    if opts.fold_top_bottom &&
      (placement == @model.PLACEMENT_TOP || placement == @model.PLACEMENT_BOTTOM) {
      placement = @model.PLACEMENT_SCROLL_RTL
    }
    if opts.fold_reverse && placement == @model.PLACEMENT_SCROLL_LTR {
      placement = @model.PLACEMENT_SCROLL_RTL
    }
    let mut color = r.color_rgb
    let mut grad = r.grad_end_rgb
    let mut flags = r.flags
    if mode == "reset" {
      color = opts.reset_color_rgb & 0xFFFFFFU
      if !opts.preserve_gradient {
        grad = -1
        flags = flags & (0xFFFFFFFFU ^ @model.FLAG_HAS_GRADIENT)
      }
    } else if mode == "palette" {
      let has_grad = r.grad_end_rgb >= 0
      let forced = opts.force_recolor_platforms.contains(r.source_tag)
      let allow = if forced {
        true
      } else {
        !(opts.preserve_gradient && has_grad) &&
        !(opts.only_recolor_white && color != 0xFFFFFFU)
      }
      if allow {
        let u = rng.next_unit()
        let mut new_color : UInt? = None
        let mut chosen_gradient = false
        if stops.length() >= 2 && chance > 0.0 && u < chance {
          let cycle : UInt = if opts.gradient_cycle_ms > 0 {
            opts.gradient_cycle_ms.reinterpret_as_uint()
          } else {
            60000U
          }
          let t = (r.position_ms % cycle).to_double() / cycle.to_double()
          new_color = Some(@danformat.sample_gradient_rgb(stops, t) & 0xFFFFFFU)
          chosen_gradient = true
        }
        if !chosen_gradient && opts.color_pool.length() > 0 {
          let len = opts.color_pool.length().to_uint64()
          let idx = (rng.next_u64() % len).to_int()
          new_color = Some(opts.color_pool[idx] & 0xFFFFFFU)
        }
        match new_color {
          Some(c) => color = c
          None => ()
        }
      }
    }
    if placement != r.placement {
      placement_folded += 1
    }
    if color != r.color_rgb {
      color_changed += 1
    }
    if grad != r.grad_end_rgb || flags != r.flags {
      gradient_changed += 1
    }
    if placement != r.placement || color != r.color_rgb ||
      grad != r.grad_end_rgb || flags != r.flags {
      out.push({ ..r, placement, color_rgb: color, grad_end_rgb: grad, flags })
    } else {
      out.push(r)
    }
  }
  (out, { sampled_dropped, placement_folded, color_changed, gradient_changed })
}

pub fn apply_display_transform_lite(
  records : Array[@model.LiteRecord],
  opts : LiteProcessOptions,
) -> Array[@model.LiteRecord] {
  apply_display_transform_with_stats_lite(records, opts).0
}

priv struct WmCandidate {
  index : Int
  text : String
  position_ms : UInt
}

fn next_xorshift32(state : UInt) -> UInt {
  let mut s = if state == 0U { 0x9E3779B9U } else { state }
  s = s ^ (s << 13)
  s = s ^ (s >> 17)
  s = s ^ (s << 5)
  s
}

fn wm_resolve_interval(sec : Int) -> Int {
  if sec <= 0 {
    300
  } else if sec < 30 {
    30
  } else if sec > 1800 {
    1800
  } else {
    sec
  }
}

fn wm_resolve_first(sec : Int) -> Int {
  if sec <= 0 {
    5
  } else if sec > 2147483647 {
    2147483647
  } else {
    sec
  }
}

fn wm_resolve_max(n : Int) -> Int {
  if n <= 0 { 200 } else { n }
}

fn truncate_wm_chars(text : String, limit : Int) -> String {
  let chars = text.to_array()
  if chars.length() <= limit {
    return text
  }
  let sb = StringBuilder()
  for i in 0..<limit {
    sb.write_char(chars[i])
  }
  sb.to_string()
}

fn inject_watermarks_count_lite(
  records : Array[@model.LiteRecord],
  opts : LiteProcessOptions,
) -> (Array[@model.LiteRecord], Int) {
  let sanitized = @danwatermark.sanitize_watermark_text(opts.watermark_text)
  if sanitized.to_array().length() < 2 {
    return (records, 0)
  }
  let watermark_text = truncate_wm_chars(sanitized, 60)
  let candidates : Array[WmCandidate] = []
  for i in 0..<records.length() {
    let r = records[i]
    if r.text.length() > 0 {
      candidates.push({
        index: i,
        text: r.text,
        position_ms: r.position_ms,
      })
    }
  }
  candidates.sort_by(fn(a, b) {
    if a.position_ms < b.position_ms { -1 }
    else if a.position_ms > b.position_ms { 1 }
    else if a.index < b.index { -1 }
    else if a.index > b.index { 1 }
    else { 0 }
  })
  let timestamp_ms = opts.watermark_timestamp_ms
  let random_seed = opts.watermark_seed
  let ts_lo = timestamp_ms.to_uint()
  let rs_lo = random_seed.to_uint()
  let nonce_value : UInt = match opts.watermark_nonce {
    Some(n) => (n & 0xFFFF).reinterpret_as_uint()
    None => {
      let mixed = rs_lo ^ ts_lo
      ((mixed >> 8) ^ mixed) & 0xFFFFU
    }
  }
  let nonce_hi = ((nonce_value >> 8) & 0xFFU).to_byte()
  let nonce_lo = (nonce_value & 0xFFU).to_byte()
  let seed = ((nonce_hi.to_uint() << 8) | nonce_lo.to_uint()) ^ ts_lo ^ rs_lo
  let mut max_time_ms : UInt = 0U
  for cand in candidates {
    if cand.position_ms > max_time_ms {
      max_time_ms = cand.position_ms
    }
  }
  let interval_sec = wm_resolve_interval(opts.watermark_interval_sec)
  let first_sec = wm_resolve_first(opts.watermark_first_sec)
  let max_watermarks = wm_resolve_max(opts.watermark_max)
  let (targets, sched_state) = @danwatermark.create_schedule(
    max_time_ms,
    interval_sec,
    first_sec,
    max_watermarks,
    seed,
  )
  let payload = @danwatermark.build_trace_payload(
    opts.watermark_secret,
    opts.watermark_resource_key,
    timestamp_ms.reinterpret_as_int64(),
    nonce_hi,
    nonce_lo,
  )
  let replacements : Array[String?] = Array::make(records.length(), None)
  let used : Array[Bool] = Array::make(candidates.length(), false)
  let mut prng_state = sched_state
  let mut injected_count = 0
  for ti in 0..<targets.length() {
    let target = targets[ti]
    let mut picked : Int? = None
    for ci in 0..<candidates.length() {
      if used[ci] {
        continue
      }
      if candidates[ci].position_ms >= target {
        picked = Some(ci)
        break
      }
    }
    if picked is None && ti == 0 {
      for ci in 0..<candidates.length() {
        if !used[ci] {
          picked = Some(ci)
          break
        }
      }
    }
    match picked {
      Some(ci) => {
        used[ci] = true
        let cand = candidates[ci]
        let (visible, after_obf) = @danwatermark.obfuscate_visible_text(
          watermark_text,
          prng_state,
        )
        prng_state = next_xorshift32(after_obf)
        let prefix = (prng_state & 1U) == 0U
        let injected = @danwatermark.inject_into_text(
          cand.text,
          visible,
          payload,
          prefix,
        )
        replacements[cand.index] = Some(injected)
        injected_count += 1
      }
      None => ()
    }
  }
  if injected_count == 0 {
    return (records, 0)
  }
  let out : Array[@model.LiteRecord] = []
  for i in 0..<records.length() {
    let r = records[i]
    match replacements[i] {
      Some(text) => out.push({ ..r, text })
      None => out.push(r)
    }
  }
  (out, injected_count)
}

pub fn inject_watermarks_lite(
  records : Array[@model.LiteRecord],
  opts : LiteProcessOptions,
) -> Array[@model.LiteRecord] {
  inject_watermarks_count_lite(records, opts).0
}

fn write_report_int(buf : Buffer, v : Int) -> Unit {
  if v < 0 {
    buf.write_byte(b'-')
    @model.write_u64_ascii(buf, (-v).to_int64().reinterpret_as_uint64())
  } else {
    @model.write_u64_ascii(buf, v.to_int64().reinterpret_as_uint64())
  }
}

pub fn encode_process_report_json(report : LiteProcessReport) -> String {
  let buf = Buffer(capacity=256)
  buf.write_string_utf8("{\"input_count\":")
  write_report_int(buf, report.input_count)
  buf.write_string_utf8(",\"timeline_kept_count\":")
  write_report_int(buf, report.timeline_kept_count)
  buf.write_string_utf8(",\"script_converted\":")
  write_report_int(buf, report.script_converted)
  buf.write_string_utf8(",\"filtered_count\":")
  write_report_int(buf, report.filtered_count)
  buf.write_string_utf8(",\"grouped_count\":")
  write_report_int(buf, report.grouped_count)
  buf.write_string_utf8(",\"output_count\":")
  write_report_int(buf, report.output_count)
  buf.write_string_utf8(",\"sampled_dropped\":")
  write_report_int(buf, report.sampled_dropped)
  buf.write_string_utf8(",\"placement_folded\":")
  write_report_int(buf, report.placement_folded)
  buf.write_string_utf8(",\"color_changed\":")
  write_report_int(buf, report.color_changed)
  buf.write_string_utf8(",\"gradient_changed\":")
  write_report_int(buf, report.gradient_changed)
  buf.write_string_utf8(",\"like_badges_applied\":")
  write_report_int(buf, report.like_badges_applied)
  buf.write_string_utf8(",\"watermarks_injected\":")
  write_report_int(buf, report.watermarks_injected)
  buf.write_string_utf8(",\"blacklist_hits\":[")
  for i in 0..<report.blacklist_hits.length() {
    if i > 0 {
      buf.write_byte(b',')
    }
    let h = report.blacklist_hits[i]
    buf.write_string_utf8("{\"pattern\":")
    @model.write_json_escaped(buf, h.pattern)
    buf.write_string_utf8(",\"hit_count\":")
    write_report_int(buf, h.hit_count)
    buf.write_string_utf8(",\"samples\":[")
    for j in 0..<h.samples.length() {
      if j > 0 {
        buf.write_byte(b',')
      }
      @model.write_json_escaped(buf, h.samples[j])
    }
    buf.write_string_utf8("]}")
  }
  buf.write_string_utf8("],\"invalid_patterns\":[")
  for i in 0..<report.invalid_patterns.length() {
    if i > 0 {
      buf.write_byte(b',')
    }
    @model.write_json_escaped(buf, report.invalid_patterns[i])
  }
  buf.write_string_utf8("]}")
  let bytes = buf.to_bytes()
  @model.decode_utf8_lossy(bytes, 0, bytes.length())
}

pub fn process_lite_with_report(
  records : Array[@model.LiteRecord],
  opts : LiteProcessOptions,
) -> (Array[@model.LiteRecord], LiteProcessReport) {
  let r1 = apply_timeline_lite(records, opts)
  let (r1_sc, script_converted) = apply_script_convert_lite(r1, opts)
  let (r2, blacklist_hits, invalid_patterns) =
    filter_blocked_words_with_stats_lite(r1_sc, opts)
  let r3 = group_dedupe_lite(r2, opts)
  let (r4, like_badges_applied) = apply_like_badges_count_lite(r3, opts)
  let (r5, display_stats) = apply_display_transform_with_stats_lite(r4, opts)
  let (r6, watermarks_injected) = inject_watermarks_count_lite(r5, opts)
  let report = {
    input_count: records.length(),
    timeline_kept_count: r1.length(),
    script_converted,
    filtered_count: r2.length(),
    grouped_count: r3.length(),
    output_count: r6.length(),
    sampled_dropped: display_stats.sampled_dropped,
    placement_folded: display_stats.placement_folded,
    color_changed: display_stats.color_changed,
    gradient_changed: display_stats.gradient_changed,
    like_badges_applied,
    watermarks_injected,
    blacklist_hits,
    invalid_patterns,
  }
  (r6, report)
}

pub fn process_lite(
  records : Array[@model.LiteRecord],
  opts : LiteProcessOptions,
) -> Array[@model.LiteRecord] {
  process_lite_with_report(records, opts).0
}

fn empty_stage_report(input_count : Int, output_count : Int) -> LiteProcessReport {
  {
    input_count,
    timeline_kept_count: input_count,
    script_converted: 0,
    filtered_count: input_count,
    grouped_count: input_count,
    output_count,
    sampled_dropped: 0,
    placement_folded: 0,
    color_changed: 0,
    gradient_changed: 0,
    like_badges_applied: 0,
    watermarks_injected: 0,
    blacklist_hits: [],
    invalid_patterns: [],
  }
}

pub fn run_timeline_lite(
  records : Array[@model.LiteRecord],
  opts : LiteProcessOptions,
) -> (Array[@model.LiteRecord], LiteProcessReport) {
  let out = apply_timeline_lite(records, opts)
  let base = empty_stage_report(records.length(), out.length())
  (out, { ..base, timeline_kept_count: out.length(), filtered_count: out.length(), grouped_count: out.length() })
}

pub fn run_script_convert_lite(
  records : Array[@model.LiteRecord],
  opts : LiteProcessOptions,
) -> (Array[@model.LiteRecord], LiteProcessReport) {
  let (out, script_converted) = apply_script_convert_lite(records, opts)
  let base = empty_stage_report(records.length(), out.length())
  (out, { ..base, script_converted })
}

pub fn run_detaolu_lite(
  records : Array[@model.LiteRecord],
  opts : LiteProcessOptions,
) -> (Array[@model.LiteRecord], LiteProcessReport) {
  let (r2, blacklist_hits, invalid_patterns) = filter_blocked_words_with_stats_lite(records, opts)
  let r3 = group_dedupe_lite(r2, opts)
  let base = empty_stage_report(records.length(), r3.length())
  (r3, { ..base, filtered_count: r2.length(), grouped_count: r3.length(), blacklist_hits, invalid_patterns })
}

pub fn run_transform_lite(
  records : Array[@model.LiteRecord],
  opts : LiteProcessOptions,
) -> (Array[@model.LiteRecord], LiteProcessReport) {
  let (r4, like_badges_applied) = apply_like_badges_count_lite(records, opts)
  let (r5, display_stats) = apply_display_transform_with_stats_lite(r4, opts)
  let base = empty_stage_report(records.length(), r5.length())
  (
    r5,
    {
      ..base,
      sampled_dropped: display_stats.sampled_dropped,
      placement_folded: display_stats.placement_folded,
      color_changed: display_stats.color_changed,
      gradient_changed: display_stats.gradient_changed,
      like_badges_applied,
    },
  )
}

pub fn run_watermark_inject_lite(
  records : Array[@model.LiteRecord],
  opts : LiteProcessOptions,
) -> (Array[@model.LiteRecord], LiteProcessReport) {
  let (out, watermarks_injected) = inject_watermarks_count_lite(records, opts)
  let base = empty_stage_report(records.length(), out.length())
  (out, { ..base, watermarks_injected })
}
