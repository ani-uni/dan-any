///|
test "contract：aiyifan 导入批次契约" {
  let adapter : &@adapter_api.DanmakuAdapter = AiyifanJsonAdapter::new()
  let input = @utf8.encode(@json.aiyifan_web_sample())
  let batch = @adapter_api.DanmakuAdapter::import_bytes(
    adapter,
    input,
    @identity.DeterministicRecordIdProvider::new(1700000000000L),
  )
  @contract.assert_bundle_contract(batch)
}

///|
test "contract：aiyifan 原生往返" {
  let adapter : &@adapter_api.DanmakuAdapter = AiyifanJsonAdapter::new()
  let transformer : &@adapter_api.DanmakuTransformer = AiyifanJsonTransformer::new()
  @contract.assert_native_roundtrip(
    adapter,
    transformer,
    @utf8.encode(@json.aiyifan_web_sample()),
  )
}

///|
test "contract：aiyifan 内嵌还原往返" {
  let adapter : &@adapter_api.DanmakuAdapter = AiyifanJsonAdapter::new()
  let transformer : &@adapter_api.DanmakuTransformer = AiyifanJsonTransformer::new()
  @contract.assert_restored_roundtrip(
    adapter,
    transformer,
    @contract.sample_foreign_bundle(),
  )
}

///|
test "contract：aiyifan Lossy 与 Pure 模式" {
  let adapter : &@adapter_api.DanmakuAdapter = AiyifanJsonAdapter::new()
  let lossy : &@adapter_api.DanmakuTransformer = AiyifanJsonTransformer::with_options(
    @adapter_api.ExportEmbedPolicy::Lossy,
  )
  let pure : &@adapter_api.DanmakuTransformer = AiyifanJsonTransformer::with_options(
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
test "contract：aiyifan 多来源顺序无关" {
  let foreign_bundle = @contract.sample_foreign_bundle()
  let record = foreign_bundle.records[0]
  let native_origin : @v3.OriginRecord = {
    id: "native-origin",
    meta_index: 0U,
    source_danmaku: Some({ domain: "aiyifan", id: "native-guid" }),
    source_author: Some({ domain: "aiyifan", id: "anonymous" }),
    fidelity: None,
    imported_at_ms: None,
    extensions: [
      {
        payload_type: @sem.AIYIFAN_EXT_DOC,
        data: @utf8.encode("{\"ret\":201,\"msg\":\"native\"}"),
      },
    ],
    platform_id: "",
  }
  let (restored_origin, _) = @dan_any.build_restored_origin(
    platform="aiyifan",
    format="aiyifan.json",
    adapter_id=AIYIFAN_JSON_ID,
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
    extensions: [
      { payload_type: @sem.AIYIFAN_EXT_DOC,
        data: @utf8.encode("{\"ret\":500,\"msg\":\"foreign\"}"),
      },
    ],
    platform_id: "",
  }
  let transformer : &@adapter_api.DanmakuTransformer = AiyifanJsonTransformer::new()
  @contract.assert_origin_order_invariant(
    transformer,
    record,
    native_origin,
    restored_origin,
    foreign_origin,
    origin_metas=[
  {
    platform: "aiyifan",
    format: "aiyifan.json",
    source_media: Some({ platform: "aiyifan", media_id: "native-media" }),
    adapter_id: AIYIFAN_JSON_ID,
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
