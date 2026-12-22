// curation 测试：跨来源 ID 匹配 + 时间轴对齐建议（不修改批次）。

///|
fn ref_of(
  batch~ : String,
  record~ : String,
  origin~ : String = "",
  platform~ : String = "",
  danmaku~ : String = "",
  media~ : String = "",
  pos~ : UInt = 0U,
  digest~ : Bytes = Bytes::from_array([]),
  text~ : String = "",
) -> @v3.CurationSourceRef {
  @v3.CurationSourceRef::{
    batch_id: batch,
    record_id: record,
    origin_id: origin,
    platform,
    format: "",
    source_danmaku_id: danmaku,
    source_author_id: "",
    media_id: media,
    position_ms: pos,
    duration_ms: None,
    content_digest: digest,
    content_text: text,
  }
}

///|
fn default_config() -> @v3.CrossSourceMatchConfig {
  @v3.CrossSourceMatchConfig::{
    enabled: true,
    time_tolerance_ms: 100U,
    allow_digest_match: true,
    allow_text_match: true,
  }
}

///|
test "跨来源匹配：精确 OriginID / 平台弹幕 ID / 媒体+弹幕 ID" {
  let a = ref_of(batch="bili", record="r1", origin="o1", platform="bili", danmaku="1", media="m1")
  let b = ref_of(batch="qq", record="r2", origin="o1", platform="qq", danmaku="2", media="m2")
  assert_eq(match_kind(a, b, default_config()), Some(@v3.CrossSourceMatchKind::CROSS_SOURCE_MATCH_EXACT_ORIGIN))
  let c = ref_of(batch="qq", record="r3", platform="bilibili", danmaku="1")
  let d = ref_of(batch="iqiyi", record="r4", platform="bilibili", danmaku="1")
  assert_eq(match_kind(c, d, default_config()), Some(@v3.CrossSourceMatchKind::CROSS_SOURCE_MATCH_EXACT_ORIGIN))
  let e = ref_of(batch="a", record="r5", danmaku="x", media="m")
  let f = ref_of(batch="b", record="r6", danmaku="x", media="m")
  assert_eq(match_kind(e, f, default_config()), Some(@v3.CrossSourceMatchKind::CROSS_SOURCE_MATCH_MEDIA_DANMAKU))
  assert_eq(match_kind(e, e, default_config()), None)
}

///|
test "跨来源匹配：digest+时间容差 / 文本+时间容差" {
  let d = Bytes::from_array([1, 2, 3])
  let a = ref_of(batch="a", record="r1", pos=1000U, digest=d)
  let b = ref_of(batch="b", record="r2", pos=1050U, digest=d)
  assert_eq(match_kind(a, b, default_config()), Some(@v3.CrossSourceMatchKind::CROSS_SOURCE_MATCH_DIGEST_TIME))
  let c = ref_of(batch="a", record="r3", pos=1000U, text="hello")
  let e = ref_of(batch="b", record="r4", pos=1050U, text="hello")
  assert_eq(match_kind(c, e, default_config()), Some(@v3.CrossSourceMatchKind::CROSS_SOURCE_MATCH_TEXT_TIME))
}

///|
test "时间轴对齐：普通/百分比/范围过滤/饱和" {
  let a = ref_of(batch="a", record="r1", pos=1000U)
  let plain = @v3.TimelineAlignment::{ batch_id: "a", offset_ms: 2000, scale: false, position_min_ms: None, position_max_ms: None }
  assert_eq(align_position(a, plain), 3000U)
  let scale = @v3.TimelineAlignment::{ batch_id: "", offset_ms: 1000, scale: true, position_min_ms: None, position_max_ms: None }
  let with_duration = { ..a, duration_ms: Some(10000U) }
  assert_eq(align_position(with_duration, scale), 1100U)
  let range = @v3.TimelineAlignment::{ batch_id: "", offset_ms: 2000, scale: false, position_min_ms: Some(2000U), position_max_ms: None }
  assert_eq(align_position(a, range), 1000U)
  let neg = @v3.TimelineAlignment::{ batch_id: "", offset_ms: -5000, scale: false, position_min_ms: None, position_max_ms: None }
  assert_eq(align_position(a, neg), 0U)
}

