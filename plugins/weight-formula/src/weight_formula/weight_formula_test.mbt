// weight-formula 插件单元测试（插件不内置平台表，通过依赖注入提供测试配置）。

///|
fn mk_ext(platform : String, key : String, value : Double) -> @v3.ExtensionPayload {
  let json = "{\"" + key + "\":" + value.to_string() + "}"
  { payload_type: "\{platform}.signals", data: @utf8.encode(json), }
}

///|
fn batch_with(exts : Array[@v3.ExtensionPayload]) -> @v3.DanmakuBundle {
  let d : @v3.Danmaku = {
    time: Some({ position_ms: 1000U, duration_ms: None }),
    author: None, classification: None, appearance: None,
    content: Some({ body: @v3.DanmakuContent_Body::Text("x") }), send_time: None,
  }
  { records: [{ id: "r1", data: Some(d), content_digest: None }],
    origins: [{ id: "o1", meta_index: 0U, source_danmaku: None, source_author: None, fidelity: None, imported_at_ms: None, extensions: exts, platform_id: "" }],
    origin_links: [{ record_id: "r1", origins: [{ origin_id: "o1", locator: None, raw: None }] }],
    attachments: [], preservation: None, weight_signals: [], relations: [], merge_groups: [], dedupe_report: None, header: None,
    origin_metas: [{ platform: "bili", format: "bili.xml", source_media: None, adapter_id: "", adapter_version: "", default_fidelity: None, extensions: [] }] }
}

///|
fn sample_bili_profile() -> @adapter_api.WeightFormulaProfile {
  {
    platform: "bili",
    default_formula: Some(
      @adapter_api.default_weight_formula_config("bili", [
        { kind: @v3.WEIGHT_RULE_DIRECT, platform: "bili", signal_key: "weight",
          scale: 0.1, offset: 0.0, threshold: 0.0, weight: 1.0, min_value: 0.0, max_value: 1.0 },
      ]),
    ),
    like_count_specs: [("bili.elem", "like_count")],
  }
}

///|
fn sample_iqiyi_profile() -> @adapter_api.WeightFormulaProfile {
  {
    platform: "iqiyi",
    default_formula: Some(
      @adapter_api.default_weight_formula_config("iqiyi", [
        { kind: @v3.WEIGHT_RULE_DIRECT, platform: "iqiyi.raw", signal_key: "scoreLevel",
          scale: 0.333, offset: 0.0, threshold: 0.0, weight: 1.0, min_value: 0.0, max_value: 1.0 },
        { kind: @v3.WEIGHT_RULE_LOG2, platform: "iqiyi", signal_key: "likeCount",
          scale: 0.08, offset: 0.0, threshold: 0.0, weight: 0.5, min_value: 0.0, max_value: 1.0 },
        { kind: @v3.WEIGHT_RULE_LOG2, platform: "iqiyi.raw", signal_key: "likeCount",
          scale: 0.08, offset: 0.0, threshold: 0.0, weight: 0.5, min_value: 0.0, max_value: 1.0 },
      ]),
    ),
    like_count_specs: [("iqiyi.signals", "likeCount"), ("iqiyi.raw", "likeCount")],
  }
}

///|
fn sample_tencent_profile() -> @adapter_api.WeightFormulaProfile {
  {
    platform: "tencent",
    default_formula: Some(
      @adapter_api.default_weight_formula_config("tencent", [
        { kind: @v3.WEIGHT_RULE_DIRECT, platform: "tencent", signal_key: "show_weight",
          scale: 0.1, offset: 0.0, threshold: 0.0, weight: 1.0, min_value: 0.0, max_value: 1.0 },
      ]),
    ),
    like_count_specs: [("tencent.signals", "up_count")],
  }
}

///|
fn sample_mgtv_profile() -> @adapter_api.WeightFormulaProfile {
  {
    platform: "mgtv",
    default_formula: Some(
      @adapter_api.default_weight_formula_config("mgtv", [
        { kind: @v3.WEIGHT_RULE_LOG2, platform: "mgtv", signal_key: "v2_up_count",
          scale: 0.1, offset: 0.0, threshold: 0.0, weight: 1.0, min_value: 0.0, max_value: 1.0 },
      ]),
    ),
    like_count_specs: [("mgtv.signals", "v2_up_count"), ("mgtv.signals", "up")],
  }
}

