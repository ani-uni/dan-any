// 红果短剧 JSON 导出转换器测试。

///|
fn det2() -> &@identity.RecordIdProvider {
  @identity.DeterministicRecordIdProvider::new(1700000000000L)
}

///|
fn import2(text : String) -> @v3.DanmakuBundle raise {
  let a = HongguoJsonAdapter::new()
  @adapter_api.DanmakuAdapter::import_bytes(a, @utf8.encode(text), det2())
}

///|
fn texport(batch : @v3.DanmakuBundle) -> String raise {
  let t : &@adapter_api.DanmakuTransformer = HongguoJsonTransformer::new()
  @utf8.decode(@adapter_api.DanmakuTransformer::export_bytes(t, batch))
}

///|
fn texport_policy(batch : @v3.DanmakuBundle, policy : @adapter_api.ExportEmbedPolicy) -> String raise {
  let t = HongguoJsonTransformer::new()
  @utf8.decode(t.export_with_policy(batch, policy))
}

///|
fn has(s : String, needle : String) -> Bool {
  s.contains(needle)
}

test "Web 原生：导出→重导入→导出幂等（结构一致）" {
  let batch = import2(real_web_response)
  let out = texport(batch)
  // Web 一手样本 10 条原文逐字段保留
  assert_true(has(out, "\"id\":\"7710481261032604478\""))
  assert_true(has(out, "\"content\":\"这个发型真好看\""))
  assert_true(has(out, "\"offset_time_ms\":\"945\""))
  assert_true(has(out, "集数挺感人啊[尬笑]"))
  assert_true(has(out, "\"isSuccess\":true"))
  let b2 = import2(out)
  assert_eq(b2.records.length(), 10)
  let out2 = texport(b2)
  assert_eq(out, out2)
}

test "Web 第二页：游标元数据原样回放" {
  let batch = import2(real_web_cursor)
  let out = texport(batch)
  assert_true(has(out, "\"has_more\":false"))
  assert_true(has(out, "\"next_query_time_ms\":\"60000\""))
  assert_true(has(out, "30687"))
}

test "App 原生：数据逐字段保留 + data_list 元素外层键回放" {
  let batch = import2(app_sample)
  let out = texport(batch)
  assert_eq(has(out, "\"code\":0"), true)
  assert_true(has(out, "\"comment_id\":\"8800000000000000001\""))
  assert_true(has(out, "\"offset_time\":12340"))
  assert_true(has(out, "\"danmaku_position_type\":2"))
  assert_true(has(out, "\"create_timestamp\":1794998625"))
  // 非 comment 外层键（若 doc 有）不丢
  let b2 = import2(out)
  assert_eq(b2.records.length(), 4)
}

test "跨格式：无来源记录内嵌 dan_any，重导入无损还原" {
  let source = import2(real_web_response)
  let rec = source.records[0]
  let naked : @v3.DanmakuBundle = {
    records: [rec],
    origins: [],
    origin_links: [],
    attachments: [],
    preservation: None,
    weight_signals: [],
    relations: [],
    merge_groups: [],
    header: None,
    dedupe_report: None,
    origin_metas: [],
  }
  let out = texport(naked)
  assert_true(has(out, "\"dan_any\":\""))
  let b2 = import2(out)
  assert_eq(b2.records.length(), 1)
  assert_eq(b2.records[0].id, rec.id)
  assert_eq(b2.records[0].content_digest, rec.content_digest)
}

test "Lossy 策略：非原生来源写 lossy 标记，重导入被拒绝" {
  let batch = import2(real_web_response)
  let rec = batch.records[0]
  let foreign : @v3.DanmakuBundle = {
    records: [rec],
    origins: [],
    origin_links: [],
    attachments: [],
    preservation: None,
    weight_signals: [],
    relations: [],
    merge_groups: [],
    header: None,
    dedupe_report: None,
    origin_metas: [],
  }
  let out = texport_policy(foreign, @adapter_api.ExportEmbedPolicy::Lossy)
  assert_true(has(out, "\"dan_any\":\"lossy\""))
  // 验证重导入被拒绝
  let r : Result[@v3.DanmakuBundle, Error] = try {
    Ok(import2(out))
  } catch {
    e => Err(e)
  }
  match r {
    Err(@adapter_api.AdapterError::LossyReimportRejected(_)) => ()
    _ => fail("expect LossyReimportRejected")
  }
}

test "编辑 placement：App 原生导出写新值而非回放旧值" {
  let batch = import2(app_sample)
  let rec = batch.records[0] // 原滚动 (0)
  let d = match rec.data {
    Some(v) => v
    None => abort("expect data")
  }
  let new_data : @v3.Danmaku = {
    time: d.time,
    author: d.author,
    classification: d.classification,
    appearance: Some({
      placement: @v3.Placement::PLACEMENT_TOP,
      font: None,
    }),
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
    dedupe_report: None,
    origin_metas: batch.origin_metas,
  }
  let out = texport(edited)
  assert_true(has(out, "\"comment_id\":\"8800000000000000001\""))
  assert_true(has(out, "\"danmaku_position_type\":2"))
}

test "多分片 Ordinal 冲突：不静默丢记录" {
  let a = import2(real_web_response)
  let b = import2(real_web_cursor)
  let records : Array[@v3.DanmakuRecord] = []
  let origins : Array[@v3.OriginRecord] = []
  let links : Array[@v3.OriginLink] = []
  for r in a.records { records.push(r) }
  for r in b.records { records.push(r) }
  for o in a.origins { origins.push(o) }
  for o in b.origins { origins.push(o) }
  for l in a.origin_links { links.push(l) }
  for l in b.origin_links { links.push(l) }
  let combined : @v3.DanmakuBundle = {
    records,
    origins,
    origin_links: links,
    attachments: [],
    preservation: None,
    weight_signals: [],
    relations: [],
    merge_groups: [],
    header: None,
    dedupe_report: None,
    origin_metas: [],
  }
  let out = texport(combined)
  let b2 = import2(out)
  assert_eq(b2.records.length(), 14)
}

test "doc 缺失（跨格式批次）：导出合法默认 Web 信封" {
  let batch = import2(real_web_response)
  let rec = batch.records[0]
  let naked : @v3.DanmakuBundle = {
    records: [rec],
    origins: batch.origins,
    origin_links: [],
    attachments: [],
    preservation: None,
    weight_signals: [],
    relations: [],
    merge_groups: [],
    header: None,
    dedupe_report: None,
    origin_metas: [],
  }
  // 有 origin 但 link 断开 → 走 rebuild；doc 仍从 origin 的 doc 扩展读
  let out = texport(naked)
  assert_true(has(out, "\"isSuccess\":true"))
  assert_true(has(out, "这个发型真好看"))
}

test "导出三次幂等" {
  let batch = import2(real_web_response)
  let o1 = texport(batch)
  let o2 = texport(import2(o1))
  let o3 = texport(import2(o2))
  assert_eq(o1, o2)
  assert_eq(o2, o3)
}
