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
  { records: [], origins: [], origin_links: [], attachments: [], preservation: None, weight_signals: [], relations: [], merge_groups: [], dedupe_report: None, header: None }
}

///|
test "apply_ad_offset：负时间丢弃，其余前移，报告完整" {
  let batch = { ..empty_batch(), records: [mk_record("a", 1000U), mk_record("b", 5000U)] }
  let out = apply_ad_offset(batch, "renren", 2000U, fn(_) { true })
  assert_eq(out.batch.records.length(), 1)
  assert_eq(out.batch.records[0].id, "b")
  guard! out.batch.records[0].data is Some(d)
  assert_eq(d.time.unwrap().position_ms, 3000U)
  assert_eq(out.report.platform, "renren")
  assert_eq(out.report.ad_duration_ms, 2000U)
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
    id: "o1", platform: "renren", format: "renren.json",
    source_media: None, source_danmaku: None, source_author: None,
    adapter_id: "dan_any.adapter.renren-json", adapter_version: "0.1.0",
    fidelity: None, imported_at_ms: None, extensions: [],
  }
  let origin2 : @v3.OriginRecord = {
    id: "o2", platform: "bili", format: "bili.xml",
    source_media: None, source_danmaku: None, source_author: None,
    adapter_id: "dan_any.adapter.bili-xml", adapter_version: "0.1.0",
    fidelity: None, imported_at_ms: None, extensions: [],
  }
  let link : @v3.OriginLink = {
    record_id: "b",
    origins: [{ origin_id: "o2", locator: None, raw: None }],
  }
  let batch2 = { ..batch, origins: [origin, origin2], origin_links: [link] }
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
  let config : @v3.AdOffsetConfig = { platform: "renren", ad_duration_ms: 2000U, apply_platforms: [""] }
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
