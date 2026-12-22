fn has_valid_ratio(ratio : Double) -> Bool {
  !ratio.is_nan() && !ratio.is_inf() && ratio > 0.0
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
  let p = opts.negative_policy.trim().to_lower()
  p == "clamp" || p == "clamp_zero" || p == "timeline_negative_clamp_zero"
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
  let out : Array[@model.LiteRecord] = []
  for r in records {
    let original = r.position_ms
    if original < clip_start || original > clip_end {
      continue
    }
    let scaled = (original.to_double() * ratio).round()
    let base : Int64 = if scaled >= 9223372036854775000.0 {
      9223372036854775807L
    } else if scaled <= -9223372036854775000.0 {
      -9223372036854775807L
    } else {
      scaled.to_int64()
    }
    let raw : Int64 = if base == 9223372036854775807L && offset >= 0L {
      9223372036854775807L
    } else if base == -9223372036854775807L && offset <= 0L {
      -9223372036854775807L
    } else {
      base + offset
    }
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

pub fn filter_blocked_words_lite(
  records : Array[@model.LiteRecord],
  opts : LiteProcessOptions,
) -> Array[@model.LiteRecord] {
  if opts.blocked_words.trim().length() == 0 {
    return records
  }
  let rules : Array[@danregex.CompiledRule] = []
  for segment in @danregex.split_blocked_words(opts.blocked_words) {
    let parsed = @danregex.parse_blocked_word(segment)
    rules.push(
      @danregex.compile_rule(parsed.pattern, parsed.is_regex, flags=parsed.flags),
    )
  }
  if rules.length() == 0 {
    return records
  }
  let out : Array[@model.LiteRecord] = []
  for r in records {
    let mut blocked = false
    for rule in rules {
      if rule.matches(r.text) {
        blocked = true
        break
      }
    }
    if !blocked {
      out.push(r)
    }
  }
  out
}

priv struct LiteGroup {
  members : Array[@model.LiteRecord]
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
  let groups : Array[LiteGroup] = []
  let buckets : Map[String, Array[Int]] = Map([])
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
  for r in prepped {
    let base_key = if opts.cross_mode {
      "\{r.text.length()}:\{r.text}"
    } else {
      "\{r.text.length()}:\{r.text}|\{r.placement}"
    }
    let key = if bucket_ms > 0U {
      let bucket = r.position_ms / bucket_ms
      "\{base_key}@\{bucket}"
    } else {
      base_key
    }
    let candidates = match buckets.get(key) {
      Some(v) => v
      None => {
        let fresh : Array[Int] = []
        buckets[key] = fresh
        fresh
      }
    }
    let mut target = -1
    for gi in candidates {
      if bucket_ms > 0U {
        target = gi
        break
      }
      let anchor = groups[gi].members[0].position_ms
      let diff : Int64 = if r.position_ms > anchor {
        (r.position_ms - anchor).to_int64()
      } else {
        (anchor - r.position_ms).to_int64()
      }
      if diff <= tolerance {
        target = gi
        break
      }
    }
    if target >= 0 {
      groups[target].members.push(r)
    } else {
      let idx = groups.length()
      groups.push({ members: [r] })
      candidates.push(idx)
    }
  }
  let out : Array[@model.LiteRecord] = []
  for g in groups {
    let first = g.members[0]
    let member_count = g.members.length()
    let mut source_tag = first.source_tag
    let mut display_count = member_count
    if opts.normalize_by_distinct_sources {
      let seen : Map[String, Bool] = Map([])
      let tags : Array[String] = []
      for m in g.members {
        if m.source_tag.length() > 0 && !seen.contains(m.source_tag) {
          seen[m.source_tag] = true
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

pub fn apply_like_badges_lite(
  records : Array[@model.LiteRecord],
  opts : LiteProcessOptions,
) -> Array[@model.LiteRecord] {
  if !opts.like_badge_enabled {
    return records
  }
  let out : Array[@model.LiteRecord] = []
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
      Some(badge) => out.push({ ..r, text: "\{r.text}\{badge}" })
      None => out.push(r)
    }
  }
  out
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

pub fn apply_display_transform_lite(
  records : Array[@model.LiteRecord],
  opts : LiteProcessOptions,
) -> Array[@model.LiteRecord] {
  let sampled = sample_records_lite(records, opts.max_records)
  let mode = opts.color_mode.trim().to_lower()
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
    if placement != r.placement || color != r.color_rgb ||
      grad != r.grad_end_rgb || flags != r.flags {
      out.push({ ..r, placement, color_rgb: color, grad_end_rgb: grad, flags })
    } else {
      out.push(r)
    }
  }
  out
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

pub fn inject_watermarks_lite(
  records : Array[@model.LiteRecord],
  opts : LiteProcessOptions,
) -> Array[@model.LiteRecord] {
  let sanitized = @danwatermark.sanitize_watermark_text(opts.watermark_text)
  if sanitized.to_array().length() < 2 {
    return records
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
      if ti == 0 || candidates[ci].position_ms >= target {
        picked = Some(ci)
        break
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
    return records
  }
  let out : Array[@model.LiteRecord] = []
  for i in 0..<records.length() {
    let r = records[i]
    match replacements[i] {
      Some(text) => out.push({ ..r, text })
      None => out.push(r)
    }
  }
  out
}

pub fn process_lite(
  records : Array[@model.LiteRecord],
  opts : LiteProcessOptions,
) -> Array[@model.LiteRecord] {
  let r1 = apply_timeline_lite(records, opts)
  let r2 = filter_blocked_words_lite(r1, opts)
  let r3 = group_dedupe_lite(r2, opts)
  let r4 = apply_like_badges_lite(r3, opts)
  let r5 = apply_display_transform_lite(r4, opts)
  inject_watermarks_lite(r5, opts)
}
