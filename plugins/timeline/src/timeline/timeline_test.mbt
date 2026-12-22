// timeline 插件测试：偏移、缩放、裁剪、分段、负值策略与关联清理。

///|
fn[T : @lib.Write] to_bytes(msg : T) -> Bytes {
  let buf : @buffer.Buffer = Buffer()
  ignore(try { msg.write(buf); Ok(()) } catch { e => Err(e) })
  buf.to_bytes()
}

///|
fn mk_data(pos : UInt) -> @v3.Danmaku {
  {
    time: Some({ position_ms: pos, duration_ms: None }),
    author: None,
    classification: None,
    appearance: None,
    content: Some({ body: @v3.DanmakuContent_Body::Text("t") }),
    send_time: None,
  }
}

///|
fn mk_record(id : String, pos : UInt) -> @v3.DanmakuRecord {
  { id, data: Some(mk_data(pos)), content_digest: None }
}

///|
fn empty_batch() -> @v3.DanmakuBundle {
  { records: [], origins: [], origin_links: [], attachments: [], preservation: None, weight_signals: [], relations: [], merge_groups: [], dedupe_report: None, header: None, origin_metas: [] }
}

///|
fn origin_record(id : String, meta_index : UInt) -> @v3.OriginRecord {
  {
    id, meta_index,
    source_danmaku: None, source_author: None,
    fidelity: None, imported_at_ms: None, extensions: [], platform_id: "",
  }
}

///|
fn origin_meta(platform : String) -> @v3.OriginMeta {
  {
    platform, format: "", source_media: None,
    adapter_id: "", adapter_version: "",
    default_fidelity: None, extensions: [],
  }
}

///|
fn origin_link(record_id : String, origin_id : String) -> @v3.OriginLink {
  { record_id, origins: [{ origin_id, locator: None, raw: None }] }
}

///|
fn apply_ok(batch : @v3.DanmakuBundle, config : @v3.TimelineConfig) -> TimelineOutcome {
  match apply_timeline(batch, config) {
    Ok(outcome) => outcome
    Err(message) => abort("unexpected timeline error: \{message}")
  }
}

///|
fn timed_position(record : @v3.DanmakuRecord) -> UInt {
  guard! record.data is Some(data)
  guard! data.time is Some(time)
  time.position_ms
}

///|
test "ad-offset 兼容：负偏移丢弃前置记录" {
  let batch = { ..empty_batch(), records: [mk_record("a", 1000U), mk_record("b", 5000U)] }
  let config : @v3.TimelineConfig = {
    ..Default::default(),
    offset_ms: Some(-2000L),
    include_decisions: Some(true),
  }
  let out = apply_ok(batch, config)
  assert_eq(out.batch.records.length(), 1)
  assert_eq(out.batch.records[0].id, "b")
  assert_eq(timed_position(out.batch.records[0]), 3000U)
  assert_eq(out.report.input_count, 2U)
  assert_eq(out.report.kept_count, 1U)
  assert_eq(out.report.dropped_count, 1U)
  assert_eq(out.report.clamped_count, 0U)
  assert_eq(out.report.decisions.length(), 2)
  assert_eq(out.report.decisions[0].decision, @v3.TimelineDecision_Decision::DROPPED)
  assert_eq(out.report.decisions[0].adjusted_position_ms, None)
  assert_eq(out.report.decisions[1].decision, @v3.TimelineDecision_Decision::KEPT)
}

///|
test "clamp-zero：负位置夹到 0 并计数" {
  let batch = { ..empty_batch(), records: [mk_record("a", 1000U), mk_record("b", 5000U)] }
  let config : @v3.TimelineConfig = {
    ..Default::default(),
    offset_ms: Some(-2000L),
    negative_policy: @v3.TimelineNegativePolicy::TIMELINE_NEGATIVE_CLAMP_ZERO,
    include_decisions: Some(true),
  }
  let out = apply_ok(batch, config)
  assert_eq(out.batch.records.length(), 2)
  assert_eq(timed_position(out.batch.records[0]), 0U)
  assert_eq(timed_position(out.batch.records[1]), 3000U)
  assert_eq(out.report.kept_count, 2U)
  assert_eq(out.report.dropped_count, 0U)
  assert_eq(out.report.clamped_count, 1U)
  assert_eq(out.report.decisions[0].decision, @v3.TimelineDecision_Decision::CLAMPED)
  assert_eq(out.report.decisions[0].adjusted_position_ms, Some(0U))
  assert_eq(out.report.decisions[1].decision, @v3.TimelineDecision_Decision::KEPT)
}

