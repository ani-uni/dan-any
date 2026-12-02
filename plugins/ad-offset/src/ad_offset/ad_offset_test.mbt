// ad-offset 测试：renren 前置广告补偿 + 负时间丢弃 + 关联清理。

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
fn empty_batch() -> @v3.ImportBatch {
  { records: [], origins: [], origin_links: [], attachments: [], preservation: None, weight_signals: [], relations: [], merge_groups: [], dedupe_report: None }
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
