// AssOptions 配置项、protobuf 解码、布局留白、样式优先级与分片导出一致性测试。

///|
fn encode_ass_options(opt : @v3.AssOptions) -> Bytes {
  let buf : @buffer.Buffer = Buffer()
  ignore(try { opt.write(buf); Ok(()) } catch { e => Err(e) })
  buf.to_bytes()
}

///|
fn make_styled_record(
  id : String,
  text : String,
  placement : @v3.Placement,
  position_ms : UInt,
  size_px : UInt?,
  opacity : UInt?,
  bold : Bool?,
) -> @v3.DanmakuRecord {
  let data : @v3.Danmaku = {
    time: Some({ position_ms, duration_ms: None }),
    author: None,
    classification: None,
    appearance: Some({
      placement,
      font: Some({
        size_px,
        color_argb: Some(0xFFFFFFFFU),
        opacity,
        bold,
        gradient: None,
      }),
    }),
    content: Some({ body: @v3.DanmakuContent_Body::Text(text) }),
    send_time: None,
  }
  { id, data: Some(data), content_digest: Some(@digest.semantic_digest(data)) }
}

///|
fn make_bundle(records : Array[@v3.DanmakuRecord]) -> @v3.DanmakuBundle {
  {
    records,
    origins: [],
    origin_links: [],
    attachments: [],
    preservation: None,
    weight_signals: [],
    relations: [],
    merge_groups: [],
    header: None,
    dedupe_report: None,
    origin_metas: [],
  }
}

///|
test "format_ass_number：清理尾零并保留最多三位小数" {
  assert_eq(format_ass_number(0.0), "0")
  assert_eq(format_ass_number(-1.5), "0")
  assert_eq(format_ass_number(2.0), "2")
  assert_eq(format_ass_number(1.5), "1.5")
  assert_eq(format_ass_number(1.3333), "1.333")
  assert_eq(format_ass_number(2.6667), "2.667")
  assert_eq(format_ass_number(0.05), "0.05")
}

///|
test "AssOptions::from_bytes：显式零值/false 与未设置区分" {
  let proto : @v3.AssOptions = {
    ..@v3.AssOptions::default(),
    opacity: Some(0U),
    outline: Some(0.0),
    shadow: Some(1.333),
    max_delay_ms: Some(0U),
    bottom_reserve_px: Some(0),
    include_raw: Some(false),
    drop_overflow: Some(true),
  }
  let opts = AssOptions::from_bytes(encode_ass_options(proto))
  assert_eq(opts.opacity, 0U)
  assert_eq(opts.outline, 0.0)
  assert_eq(opts.shadow, 1.333)
  assert_eq(opts.max_delay_ms, 0U)
  assert_eq(opts.bottom_reserve_px, 0)
  assert_eq(opts.include_raw, false)
  assert_eq(opts.drop_overflow, true)
  // 未设置字段保持默认值
  assert_eq(opts.play_res_x, 1920)
  assert_eq(opts.play_res_y, 1080)
  assert_eq(opts.font_name, "SimHei")
  assert_eq(opts.base_font_size, 25U)
}

///|
test "AssOptions::from_bytes：非法 protobuf 返回 MalformedInput" {
  let bad = Bytes::from_array([b'\xFF', b'\xFF', b'\xFF', b'\xFF', b'\xFF', b'\xFF', b'\xFF', b'\xFF', b'\xFF', b'\xFF', b'\xFF'])
  let r : Result[AssOptions, Error] = try Ok(AssOptions::from_bytes(bad)) catch {
    e => Err(e)
  }
  assert_true(r is Err(_))
}

