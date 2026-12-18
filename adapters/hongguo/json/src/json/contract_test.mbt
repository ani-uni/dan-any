///|
test "contract：hongguo 导入批次契约" {
  let adapter : &@adapter_api.DanmakuAdapter = HongguoJsonAdapter::new()
  let batch = @adapter_api.DanmakuAdapter::import_bytes(
    adapter,
    @utf8.encode(real_web_response),
    @identity.DeterministicRecordIdProvider::new(1700000000000L),
  )
  @contract.assert_bundle_contract(batch)
}

///|
test "contract：hongguo 原生往返" {
  let adapter : &@adapter_api.DanmakuAdapter = HongguoJsonAdapter::new()
  let transformer : &@adapter_api.DanmakuTransformer = HongguoJsonTransformer::new()
  @contract.assert_native_roundtrip(
    adapter,
    transformer,
    @utf8.encode(real_web_response),
  )
}

///|
test "contract：hongguo 内嵌还原往返" {
  let adapter : &@adapter_api.DanmakuAdapter = HongguoJsonAdapter::new()
  let transformer : &@adapter_api.DanmakuTransformer = HongguoJsonTransformer::new()
  @contract.assert_restored_roundtrip(
    adapter,
    transformer,
    @contract.sample_foreign_bundle(),
  )
}

///|
test "contract：hongguo Lossy 与 Pure 模式" {
  let adapter : &@adapter_api.DanmakuAdapter = HongguoJsonAdapter::new()
  let lossy : &@adapter_api.DanmakuTransformer = HongguoJsonTransformer::with_options(
    @adapter_api.ExportEmbedPolicy::Lossy,
  )
  let pure : &@adapter_api.DanmakuTransformer = HongguoJsonTransformer::with_options(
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
test "contract：hongguo 多来源顺序无关" {
  let foreign_bundle = @contract.sample_foreign_bundle()
  let record = foreign_bundle.records[0]
  let native_origin : @v3.OriginRecord = {
    id: "native-origin",
    platform: "hongguo",
    format: "hongguo.json",
    source_media: Some({ platform: "hongguo", media_id: "native-media" }),
    source_danmaku: Some({ domain: "hongguo", id: "native-id" }),
    source_author: None,
    adapter_id: HONGGUO_JSON_ID,
    adapter_version: "0.1.0",
    fidelity: None,
    imported_at_ms: None,
    extensions: [
      {
        platform: @sem.HONGGUO_PLATFORM,
        payload_type: @sem.HONGGUO_EXT_DOC,
        version: 1U,
        data: @utf8.encode("{\"envelope\":\"web\",\"root_extra\":{\"msg\":\"native\"},\"root_order\":[\"msg\",\"data\"],\"data_extra\":{},\"data_order\":[]}"),
      },
      {
        platform: @sem.HONGGUO_PLATFORM,
        payload_type: @sem.HONGGUO_EXT_SKIPPED,
        version: 1U,
        data: @utf8.encode("{\"items\":[{\"index\":1,\"item\":{\"skip\":\"native\"}}]}"),
      },
    ],
  }
  let (restored_origin, _) = @dan_any.build_restored_origin(
    platform="hongguo",
    format="hongguo.json",
    adapter_id=HONGGUO_JSON_ID,
    adapter_version="0.1.0",
    restored=record,
  )
  let foreign_origin : @v3.OriginRecord = {
    id: "foreign-origin",
    platform: "foreign",
    format: "foreign.json",
    source_media: Some({ platform: "foreign", media_id: "foreign-media" }),
    source_danmaku: Some({ domain: "foreign", id: "foreign-rec-1" }),
    source_author: None,
    adapter_id: "dan_any.adapter.foreign",
    adapter_version: "0.1.0",
    fidelity: None,
    imported_at_ms: None,
    extensions: [
      {
        platform: "foreign",
        payload_type: @sem.HONGGUO_EXT_DOC,
        version: 1U,
        data: @utf8.encode("{\"envelope\":\"web\",\"root_extra\":{\"msg\":\"foreign\"},\"root_order\":[\"msg\",\"data\"],\"data_extra\":{},\"data_order\":[]}"),
      },
      {
        platform: "foreign",
        payload_type: @sem.HONGGUO_EXT_SKIPPED,
        version: 1U,
        data: @utf8.encode("{\"items\":[{\"index\":1,\"item\":{\"skip\":\"foreign\"}}]}"),
      },
    ],
  }
  let transformer : &@adapter_api.DanmakuTransformer = HongguoJsonTransformer::new()
  @contract.assert_origin_order_invariant(
    transformer,
    record,
    native_origin,
    restored_origin,
    foreign_origin,
  )
}

///|
test "contract：hongguo 无官方 ID 往返稳定" {
  let adapter : &@adapter_api.DanmakuAdapter = HongguoJsonAdapter::new()
  let transformer : &@adapter_api.DanmakuTransformer = HongguoJsonTransformer::new()
  let input = @utf8.encode(
    "{\"isSuccess\":true,\"data\":{\"items\":[{\"id\":\"\",\"content\":\"no-id hongguo\",\"offset_time_ms\":\"1000\"}],\"has_more\":false}}",
  )
  @contract.assert_no_id_roundtrip_stable(adapter, transformer, input)
}
