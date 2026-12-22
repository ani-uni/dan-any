///|
fn detaolu_parity_batch() -> @v3.DanmakuBundle {
  let records : Array[@v3.DanmakuRecord] = []
  for i in 0..<60 {
    let text = "重复文本\{i % 5}"
    let danmaku : @v3.Danmaku = {
      time: Some({ position_ms: (i * 300).reinterpret_as_uint(), duration_ms: None }),
      author: None,
      classification: None,
      appearance: None,
      content: Some({ body: @v3.DanmakuContent_Body::Text(text) }),
      send_time: None,
    }
    records.push({ id: "r\{i}", data: Some(danmaku), content_digest: None })
  }
  {
    records,
    origins: [],
    origin_links: [],
    attachments: [],
    preservation: None,
    weight_signals: [],
    relations: [],
    merge_groups: [],
    dedupe_report: None, header: None,
    origin_metas: [],
  }
}

///|
/// 分片会话与批量实现必须一致（batch 与 report 逐字节相同）。
test "detaolu 会话：budget 1/7/1000 与批量 run 一致" {
  let batch = detaolu_parity_batch()
  let buf : @buffer.Buffer = Buffer()
  batch.write(buf)
  let batch_bytes = buf.to_bytes()
  let req : @v3.PluginRequest = {
    ..Default::default(),
    plugin_id: "dan_any.plugin.detaolu",
    method_: "run",
    payload: batch_bytes,
    created_at_ms: 1764400000000UL,
  }
  let baseline = run_plugin(req)
  for budget in [1, 7, 1000] {
    let session = DetaoluPluginSession::new(req)
    let mut out : Bytes = Bytes::make(0, b'\x00')
    let mut steps = 0
    while steps < 1000 {
      steps += 1
      match session.step(budget) {
        @adapter_api.ExportStep::Running(_, _) => ()
        @adapter_api.ExportStep::Done(bytes) => {
          out = bytes
          break
        }
      }
    }
    let decoded = @v3.PluginResponse::read(@lib.BytesReader::from_bytes(out))
    assert_eq(decoded.status, baseline.status)
    assert_eq(decoded.output_bundle, baseline.output_bundle)
    assert_eq(decoded.report, baseline.report)
  }
}

///|
/// similar 的分片会话与批量实现一致。
test "detaolu 会话：similar budget 1/7 与批量一致" {
  let batch = detaolu_parity_batch()
  let buf : @buffer.Buffer = Buffer()
  batch.write(buf)
  let req : @v3.PluginRequest = {
    ..Default::default(),
    plugin_id: "dan_any.plugin.detaolu",
    method_: "similar",
    payload: buf.to_bytes(),
    created_at_ms: 1764400000000UL,
  }
  let baseline = run_plugin(req)
  for budget in [1, 7] {
    let session = DetaoluPluginSession::new(req)
    let mut out : Bytes = Bytes::make(0, b'\x00')
    let mut steps = 0
    while steps < 1000 {
      steps += 1
      match session.step(budget) {
        @adapter_api.ExportStep::Running(_, _) => ()
        @adapter_api.ExportStep::Done(bytes) => {
          out = bytes
          break
        }
      }
    }
    let decoded = @v3.PluginResponse::read(@lib.BytesReader::from_bytes(out))
    assert_eq(decoded.output_bundle, baseline.output_bundle)
  }
}

///|
fn detaolu_feature_batch() -> @v3.DanmakuBundle {
  let records : Array[@v3.DanmakuRecord] = []
  for i in 0..<12 {
    let text = if i == 3 || i == 9 { "广告内容" } else { "重复文本\{i % 3}" }
    let danmaku : @v3.Danmaku = {
      time: Some({ position_ms: (i * 300).reinterpret_as_uint(), duration_ms: None }),
      author: None,
      classification: None,
      appearance: Some({ placement: @v3.PLACEMENT_SCROLL_RTL, font: None }),
      content: Some({ body: @v3.DanmakuContent_Body::Text(text) }),
      send_time: None,
    }
    records.push({ id: "r\{i}", data: Some(danmaku), content_digest: None })
  }
  let origins : Array[@v3.OriginRecord] = [
    {
      id: "o_renren", meta_index: 0U,
      source_danmaku: None, source_author: None,
      fidelity: None, imported_at_ms: None, extensions: [], platform_id: "",
    },
    {
      id: "o_bili", meta_index: 1U,
      source_danmaku: None, source_author: None,
      fidelity: None, imported_at_ms: None, extensions: [], platform_id: "",
    },
  ]
  let links : Array[@v3.OriginLink] = []
  for i in 0..<12 {
    let oid = if i % 2 == 0 { "o_renren" } else { "o_bili" }
    links.push({ record_id: "r\{i}", origins: [{ origin_id: oid, locator: None, raw: None }] })
  }
  {
    records,
    origins,
    origin_links: links,
    attachments: [],
    preservation: None,
    weight_signals: [],
    relations: [],
    merge_groups: [],
    dedupe_report: None,
    header: None,
    origin_metas: [],
  }
}

