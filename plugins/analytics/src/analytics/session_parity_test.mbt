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