///|
test "scale_ratio：缩放并四舍五入" {
  let batch = { ..empty_batch(), records: [mk_record("a", 333U), mk_record("b", 2500U)] }
  let half : @v3.TimelineConfig = { ..Default::default(), scale_ratio: Some(0.5) }
  let out_half = apply_ok(batch, half)
  assert_eq(timed_position(out_half.batch.records[0]), 167U)
  assert_eq(timed_position(out_half.batch.records[1]), 1250U)
  let x12 : @v3.TimelineConfig = { ..Default::default(), scale_ratio: Some(1.2) }
  let out_x12 = apply_ok(batch, x12)
  assert_eq(timed_position(out_x12.batch.records[0]), 400U)
  assert_eq(timed_position(out_x12.batch.records[1]), 3000U)
}

///|
test "source/target 时长推导倍率，非法倍率回退时长比例" {
  let batch = { ..empty_batch(), records: [mk_record("a", 1000U), mk_record("b", 2500U)] }
  let config : @v3.TimelineConfig = {
    ..Default::default(),
    source_duration_ms: Some(10000UL),
    target_duration_ms: Some(5000UL),
  }
  let out = apply_ok(batch, config)
  assert_eq(timed_position(out.batch.records[0]), 500U)
  assert_eq(timed_position(out.batch.records[1]), 1250U)
  let invalid : @v3.TimelineConfig = {
    ..Default::default(),
    scale_ratio: Some(-1.0),
    source_duration_ms: Some(2000UL),
    target_duration_ms: Some(3000UL),
  }
  let out_invalid = apply_ok({ ..batch, records: [mk_record("x", 1000U)] }, invalid)
  assert_eq(timed_position(out_invalid.batch.records[0]), 1500U)
}

///|
test "clip 窗口裁剪：区间外丢弃，边界保留" {
  let batch = {
    ..empty_batch(),
    records: [
      mk_record("below", 1000U), mk_record("start", 2000U), mk_record("middle", 3000U),
      mk_record("end", 4000U), mk_record("above", 5000U),
    ],
  }
  let config : @v3.TimelineConfig = {
    ..Default::default(),
    clip_start_ms: Some(2000U),
    clip_end_ms: Some(4000U),
    include_decisions: Some(true),
  }
  let out = apply_ok(batch, config)
  assert_eq(out.batch.records.length(), 3)
  assert_eq(out.batch.records[0].id, "start")
  assert_eq(out.batch.records[1].id, "middle")
  assert_eq(out.batch.records[2].id, "end")
  assert_eq(out.report.dropped_count, 2U)
  assert_eq(out.report.decisions[0].decision, @v3.TimelineDecision_Decision::DROPPED)
  assert_eq(out.report.decisions[4].decision, @v3.TimelineDecision_Decision::DROPPED)
}

///|
test "分段拼接：首段匹配、区间外丢弃、逐段缩放与偏移" {
  let batch = {
    ..empty_batch(),
    records: [
      mk_record("gap", 500U), mk_record("s1a", 1500U), mk_record("s1b", 1999U),
      mk_record("s2a", 2000U), mk_record("s2b", 2500U),
    ],
  }
  let config : @v3.TimelineConfig = {
    ..Default::default(),
    segments: [
      { clip_start_ms: 1000U, clip_end_ms: Some(1999U), offset_ms: 0L, scale_ratio: None },
      { clip_start_ms: 2000U, clip_end_ms: None, offset_ms: 100L, scale_ratio: Some(0.5) },
    ],
    include_decisions: Some(true),
  }
  let out = apply_ok(batch, config)
  assert_eq(out.batch.records.length(), 4)
  assert_eq(out.batch.records[0].id, "s1a")
  assert_eq(timed_position(out.batch.records[0]), 500U)
  assert_eq(out.batch.records[1].id, "s1b")
  assert_eq(timed_position(out.batch.records[1]), 999U)
  assert_eq(out.batch.records[2].id, "s2a")
  assert_eq(timed_position(out.batch.records[2]), 100U)
  assert_eq(out.batch.records[3].id, "s2b")
  assert_eq(timed_position(out.batch.records[3]), 350U)
  assert_eq(out.report.dropped_count, 1U)
  assert_eq(out.report.decisions[0].decision, @v3.TimelineDecision_Decision::DROPPED)
}

