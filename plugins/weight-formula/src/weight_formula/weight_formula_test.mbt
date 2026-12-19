// weight-formula 测试

///|
fn mk_ext(platform : String, key : String, value : Double) -> @v3.ExtensionPayload {
  let json = "{\"" + key + "\":" + value.to_string() + "}"
  { platform, payload_type: "\{platform}.signals", version: 1U, data: @utf8.encode(json), }
}

///|
fn batch_with(exts : Array[@v3.ExtensionPayload]) -> @v3.DanmakuBundle {
  let d : @v3.Danmaku = {
    time: Some({ position_ms: 1000U, duration_ms: None }),
    author: None, classification: None, appearance: None,
    content: Some({ body: @v3.DanmakuContent_Body::Text("x") }), send_time: None,
  }
  { records: [{ id: "r1", data: Some(d), content_digest: None }],
    origins: [{ id: "o1", platform: "bili", format: "bili.xml", source_media: None, source_danmaku: None, source_author: None, adapter_id: "", adapter_version: "", fidelity: None, imported_at_ms: None, extensions: exts }],
    origin_links: [{ record_id: "r1", origins: [{ origin_id: "o1", locator: None, raw: None }] }],
    attachments: [], preservation: None, weight_signals: [], relations: [], merge_groups: [], dedupe_report: None, header: None }
}

///|
test "DIRECT：从 bili.signals 读取原始值并夹到 0..1" {
  let b = batch_with([mk_ext("bili", "like", 0.6)])
  let rule : @v3.WeightRule = {
    kind: @v3.WEIGHT_RULE_DIRECT, platform: "bili", signal_key: "like",
    scale: 1.0, offset: 0.0, threshold: 0.0, weight: 1.0, min_value: 0.0, max_value: 1.0,
  }
  let config : @v3.WeightFormulaConfig = {
    aggregation: @v3.WEIGHT_AGG_MAX,
    rules: [rule],
    algorithm_id: "dan_any.formula.test",
    algorithm_version: "1",
  }
  let out = apply_formulas(b, config, None)
  assert_eq(out.signals.length(), 1)
  assert_eq(out.signals[0].value, 0.6)
}

///|
test "无信号不产出 WeightSignal" {
  let b = batch_with([])
  let rule : @v3.WeightRule = {
    kind: @v3.WEIGHT_RULE_DIRECT, platform: "bili", signal_key: "like",
    scale: 1.0, offset: 0.0, threshold: 0.0, weight: 1.0, min_value: 0.0, max_value: 1.0,
  }
  let config : @v3.WeightFormulaConfig = {
    aggregation: @v3.WEIGHT_AGG_MAX, rules: [rule],
    algorithm_id: "dan_any.formula.test", algorithm_version: "1",
  }
  assert_eq(apply_formulas(b, config, None).signals.length(), 0)
}

///|
test "default_config：覆盖有证据的平台，不覆盖无信号的平台" {
  for platform in ["danuni", "bili", "iqiyi", "maiduidui", "youku", "mgtv", "renren", "hanjutv", "aiyifan", "migu", "sohu", "hongguo", "xigua", "tencent"] {
    assert_true(default_config(platform) is Some(_))
  }
  assert_true(default_config("other") is None)
}

///|
test "default formula：bili 官方 weight 线性映射" {
  let b = batch_with([{ platform: "bili", payload_type: "bili.signals", version: 1U, data: @utf8.encode("{\"weight\":8}") }])
  let out = apply_formulas(b, default_config("bili").unwrap(), None)
  assert_eq(out.signals.length(), 1)
  assert_eq(out.signals[0].value, 0.8)
}