///|
/// 新增配置字段（计数后缀、来源归一化、黑名单统计）在会话与批量路径逐字节一致。
test "detaolu 会话：新字段配置在 budget 1/7/1000 下与批量 run 一致" {
  let batch = detaolu_feature_batch()
  let bbuf : @buffer.Buffer = Buffer()
  batch.write(bbuf)
  let config : @v3.DetaoluConfig = {
    ..Default::default(),
    time_window_ms: 30000U,
    max_edit_distance: 2U,
    max_cosine: 100U,
    trim_ending: true,
    trim_space: true,
    trim_width: true,
    blacklist: [@v3.DetaoluRegexRule::{ pattern: "广告", is_regex: false, flags: "" }],
    cross_mode: true,
    keep_whitelist_untouched: false,
    min_weight: 0.0,
    non_strict: false,
    append_count_suffix: Some(true),
    count_suffix_format: Some("{text} ({count})"),
    normalize_by_distinct_origins: Some(true),
    blacklist_sample_limit: Some(3U),
  }
  let cbuf : @buffer.Buffer = Buffer()
  config.write(cbuf)
  let req : @v3.PluginRequest = {
    ..Default::default(),
    plugin_id: "dan_any.plugin.detaolu",
    method_: "run",
    payload: bbuf.to_bytes(),
    config: cbuf.to_bytes(),
    created_at_ms: 1764400000000UL,
  }
  let baseline = run_plugin(req)
  let base_report = @v3.DetaoluReport::read(@lib.BytesReader::from_bytes(baseline.report))
  assert_eq(base_report.blacklist_stats.length(), 1)
  assert_eq(base_report.blacklist_stats[0].hit_count, 2U)
  assert_eq(base_report.blacklist_stats[0].samples[0], "广告内容")
  for budget in [1, 7, 1000] {
    let session = DetaoluPluginSession::new(req)
    let mut out : Bytes = Bytes::make(0, b'\x00')
    let mut steps = 0
    while steps < 1000 {
      steps += 1
      match session.step(budget) {
        @adapter_api.ExportStep::Running(_, _) => ()
        @adapter_api.ExportStep::Done(bytes) => {
          out = bytes
          break
        }
      }
    }
    let decoded = @v3.PluginResponse::read(@lib.BytesReader::from_bytes(out))
    assert_eq(decoded.status, baseline.status)
    assert_eq(decoded.output_bundle, baseline.output_bundle)
    assert_eq(decoded.report, baseline.report)
  }
}

///|
/// 新增配置（时间点容差、决策开关、剥离后缀、屏蔽词/无效正则、点赞汇总、渐变继承）
/// 在会话与批量路径逐字节一致。
test "detaolu 会话：新配置在 budget 1/7/1000 下与批量 run 一致" {
  let records : Array[@v3.DanmakuRecord] = []
  for i in 0..<30 {
    let group = i / 6
    let pos = (group * 100 + (i % 6) * 4).reinterpret_as_uint()
    let text = if i % 7 == 0 {
      "广告内容"
    } else {
      "重复文本\{i % 5}\u{200A}x\u{200A}2"
    }
    let danmaku : @v3.Danmaku = {
      time: Some({ position_ms: pos, duration_ms: None }),
      author: None,
      classification: None,
      appearance: Some({ placement: @v3.PLACEMENT_SCROLL_RTL, font: None }),
      content: Some({ body: @v3.DanmakuContent_Body::Text(text) }),
      send_time: None,
    }
    records.push({ id: "r\{i}", data: Some(danmaku), content_digest: None })
  }
  let bundle : @v3.DanmakuBundle = {
    records,
    origins: [],
    origin_links: [],
    attachments: [],
    preservation: None,
    weight_signals: [],
    relations: [],
    merge_groups: [],
    dedupe_report: None,
    header: None,
    origin_metas: [],
  }
  let bbuf : @buffer.Buffer = Buffer()
  bundle.write(bbuf)
  let config : @v3.DetaoluConfig = {
    ..Default::default(),
    time_window_ms: 0U,
    max_edit_distance: 2U,
    max_cosine: 100U,
    trim_ending: true,
    trim_space: true,
    trim_width: true,
    cross_mode: true,
    time_point_tolerance_ms: Some(10U),
    strip_count_suffix: Some(true),
    include_decisions: Some(true),
    aggregate_likes: Some(true),
    inherit_gradient: Some(true),
    blocked_words_raw: Some("广告, /foo.*bar/i, /[/"),
    blacklist_sample_limit: Some(3U),
  }
  let cbuf : @buffer.Buffer = Buffer()
  config.write(cbuf)
  let req : @v3.PluginRequest = {
    ..Default::default(),
    plugin_id: "dan_any.plugin.detaolu",
    method_: "run",
    payload: bbuf.to_bytes(),
    config: cbuf.to_bytes(),
    created_at_ms: 1764400000000UL,
  }
  let baseline = run_plugin(req)
  let report = @v3.DetaoluReport::read(@lib.BytesReader::from_bytes(baseline.report))
  assert_eq(report.invalid_patterns, ["["])
  assert_eq(report.filter_decisions.length(), 30)
  assert_true(report.dropped_count > 0U)
  assert_true(report.merged_count > 0U)
  for budget in [1, 7, 1000] {
    let session = DetaoluPluginSession::new(req)
    let mut out : Bytes = Bytes::make(0, b'\x00')
    let mut steps = 0
    while steps < 1000 {
      steps += 1
      match session.step(budget) {
        @adapter_api.ExportStep::Running(_, _) => ()
        @adapter_api.ExportStep::Done(bytes) => {
          out = bytes
          break
        }
      }
    }
    let decoded = @v3.PluginResponse::read(@lib.BytesReader::from_bytes(out))
    assert_eq(decoded.status, baseline.status)
    assert_eq(decoded.output_bundle, baseline.output_bundle)
    assert_eq(decoded.report, baseline.report)
  }
}
