fn opt_bytes(lines : Array[String]) -> Bytes {
  @utf8.encode(lines.join("\n") + "\n")
}

test "parse_process_options supports bare and proc. keys" {
  let opts = parse_process_options(
    opt_bytes([
      "clip_start_ms=100", "proc.clip_end_ms=9000", "offset_ms=-50",
      "scale_ratio=0.5", "negative_policy=clamp", "group_bucket_ms=60000",
      "time_point_tolerance_ms=10", "cross_mode=true", "strip_count_suffix=1",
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
  assert_eq(tol_out[1].id, "t3")
  assert_eq(tol_out[2].id, "t4")

  let cross_recs = [
    @model.LiteRecord::new(id="c1", position_ms=100U, placement=@model.PLACEMENT_SCROLL_RTL, text="x"),
    @model.LiteRecord::new(id="c2", position_ms=100U, placement=@model.PLACEMENT_TOP, text="x"),
  ]
  let separate = group_dedupe_lite(cross_recs, parse_process_options(b""))
  assert_eq(separate.length(), 2)
  let cross_out = group_dedupe_lite(
    cross_recs,
    parse_process_options(opt_bytes(["cross_mode=true"])),
  )
  assert_eq(cross_out.length(), 1)

  let strip_recs = [
    @model.LiteRecord::new(id="s1", position_ms=100U, text="same\u{200A}x\u{200A}3"),
    @model.LiteRecord::new(id="s2", position_ms=100U, text="same"),
  ]
  let strip_opts = parse_process_options(
    opt_bytes(["strip_count_suffix=true", "append_count_suffix=true"]),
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
      "blocked_words=spam", "append_count_suffix=true", "aggregate_likes=true",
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
