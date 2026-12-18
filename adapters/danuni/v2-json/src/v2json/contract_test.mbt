///|
fn contract_v2_json_bytes() -> Bytes {
  @utf8.encode(
    "[{\"SOID\":\"123456@bili\",\"progress\":65000,\"mode\":0,\"fontsize\":25,\"color\":16777215,\"senderID\":\"midhash-x@bili\",\"content\":\"契约样本\",\"ctime\":\"2023-01-01T12:00:00.000Z\",\"weight\":8,\"pool\":1,\"attr\":[\"Protect\"],\"platform\":\"bili\",\"extra\":{\"danuni\":{\"merge\":{\"count\":2}}},\"DMID\":\"contract-dmid-1\"}]",
  )
}

///|
test "contract：danuni v2-json 导入批次契约" {
  let adapter : &@adapter_api.DanmakuAdapter = DanuniV2JsonAdapter::new()
  let batch = @adapter_api.DanmakuAdapter::import_bytes(
    adapter,
    contract_v2_json_bytes(),
    @identity.DeterministicRecordIdProvider::new(1700000000000L),
  )
  @contract.assert_bundle_contract(batch)
}

///|
test "contract：danuni v2-json 原生往返" {
  let adapter : &@adapter_api.DanmakuAdapter = DanuniV2JsonAdapter::new()
  let transformer : &@adapter_api.DanmakuTransformer = DanuniV2JsonTransformer::new()
  @contract.assert_native_roundtrip(
    adapter,
    transformer,
    contract_v2_json_bytes(),
  )
}

///|
test "contract：danuni v2-json 多来源顺序无关" {
  let foreign_bundle = @contract.sample_foreign_bundle()
  let record = foreign_bundle.records[0]
  let native_origin : @v3.OriginRecord = {
    id: "native-origin",
    platform: "bili",
    format: "danuni.v2.json",
    source_media: None,
    source_danmaku: Some({ domain: "bili", id: "native-soid" }),
    source_author: None,
    adapter_id: DANUNI_V2_JSON_ID,
    adapter_version: "0.1.0",
    fidelity: None,
    imported_at_ms: None,
    extensions: [
      {
        platform: "bili",
        payload_type: "danuni.v2.extra",
        version: 1U,
        data: @utf8.encode("{\"danuni\":{\"native\":true}}"),
      },
      {
        platform: "bili",
        payload_type: "danuni.v2.attr",
        version: 1U,
        data: @utf8.encode("[\"Protect\"]"),
      },
      {
        platform: "bili",
        payload_type: "danuni.v2.platform",
        version: 1U,
        data: @utf8.encode("bili"),
      },
    ],
  }
  let (restored_origin, _) = @dan_any.build_restored_origin(
    platform="bili",
    format="danuni.v2.json",
    adapter_id=DANUNI_V2_JSON_ID,
    adapter_version="0.1.0",
    restored=record,
  )
  let foreign_origin : @v3.OriginRecord = {
    id: "foreign-origin",
    platform: "foreign",
    format: "foreign.json",
    source_media: None,
    source_danmaku: Some({ domain: "foreign", id: "foreign-soid" }),
    source_author: None,
    adapter_id: "dan_any.adapter.foreign",
    adapter_version: "0.1.0",
    fidelity: None,
    imported_at_ms: None,
    extensions: [
      {
        platform: "foreign",
        payload_type: "danuni.v2.extra",
        version: 1U,
        data: @utf8.encode("{\"danuni\":{\"foreign\":true}}"),
      },
      {
        platform: "foreign",
        payload_type: "danuni.v2.attr",
        version: 1U,
        data: @utf8.encode("[\"FromLive\"]"),
      },
      {
        platform: "foreign",
        payload_type: "danuni.v2.platform",
        version: 1U,
        data: @utf8.encode("foreign"),
      },
    ],
  }
  let transformer : &@adapter_api.DanmakuTransformer = DanuniV2JsonTransformer::new()
  @contract.assert_origin_order_invariant(
    transformer,
    record,
    native_origin,
    restored_origin,
    foreign_origin,
  )
}