///|
test "分段模式：重叠区间取第一个匹配段" {
  let batch = { ..empty_batch(), records: [mk_record("a", 500U)] }
  let config : @v3.TimelineConfig = {
    ..Default::default(),
    segments: [
      { clip_start_ms: 0U, clip_end_ms: Some(1000U), offset_ms: 100L, scale_ratio: None },
      { clip_start_ms: 0U, clip_end_ms: Some(2000U), offset_ms: 900L, scale_ratio: None },
    ],
    include_decisions: Some(true),
  }
  let out = apply_ok(batch, config)
  assert_eq(timed_position(out.batch.records[0]), 600U)
  assert_eq(out.report.decisions[0].decision, @v3.TimelineDecision_Decision::KEPT)
}

///|
test "平台过滤：只变换匹配来源，其它记录保持原样" {
  let batch : @v3.DanmakuBundle = {
    ..empty_batch(),
    records: [mk_record("a", 1000U), mk_record("b", 1000U)],
    origins: [origin_record("o1", 0U), origin_record("o2", 1U)],
    origin_metas: [origin_meta("renren"), origin_meta("bili")],
    origin_links: [origin_link("a", "o1"), origin_link("b", "o2")],
  }
  let config : @v3.TimelineConfig = {
    ..Default::default(),
    apply_platforms: ["renren"],
    offset_ms: Some(100L),
    include_decisions: Some(true),
  }
  let out = apply_ok(batch, config)
  assert_eq(out.batch.records.length(), 2)
  assert_eq(timed_position(out.batch.records[0]), 1100U)
  assert_eq(timed_position(out.batch.records[1]), 1000U)
  assert_eq(out.report.kept_count, 1U)
  assert_eq(out.report.dropped_count, 0U)
  assert_eq(out.report.decisions.length(), 1)
  assert_eq(out.report.decisions[0].adjusted_position_ms, Some(1100U))
}

///|
test "include_decisions：默认不填，显式 true 才填" {
  let batch = { ..empty_batch(), records: [mk_record("a", 1000U), mk_record("b", 2000U)] }
  let default_out = apply_ok(batch, { ..Default::default(), offset_ms: Some(100L) })
  assert_eq(default_out.report.decisions.length(), 0)
  let false_out = apply_ok(batch, {
    ..Default::default(),
    offset_ms: Some(100L),
    include_decisions: Some(false),
  })
  assert_eq(false_out.report.decisions.length(), 0)
  let true_out = apply_ok(batch, {
    ..Default::default(),
    offset_ms: Some(100L),
    include_decisions: Some(true),
  })
  assert_eq(true_out.report.decisions.length(), 2)
  assert_eq(true_out.report.decisions[0].adjusted_position_ms, Some(1100U))
}

///|
test "孤儿清理：丢弃记录后清理 link/signal/relation/merge_group" {
  let batch : @v3.DanmakuBundle = {
    ..empty_batch(),
    records: [mk_record("a", 1000U), mk_record("b", 500U)],
    origin_links: [origin_link("a", "o1"), origin_link("b", "o2")],
    weight_signals: [
      { target_record_id: "a", value: 0.5, algorithm_id: "x", algorithm_version: "1", computed_at_ms: None },
      { target_record_id: "b", value: 0.5, algorithm_id: "x", algorithm_version: "1", computed_at_ms: None },
    ],
    relations: [
      { source_id: "a", target_id: "b", kind: @v3.RELATION_DERIVED, algorithm_id: None, algorithm_version: None, confidence: None, created_at_ms: None },
      { source_id: "a", target_id: "c", kind: @v3.RELATION_DERIVED, algorithm_id: None, algorithm_version: None, confidence: None, created_at_ms: None },
    ],
    merge_groups: [
      { merged_record_id: "a", member_ids: ["a", "b"], senders: [], member_count: 2U, duration_ms: 0U, algorithm_id: "x", algorithm_version: "1" },
      { merged_record_id: "b", member_ids: ["b"], senders: [], member_count: 1U, duration_ms: 0U, algorithm_id: "x", algorithm_version: "1" },
    ],
  }
  let config : @v3.TimelineConfig = { ..Default::default(), offset_ms: Some(-800L) }
  let out = apply_ok(batch, config)
  assert_eq(out.batch.records.length(), 1)
  assert_eq(out.batch.records[0].id, "a")
  assert_eq(timed_position(out.batch.records[0]), 200U)
  assert_eq(out.batch.origin_links.length(), 1)
  assert_eq(out.batch.origin_links[0].record_id, "a")
  assert_eq(out.batch.weight_signals.length(), 1)
  assert_eq(out.batch.weight_signals[0].target_record_id, "a")
  assert_eq(out.batch.relations.length(), 1)
  assert_eq(out.batch.relations[0].target_id, "c")
  assert_eq(out.batch.merge_groups.length(), 1)
  assert_eq(out.batch.merge_groups[0].merged_record_id, "a")
  assert_eq(out.batch.merge_groups[0].member_ids.length(), 1)
  assert_eq(out.batch.merge_groups[0].member_ids[0], "a")
}

