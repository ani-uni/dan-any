///|
test "contract：leshi 导入批次契约" {
  let adapter : &@adapter_api.DanmakuAdapter = LeshiJsonAdapter::new()
  let batch = @adapter_api.DanmakuAdapter::import_bytes(
    adapter,
    @utf8.encode(real_segment),
    @identity.DeterministicRecordIdProvider::new(1700000000000L),
  )
  @contract.assert_bundle_contract(batch)
}

///|
test "contract：leshi 原生往返" {
  let adapter : &@adapter_api.DanmakuAdapter = LeshiJsonAdapter::new()
  let transformer : &@adapter_api.DanmakuTransformer = LeshiJsonTransformer::new()
  @contract.assert_native_roundtrip(
    adapter,
    transformer,
    @utf8.encode(real_segment),
  )
}

///|
test "contract：leshi 内嵌还原往返" {
  let adapter : &@adapter_api.DanmakuAdapter = LeshiJsonAdapter::new()
  let transformer : &@adapter_api.DanmakuTransformer = LeshiJsonTransformer::new()
  @contract.assert_restored_roundtrip(
    adapter,
    transformer,
    @contract.sample_foreign_bundle(),
  )
}

///|
test "contract：leshi Lossy 与 Pure 模式" {
  let adapter : &@adapter_api.DanmakuAdapter = LeshiJsonAdapter::new()
  let lossy : &@adapter_api.DanmakuTransformer = LeshiJsonTransformer::with_options(
    @adapter_api.ExportEmbedPolicy::Lossy,
  )
  let pure : &@adapter_api.DanmakuTransformer = LeshiJsonTransformer::with_options(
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
test "contract：leshi 多来源顺序无关" {
  let foreign_bundle = @contract.sample_foreign_bundle()
  let record = foreign_bundle.records[0]
  let native_origin : @v3.OriginRecord = {
    id: "native-origin",
    platform: "leshi",
    format: "leshi.json",
    source_media: Some({ platform: "leshi", media_id: "native-media" }),
    source_danmaku: Some({ domain: "leshi", id: "native-id" }),
    source_author: None,
    adapter_id: LESHI_JSON_ID,
    adapter_version: "0.1.0",
    fidelity: None,
    imported_at_ms: None,
    extensions: [
      {
        platform: @sem.LESHI_PLATFORM,
        payload_type: @sem.LESHI_EXT_DOC,
        version: 1U,
        data: @utf8.encode("{\"envelope\":\"response\",\"root_extra\":{\"msg\":\"native\"},\"root_order\":[\"msg\",\"data\"],\"data_extra\":{},\"data_order\":[]}"),
      },
      {
        platform: @sem.LESHI_PLATFORM,
        payload_type: "leshi.skipped",
        version: 1U,
        data: @utf8.encode("{\"items\":[{\"index\":1,\"item\":{\"skip\":\"native\"}}]}"),
      },
    ],
  }
  let (restored_origin, _) = @dan_any.build_restored_origin(
    platform="leshi",
    format="leshi.json",
    adapter_id=LESHI_JSON_ID,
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
        payload_type: @sem.LESHI_EXT_DOC,
        version: 1U,
        data: @utf8.encode("{\"envelope\":\"response\",\"root_extra\":{\"msg\":\"foreign\"},\"root_order\":[\"msg\",\"data\"],\"data_extra\":{},\"data_order\":[]}"),
      },
      {
        platform: "foreign",
        payload_type: "leshi.skipped",
        version: 1U,
        data: @utf8.encode("{\"items\":[{\"index\":1,\"item\":{\"skip\":\"foreign\"}}]}"),
      },
    ],
  }
  let transformer : &@adapter_api.DanmakuTransformer = LeshiJsonTransformer::new()
  @contract.assert_origin_order_invariant(
    transformer,
    record,
    native_origin,
    restored_origin,
    foreign_origin,
  )
}

///|
test "contract：leshi 无官方 ID 往返稳定" {
  let adapter : &@adapter_api.DanmakuAdapter = LeshiJsonAdapter::new()
  let transformer : &@adapter_api.DanmakuTransformer = LeshiJsonTransformer::new()
  let input = @utf8.encode(
    "{\"code\":200,\"data\":{\"list\":[{\"uid\":1,\"start\":1,\"txt\":\"no-id leshi\",\"color\":\"FFFFFF\",\"font\":\"m\",\"type\":\"txt\",\"position\":4,\"addtime\":1795960009,\"from\":1,\"vip\":0,\"version\":\"0\",\"region\":\"CN\",\"appid\":0,\"sappid\":0,\"platid\":0}],\"user\":[]}}",
  )
  @contract.assert_no_id_roundtrip_stable(adapter, transformer, input)
}