///|
test "AssOptions：font_size_mode 三模式（FALLBACK / OVERRIDE / SCALE）" {
  let bundle = make_bundle([
    make_styled_record("r0", "ddplay25", @v3.Placement::PLACEMENT_SCROLL_RTL, 1000U, Some(25U), None, None),
    make_styled_record("r1", "big36", @v3.Placement::PLACEMENT_SCROLL_RTL, 2000U, Some(36U), None, None),
    make_styled_record("r2", "unset", @v3.Placement::PLACEMENT_SCROLL_RTL, 3000U, None, None, None),
  ])
  let t : &@adapter_api.DanmakuTransformer = AssTransformer::new()

  // FALLBACK：保留 25/36，仅 None 回退 40
  let fb = encode_ass_options({
    ..@v3.AssOptions::default(),
    base_font_size: Some(40U),
    include_raw: Some(false),
    font_size_mode: Some(@v3.AssFontSizeMode::ASS_FONT_SIZE_MODE_FALLBACK),
  })
  let fb_text = @utf8.decode(t.export_bytes_with_config(bundle, fb)[:])
  assert_true(fb_text.contains("\\fs25}ddplay25"))
  assert_true(fb_text.contains("\\fs36}big36"))
  assert_true(fb_text.contains("\\fs40}unset"))

  // OVERRIDE：全部强制 40
  let ov = encode_ass_options({
    ..@v3.AssOptions::default(),
    base_font_size: Some(40U),
    include_raw: Some(false),
    font_size_mode: Some(@v3.AssFontSizeMode::ASS_FONT_SIZE_MODE_OVERRIDE),
  })
  let ov_text = @utf8.decode(t.export_bytes_with_config(bundle, ov)[:])
  assert_true(ov_text.contains("\\fs40}ddplay25"))
  assert_true(ov_text.contains("\\fs40}big36"))
  assert_true(ov_text.contains("\\fs40}unset"))

  // SCALE：25→50，36→72，None→50
  let sc = encode_ass_options({
    ..@v3.AssOptions::default(),
    base_font_size: Some(50U),
    include_raw: Some(false),
    font_size_mode: Some(@v3.AssFontSizeMode::ASS_FONT_SIZE_MODE_SCALE),
  })
  let sc_text = @utf8.decode(t.export_bytes_with_config(bundle, sc)[:])
  assert_true(sc_text.contains("\\fs50}ddplay25"))
  assert_true(sc_text.contains("\\fs72}big36"))
  assert_true(sc_text.contains("\\fs50}unset"))
}

///|
test "AssOptions：opacity（含 0 全透明）与 bold 样式及 override 行为" {
  let bundle = make_bundle([
    make_styled_record("r0", "default_rec", @v3.Placement::PLACEMENT_SCROLL_RTL, 1000U, None, None, None),
    make_styled_record("r1", "explicit_rec", @v3.Placement::PLACEMENT_SCROLL_RTL, 2000U, None, Some(100U), Some(false)),
  ])
  let t : &@adapter_api.DanmakuTransformer = AssTransformer::new()

  // opacity=0, bold=true, 不覆盖记录显式值
  let cfg = encode_ass_options({
    ..@v3.AssOptions::default(),
    opacity: Some(0U),
    bold: Some(true),
    outline: Some(1.333),
    shadow: Some(0.5),
    include_raw: Some(false),
  })
  let text = @utf8.decode(t.export_bytes_with_config(bundle, cfg)[:])
  assert_true(text.contains("&HFFFFFFFF,&HFFFFFFFF,&HFF000000,&HFF000000,1,0,0,0,100,100,0,0,1,1.333,0.5,7"))
  // default_rec 继承 style alpha/bold，不额外写 \alpha/\b
  assert_true(text.contains("\\fs25}default_rec"))
  // explicit_rec 显式 opacity=100, bold=false → 写 \alpha&H00&\b0
  assert_true(text.contains("\\alpha&H00&\\b0}explicit_rec"))

  // 开启 override_opacity / override_bold → 强制走 style
  let cfg_ov = encode_ass_options({
    ..@v3.AssOptions::default(),
    opacity: Some(0U),
    bold: Some(true),
    override_opacity: Some(true),
    override_bold: Some(true),
    include_raw: Some(false),
  })
  let text_ov = @utf8.decode(t.export_bytes_with_config(bundle, cfg_ov)[:])
  assert_true(!text_ov.contains("\\alpha&H00&"))
  assert_true(!text_ov.contains("\\b0"))
}

