fn opt_bytes(lines : Array[String]) -> Bytes {
  @utf8.encode(lines.join("\n") + "\n")
}

test "parse_process_options supports bare and proc. keys" {
  let opts = parse_process_options(
    opt_bytes([
      "clip_start_ms=100", "proc.clip_end_ms=9000", "offset_ms=-50",
      "scale_ratio=0.5", "negative_policy=clamp", "group_bucket_ms=60000",
      "time_point_tolerance_ms=10", "dedupe=false", "sort_by_position=1",
      "blacklist_sample_limit=5", "cross_mode=true", "strip_count_suffix=1",
      "append_count_suffix=true", "count_suffix_format={text} x{count}",
      "normalize_by_distinct_sources=1", "aggregate_likes=1", "inherit_gradient=1",
      "like_badge_enabled=true", "like_min_display=3", "like_hot_threshold=50",
      "like_platform_hot_thresholds=bili=20,baha=30", "like_normal_icon=+",
      "like_hot_icon=*", "like_separator= ", "like_compact=false",
      "max_records=7", "fold_top_bottom=1", "fold_reverse=1", "color_mode=palette",
      "reset_color_rgb=#112233", "color_pool=#aabbcc, 16711680", "preserve_gradient=false",
      "only_recolor_white=false", "force_recolor_platforms=a,b", "gradient_skin=sweet",
      "gradient_colors=#ff0000,#0000ff", "gradient_chance=0.25", "gradient_cycle_ms=2000",
      "random_seed=42", "watermark_text= wm ", "watermark_secret=s", "watermark_resource_key=r",
      "watermark_interval_sec=90", "watermark_first_sec=7", "watermark_max=9",
      "watermark_timestamp_ms=1700000000000", "watermark_nonce=4660", "watermark_seed=99",
    ]),
  )
  assert_eq(opts.clip_start_ms, Some(100U))
  assert_eq(opts.clip_end_ms, Some(9000U))
  assert_eq(opts.offset_ms, -50L)
  assert_eq(opts.scale_ratio, Some(0.5))
  assert_eq(opts.negative_policy, "clamp")
  assert_eq(opts.group_bucket_ms, 60000)
  assert_eq(opts.time_point_tolerance_ms, 10)
  assert_eq(opts.dedupe, Some(false))
  assert_true(opts.sort_by_position)
  assert_eq(opts.blacklist_sample_limit, 5)
  assert_true(has_process_options(opt_bytes(["dedupe=1", "sort_by_position=true", "blacklist_sample_limit=2"])))
  let dedupe_opts = parse_process_options(opt_bytes(["dedupe=true", "proc.dedupe=0"]))
  assert_eq(dedupe_opts.dedupe, Some(false))
  assert_eq(parse_process_options(opt_bytes(["dedupe=1"])).dedupe, Some(true))
  assert_eq(parse_process_options(opt_bytes(["dedupe=true"])).dedupe, Some(true))
  assert_eq(parse_process_options(opt_bytes(["dedupe=0"])).dedupe, Some(false))
  assert_eq(parse_process_options(opt_bytes(["dedupe=false"])).dedupe, Some(false))
  assert_eq(parse_process_options(b"").dedupe, None)
  assert_eq(parse_process_options(b"").blacklist_sample_limit, 3)
  assert_true(!parse_process_options(b"").sort_by_position)
  assert_true(opts.cross_mode)
  assert_true(opts.strip_count_suffix)
  assert_true(opts.append_count_suffix)
  assert_eq(opts.count_suffix_format, "{text} x{count}")
  assert_true(opts.normalize_by_distinct_sources)
  assert_true(opts.aggregate_likes)
  assert_true(opts.inherit_gradient)
  assert_true(opts.like_badge_enabled)
  assert_eq(opts.like_min_display, 3)
  assert_eq(opts.like_hot_threshold, 50)
  assert_eq(opts.like_platform_hot_thresholds.get("bili"), Some(20))
  assert_eq(opts.like_platform_hot_thresholds.get("baha"), Some(30))
  assert_eq(opts.like_normal_icon, "+")
  assert_eq(opts.like_hot_icon, "*")
  assert_eq(opts.like_separator, " ")
  assert_true(!opts.like_compact)
  assert_eq(opts.max_records, 7)
  assert_true(opts.fold_top_bottom)
  assert_true(opts.fold_reverse)
  assert_eq(opts.color_mode, "palette")
  assert_eq(opts.reset_color_rgb, 0x112233U)
  assert_eq(opts.color_pool, [0xAABBCCU, 0xFF0000U])
  assert_true(!opts.preserve_gradient)
  assert_true(!opts.only_recolor_white)
  assert_eq(opts.force_recolor_platforms, ["a", "b"])
  assert_eq(opts.gradient_skin, "sweet")
  assert_eq(opts.gradient_colors, [0xFF0000U, 0x0000FFU])
  assert_eq(opts.gradient_chance, 0.25)
  assert_eq(opts.gradient_cycle_ms, 2000)
  assert_eq(opts.random_seed, 42UL)
  assert_eq(opts.watermark_text, " wm ")
  assert_eq(opts.watermark_secret, "s")
  assert_eq(opts.watermark_resource_key, "r")
  assert_eq(opts.watermark_interval_sec, 90)
  assert_eq(opts.watermark_first_sec, 7)
  assert_eq(opts.watermark_max, 9)
  assert_eq(opts.watermark_timestamp_ms, 1700000000000UL)
  assert_eq(opts.watermark_nonce, Some(4660))
  assert_eq(opts.watermark_seed, 99UL)
  assert_true(has_process_options(opt_bytes(["max_records=5"])))
  assert_true(has_process_options(opt_bytes(["proc.anything=1"])))
  assert_true(!has_process_options(opt_bytes(["ass_base_font_size=30"])))
}