///|
fn sample_youku_profile() -> @adapter_api.WeightFormulaProfile {
  {
    platform: "youku",
    default_formula: Some(
      @adapter_api.default_weight_formula_config("youku", [
        { kind: @v3.WEIGHT_RULE_LOG2, platform: "youku", signal_key: "voteUp",
          scale: 0.1, offset: 0.0, threshold: 0.0, weight: 1.0, min_value: 0.0, max_value: 1.0 },
      ]),
    ),
    like_count_specs: [("youku.signals", "voteUp")],
  }
}

///|
fn sample_registry() -> @adapter_api.Registry {
  let reg = @adapter_api.Registry::new()
  for p in [
    sample_bili_profile(),
    sample_iqiyi_profile(),
    sample_tencent_profile(),
    sample_mgtv_profile(),
    sample_youku_profile(),
  ] {
    reg.register_weight_formula(p.platform, p)
  }
  reg
}

///|
fn[T : @lib.Write] to_bytes(msg : T) -> Bytes {
  let buf : @buffer.Buffer = Buffer()
  ignore(try { msg.write(buf); Ok(()) } catch { e => Err(e) })
  buf.to_bytes()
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
test "未注入平台表时 default_config 与 apply_default 返回空" {
  clear_weight_formulas()
  assert_true(default_config("bili") is None)
  assert_eq(registered_platforms().length(), 0)
  let b = batch_with([{ payload_type: "bili.signals", data: @utf8.encode("{\"weight\":8}") }])
  let out = apply_default_formulas(b, None)
  assert_eq(out.signals.length(), 0)
}

///|
test "依赖注入：注册单平台 bytes 后 default_config 与 apply_default 仅对该平台生效" {
  clear_weight_formulas()
  register_weight_formula_bytes(@adapter_api.encode_weight_formula_profile(sample_bili_profile()))
  assert_true(default_config("bili") is Some(_))
  assert_true(default_config("iqiyi") is None)
  let b = batch_with([{ payload_type: "bili.signals", data: @utf8.encode("{\"weight\":8}") }])
  let out = apply_default_formulas(b, None)
  assert_eq(out.signals.length(), 1)
  assert_eq(out.signals[0].value, 0.8)
  clear_weight_formulas()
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
    config: sample_bili_profile().default_formula.unwrap() |> to_bytes,
    created_at_ms: 100UL,
  }
  let resp = run_plugin(req)
  assert_eq(resp.status, @v3.PluginStatus::PLUGIN_STATUS_OK)
  let out = @v3.DanmakuBundle::read(@lib.BytesReader::from_bytes(resp.output_bundle))
  assert_eq(out.weight_signals.length(), 1)
  assert_eq(out.weight_signals[0].value, 0.06)
  let report = @v3.WeightFormulaReport::read(@lib.BytesReader::from_bytes(resp.report))
  assert_eq(report.signal_count, 1U)
}

///|
test "run_plugin_with_registry apply_default：混合平台与多来源按 MAX 聚合" {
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
        id: "o_bili", meta_index: 0U,
        source_danmaku: None, source_author: None,
        fidelity: None, imported_at_ms: None,
        extensions: [mk_ext("bili", "weight", 7.0)], platform_id: "",
      },
      {
        id: "o_tencent", meta_index: 1U,
        source_danmaku: None, source_author: None,
        fidelity: None, imported_at_ms: None,
        extensions: [mk_ext("tencent", "show_weight", 9.0)], platform_id: "",
      },
      {
        id: "o_other", meta_index: 2U,
        source_danmaku: None, source_author: None,
        fidelity: None, imported_at_ms: None,
        extensions: [mk_ext("other", "score", 5.0)], platform_id: "",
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
    origin_metas: [
      { platform: "bili", format: "bili.xml", source_media: None, adapter_id: "", adapter_version: "", default_fidelity: None, extensions: [] },
      { platform: "tencent", format: "tencent.json", source_media: None, adapter_id: "", adapter_version: "", default_fidelity: None, extensions: [] },
      { platform: "other", format: "other.json", source_media: None, adapter_id: "", adapter_version: "", default_fidelity: None, extensions: [] },
    ],
  }
  let req : @v3.PluginRequest = {
    ..Default::default(),
    plugin_id: "dan_any.plugin.weight-formula",
    method_: "apply_default",
    payload: b |> to_bytes,
    config: Bytes::make(0, b'\x00'),
    created_at_ms: 200UL,
  }
  let resp = run_plugin_with_registry(req, sample_registry())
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
test "run_plugin_with_profiles_bytes 无全局状态隔离调用" {
  clear_weight_formulas()
  let b = batch_with([mk_ext("bili", "weight", 8.0)])
  let req : @v3.PluginRequest = {
    ..Default::default(),
    plugin_id: "dan_any.plugin.weight-formula",
    method_: "apply_default",
    payload: b |> to_bytes,
    config: Bytes::make(0, b'\x00'),
    created_at_ms: 0UL,
  }
  let profiles_bytes = @adapter_api.encode_weight_formula_profiles([sample_bili_profile()])
  let resp = run_plugin_with_profiles_bytes(req, profiles_bytes)
  assert_eq(resp.status, @v3.PluginStatus::PLUGIN_STATUS_OK)
  let out = @v3.DanmakuBundle::read(@lib.BytesReader::from_bytes(resp.output_bundle))
  assert_eq(out.weight_signals.length(), 1)
  assert_eq(out.weight_signals[0].value, 0.8)
  // 不污染全局表
  assert_eq(registered_platforms().length(), 0)
}