///|
test "layout：line_gap、side_margin 与 drop_overflow" {
  let options : AssOptions = {
    ..AssOptions::default(),
    play_res_x: 400,
    play_res_y: 120,
    bottom_reserve_px: 0,
    outline: 0.0,
    line_gap: 10.0,
    side_margin: 15.0,
    max_delay_ms: 0U,
    drop_overflow: false,
  }
  let items = [
    scroll_item("abc", 0U, 0),
    scroll_item("def", 0U, 1),
    {
      text: "bot",
      placement: @v3.Placement::PLACEMENT_BOTTOM,
      size_px: 25U,
      color_argb: 0xFFFFFFFFU,
      opacity: 100U,
      bold: false,
      position_ms: 0U,
      order: 2,
    },
  ]
  let laid = layout_items(items, options, None)
  assert_eq(laid.length(), 3)
  // 第一条从 line_gap=10 起算
  assert_eq(laid[0].top, 10)
  // 第二条与第一条间隔 line_gap=10（10 + 25 + 10 = 45）
  assert_eq(laid[1].top, 45)
  // 底部弹幕位于字幕保护区上沿（120 - 0 - 25 = 95）
  assert_eq(laid[2].top, 95)

  // drop_overflow=true 时超出轨道的弹幕被跳过而非写 Comment
  let tight : AssOptions = {
    ..AssOptions::default(),
    play_res_x: 200,
    play_res_y: 40,
    bottom_reserve_px: 0,
    outline: 0.0,
    max_delay_ms: 0U,
    drop_overflow: true,
  }
  let overflow_items : Array[AssItem] = [
    {
      text: "t1",
      placement: @v3.Placement::PLACEMENT_TOP,
      size_px: 25U,
      color_argb: 0xFFFFFFFFU,
      opacity: 100U,
      bold: false,
      position_ms: 0U,
      order: 0,
    },
    {
      text: "t2",
      placement: @v3.Placement::PLACEMENT_TOP,
      size_px: 25U,
      color_argb: 0xFFFFFFFFU,
      opacity: 100U,
      bold: false,
      position_ms: 0U,
      order: 1,
    },
  ]
  let dropped = layout_items(overflow_items, tight, None)
  assert_eq(dropped.length(), 1)
  assert_true(!dropped[0].comment)

  // side_margin 对同轨滚动起播延迟生效
  let no_margin : AssOptions = {
    ..AssOptions::default(),
    play_res_x: 200,
    play_res_y: 40,
    bottom_reserve_px: 0,
    outline: 0.0,
    side_margin: 0.0,
    max_delay_ms: 8000U,
  }
  let with_margin : AssOptions = { ..no_margin, side_margin: 40.0 }
  let pair = [scroll_item("hello", 0U, 0), scroll_item("world", 0U, 1)]
  let r0 = layout_items(pair, no_margin, None)
  let r1 = layout_items(pair, with_margin, None)
  assert_true(r1[1].start_ms > r0[1].start_ms)
}

///|
test "AssExportSession::new_with_config 与 encode_ass_params 逐字节一致" {
  let bundle = make_bundle([
    make_styled_record("r0", "alpha", @v3.Placement::PLACEMENT_SCROLL_RTL, 1000U, Some(25U), None, None),
    make_styled_record("r1", "beta", @v3.Placement::PLACEMENT_TOP, 2000U, Some(30U), None, None),
    make_styled_record("r2", "gamma", @v3.Placement::PLACEMENT_BOTTOM, 3000U, None, None, None),
  ])
  let cfg = encode_ass_params(Bytes::make(0, b'\x00'), [
    ("play_res_x", "1280"),
    ("play_res_y", "720"),
    ("font_name", "Microsoft YaHei"),
    ("base_font_size", "36"),
    ("font_size_mode", "override"),
    ("outline", "1.333"),
    ("opacity", "80"),
    ("line_gap", "2"),
    ("side_margin", "4"),
    ("include_raw", "false"),
  ])
  let t : &@adapter_api.DanmakuTransformer = AssTransformer::new()
  let whole = t.export_bytes_with_config(bundle, cfg)
  let session = AssExportSession::new_with_config(AssTransformer::new(), bundle, cfg)
  let mut stepped : Bytes? = None
  for _ in 0..<10 {
    match session.step(1) {
      @adapter_api.ExportStep::Running(_, _) => ()
      @adapter_api.ExportStep::Done(b) => {
        stepped = Some(b)
        break
      }
    }
  }
  assert_eq(stepped, Some(whole))
  let text = @utf8.decode(whole[:])
  assert_true(text.contains("PlayResX: 1280"))
  assert_true(text.contains("PlayResY: 720"))
  assert_true(text.contains("Style: Default,Microsoft YaHei,36,"))
  assert_true(text.contains(",1.333,0,7,"))
  assert_true(text.contains("\\fs36}alpha"))
  assert_true(text.contains("\\fs36}beta"))
  assert_true(text.contains("\\fs36}gamma"))
  assert_true(!text.contains("DanAnyV3"))
}