///|
test "curate：产出匹配与调整报告，不修改输入" {
  let a = ref_of(batch="a", record="r1", origin="o", pos=1000U)
  let b = ref_of(batch="b", record="r2", origin="o", pos=1000U)
  let input : @v3.CurationInput = {
    records: [a, b],
    match_config: Some(default_config()),
    alignments: [@v3.TimelineAlignment::{ batch_id: "b", offset_ms: 500, scale: false, position_min_ms: None, position_max_ms: None }],
  }
  let report = curate(input)
  assert_eq(report.matches.length(), 1)
  assert_eq(report.adjustments.length(), 1)
  assert_eq(report.adjustments[0].adjusted_position_ms, 1500U)
  assert_eq(input.records[1].position_ms, 1000U)
}

///|
fn[T : @lib.Write] to_bytes(msg : T) -> Bytes {
  let buf : @buffer.Buffer = Buffer()
  ignore(try { msg.write(buf); Ok(()) } catch { e => Err(e) })
  buf.to_bytes()
}

///|
test "plugin_manifest：声明 curate / auto_align / curate_batches 的精确类型与能力" {
  let manifest = plugin_manifest()
  assert_eq(manifest.plugin_id, "dan_any.plugin.curation")
  assert_eq(manifest.version, "0.1.0")
  assert_eq(manifest.methods.length(), 3)
  let spec = manifest.methods[0]
  assert_eq(spec.name, "curate")
  assert_eq(spec.input_type, "dan_any.v3.CurationInput")
  assert_eq(spec.config_type, "")
  assert_eq(spec.report_type, "dan_any.v3.CurationReport")
  assert_eq(spec.returns_bundle, false)
  assert_eq(spec.resumable, false)
  let align_spec = manifest.methods[1]
  assert_eq(align_spec.name, "auto_align")
  assert_eq(align_spec.input_type, "dan_any.v3.CurationBatchesInput")
  assert_eq(align_spec.config_type, "")
  assert_eq(align_spec.report_type, "dan_any.v3.CurationBatchesReport")
  assert_eq(align_spec.returns_bundle, false)
  assert_eq(align_spec.resumable, false)
  let batches_spec = manifest.methods[2]
  assert_eq(batches_spec.name, "curate_batches")
  assert_eq(batches_spec.input_type, "dan_any.v3.CurationBatchesInput")
  assert_eq(batches_spec.config_type, "")
  assert_eq(batches_spec.report_type, "dan_any.v3.CurationBatchesReport")
  assert_eq(batches_spec.returns_bundle, false)
  assert_eq(batches_spec.resumable, false)
}

///|
test "run_plugin：错误 plugin_id 返回 UNKNOWN_PLUGIN" {
  let input : @v3.CurationInput = { records: [], match_config: None, alignments: [] }
  let req : @v3.PluginRequest = {
    ..Default::default(),
    plugin_id: "wrong-plugin",
    method_: "curate",
    payload: input |> to_bytes,
  }
  assert_eq(run_plugin(req).status, @v3.PluginStatus::PLUGIN_STATUS_UNKNOWN_PLUGIN)
}

///|
test "run_plugin / PluginResponse 往返：curate 产出 report 不产出 bundle" {
  let a = ref_of(batch="a", record="r1", origin="o", pos=1000U)
  let b = ref_of(batch="b", record="r2", origin="o", pos=1000U)
  let input : @v3.CurationInput = {
    records: [a, b],
    match_config: Some(default_config()),
    alignments: [],
  }
  let req : @v3.PluginRequest = {
    ..Default::default(),
    plugin_id: "dan_any.plugin.curation",
    method_: "curate",
    payload: input |> to_bytes,
  }
  let resp = run_plugin(req)
  assert_eq(resp.status, @v3.PluginStatus::PLUGIN_STATUS_OK)
  assert_eq(resp.output_bundle, Bytes::make(0, b'\x00'))
  let report = @v3.CurationReport::read(@lib.BytesReader::from_bytes(resp.report))
  assert_eq(report.matches.length(), 1)
  let resp2 = @v3.PluginResponse::read(@lib.BytesReader::from_bytes(resp |> to_bytes))
  assert_eq(resp2.status, resp.status)
  assert_eq(resp2.report, resp.report)
  let req2 = @v3.PluginRequest::read(@lib.BytesReader::from_bytes(req |> to_bytes))
  assert_eq(req2.payload, req.payload)
}