///|
test "default formula：从 raw payload 读 iqiyi scoreLevel" {
  let d : @v3.Danmaku = {
    time: Some({ position_ms: 1000U, duration_ms: None }),
    author: None, classification: None, appearance: None,
    content: Some({ body: @v3.DanmakuContent_Body::Text("x") }), send_time: None,
  }
  let raw_ext : @v3.ExtensionPayload = {
    platform: "iqiyi", payload_type: "iqiyi.raw", version: 1U,
    data: @utf8.encode("{\"scoreLevel\":3,\"likeCount\":0}"),
  }
  let b : @v3.DanmakuBundle = {
    records: [{ id: "r1", data: Some(d), content_digest: None }],
    origins: [{ id: "o1", platform: "iqiyi", format: "iqiyi.xml", source_media: None, source_danmaku: None, source_author: None, adapter_id: "", adapter_version: "", fidelity: None, imported_at_ms: None, extensions: [raw_ext] }],
    origin_links: [{ record_id: "r1", origins: [{ origin_id: "o1", locator: None, raw: None }] }],
    attachments: [], preservation: None, weight_signals: [], relations: [], merge_groups: [],
    dedupe_report: None, header: None
  }
  let out = apply_formulas(b, default_config("iqiyi").unwrap(), None)
  assert_eq(out.signals.length(), 1)
  assert_true(out.signals[0].value > 0.9)
}

///|
test "danuni v2 weight 是 bili 风格 0..11，线性映射 8→约 0.727" {
  let b = batch_with([{ platform: "danuni", payload_type: "danuni.v2.signals", version: 1U,
    data: @utf8.encode("{\"weight\":8}") }])
  let out = apply_formulas(b, default_config("danuni").unwrap(), None)
  assert_eq(out.signals.length(), 1)
  assert_true(out.signals[0].value > 0.72 && out.signals[0].value < 0.73)
}

///|
fn[T : @lib.Write] to_bytes(msg : T) -> Bytes {
  let buf : @buffer.Buffer = Buffer()
  ignore(try { msg.write(buf); Ok(()) } catch { e => Err(e) })
  buf.to_bytes()
}

///|
test "plugin_manifest：声明 apply / apply_default / extract_like_counts 的精确类型与能力" {
  let manifest = plugin_manifest()
  assert_eq(manifest.plugin_id, "dan_any.plugin.weight-formula")
  assert_eq(manifest.version, "0.1.0")
  assert_eq(manifest.methods.length(), 3)
  let spec = manifest.methods[0]
  assert_eq(spec.name, "apply")
  assert_eq(spec.input_type, "dan_any.v3.DanmakuBundle")
  assert_eq(spec.config_type, "dan_any.v3.WeightFormulaConfig")
  assert_eq(spec.report_type, "dan_any.v3.WeightFormulaReport")
  assert_eq(spec.returns_bundle, true)
  assert_eq(spec.resumable, false)
  let def_spec = manifest.methods[1]
  assert_eq(def_spec.name, "apply_default")
  assert_eq(def_spec.input_type, "dan_any.v3.DanmakuBundle")
  assert_eq(def_spec.config_type, "")
  assert_eq(def_spec.report_type, "dan_any.v3.WeightFormulaReport")
  assert_eq(def_spec.returns_bundle, true)
  assert_eq(def_spec.resumable, false)
  let like_spec = manifest.methods[2]
  assert_eq(like_spec.name, "extract_like_counts")
  assert_eq(like_spec.input_type, "dan_any.v3.DanmakuBundle")
  assert_eq(like_spec.config_type, "")
  assert_eq(like_spec.report_type, "dan_any.v3.LikeCountReport")
  assert_eq(like_spec.returns_bundle, true)
  assert_eq(like_spec.resumable, false)
}

///|
test "run_plugin：错误 plugin_id 返回 UNKNOWN_PLUGIN" {
  let req : @v3.PluginRequest = {
    ..Default::default(),
    plugin_id: "wrong-plugin",
    method_: "apply",
    payload: batch_with([]) |> to_bytes,
  }
  assert_eq(run_plugin(req).status, @v3.PluginStatus::PLUGIN_STATUS_UNKNOWN_PLUGIN)
}