///|
test "AssOptions：scroll_area 编解码、边界归一化与固定弹幕居中贴底输出" {
  let clamped = AssOptions::from_bytes(
    encode_ass_options({ ..@v3.AssOptions::default(), scroll_area: Some(1.5) }),
  )
  assert_eq(clamped.scroll_area, 1.0)
  let fallback = AssOptions::from_bytes(
    encode_ass_options({ ..@v3.AssOptions::default(), scroll_area: Some(0.0) }),
  )
  assert_eq(fallback.scroll_area, 1.0)

  let cfg = encode_ass_params(Bytes::make(0, b'\x00'), [
    ("play_res_x", "1920"),
    ("play_res_y", "1080"),
    ("base_font_size", "40"),
    ("font_size_mode", "override"),
    ("outline", "2"),
    ("line_gap", "2"),
    ("bottom_reserve_px", "60"),
    ("scroll_area", "0.4"),
    ("max_delay_ms", "0"),
    ("drop_overflow", "true"),
    ("include_raw", "false"),
  ])
  let records : Array[@v3.DanmakuRecord] = []
  for i in 0..<12 {
    records.push(
      make_styled_record(
        "s\{i}",
        "scroll-\{i}",
        @v3.Placement::PLACEMENT_SCROLL_RTL,
        1000U,
        None,
        None,
        None,
      ),
    )
  }
  records.push(
    make_styled_record("t0", "top-one", @v3.Placement::PLACEMENT_TOP, 1000U, None, None, None),
  )
  records.push(
    make_styled_record("b0", "bot-one", @v3.Placement::PLACEMENT_BOTTOM, 1000U, None, None, None),
  )
  let t : &@adapter_api.DanmakuTransformer = AssTransformer::new()
  let text = @utf8.decode(t.export_bytes_with_config(make_bundle(records), cfg)[:])
  assert_true(text.contains("\\an8\\pos(960,2)"))
  assert_true(text.contains("\\an2\\pos(960,1020)"))
  // 无 raw 往返后顶部与底部弹幕位置语义仍保持准确
  let adapter : &@adapter_api.DanmakuAdapter = AssAdapter::new()
  let back = adapter.import_bytes(@utf8.encode(text), @identity.DeterministicRecordIdProvider::new(9L))
  let mut saw_top = false
  let mut saw_bottom = false
  for rec in back.records {
    let data = rec.data.unwrap()
    match data.content.unwrap().body {
      @v3.DanmakuContent_Body::Text("top-one") => {
        assert_eq(data.appearance.unwrap().placement, @v3.Placement::PLACEMENT_TOP)
        saw_top = true
      }
      @v3.DanmakuContent_Body::Text("bot-one") => {
        assert_eq(data.appearance.unwrap().placement, @v3.Placement::PLACEMENT_BOTTOM)
        saw_bottom = true
      }
      _ => ()
    }
  }
  assert_true(saw_top)
  assert_true(saw_bottom)
}

