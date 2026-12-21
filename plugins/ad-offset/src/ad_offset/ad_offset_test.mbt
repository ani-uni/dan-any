// ad-offset 测试：renren 前置广告补偿 + 负时间丢弃 + 关联清理。

///|
fn[T : @lib.Write] to_bytes(msg : T) -> Bytes {
  let buf : @buffer.Buffer = Buffer()
  ignore(try { msg.write(buf); Ok(()) } catch { e => Err(e) })
  buf.to_bytes()
}

///|
fn mk_record(id : String, pos : UInt) -> @v3.DanmakuRecord {
  let data : @v3.Danmaku = {
    time: Some({ position_ms: pos, duration_ms: None }),
    author: None,
    classification: None,
    appearance: None,
    content: Some({ body: @v3.DanmakuContent_Body::Text("t") }),
    send_time: None,
  }
  { id, data: Some(data), content_digest: None }
}

///|
fn empty_batch() -> @v3.DanmakuBundle {
  { records: [], origins: [], origin_links: [], attachments: [], preservation: None, weight_signals: [], relations: [], merge_groups: [], dedupe_report: None, header: None, origin_metas: [] }
}

///|
test "apply_ad_offset：负时间丢弃，其余前移，报告完整" {
  let batch = { ..empty_batch(), records: [mk_record("a", 1000U), mk_record("b", 5000U)] }
  let out = apply_ad_offset(batch, "renren", 2000U, fn(_) { true })
  assert_eq(out.batch.records.length(), 1)
  assert_eq(out.batch.records[0].id, "b")
  guard! out.batch.records[0].data is Some(d)
  assert_eq(d.time.unwrap().position_ms, 3000U)
  assert_eq(out.report.input_count, 2U)
  assert_eq(out.report.kept_count, 1U)
  assert_eq(out.report.dropped_count, 1U)
  assert_eq(out.report.decisions[0].decision, @v3.AdOffsetDecision_Decision::DROPPED)
  assert_eq(out.report.decisions[1].decision, @v3.AdOffsetDecision_Decision::KEPT)
}

///|
test "apply_ad_offset：只处理指定平台，其它平台记录不动" {
  let batch = { ..empty_batch(), records: [mk_record("a", 1000U), mk_record("b", 5000U)] }
  let origin : @v3.OriginRecord = {
    id: "o1", meta_index: 0U,
    source_danmaku: None, source_author: None,
    fidelity: None, imported_at_ms: None, extensions: [], platform_id: "",
  }
  let origin2 : @v3.OriginRecord = {
    id: "o2", meta_index: 1U,
    source_danmaku: None, source_author: None,
    fidelity: None, imported_at_ms: None, extensions: [], platform_id: "",
  }
  let link : @v3.OriginLink = {
    record_id: "b",
    origins: [{ origin_id: "o2", locator: None, raw: None }],
  }
  let batch2 = {
    ..batch,
    origins: [origin, origin2],
    origin_links: [link],
    origin_metas: [
      { platform: "renren", format: "renren.json", source_media: None, adapter_id: "dan_any.adapter.renren-json", adapter_version: "0.1.0", default_fidelity: None, extensions: [] },
      { platform: "bili", format: "bili.xml", source_media: None, adapter_id: "dan_any.adapter.bili-xml", adapter_version: "0.1.0", default_fidelity: None, extensions: [] },
    ],
  }
  let out = apply_ad_offset_for_platform(batch2, "renren", 2000U)
  assert_eq(out.batch.records.length(), 2)
  // b 归属 bili，不受 renren 补偿；a 无来源映射，按默认 platform="" 也不处理
  guard! out.batch.records[1].data is Some(d)
  assert_eq(d.time.unwrap().position_ms, 5000U)
}

///|
test "plugin_manifest：声明 apply 的精确类型与能力" {
  let manifest = plugin_manifest()
  assert_eq(manifest.plugin_id, "dan_any.plugin.ad-offset")
  assert_eq(manifest.version, "0.1.0")
  assert_eq(manifest.methods.length(), 1)
  let spec = manifest.methods[0]
  assert_eq(spec.name, "apply")
  assert_eq(spec.input_type, "dan_any.v3.DanmakuBundle")
  assert_eq(spec.config_type, "dan_any.v3.AdOffsetConfig")
  assert_eq(spec.report_type, "dan_any.v3.AdOffsetReport")
  assert_eq(spec.returns_bundle, true)
  assert_eq(spec.resumable, false)
}