///|
test "run_plugin / PluginResponse 往返：apply 产出 bundle 与 report" {
  let b = batch_with([mk_ext("bili", "weight", 0.6)])
  let req : @v3.PluginRequest = {
    ..Default::default(),
    plugin_id: "dan_any.plugin.weight-formula",
    method_: "apply",
    payload: b |> to_bytes,
    config: default_config("bili").unwrap() |> to_bytes,
    created_at_ms: 100UL,
  }
  let resp = run_plugin(req)
  assert_eq(resp.status, @v3.PluginStatus::PLUGIN_STATUS_OK)
  let out = @v3.DanmakuBundle::read(@lib.BytesReader::from_bytes(resp.output_bundle))
  assert_eq(out.weight_signals.length(), 1)
  assert_eq(out.weight_signals[0].value, 0.06)
  let report = @v3.WeightFormulaReport::read(@lib.BytesReader::from_bytes(resp.report))
  assert_eq(report.signal_count, 1U)
  let resp2 = @v3.PluginResponse::read(@lib.BytesReader::from_bytes(resp |> to_bytes))
  assert_eq(resp2.status, resp.status)
  assert_eq(resp2.output_bundle, resp.output_bundle)
  assert_eq(resp2.report, resp.report)
  let req2 = @v3.PluginRequest::read(@lib.BytesReader::from_bytes(req |> to_bytes))
  assert_eq(req2.payload, req.payload)
  assert_eq(req2.created_at_ms, req.created_at_ms)
}

///|
test "run_plugin apply_default：混合平台与多来源按 MAX 聚合" {
  let d : @v3.Danmaku = {
    time: Some({ position_ms: 1000U, duration_ms: None }),
    author: None, classification: None, appearance: None,
    content: Some({ body: @v3.DanmakuContent_Body::Text("x") }), send_time: None,
  }
  let b : @v3.DanmakuBundle = {
    records: [
      { id: "r_bili", data: Some(d), content_digest: None },
      { id: "r_multi", data: Some(d), content_digest: None },
      { id: "r_unknown", data: Some(d), content_digest: None },
    ],
    origins: [
      {
        id: "o_bili", platform: "bili", format: "bili.xml",
        source_media: None, source_danmaku: None, source_author: None,
        adapter_id: "", adapter_version: "", fidelity: None, imported_at_ms: None,
        extensions: [mk_ext("bili", "weight", 7.0)],
      },
      {
        id: "o_tencent", platform: "tencent", format: "tencent.json",
        source_media: None, source_danmaku: None, source_author: None,
        adapter_id: "", adapter_version: "", fidelity: None, imported_at_ms: None,
        extensions: [mk_ext("tencent", "show_weight", 9.0)],
      },
      {
        id: "o_other", platform: "other", format: "other.json",
        source_media: None, source_danmaku: None, source_author: None,
        adapter_id: "", adapter_version: "", fidelity: None, imported_at_ms: None,
        extensions: [mk_ext("other", "score", 5.0)],
      },
    ],
    origin_links: [
      { record_id: "r_bili", origins: [{ origin_id: "o_bili", locator: None, raw: None }] },
      {
        record_id: "r_multi",
        origins: [
          { origin_id: "o_bili", locator: None, raw: None },
          { origin_id: "o_tencent", locator: None, raw: None },
        ],
      },
      { record_id: "r_unknown", origins: [{ origin_id: "o_other", locator: None, raw: None }] },
    ],
    attachments: [], preservation: None, weight_signals: [], relations: [],
    merge_groups: [], dedupe_report: None, header: None,
  }
  let req : @v3.PluginRequest = {
    ..Default::default(),
    plugin_id: "dan_any.plugin.weight-formula",
    method_: "apply_default",
    payload: b |> to_bytes,
    config: Bytes::make(0, b'\x00'),
    created_at_ms: 200UL,
  }
  let resp = run_plugin(req)
  assert_eq(resp.status, @v3.PluginStatus::PLUGIN_STATUS_OK)
  let out = @v3.DanmakuBundle::read(@lib.BytesReader::from_bytes(resp.output_bundle))
  assert_eq(out.weight_signals.length(), 2)
  assert_eq(out.weight_signals[0].target_record_id, "r_bili")
  assert_true(out.weight_signals[0].value > 0.69 && out.weight_signals[0].value < 0.71)
  assert_eq(out.weight_signals[0].algorithm_id, "dan_any.formula.default.bili")
  assert_eq(out.weight_signals[1].target_record_id, "r_multi")
  assert_true(out.weight_signals[1].value > 0.89 && out.weight_signals[1].value < 0.91)
  assert_eq(out.weight_signals[1].algorithm_id, "dan_any.formula.default")
  let report = @v3.WeightFormulaReport::read(@lib.BytesReader::from_bytes(resp.report))
  assert_eq(report.signal_count, 2U)
  assert_eq(report.rule_count, 2U)
  assert_eq(report.effective.unwrap().source_algorithm_ids.length(), 2)
}

