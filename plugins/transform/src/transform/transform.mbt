const TRANSFORM_PLUGIN_ID : String = "dan_any.plugin.transform"

const TRANSFORM_ALGO_ID : String = "dan_any.plugin.transform"

const TRANSFORM_ALGO_VERSION : String = "1"

const LIKE_COUNT_RAW_ALGO_ID : String = "dan_any.signal.like_count.raw"

const LIKE_COUNT_ALGO_ID : String = "dan_any.signal.like_count"

const LIKE_BADGE_DEFAULT_MIN_DISPLAY : Int = 5

const LIKE_BADGE_DEFAULT_HOT_THRESHOLD : Int = 1000

///| 输出：变换后的批次 + 统计报告
pub(all) struct TransformOutcome {
  batch : @v3.DanmakuBundle
  report : @v3.TransformReport
}

///| 位置毫秒（缺失视为 0）
fn position_of(r : @v3.DanmakuRecord) -> UInt {
  match r.data {
    Some(d) =>
      match d.time {
        Some(t) => t.position_ms
        None => 0U
      }
    None => 0U
  }
}

priv struct Xorshift64Star {
  mut state : UInt64
}

fn new_prng(seed : UInt64) -> Xorshift64Star {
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

fn lerp_channel(a : UInt, b : UInt, t : Double) -> UInt {
  let v = a.to_double() + (b.to_double() - a.to_double()) * t
  let iv = v.round().to_int()
  @rules.clamp_byte(iv).reinterpret_as_uint()
}

fn interpolate_rgb(c1 : UInt, c2 : UInt, t : Double) -> UInt {
  let r = lerp_channel((c1 >> 16) & 0xFFU, (c2 >> 16) & 0xFFU, t)
  let g = lerp_channel((c1 >> 8) & 0xFFU, (c2 >> 8) & 0xFFU, t)
  let b = lerp_channel(c1 & 0xFFU, c2 & 0xFFU, t)
  (r << 16) | (g << 8) | b
}

///| 沿渐变停靠点线性插值 RGB（t ∈ [0,1]）。
fn gradient_rgb(grad : @v3.TextGradient, t : Double) -> UInt {
  let stops = grad.stops
  let n = stops.length()
  if n == 0 {
    return 0xFFFFFFU
  }
  if n == 1 {
    return stops[0].color_argb & 0xFFFFFFU
  }
  let positions : Array[Double] = Array::make(n, 0.0)
  for i in 0..<n {
    positions[i] = match stops[i].position_permille {
      Some(p) => p.to_double() / 1000.0
      None => i.to_double() / (n - 1).to_double()
    }
  }
  if t <= positions[0] {
    return stops[0].color_argb & 0xFFFFFFU
  }
  if t >= positions[n - 1] {
    return stops[n - 1].color_argb & 0xFFFFFFU
  }
  for i in 0..<(n - 1) {
    let p0 = positions[i]
    let p1 = positions[i + 1]
    if t >= p0 && t <= p1 {
      let span = p1 - p0
      let frac = if span <= 0.0 { 0.0 } else { (t - p0) / span }
      return interpolate_rgb(
        stops[i].color_argb & 0xFFFFFFU,
        stops[i + 1].color_argb & 0xFFFFFFU,
        frac,
      )
    }
  }
  stops[n - 1].color_argb & 0xFFFFFFU
}

///| 解析生效的循环渐变：显式 cycle_gradient 优先，否则按 gradient_skin 预设展开。
fn effective_cycle_gradient(config : @v3.TransformConfig) -> @v3.TextGradient? {
  match config.cycle_gradient {
    Some(grad) => Some(grad)
    None =>
      match config.gradient_skin {
        Some(skin) =>
          if skin.trim().length() > 0 {
            match @danformat.resolve_gradient_skin(skin) {
              Some(colors) => {
                let stops : Array[@v3.ColorStop] = []
                for color in colors {
                  stops.push(@v3.ColorStop::{
                    color_argb: 0xFF000000U | color,
                    position_permille: None,
                  })
                }
                Some(@v3.TextGradient::{ stops, angle_deg: None })
              }
              None => None
            }
          } else {
            None
          }
        None => None
      }
  }
}

///| 记录 ID → 来源平台映射（无来源记录为空串）。
fn record_platforms(batch : @v3.DanmakuBundle) -> Map[String, String] {
  let platform_by_origin : Map[String, String] = Map([])
  for o in batch.origins {
    let idx = o.meta_index.reinterpret_as_int()
    platform_by_origin[o.id] = if idx >= 0 && idx < batch.origin_metas.length() {
      batch.origin_metas[idx].platform
    } else {
      ""
    }
  }
  let platform_by_record : Map[String, String] = Map([])
  for link in batch.origin_links {
    if !platform_by_record.contains(link.record_id) {
      for att in link.origins {
        match platform_by_origin.get(att.origin_id) {
          Some(platform) =>
            if !platform_by_record.contains(link.record_id) {
              platform_by_record[link.record_id] = platform
            }
          None => ()
        }
      }
    }
  }
  platform_by_record
}

///|
fn platform_in_list(platform : String, platforms : Array[String]) -> Bool {
  if platform == "" {
    return false
  }
  let lower = platform.to_lower()
  for item in platforms {
    if item.to_lower() == lower {
      return true
    }
  }
  false
}

///|
fn like_count_json_keys() -> Array[String] {
  [
    "like_count", "likeCount", "up_count", "v2_up_count", "voteUp", "digg_count", "lc", "up",
    "like",
  ]
}

///|
fn update_int_max(map : Map[String, Int], key : String, value : Int) -> Unit {
  match map.get(key) {
    Some(existing) => if value > existing { map[key] = value }
    None => map[key] = value
  }
}

///|
fn max_int_option(current : Int?, candidate : Int) -> Int {
  match current {
    Some(existing) => if candidate > existing { candidate } else { existing }
    None => candidate
  }
}

///|
fn json_like_count(value : @json.Json) -> Int? {
  match value {
    @json.Json::Number(number, ..) => Some(number.round().to_int())
    @json.Json::String(text) =>
      try Some(@string.parse_int(text.trim())) catch { _ => None }
    _ => None
  }
}

///|
fn origin_ext_like_count(exts : Array[@v3.ExtensionPayload]) -> Int? {
  let mut best : Int? = None
  for e in exts {
    let text : String? = try Some(@utf8.decode(e.data.clamped_view())) catch { _ => None }
    match text {
      Some(s) => {
        let parsed : @json.Json? = try Some(@json.parse(s)) catch { _ => None }
        match parsed {
          Some(@json.Json::Object(obj)) => {
            for key in like_count_json_keys() {
              match obj.get(key) {
                Some(jv) =>
                  match json_like_count(jv) {
                    Some(v) => best = Some(max_int_option(best, v))
                    None => ()
                  }
                None => ()
              }
            }
          }
          _ => ()
        }
      }
      None => ()
    }
  }
  best
}

///|
fn record_extension_like_counts(batch : @v3.DanmakuBundle) -> Map[String, Int] {
  let origins : Map[String, @v3.OriginRecord] = Map([])
  for o in batch.origins {
    origins[o.id] = o
  }
  let by_record : Map[String, Int] = Map([])
  for link in batch.origin_links {
    let mut best : Int? = None
    for att in link.origins {
      match origins.get(att.origin_id) {
        Some(o) =>
          match origin_ext_like_count(o.extensions) {
            Some(v) => best = Some(max_int_option(best, v))
            None => ()
          }
        None => ()
      }
    }
    match best {
      Some(v) => update_int_max(by_record, link.record_id, v)
      None => ()
    }
  }
  by_record
}

///|
fn raw_like_counts(batch : @v3.DanmakuBundle) -> Map[String, Int] {
  let counts : Map[String, Int] = Map([])
  for signal in batch.weight_signals {
    if signal.algorithm_id == LIKE_COUNT_RAW_ALGO_ID {
      update_int_max(counts, signal.target_record_id, signal.value.round().to_int())
    }
  }
  counts
}

///|
fn fallback_like_counts(batch : @v3.DanmakuBundle) -> Map[String, Int] {
  let counts : Map[String, Int] = Map([])
  for signal in batch.weight_signals {
    if signal.algorithm_id == LIKE_COUNT_ALGO_ID && signal.value > 0.0 {
      let count = (@math.pow(2.0, signal.value * 10.0) - 1.0).round().to_int()
      update_int_max(counts, signal.target_record_id, count)
    }
  }
  counts
}

///|
fn resolve_like_count(
  record_id : String,
  raw : Map[String, Int],
  ext : Map[String, Int],
  fallback : Map[String, Int],
) -> Int? {
  match raw.get(record_id) {
    Some(v) => Some(v)
    None =>
      match ext.get(record_id) {
        Some(v) => Some(v)
        None => fallback.get(record_id)
      }
  }
}

///|
fn resolve_hot_threshold(lb : @v3.LikeBadgeConfig, platform : String) -> Int {
  if platform != "" {
    let lower = platform.to_lower()
    for entry in lb.platform_hot_thresholds {
      if entry.platform.to_lower() == lower && entry.hot_threshold > 0U {
        return entry.hot_threshold.reinterpret_as_int()
      }
    }
  }
  if lb.hot_threshold > 0U {
    lb.hot_threshold.reinterpret_as_int()
  } else {
    LIKE_BADGE_DEFAULT_HOT_THRESHOLD
  }
}

///|
fn apply_like_badge(
  record : @v3.DanmakuRecord,
  lb : @v3.LikeBadgeConfig,
  platform : String,
  like_count : Int,
) -> (@v3.DanmakuRecord, Bool) {
  let min_display = if lb.min_display == 0U {
    LIKE_BADGE_DEFAULT_MIN_DISPLAY
  } else {
    lb.min_display.reinterpret_as_int()
  }
  let normal_icon = if lb.normal_icon == "" { "♡" } else { lb.normal_icon }
  let hot_icon = if lb.hot_icon == "" { "🔥" } else { lb.hot_icon }
  let separator = if lb.separator == "" { "\u{200A}" } else { lb.separator }
  let compact = lb.compact_numbers.unwrap_or(true)
  let hot_threshold = resolve_hot_threshold(lb, platform)
  match @danformat.format_like_badge(
    like_count,
    min_display,
    hot_threshold,
    normal_icon,
    hot_icon,
    separator,
    compact,
  ) {
    Some(badge) =>
      match record.data {
        Some(data) =>
          match data.content {
            Some(content) =>
              match content.body {
                @v3.DanmakuContent_Body::Text(text) => {
                  let new_content : @v3.DanmakuContent = {
                    body: @v3.DanmakuContent_Body::Text(text + badge),
                  }
                  let new_data : @v3.Danmaku = { ..data, content: Some(new_content) }
                  let digest = @digest.semantic_digest(new_data)
                  (
                    { ..record, data: Some(new_data), content_digest: Some(digest) },
                    true,
                  )
                }
                _ => (record, false)
              }
            None => (record, false)
          }
        None => (record, false)
      }
    None => (record, false)
  }
}

///| 对单条记录应用位置折叠与颜色变换。
fn transform_record(
  r : @v3.DanmakuRecord,
  config : @v3.TransformConfig,
  prng : Xorshift64Star,
  cycle_gradient : @v3.TextGradient?,
  platform : String,
) -> (@v3.DanmakuRecord, Bool, Bool) {
  let data = match r.data {
    Some(d) => d
    None => return (r, false, false)
  }
  let mut placement_folded = false
  let mut color_changed = false
  let mut placement : @v3.Placement = match data.appearance {
    Some(a) => a.placement
    None => @v3.PLACEMENT_UNSPECIFIED
  }
  let mut font : @v3.FontStyle? = match data.appearance {
    Some(a) => a.font
    None => None
  }
  if config.fold_top_bottom_to_scroll == Some(true) &&
    (placement == @v3.PLACEMENT_TOP || placement == @v3.PLACEMENT_BOTTOM) {
    placement = @v3.PLACEMENT_SCROLL_RTL
    placement_folded = true
  }
  if config.fold_reverse_to_scroll == Some(true) &&
    placement == @v3.PLACEMENT_SCROLL_LTR {
    placement = @v3.PLACEMENT_SCROLL_RTL
    placement_folded = true
  }
  let mode = match config.color_mode {
    Some(m) => m
    None => @v3.ColorTransformMode::COLOR_TRANSFORM_NONE
  }
  match mode {
    @v3.ColorTransformMode::COLOR_TRANSFORM_RESET => {
      let reset_color = config.reset_color_argb.unwrap_or(0xFFFFFFFFU)
      let existing = match font {
        Some(f) => f
        None => @v3.FontStyle::default()
      }
      let keep_gradient = config.preserve_gradient == Some(true) &&
        (existing.gradient is Some(_))
      let updated : @v3.FontStyle = {
        ..existing,
        color_argb: Some(reset_color),
        gradient: if keep_gradient { existing.gradient } else { None },
      }
      font = Some(updated)
      color_changed = true
    }
    @v3.ColorTransformMode::COLOR_TRANSFORM_PALETTE => {
      let preserve_grad = config.preserve_gradient.unwrap_or(true)
      let only_white = config.only_recolor_white.unwrap_or(true)
      let force_platform = platform_in_list(platform, config.force_recolor_platforms)
      let existing = match font {
        Some(f) => f
        None => @v3.FontStyle::default()
      }
      let has_gradient = existing.gradient is Some(_)
      if !(preserve_grad && has_gradient) {
        let current_rgb = match existing.color_argb {
          Some(c) => c & 0xFFFFFFU
          None => 0xFFFFFFU
        }
        if !(only_white && current_rgb != 0xFFFFFFU && !force_platform) {
          let u = prng.next_unit()
          let mut new_color : UInt? = None
          let mut chosen_gradient = false
          match cycle_gradient {
            Some(grad) =>
              if grad.stops.length() >= 2 {
                let chance = config.gradient_chance.unwrap_or(0.0)
                if chance > 0.0 && u < chance {
                  let cycle_ms = @rules.resolve_cycle_ms(
                    config.gradient_cycle_ms.unwrap_or(60000U),
                  )
                  let t = (position_of(r) % cycle_ms).to_double() /
                    cycle_ms.to_double()
                  new_color = Some(0xFF000000U | gradient_rgb(grad, t))
                  chosen_gradient = true
                }
              }
            None => ()
          }
          if !chosen_gradient && config.color_pool.length() > 0 {
            let len = config.color_pool.length()
            let idx = (prng.next_u64() % len.to_uint64()).to_int()
            let mut color = config.color_pool[idx]
            if (color & 0xFF000000U) == 0U {
              color = 0xFF000000U | color
            }
            new_color = Some(color)
          }
          match new_color {
            Some(c) => {
              let updated : @v3.FontStyle = { ..existing, color_argb: Some(c) }
              font = Some(updated)
              color_changed = true
            }
            None => ()
          }
        }
      }
    }
    _ => ()
  }
  if !placement_folded && !color_changed {
    return (r, false, false)
  }
  let new_appearance : @v3.Appearance = { placement, font }
  let new_data : @v3.Danmaku = { ..data, appearance: Some(new_appearance) }
  let digest = @digest.semantic_digest(new_data)
  let new_record : @v3.DanmakuRecord = {
    ..r,
    data: Some(new_data),
    content_digest: Some(digest),
  }
  (new_record, placement_folded, color_changed)
}

///| 执行变换：均匀采样、位置折叠、颜色变换。
pub fn apply_transform(
  batch : @v3.DanmakuBundle,
  config : @v3.TransformConfig,
) -> TransformOutcome {
  let input_count = batch.records.length()
  let mut base_batch = batch
  let mut sampled_dropped : UInt = 0U
  match config.max_records {
    Some(max_n) =>
      if max_n > 0U && input_count > max_n.reinterpret_as_int() {
        let total = input_count
        let target = max_n.reinterpret_as_int()
        let order : Array[Int] = Array::makei(total, fn(i) { i })
        order.sort_by(fn(a, b) {
          @rules.compare_pos_index(
            position_of(batch.records[a]),
            a,
            position_of(batch.records[b]),
            b,
          )
        })
        let picked : Array[@v3.DanmakuRecord] = []
        let kept_ids : Map[String, Bool] = Map([])
        for i in 0..<target {
          let raw_idx = (i.to_double() * total.to_double() / target.to_double()).floor().to_int()
          let idx = @rules.clamp_sample_index(raw_idx, total)
          let r = batch.records[order[idx]]
          picked.push(r)
          kept_ids[r.id] = true
        }
        let links : Array[@v3.OriginLink] = []
        for link in batch.origin_links {
          if kept_ids.contains(link.record_id) { links.push(link) }
        }
        let signals : Array[@v3.WeightSignal] = []
        for w in batch.weight_signals {
          if kept_ids.contains(w.target_record_id) { signals.push(w) }
        }
        let relations : Array[@v3.DanmakuRelation] = []
        for rel in batch.relations {
          if kept_ids.contains(rel.source_id) && kept_ids.contains(rel.target_id) {
            relations.push(rel)
          }
        }
        let merge_groups : Array[@v3.MergeGroup] = []
        for g in batch.merge_groups {
          let members : Array[String] = []
          for m in g.member_ids {
            if kept_ids.contains(m) { members.push(m) }
          }
          if kept_ids.contains(g.merged_record_id) && members.length() > 0 {
            merge_groups.push({ ..g, member_ids: members })
          }
        }
        base_batch = {
          ..batch,
          records: picked,
          origin_links: links,
          weight_signals: signals,
          relations,
          merge_groups,
        }
        sampled_dropped = (total - picked.length()).reinterpret_as_uint()
      }
    None => ()
  }
  let prng = new_prng(config.random_seed.unwrap_or(0x9E3779B97F4A7C15UL))
  let cycle_gradient = effective_cycle_gradient(config)
  let platform_by_record = record_platforms(base_batch)
  let like_badge : @v3.LikeBadgeConfig? = match config.like_badge {
    Some(lb) if lb.enabled => Some(lb)
    _ => None
  }
  let (raw_like, fallback_like, ext_like) : (
    Map[String, Int],
    Map[String, Int],
    Map[String, Int],
  ) = match like_badge {
    Some(_) =>
      (
        raw_like_counts(base_batch),
        fallback_like_counts(base_batch),
        record_extension_like_counts(base_batch),
      )
    None => (Map([]), Map([]), Map([]))
  }
  let out_records : Array[@v3.DanmakuRecord] = []
  let mut placement_folded : UInt = 0U
  let mut color_changed : UInt = 0U
  let mut like_badges_applied : UInt = 0U
  for r in base_batch.records {
    let platform = match platform_by_record.get(r.id) {
      Some(p) => p
      None => ""
    }
    let (new_r, folded, colored) = transform_record(
      r,
      config,
      prng,
      cycle_gradient,
      platform,
    )
    if folded { placement_folded += 1U }
    if colored { color_changed += 1U }
    let mut final_r = new_r
    match like_badge {
      Some(lb) =>
        match resolve_like_count(new_r.id, raw_like, ext_like, fallback_like) {
          Some(count) => {
            let (with_badge, applied) = apply_like_badge(final_r, lb, platform, count)
            if applied {
              final_r = with_badge
              like_badges_applied += 1U
            }
          }
          None => ()
        }
      None => ()
    }
    out_records.push(final_r)
  }
  let out_batch : @v3.DanmakuBundle = { ..base_batch, records: out_records }
  let report : @v3.TransformReport = {
    input_count: input_count.reinterpret_as_uint(),
    output_count: out_records.length().reinterpret_as_uint(),
    sampled_dropped,
    placement_folded,
    color_changed,
    algorithm_id: TRANSFORM_ALGO_ID,
    algorithm_version: TRANSFORM_ALGO_VERSION,
    like_badges_applied,
  }
  { batch: out_batch, report }
}

///| 构造错误响应（其余字段用默认值）。
fn error_response(status : @v3.PluginStatus, message : String) -> @v3.PluginResponse {
  @v3.PluginResponse::{ ..Default::default(), status, error: message }
}

///| 解包 protobuf 字节 → 消息（解码错误包装成 Result）。
fn[T : @lib.Read] decode_message(bytes : Bytes) -> Result[T, Error] {
  try Ok(@lib.Read::read(@lib.BytesReader::from_bytes(bytes))) catch { e => Err(e) }
}

///| 消息 → protobuf 字节（编码失败返回 None）。
fn[T : @lib.Write] encode_message(msg : T) -> Bytes? {
  let buf : @buffer.Buffer = Buffer()
  let r : Result[Unit, Error] = try Ok(msg.write(buf)) catch { e => Err(e) }
  match r {
    Ok(_) => Some(buf.to_bytes())
    Err(_) => None
  }
}

///| 插件能力声明。
pub fn plugin_manifest() -> @v3.PluginManifest {
  @v3.PluginManifest::PluginManifest(TRANSFORM_PLUGIN_ID, "0.1.0", [
    @v3.PluginMethodSpec::PluginMethodSpec(
      "apply",
      "dan_any.v3.DanmakuBundle",
      "dan_any.v3.TransformConfig",
      "dan_any.v3.TransformReport",
      true,
      false,
    ),
  ])
}

///| 统一插件入口：method="apply"，req.payload = DanmakuBundle，req.config = TransformConfig。
pub fn run_plugin(req : @v3.PluginRequest) -> @v3.PluginResponse {
  if req.plugin_id != TRANSFORM_PLUGIN_ID {
    return error_response(
      @v3.PluginStatus::PLUGIN_STATUS_UNKNOWN_PLUGIN,
      "unknown plugin_id: \{req.plugin_id}",
    )
  }
  if req.method_ != "apply" {
    return error_response(
      @v3.PluginStatus::PLUGIN_STATUS_UNKNOWN_METHOD,
      "unknown method: \{req.method_}",
    )
  }
  let batch_res : Result[@v3.DanmakuBundle, Error] = decode_message(req.payload)
  let batch = match batch_res {
    Ok(v) => v
    Err(_) => return error_response(@v3.PluginStatus::PLUGIN_STATUS_BAD_INPUT, "batch decode failed")
  }
  let config : @v3.TransformConfig = if req.config.length() == 0 {
    Default::default()
  } else {
    let r : Result[@v3.TransformConfig, Error] = decode_message(req.config)
    match r {
      Ok(v) => v
      Err(_) => return error_response(@v3.PluginStatus::PLUGIN_STATUS_BAD_INPUT, "config decode failed")
    }
  }
  let outcome = apply_transform(batch, config)
  let batch_bytes = match encode_message(outcome.batch) {
    Some(v) => v
    None => return error_response(@v3.PluginStatus::PLUGIN_STATUS_INTERNAL, "batch encode failed")
  }
  let report_bytes = match encode_message(outcome.report) {
    Some(v) => v
    None => return error_response(@v3.PluginStatus::PLUGIN_STATUS_INTERNAL, "report encode failed")
  }
  @v3.PluginResponse::{
    ..Default::default(),
    status: @v3.PluginStatus::PLUGIN_STATUS_OK,
    output_bundle: batch_bytes,
    report: report_bytes,
  }
}