///|
test "align_position：大值缩放不发生 Int64 乘法回绕与负偏移精确下取整" {
  let big = { ..ref_of(batch="a", record="r1", pos=4000000000U), duration_ms: Some(4000000000U) }
  let zero_scale = @v3.TimelineAlignment::{
    batch_id: "", offset_ms: 0, scale: true, position_min_ms: None, position_max_ms: None,
  }
  assert_eq(align_position(big, zero_scale), 4000000000U)

  let max_rec = { ..ref_of(batch="a", record="r2", pos=4294967295U), duration_ms: Some(4294967295U) }
  let max_pos_offset = @v3.TimelineAlignment::{
    batch_id: "", offset_ms: 2147483647, scale: true, position_min_ms: None, position_max_ms: None,
  }
  assert_eq(align_position(max_rec, max_pos_offset), 4294967295U)

  let neg_one = @v3.TimelineAlignment::{
    batch_id: "", offset_ms: -1, scale: true, position_min_ms: None, position_max_ms: None,
  }
  assert_eq(align_position(max_rec, neg_one), 4294967294U)

  let min_neg_offset = @v3.TimelineAlignment::{
    batch_id: "", offset_ms: -2147483648, scale: true, position_min_ms: None, position_max_ms: None,
  }
  assert_eq(align_position(max_rec, min_neg_offset), 2147483647U)

  // 非整除负偏移：10 * (3 - 1) / 3 = 6（非 10 + (-10 / 3) = 7）
  let frac = { ..ref_of(batch="a", record="r3", pos=10U), duration_ms: Some(3U) }
  assert_eq(align_position(frac, neg_one), 6U)

  // duration + offset <= 0 饱和为 0；duration=0 或 None 保持原值
  let short_rec = { ..ref_of(batch="a", record="r4", pos=500U), duration_ms: Some(1000U) }
  assert_eq(
    align_position(short_rec, @v3.TimelineAlignment::{
      batch_id: "", offset_ms: -1000, scale: true, position_min_ms: None, position_max_ms: None,
    }),
    0U,
  )
  assert_eq(
    align_position(short_rec, @v3.TimelineAlignment::{
      batch_id: "", offset_ms: -2000, scale: true, position_min_ms: None, position_max_ms: None,
    }),
    0U,
  )
  let zero_dur = { ..ref_of(batch="a", record="r5", pos=500U), duration_ms: Some(0U) }
  assert_eq(align_position(zero_dur, max_pos_offset), 500U)

  // 平移上溢饱和与倒置范围不变
  let shift_max = @v3.TimelineAlignment::{
    batch_id: "", offset_ms: 2147483647, scale: false, position_min_ms: None, position_max_ms: None,
  }
  assert_eq(align_position(max_rec, shift_max), 4294967295U)
  let inverted_range = @v3.TimelineAlignment::{
    batch_id: "", offset_ms: 100, scale: false, position_min_ms: Some(2000U), position_max_ms: Some(1000U),
  }
  assert_eq(align_position(ref_of(batch="a", record="r6", pos=1500U), inverted_range), 1500U)
}

///|
test "run_plugin / curate：空输入与大值缩放入口验证" {
  let empty_input : @v3.CurationInput = { records: [], match_config: None, alignments: [] }
  let empty_req : @v3.PluginRequest = {
    ..Default::default(),
    plugin_id: "dan_any.plugin.curation",
    method_: "curate",
    payload: empty_input |> to_bytes,
  }
  let empty_resp = run_plugin(empty_req)
  assert_eq(empty_resp.status, @v3.PluginStatus::PLUGIN_STATUS_OK)
  let empty_report = @v3.CurationReport::read(@lib.BytesReader::from_bytes(empty_resp.report))
  assert_eq(empty_report.input_record_count, 0U)
  assert_eq(empty_report.matched_group_count, 0U)
  assert_eq(empty_report.matches.length(), 0)
  assert_eq(empty_report.adjustments.length(), 0)

  let r1 = { ..ref_of(batch="a", record="r1", pos=3000000000U), duration_ms: Some(4000000000U) }
  let r2 = { ..ref_of(batch="a", record="r2", pos=4000000000U), duration_ms: Some(4000000000U) }
  let big_input : @v3.CurationInput = {
    records: [r1, r2],
    match_config: Some(default_config()),
    alignments: [@v3.TimelineAlignment::{
      batch_id: "a", offset_ms: 1000000000, scale: true, position_min_ms: None, position_max_ms: None,
    }],
  }
  let resp = run_plugin({
    ..Default::default(),
    plugin_id: "dan_any.plugin.curation",
    method_: "curate",
    payload: big_input |> to_bytes,
  })
  assert_eq(resp.status, @v3.PluginStatus::PLUGIN_STATUS_OK)
  let report = @v3.CurationReport::read(@lib.BytesReader::from_bytes(resp.report))
  assert_eq(report.adjustments.length(), 2)
  assert_eq(report.adjustments[0].adjusted_position_ms, 3750000000U)
  assert_eq(report.adjustments[1].adjusted_position_ms, 4294967295U)
  assert_true(report.adjustments[0].adjusted_position_ms <= report.adjustments[1].adjusted_position_ms)
}