///|
test "apply_formulas 与 apply_default_formulas 大批量线性规模" {
  let d : @v3.Danmaku = {
    time: Some({ position_ms: 1000U, duration_ms: None }),
    author: None, classification: None, appearance: None,
    content: Some({ body: @v3.DanmakuContent_Body::Text("x") }), send_time: None,
  }
  let records : Array[@v3.DanmakuRecord] = []
  let origins : Array[@v3.OriginRecord] = []
  let links : Array[@v3.OriginLink] = []
  let ext = mk_ext("bili", "weight", 5.0)
  for i = 0; i < 2000; i = i + 1 {
    let rid = "r\{i}"
    let oid = "o\{i}"
    records.push({ id: rid, data: Some(d), content_digest: None })
    origins.push({
      id: oid, platform: "bili", format: "bili.xml",
      source_media: None, source_danmaku: None, source_author: None,
      adapter_id: "", adapter_version: "", fidelity: None, imported_at_ms: None,
      extensions: [ext],
    })
    links.push({ record_id: rid, origins: [{ origin_id: oid, locator: None, raw: None }] })
  }
  let b : @v3.DanmakuBundle = {
    records, origins, origin_links: links,
    attachments: [], preservation: None, weight_signals: [], relations: [],
    merge_groups: [], dedupe_report: None, header: None,
  }
  let out1 = apply_formulas(b, default_config("bili").unwrap(), None)
  assert_eq(out1.signals.length(), 2000)
  let out2 = apply_default_formulas(b, None)
  assert_eq(out2.signals.length(), 2000)
}

///|
fn mk_like_ext(payload_type : String, key : String, value : Double) -> @v3.ExtensionPayload {
  let json = "{\"" + key + "\":" + value.to_string() + "}"
  { platform: "", payload_type, version: 1U, data: @utf8.encode(json) }
}

///|
fn mk_like_origin(
  id : String,
  platform : String,
  exts : Array[@v3.ExtensionPayload],
) -> @v3.OriginRecord {
  {
    id, platform, format: "\{platform}.json",
    source_media: None, source_danmaku: None, source_author: None,
    adapter_id: "", adapter_version: "", fidelity: None, imported_at_ms: None,
    extensions: exts,
  }
}

///|
fn mk_like_record(id : String, pos : UInt) -> @v3.DanmakuRecord {
  let d : @v3.Danmaku = {
    time: Some({ position_ms: pos, duration_ms: None }),
    author: None, classification: None, appearance: None,
    content: Some({ body: @v3.DanmakuContent_Body::Text("x") }), send_time: None,
  }
  { id, data: Some(d), content_digest: None }
}

///|
fn mk_like_bundle(
  records : Array[@v3.DanmakuRecord],
  origins : Array[@v3.OriginRecord],
  links : Array[@v3.OriginLink],
) -> @v3.DanmakuBundle {
  {
    records, origins, origin_links: links,
    attachments: [], preservation: None, weight_signals: [], relations: [],
    merge_groups: [], dedupe_report: None, header: None,
  }
}

