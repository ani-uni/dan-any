///|
fn parity_batch() -> @v3.ImportBatch {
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
    dedupe_report: None,
  }
}

///|
/// 分片会话与批量实现必须逐字节一致（任意 budget 边界都不改变报告）。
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
      batch: batch_bytes,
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
