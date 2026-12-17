///|
fn detaolu_parity_batch() -> @v3.DanmakuBundle {
  let records : Array[@v3.DanmakuRecord] = []
  for i in 0..<60 {
    let text = "重复文本\{i % 5}"
    let danmaku : @v3.Danmaku = {
      time: Some({ position_ms: (i * 300).reinterpret_as_uint(), duration_ms: None }),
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
  }
}

///|
/// 分片会话与批量实现必须一致（batch 与 report 逐字节相同）。
test "detaolu 会话：budget 1/7/1000 与批量 run 一致" {
  let batch = detaolu_parity_batch()
  let buf : @buffer.Buffer = Buffer()
  batch.write(buf)
  let batch_bytes = buf.to_bytes()
  let req : @v3.PluginRequest = {
    ..Default::default(),
    plugin_id: "dan_any.plugin.detaolu",
    method_: "run",
    payload: batch_bytes,
    created_at_ms: 1764400000000UL,
  }
  let baseline = run_plugin(req)
  for budget in [1, 7, 1000] {
    let session = DetaoluPluginSession::new(req)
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
    assert_eq(decoded.output_bundle, baseline.output_bundle)
    assert_eq(decoded.report, baseline.report)
  }
}

///|
/// similar 的分片会话与批量实现一致。
test "detaolu 会话：similar budget 1/7 与批量一致" {
  let batch = detaolu_parity_batch()
  let buf : @buffer.Buffer = Buffer()
  batch.write(buf)
  let req : @v3.PluginRequest = {
    ..Default::default(),
    plugin_id: "dan_any.plugin.detaolu",
    method_: "similar",
    payload: buf.to_bytes(),
    created_at_ms: 1764400000000UL,
  }
  let baseline = run_plugin(req)
  for budget in [1, 7] {
    let session = DetaoluPluginSession::new(req)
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
    assert_eq(decoded.output_bundle, baseline.output_bundle)
  }
}