///|
test "extract_like_counts：多平台映射、多来源取最大值、零值保留、负值跳过、保留旧信号" {
  let records : Array[@v3.DanmakuRecord] = [
    mk_like_record("r_bili", 1000U),
    mk_like_record("r_iqiyi", 2000U),
    mk_like_record("r_mgtv", 3000U),
    mk_like_record("r_youku", 4000U),
    mk_like_record("r_multi", 5000U),
    mk_like_record("r_missing", 6000U),
    mk_like_record("r_neg", 7000U),
  ]
  let origins : Array[@v3.OriginRecord] = [
    mk_like_origin("o_bili", "bili", [mk_like_ext("bili.elem", "like_count", 31.0)]),
    mk_like_origin("o_iqiyi", "iqiyi", [mk_like_ext("iqiyi.signals", "likeCount", 3.0)]),
    mk_like_origin("o_mgtv", "mgtv", [mk_like_ext("mgtv.signals", "up", 15.0)]),
    mk_like_origin("o_youku", "youku", [mk_like_ext("youku.signals", "voteUp", 0.0)]),
    mk_like_origin("o_bili2", "bili", [mk_like_ext("bili.elem", "like_count", 7.0)]),
    mk_like_origin("o_iqiyi2", "iqiyi", [mk_like_ext("iqiyi.signals", "likeCount", 31.0)]),
    mk_like_origin("o_missing", "bili", [mk_like_ext("bili.elem", "other", 5.0)]),
    mk_like_origin("o_neg", "iqiyi", [mk_like_ext("iqiyi.signals", "likeCount", -3.0)]),
  ]
  let links : Array[@v3.OriginLink] = [
    { record_id: "r_bili", origins: [{ origin_id: "o_bili", locator: None, raw: None }] },
    { record_id: "r_iqiyi", origins: [{ origin_id: "o_iqiyi", locator: None, raw: None }] },
    { record_id: "r_mgtv", origins: [{ origin_id: "o_mgtv", locator: None, raw: None }] },
    { record_id: "r_youku", origins: [{ origin_id: "o_youku", locator: None, raw: None }] },
    {
      record_id: "r_multi",
      origins: [
        { origin_id: "o_bili2", locator: None, raw: None },
        { origin_id: "o_iqiyi2", locator: None, raw: None },
      ],
    },
    { record_id: "r_missing", origins: [{ origin_id: "o_missing", locator: None, raw: None }] },
    { record_id: "r_neg", origins: [{ origin_id: "o_neg", locator: None, raw: None }] },
  ]
  let b = mk_like_bundle(records, origins, links)
  let existing : @v3.WeightSignal = {
    target_record_id: "r_bili", value: 0.9, algorithm_id: "existing", algorithm_version: "1", computed_at_ms: None,
  }
  let b2 = { ..b, weight_signals: [existing] }
  let (out, report) = extract_like_counts(b2, Some(123UL))
  assert_eq(report.entries.length(), 5)
  assert_eq(report.matched_count, 5U)
  assert_eq(report.algorithm_id, LIKE_COUNT_ALGO_ID)
  assert_eq(report.algorithm_version, "1")
  assert_eq(report.entries[0].record_id, "r_bili")
  assert_eq(report.entries[0].like_count, 31UL)
  assert_eq(report.entries[0].platform, "bili")
  assert_eq(report.entries[0].source_key, "like_count")
  assert_eq(report.entries[1].record_id, "r_iqiyi")
  assert_eq(report.entries[1].like_count, 3UL)
  assert_eq(report.entries[1].platform, "iqiyi")
  assert_eq(report.entries[1].source_key, "likeCount")
  assert_eq(report.entries[2].record_id, "r_mgtv")
  assert_eq(report.entries[2].like_count, 15UL)
  assert_eq(report.entries[2].platform, "mgtv")
  assert_eq(report.entries[2].source_key, "up")
  assert_eq(report.entries[3].record_id, "r_youku")
  assert_eq(report.entries[3].like_count, 0UL)
  assert_eq(report.entries[3].platform, "youku")
  assert_eq(report.entries[3].source_key, "voteUp")
  assert_eq(report.entries[4].record_id, "r_multi")
  assert_eq(report.entries[4].like_count, 31UL)
  assert_eq(report.entries[4].platform, "iqiyi")
  assert_eq(report.entries[4].source_key, "likeCount")
  // 保留原有信号，按记录顺序追加 5 条。
  assert_eq(out.weight_signals.length(), 6)
  assert_eq(out.weight_signals[0].algorithm_id, "existing")
  assert_eq(out.weight_signals[1].target_record_id, "r_bili")
  assert_eq(out.weight_signals[1].value, 0.5)
  assert_eq(out.weight_signals[1].algorithm_id, LIKE_COUNT_ALGO_ID)
  assert_eq(out.weight_signals[1].algorithm_version, "1")
  assert_eq(out.weight_signals[1].computed_at_ms, Some(123UL))
  assert_true(out.weight_signals[2].value > 0.19 && out.weight_signals[2].value < 0.21)
  assert_true(out.weight_signals[3].value > 0.39 && out.weight_signals[3].value < 0.41)
  assert_eq(out.weight_signals[4].value, 0.0)
  assert_eq(out.weight_signals[5].target_record_id, "r_multi")
  assert_eq(out.weight_signals[5].value, 0.5)
}

