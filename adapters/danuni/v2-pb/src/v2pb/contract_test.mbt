///|
fn contract_v2_pb_bytes() -> Bytes raise {
  let resp : @danuniv1.ListDanResponse = {
    danmakus: [
      {
        soid: "123456@bili",
        dmid: "contract-pb-dmid-1",
        progress: 65000,
        mode: @danuniv1.MODE_NORMAL_UNSPECIFIED,
        fontsize: 25,
        color: 16777215,
        sender_id: "midhash-x@bili",
        content: "PB 契约样本",
        ctime: Some(@protobuf.Timestamp::{ seconds: 1672574400L, nanos: 0, }),
        weight: 8,
        pool: @danuniv1.POOL_SUB,
        attr: ["Protect"],
        platform: Some("bili"),
        extra_v1: None,
        extra: Some("{\"danuni\":{\"merge\":{\"count\":2}}}"),
      },
    ],
  }
  let buf : @buffer.Buffer = Buffer()
  resp.write(buf)
  buf.to_bytes()
}

///|
test "contract：danuni v2-pb 导入批次契约" {
  let adapter : &@adapter_api.DanmakuAdapter = DanuniV2PbAdapter::new()
  let batch = @adapter_api.DanmakuAdapter::import_bytes(
    adapter,
    contract_v2_pb_bytes(),
    @identity.DeterministicRecordIdProvider::new(1700000000000L),
  )
  @contract.assert_bundle_contract(batch)
}

///|
test "contract：danuni v2-pb 原生往返" {
  let adapter : &@adapter_api.DanmakuAdapter = DanuniV2PbAdapter::new()
  let transformer : &@adapter_api.DanmakuTransformer = DanuniV2PbTransformer::new()
  @contract.assert_native_roundtrip(
    adapter,
    transformer,
    contract_v2_pb_bytes(),
  )
}

///|
test "contract：danuni v2-pb 多来源顺序无关" {
  let foreign_bundle = @contract.sample_foreign_bundle()
  let record = foreign_bundle.records[0]
  let native_origin : @v3.OriginRecord = {
    id: "native-origin",
    platform: "bili",
    format: "danuni.v2.binpb",
    source_media: None,
    source_danmaku: Some({ domain: "bili", id: "native-soid" }),
    source_author: None,
    adapter_id: DANUNI_V2_PB_ID,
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
    format="danuni.v2.binpb",
    adapter_id=DANUNI_V2_PB_ID,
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
  let transformer : &@adapter_api.DanmakuTransformer = DanuniV2PbTransformer::new()
  @contract.assert_origin_order_invariant(
    transformer,
    record,
    native_origin,
    restored_origin,
    foreign_origin,
  )
}
