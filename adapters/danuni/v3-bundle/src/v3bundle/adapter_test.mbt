// DanUni v3 bundle 直通测试

///|
test "v3 bundle 导入导出直通 + 验证闸门" {
  // 构造 bundle（复用 v2json 导入产物 → v3 transformer 导出）
  let v2_bytes = utf8_of(
    "[{\"SOID\":\"123456@bili\",\"progress\":65000,\"mode\":0,\"fontsize\":25,\"color\":16777215,\"senderID\":\"midhash-x@bili\",\"content\":\"v3 直通\",\"ctime\":\"2023-01-01T12:00:00.000Z\",\"weight\":8,\"pool\":1,\"attr\":[\"Protect\"],\"platform\":\"bili\",\"DMID\":\"rec-v3-1\"}]",
  )
  let v2a : &@adapter_api.DanmakuAdapter = @v2json.DanuniV2JsonAdapter::new()
  let idp : &@identity.RecordIdProvider = @identity.DeterministicRecordIdProvider::new(
    1764312000000L,
  )
  let batch = v2a.import_bytes(v2_bytes, idp)
  let v3t : &@adapter_api.DanmakuTransformer = @v3bundle.DanuniV3BundleTransformer::new()
  let bundle_bytes = v3t.export_bytes(batch)
  // bundle → ImportBatch
  let v3a : &@adapter_api.DanmakuAdapter = @v3bundle.DanuniV3BundleAdapter::new()
  assert_true(v3a.detect(bundle_bytes))
  let reimported = v3a.import_bytes(bundle_bytes, idp)
  assert_eq(reimported.records.length(), 1)
  assert_eq(reimported.records[0].id, "rec-v3-1")
  assert_eq(
    reimported.records[0].content_digest.unwrap().value,
    batch.records[0].content_digest.unwrap().value,
  )
  // weight_signals 直通
  assert_eq(reimported.weight_signals[0].value, 8U)
  // 验证闸门：构造 content 缺失的非法 bundle → 拒绝导入
  let bad_record : @v3.DanmakuRecord = {
    id: "bad-1",
    data: Some({
      time: Some({ position_ms: 1U, duration_ms: None, }),
      author: None,
      classification: None,
      appearance: None,
      content: Some({ body: @v3.DanmakuContent_Body::NotSet, }),
      send_time: None,
    }),
    content_digest: Some({
      algorithm: "sha256",
      value: Bytes::make(32, b'\x00'),
    }),
  }
  let bad_batch : @v3.ImportBatch = {
    records: [bad_record],
    origins: [],
    origin_links: [],
    attachments: [],
    preservation: None,
    weight_signals: [],
  }
  let bad_bundle = v3t.export_bytes(bad_batch)
  let result : Result[@v3.ImportBatch, Error] = Ok(
    v3a.import_bytes(bad_bundle, idp),
  ) catch {
    e => Err(e)
  }
  assert_true(result is Err(_))
}

///|
fn utf8_of(s : String) -> Bytes {
  @utf8.encode(s)
}

///|
test "不支持的 format_version 显式拒绝（未发布阶段不做版本兼容）" {
  let bundle : @v3.DanmakuBundle = {
    header: Some({ format_version: 2U, title: None, media: [] }),
    records: [],
    origins: [],
    origin_links: [],
    attachments: [],
    weight_signals: [],
  }
  let buf = @buffer.Buffer()
  bundle.write(buf)
  let bytes = buf.to_bytes()
  let a : &@adapter_api.DanmakuAdapter = @v3bundle.DanuniV3BundleAdapter::new()
  let result : Result[@v3.ImportBatch, Error] = Ok(a.import_bytes(bytes, @identity.DeterministicRecordIdProvider::new(0L))) catch {
    e => Err(e)
  }
  match result {
    Err(@adapter_api.AdapterError::UnsupportedFeature(_)) => ()
    _ => assert_true(false)
  }
}