test "timeline clip, scale, offset and negative policy" {
  let recs = [
    @model.LiteRecord::new(id="a", position_ms=500U, text="a"),
    @model.LiteRecord::new(id="b", position_ms=1000U, text="b"),
    @model.LiteRecord::new(id="c", position_ms=5000U, text="c"),
    @model.LiteRecord::new(id="d", position_ms=6000U, text="d"),
  ]
  let opts = parse_process_options(
    opt_bytes([
      "clip_start_ms=1000", "clip_end_ms=5000", "offset_ms=500",
      "scale_ratio=2", "negative_policy=drop",
    ]),
  )
  let out = apply_timeline_lite(recs, opts)
  assert_eq(out.length(), 2)
  assert_eq(out[0].id, "b")
  assert_eq(out[0].position_ms, 2500U)
  assert_eq(out[1].id, "c")
  assert_eq(out[1].position_ms, 10500U)

  let neg_recs = [
    @model.LiteRecord::new(id="n", position_ms=1000U, text="n"),
    @model.LiteRecord::new(id="z", position_ms=3000U, text="z"),
  ]
  let drop_opts = parse_process_options(
    opt_bytes(["offset_ms=-2000", "negative_policy=drop"]),
  )
  let dropped = apply_timeline_lite(neg_recs, drop_opts)
  assert_eq(dropped.length(), 1)
  assert_eq(dropped[0].id, "z")
  assert_eq(dropped[0].position_ms, 1000U)
  let clamp_opts = parse_process_options(
    opt_bytes(["offset_ms=-2000", "negative_policy=clamp"]),
  )
  let clamped = apply_timeline_lite(neg_recs, clamp_opts)
  assert_eq(clamped.length(), 2)
  assert_eq(clamped[0].id, "n")
  assert_eq(clamped[0].position_ms, 0U)

  let dur_recs = [
    @model.LiteRecord::new(id="x", position_ms=2000U, text="x"),
  ]
  let dur_opts = parse_process_options(
    opt_bytes(["source_duration_ms=1000", "target_duration_ms=3000"]),
  )
  let scaled = apply_timeline_lite(dur_recs, dur_opts)
  assert_eq(scaled[0].position_ms, 6000U)
}

test "blocked words filter supports literals and regex flags" {
  let recs = [
    @model.LiteRecord::new(id="1", text="hello world"),
    @model.LiteRecord::new(id="2", text="this is SPAM here"),
    @model.LiteRecord::new(id="3", text="BAAAD"),
    @model.LiteRecord::new(id="4", text="normal"),
  ]
  let opts = parse_process_options(
    opt_bytes(["blocked_words=spam,/ba+d/i"]),
  )
  let out = filter_blocked_words_lite(recs, opts)
  assert_eq(out.length(), 2)
  assert_eq(out[0].id, "1")
  assert_eq(out[1].id, "4")
}

test "group dedupe: bucket, distinct sources, likes, gradient and suffix" {
  let recs = [
    @model.LiteRecord::new(
      id="r1", position_ms=1000U, placement=@model.PLACEMENT_SCROLL_RTL,
      text="hi", source_tag="a", like_count=10,
    ),
    @model.LiteRecord::new(
      id="r2", position_ms=1500U, placement=@model.PLACEMENT_SCROLL_RTL,
      text="hi", source_tag="b", like_count=20, grad_end_rgb=0x00FF00,
    ),
    @model.LiteRecord::new(
      id="r3", position_ms=2500U, placement=@model.PLACEMENT_SCROLL_RTL,
      text="hi", source_tag="a", like_count=5, grad_end_rgb=0x112233,
    ),
    @model.LiteRecord::new(
      id="r4", position_ms=1500U, placement=@model.PLACEMENT_TOP,
      text="hi", source_tag="c", like_count=7,
    ),
    @model.LiteRecord::new(
      id="r5", position_ms=65000U, placement=@model.PLACEMENT_SCROLL_RTL,
      text="hi", source_tag="d", like_count=1,
    ),
  ]
  let opts = parse_process_options(
    opt_bytes([
      "group_bucket_ms=60000", "append_count_suffix=true",
      "normalize_by_distinct_sources=true", "aggregate_likes=true",
      "inherit_gradient=true",
    ]),
  )
  let out = group_dedupe_lite(recs, opts)
  assert_eq(out.length(), 3)
  assert_eq(out[0].id, "r1")
  assert_eq(out[0].text, "hi\u{200A}x\u{200A}2")
  assert_eq(out[0].source_tag, "a＆b")
  assert_eq(out[0].like_count, 35)
  assert_eq(out[0].grad_end_rgb, 0x00FF00)
  assert_eq(out[0].flags & @model.FLAG_HAS_GRADIENT, @model.FLAG_HAS_GRADIENT)
  assert_eq(out[1].id, "r4")
  assert_eq(out[1].placement, @model.PLACEMENT_TOP)
  assert_eq(out[1].text, "hi")
  assert_eq(out[2].id, "r5")
  assert_eq(out[2].position_ms, 65000U)

  let tol_recs = [
    @model.LiteRecord::new(id="t1", position_ms=1000U, text="same"),
    @model.LiteRecord::new(id="t2", position_ms=1008U, text="same"),
    @model.LiteRecord::new(id="t3", position_ms=1020U, text="same"),
    @model.LiteRecord::new(id="t4", position_ms=1005U, text="other"),
  ]
  let tol_opts = parse_process_options(opt_bytes(["time_point_tolerance_ms=10"]))
  let tol_out = group_dedupe_lite(tol_recs, tol_opts)
  assert_eq(tol_out.length(), 3)
  assert_eq(tol_out[0].id, "t1")
  assert_eq(tol_out[1].id, "t4")
  assert_eq(tol_out[2].id, "t3")

  let cross_recs = [
    @model.LiteRecord::new(id="c1", position_ms=100U, placement=@model.PLACEMENT_SCROLL_RTL, text="x"),
    @model.LiteRecord::new(id="c2", position_ms=100U, placement=@model.PLACEMENT_TOP, text="x"),
  ]
  let separate = group_dedupe_lite(cross_recs, parse_process_options(b""))
  assert_eq(separate.length(), 2)
  let cross_out = group_dedupe_lite(
    cross_recs,
    parse_process_options(opt_bytes(["dedupe=true", "cross_mode=true"])),
  )
  assert_eq(cross_out.length(), 1)

  let strip_recs = [
    @model.LiteRecord::new(id="s1", position_ms=100U, text="same\u{200A}x\u{200A}3"),
    @model.LiteRecord::new(id="s2", position_ms=100U, text="same"),
  ]
  let strip_opts = parse_process_options(
    opt_bytes(["dedupe=true", "strip_count_suffix=true", "append_count_suffix=true"]),
  )
  let strip_out = group_dedupe_lite(strip_recs, strip_opts)
  assert_eq(strip_out.length(), 1)
  assert_eq(strip_out[0].text, "same\u{200A}x\u{200A}2")
}

test "like badge decoration respects platform thresholds and compact mode" {
  let recs = [
    @model.LiteRecord::new(id="1", like_count=150, source_tag="bili", text="a"),
    @model.LiteRecord::new(id="2", like_count=150, source_tag="other", text="b"),
    @model.LiteRecord::new(id="3", like_count=4, text="c"),
    @model.LiteRecord::new(id="4", like_count=12345, source_tag="baha", text="d"),
  ]
  let opts = parse_process_options(
    opt_bytes([
      "like_badge_enabled=true", "like_min_display=5",
      "like_platform_hot_thresholds=bili=100,baha=20000",
      "like_normal_icon=♡", "like_hot_icon=🔥",
    ]),
  )
  let out = apply_like_badges_lite(recs, opts)
  assert_eq(out[0].text, "a\u{200A}🔥150")
  assert_eq(out[1].text, "b\u{200A}♡150")
  assert_eq(out[2].text, "c")
  assert_eq(out[3].text, "d\u{200A}♡1.2w")
}

