///|
fn parity_batch() -> @v3.DanmakuBundle {
  let records : Array[@v3.DanmakuRecord] = []
  for i in 0..<5 {
    let danmaku : @v3.Danmaku = {
      time: Some({ position_ms: (i * 1200).reinterpret_as_uint(), duration_ms: None }),
      author: Some({ id: Some({ domain: "d", id: "u\{i}" }) }),
      classification: Some({ tags: [@v3.Tag::TAG_SUBTITLE] }),
      appearance: Some({
        placement: @v3.Placement::PLACEMENT_SCROLL_RTL,
        font: Some({ size_px: Some(25U), color_argb: Some(0xFFFFFFFFU), opacity: Some(100U), bold: Some(false), gradient: None }),
      }),
      content: Some({ body: @v3.DanmakuContent_Body::Text("文本\{i}") }),
      send_time: Some({ seconds: 1764400000L + i.to_int64(), nanos: 0 }),
    }
    records.push({ id: "r\{i}", data: Some(danmaku), content_digest: None })
  }
  {
    records,
    origins: [],
    origin_links: [],
    attachments: [],
    header: None,
    preservation: None,
    weight_signals: [],
    relations: [],
    merge_groups: [],
    dedupe_report: None,
    origin_metas: [],
  }
}

///|
test "分片会话：budget 1/7/1000 与单次导出逐字节一致" {
  let batch = parity_batch()
  let one_shot = @adapter_api.DanmakuTransformer::export_bytes(MaiduiduiJsonTransformer::new(), batch)
  for budget in [1, 7, 1000] {
    let session = MaiduiduiJsonExportSession::new(MaiduiduiJsonTransformer::new(), batch)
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
    if budget == 1 {
      assert_true(steps > 1)
    }
    assert_eq(out, one_shot)
  }
}
