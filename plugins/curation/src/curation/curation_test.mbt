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
test "plugin_manifest：声明 curate 的精确类型与能力" {
  let manifest = plugin_manifest()
  assert_eq(manifest.plugin_id, "dan_any.plugin.curation")
  assert_eq(manifest.version, "0.1.0")
  assert_eq(manifest.methods.length(), 1)
  let spec = manifest.methods[0]
  assert_eq(spec.name, "curate")
  assert_eq(spec.input_type, "dan_any.v3.CurationInput")
  assert_eq(spec.config_type, "")
  assert_eq(spec.report_type, "dan_any.v3.CurationReport")
  assert_eq(spec.returns_bundle, false)
  assert_eq(spec.resumable, false)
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
