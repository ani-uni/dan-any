///|
fn contract_native_bytes() -> Bytes {
  let bi = build_bullet([
    (1, "1626608551914007805"),
    (2, "嗯这不是蓝精灵吗"),
    (3, "0"),
    (6, "1"),
    (7, "14"),
    (8, "ffffff"),
    (9, "5"),
    (10, "0"),
    (11, "0"),
    (12, "0"),
    (13, "null"),
    (14, "2"),
    (15, "0"),
    (16, "0"),
    (18, "false"),
    (23, "0"),
    (26, "0"),
    (27, "false"),
    (28, "1"),
    (33, "3"),
    (41, "1"),
    (46, "0"),
    (60, "1626608551914"),
    (73, "0"),
  ])
  build_seg_from_hex([bi])
}

///|
test "contract：iqiyi-pb 导入批次契约" {
  let adapter : &@adapter_api.DanmakuAdapter = IqiyiPbAdapter::with_media_id("t")
  let idp : &@identity.RecordIdProvider = @identity.DeterministicRecordIdProvider::new(
    1700000000000L,
  )
  let batch = adapter.import_bytes(contract_native_bytes(), idp)
  @contract.assert_bundle_contract(batch)
}

///|
test "contract：iqiyi-pb 原生往返" {
  let adapter : &@adapter_api.DanmakuAdapter = IqiyiPbAdapter::with_media_id("t")
  let transformer : &@adapter_api.DanmakuTransformer = IqiyiPbTransformer::new()
  @contract.assert_native_roundtrip(
    adapter,
    transformer,
    contract_native_bytes(),
  )
}

///|
test "contract：iqiyi-pb 内嵌还原往返" {
  let adapter : &@adapter_api.DanmakuAdapter = IqiyiPbAdapter::new()
  let transformer : &@adapter_api.DanmakuTransformer = IqiyiPbTransformer::new()
  @contract.assert_restored_roundtrip(
    adapter,
    transformer,
    @contract.sample_foreign_bundle(),
  )
}

///|
test "contract：iqiyi-pb Lossy 与 Pure 模式" {
  let adapter : &@adapter_api.DanmakuAdapter = IqiyiPbAdapter::new()
  let lossy : &@adapter_api.DanmakuTransformer = IqiyiPbTransformer::with_options(
    @adapter_api.ExportEmbedPolicy::Lossy,
  )
  let pure : &@adapter_api.DanmakuTransformer = IqiyiPbTransformer::with_options(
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
test "contract：iqiyi-pb 多来源顺序无关" {
  let foreign_bundle = @contract.sample_foreign_bundle()
  let record = foreign_bundle.records[0]
  let native_origin : @v3.OriginRecord = {
    id: "native-origin",
    meta_index: 0U,
    source_danmaku: Some({ domain: "iqiyi", id: "native-cid" }),
    source_author: Some({ domain: "iqiyi", id: "native-uid" }),
    fidelity: None,
    imported_at_ms: None,
    extensions: [],
    platform_id: "",
  }
  let (restored_origin, _) = @dan_any.build_restored_origin(
    platform="iqiyi",
    format="iqiyi.pb",
    adapter_id="dan_any.adapter.iqiyi-pb",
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
  let transformer : &@adapter_api.DanmakuTransformer = IqiyiPbTransformer::new()
  @contract.assert_origin_order_invariant(
    transformer,
    record,
    native_origin,
    restored_origin,
    foreign_origin,
    origin_metas=[
  {
    platform: "iqiyi",
    format: "iqiyi.pb",
    source_media: Some({ platform: "iqiyi", media_id: "native-media-1" }),
    adapter_id: "dan_any.adapter.iqiyi-pb",
    adapter_version: "0.1.0",
    default_fidelity: None,
    extensions: [],
  },
  {
    platform: "foreign",
    format: "foreign.json",
    source_media: Some({ platform: "foreign", media_id: "foreign-media-999" }),
    adapter_id: "dan_any.adapter.foreign",
    adapter_version: "0.1.0",
    default_fidelity: None,
    extensions: [],
  }
  ],
  )
}