///|
test "run_plugin：错误 plugin_id 返回 UNKNOWN_PLUGIN" {
  let req : @v3.PluginRequest = {
    ..Default::default(),
    plugin_id: "wrong-plugin",
    method_: "apply",
    payload: empty_batch() |> to_bytes,
  }
  let resp = run_plugin(req)
  assert_eq(resp.status, @v3.PluginStatus::PLUGIN_STATUS_UNKNOWN_PLUGIN)
  assert_eq(resp.output_bundle, Bytes::make(0, b'\x00'))
}

///|
test "run_plugin / PluginResponse 往返：apply 产出 bundle 与 report" {
  let batch = { ..empty_batch(), records: [mk_record("a", 1000U), mk_record("b", 5000U)] }
  let config : @v3.AdOffsetConfig = { ..Default::default(), offset_ms: Some(-2000L), apply_platforms: [""] }
  let req : @v3.PluginRequest = {
    ..Default::default(),
    plugin_id: "dan_any.plugin.ad-offset",
    method_: "apply",
    payload: batch |> to_bytes,
    config: config |> to_bytes,
  }
  let resp = run_plugin(req)
  assert_eq(resp.status, @v3.PluginStatus::PLUGIN_STATUS_OK)
  let out = @v3.DanmakuBundle::read(@lib.BytesReader::from_bytes(resp.output_bundle))
  assert_eq(out.records.length(), 1)
  assert_eq(out.records[0].id, "b")
  let report = @v3.AdOffsetReport::read(@lib.BytesReader::from_bytes(resp.report))
  assert_eq(report.dropped_count, 1U)
  // PluginRequest / PluginResponse protobuf 编解码往返。
  let req2 = @v3.PluginRequest::read(@lib.BytesReader::from_bytes(req |> to_bytes))
  assert_eq(req2.plugin_id, req.plugin_id)
  assert_eq(req2.method_, req.method_)
  assert_eq(req2.payload, req.payload)
  let resp2 = @v3.PluginResponse::read(@lib.BytesReader::from_bytes(resp |> to_bytes))
  assert_eq(resp2.status, resp.status)
  assert_eq(resp2.output_bundle, resp.output_bundle)
  assert_eq(resp2.report, resp.report)
}

///|
fn timeline_config() -> @v3.AdOffsetConfig {
  @v3.AdOffsetConfig::{ ..Default::default() }
}

///|
test "apply_timeline_transform：正偏移整体后移并重算 digest" {
  let batch = { ..empty_batch(), records: [mk_record("a", 1000U), mk_record("b", 2500U)] }
  let config = timeline_config()
  config.offset_ms = Some(500L)
  let out = apply_timeline_transform(batch, config)
  assert_eq(out.batch.records.length(), 2)
  guard! out.batch.records[0].data is Some(d0)
  assert_eq(d0.time.unwrap().position_ms, 1500U)
  assert_true(out.batch.records[0].content_digest is Some(_))
  guard! out.batch.records[1].data is Some(d1)
  assert_eq(d1.time.unwrap().position_ms, 3000U)
  assert_eq(out.report.kept_count, 2U)
  assert_eq(out.report.dropped_count, 0U)
  assert_eq(out.report.decisions[0].decision, @v3.AdOffsetDecision_Decision::KEPT)
  assert_eq(out.report.decisions[0].adjusted_position_ms, Some(1500U))
}