///|
fn test_danmaku(text : String, pos : UInt) -> @v3.Danmaku {
  {
    time: Some({ position_ms: pos, duration_ms: None }),
    author: None,
    classification: None,
    appearance: None,
    content: Some({ body: @v3.DanmakuContent_Body::Text(text) }),
    send_time: None,
  }
}

///|
fn test_record(id : String, text : String, pos : UInt) -> @v3.DanmakuRecord {
  let data = test_danmaku(text, pos)
  { id, data: Some(data), content_digest: Some(@digest.semantic_digest(data)) }
}

///|
fn test_bundle(records : Array[@v3.DanmakuRecord]) -> @v3.DanmakuBundle {
  {
    records: records,
    origins: [],
    origin_links: [],
    attachments: [],
    weight_signals: [],
    relations: [],
    merge_groups: [],
    header: None,
    preservation: None,
    dedupe_report: None,
    origin_metas: [],
  }
}

///|
fn test_position_of(record : @v3.DanmakuRecord) -> UInt {
  match record.data {
    Some(data) =>
      match data.time {
        Some(time) => time.position_ms
        None => 0U
      }
    None => 0U
  }
}

///|
fn auto_align_config(
  apply_alignment : Bool,
  offset_threshold_ms : UInt?,
) -> @v3.AutoAlignConfig {
  @v3.AutoAlignConfig::{
    reference_batch_index: 0U,
    min_match_ratio: None,
    min_effective_ratio: None,
    min_consensus_ratio: None,
    offset_threshold_ms: offset_threshold_ms,
    bucket_ms: None,
    apply_alignment: apply_alignment,
  }
}

///|
fn batches_input(
  bundles : Array[Bytes],
  batch_ids : Array[String],
  auto_align? : @v3.AutoAlignConfig,
  match_config? : @v3.CrossSourceMatchConfig,
) -> @v3.CurationBatchesInput {
  @v3.CurationBatchesInput::{
    bundles: bundles,
    batch_ids: batch_ids,
    auto_align: auto_align,
    match_config: match_config,
  }
}

///|
test "auto_align：发现 +15s 偏移并按配置应用平移与重算摘要" {
  let reference = test_bundle([
    test_record("r1", "alpha", 1000U),
    test_record("r2", "beta", 5000U),
    test_record("r3", "gamma", 10000U),
  ])
  let target = test_bundle([
    test_record("t1", "alpha", 16000U),
    test_record("t2", "beta", 20000U),
    test_record("t3", "gamma", 25000U),
  ])
  let ref_bytes = to_bytes(reference)
  let target_bytes = to_bytes(target)
  let input = batches_input([ref_bytes, target_bytes], ["ref", "target"], auto_align=auto_align_config(true, None))
  let report = match auto_align(input) {
    Ok(value) => value
    Err(message) => abort("unexpected auto_align error: \{message}")
  }
  assert_eq(report.estimates.length(), 2)
  let ref_est = report.estimates[0]
  assert_eq(ref_est.batch_index, 0U)
  assert_eq(ref_est.batch_id, "ref")
  assert_eq(ref_est.estimated_offset_ms, 0)
  assert_eq(ref_est.applied, false)
  let est = report.estimates[1]
  assert_eq(est.batch_index, 1U)
  assert_eq(est.batch_id, "target")
  assert_eq(est.estimated_offset_ms, 15000)
  assert_eq(est.votes, 3U)
  assert_eq(est.match_count, 3U)
  assert_eq(est.match_ratio, 1.0)
  assert_eq(est.effective_ratio, 1.0)
  assert_eq(est.consensus_ratio, 1.0)
  assert_eq(est.applied, true)
  assert_eq(report.aligned_bundles.length(), 2)
  assert_eq(report.aligned_bundles[0], ref_bytes)
  assert_true(report.aligned_bundles[1] != target_bytes)
  assert_eq(report.curation_report, None)
  assert_eq(report.algorithm_id, "dan_any.curation")
  assert_eq(report.algorithm_version, "1")
  let aligned = @v3.DanmakuBundle::read(@lib.BytesReader::from_bytes(report.aligned_bundles[1]))
  assert_eq(aligned.records.length(), 3)
  assert_eq(test_position_of(aligned.records[0]), 1000U)
  assert_eq(test_position_of(aligned.records[1]), 5000U)
  assert_eq(test_position_of(aligned.records[2]), 10000U)
  let new_data = aligned.records[0].data.unwrap()
  let expected_digest = @digest.semantic_digest(new_data)
  assert_eq(aligned.records[0].content_digest.unwrap().value, expected_digest.value)
  let old_digest = @digest.semantic_digest(test_danmaku("alpha", 16000U))
  assert_true(aligned.records[0].content_digest.unwrap().value != old_digest.value)
}

