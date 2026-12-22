// xigua JSON 适配器测试（一手样本 + 边界）。

///|
fn import_src(text : String) -> @v3.DanmakuBundle raise {
  let a = XiguaJsonAdapter::with_media_id("6551333775337325060")
  @adapter_api.DanmakuAdapter::import_bytes(a, @utf8.encode(text), @identity.DeterministicRecordIdProvider::new(1690000000000L))
}

///|
test "detect：list/page/空窗口接受，裸数组拒绝" {
  let a = XiguaJsonAdapter::new()
  assert_true(@adapter_api.DanmakuAdapter::detect(a, @utf8.encode(real_segment)))
  assert_true(@adapter_api.DanmakuAdapter::detect(a, @utf8.encode(page_segment)))
  assert_true(@adapter_api.DanmakuAdapter::detect(a, @utf8.encode(empty_segment)))
  assert_true(!@adapter_api.DanmakuAdapter::detect(a, @utf8.encode("[]")))
}

///|
test "一手样本：字段映射 / 保真 / validate_record" {
  let batch = import_src(real_segment)
  assert_eq(batch.records.length(), 4)
  assert_eq(batch.origins.length(), 4)
  assert_eq(batch.origin_links.length(), 4)
  assert_eq(batch.attachments.length(), 1)
  for rec in batch.records {
    assert_eq(@validation.validate_record(rec).length(), 0)
    match rec.data {
      Some(d) => {
        assert_true(d.appearance is Some(_))
        assert_true(d.time is Some(_))
        let app = d.appearance.unwrap()
        assert_eq(app.placement, @v3.Placement::PLACEMENT_SCROLL_RTL)
        assert_eq(app.font.unwrap().color_argb, Some(4294835709U))
        assert_true(d.send_time is None)
        assert_true(d.author is Some(_))
      }
      None => assert_true(false)
    }
  }
  // 首条 id/时间/正文
  assert_eq(batch.records[0].id, "8888888888888888")
  match batch.records[0].data.unwrap().time {
    Some(t) => assert_eq(t.position_ms, 0U)
    None => assert_true(false)
  }
  match batch.records[3].data.unwrap().time {
    Some(t) => assert_eq(t.position_ms, 300589U)
    None => assert_true(false)
  }
  // 字节保真
  let att = batch.attachments[0]
  assert_eq(att.data, @utf8.encode(real_segment))
  assert_eq(att.sha256, Bytes::from_array(@crypto.sha256(@utf8.encode(real_segment))))
  // raw / signals / author / doc 扩展
  let o = batch.origins[0]
  assert_true(o.extensions.any(e => e.payload_type == @sem.XIGUA_EXT_RAW))
  assert_true(o.extensions.any(e => e.payload_type == @sem.XIGUA_EXT_SIGNALS))
  assert_true(o.extensions.any(e => e.payload_type == @sem.XIGUA_EXT_AUTHOR))
  assert_true(o.extensions.any(e => e.payload_type == @sem.XIGUA_EXT_DOC))
  assert_eq(@json_ext.origin_fidelity(batch.origin_metas, o).unwrap().byte_fidelity, @v3.Fidelity::FIDELITY_EXACT_BYTE)
}

///|
test "空窗口无记录" {
  let batch = import_src(empty_segment)
  assert_eq(batch.records.length(), 0)
  assert_eq(batch.attachments.length(), 1)
}

///|
test "page_list 信封" {
  let batch = import_src(page_segment)
  assert_eq(batch.records.length(), 2)
  for rec in batch.records {
    assert_eq(@validation.validate_record(rec).length(), 0)
  }
}

///|
test "坏条目：坏时间/坏颜色/非对象/空正文 → 跳过 + FieldLoss" {
  let bad = "{\"start_time\":\"0\",\"end_time\":\"1\",\"count\":\"5\",\"data\":[{\"danmaku_id\":\"1\",\"text\":\"ok\",\"offset_time\":\"5\",\"text_color\":\"0x112233\",\"user_info\":{\"user_id\":\"7\"},\"item_id\":\"9\"},{\"danmaku_id\":\"2\",\"text\":\"bad color\",\"offset_time\":\"bad\",\"text_color\":\"zzz\",\"user_info\":{\"user_id\":\"7\"}},3,{\"danmaku_id\":\"4\",\"text\":\"\",\"offset_time\":\"7\"}],\"base_resp\":{\"status_code\":0},\"default_input\":\"\"}"
  let batch = import_src(bad)
  // 第 1 条正常、第 2 条坏时间/坏颜色仍成记录（时间/颜色置空 + FieldLoss），
  // 第 3 条非对象、第 4 条空正文跳过 → 2 条记录。
  assert_eq(batch.records.length(), 2)
  assert_true(batch.preservation is Some(_))
  assert_true(batch.preservation.unwrap().field_losses.length() >= 4)
  // skipped 存在第一 origin
  assert_true(batch.origins[0].extensions.any(e => e.payload_type == @sem.XIGUA_EXT_SKIPPED))
}

///|
test "offset_time 兼容 JSON 数字：毫秒映射" {
  let text = "{\"start_time\":\"0\",\"end_time\":\"1\",\"count\":\"1\",\"data\":[{\"danmaku_id\":\"1\",\"text\":\"数字时间\",\"offset_time\":12345,\"text_color\":\"0xFF0000\",\"user_info\":{\"user_id\":\"7\"}}],\"base_resp\":{\"status_code\":0}}"
  let a = XiguaJsonAdapter::new()
  assert_true(@adapter_api.DanmakuAdapter::detect(a, @utf8.encode(text)))
  let batch = import_src(text)
  assert_eq(batch.records.length(), 1)
  match batch.records[0].data.unwrap().time {
    Some(t) => assert_eq(t.position_ms, 12345U)
    None => fail("offset_time 数字应当映射为 position_ms")
  }
  assert_false(batch.preservation.unwrap().field_losses.any(l => l.field_path.contains("offset_time")))
}

///|
test "裸数组输入：显式 import 接受，detect 保持保守" {
  let bare = "[{\"danmaku_id\":\"2\",\"text\":\"裸数组\",\"offset_time\":\"500\",\"text_color\":\"0x00FF00\",\"user_info\":{\"user_id\":\"8\"}},{\"danmaku_id\":\"3\",\"text\":\"数字裸数组\",\"offset_time\":750,\"text_color\":\"0x0000FF\",\"user_info\":{\"user_id\":\"9\"}}]"
  let a = XiguaJsonAdapter::new()
  assert_false(@adapter_api.DanmakuAdapter::detect(a, @utf8.encode(bare)))
  let batch = import_src(bare)
  assert_eq(batch.records.length(), 2)
  match batch.records[0].data.unwrap().time {
    Some(t) => assert_eq(t.position_ms, 500U)
    None => fail("裸数组 offset_time 应当映射")
  }
  match batch.records[1].data.unwrap().time {
    Some(t) => assert_eq(t.position_ms, 750U)
    None => fail("裸数组数字 offset_time 应当映射")
  }
}
