// 乐视视频 JSON 导出转换器测试。

///|
fn det2() -> &@identity.RecordIdProvider {
  @identity.DeterministicRecordIdProvider::new(1700000000000L)
}

///|
fn import2(text : String) -> @v3.DanmakuBundle raise {
  let a = LeshiJsonAdapter::new()
  @adapter_api.DanmakuAdapter::import_bytes(a, @utf8.encode(text), det2())
}

///|
fn texport(batch : @v3.DanmakuBundle) -> String raise {
  let t : &@adapter_api.DanmakuTransformer = LeshiJsonTransformer::new()
  @utf8.decode(@adapter_api.DanmakuTransformer::export_bytes(t, batch))
}

///|
fn texport_policy(batch : @v3.DanmakuBundle, policy : @adapter_api.ExportEmbedPolicy) -> String raise {
  let a = LeshiJsonTransformer::new()
  @utf8.decode(a.export_with_policy(batch, policy))
}

///|
fn has(s : String, needle : String) -> Bool {
  s.contains(needle)
}

test "一手样本：导出→重导入→导出幂等" {
  let batch = import2(real_segment)
  let out = texport(batch)
  // 一手样本原文逐字段保留（含颜色大小写、数字 repr、颜文字）
  assert_true(has(out, "\"_id\":\"7959600093607101061\""))
  assert_true(has(out, "\"txt\":\"第一次看\""))
  assert_true(has(out, "\"color\":\"FFFFFF\""))
  assert_true(has(out, "\"color\":\"ffffff\""))
  assert_true(has(out, "\"start\":1.415"))
  assert_true(has(out, "(✪ω✪)"))
  assert_true(has(out, "\"code\":200"))
  let b2 = import2(out)
  assert_eq(b2.records.length(), 6)
  let out2 = texport(b2)
  assert_eq(out, out2)
}

test "JSONP 输入：导出为纯 JSON，重导入仍识别" {
  let batch = import2(real_segment_jsonp)
  let out = texport(batch)
  assert_true(!has(out, "vjs_"))
  let b2 = import2(out)
  assert_eq(b2.records.length(), 6)
}

test "空窗口：导出合法信封" {
  let batch = import2(empty_segment)
  let out = texport(batch)
  assert_true(has(out, "\"code\":200"))
  assert_true(has(out, "\"user\":[]"))
  assert_true(has(out, "\"list\":[]"))
}

test "Lossy 策略：非原生来源写 lossy 标记，重导入拒绝" {
  let batch = import2(real_segment)
  let rec = batch.records[0]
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
  let out = texport_policy(naked, @adapter_api.ExportEmbedPolicy::Lossy)
  assert_true(has(out, "\"dan_any\":\"lossy\""))
  let result : Result[Unit, Error] = try {
    let _ = import2(out)
    Ok(())
  } catch {
    e => Err(e)
  }
  match result {
    Err(@adapter_api.AdapterError::LossyReimportRejected(_)) => ()
    _ => fail("expect LossyReimportRejected")
  }
}

test "跨格式来源：内嵌 dan_any 往返无损" {
  let batch = import2(real_segment)
  // 将 origin 来源改成其它平台 → 触发 Embed 路由
  for m in batch.origin_metas {
    m.platform = "other"
  }
  let out = texport(batch)
  assert_true(has(out, "\"dan_any\":\""))
  let b2 = import2(out)
  assert_eq(b2.records.length(), 6)
  // 内嵌还原的记录 digest 与原记录相同
  for i in 0..<b2.records.length() {
    assert_eq(b2.records[i].content_digest, batch.records[i].content_digest)
  }
}