///|
test "auto_align：apply_alignment=false 只报告不修改字节" {
  let reference = test_bundle([
    test_record("r1", "alpha", 1000U),
    test_record("r2", "beta", 5000U),
  ])
  let target = test_bundle([
    test_record("t1", "alpha", 16000U),
    test_record("t2", "beta", 20000U),
  ])
  let target_bytes = to_bytes(target)
  let input = batches_input(
    [to_bytes(reference), target_bytes],
    [],
    auto_align=auto_align_config(false, None),
  )
  let report = match auto_align(input) {
    Ok(value) => value
    Err(message) => abort("unexpected auto_align error: \{message}")
  }
  assert_eq(report.estimates[1].estimated_offset_ms, 15000)
  assert_eq(report.estimates[1].applied, false)
  assert_eq(report.estimates[1].batch_id, "batch-1")
  assert_eq(report.aligned_bundles[1], target_bytes)
}

///|
test "auto_align：低匹配率拒绝应用" {
  let reference = test_bundle([
    test_record("r1", "alpha", 1000U),
    test_record("r2", "beta", 5000U),
    test_record("r3", "gamma", 10000U),
  ])
  let target = test_bundle([
    test_record("t1", "alpha", 16000U),
    test_record("t2", "other1", 20000U),
    test_record("t3", "other2", 25000U),
  ])
  let target_bytes = to_bytes(target)
  let input = batches_input(
    [to_bytes(reference), target_bytes],
    ["ref", "target"],
    auto_align=auto_align_config(true, None),
  )
  let report = match auto_align(input) {
    Ok(value) => value
    Err(message) => abort("unexpected auto_align error: \{message}")
  }
  let est = report.estimates[1]
  assert_eq(est.match_count, 1U)
  assert_true(est.match_ratio < 0.8)
  assert_eq(est.estimated_offset_ms, 15000)
  assert_eq(est.applied, false)
  assert_eq(report.aligned_bundles[1], target_bytes)
}

///|
test "auto_align：偏移低于阈值跳过" {
  let reference = test_bundle([
    test_record("r1", "alpha", 1000U),
    test_record("r2", "beta", 5000U),
  ])
  let target = test_bundle([
    test_record("t1", "alpha", 16000U),
    test_record("t2", "beta", 20000U),
  ])
  let target_bytes = to_bytes(target)
  let input = batches_input(
    [to_bytes(reference), target_bytes],
    ["ref", "target"],
    auto_align=auto_align_config(true, Some(20000U)),
  )
  let report = match auto_align(input) {
    Ok(value) => value
    Err(message) => abort("unexpected auto_align error: \{message}")
  }
  let est = report.estimates[1]
  assert_eq(est.estimated_offset_ms, 15000)
  assert_eq(est.match_count, 2U)
  assert_eq(est.applied, false)
  assert_eq(report.aligned_bundles[1], target_bytes)
}