///|
test "digest 重算：位置变化记录更新，输入批次不被原地修改" {
  let data = mk_data(1000U)
  let old_digest = @digest.semantic_digest(data)
  let batch : @v3.DanmakuBundle = {
    ..empty_batch(),
    records: [{ id: "a", data: Some(data), content_digest: Some(old_digest) }],
  }
  let config : @v3.TimelineConfig = { ..Default::default(), offset_ms: Some(100L) }
  let out = apply_ok(batch, config)
  assert_eq(timed_position(out.batch.records[0]), 1100U)
  guard! out.batch.records[0].content_digest is Some(new_digest)
  assert_true(new_digest.value != old_digest.value)
  guard! out.batch.records[0].data is Some(new_data)
  assert_eq(new_digest.value, @digest.semantic_digest(new_data).value)
  // 输入批次保持原位置与原 digest。
  assert_eq(timed_position(batch.records[0]), 1000U)
  guard! batch.records[0].content_digest is Some(unchanged)
  assert_eq(unchanged.value, old_digest.value)
}

///|
test "位置未变化不重算 digest" {
  let data = mk_data(1000U)
  let old_digest = @digest.semantic_digest(data)
  let batch : @v3.DanmakuBundle = {
    ..empty_batch(),
    records: [{ id: "a", data: Some(data), content_digest: Some(old_digest) }],
  }
  let out = apply_ok(batch, { ..Default::default() })
  guard! out.batch.records[0].content_digest is Some(same)
  assert_eq(same.value, old_digest.value)
}

///|
test "plugin_manifest：apply 的精确类型与能力" {
  let manifest = plugin_manifest()
  assert_eq(manifest.plugin_id, "dan_any.plugin.timeline")
  assert_eq(manifest.version, "0.1.0")
  assert_eq(manifest.methods.length(), 1)
  let spec = manifest.methods[0]
  assert_eq(spec.name, "apply")
  assert_eq(spec.input_type, "dan_any.v3.DanmakuBundle")
  assert_eq(spec.config_type, "dan_any.v3.TimelineConfig")
  assert_eq(spec.report_type, "dan_any.v3.TimelineReport")
  assert_eq(spec.returns_bundle, true)
  assert_eq(spec.resumable, false)
}

///|
test "run_plugin：错误 plugin_id 与 method" {
  let wrong_id : @v3.PluginRequest = {
    ..Default::default(),
    plugin_id: "wrong-plugin",
    method_: "apply",
    payload: empty_batch() |> to_bytes,
  }
  assert_eq(
    run_plugin(wrong_id).status,
    @v3.PluginStatus::PLUGIN_STATUS_UNKNOWN_PLUGIN,
  )
  let wrong_method : @v3.PluginRequest = {
    ..Default::default(),
    plugin_id: "dan_any.plugin.timeline",
    method_: "other",
    payload: empty_batch() |> to_bytes,
  }
  assert_eq(
    run_plugin(wrong_method).status,
    @v3.PluginStatus::PLUGIN_STATUS_UNKNOWN_METHOD,
  )
}

