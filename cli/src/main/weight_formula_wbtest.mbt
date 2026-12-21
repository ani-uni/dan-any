// weight-formula 插件端到端集成测试：覆盖 adapters/all 14 平台默认公式、13 平台点赞提取与按需依赖注入。

///|
fn wf_mk_ext(payload_type : String, key : String, value : Double) -> @v3.ExtensionPayload {
  let json = "{\"" + key + "\":" + value.to_string() + "}"
  {payload_type,data: @utf8.encode(json) }
}

///|
fn wf_mk_record(id : String, pos : UInt) -> @v3.DanmakuRecord {
  let d : @v3.Danmaku = {
    time: Some({ position_ms: pos, duration_ms: None }),
    author: None,
    classification: None,
    appearance: None,
    content: Some({ body: @v3.DanmakuContent_Body::Text("x") }),
    send_time: None,
  }
  { id, data: Some(d), content_digest: None }
}

///|
fn wf_mk_meta(platform : String) -> @v3.OriginMeta {
  {
    platform,
    format: "\{platform}.json",
    source_media: None,
    adapter_id: "",
    adapter_version: "",
    default_fidelity: None,
    extensions: [],
  }
}

///|
fn wf_mk_origin(
  id : String,
  meta_index : UInt,
  exts : Array[@v3.ExtensionPayload],
) -> @v3.OriginRecord {
  {
    ..Default::default(),
    id,
    meta_index,
    extensions: exts,
  }
}

///|
test "adapters/all 覆盖全部 14 个平台默认权重公式" {
  let reg = make_registry()
  for platform in [
    "danuni", "bili", "iqiyi", "maiduidui", "youku", "mgtv", "renren",
    "hanjutv", "aiyifan", "migu", "sohu", "hongguo", "xigua", "tencent",
  ] {
    let p = reg.get_weight_formula(platform)
    assert_true(p is Some(_))
    assert_true(p.unwrap().default_formula is Some(_))
  }
  assert_true(reg.get_weight_formula("other") is None)
  assert_eq(@all.weight_formula_platforms().length(), 14)
}