test "display transform: sampling, folding, reset, palette and gradient" {
  let recs = [
    @model.LiteRecord::new(id="p3", position_ms=300U, text="3"),
    @model.LiteRecord::new(id="p1", position_ms=100U, text="1"),
    @model.LiteRecord::new(id="p2", position_ms=200U, text="2"),
    @model.LiteRecord::new(id="p4", position_ms=400U, text="4"),
  ]
  let sample_opts = parse_process_options(opt_bytes(["max_records=2"]))
  let sampled = sample_records_lite(recs, sample_opts.max_records)
  assert_eq(sampled.length(), 2)
  assert_eq(sampled[0].id, "p1")
  assert_eq(sampled[1].id, "p3")

  let fold_opts = parse_process_options(
    opt_bytes(["fold_top_bottom=true", "fold_reverse=true"]),
  )
  let folded = apply_display_transform_lite(
    [
      @model.LiteRecord::new(id="t", placement=@model.PLACEMENT_TOP, text="t"),
      @model.LiteRecord::new(id="b", placement=@model.PLACEMENT_BOTTOM, text="b"),
      @model.LiteRecord::new(id="l", placement=@model.PLACEMENT_SCROLL_LTR, text="l"),
      @model.LiteRecord::new(id="r", placement=@model.PLACEMENT_SCROLL_RTL, text="r"),
    ],
    fold_opts,
  )
  for r in folded {
    assert_eq(r.placement, @model.PLACEMENT_SCROLL_RTL)
  }

  let reset_opts = parse_process_options(
    opt_bytes(["color_mode=reset", "reset_color_rgb=#112233"]),
  )
  let reset_keep = apply_display_transform_lite(
    [@model.LiteRecord::new(id="g", grad_end_rgb=0x00FF00, text="g")],
    reset_opts,
  )
  assert_eq(reset_keep[0].color_rgb, 0x112233U)
  assert_eq(reset_keep[0].grad_end_rgb, 0x00FF00)
  let reset_clear = apply_display_transform_lite(
    [@model.LiteRecord::new(id="g", grad_end_rgb=0x00FF00, text="g")],
    parse_process_options(
      opt_bytes(["color_mode=reset", "preserve_gradient=false"]),
    ),
  )
  assert_eq(reset_clear[0].grad_end_rgb, -1)
  assert_eq(reset_clear[0].flags & @model.FLAG_HAS_GRADIENT, 0U)

  let palette_recs = [
    @model.LiteRecord::new(id="w", color_rgb=0xFFFFFFU, text="w"),
    @model.LiteRecord::new(id="red", color_rgb=0xFF0000U, text="red"),
    @model.LiteRecord::new(id="grad", color_rgb=0xFFFFFFU, grad_end_rgb=0x00FF00, text="grad"),
    @model.LiteRecord::new(id="forced", color_rgb=0xFF0000U, source_tag="force", text="forced"),
  ]
  let palette_opts = parse_process_options(
    opt_bytes([
      "color_mode=palette", "color_pool=#00ff00", "force_recolor_platforms=force",
    ]),
  )
  let pal = apply_display_transform_lite(palette_recs, palette_opts)
  assert_eq(pal[0].color_rgb, 0x00FF00U)
  assert_eq(pal[1].color_rgb, 0xFF0000U)
  assert_eq(pal[2].color_rgb, 0xFFFFFFU)
  assert_eq(pal[3].color_rgb, 0x00FF00U)

  let grad_opts = parse_process_options(
    opt_bytes([
      "color_mode=palette", "gradient_colors=#ff0000,#0000ff",
      "gradient_chance=1.0", "gradient_cycle_ms=1000", "only_recolor_white=false",
    ]),
  )
  let grad = apply_display_transform_lite(
    [
      @model.LiteRecord::new(id="mid", position_ms=500U, color_rgb=0xFF0000U, text="mid"),
      @model.LiteRecord::new(id="zero", position_ms=0U, color_rgb=0xFF0000U, text="zero"),
    ],
    grad_opts,
  )
  assert_eq(grad[0].color_rgb, 0x800080U)
  assert_eq(grad[1].color_rgb, 0xFF0000U)
}

test "watermark inject, verify and strip" {
  let recs = [
    @model.LiteRecord::new(id="w1", position_ms=10000U, text="original"),
    @model.LiteRecord::new(id="w2", position_ms=20000U, text="other"),
  ]
  let opts = parse_process_options(
    opt_bytes([
      "watermark_text=水印", "watermark_secret=test-secret-0123456789",
      "watermark_resource_key=episode:1", "watermark_interval_sec=30",
      "watermark_first_sec=5", "watermark_max=1",
      "watermark_timestamp_ms=1700000000000", "watermark_seed=123",
    ]),
  )
  let injected = inject_watermarks_lite(recs, opts)
  assert_true(injected[0].text != "original")
  let report = verify_watermark_lite(
    injected,
    "test-secret-0123456789",
    Some("episode:1"),
  )
  assert_true(report.contains("\"scanned_count\":2"))
  assert_true(report.contains("\"valid_count\":1"))
  assert_true(report.contains("\"invalid_signature_count\":0"))
  assert_true(report.contains("\"record_id\":\"w1\""))
  assert_true(report.contains("\"resource_matched\":true"))
  assert_true(report.contains("\"algorithm_id\":\"dan_any.plugin.watermark\""))
  let wrong = verify_watermark_lite(
    injected,
    "wrong-secret-123456",
    None,
  )
  assert_true(wrong.contains("\"valid_count\":0"))
  assert_true(wrong.contains("\"invalid_signature_count\":1"))
  let stripped = strip_watermark_lite(injected)
  assert_eq(
    stripped[0].text,
    @danwatermark.strip_zero_width(injected[0].text),
  )
  assert_true(stripped[0].text.contains("original"))
  assert_true(!stripped[0].text.contains("\u{200B}"))
}