///|
test "extract_like_counts：覆盖全部 13 个平台字段映射" {
  let table : Array[(String, String, String)] = [
    ("bili", "bili.elem", "like_count"),
    ("iqiyi", "iqiyi.signals", "likeCount"),
    ("tencent", "tencent.signals", "up_count"),
    ("youku", "youku.signals", "voteUp"),
    ("mgtv", "mgtv.signals", "v2_up_count"),
    ("hanjutv", "hanjutv.signals", "lc"),
    ("migu", "migu.signals", "praiseCount"),
    ("sohu", "sohu.signals", "fcount"),
    ("hongguo", "hongguo.signals", "digg_count"),
    ("xigua", "xigua.signals", "digg_count"),
    ("renren", "renren.signals", "like_count"),
    ("aiyifan", "aiyifan.signals", "good"),
    ("maiduidui", "maiduidui.signals", "likeNum"),
  ]
  let records : Array[@v3.DanmakuRecord] = []
  let origins : Array[@v3.OriginRecord] = []
  let links : Array[@v3.OriginLink] = []
  for i in 0..<table.length() {
    let (platform, payload_type, key) = table[i]
    let rid = "r\{i}"
    let oid = "o\{i}"
    records.push(mk_like_record(rid, (i * 1000).reinterpret_as_uint()))
    origins.push(mk_like_origin(oid, platform, [mk_like_ext(payload_type, key, 15.0)]))
    links.push({ record_id: rid, origins: [{ origin_id: oid, locator: None, raw: None }] })
  }
  let (out, report) = extract_like_counts(mk_like_bundle(records, origins, links), None)
  assert_eq(report.entries.length(), 13)
  for i in 0..<table.length() {
    let (platform, _, key) = table[i]
    assert_eq(report.entries[i].record_id, "r\{i}")
    assert_eq(report.entries[i].platform, platform)
    assert_eq(report.entries[i].source_key, key)
    assert_eq(report.entries[i].like_count, 15UL)
    assert_true(out.weight_signals[i].value > 0.39 && out.weight_signals[i].value < 0.41)
    assert_eq(out.weight_signals[i].algorithm_id, LIKE_COUNT_ALGO_ID)
  }
}

