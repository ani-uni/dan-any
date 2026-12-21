///|
fn parity_batch() -> @v3.DanmakuBundle {
  let records : Array[@v3.DanmakuRecord] = []
  for i in 0..<40 {
    let text = "文本\{i % 7}"
    let danmaku : @v3.Danmaku = {
      time: Some({ position_ms: (i * 1500).reinterpret_as_uint(), duration_ms: None }),
      author: None,
      classification: None,
      appearance: None,
      content: Some({ body: @v3.DanmakuContent_Body::Text(text) }),
      send_time: None,
    }
    records.push({ id: "r\{i}", data: Some(danmaku), content_digest: None })
  }
  {
    records,
    origins: [],
    origin_links: [],
    attachments: [],
    preservation: None,
    weight_signals: [],
    relations: [],
    merge_groups: [],
    dedupe_report: None, header: None,
    origin_metas: [],
  }
}

///|
/// auto 粒度必须让 batch / 分片 session / 流式累加器得到同一份报告。
test "heatmap：granularity=0 自动粒度三路径一致" {
  let batch = parity_batch()
  let config : @v3.HeatmapConfig = { ..Default::default(), granularity_ms: Some(0U) }
  let baseline = match compute_heatmap(batch, config) {
    Ok(v) => v
    Err(e) => abort("批量 heatmap 失败: \{e}")
  }
  // 分片 session：不同 budget 边界。
  let run = match HeatmapRun::new(batch, config) {
    Ok(v) => v
    Err(e) => abort("HeatmapRun 创建失败: \{e}")
  }
  let mut session_report : @v3.HeatmapReport? = None
  let mut steps = 0
  while steps < 1000 && session_report is None {
    steps += 1
    match run.step(7) {
      Ok(Some(report)) => session_report = Some(report)
      Ok(None) => ()
      Err(e) => abort("HeatmapRun 失败: \{e}")
    }
  }
  let session_report = match session_report {
    Some(v) => v
    None => abort("HeatmapRun 未完成")
  }
  // 流式累加器：流式路径要求调用方给 duration。
  let stream = match HeatmapStream::new(0U, baseline.video_duration_ms, 1000000U) {
    Ok(v) => v
    Err(e) => abort("HeatmapStream 创建失败: \{e}")
  }
  for record in batch.records {
    stream.consume(record)
  }
  let stream_report = stream.finish()
  assert_eq(baseline.granularity_ms, session_report.granularity_ms)
  assert_eq(baseline.granularity_ms, stream_report.granularity_ms)
  assert_eq(baseline, session_report)
  assert_eq(baseline, stream_report)
}

test "插件会话：heatmap/content_stats/field_stats/daily 与批量实现逐字节一致" {
  let batch = parity_batch()
  let buf : @buffer.Buffer = Buffer()
  batch.write(buf)
  let batch_bytes = buf.to_bytes()
  for meth in ["heatmap", "find_peak", "content_stats", "field_stats", "daily_heatmap"] {
    let req : @v3.PluginRequest = {
      ..Default::default(),
      plugin_id: "dan_any.plugin.analytics",
      method_: meth,
      payload: batch_bytes,
    }
    let baseline = run_plugin(req)
    for budget in [1, 7, 1000] {
      let session = AnalyticsPluginSession::new(req)
      let mut out : Bytes = Bytes::make(0, b'\x00')
      let mut steps = 0
      while steps < 1000 {
        steps += 1
        match session.step(budget) {
          @adapter_api.ExportStep::Running(_, _) => ()
          @adapter_api.ExportStep::Done(bytes) => {
            out = bytes
            break
          }
        }
      }
      let decoded = @v3.PluginResponse::read(@lib.BytesReader::from_bytes(out))
      assert_eq(decoded.status, baseline.status)
      assert_eq(decoded.report, baseline.report)
    }
  }
}