test "align_and_merge aligns batches to reference and clamps zero" {
  let ref_batch = [
    @model.LiteRecord::new(id="a1", position_ms=1000U, text="hello"),
    @model.LiteRecord::new(id="a2", position_ms=5000U, text="world"),
  ]
  let shifted = [
    @model.LiteRecord::new(id="b1", position_ms=16000U, text="hello"),
    @model.LiteRecord::new(id="b2", position_ms=20000U, text="world"),
  ]
  let opts = parse_align_options(
    opt_bytes(["reference_index=0", "min_match_ratio=0.8", "bucket_ms=1000"]),
  )
  let merged = align_and_merge_lite([ref_batch, shifted], opts)
  assert_eq(merged.length(), 4)
  assert_eq(merged[0].position_ms, 1000U)
  assert_eq(merged[1].position_ms, 1000U)
  assert_eq(merged[0].id, "a1")
  assert_eq(merged[1].id, "b1")
  assert_eq(merged[2].position_ms, 5000U)
  assert_eq(merged[3].position_ms, 5000U)

  let ref2 = [@model.LiteRecord::new(id="r", position_ms=10000U, text="match")]
  let target2 = [
    @model.LiteRecord::new(id="late", position_ms=15000U, text="match"),
    @model.LiteRecord::new(id="early", position_ms=1000U, text="extra"),
  ]
  let clamped = align_and_merge_lite([ref2, target2], parse_align_options(b""))
  assert_eq(clamped.length(), 3)
  assert_eq(clamped[0].id, "early")
  assert_eq(clamped[0].position_ms, 0U)
  assert_eq(clamped[1].position_ms, 10000U)
  assert_eq(clamped[2].position_ms, 10000U)
}

test "process_lite composes timeline, filter, grouping, badge, transform and watermark" {
  let recs = [
    @model.LiteRecord::new(
      id="1", position_ms=1000U, placement=@model.PLACEMENT_TOP,
      text="hello", source_tag="bili", like_count=50,
    ),
    @model.LiteRecord::new(
      id="2", position_ms=1000U, placement=@model.PLACEMENT_TOP,
      text="spam", source_tag="bili", like_count=1,
    ),
    @model.LiteRecord::new(
      id="3", position_ms=1000U, placement=@model.PLACEMENT_TOP,
      text="hello", source_tag="baha", like_count=60,
    ),
  ]
  let opts = parse_process_options(
    opt_bytes([
      "dedupe=true", "blocked_words=spam", "append_count_suffix=true", "aggregate_likes=true",
      "like_badge_enabled=true", "fold_top_bottom=true",
      "color_mode=reset", "reset_color_rgb=#00ff00",
      "watermark_text=水印", "watermark_secret=secret-1234567890",
      "watermark_interval_sec=30", "watermark_first_sec=1", "watermark_max=1",
    ]),
  )
  let out = process_lite(recs, opts)
  assert_eq(out.length(), 1)
  let r = out[0]
  assert_eq(r.placement, @model.PLACEMENT_SCROLL_RTL)
  assert_eq(r.color_rgb, 0x00FF00U)
  assert_eq(r.like_count, 110)
  assert_eq(r.source_tag, "bili")
  assert_true(r.text.contains("hello\u{200A}x\u{200A}2\u{200A}♡110"))
  assert_true(verify_watermark_lite(out, "secret-1234567890", None).contains("\"valid_count\":1"))
}

test "dedupe is opt-in: zero bucket and zero tolerance preserve duplicates" {
  let dupes = [
    @model.LiteRecord::new(id="a", position_ms=251240U, text="hi", source_tag="src1"),
    @model.LiteRecord::new(id="b", position_ms=251240U, text="hi", source_tag="src2"),
    @model.LiteRecord::new(id="c", position_ms=251240U, text="hi", source_tag="src3"),
  ]
  let opts = parse_process_options(
    opt_bytes(["append_count_suffix=true", "aggregate_likes=true"]),
  )
  let out = process_lite(dupes, opts)
  assert_eq(out.length(), 3)
  assert_eq(out[0].id, "a")
  assert_eq(out[1].id, "b")
  assert_eq(out[2].id, "c")
  assert_eq(out[0].text, "hi")
  assert_eq(
    parse_process_options(opt_bytes(["group_bucket_ms=0", "time_point_tolerance_ms=0"])).dedupe,
    None,
  )
  let explicit = parse_process_options(opt_bytes(["dedupe=1", "append_count_suffix=true"]))
  let merged = process_lite(dupes, explicit)
  assert_eq(merged.length(), 1)
  assert_eq(merged[0].text, "hi\u{200A}x\u{200A}3")
}

test "dedupe=false disables dedupe even when group_bucket_ms > 0" {
  let recs = [
    @model.LiteRecord::new(id="r1", position_ms=1000U, text="hi", like_count=10),
    @model.LiteRecord::new(id="r2", position_ms=1500U, text="hi", like_count=20),
  ]
  let disabled = parse_process_options(
    opt_bytes(["group_bucket_ms=60000", "dedupe=false", "append_count_suffix=true"]),
  )
  let out = process_lite(recs, disabled)
  assert_eq(out.length(), 2)
  assert_eq(out[0].id, "r1")
  assert_eq(out[0].text, "hi")
  assert_eq(out[1].id, "r2")
  assert_eq(out[1].text, "hi")

  let enabled = parse_process_options(
    opt_bytes(["group_bucket_ms=60000", "dedupe=true", "append_count_suffix=true"]),
  )
  let merged = process_lite(recs, enabled)
  assert_eq(merged.length(), 1)
  assert_eq(merged[0].position_ms, 1000U)
  assert_eq(merged[0].text, "hi\u{200A}x\u{200A}2")
}

test "sort_by_position=true stable-sorts records when dedupe is skipped" {
  let recs = [
    @model.LiteRecord::new(id="p300", position_ms=300U, text="c"),
    @model.LiteRecord::new(id="p100a", position_ms=100U, text="a"),
    @model.LiteRecord::new(id="p200", position_ms=200U, text="b"),
    @model.LiteRecord::new(id="p100b", position_ms=100U, text="a"),
  ]
  let unsorted = process_lite(recs, parse_process_options(opt_bytes(["sort_by_position=0"])))
  assert_eq(unsorted[0].id, "p300")
  let sorted = process_lite(recs, parse_process_options(opt_bytes(["sort_by_position=true"])))
  assert_eq(sorted.length(), 4)
  assert_eq(sorted[0].id, "p100a")
  assert_eq(sorted[1].id, "p100b")
  assert_eq(sorted[2].id, "p200")
  assert_eq(sorted[3].id, "p300")
}

test "time_point_tolerance_ms=10 sorts and clusters contiguous time points" {
  let recs = [
    @model.LiteRecord::new(id="late", position_ms=251260U, text="same"),
    @model.LiteRecord::new(id="early", position_ms=251240U, text="same"),
    @model.LiteRecord::new(id="mid", position_ms=251250U, text="same"),
  ]
  let opts = parse_process_options(
    opt_bytes(["time_point_tolerance_ms=10", "append_count_suffix=true"]),
  )
  let out = group_dedupe_lite(recs, opts)
  assert_eq(out.length(), 1)
  assert_eq(out[0].id, "early")
  assert_eq(out[0].position_ms, 251240U)
  assert_eq(out[0].text, "same\u{200A}x\u{200A}3")
  let via_process = process_lite(recs, opts)
  assert_eq(via_process.length(), 1)
  assert_eq(via_process[0].position_ms, 251240U)
}

