///|
test "contract：bili-pb-bstar 导入批次契约" {
  let adapter : &@adapter_api.DanmakuAdapter = BiliPbBstarAdapter::new()
  let idp : &@identity.RecordIdProvider = @identity.DeterministicRecordIdProvider::new(
    1700000000000L,
  )
  let batch = adapter.import_bytes(real_sample(), idp)
  @contract.assert_bundle_contract(batch)
}

///|
test "contract：bili-pb-bstar 原生往返" {
  let adapter : &@adapter_api.DanmakuAdapter = BiliPbBstarAdapter::new()
  let transformer : &@adapter_api.DanmakuTransformer = BiliPbBstarTransformer::new()
  @contract.assert_native_roundtrip(adapter, transformer, real_sample())
}

///|
test "contract：bili-pb-bstar 内嵌还原往返" {
  let adapter : &@adapter_api.DanmakuAdapter = BiliPbBstarAdapter::new()
  let transformer : &@adapter_api.DanmakuTransformer = BiliPbBstarTransformer::new()
  @contract.assert_restored_roundtrip(
    adapter,
    transformer,
    @contract.sample_foreign_bundle(),
  )
}

///|
test "contract：bili-pb-bstar Lossy 与 Pure 模式" {
  let adapter : &@adapter_api.DanmakuAdapter = BiliPbBstarAdapter::new()
  let lossy : &@adapter_api.DanmakuTransformer = BiliPbBstarTransformer::with_options(
    true,
    @adapter_api.ExportEmbedPolicy::Lossy,
  )
  let pure : &@adapter_api.DanmakuTransformer = BiliPbBstarTransformer::with_options(
    true,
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
test "contract：bili-pb-bstar 多来源顺序无关" {
  let foreign_bundle = @contract.sample_foreign_bundle()
  let record = foreign_bundle.records[0]
  let native_origin : @v3.OriginRecord = {
    id: "native-origin",
    meta_index: 0U,
    source_danmaku: Some({ domain: "bili", id: "native-dmid" }),
    source_author: Some({ domain: "bili", id: "native-mid" }),
    fidelity: None,
    imported_at_ms: None,
    extensions: [],
    platform_id: "",
  }
  let (restored_origin, _) = @dan_any.build_restored_origin(
    platform="bili",
    format="bili.pb",
    adapter_id="dan_any.adapter.bili-pb",
    adapter_version="0.1.0",
    restored=record,
  )
  let foreign_origin : @v3.OriginRecord = {
    id: "foreign-origin",
    meta_index: 1U,
    source_danmaku: Some({ domain: "foreign", id: "foreign-rec-1" }),
    source_author: Some({ domain: "foreign", id: "u-foreign" }),
    fidelity: None,
    imported_at_ms: None,
    extensions: [],
    platform_id: "",
  }
  let transformer : &@adapter_api.DanmakuTransformer = BiliPbBstarTransformer::new()
  @contract.assert_origin_order_invariant(
    transformer,
    record,
    native_origin,
    restored_origin,
    foreign_origin,
    origin_metas=[
  {
    platform: "bili",
    format: "bili.pb",
    source_media: None,
    adapter_id: "dan_any.adapter.bili-pb",
    adapter_version: "0.1.0",
    default_fidelity: None,
    extensions: [],
  },
  {
    platform: "foreign",
    format: "foreign.json",
    source_media: None,
    adapter_id: "dan_any.adapter.foreign",
    adapter_version: "0.1.0",
    default_fidelity: None,
    extensions: [],
  }
  ],
  )
}
