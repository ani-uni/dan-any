///|
test "contract：renren 导入批次契约" {
  let adapter = RenrenJsonAdapter::new()
  let input = @utf8.encode(real_static)
  let batch = @adapter_api.DanmakuAdapter::import_bytes(
    adapter,
    input,
    @identity.DeterministicRecordIdProvider::new(1700000000000L),
  )
  @contract.assert_bundle_contract(batch)
}

///|
test "contract：renren 原生往返" {
  let adapter = RenrenJsonAdapter::new()
  let transformer = RenrenJsonTransformer::new()
  @contract.assert_native_roundtrip(
    adapter,
    transformer,
    @utf8.encode(real_static),
  )
}

///|
test "contract：renren 内嵌还原往返" {
  let adapter = RenrenJsonAdapter::new()
  let transformer = RenrenJsonTransformer::new()
  @contract.assert_restored_roundtrip(
    adapter,
    transformer,
    @contract.sample_foreign_bundle(),
  )
}

///|
test "contract：renren Lossy 与 Pure 模式" {
  let adapter = RenrenJsonAdapter::new()
  let lossy = RenrenJsonTransformer::with_options(
    @adapter_api.ExportEmbedPolicy::Lossy,
  )
  let pure = RenrenJsonTransformer::with_options(
    @adapter_api.ExportEmbedPolicy::Pure,
  )
  @contract.assert_lossy_and_pure(
    adapter,
    lossy,
    pure,
    @contract.sample_foreign_bundle(),
  )
}

///|
test "contract：renren 多来源顺序无关" {
  let foreign_bundle = @contract.sample_foreign_bundle()
  let record = foreign_bundle.records[0]
  let native_origin : @v3.OriginRecord = {
    id: "native-origin",
    platform: "renren",
    format: "renren.json",
    source_media: Some({ platform: "renren", media_id: "native-media" }),
    source_danmaku: Some({ domain: "renren", id: "native-danmu-id" }),
    source_author: None,
    adapter_id: RENREN_JSON_ID,
    adapter_version: "0.1.0",
    fidelity: None,
    imported_at_ms: None,
    extensions: [
      {
        platform: @sem.RENREN_PLATFORM,
        payload_type: @sem.RENREN_EXT_DOC,
        version: 1U,
        data: @utf8.encode("{\"envelope\":\"dynamic\",\"code\":1}"),
      },
      {
        platform: @sem.RENREN_PLATFORM,
        payload_type: @sem.RENREN_EXT_SKIPPED,
        version: 1U,
        data: @utf8.encode("{\"items\":[{\"index\":1,\"item\":{\"skip\":\"native\"}}]}"),
      },
    ],
  }
  let (restored_origin, _) = @dan_any.build_restored_origin(
    platform="renren",
    format="renren.json",
    adapter_id=RENREN_JSON_ID,
    adapter_version="0.1.0",
    restored=record,
  )
  let foreign_origin : @v3.OriginRecord = {
    id: "foreign-origin",
    platform: "foreign",
    format: "foreign.json",
    source_media: Some({ platform: "foreign", media_id: "foreign-media" }),
    source_danmaku: Some({ domain: "foreign", id: "foreign-rec-1" }),
    source_author: Some({ domain: "foreign", id: "u-foreign" }),
    adapter_id: "dan_any.adapter.foreign",
    adapter_version: "0.1.0",
    fidelity: None,
    imported_at_ms: None,
    extensions: [
      {
        platform: "foreign",
        payload_type: @sem.RENREN_EXT_DOC,
        version: 1U,
        data: @utf8.encode("{\"envelope\":\"dynamic\",\"code\":2}"),
      },
      {
        platform: "foreign",
        payload_type: @sem.RENREN_EXT_SKIPPED,
        version: 1U,
        data: @utf8.encode("{\"items\":[{\"index\":1,\"item\":{\"skip\":\"foreign\"}}]}"),
      },
    ],
  }
  let transformer = RenrenJsonTransformer::new()
  @contract.assert_origin_order_invariant(
    transformer,
    record,
    native_origin,
    restored_origin,
    foreign_origin,
  )
}

///|
test "contract：renren 无官方 ID 往返稳定" {
  let adapter = RenrenJsonAdapter::new()
  let transformer = RenrenJsonTransformer::new()
  let input = @utf8.encode(
    "[{\"d\":\"no-id renren\",\"p\":\"1.000,1,25,16777215,0,0,1,,0,0,0\",\"a\":\"\",\"e\":\"\"}]",
  )
  @contract.assert_no_id_roundtrip_stable(adapter, transformer, input)
}