test "explicit dedupe=true with tol=0 uses earliest position and sorts output" {
  let recs = [
    @model.LiteRecord::new(id="r1", position_ms=500U, text="a"),
    @model.LiteRecord::new(id="r2", position_ms=300U, text="b"),
    @model.LiteRecord::new(id="r3", position_ms=100U, text="a"),
  ]
  let opts = parse_process_options(opt_bytes(["dedupe=true", "append_count_suffix=true"]))
  let out = group_dedupe_lite(recs, opts)
  assert_eq(out.length(), 2)
  assert_eq(out[0].id, "r3")
  assert_eq(out[0].position_ms, 100U)
  assert_eq(out[0].text, "a\u{200A}x\u{200A}2")
  assert_eq(out[1].id, "r2")
  assert_eq(out[1].position_ms, 300U)
}

test "process_lite_with_report tracks every stage and encodes JSON" {
  let recs = [
    @model.LiteRecord::new(
      id="0", position_ms=500U, placement=@model.PLACEMENT_TOP,
      text="early", source_tag="bili", like_count=1,
    ),
    @model.LiteRecord::new(
      id="1", position_ms=1000U, placement=@model.PLACEMENT_TOP,
      text="hello", source_tag="bili", like_count=50,
    ),
    @model.LiteRecord::new(
      id="2", position_ms=1000U, placement=@model.PLACEMENT_TOP,
      text="spam", source_tag="bili", like_count=1,
    ),
    @model.LiteRecord::new(
      id="3", position_ms=1000U, placement=@model.PLACEMENT_TOP,
      text="hello", source_tag="baha", like_count=60,
    ),
    @model.LiteRecord::new(
      id="4", position_ms=2000U, placement=@model.PLACEMENT_TOP,
      text="bad", source_tag="bili", like_count=2,
    ),
    @model.LiteRecord::new(
      id="5", position_ms=3000U, placement=@model.PLACEMENT_TOP,
      text="zzz", source_tag="bili", like_count=5, grad_end_rgb=0x0000FF,
    ),
    @model.LiteRecord::new(
      id="6", position_ms=4000U, placement=@model.PLACEMENT_TOP,
      text="solo", source_tag="bili", like_count=3,
    ),
  ]
  let opts = parse_process_options(
    opt_bytes([
      "clip_start_ms=1000", "blocked_words=spam,/[/i,bad",
      "blacklist_sample_limit=2", "dedupe=true", "append_count_suffix=true",
      "aggregate_likes=true", "like_badge_enabled=true", "like_min_display=5",
      "like_hot_threshold=1000", "fold_top_bottom=true", "color_mode=reset",
      "reset_color_rgb=#00ff00", "preserve_gradient=false", "max_records=2",
      "watermark_text=水印", "watermark_secret=secret-1234567890",
      "watermark_resource_key=episode:1", "watermark_interval_sec=30",
      "watermark_first_sec=1", "watermark_max=1",
      "watermark_timestamp_ms=1700000000000", "watermark_seed=123",
    ]),
  )
  let (out, report) = process_lite_with_report(recs, opts)
  assert_eq(report.input_count, 7)
  assert_eq(report.timeline_kept_count, 6)
  assert_eq(report.filtered_count, 4)
  assert_eq(report.grouped_count, 3)
  assert_eq(report.like_badges_applied, 2)
  assert_eq(report.sampled_dropped, 1)
  assert_eq(report.placement_folded, 2)
  assert_eq(report.color_changed, 2)
  assert_eq(report.gradient_changed, 1)
  assert_eq(report.watermarks_injected, 1)
  assert_eq(report.output_count, 2)
  assert_eq(report.blacklist_hits.length(), 3)
  assert_eq(report.blacklist_hits[0].pattern, "spam")
  assert_eq(report.blacklist_hits[0].hit_count, 1)
  assert_eq(report.blacklist_hits[0].samples, ["spam"])
  assert_eq(report.blacklist_hits[1].pattern, "[")
  assert_eq(report.blacklist_hits[1].hit_count, 0)
  assert_eq(report.blacklist_hits[2].pattern, "bad")
  assert_eq(report.blacklist_hits[2].hit_count, 1)
  assert_eq(report.blacklist_hits[2].samples, ["bad"])
  assert_eq(report.invalid_patterns, ["["])
  let json = encode_process_report_json(report)
  assert_true(json.contains("\"input_count\":7"))
  assert_true(json.contains("\"timeline_kept_count\":6"))
  assert_true(json.contains("\"filtered_count\":4"))
  assert_true(json.contains("\"grouped_count\":3"))
  assert_true(json.contains("\"output_count\":2"))
  assert_true(json.contains("\"sampled_dropped\":1"))
  assert_true(json.contains("\"placement_folded\":2"))
  assert_true(json.contains("\"color_changed\":2"))
  assert_true(json.contains("\"gradient_changed\":1"))
  assert_true(json.contains("\"like_badges_applied\":2"))
  assert_true(json.contains("\"watermarks_injected\":1"))
  assert_true(json.contains("\"pattern\":\"spam\",\"hit_count\":1,\"samples\":[\"spam\"]"))
  assert_true(json.contains("\"invalid_patterns\":[\"[\"]"))
  assert_eq(out.length(), 2)
  assert_true(
    verify_watermark_lite(out, "secret-1234567890", Some("episode:1"))
    .contains("\"valid_count\":1"),
  )
}

test "blacklist_sample_limit bounds per-rule samples" {
  let recs = [
    @model.LiteRecord::new(id="1", text="spam 1"),
    @model.LiteRecord::new(id="2", text="spam 2"),
    @model.LiteRecord::new(id="3", text="spam 3"),
    @model.LiteRecord::new(id="4", text="ok"),
  ]
  let opts = parse_process_options(
    opt_bytes(["blocked_words=spam", "blacklist_sample_limit=2"]),
  )
  let (out, report) = process_lite_with_report(recs, opts)
  assert_eq(out.length(), 1)
  assert_eq(report.filtered_count, 1)
  assert_eq(report.blacklist_hits[0].hit_count, 3)
  assert_eq(report.blacklist_hits[0].samples, ["spam 1", "spam 2"])
}