///|
test "apply_timeline_transform：负偏移回退，负位置丢弃并清理关联" {
  let link_a : @v3.OriginLink = { record_id: "a", origins: [] }
  let link_b : @v3.OriginLink = { record_id: "b", origins: [] }
  let sig_a : @v3.WeightSignal = {
    target_record_id: "a", value: 0.5, algorithm_id: "x", algorithm_version: "1", computed_at_ms: None,
  }
  let sig_b : @v3.WeightSignal = {
    target_record_id: "b", value: 0.5, algorithm_id: "x", algorithm_version: "1", computed_at_ms: None,
  }
  let rel_ab : @v3.DanmakuRelation = {
    source_id: "a", target_id: "b", kind: @v3.RELATION_DERIVED,
    algorithm_id: None, algorithm_version: None, confidence: None, created_at_ms: None,
  }
  let rel_ax : @v3.DanmakuRelation = {
    source_id: "a", target_id: "c", kind: @v3.RELATION_DERIVED,
    algorithm_id: None, algorithm_version: None, confidence: None, created_at_ms: None,
  }
  let group_a : @v3.MergeGroup = {
    merged_record_id: "a", member_ids: ["a", "b"], senders: [],
    member_count: 2U, duration_ms: 0U, algorithm_id: "x", algorithm_version: "1",
  }
  let group_b : @v3.MergeGroup = {
    merged_record_id: "b", member_ids: ["b"], senders: [],
    member_count: 1U, duration_ms: 0U, algorithm_id: "x", algorithm_version: "1",
  }
  let batch : @v3.DanmakuBundle = {
    ..empty_batch(),
    records: [mk_record("a", 1000U), mk_record("b", 500U)],
    origin_links: [link_a, link_b],
    weight_signals: [sig_a, sig_b],
    relations: [rel_ab, rel_ax],
    merge_groups: [group_a, group_b],
  }
  let config = timeline_config()
  config.offset_ms = Some(-800L)
  let out = apply_timeline_transform(batch, config)
  assert_eq(out.batch.records.length(), 1)
  assert_eq(out.batch.records[0].id, "a")
  guard! out.batch.records[0].data is Some(da)
  assert_eq(da.time.unwrap().position_ms, 200U)
  assert_eq(out.report.kept_count, 1U)
  assert_eq(out.report.dropped_count, 1U)
  assert_eq(out.report.decisions[1].decision, @v3.AdOffsetDecision_Decision::DROPPED)
  assert_eq(out.report.decisions[1].adjusted_position_ms, None)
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
test "apply_timeline_transform：scale_ratio 缩放（0.5 / 1.2）并四舍五入" {
  let batch = { ..empty_batch(), records: [mk_record("a", 333U), mk_record("b", 2500U)] }
  let c1 = timeline_config()
  c1.scale_ratio = Some(0.5)
  let out1 = apply_timeline_transform(batch, c1)
  guard! out1.batch.records[0].data is Some(d0)
  assert_eq(d0.time.unwrap().position_ms, 167U)
  guard! out1.batch.records[1].data is Some(d1)
  assert_eq(d1.time.unwrap().position_ms, 1250U)
  let c2 = timeline_config()
  c2.scale_ratio = Some(1.2)
  let out2 = apply_timeline_transform(batch, c2)
  guard! out2.batch.records[0].data is Some(d2)
  assert_eq(d2.time.unwrap().position_ms, 400U)
  guard! out2.batch.records[1].data is Some(d3)
  assert_eq(d3.time.unwrap().position_ms, 3000U)
}

///|
test "apply_timeline_transform：source_duration_ms / target_duration_ms 推导倍率" {
  let batch = { ..empty_batch(), records: [mk_record("a", 1000U), mk_record("b", 2500U)] }
  let config = timeline_config()
  config.source_duration_ms = Some(10000UL)
  config.target_duration_ms = Some(5000UL)
  let out = apply_timeline_transform(batch, config)
  guard! out.batch.records[0].data is Some(d0)
  assert_eq(d0.time.unwrap().position_ms, 500U)
  guard! out.batch.records[1].data is Some(d1)
  assert_eq(d1.time.unwrap().position_ms, 1250U)
  // 非法 scale_ratio 回退到时长比例。
  let c2 = timeline_config()
  c2.scale_ratio = Some(-1.0)
  c2.source_duration_ms = Some(2000UL)
  c2.target_duration_ms = Some(3000UL)
  let out2 = apply_timeline_transform({ ..batch, records: [mk_record("x", 1000U)] }, c2)
  guard! out2.batch.records[0].data is Some(d2)
  assert_eq(d2.time.unwrap().position_ms, 1500U)
}

///|
test "apply_timeline_transform：缩放与偏移组合" {
  let batch = { ..empty_batch(), records: [mk_record("a", 1000U), mk_record("b", 500U)] }
  let config = timeline_config()
  config.scale_ratio = Some(2.0)
  config.offset_ms = Some(-1500L)
  let out = apply_timeline_transform(batch, config)
  assert_eq(out.batch.records.length(), 1)
  guard! out.batch.records[0].data is Some(d0)
  assert_eq(d0.time.unwrap().position_ms, 500U)
  assert_eq(out.report.dropped_count, 1U)
}

///|
test "apply_timeline_transform：平台过滤与超上限夹取" {
  let origin_renren : @v3.OriginRecord = {
    id: "o1", meta_index: 0U,
    source_danmaku: None, source_author: None,
    fidelity: None, imported_at_ms: None, extensions: [], platform_id: "",
  }
  let origin_bili : @v3.OriginRecord = {
    id: "o2", meta_index: 1U,
    source_danmaku: None, source_author: None,
    fidelity: None, imported_at_ms: None, extensions: [], platform_id: "",
  }
  let batch : @v3.DanmakuBundle = {
    ..empty_batch(),
    records: [mk_record("a", 1000U), mk_record("b", 1000U)],
    origins: [origin_renren, origin_bili],
    origin_metas: [
      { platform: "renren", format: "renren.json", source_media: None, adapter_id: "", adapter_version: "", default_fidelity: None, extensions: [] },
      { platform: "bili", format: "bili.xml", source_media: None, adapter_id: "", adapter_version: "", default_fidelity: None, extensions: [] },
    ],
    origin_links: [
      { record_id: "a", origins: [{ origin_id: "o1", locator: None, raw: None }] },
      { record_id: "b", origins: [{ origin_id: "o2", locator: None, raw: None }] },
    ],
  }
  let config = timeline_config()
  config.apply_platforms = ["renren"]
  config.offset_ms = Some(1000000000000L)
  let out = apply_timeline_transform(batch, config)
  guard! out.batch.records[0].data is Some(da)
  assert_eq(da.time.unwrap().position_ms, 4294967295U)
  guard! out.batch.records[1].data is Some(db)
  assert_eq(db.time.unwrap().position_ms, 1000U)
  assert_eq(out.report.kept_count, 1U)
  assert_eq(out.report.decisions.length(), 1)
}

///|
test "apply_timeline_transform：负 offset_ms 前移并丢弃负时间" {
  let batch = { ..empty_batch(), records: [mk_record("a", 1000U), mk_record("b", 5000U)] }
  let config = timeline_config()
  config.offset_ms = Some(-2000L)
  let out = apply_timeline_transform(batch, config)
  assert_eq(out.batch.records.length(), 1)
  guard! out.batch.records[0].data is Some(d)
  assert_eq(d.time.unwrap().position_ms, 3000U)
  assert_eq(out.report.dropped_count, 1U)
}

///|
test "run_plugin：时间轴缩放与偏移经 protobuf 往返生效" {
  let batch = { ..empty_batch(), records: [mk_record("a", 1000U)] }
  let config = timeline_config()
  config.scale_ratio = Some(2.0)
  config.offset_ms = Some(250L)
  config.apply_platforms = [""]
  let req : @v3.PluginRequest = {
    ..Default::default(),
    plugin_id: "dan_any.plugin.ad-offset",
    method_: "apply",
    payload: batch |> to_bytes,
    config: config |> to_bytes,
  }
  let resp = run_plugin(req)
  assert_eq(resp.status, @v3.PluginStatus::PLUGIN_STATUS_OK)
  let out = @v3.DanmakuBundle::read(@lib.BytesReader::from_bytes(resp.output_bundle))
  assert_eq(out.records.length(), 1)
  guard! out.records[0].data is Some(d)
  assert_eq(d.time.unwrap().position_ms, 2250U)
}

///|
test "apply_ad_offset：空批次与恰好等于广告时长边界" {
  let empty_out = apply_ad_offset(empty_batch(), "renren", 2000U, fn(_) { true })
  assert_eq(empty_out.batch.records.length(), 0)
  assert_eq(empty_out.report.input_count, 0U)
  assert_eq(empty_out.report.kept_count, 0U)
  assert_eq(empty_out.report.dropped_count, 0U)

  let batch = {
    ..empty_batch(),
    records: [mk_record("drop", 1999U), mk_record("edge", 2000U), mk_record("max", 4294967295U)],
  }
  let out = apply_ad_offset(batch, "renren", 2000U, fn(_) { true })
  assert_eq(out.batch.records.length(), 2)
  assert_eq(out.batch.records[0].id, "edge")
  guard! out.batch.records[0].data is Some(d0)
  assert_eq(d0.time.unwrap().position_ms, 0U)
  assert_eq(out.batch.records[1].id, "max")
  guard! out.batch.records[1].data is Some(d1)
  assert_eq(d1.time.unwrap().position_ms, 4294965295U)
  assert_eq(out.report.kept_count, 2U)
  assert_eq(out.report.dropped_count, 1U)
}

///|
test "apply_timeline_transform / run_plugin：极值 offset 与 2^63 缩放边界不回绕" {
  // 空批次经 run_plugin
  let empty_resp = run_plugin({
    ..Default::default(),
    plugin_id: "dan_any.plugin.ad-offset",
    method_: "apply",
    payload: empty_batch() |> to_bytes,
  })
  assert_eq(empty_resp.status, @v3.PluginStatus::PLUGIN_STATUS_OK)
  let empty_report = @v3.AdOffsetReport::read(@lib.BytesReader::from_bytes(empty_resp.report))
  assert_eq(empty_report.input_count, 0U)

  // Int64::MAX 正偏移不能回绕为负而误删，应饱和为 UInt32::MAX
  let batch = { ..empty_batch(), records: [mk_record("a", 1000U)] }
  let c_max = timeline_config()
  c_max.offset_ms = Some(9223372036854775807L)
  let resp_max = run_plugin({
    ..Default::default(),
    plugin_id: "dan_any.plugin.ad-offset",
    method_: "apply",
    payload: batch |> to_bytes,
    config: c_max |> to_bytes,
  })
  assert_eq(resp_max.status, @v3.PluginStatus::PLUGIN_STATUS_OK)
  let out_max = @v3.DanmakuBundle::read(@lib.BytesReader::from_bytes(resp_max.output_bundle))
  assert_eq(out_max.records.length(), 1)
  guard! out_max.records[0].data is Some(d_max)
  assert_eq(d_max.time.unwrap().position_ms, 4294967295U)

  // Int64::MIN 负偏移安全丢弃
  let c_min = timeline_config()
  c_min.offset_ms = Some(-9223372036854775808L)
  let out_min = apply_timeline_transform(batch, c_min)
  assert_eq(out_min.batch.records.length(), 0)
  assert_eq(out_min.report.dropped_count, 1U)

  // scaled_f == 2^63 与 offset_ms == Int64::MIN + 1 必须精确得 1U（不能因 Double 精度丢失成 0U）
  let one = { ..empty_batch(), records: [mk_record("p", 1U)] }
  let c_2p63_plus1 = timeline_config()
  c_2p63_plus1.scale_ratio = Some(9223372036854775808.0)
  c_2p63_plus1.offset_ms = Some(-9223372036854775807L)
  let out_plus1 = apply_timeline_transform(one, c_2p63_plus1)
  assert_eq(out_plus1.batch.records.length(), 1)
  guard! out_plus1.batch.records[0].data is Some(d_p1)
  assert_eq(d_p1.time.unwrap().position_ms, 1U)

  // scaled_f == 2^63 与 offset_ms == Int64::MIN 精确得 0U
  let c_2p63_min = timeline_config()
  c_2p63_min.scale_ratio = Some(9223372036854775808.0)
  c_2p63_min.offset_ms = Some(-9223372036854775808L)
  let out_zero = apply_timeline_transform(one, c_2p63_min)
  assert_eq(out_zero.batch.records.length(), 1)
  guard! out_zero.batch.records[0].data is Some(d_z)
  assert_eq(d_z.time.unwrap().position_ms, 0U)

  // scaled_f >= 2^63 + 2^32 且 offset_ms == Int64::MIN 饱和为 4294967295U
  let c_2p63_sat = timeline_config()
  c_2p63_sat.scale_ratio = Some(9223372041149743104.0)
  c_2p63_sat.offset_ms = Some(-9223372036854775808L)
  let out_sat = apply_timeline_transform(one, c_2p63_sat)
  assert_eq(out_sat.batch.records.length(), 1)
  guard! out_sat.batch.records[0].data is Some(d_sat)
  assert_eq(d_sat.time.unwrap().position_ms, 4294967295U)
}
