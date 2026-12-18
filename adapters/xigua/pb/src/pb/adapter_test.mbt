// xigua PB 适配器测试（一手 PB 样本 + 边界）。

///|
fn decode_hex(s : String) -> Bytes {
  match @dan_any.hex_decode(s) {
    Some(b) => b
    None => Bytes::from_array([])
  }
}

///|
fn import_pb(bytes : Bytes) -> @v3.DanmakuBundle raise {
  let a = XiguaPbAdapter::with_media_id("6551333775337325060")
  @adapter_api.DanmakuAdapter::import_bytes(a, bytes, @identity.DeterministicRecordIdProvider::new(1690000000000L))
}

///|
test "detect：一手 PB 接受，JSON/垃圾拒绝" {
  let a = XiguaPbAdapter::new()
  assert_true(@adapter_api.DanmakuAdapter::detect(a, decode_hex(page_proto_hex)))
  assert_true(!@adapter_api.DanmakuAdapter::detect(a, @utf8.encode("{}")))
  assert_true(!@adapter_api.DanmakuAdapter::detect(a, Bytes::from_array([0x0a, 0x01, 0x01])))
}

///|
test "一手 PB 样本 50 条：字段映射 / 保真 / validate_record" {
  let bytes = decode_hex(page_proto_hex)
  let batch = import_pb(bytes)
  assert_eq(batch.records.length(), 50)
  assert_eq(batch.origins.length(), 50)
  assert_eq(batch.attachments.length(), 1)
  let att = batch.attachments[0]
  assert_eq(att.data, bytes)
  assert_eq(att.sha256, Bytes::from_array(@crypto.sha256(bytes)))
  for rec in batch.records {
    assert_eq(@validation.validate_record(rec).length(), 0)
    match rec.data {
      Some(d) => {
        assert_true(d.time is Some(_))
        assert_eq(d.appearance.unwrap().placement, @v3.Placement::PLACEMENT_SCROLL_RTL)
        assert_true(d.send_time is None)
      }
      None => assert_true(false)
    }
  }
  // 首条：text="好卡"、offset_time=0、作者 user_id 非零
  match batch.records[0].data.unwrap().content {
    Some(c) =>
      match c.body {
        @v3.DanmakuContent_Body::Text(s) => assert_eq(s, "好卡")
        _ => assert_true(false)
      }
    None => assert_true(false)
  }
  match batch.records[0].data.unwrap().time {
    Some(t) => assert_eq(t.position_ms, 0U)
    None => assert_true(false)
  }
  // raw 扩展含字段号→wire→值串
  let mut raw_data : Bytes = Bytes::from_array([])
  for e in batch.origins[0].extensions {
    if e.payload_type == @sem.XIGUA_EXT_RAW {
      raw_data = e.data
    }
  }
  let raw_text = @utf8.decode(raw_data.clamped_view())
  assert_true(raw_text.contains("1:0:"))
  assert_true(raw_text.contains("3:2:"))
}

///|
test "空页无记录" {
  let batch = import_pb(decode_hex(empty_page_hex))
  assert_eq(batch.records.length(), 0)
  assert_eq(batch.attachments.length(), 1)
}

///|
test "损坏 PB → MalformedInput" {
  let r : Result[Unit, Error] = try {
    let _ = import_pb(Bytes::from_array([0xff, 0xff, 0xff]))
    Ok(())
  } catch {
    e => Err(e)
  }
  assert_true(r is Err(_))
}

///|
test "导出：原生回放 / 跨格式 dan_any / lossy 拒绝" {
  let batch = import_pb(decode_hex(page_proto_hex))
  let a = XiguaPbTransformer::new()
  // 默认导出（原生）
  let t : &@adapter_api.DanmakuTransformer = XiguaPbTransformer::new()
  let out = t.export_bytes(batch)
  let re = import_pb(out)
  assert_eq(re.records.length(), 50)
  // Lossy 导出（跨格式/无来源）→ 重导入拒绝
  let batch2 = import_pb(decode_hex(page_proto_hex))
  batch2.origin_links = []
  let lossy = a.export_with_policy(batch2, @adapter_api.ExportEmbedPolicy::Lossy)
  let r : Result[Unit, Error] = try {
    let _ = import_pb(lossy)
    Ok(())
  } catch {
    e => Err(e)
  }
  assert_true(r is Err(_))
}

///|
test "跨格式 PB：清空 origin_links → dan_any 内嵌 → 重导入保留语义" {
  let batch = import_pb(decode_hex(page_proto_hex))
  batch.origin_links = []
  let t : &@adapter_api.DanmakuTransformer = XiguaPbTransformer::new()
  let out = t.export_bytes(batch)
  let re = import_pb(out)
  assert_eq(re.records.length(), 50)
  for i in 0..<50 {
    assert_eq(re.records[i].id, batch.records[i].id)
    assert_eq(@validation.validate_record(re.records[i]).length(), 0)
  }
}