test "parse_process_options covers timeline segments, script convert, min_likes and detaolu parity keys" {
  let defaults = parse_process_options(b"")
  assert_eq(defaults.timeline_segments.length(), 0)
  assert_eq(defaults.script_convert, "")
  assert_eq(defaults.script_convert_custom, [])
  assert_eq(defaults.min_likes, 0)
  assert_eq(defaults.whitelist, "")
  assert_true(defaults.keep_whitelist_untouched)
  assert_eq(defaults.force_rules, [])
  assert_eq(defaults.time_window_ms, 0)
  assert_eq(defaults.max_edit_distance, 0)
  assert_eq(defaults.max_cosine, 100)
  assert_true(!defaults.trim_ending)
  assert_true(!defaults.trim_space)
  assert_true(!defaults.trim_width)

  let opts = parse_process_options(
    opt_bytes([
      "timeline_segments=1000-1999:0,2000-:100:0.5",
      "script_convert=Simplified", "script_convert_custom=動畫=>ANIME;彈幕=>DANMU||視頻=>VIDEO",
      "min_likes=10", "whitelist=OK,/keep.*/i", "keep_whitelist_untouched=0",
      "force_rules=/^23{2,}$/=>233||666=>999",
      "time_window_ms=3000", "max_edit_distance=2", "max_cosine=80",
      "trim_ending=true", "trim_space=1", "trim_width=yes",
    ]),
  )
  assert_eq(opts.timeline_segments.length(), 2)
  assert_eq(opts.timeline_segments[0].clip_start_ms, 1000U)
  assert_eq(opts.timeline_segments[0].clip_end_ms, Some(1999U))
  assert_eq(opts.timeline_segments[0].offset_ms, 0L)
  assert_eq(opts.timeline_segments[0].scale_ratio, 1.0)
  assert_eq(opts.timeline_segments[1].clip_start_ms, 2000U)
  assert_eq(opts.timeline_segments[1].clip_end_ms, None)
  assert_eq(opts.timeline_segments[1].offset_ms, 100L)
  assert_eq(opts.timeline_segments[1].scale_ratio, 0.5)
  assert_eq(opts.script_convert, "simplified")
  assert_eq(
    opts.script_convert_custom,
    [("動畫", "ANIME"), ("彈幕", "DANMU"), ("視頻", "VIDEO")],
  )
  assert_eq(opts.min_likes, 10)
  assert_eq(opts.whitelist, "OK,/keep.*/i")
  assert_true(!opts.keep_whitelist_untouched)
  assert_eq(
    opts.force_rules,
    [("^23{2,}$", "233", true, ""), ("666", "999", false, "")],
  )
  assert_eq(opts.time_window_ms, 3000)
  assert_eq(opts.max_edit_distance, 2)
  assert_eq(opts.max_cosine, 80)
  assert_true(opts.trim_ending)
  assert_true(opts.trim_space)
  assert_true(opts.trim_width)
  assert_true(
    has_process_options(
      opt_bytes([
        "timeline_segments=0-100:0", "script_convert=traditional", "min_likes=5",
        "whitelist=OK", "force_rules=a=>b", "time_window_ms=1000",
        "max_edit_distance=1", "max_cosine=80", "trim_ending=true",
      ]),
    ),
  )
  assert_true(!has_process_options(opt_bytes(["ass_base_font_size=30"])))
}

test "timeline_segments match first segment, drop unmatched and apply negative_policy" {
  let recs = [
    @model.LiteRecord::new(id="before", position_ms=500U, text="a"),
    @model.LiteRecord::new(id="s0", position_ms=1000U, text="b"),
    @model.LiteRecord::new(id="s1", position_ms=1500U, text="c"),
    @model.LiteRecord::new(id="s2", position_ms=2000U, text="d"),
    @model.LiteRecord::new(id="s3", position_ms=3000U, text="e"),
  ]
  let opts = parse_process_options(
    opt_bytes(["timeline_segments=1000-1999:0:0.5,2000-:100:0.5"]),
  )
  let out = apply_timeline_lite(recs, opts)
  assert_eq(out.length(), 4)
  assert_eq(out[0].id, "s0")
  assert_eq(out[0].position_ms, 0U)
  assert_eq(out[1].id, "s1")
  assert_eq(out[1].position_ms, 250U)
  assert_eq(out[2].id, "s2")
  assert_eq(out[2].position_ms, 100U)
  assert_eq(out[3].id, "s3")
  assert_eq(out[3].position_ms, 600U)

  let overlap = parse_process_options(
    opt_bytes(["timeline_segments=1000-3000:100,1500-:500"]),
  )
  let overlap_out = apply_timeline_lite(recs, overlap)
  assert_eq(overlap_out.length(), 4)
  assert_eq(overlap_out[1].position_ms, 600U)
  assert_eq(overlap_out[3].position_ms, 2100U)

  let neg_recs = [
    @model.LiteRecord::new(id="n", position_ms=1000U, text="n"),
    @model.LiteRecord::new(id="z", position_ms=3000U, text="z"),
  ]
  let seg_opts = "timeline_segments=1000-1999:-2000,2000-:-1000"
  let dropped = apply_timeline_lite(
    neg_recs,
    parse_process_options(opt_bytes([seg_opts, "negative_policy=drop"])),
  )
  assert_eq(dropped.length(), 1)
  assert_eq(dropped[0].id, "z")
  let clamped = apply_timeline_lite(
    neg_recs,
    parse_process_options(opt_bytes([seg_opts, "negative_policy=clamp"])),
  )
  assert_eq(clamped.length(), 2)
  assert_eq(clamped[0].position_ms, 0U)
  assert_eq(clamped[1].position_ms, 0U)
}

test "script_convert standalone helpers and process_lite_with_report integration" {
  assert_eq(
    convert_script_text_lite("動畫彈幕", "simplified"),
    "动画弹幕",
  )
  assert_eq(
    convert_script_text_lite("动画弹幕", "traditional"),
    "動畫彈幕",
  )
  assert_eq(
    convert_script_text_lite("動畫彈幕", ""),
    "動畫彈幕",
  )
  assert_eq(
    convert_script_text_lite(
      "動畫彈幕",
      "simplified",
      custom_entries=[("動畫", "ANIME")],
    ),
    "ANIME弹幕",
  )
  let recs = [
    @model.LiteRecord::new(id="a", position_ms=1000U, text="動畫彈幕"),
    @model.LiteRecord::new(id="b", position_ms=2000U, text="動畫"),
    @model.LiteRecord::new(id="c", position_ms=3000U, text="动画弹幕"),
  ]
  let conv = convert_script_lite(
    recs,
    opt_bytes(["script_convert=simplified", "script_convert_custom=動畫=>ANIME"]),
  )
  assert_eq(conv[0].text, "ANIME弹幕")
  assert_eq(conv[1].text, "ANIME")
  assert_eq(conv[2].text, "动画弹幕")
  assert_eq(conv[0].id, "a")

  let opts = parse_process_options(
    opt_bytes([
      "script_convert=traditional", "blocked_words=廣告", "dedupe=true",
      "time_window_ms=10000",
    ]),
  )
  let (out, report) = process_lite_with_report(
    [
      @model.LiteRecord::new(id="1", position_ms=1000U, text="广告"),
      @model.LiteRecord::new(id="2", position_ms=2000U, text="动画弹幕"),
      @model.LiteRecord::new(id="3", position_ms=3000U, text="動畫彈幕"),
    ],
    opts,
  )
  assert_eq(report.input_count, 3)
  assert_eq(report.timeline_kept_count, 3)
  assert_eq(report.script_converted, 2)
  assert_eq(report.filtered_count, 2)
  assert_eq(report.grouped_count, 1)
  assert_eq(out.length(), 1)
  assert_eq(out[0].text, "動畫彈幕")
  assert_true(encode_process_report_json(report).contains("\"script_converted\":2"))
}