///|
test "apply_formulas 与 apply_default_formulas_with_registry 大批量线性规模" {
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
      id: oid, meta_index: 0U,
      source_danmaku: None, source_author: None,
      fidelity: None, imported_at_ms: None,
      extensions: [ext], platform_id: "",
    })
    links.push({ record_id: rid, origins: [{ origin_id: oid, locator: None, raw: None }] })
  }
  let b : @v3.DanmakuBundle = {
    records, origins, origin_links: links,
    attachments: [], preservation: None, weight_signals: [], relations: [],
    merge_groups: [], dedupe_report: None, header: None,
    origin_metas: [{ platform: "bili", format: "bili.xml", source_media: None, adapter_id: "", adapter_version: "", default_fidelity: None, extensions: [] }],
  }
  let out1 = apply_formulas(b, sample_bili_profile().default_formula.unwrap(), None)
  assert_eq(out1.signals.length(), 2000)
  let out2 = apply_default_formulas_with_registry(b, None, sample_registry())
  assert_eq(out2.signals.length(), 2000)
}

///|
fn mk_like_ext(payload_type : String, key : String, value : Double) -> @v3.ExtensionPayload {
  let json = "{\"" + key + "\":" + value.to_string() + "}"
  {payload_type,data: @utf8.encode(json) }
}

///|
fn mk_like_origin(
  id : String,
  platform : String,
  exts : Array[@v3.ExtensionPayload],
) -> (@v3.OriginRecord, @v3.OriginMeta) {
  (
    {
      id, meta_index: 0U,
      source_danmaku: None, source_author: None,
      fidelity: None, imported_at_ms: None,
      extensions: exts, platform_id: "",
    },
    {
      platform, format: "\{platform}.json", source_media: None,
      adapter_id: "", adapter_version: "", default_fidelity: None, extensions: [],
    },
  )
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
  origin_pairs : Array[(@v3.OriginRecord, @v3.OriginMeta)],
  links : Array[@v3.OriginLink],
) -> @v3.DanmakuBundle {
  let origins : Array[@v3.OriginRecord] = []
  let origin_metas : Array[@v3.OriginMeta] = []
  for pair in origin_pairs {
    let (o, m) = pair
    let mut found : Int = -1
    for i in 0..<origin_metas.length() {
      if origin_metas[i] == m {
        found = i
        break
      }
    }
    let idx = if found >= 0 {
      found.reinterpret_as_uint()
    } else {
      let n = origin_metas.length().reinterpret_as_uint()
      origin_metas.push(m)
      n
    }
    origins.push({ ..o, meta_index: idx })
  }
  {
    records, origins, origin_links: links,
    attachments: [], preservation: None, weight_signals: [], relations: [],
    merge_groups: [], dedupe_report: None, header: None,
    origin_metas,
  }
}