///|
test "AssOptions：reference_height 按画布高度缩放尺寸参数" {
  let hd = AssOptions::from_bytes(
    encode_ass_options({
      ..@v3.AssOptions::default(),
      play_res_x: Some(1280),
      play_res_y: Some(720),
      reference_height: Some(1080U),
      base_font_size: Some(25U),
      outline: Some(2.0),
      shadow: Some(1.5),
      line_gap: Some(2.0),
      side_margin: Some(4.0),
      bottom_reserve_px: Some(60),
    }),
  )
  assert_eq(hd.base_font_size, 17U)
  assert_eq(hd.outline, 1.333)
  assert_eq(hd.shadow, 1.0)
  assert_eq(hd.line_gap, 1.333)
  assert_eq(hd.side_margin, 2.667)
  assert_eq(hd.bottom_reserve_px, 40)

  let uhd = AssOptions::from_bytes(
    encode_ass_options({
      ..@v3.AssOptions::default(),
      play_res_x: Some(3840),
      play_res_y: Some(2160),
      reference_height: Some(1080U),
      base_font_size: Some(25U),
      outline: Some(2.0),
      shadow: Some(1.5),
      line_gap: Some(2.0),
      side_margin: Some(4.0),
      bottom_reserve_px: Some(60),
    }),
  )
  assert_eq(uhd.base_font_size, 50U)
  assert_eq(uhd.outline, 4.0)
  assert_eq(uhd.shadow, 3.0)
  assert_eq(uhd.line_gap, 4.0)
  assert_eq(uhd.side_margin, 8.0)
  assert_eq(uhd.bottom_reserve_px, 120)

  let bundle = make_bundle([
    make_styled_record(
      "r0",
      "scaled",
      @v3.Placement::PLACEMENT_SCROLL_RTL,
      1000U,
      None,
      None,
      None,
    ),
  ])
  let cfg = encode_ass_params(Bytes::make(0, b'\x00'), [
    ("play_res_x", "1280"),
    ("play_res_y", "720"),
    ("reference_height", "1080"),
    ("shadow", "1.5"),
    ("line_gap", "2"),
    ("side_margin", "4"),
    ("bottom_reserve_px", "60"),
    ("include_raw", "false"),
  ])
  let t : &@adapter_api.DanmakuTransformer = AssTransformer::new()
  let text = @utf8.decode(t.export_bytes_with_config(bundle, cfg)[:])
  assert_true(
    text.contains(
      "Style: Default,SimHei,17,&H00FFFFFF,&H00FFFFFF,&H00000000,&H00000000,0,0,0,0,100,100,0,0,1,1.333,1,7",
    ),
  )
  assert_true(text.contains("\\fs17}scaled"))

  let direct : AssOptions = {
    ..AssOptions::default(),
    play_res_y: 720,
    reference_height: Some(1080U),
    shadow: 1.5,
    include_raw: false,
  }
  let direct_transformer : &@adapter_api.DanmakuTransformer = AssTransformer::with_options(
    direct,
  )
  let direct_text = @utf8.decode(direct_transformer.export_bytes(bundle))
  assert_true(direct_text.contains("Style: Default,SimHei,17,"))
  assert_true(direct_text.contains(",1.333,1,7,"))
  assert_true(direct_text.contains("\\fs17}scaled"))
}

///|
test "AssOptions：reference_height 未设置或为 0 保持原值" {
  let proto : @v3.AssOptions = {
    ..@v3.AssOptions::default(),
    play_res_y: Some(720),
    base_font_size: Some(25U),
    outline: Some(2.0),
    shadow: Some(1.5),
    line_gap: Some(2.0),
    side_margin: Some(4.0),
    bottom_reserve_px: Some(60),
  }
  let unchanged = AssOptions::from_bytes(encode_ass_options(proto))
  let zero = AssOptions::from_bytes(
    encode_ass_options({ ..proto, reference_height: Some(0U) }),
  )
  for options in [unchanged, zero] {
    assert_eq(options.base_font_size, 25U)
    assert_eq(options.outline, 2.0)
    assert_eq(options.shadow, 1.5)
    assert_eq(options.line_gap, 2.0)
    assert_eq(options.side_margin, 4.0)
    assert_eq(options.bottom_reserve_px, 60)
  }

  let tiny = AssOptions::from_bytes(
    encode_ass_options({
      ..@v3.AssOptions::default(),
      play_res_y: Some(1),
      reference_height: Some(1080U),
      base_font_size: Some(25U),
      bottom_reserve_px: Some(60),
    }),
  )
  assert_eq(tiny.base_font_size, 1U)
  assert_eq(tiny.bottom_reserve_px, 0)
}