test "min_likes filters low-like records during the filtering stage" {
  let recs = [
    @model.LiteRecord::new(id="low", text="spam", like_count=1),
    @model.LiteRecord::new(id="mid", text="spam", like_count=5),
    @model.LiteRecord::new(id="high", text="hello", like_count=10),
  ]
  let opts = parse_process_options(
    opt_bytes(["min_likes=5", "blocked_words=spam"]),
  )
  let (out, report) = process_lite_with_report(recs, opts)
  assert_eq(report.filtered_count, 1)
  assert_eq(report.blacklist_hits.length(), 1)
  assert_eq(report.blacklist_hits[0].hit_count, 1)
  assert_eq(report.blacklist_hits[0].samples, ["spam"])
  assert_eq(out.length(), 1)
  assert_eq(out[0].id, "high")
}

test "detaolu whitelist bypasses blacklist and dedupe merging" {
  let recs = [
    @model.LiteRecord::new(id="w1", position_ms=1000U, text="OK123"),
    @model.LiteRecord::new(id="w2", position_ms=2000U, text="OK123"),
    @model.LiteRecord::new(id="b1", position_ms=3000U, text="OK广告"),
    @model.LiteRecord::new(id="m1", position_ms=4000U, text="dup"),
    @model.LiteRecord::new(id="m2", position_ms=5000U, text="dup"),
  ]
  let protected_opts = parse_process_options(
    opt_bytes([
      "whitelist=123,/^dup$/", "keep_whitelist_untouched=true",
      "blocked_words=广告", "dedupe=true", "time_window_ms=10000",
    ]),
  )
  let kept_whitelist = group_dedupe_lite(
    filter_blocked_words_lite(recs, protected_opts),
    protected_opts,
  )
  assert_eq(kept_whitelist.length(), 4)
  assert_eq(kept_whitelist[0].id, "w1")
  assert_eq(kept_whitelist[1].id, "w2")
  assert_eq(kept_whitelist[2].id, "m1")
  assert_eq(kept_whitelist[3].id, "m2")

  let unprotected_opts = parse_process_options(
    opt_bytes([
      "whitelist=OK", "keep_whitelist_untouched=false",
      "blocked_words=广告", "dedupe=true", "time_window_ms=10000",
    ]),
  )
  let unprotected = group_dedupe_lite(
    filter_blocked_words_lite(recs, unprotected_opts),
    unprotected_opts,
  )
  assert_eq(unprotected.length(), 2)
  assert_eq(unprotected[0].text, "OK123")
  assert_eq(unprotected[1].text, "dup")
}

test "detaolu force_rules regex replace_all and literal replacement" {
  let opts = parse_process_options(
    opt_bytes([
      "dedupe=true", "time_window_ms=10000", "append_count_suffix=true",
      "force_rules=/^2[23]{2,}$/=>233||666=>999",
    ]),
  )
  let out = group_dedupe_lite(
    [
      @model.LiteRecord::new(id="a", position_ms=1000U, text="2222"),
      @model.LiteRecord::new(id="b", position_ms=2000U, text="233"),
      @model.LiteRecord::new(id="c", position_ms=2500U, text="23333"),
      @model.LiteRecord::new(id="d", position_ms=3000U, text="x666y"),
      @model.LiteRecord::new(id="e", position_ms=4000U, text="x999y"),
    ],
    opts,
  )
  assert_eq(out.length(), 2)
  assert_eq(out[0].text, "2222\u{200A}x\u{200A}3")
  assert_eq(out[1].text, "x666y\u{200A}x\u{200A}2")
}

test "detaolu time_window_ms sliding window with optional bucket" {
  let recs = [
    @model.LiteRecord::new(id="a", position_ms=1000U, text="same"),
    @model.LiteRecord::new(id="b", position_ms=2000U, text="same"),
    @model.LiteRecord::new(id="c", position_ms=5000U, text="same"),
    @model.LiteRecord::new(id="d", position_ms=6000U, text="same"),
  ]
  let win_opts = parse_process_options(opt_bytes(["time_window_ms=1000"]))
  assert_eq(win_opts.dedupe, None)
  let win_out = group_dedupe_lite(recs, win_opts)
  assert_eq(win_out.length(), 2)
  assert_eq(win_out[0].position_ms, 1000U)
  assert_eq(win_out[1].position_ms, 5000U)

  let bucket_opts = parse_process_options(
    opt_bytes(["group_bucket_ms=10000", "time_window_ms=1000"]),
  )
  let bucket_out = group_dedupe_lite(recs, bucket_opts)
  assert_eq(bucket_out.length(), 2)
  assert_eq(bucket_out[0].position_ms, 1000U)
  assert_eq(bucket_out[1].position_ms, 5000U)
}

test "watermark first_sec strictly skips early candidates unless none >= first_sec" {
  let opts = parse_process_options(
    opt_bytes([
      "watermark_text=测试水印",
      "watermark_secret=secret-1234567890",
      "watermark_resource_key=ep1",
      "watermark_first_sec=5",
      "watermark_interval_sec=300",
      "watermark_max=1",
      "watermark_timestamp_ms=1700000000000",
      "watermark_seed=42",
    ]),
  )
  let mixed = [
    @model.LiteRecord::new(id="early", position_ms=3000U, text="片头弹幕"),
    @model.LiteRecord::new(id="later", position_ms=6000U, text="正片弹幕"),
  ]
  let (out_mixed, rep_mixed) = process_lite_with_report(mixed, opts)
  assert_eq(rep_mixed.watermarks_injected, 1)
  assert_eq(out_mixed[0].text, "片头弹幕")
  assert_true(out_mixed[1].text.contains("\u{200B}"))

  let only_early = [
    @model.LiteRecord::new(id="e1", position_ms=1000U, text="短片一"),
    @model.LiteRecord::new(id="e2", position_ms=3000U, text="短片二"),
  ]
  let (out_early, rep_early) = process_lite_with_report(only_early, opts)
  assert_eq(rep_early.watermarks_injected, 1)
  assert_true(out_early[0].text.contains("\u{200B}"))
  assert_eq(out_early[1].text, "短片二")
}