///|
test "CLI run_plugin weight-formula：覆盖全部 13 个平台点赞提取与 danuni/bili/iqiyi 默认公式" {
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
  let origin_metas : Array[@v3.OriginMeta] = []
  let links : Array[@v3.OriginLink] = []
  for i in 0..<table.length() {
    let (platform, payload_type, key) = table[i]
    let rid = "r\{i}"
    let oid = "o\{i}"
    records.push(wf_mk_record(rid, (i * 1000).reinterpret_as_uint()))
    origin_metas.push(wf_mk_meta(platform))
    origins.push(wf_mk_origin(oid, i.reinterpret_as_uint(), [wf_mk_ext(payload_type, key, 15.0)]))
    links.push({ record_id: rid, origins: [{ origin_id: oid, locator: None, raw: None }] })
  }
  let bundle : @v3.DanmakuBundle = {
    ..Default::default(),
    records,
    origins,
    origin_links: links,
    origin_metas,
  }
  let resp = run_plugin({
    plugin_id: @weight_formula.WEIGHT_FORMULA_PLUGIN_ID,
    method_: "extract_like_counts",
    payload: encode_bundle(bundle),
    config: Bytes::make(0, b'\x00'),
    created_at_ms: 500UL,
    env_entries: [],
  })
  assert_eq(resp.status, @v3.PluginStatus::PLUGIN_STATUS_OK)
  let out = @v3.DanmakuBundle::read(@lib.BytesReader::from_bytes(resp.output_bundle))
  let report = @v3.LikeCountReport::read(@lib.BytesReader::from_bytes(resp.report))
  assert_eq(report.matched_count, 13U)
  assert_eq(report.entries.length(), 13)
  for i in 0..<table.length() {
    let (platform, _, key) = table[i]
    assert_eq(report.entries[i].platform, platform)
    assert_eq(report.entries[i].source_key, key)
    assert_eq(report.entries[i].like_count, 15UL)
    assert_true(out.weight_signals[i].value > 0.39 && out.weight_signals[i].value < 0.41)
  }

  // danuni v2 weight 8 → ~0.727，iqiyi scoreLevel 3 → ~0.999，bili weight 8 → 0.8
  let default_bundle : @v3.DanmakuBundle = {
    ..Default::default(),
    records: [wf_mk_record("rd", 1000U), wf_mk_record("rb", 2000U), wf_mk_record("ri", 3000U)],
    origins: [
      wf_mk_origin("od", 0U, [wf_mk_ext("danuni.v2.signals", "weight", 8.0)]),
      wf_mk_origin("ob", 1U, [wf_mk_ext("bili.signals", "weight", 8.0)]),
      wf_mk_origin("oi", 2U, [wf_mk_ext("iqiyi.raw", "scoreLevel", 3.0)]),
    ],
    origin_metas: [wf_mk_meta("danuni"), wf_mk_meta("bili"), wf_mk_meta("iqiyi")],
    origin_links: [
      { record_id: "rd", origins: [{ origin_id: "od", locator: None, raw: None }] },
      { record_id: "rb", origins: [{ origin_id: "ob", locator: None, raw: None }] },
      { record_id: "ri", origins: [{ origin_id: "oi", locator: None, raw: None }] },
    ],
  }
  let def_resp = run_plugin({
    plugin_id: @weight_formula.WEIGHT_FORMULA_PLUGIN_ID,
    method_: "apply_default",
    payload: encode_bundle(default_bundle),
    config: Bytes::make(0, b'\x00'),
    created_at_ms: 0UL,
    env_entries: [],
  })
  assert_eq(def_resp.status, @v3.PluginStatus::PLUGIN_STATUS_OK)
  let def_out = @v3.DanmakuBundle::read(@lib.BytesReader::from_bytes(def_resp.output_bundle))
  assert_eq(def_out.weight_signals.length(), 3)
  assert_true(def_out.weight_signals[0].value > 0.72 && def_out.weight_signals[0].value < 0.73)
  assert_eq(def_out.weight_signals[1].value, 0.8)
  assert_true(def_out.weight_signals[2].value > 0.99)
}

///|
test "依赖注入按需选择子集：只注册 bili 时不计算 iqiyi 权重或点赞" {
  let partial_reg = @adapter_api.Registry::new()
  let bili_profile = @all.weight_formula_lookup("bili").unwrap()
  partial_reg.register_weight_formula(bili_profile.platform, bili_profile)

  let bundle : @v3.DanmakuBundle = {
    ..Default::default(),
    records: [wf_mk_record("rb", 1000U), wf_mk_record("ri", 2000U)],
    origins: [
      wf_mk_origin("ob", 0U, [
        wf_mk_ext("bili.signals", "weight", 8.0),
        wf_mk_ext("bili.elem", "like_count", 15.0),
      ]),
      wf_mk_origin("oi", 1U, [
        wf_mk_ext("iqiyi.raw", "scoreLevel", 3.0),
        wf_mk_ext("iqiyi.signals", "likeCount", 9.0),
      ]),
    ],
    origin_metas: [wf_mk_meta("bili"), wf_mk_meta("iqiyi")],
    origin_links: [
      { record_id: "rb", origins: [{ origin_id: "ob", locator: None, raw: None }] },
      { record_id: "ri", origins: [{ origin_id: "oi", locator: None, raw: None }] },
    ],
  }
  let def_out = @weight_formula.apply_default_formulas_with_registry(
    bundle,
    None,
    partial_reg,
  )
  assert_eq(def_out.signals.length(), 1)
  assert_eq(def_out.signals[0].target_record_id, "rb")

  let (_, like_report) = @weight_formula.extract_like_counts_with_registry(
    bundle,
    None,
    partial_reg,
  )
  assert_eq(like_report.matched_count, 1U)
  assert_eq(like_report.entries[0].record_id, "rb")
}
