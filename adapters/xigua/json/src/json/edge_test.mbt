// xigua JSON 边界与审查测试。

///|
fn import_edges(text : String) -> @v3.DanmakuBundle raise {
  let a = XiguaJsonAdapter::new()
  @adapter_api.DanmakuAdapter::import_bytes(a, @utf8.encode(text), @identity.DeterministicRecordIdProvider::new(1690000000000L))
}

///|
test "detect 容忍 null data / 空 base_resp / 跨格式自身产物" {
  let a = XiguaJsonAdapter::new()
  assert_true(@adapter_api.DanmakuAdapter::detect(a, @utf8.encode("{\"data\":null,\"base_resp\":{\"status_code\":0}}")))
  assert_true(@adapter_api.DanmakuAdapter::detect(a, @utf8.encode("{\"data\":[],\"base_resp\":{},\"dan_any\":{\"client\":\"dan-any\"}}")))
  // 纯跨格式导出：无 base_resp，只有 data + 根 dan_any 标记
  assert_true(@adapter_api.DanmakuAdapter::detect(a, @utf8.encode("{\"data\":[],\"dan_any\":{\"client\":\"dan-any\"}}")))
  assert_true(!@adapter_api.DanmakuAdapter::detect(a, @utf8.encode("not json")))
  assert_true(!@adapter_api.DanmakuAdapter::detect(a, @utf8.encode("{\"data\":[]}")))
}

///|
test "坏 dan_any 载体 → MalformedInput/Lossy" {
  let bad_hex = "{\"data\":[{\"danmaku_id\":\"1\",\"text\":\"x\",\"offset_time\":\"1\",\"dan_any\":\"zzz\"}],\"base_resp\":{\"status_code\":0}}"
  let r1 : Result[Unit, Error] = try {
    let _ = import_edges(bad_hex)
    Ok(())
  } catch {
    e => Err(e)
  }
  assert_true(r1 is Err(_))
  let lossy = "{\"data\":[{\"danmaku_id\":\"1\",\"text\":\"x\",\"offset_time\":\"1\",\"dan_any\":\"lossy\"}],\"base_resp\":{\"status_code\":0}}"
  let r2 : Result[Unit, Error] = try {
    let _ = import_edges(lossy)
    Ok(())
  } catch {
    e => Err(e)
  }
  assert_true(r2 is Err(_))
}

///|
test "越界时间/超长 ID/未知字段保留" {
  let s = "{\"start_time\":\"0\",\"end_time\":\"2\",\"count\":\"2\",\"data\":[{\"danmaku_id\":\"1871505994901513\",\"text\":\"ok\",\"offset_time\":\"4294967296\",\"text_color\":\"0XABCDEF\",\"user_info\":{\"user_id\":\"42\"},\"unknown_key\":{\"a\":1}},{\"danmaku_id\":\"2\",\"text\":\"ok2\",\"offset_time\":\"1\",\"text_color\":\"\",\"user_info\":{}}],\"base_resp\":{\"status_code\":0},\"default_input\":\"\"}"
  let batch = import_edges(s)
  assert_eq(batch.records.length(), 2)
  // 第一条越界时间置空 + FieldLoss，但 raw 保留原值
  match batch.records[0].data.unwrap().time {
    Some(_) => assert_true(false)
    None => ()
  }
  let raw = raw_item_of(batch.origins[0].extensions)
  let raw_offset = match raw.get("offset_time") {
    Some(@jsonlib.Json::String(v)) => v
    _ => ""
  }
  assert_eq(raw_offset, "4294967296")
  assert_true(raw.contains("unknown_key"))
  assert_true(!batch.preservation.unwrap().field_losses.is_empty())
}

///|
test "颜色大小写/非法/多色渐变" {
  let s = "{\"start_time\":\"0\",\"end_time\":\"1\",\"count\":\"1\",\"data\":[{\"danmaku_id\":\"1\",\"text\":\"x\",\"offset_time\":\"0\",\"text_color\":\"0XAB12CD\",\"gradient_colors\":[\"0xab12cd\",\"0xff0000\"],\"user_info\":{\"user_id\":\"1\"}}],\"base_resp\":{\"status_code\":0}}"
  let batch = import_edges(s)
  assert_eq(batch.records.length(), 1)
  let app = batch.records[0].data.unwrap().appearance.unwrap()
  assert_eq(app.font.unwrap().color_argb, Some(4289401549U))
  assert_true(app.font.unwrap().gradient is Some(_))
  assert_false(batch.preservation.unwrap().field_losses.any(l => l.field_path.contains("gradient_colors")))
}

///|
test "validate_record 全绿（一手 + page）" {
  for text in [real_segment, page_segment, empty_segment] {
    let batch = import_edges(text)
    for rec in batch.records {
      assert_eq(@validation.validate_record(rec).length(), 0)
    }
  }
}