///|
test "run_plugin extract_like_counts：输出 bundle 与 LikeCountReport 往返" {
  let b = mk_like_bundle(
    [mk_like_record("r1", 1000U)],
    [mk_like_origin("o1", "tencent", [mk_like_ext("tencent.signals", "up_count", 15.0)])],
    [{ record_id: "r1", origins: [{ origin_id: "o1", locator: None, raw: None }] }],
  )
  let req : @v3.PluginRequest = {
    ..Default::default(),
    plugin_id: "dan_any.plugin.weight-formula",
    method_: "extract_like_counts",
    payload: b |> to_bytes,
    config: Bytes::make(0, b'\x00'),
    created_at_ms: 500UL,
  }
  let resp = run_plugin(req)
  assert_eq(resp.status, @v3.PluginStatus::PLUGIN_STATUS_OK)
  let out = @v3.DanmakuBundle::read(@lib.BytesReader::from_bytes(resp.output_bundle))
  assert_eq(out.weight_signals.length(), 1)
  assert_eq(out.weight_signals[0].target_record_id, "r1")
  assert_eq(out.weight_signals[0].computed_at_ms, Some(500UL))
  let report = @v3.LikeCountReport::read(@lib.BytesReader::from_bytes(resp.report))
  assert_eq(report.matched_count, 1U)
  assert_eq(report.entries[0].like_count, 15UL)
  assert_eq(report.entries[0].platform, "tencent")
  assert_eq(report.entries[0].source_key, "up_count")
  let unknown : @v3.PluginRequest = { ..req, method_: "nope" }
  assert_eq(run_plugin(unknown).status, @v3.PluginStatus::PLUGIN_STATUS_UNKNOWN_METHOD)
}

///|
test "extract_like_counts 与 apply_default_formulas：iqiyi.raw 回退读取字符串与数字 likeCount，iqiyi.signals 优先" {
  let raw_str_ext : @v3.ExtensionPayload = {
    platform: "iqiyi",
    payload_type: "iqiyi.raw",
    version: 1U,
    data: @utf8.encode("{\"likeCount\":\"9\",\"content\":\"hi\"}"),
  }
  let raw_num_ext : @v3.ExtensionPayload = {
    platform: "iqiyi",
    payload_type: "iqiyi.raw",
    version: 1U,
    data: @utf8.encode("{\"likeCount\":15}"),
  }
  let sig_ext = mk_like_ext("iqiyi.signals", "likeCount", 21.0)
  let raw_lower_ext : @v3.ExtensionPayload = {
    platform: "iqiyi",
    payload_type: "iqiyi.raw",
    version: 1U,
    data: @utf8.encode("{\"likeCount\":\"3\"}"),
  }
  let b = mk_like_bundle(
    [
      mk_like_record("r_raw_str", 1000U),
      mk_like_record("r_raw_num", 2000U),
      mk_like_record("r_sig_first", 3000U),
    ],
    [
      mk_like_origin("o_raw_str", "iqiyi", [raw_str_ext]),
      mk_like_origin("o_raw_num", "iqiyi", [raw_num_ext]),
      mk_like_origin("o_sig_first", "iqiyi", [raw_lower_ext, sig_ext]),
    ],
    [
      { record_id: "r_raw_str", origins: [{ origin_id: "o_raw_str", locator: None, raw: None }] },
      { record_id: "r_raw_num", origins: [{ origin_id: "o_raw_num", locator: None, raw: None }] },
      { record_id: "r_sig_first", origins: [{ origin_id: "o_sig_first", locator: None, raw: None }] },
    ],
  )
  let (_, report) = extract_like_counts(b, None)
  assert_eq(report.entries.length(), 3)
  assert_eq(report.entries[0].record_id, "r_raw_str")
  assert_eq(report.entries[0].like_count, 9UL)
  assert_eq(report.entries[0].source_key, "likeCount")
  assert_eq(report.entries[1].record_id, "r_raw_num")
  assert_eq(report.entries[1].like_count, 15UL)
  assert_eq(report.entries[2].record_id, "r_sig_first")
  assert_eq(report.entries[2].like_count, 21UL)

  let def_out = apply_default_formulas(b, None)
  assert_eq(def_out.signals.length(), 3)
  assert_true(def_out.signals[0].value > 0.0)
  assert_true(def_out.signals[1].value > 0.15 && def_out.signals[1].value < 0.17)
}