///|
test "exporter：控制字符与字体名清理" {
  let bundle = make_bundle([
    make_styled_record(
      "r0",
      "a\u{0000}b\u{0007}c\u{001B}d\u{007F}e\nnext",
      @v3.Placement::PLACEMENT_SCROLL_RTL,
      1000U,
      Some(25U),
      None,
      None,
    ),
    make_styled_record(
      "r1",
      "\u{0000}\u{0007}\u{001B}\u{007F}",
      @v3.Placement::PLACEMENT_SCROLL_RTL,
      2000U,
      Some(25U),
      None,
      None,
    ),
    make_styled_record(
      "r2",
      "ok",
      @v3.Placement::PLACEMENT_SCROLL_RTL,
      3000U,
      Some(25U),
      None,
      None,
    ),
  ])
  let t : &@adapter_api.DanmakuTransformer = AssTransformer::new()
  let cfg = encode_ass_options({
    ..@v3.AssOptions::default(),
    font_name: Some(" Bad,Font\nName\rX "),
    include_raw: Some(false),
  })
  let text = @utf8.decode(t.export_bytes_with_config(bundle, cfg)[:])
  assert_true(text.contains("Style: Default,Bad Font Name X,25,"))
  assert_true(text.contains("a b c d e\\Nnext"))
  assert_true(!text.contains("\u{0000}"))
  assert_true(!text.contains("\u{0007}"))
  assert_true(!text.contains("\u{001B}"))
  assert_true(!text.contains("\u{007F}"))
  let mut dialogue_count = 0
  for line in text.split("\n") {
    if line.has_prefix("Dialogue:") {
      dialogue_count += 1
    }
  }
  assert_eq(dialogue_count, 2)

  let empty_font_cfg = encode_ass_options({
    ..@v3.AssOptions::default(),
    font_name: Some(" ,\n "),
    include_raw: Some(false),
  })
  let fallback_text = @utf8.decode(t.export_bytes_with_config(bundle, empty_font_cfg)[:])
  assert_true(fallback_text.contains("Style: Default,SimHei,25,"))
}

///|
test "AssOptions：top_area 与 bottom_ignore_reserve 编解码、边界归一化与 CLI 参数" {
  let inherited = AssOptions::from_proto({
    ..@v3.AssOptions::default(),
    scroll_area: Some(0.4),
  })
  assert_eq(inherited.top_area, None)
  let clamped = AssOptions::from_bytes(
    encode_ass_options({ ..@v3.AssOptions::default(), top_area: Some(1.5) }),
  )
  assert_eq(clamped.top_area, Some(1.0))
  let fallback = AssOptions::from_bytes(
    encode_ass_options({
      ..@v3.AssOptions::default(),
      scroll_area: Some(0.4),
      top_area: Some(0.0),
    }),
  )
  assert_eq(fallback.top_area, Some(0.4))
  assert_true(!AssOptions::default().bottom_ignore_reserve)
  let ignored = AssOptions::from_bytes(
    encode_ass_options({ ..@v3.AssOptions::default(), bottom_ignore_reserve: Some(true) }),
  )
  assert_true(ignored.bottom_ignore_reserve)

  let cfg = encode_ass_params(Bytes::make(0, b'\x00'), [
    ("play_res_y", "1080"),
    ("base_font_size", "40"),
    ("bottom_reserve_px", "60"),
    ("scroll_area", "0.4"),
    ("top_area", "0.6"),
    ("bottom_ignore_reserve", "true"),
    ("max_delay_ms", "0"),
    ("drop_overflow", "true"),
    ("include_raw", "false"),
  ])
  let from_params = AssOptions::from_bytes(cfg)
  assert_eq(from_params.top_area, Some(0.6))
  assert_true(from_params.bottom_ignore_reserve)
  let records = [
    make_styled_record("t0", "top-one", @v3.Placement::PLACEMENT_TOP, 1000U, None, None, None),
    make_styled_record("b0", "bot-one", @v3.Placement::PLACEMENT_BOTTOM, 1000U, None, None, None),
  ]
  let t : &@adapter_api.DanmakuTransformer = AssTransformer::new()
  let text = @utf8.decode(t.export_bytes_with_config(make_bundle(records), cfg)[:])
  assert_true(text.contains("\\an8\\pos(960,0)"))
  assert_true(text.contains("\\an2\\pos(960,1080)"))
}