test "detaolu max_edit_distance and max_cosine similarity clustering" {
  let typo_recs = [
    @model.LiteRecord::new(id="a", position_ms=1000U, text="你指尖跃动的电光"),
    @model.LiteRecord::new(id="b", position_ms=2000U, text="你之间跃动的电光"),
  ]
  let edit_opts = parse_process_options(
    opt_bytes(["time_window_ms=10000", "max_edit_distance=2"]),
  )
  let edit_out = group_dedupe_lite(typo_recs, edit_opts)
  assert_eq(edit_out.length(), 1)

  let no_edit_opts = parse_process_options(
    opt_bytes(["time_window_ms=10000", "max_edit_distance=1"]),
  )
  assert_eq(group_dedupe_lite(typo_recs, no_edit_opts).length(), 2)

  let gram_recs = [
    @model.LiteRecord::new(id="g1", position_ms=1000U, text="abcd"),
    @model.LiteRecord::new(id="g2", position_ms=2000U, text="abcX"),
  ]
  let cosine_opts = parse_process_options(
    opt_bytes(["time_window_ms=10000", "max_cosine=60"]),
  )
  assert_eq(group_dedupe_lite(gram_recs, cosine_opts).length(), 1)
  let strict_opts = parse_process_options(
    opt_bytes(["time_window_ms=10000", "max_cosine=70"]),
  )
  assert_eq(group_dedupe_lite(gram_recs, strict_opts).length(), 2)
}

test "detaolu trim_width, trim_space and trim_ending normalize comparison text" {
  let recs = [
    @model.LiteRecord::new(id="a", position_ms=1000U, text="ＡＢＣ！"),
    @model.LiteRecord::new(id="b", position_ms=2000U, text="ABC"),
    @model.LiteRecord::new(id="c", position_ms=3000U, text="A  B C"),
    @model.LiteRecord::new(id="d", position_ms=4000U, text="A B C"),
  ]
  let opts = parse_process_options(
    opt_bytes([
      "dedupe=true", "time_window_ms=10000", "trim_width=true",
      "trim_space=true", "trim_ending=true",
    ]),
  )
  let out = group_dedupe_lite(recs, opts)
  assert_eq(out.length(), 2)
  assert_eq(out[0].text, "ＡＢＣ！")
  assert_eq(out[1].text, "A  B C")

  let no_space_opts = parse_process_options(
    opt_bytes([
      "dedupe=true", "time_window_ms=10000", "trim_width=true",
      "trim_space=false", "trim_ending=true",
    ]),
  )
  assert_eq(group_dedupe_lite(recs, no_space_opts).length(), 3)
}

test "align_batches_lite preserves separate batches and reports estimates" {
  let ref_batch = [
    @model.LiteRecord::new(id="a1", position_ms=1000U, text="hello"),
    @model.LiteRecord::new(id="a2", position_ms=5000U, text="world"),
  ]
  let shifted = [
    @model.LiteRecord::new(id="b1", position_ms=11000U, text="hello"),
    @model.LiteRecord::new(id="b2", position_ms=15000U, text="world"),
  ]
  let opts = parse_align_options(
    opt_bytes(["reference_index=0", "min_match_ratio=0.8", "bucket_ms=1000"]),
  )
  let (batches, estimates) = align_batches_lite([ref_batch, shifted], opts)
  assert_eq(batches.length(), 2)
  assert_eq(batches[0].length(), 2)
  assert_eq(batches[1].length(), 2)
  assert_eq(batches[1][0].position_ms, 1000U)
  assert_eq(batches[1][1].position_ms, 5000U)
  assert_eq(estimates.length(), 2)
  assert_eq(estimates[0].batch_index, 0)
  assert_eq(estimates[0].estimated_offset_ms, 0)
  assert_true(!estimates[0].applied)
  assert_eq(estimates[1].batch_index, 1)
  assert_eq(estimates[1].estimated_offset_ms, 10000)
  assert_eq(estimates[1].votes, 2)
  assert_eq(estimates[1].match_count, 2)
  assert_true(estimates[1].applied)
  let json = encode_align_estimates_json(estimates)
  assert_true(json.contains("\"batch_index\":1,\"estimated_offset_ms\":10000,\"votes\":2"))
  assert_true(json.contains("\"applied\":true"))
}

test "curate_lite_json matches across distinct batches by text+time and exact id" {
  let batch0 = [
    @model.LiteRecord::new(id="x", position_ms=1000U, text="Hello, World!"),
    @model.LiteRecord::new(id="shared", position_ms=2000U, text="alpha"),
  ]
  let batch1 = [
    @model.LiteRecord::new(id="y", position_ms=1005U, text="helloworld"),
    @model.LiteRecord::new(id="shared", position_ms=8000U, text="beta"),
    @model.LiteRecord::new(id="far", position_ms=9000U, text="helloworld"),
  ]
  let opts = parse_align_options(b"")
  let (batches, report) = curate_lite_json([batch0, batch1], opts, 10U, false)
  assert_eq(batches.length(), 2)
  assert_eq(batches[0].length(), 2)
  assert_eq(batches[0][0].id, "x")
  assert_eq(batches[0][0].position_ms, 1000U)
  assert_eq(batches[1].length(), 3)
  assert_eq(batches[1][0].id, "y")
  assert_eq(batches[1][0].position_ms, 1005U)
  assert_true(report.contains("\"estimates\":["))
  assert_true(report.contains("\"input_record_count\":5"))
  assert_true(report.contains("\"matched_group_count\":2"))
  assert_true(report.contains("\"left_id\":\"x\""))
  assert_true(report.contains("\"right_id\":\"y\""))
  assert_true(report.contains("\"confidence\":0.6"))
  assert_true(report.contains("\"left_id\":\"shared\",\"right_batch_index\":1,\"right_record_index\":1,\"right_id\":\"shared\",\"confidence\":0.95"))

  let no_apply = curate_lite_json([batch0, batch1], opts, 10U, true)
  assert_eq(no_apply.0[1].length(), 3)
  assert_true(no_apply.1.contains("\"matched_group_count\":2"))
  let tight = curate_lite_json([batch0, batch1], opts, 2U, false)
  assert_true(tight.1.contains("\"matched_group_count\":1"))
}