///|
test "run_plugin：protobuf 往返产出 bundle 与 report" {
  let batch = { ..empty_batch(), records: [mk_record("a", 1000U), mk_record("b", 5000U)] }
  let config : @v3.TimelineConfig = {
    ..Default::default(),
    offset_ms: Some(-2000L),
    include_decisions: Some(true),
  }
  let req : @v3.PluginRequest = {
    ..Default::default(),
    plugin_id: "dan_any.plugin.timeline",
    method_: "apply",
    payload: batch |> to_bytes,
    config: config |> to_bytes,
  }
  let resp = run_plugin(req)
  assert_eq(resp.status, @v3.PluginStatus::PLUGIN_STATUS_OK)
  let out = @v3.DanmakuBundle::read(@lib.BytesReader::from_bytes(resp.output_bundle))
  assert_eq(out.records.length(), 1)
  assert_eq(out.records[0].id, "b")
  let report = @v3.TimelineReport::read(@lib.BytesReader::from_bytes(resp.report))
  assert_eq(report.input_count, 2U)
  assert_eq(report.dropped_count, 1U)
  assert_eq(report.decisions.length(), 2)
  assert_eq(report.algorithm_id, "dan_any.plugin.timeline")
  assert_eq(report.algorithm_version, "1")
  let req2 = @v3.PluginRequest::read(@lib.BytesReader::from_bytes(req |> to_bytes))
  assert_eq(req2.plugin_id, req.plugin_id)
  assert_eq(req2.payload, req.payload)
}

///|
test "极端 offset 与 2^63 缩放边界不回绕" {
  let batch = { ..empty_batch(), records: [mk_record("a", 1000U)] }
  let max_offset : @v3.TimelineConfig = {
    ..Default::default(),
    offset_ms: Some(9223372036854775807L),
  }
  let out_max = apply_ok(batch, max_offset)
  assert_eq(timed_position(out_max.batch.records[0]), 4294967295U)
  assert_eq(out_max.report.clamped_count, 1U)
  let min_offset : @v3.TimelineConfig = {
    ..Default::default(),
    offset_ms: Some(-9223372036854775808L),
  }
  let out_min = apply_ok(batch, min_offset)
  assert_eq(out_min.batch.records.length(), 0)
  assert_eq(out_min.report.dropped_count, 1U)

  let one = { ..empty_batch(), records: [mk_record("p", 1U)] }
  let plus_one : @v3.TimelineConfig = {
    ..Default::default(),
    scale_ratio: Some(9223372036854775808.0),
    offset_ms: Some(-9223372036854775807L),
  }
  assert_eq(timed_position(apply_ok(one, plus_one).batch.records[0]), 1U)
  let zero : @v3.TimelineConfig = {
    ..Default::default(),
    scale_ratio: Some(9223372036854775808.0),
    offset_ms: Some(-9223372036854775808L),
  }
  assert_eq(timed_position(apply_ok(one, zero).batch.records[0]), 0U)
  let saturated : @v3.TimelineConfig = {
    ..Default::default(),
    scale_ratio: Some(9223372041149743104.0),
    offset_ms: Some(-9223372036854775808L),
  }
  assert_eq(timed_position(apply_ok(one, saturated).batch.records[0]), 4294967295U)
}

///|
test "空批次：报告全零且算法标识完整" {
  let out = apply_ok(empty_batch(), Default::default())
  assert_eq(out.batch.records.length(), 0)
  assert_eq(out.report.input_count, 0U)
  assert_eq(out.report.kept_count, 0U)
  assert_eq(out.report.dropped_count, 0U)
  assert_eq(out.report.clamped_count, 0U)
  assert_eq(out.report.decisions.length(), 0)
  assert_eq(out.report.algorithm_id, "dan_any.plugin.timeline")
}

///|
test "非法区间配置返回 Err" {
  let batch = { ..empty_batch(), records: [mk_record("a", 1000U)] }
  let global_bad : @v3.TimelineConfig = {
    ..Default::default(),
    clip_start_ms: Some(3000U),
    clip_end_ms: Some(2000U),
  }
  match apply_timeline(batch, global_bad) {
    Ok(_) => abort("expected invalid global clip")
    Err(message) => assert_eq(message, "INVALID_TIMELINE_CONFIG")
  }
  let segment_bad : @v3.TimelineConfig = {
    ..Default::default(),
    segments: [
      { clip_start_ms: 2000U, clip_end_ms: Some(1000U), offset_ms: 0L, scale_ratio: None },
    ],
  }
  match apply_timeline(batch, segment_bad) {
    Ok(_) => abort("expected invalid segment clip")
    Err(message) => assert_eq(message, "INVALID_TIMELINE_CONFIG")
  }
}