///|
test "extract_like_counts_with_registry：多平台映射、多来源取最大值、零值保留、负值跳过、保留旧信号" {
  let records : Array[@v3.DanmakuRecord] = [
    mk_like_record("r_bili", 1000U),
    mk_like_record("r_iqiyi", 2000U),
    mk_like_record("r_mgtv", 3000U),
    mk_like_record("r_youku", 4000U),
    mk_like_record("r_multi", 5000U),
    mk_like_record("r_missing", 6000U),
    mk_like_record("r_neg", 7000U),
  ]
  let origins : Array[(@v3.OriginRecord, @v3.OriginMeta)] = [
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
  let (out, report) = extract_like_counts_with_registry(b2, Some(123UL), sample_registry())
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
  assert_eq(out.weight_signals.length(), 6)
  assert_eq(out.weight_signals[0].algorithm_id, "existing")
  assert_eq(out.weight_signals[1].target_record_id, "r_bili")
  assert_eq(out.weight_signals[1].value, 0.5)
  assert_eq(out.weight_signals[1].computed_at_ms, Some(123UL))
  assert_eq(out.weight_signals[4].value, 0.0)
  assert_eq(out.weight_signals[5].value, 0.5)
}

///|
test "extract_like_counts_with_registry：iqiyi.raw 回退读取字符串与数字 likeCount，iqiyi.signals 优先" {
  let raw_str_ext : @v3.ExtensionPayload = {
    payload_type: "iqiyi.raw",
    data: @utf8.encode("{\"likeCount\":\"9\",\"content\":\"hi\"}"),
  }
  let raw_num_ext : @v3.ExtensionPayload = {
    payload_type: "iqiyi.raw",
    data: @utf8.encode("{\"likeCount\":15}"),
  }
  let sig_ext = mk_like_ext("iqiyi.signals", "likeCount", 21.0)
  let raw_lower_ext : @v3.ExtensionPayload = {
    payload_type: "iqiyi.raw",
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
  let reg = sample_registry()
  let (_, report) = extract_like_counts_with_registry(b, None, reg)
  assert_eq(report.entries.length(), 3)
  assert_eq(report.entries[0].like_count, 9UL)
  assert_eq(report.entries[1].like_count, 15UL)
  assert_eq(report.entries[2].like_count, 21UL)
  let def_out = apply_default_formulas_with_registry(b, None, reg)
  assert_eq(def_out.signals.length(), 3)
  assert_true(def_out.signals[0].value > 0.0)
  assert_true(def_out.signals[1].value > 0.15 && def_out.signals[1].value < 0.17)
}

///|
test "eval_rule 与聚合：全规则类型、单调性、0..1 夹紧与零 DOM JSON 边界" {
  let log_rule : @v3.WeightRule = {
    kind: @v3.WEIGHT_RULE_LOG2, platform: "bili", signal_key: "likes",
    scale: 0.1, offset: 0.05, threshold: 0.0, weight: 1.0, min_value: 0.0, max_value: 1.0,
  }
  let mut prev = -1.0
  for v in [-5.0, 0.0, 1.0, 7.0, 63.0, 1000000.0] {
    let res = eval_rule(log_rule, [mk_ext("bili", "likes", v)]).unwrap()
    assert_true(!res.is_nan() && res >= 0.0 && res <= 1.0)
    assert_true(res >= prev)
    prev = res
  }
  assert_eq(eval_rule(log_rule, [mk_ext("bili", "likes", -5.0)]), Some(0.05))
  assert_eq(eval_rule(log_rule, [mk_ext("bili", "likes", 0.0)]), Some(0.05))

  let thresh_rule : @v3.WeightRule = {
    kind: @v3.WEIGHT_RULE_THRESHOLD, platform: "bili", signal_key: "score",
    scale: 0.85, offset: 0.2, threshold: 5.0, weight: 1.0, min_value: 0.0, max_value: 1.0,
  }
  assert_eq(eval_rule(thresh_rule, [mk_ext("bili", "score", 4.99)]), Some(0.2))
  assert_eq(eval_rule(thresh_rule, [mk_ext("bili", "score", 5.0)]), Some(0.85))
  assert_eq(eval_rule(thresh_rule, [mk_ext("bili", "score", 9.0)]), Some(0.85))

  let linear_rule : @v3.WeightRule = {
    kind: @v3.WEIGHT_RULE_LINEAR, platform: "bili", signal_key: "v",
    scale: 0.5, offset: -0.1, threshold: 0.0, weight: 1.0, min_value: 0.1, max_value: 0.7,
  }
  assert_eq(eval_rule(linear_rule, [mk_ext("bili", "v", -10.0)]), Some(0.1))
  assert_eq(eval_rule(linear_rule, [mk_ext("bili", "v", 10.0)]), Some(0.7))

  let nested_json : @v3.ExtensionPayload = {
    payload_type: "bili.signals",
    data: @utf8.encode("{\"note\":\"\\\"k\\\":99\",\"nested\":{\"k\":88},\"arr\":[{\"k\":77}],\"k\":\"1.5e-1\"}"),
  }
  let dir_rule : @v3.WeightRule = {
    kind: @v3.WEIGHT_RULE_DIRECT, platform: "bili", signal_key: "k",
    scale: 1.0, offset: 0.0, threshold: 0.0, weight: 1.0, min_value: 0.0, max_value: 1.0,
  }
  let parsed = eval_rule(dir_rule, [nested_json]).unwrap()
  assert_true(parsed > 0.149 && parsed < 0.151)

  let big_int : @v3.ExtensionPayload = {
    payload_type: "bili.signals",
    data: @utf8.encode("{\"k\":123456789012345678}"),
  }
  assert_eq(eval_rule(dir_rule, [big_int]), Some(1.0))

  for bad in ["{", "{\"k\":", "{\"k\":\"abc\"}", "{\"nested\":{\"k\":5}}"] {
    let ext : @v3.ExtensionPayload = { payload_type: "bili.signals", data: @utf8.encode(bad) }
    assert_eq(eval_rule(dir_rule, [ext]), None)
  }

  let b = batch_with([mk_ext("bili", "a", 0.4), mk_ext("bili", "b", 0.8)])
  let r_a : @v3.WeightRule = { ..dir_rule, signal_key: "a", weight: 1.0 }
  let r_b : @v3.WeightRule = { ..dir_rule, signal_key: "b", weight: 1.0 }
  let sum_out = apply_formulas(b, {
    aggregation: @v3.WEIGHT_AGG_SUM, rules: [r_a, r_b], algorithm_id: "t", algorithm_version: "1",
  }, None)
  assert_eq(sum_out.signals[0].value, 1.0)
  let avg_out = apply_formulas(b, {
    aggregation: @v3.WEIGHT_AGG_WEIGHTED_AVG, rules: [r_a, r_b], algorithm_id: "t", algorithm_version: "1",
  }, None)
  assert_true(avg_out.signals[0].value > 0.59 && avg_out.signals[0].value < 0.61)
}

///|
test "weight-formula：不篡改输入、不误删记录、保序与 run_plugin 错误/extract_like_counts 往返" {
  let b_raw = batch_with([mk_like_ext("bili.elem", "like_count", 7.0)])
  let existing : @v3.WeightSignal = {
    target_record_id: "r1", value: 0.4, algorithm_id: "keep", algorithm_version: "1", computed_at_ms: None,
  }
  let b : @v3.DanmakuBundle = { ..b_raw, weight_signals: [existing] }
  let snapshot = b |> to_bytes
  let reg = sample_registry()
  let (out_like, report_like) = extract_like_counts_with_registry(b, Some(50UL), reg)
  assert_eq(b |> to_bytes, snapshot)
  assert_eq(b.weight_signals.length(), 1)
  assert_eq(out_like.records, b.records)
  assert_eq(out_like.origins, b.origins)
  assert_eq(out_like.origin_links, b.origin_links)
  assert_eq(out_like.weight_signals.length(), 2)
  assert_eq(out_like.weight_signals[0], existing)
  assert_eq(report_like.matched_count, 1U)

  let resp = run_plugin_with_registry({
    ..Default::default(),
    plugin_id: WEIGHT_FORMULA_PLUGIN_ID,
    method_: "extract_like_counts",
    payload: snapshot,
    created_at_ms: 50UL,
  }, reg)
  assert_eq(resp.status, @v3.PluginStatus::PLUGIN_STATUS_OK)
  let decoded_rep = @v3.LikeCountReport::read(@lib.BytesReader::from_bytes(resp.report))
  assert_eq(decoded_rep.matched_count, 1U)
  assert_eq(decoded_rep.entries[0].like_count, 7UL)

  let bad_method = run_plugin({
    ..Default::default(),
    plugin_id: WEIGHT_FORMULA_PLUGIN_ID,
    method_: "nope",
  })
  assert_eq(bad_method.status, @v3.PluginStatus::PLUGIN_STATUS_UNKNOWN_METHOD)

  let bad_payload = run_plugin({
    ..Default::default(),
    plugin_id: WEIGHT_FORMULA_PLUGIN_ID,
    method_: "apply",
    payload: Bytes::from_array([0x0F]),
  })
  assert_eq(bad_payload.status, @v3.PluginStatus::PLUGIN_STATUS_BAD_INPUT)

  let bad_config = run_plugin({
    ..Default::default(),
    plugin_id: WEIGHT_FORMULA_PLUGIN_ID,
    method_: "apply",
    payload: snapshot,
    config: Bytes::from_array([0x0F]),
  })
  assert_eq(bad_config.status, @v3.PluginStatus::PLUGIN_STATUS_BAD_INPUT)
}