///|
test "auto_align：空批次返回空报告，引用索引越界返回错误" {
  let empty_input = batches_input([], [], auto_align=auto_align_config(true, None))
  let empty_report = match auto_align(empty_input) {
    Ok(value) => value
    Err(message) => abort("unexpected auto_align error: \{message}")
  }
  assert_eq(empty_report.estimates.length(), 0)
  assert_eq(empty_report.aligned_bundles.length(), 0)
  assert_eq(empty_report.curation_report, None)

  let bundle = to_bytes(test_bundle([test_record("r1", "alpha", 1000U)]))
  let bad_config = @v3.AutoAlignConfig::{
    reference_batch_index: 3U,
    min_match_ratio: None,
    min_effective_ratio: None,
    min_consensus_ratio: None,
    offset_threshold_ms: None,
    bucket_ms: None,
    apply_alignment: false,
  }
  let bad_input = batches_input([bundle], ["only"], auto_align=bad_config)
  assert_true(match auto_align(bad_input) {
    Err(_) => true
    Ok(_) => false
  })
  assert_true(match curate_batches(bad_input) {
    Err(_) => true
    Ok(_) => false
  })

  let invalid_bytes : Bytes = Bytes::from_array([0x07])
  let invalid_input = batches_input([invalid_bytes], ["bad"], match_config=default_config())
  assert_true(match curate_batches(invalid_input) {
    Err(_) => true
    Ok(_) => false
  })
}

///|
test "curate_batches：对齐后跨来源匹配并产出 curation_report" {
  let reference = test_bundle([
    test_record("r1", "alpha", 1000U),
    test_record("r2", "beta", 5000U),
    test_record("r3", "gamma", 10000U),
  ])
  let target = test_bundle([
    test_record("t1", "alpha", 16000U),
    test_record("t2", "beta", 20000U),
    test_record("t3", "gamma", 25000U),
  ])
  let input = batches_input(
    [to_bytes(reference), to_bytes(target)],
    ["src", "other"],
    auto_align=auto_align_config(true, None),
    match_config=default_config(),
  )
  let report = match curate_batches(input) {
    Ok(value) => value
    Err(message) => abort("unexpected curate_batches error: \{message}")
  }
  assert_eq(report.estimates.length(), 2)
  assert_eq(report.estimates[1].estimated_offset_ms, 15000)
  assert_eq(report.estimates[1].applied, true)
  let curation_report = report.curation_report.unwrap()
  assert_eq(curation_report.matches.length(), 3)
  assert_eq(curation_report.input_record_count, 6U)
  assert_eq(curation_report.matched_group_count, 3U)
  let first_match = curation_report.matches[0]
  assert_eq(first_match.left_batch_id, "src")
  assert_eq(first_match.right_batch_id, "other")
  assert_eq(first_match.kind, @v3.CrossSourceMatchKind::CROSS_SOURCE_MATCH_DIGEST_TIME)
  assert_eq(first_match.left_record_id, "r1")
  assert_eq(first_match.right_record_id, "t1")
}

///|
test "curate_batches：未启用 auto_align / match_config 时保留原始批次" {
  let bundle = test_bundle([test_record("r1", "alpha", 1000U)])
  let bundle_bytes = to_bytes(bundle)
  let input = batches_input([bundle_bytes], ["only"])
  let report = match curate_batches(input) {
    Ok(value) => value
    Err(message) => abort("unexpected curate_batches error: \{message}")
  }
  assert_eq(report.estimates.length(), 0)
  assert_eq(report.aligned_bundles.length(), 1)
  assert_eq(report.aligned_bundles[0], bundle_bytes)
  assert_eq(report.curation_report, None)

  let disabled_config : @v3.CrossSourceMatchConfig = {
    enabled: false,
    time_tolerance_ms: 100U,
    allow_digest_match: true,
    allow_text_match: true,
  }
  let disabled_input = batches_input(
    [bundle_bytes],
    ["only"],
    match_config=disabled_config,
  )
  let disabled_report = match curate_batches(disabled_input) {
    Ok(value) => value
    Err(message) => abort("unexpected curate_batches error: \{message}")
  }
  assert_eq(disabled_report.curation_report, None)
}

