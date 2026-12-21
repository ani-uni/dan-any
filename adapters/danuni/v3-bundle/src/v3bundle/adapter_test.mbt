// DanUni v3 bundle 直通测试

///|
test "v3 bundle 导入导出直通 + 验证闸门" {
  // 手工构造 DanmakuBundle（不依赖其它 adapter 模块）
  let idp : &@identity.RecordIdProvider = @identity.DeterministicRecordIdProvider::new(
    1764312000000L,
  )
  let record : @v3.DanmakuRecord = {
    id: "rec-v3-1",
    data: Some({
      time: Some({ position_ms: 65000U, duration_ms: None }),
      author: Some({ id: Some({ domain: "bili", id: "midhash-x" }) }),
      classification: Some({ tags: [@v3.Tag::TAG_SUBTITLE, @v3.Tag::TAG_PROTECTED] }),
      appearance: Some({ placement: @v3.PLACEMENT_SCROLL_RTL, font: None }),
      content: Some({ body: @v3.DanmakuContent_Body::Text("v3 直通") }),
      send_time: None,
    }),
    content_digest: Some({ algorithm: "sha256", value: Bytes::make(32, b'\x01') }),
  }
  let batch : @v3.DanmakuBundle = {
    records: [record],
    origins: [],
    origin_links: [],
    attachments: [],
    preservation: None,
    weight_signals: [
      {
        target_record_id: "rec-v3-1",
        value: 0.8,
        algorithm_id: "dan_any.test",
        algorithm_version: "1",
        computed_at_ms: None,
      },
    ],
    relations: [],
    merge_groups: [],
    header: None,
    dedupe_report: None,
    origin_metas: [],
  }
  let v3t : &@adapter_api.DanmakuTransformer = @v3bundle.DanuniV3BundleTransformer::new()
  let bundle_bytes = v3t.export_bytes(batch)
  // bundle → DanmakuBundle
  let v3a : &@adapter_api.DanmakuAdapter = @v3bundle.DanuniV3BundleAdapter::new()
  assert_true(v3a.detect(bundle_bytes))
  let reimported = v3a.import_bytes(bundle_bytes, idp)
  @contract.assert_bundle_contract(reimported)
  assert_eq(reimported.records.length(), 1)
  assert_eq(reimported.records[0].id, "rec-v3-1")
  assert_eq(
    reimported.records[0].content_digest.unwrap().value,
    batch.records[0].content_digest.unwrap().value,
  )
  // weight_signals 直通
  assert_eq(reimported.weight_signals[0].value, 0.8)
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
  let bad_batch : @v3.DanmakuBundle = {
    records: [bad_record],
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
  let bad_bundle = v3t.export_bytes(bad_batch)
  let result : Result[@v3.DanmakuBundle, Error] = Ok(
    v3a.import_bytes(bad_bundle, idp),
  ) catch {
    e => Err(e)
  }
  assert_true(result is Err(_))
}

///|
test "不支持的 format_version 显式拒绝（未发布阶段不做版本兼容）" {
  let bundle : @v3.DanmakuBundle = {
    header: Some({ format_version: 2U, title: None }),
    records: [],
    origins: [],
    origin_links: [],
    attachments: [],
    weight_signals: [],
    relations: [],
    merge_groups: [],
    preservation: None,
    dedupe_report: None,
    origin_metas: [],
  }
  let buf = @buffer.Buffer()
  bundle.write(buf)
  let bytes = buf.to_bytes()
  let a : &@adapter_api.DanmakuAdapter = @v3bundle.DanuniV3BundleAdapter::new()
  let result : Result[@v3.DanmakuBundle, Error] = Ok(a.import_bytes(bytes, @identity.DeterministicRecordIdProvider::new(0L))) catch {
    e => Err(e)
  }
  match result {
    Err(@adapter_api.AdapterError::UnsupportedFeature(_)) => ()
    _ => assert_true(false)
  }
}

///|
test "v3 bundle 导入为已有来源 ID 补标准平台 ID 字段（幂等）" {
  let origin : @v3.OriginRecord = {
    id: "origin-1",
    meta_index: 0U,
    source_danmaku: Some({ domain: "bili", id: "12345" }),
    source_author: None,
    fidelity: None,
    imported_at_ms: None,
    extensions: [],
    platform_id: "12345",
  }
  let batch : @v3.DanmakuBundle = {
    records: [],
    origins: [origin],
    origin_links: [],
    attachments: [],
    preservation: None,
    weight_signals: [],
    relations: [],
    merge_groups: [],
    header: None,
    dedupe_report: None,
    origin_metas: [
      {
        platform: "bili",
        format: "bili.xml",
        source_media: Some({ platform: "bili", media_id: "BV1" }),
        adapter_id: "test",
        adapter_version: "0",
        default_fidelity: None,
        extensions: [],
      },
    ],
  }
  let v3t : &@adapter_api.DanmakuTransformer = @v3bundle.DanuniV3BundleTransformer::new()
  let bytes = v3t.export_bytes(batch)
  let v3a : &@adapter_api.DanmakuAdapter = @v3bundle.DanuniV3BundleAdapter::new()
  let reimported = v3a.import_bytes(bytes, @identity.DeterministicRecordIdProvider::new(0L))
  @contract.assert_bundle_contract(reimported)
  assert_eq(reimported.origins.length(), 1)
  assert_eq(reimported.origins[0].extensions.length(), 0)
  assert_eq(@json_ext.read_platform_id(reimported.origins[0]), Some("12345"))
}

///|
test "v3 bundle 导入为缺失标准 ID 的来源补写 platform_id 字段" {
  let origin : @v3.OriginRecord = {
    id: "origin-2",
    meta_index: 0U,
    source_danmaku: Some({ domain: "bili", id: "67890" }),
    source_author: None,
    fidelity: None,
    imported_at_ms: None,
    extensions: [],
    platform_id: "",
  }
  let batch : @v3.DanmakuBundle = {
    records: [],
    origins: [origin],
    origin_links: [],
    attachments: [],
    preservation: None,
    weight_signals: [],
    relations: [],
    merge_groups: [],
    header: None,
    dedupe_report: None,
    origin_metas: [
      {
        platform: "bili",
        format: "bili.xml",
        source_media: None,
        adapter_id: "test",
        adapter_version: "0",
        default_fidelity: None,
        extensions: [],
      },
    ],
  }
  let v3t : &@adapter_api.DanmakuTransformer = @v3bundle.DanuniV3BundleTransformer::new()
  let bytes = v3t.export_bytes(batch)
  let v3a : &@adapter_api.DanmakuAdapter = @v3bundle.DanuniV3BundleAdapter::new()
  let reimported = v3a.import_bytes(bytes, @identity.DeterministicRecordIdProvider::new(0L))
  @contract.assert_bundle_contract(reimported)
  assert_eq(reimported.origins[0].extensions.length(), 0)
  assert_eq(@json_ext.read_platform_id(reimported.origins[0]), Some("67890"))
}

///|
test "v3 bundle 导入：instance_id 注入 + 幂等（已有扩展不覆盖）" {
  let make_origin = () => @v3.OriginRecord::{
    id: "o-inst",
    meta_index: 0U,
    source_danmaku: Some({ domain: "danuni", id: "d1" }),
    source_author: None,
    fidelity: None,
    imported_at_ms: None,
    extensions: [@json_ext.make_instance_id_ext("danuni", "existing")],
    platform_id: "",
  }
  let batch : @v3.DanmakuBundle = {
    records: [],
    origins: [make_origin()],
    origin_links: [],
    attachments: [],
    preservation: None,
    weight_signals: [],
    relations: [],
    merge_groups: [],
    header: None,
    dedupe_report: None,
    origin_metas: [
      {
        platform: "danuni",
        format: "v3",
        source_media: None,
        adapter_id: "test",
        adapter_version: "0",
        default_fidelity: None,
        extensions: [],
      },
    ],
  }
  let v3t : &@adapter_api.DanmakuTransformer = @v3bundle.DanuniV3BundleTransformer::new()
  let bytes = v3t.export_bytes(batch)
  let a : &@adapter_api.DanmakuAdapter = @v3bundle.DanuniV3BundleAdapter::new_with_instance_id("my-instance")
  let imported = a.import_bytes(bytes, @identity.DeterministicRecordIdProvider::new(0L))
  @contract.assert_bundle_contract(imported)
  assert_eq(@json_ext.read_origin_instance_id(imported.origin_metas, imported.origins[0]), Some("existing"))
  // 无标准扩展时注入
  let origin2 = make_origin()
  origin2.extensions = []
  let batch2 : @v3.DanmakuBundle = { ..batch, origins: [origin2], }
  let bytes2 = v3t.export_bytes(batch2)
  let imported2 = a.import_bytes(bytes2, @identity.DeterministicRecordIdProvider::new(0L))
  @contract.assert_bundle_contract(imported2)
  assert_eq(@json_ext.read_origin_instance_id(imported2.origin_metas, imported2.origins[0]), Some("my-instance"))
  // origin_metas 为空时回退挂到 origin.extensions，不静默丢失
  let origin3 = make_origin()
  origin3.extensions = []
  let batch3 : @v3.DanmakuBundle = { ..batch, origins: [origin3], origin_metas: [] }
  let bytes3 = v3t.export_bytes(batch3)
  let imported3 = a.import_bytes(bytes3, @identity.DeterministicRecordIdProvider::new(0L))
  assert_eq(@json_ext.read_origin_instance_id(imported3.origin_metas, imported3.origins[0]), Some("my-instance"))
}

///|
test "contract：danuni v3-bundle 原生往返" {
  let record : @v3.DanmakuRecord = {
    id: "rec-v3-rt",
    data: Some({
      time: Some({ position_ms: 1000U, duration_ms: None }),
      author: Some({ id: Some({ domain: "bili", id: "u1" }) }),
      classification: Some({ tags: [] }),
      appearance: Some({ placement: @v3.PLACEMENT_SCROLL_RTL, font: None }),
      content: Some({ body: @v3.DanmakuContent_Body::Text("v3 原生往返") }),
      send_time: None,
    }),
    content_digest: Some({ algorithm: "sha256", value: Bytes::make(32, b'\x02') }),
  }
  let origin : @v3.OriginRecord = {
    id: @identity.origin_id_v1(
      "bili",
      media_id="BV1",
      danmaku_id="d1",
      author_id="u1",
    ),
    meta_index: 0U,
    source_danmaku: Some({ domain: "bili", id: "d1" }),
    source_author: Some({ domain: "bili", id: "u1" }),
    fidelity: None,
    imported_at_ms: None,
    extensions: [],
    platform_id: "d1",
  }
  let batch : @v3.DanmakuBundle = {
    records: [record],
    origins: [origin],
    origin_links: [
      {
        record_id: record.id,
        origins: [{ origin_id: origin.id, locator: None, raw: None }],
      },
    ],
    attachments: [],
    preservation: None,
    weight_signals: [],
    relations: [],
    merge_groups: [],
    header: None,
    dedupe_report: None,
    origin_metas: [
      {
        platform: "bili",
        format: "bili.xml",
        source_media: Some({ platform: "bili", media_id: "BV1" }),
        adapter_id: "dan_any.adapter.test",
        adapter_version: "0.1.0",
        default_fidelity: None,
        extensions: [],
      },
    ],
  }
  let transformer : &@adapter_api.DanmakuTransformer = @v3bundle.DanuniV3BundleTransformer::new()
  let bytes = transformer.export_bytes(batch)
  let adapter : &@adapter_api.DanmakuAdapter = @v3bundle.DanuniV3BundleAdapter::new()
  @contract.assert_native_roundtrip(adapter, transformer, bytes)
}