///|
test "heatmap：UInt32 最大时间自动分桶与超 Int32 桶数上限防溢出" {
  let batch = batch_of([record_at("a", 0U), record_at("b", 4294967295U)])
  let auto_cfg : @v3.HeatmapConfig = { ..Default::default(), granularity_ms: Some(0U) }
  let report = heatmap_of(batch, auto_cfg)
  assert_true(report.granularity_ms > 0U)
  assert_eq(report.counted_count, 2U)
  assert_true(report.points.length() > 1)
  assert_eq(report.points[0].time_ms, 0U)
  assert_eq(report.points[0].count, 1U)
  let last = report.points[report.points.length() - 1]
  assert_eq(last.count, 1U)
  assert_true(last.time_ms <= 4294967295U)
  assert_true(last.time_ms > report.points[report.points.length() - 2].time_ms)

  // max_buckets 超过 Int32::MAX 时，3_000_000_001 个桶必须拒绝为 TOO_MANY_BUCKETS 而非数组长度回绕
  let huge_cfg : @v3.HeatmapConfig = {
    ..Default::default(),
    granularity_ms: Some(1U),
    video_duration_ms: Some(3000000000U),
    max_buckets: Some(4294967295U),
  }
  assert_eq(heatmap_error(batch, huge_cfg), "TOO_MANY_BUCKETS")
  assert_true(HeatmapStream::new(1U, 3000000000U, 4294967295U) is Err("TOO_MANY_BUCKETS"))
}

///|
test "ContentStatsStream：top_n >= 2^31 不回绕为负数" {
  let stream = ContentStatsStream::new(4294967295U, 1U)
  stream.consume(record_text("r1", "a"))
  stream.consume(record_text("r2", "b"))
  stream.consume(record_text("r3", "a"))
  let report = stream.finish()
  assert_eq(report.items.length(), 2)
  assert_eq(report.items[0].text, "a")
  assert_eq(report.items[0].count, 2U)
  assert_eq(report.items[1].text, "b")
}

///|
test "插件会话：cursor > 0 且 budget = Int32::MAX 不溢出卡死，空批次入口正常" {
  let batch = parity_batch()
  let buf : @buffer.Buffer = Buffer()
  batch.write(buf)
  let batch_bytes = buf.to_bytes()
  for meth in ["heatmap", "content_stats", "field_stats", "daily_heatmap"] {
    let req : @v3.PluginRequest = {
      ..Default::default(),
      plugin_id: "dan_any.plugin.analytics",
      method_: meth,
      payload: batch_bytes,
    }
    let baseline = run_plugin(req)
    let session = AnalyticsPluginSession::new(req)
    // 先推进一步使 cursor = 1，再传入 Int32::MAX，验证不会因 cursor + budget 溢出而卡死
    ignore(session.step(1))
    let mut done_bytes : Bytes? = None
    let mut steps = 0
    while steps < 5 && done_bytes is None {
      steps += 1
      match session.step(2147483647) {
        @adapter_api.ExportStep::Running(_, _) => ()
        @adapter_api.ExportStep::Done(bytes) => done_bytes = Some(bytes)
      }
    }
    guard! done_bytes is Some(out)
    let decoded = @v3.PluginResponse::read(@lib.BytesReader::from_bytes(out))
    assert_eq(decoded.status, baseline.status)
    assert_eq(decoded.report, baseline.report)
  }

  // 空批次经 run_plugin 全部方法安全返回 OK
  let empty = batch_of([])
  let empty_buf : @buffer.Buffer = Buffer()
  empty.write(empty_buf)
  let empty_bytes = empty_buf.to_bytes()
  for meth in ["heatmap", "find_peak", "content_stats", "field_stats", "daily_heatmap"] {
    let resp = run_plugin({
      ..Default::default(),
      plugin_id: "dan_any.plugin.analytics",
      method_: meth,
      payload: empty_bytes,
    })
    assert_eq(resp.status, @v3.PluginStatus::PLUGIN_STATUS_OK)
  }
}
