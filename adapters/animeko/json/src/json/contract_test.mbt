///|
test "contract：animeko 导入批次契约" {
  let adapter : &@adapter_api.DanmakuAdapter = AnimekoJsonAdapter::new()
  let batch = @adapter_api.DanmakuAdapter::import_bytes(
    adapter,
    @utf8.encode(@json.animeko_response_sample()),
    @identity.DeterministicRecordIdProvider::new(1700000000000L),
  )
  @contract.assert_bundle_contract(batch)
}

///|
test "contract：animeko 原生往返" {
  let adapter : &@adapter_api.DanmakuAdapter = AnimekoJsonAdapter::new()
  let transformer : &@adapter_api.DanmakuTransformer = AnimekoJsonTransformer::new()
  @contract.assert_native_roundtrip(
    adapter,
    transformer,
    @utf8.encode(@json.animeko_response_sample()),
  )
}

///|
test "contract：animeko 内嵌还原往返" {
  let adapter : &@adapter_api.DanmakuAdapter = AnimekoJsonAdapter::new()
  let transformer : &@adapter_api.DanmakuTransformer = AnimekoJsonTransformer::new()
  @contract.assert_restored_roundtrip(
    adapter,
    transformer,
    @contract.sample_foreign_bundle(),
  )
}

///|
test "contract：animeko Lossy 与 Pure 模式" {
  let adapter : &@adapter_api.DanmakuAdapter = AnimekoJsonAdapter::new()
  let lossy : &@adapter_api.DanmakuTransformer = AnimekoJsonTransformer::with_options(
    @adapter_api.ExportEmbedPolicy::Lossy,
  )
  let pure : &@adapter_api.DanmakuTransformer = AnimekoJsonTransformer::with_options(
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
test "contract：animeko 多来源顺序无关" {
  let foreign_bundle = @contract.sample_foreign_bundle()
  let record = foreign_bundle.records[0]
  let native_origin : @v3.OriginRecord = {
    id: "native-origin",
    meta_index: 0U,
    source_danmaku: Some({ domain: "animeko", id: "native-id" }),
    source_author: Some({ domain: "animeko", id: "anonymous" }),
    fidelity: None,
    imported_at_ms: None,
    extensions: [],
    platform_id: "",
  }
  let (restored_origin, _) = @dan_any.build_restored_origin(
    platform="animeko",
    format="animeko.json",
    adapter_id=ANIMEKO_JSON_ID,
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
  let transformer : &@adapter_api.DanmakuTransformer = AnimekoJsonTransformer::new()
  @contract.assert_origin_order_invariant(
    transformer,
    record,
    native_origin,
    restored_origin,
    foreign_origin,
    origin_metas=[
  {
    platform: "animeko",
    format: "animeko.json",
    source_media: Some({ platform: "animeko", media_id: "native-media" }),
    adapter_id: ANIMEKO_JSON_ID,
    adapter_version: "0.1.0",
    default_fidelity: None,
    extensions: [],
  },
  {
    platform: "foreign",
    format: "foreign.json",
    source_media: Some({ platform: "foreign", media_id: "foreign-media" }),
    adapter_id: "dan_any.adapter.foreign",
    adapter_version: "0.1.0",
    default_fidelity: None,
    extensions: [],
  }
  ],
  )
}
