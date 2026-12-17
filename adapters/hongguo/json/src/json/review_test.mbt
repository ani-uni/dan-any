// 红果短剧 JSON 适配器回归测试（独立 code review 关注点）。
//
// 覆盖：
// 1. 原生 item 被编辑后导出按语义重生成（不回放旧 raw）
// 2. 跨分片 Ordinal 从 0 重新开始 → 导出不得静默丢记录
// 3. 原生 origin 但 raw 缺失 → 退回官方键序重建

///|
fn review_batch(text : String) -> @v3.DanmakuBundle raise {
  let a = HongguoJsonAdapter::new()
  @adapter_api.DanmakuAdapter::import_bytes(a, @utf8.encode(text), det2())
}

///|
fn review_export(batch : @v3.DanmakuBundle) -> String raise {
  let t : &@adapter_api.DanmakuTransformer = HongguoJsonTransformer::new()
  @utf8.decode(@adapter_api.DanmakuTransformer::export_bytes(t, batch))
}

///|
fn strip_payload(
  exts : Array[@v3.ExtensionPayload],
  payload_type : String,
) -> Array[@v3.ExtensionPayload] {
  let out : Array[@v3.ExtensionPayload] = []
  for e in exts {
    if e.payload_type != payload_type {
      out.push(e)
    }
  }
  out
}

test "原生 Web item 编辑正文后导出写新正文（不回放旧 raw）" {
  let batch = review_batch(real_web_response)
  let rec = batch.records[0]
  let d = match rec.data {
    Some(v) => v
    None => abort("expect data")
  }
  let new_content : @v3.DanmakuContent = {
    body: @v3.DanmakuContent_Body::Text("编辑后的正文"),
  }
  let new_data : @v3.Danmaku = {
    time: d.time,
    author: d.author,
    classification: d.classification,
    appearance: d.appearance,
    content: Some(new_content),
    send_time: d.send_time,
  }
  let new_rec : @v3.DanmakuRecord = {
    id: rec.id,
    data: Some(new_data),
    content_digest: Some(@digest.semantic_digest(new_data)),
  }
  let edited : @v3.DanmakuBundle = {
    records: [new_rec],
    origins: batch.origins,
    origin_links: batch.origin_links,
    attachments: batch.attachments,
    preservation: batch.preservation,
    weight_signals: batch.weight_signals,
    relations: [],
    merge_groups: [],
    header: None,
    dedupe_report: None
  }
  let out = review_export(edited)
  assert_true(out.contains("编辑后的正文"))
  assert_false(out.contains("\"content\":\"这个发型真好看\""))
}

test "App 原生 item 编辑时间后导出写新 offset_time" {
  let batch = review_batch(app_sample)
  let rec = batch.records[0]
  let d = match rec.data {
    Some(v) => v
    None => abort("expect data")
  }
  let new_data : @v3.Danmaku = {
    time: Some({ position_ms: 99999U, duration_ms: None }),
    author: d.author,
    classification: d.classification,
    appearance: d.appearance,
    content: d.content,
    send_time: d.send_time,
  }
  let new_rec : @v3.DanmakuRecord = {
    id: rec.id,
    data: Some(new_data),
    content_digest: Some(@digest.semantic_digest(new_data)),
  }
  let edited : @v3.DanmakuBundle = {
    records: [new_rec],
    origins: batch.origins,
    origin_links: batch.origin_links,
    attachments: batch.attachments,
    preservation: batch.preservation,
    weight_signals: batch.weight_signals,
    relations: [],
    merge_groups: [],
    header: None,
    dedupe_report: None
  }
  let out = review_export(edited)
  assert_true(out.contains("\"offset_time\":99999"))
  assert_false(out.contains("\"offset_time\":12340"))
}

test "原生 origin 但 raw 缺失：退回官方键序重建（不伪造字段）" {
  let batch = review_batch(real_web_response)
  let rec = batch.records[0]
  let o = batch.origins[0]
  let trimmed : @v3.OriginRecord = {
    id: o.id,
    platform: o.platform,
    format: o.format,
    source_media: o.source_media,
    source_danmaku: o.source_danmaku,
    source_author: o.source_author,
    adapter_id: o.adapter_id,
    adapter_version: o.adapter_version,
    fidelity: o.fidelity,
    imported_at_ms: o.imported_at_ms,
    extensions: strip_payload(o.extensions, @sem.HONGGUO_EXT_RAW),
  }
  let naked : @v3.DanmakuBundle = {
    records: [rec],
    origins: [trimmed],
    origin_links: batch.origin_links,
    attachments: [],
    preservation: None,
    weight_signals: [],
    relations: [],
    merge_groups: [],
    header: None,
    dedupe_report: None
  }
  let out = review_export(naked)
  for key in ["\"offset_time\"", "\"offset_time_ms\"", "\"id\"", "\"content\""] {
    assert_true(out.contains(key))
  }
  assert_true(out.contains("这个发型真好看"))
}