///|
test "run_plugin：auto_align 与 curate_batches 分发" {
  let reference = test_bundle([
    test_record("r1", "alpha", 1000U),
    test_record("r2", "beta", 5000U),
  ])
  let target = test_bundle([
    test_record("t1", "alpha", 16000U),
    test_record("t2", "beta", 20000U),
  ])
  let input = batches_input(
    [to_bytes(reference), to_bytes(target)],
    ["src", "other"],
    auto_align=auto_align_config(true, None),
    match_config=default_config(),
  )
  let align_resp = run_plugin({
    ..Default::default(),
    plugin_id: "dan_any.plugin.curation",
    method_: "auto_align",
    payload: input |> to_bytes,
  })
  assert_eq(align_resp.status, @v3.PluginStatus::PLUGIN_STATUS_OK)
  assert_eq(align_resp.output_bundle, Bytes::make(0, b'\x00'))
  let align_report = @v3.CurationBatchesReport::read(
    @lib.BytesReader::from_bytes(align_resp.report),
  )
  assert_eq(align_report.estimates.length(), 2)
  assert_eq(align_report.estimates[1].estimated_offset_ms, 15000)
  assert_eq(align_report.estimates[1].applied, true)
  assert_eq(align_report.curation_report, None)

  let batches_resp = run_plugin({
    ..Default::default(),
    plugin_id: "dan_any.plugin.curation",
    method_: "curate_batches",
    payload: input |> to_bytes,
  })
  assert_eq(batches_resp.status, @v3.PluginStatus::PLUGIN_STATUS_OK)
  assert_eq(batches_resp.output_bundle, Bytes::make(0, b'\x00'))
  let batches_report = @v3.CurationBatchesReport::read(
    @lib.BytesReader::from_bytes(batches_resp.report),
  )
  let curation_report = batches_report.curation_report.unwrap()
  assert_eq(curation_report.matches.length(), 2)
  assert_eq(curation_report.matches[0].kind, @v3.CrossSourceMatchKind::CROSS_SOURCE_MATCH_DIGEST_TIME)

  let unknown_resp = run_plugin({
    ..Default::default(),
    plugin_id: "dan_any.plugin.curation",
    method_: "other",
    payload: input |> to_bytes,
  })
  assert_eq(unknown_resp.status, @v3.PluginStatus::PLUGIN_STATUS_UNKNOWN_METHOD)

  let bad_resp = run_plugin({
    ..Default::default(),
    plugin_id: "dan_any.plugin.curation",
    method_: "curate_batches",
    payload: Bytes::from_array([0x07]),
  })
  assert_eq(bad_resp.status, @v3.PluginStatus::PLUGIN_STATUS_BAD_INPUT)
}

///|
test "curate_batches：展平来源信息用于跨来源精确匹配" {
  let meta : @v3.OriginMeta = {
    ..Default::default(),
    platform: "bili",
    format: "xml",
    source_media: Some(@v3.MediaIdentifier::{ platform: "bili", media_id: "m1" }),
  }
  let origin : @v3.OriginRecord = {
    ..Default::default(),
    id: "o1",
    meta_index: 0U,
    source_danmaku: Some(@v3.Identifier::{ domain: "bili", id: "d1" }),
    source_author: Some(@v3.Identifier::{ domain: "bili", id: "a1" }),
  }
  let link : @v3.OriginLink = {
    record_id: "r1",
    origins: [@v3.OriginAttachment::{ origin_id: "o1", locator: None, raw: None }],
  }
  let bundle : @v3.DanmakuBundle = {
    ..test_bundle([test_record("r1", "alpha", 1000U)]),
    origins: [origin],
    origin_links: [link],
    origin_metas: [meta],
  }
  let target_bundle : @v3.DanmakuBundle = {
    ..test_bundle([test_record("t1", "alpha", 1000U)]),
    origins: [origin],
    origin_links: [@v3.OriginLink::{
      record_id: "t1",
      origins: [@v3.OriginAttachment::{ origin_id: "o1", locator: None, raw: None }],
    }],
    origin_metas: [meta],
  }
  let match_config : @v3.CrossSourceMatchConfig = {
    enabled: true,
    time_tolerance_ms: 0U,
    allow_digest_match: false,
    allow_text_match: false,
  }
  let input = batches_input(
    [to_bytes(bundle), to_bytes(target_bundle)],
    ["bili", "other"],
    match_config=match_config,
  )
  let report = match curate_batches(input) {
    Ok(value) => value
    Err(message) => abort("unexpected curate_batches error: \{message}")
  }
  let curation_report = report.curation_report.unwrap()
  assert_eq(curation_report.matches.length(), 1)
  assert_eq(
    curation_report.matches[0].kind,
    @v3.CrossSourceMatchKind::CROSS_SOURCE_MATCH_EXACT_ORIGIN,
  )
}
