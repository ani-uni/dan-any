// weight-formula 测试

///|
fn mk_ext(platform : String, key : String, value : Double) -> @v3.ExtensionPayload {
  let json = "{\"" + key + "\":" + value.to_string() + "}"
  { platform, payload_type: "\{platform}.signals", version: 1U, data: @utf8.encode(json), }
}

///|
fn batch_with(exts : Array[@v3.ExtensionPayload]) -> @v3.ImportBatch {
  let d : @v3.Danmaku = {
    time: Some({ position_ms: 1000U, duration_ms: None }),
    author: None, classification: None, appearance: None,
    content: Some({ body: @v3.DanmakuContent_Body::Text("x") }), send_time: None,
  }
  { records: [{ id: "r1", data: Some(d), content_digest: None }],
    origins: [{ id: "o1", platform: "bili", format: "bili.xml", source_media: None, source_danmaku: None, source_author: None, adapter_id: "", adapter_version: "", fidelity: None, imported_at_ms: None, extensions: exts }],
    origin_links: [{ record_id: "r1", origins: [{ origin_id: "o1", locator: None, raw: None }] }],
    attachments: [], preservation: None, weight_signals: [], relations: [], merge_groups: [], dedupe_report: None }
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
  let b : @v3.ImportBatch = {
    records: [{ id: "r1", data: Some(d), content_digest: None }],
    origins: [{ id: "o1", platform: "iqiyi", format: "iqiyi.xml", source_media: None, source_danmaku: None, source_author: None, adapter_id: "", adapter_version: "", fidelity: None, imported_at_ms: None, extensions: [raw_ext] }],
    origin_links: [{ record_id: "r1", origins: [{ origin_id: "o1", locator: None, raw: None }] }],
    attachments: [], preservation: None, weight_signals: [], relations: [], merge_groups: [],
    dedupe_report: None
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
