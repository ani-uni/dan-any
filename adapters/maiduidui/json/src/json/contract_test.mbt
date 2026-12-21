///|
test "contract：maiduidui 导入批次契约" {
  let adapter = MaiduiduiJsonAdapter::new()
  let input = @utf8.encode(real_envelope)
  let batch = @adapter_api.DanmakuAdapter::import_bytes(
    adapter,
    input,
    @identity.DeterministicRecordIdProvider::new(1700000000000L),
  )
  @contract.assert_bundle_contract(batch)
}

///|
test "contract：maiduidui 原生往返" {
  let adapter = MaiduiduiJsonAdapter::new()
  let transformer = MaiduiduiJsonTransformer::new()
  @contract.assert_native_roundtrip(
    adapter,
    transformer,
    @utf8.encode(real_envelope),
  )
}

///|
test "contract：maiduidui 内嵌还原往返" {
  let adapter = MaiduiduiJsonAdapter::new()
  let transformer = MaiduiduiJsonTransformer::new()
  @contract.assert_restored_roundtrip(
    adapter,
    transformer,
    @contract.sample_foreign_bundle(),
  )
}

///|
test "contract：maiduidui Lossy 与 Pure 模式" {
  let adapter = MaiduiduiJsonAdapter::new()
  let lossy = MaiduiduiJsonTransformer::with_options(
    @adapter_api.ExportEmbedPolicy::Lossy,
  )
  let pure = MaiduiduiJsonTransformer::with_options(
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
test "contract：maiduidui 多来源顺序无关" {
  let foreign_bundle = @contract.sample_foreign_bundle()
  let record = foreign_bundle.records[0]
  let native_origin : @v3.OriginRecord = {
    id: "native-origin",
    meta_index: 0U,
    source_danmaku: Some({ domain: "maiduidui", id: "native-uuid" }),
    source_author: None,
    fidelity: None,
    imported_at_ms: None,
    extensions: [],
    platform_id: "",
  }
  let (restored_origin, _) = @dan_any.build_restored_origin(
    platform="maiduidui",
    format="maiduidui.json",
    adapter_id=MAIDUIDUI_JSON_ID,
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
  let transformer = MaiduiduiJsonTransformer::new()
  @contract.assert_origin_order_invariant(
    transformer,
    record,
    native_origin,
    restored_origin,
    foreign_origin,
    origin_metas=[
  {
    platform: "maiduidui",
    format: "maiduidui.json",
    source_media: None,
    adapter_id: MAIDUIDUI_JSON_ID,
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
