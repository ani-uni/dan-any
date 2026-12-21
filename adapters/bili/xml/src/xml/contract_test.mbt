///|
test "contract：bili-xml 导入批次契约" {
  let adapter : &@adapter_api.DanmakuAdapter = @xml.BiliXmlAdapter::new()
  let idp : &@identity.RecordIdProvider = @identity.DeterministicRecordIdProvider::new(
    1700000000000L,
  )
  let batch = adapter.import_bytes(@utf8.encode(xml_sample()), idp)
  @contract.assert_bundle_contract(batch)
}

///|
test "contract：bili-xml 原生往返" {
  let adapter : &@adapter_api.DanmakuAdapter = @xml.BiliXmlAdapter::new()
  let transformer : &@adapter_api.DanmakuTransformer = @xml.BiliXmlTransformer::new()
  @contract.assert_native_roundtrip(
    adapter,
    transformer,
    @utf8.encode(xml_sample()),
  )
}

///|
test "contract：bili-xml 内嵌还原往返" {
  let adapter : &@adapter_api.DanmakuAdapter = @xml.BiliXmlAdapter::new()
  let transformer : &@adapter_api.DanmakuTransformer = @xml.BiliXmlTransformer::new()
  @contract.assert_restored_roundtrip(
    adapter,
    transformer,
    @contract.sample_foreign_bundle(),
  )
}

///|
test "contract：bili-xml Lossy 与 Pure 模式" {
  let adapter : &@adapter_api.DanmakuAdapter = @xml.BiliXmlAdapter::new()
  let lossy : &@adapter_api.DanmakuTransformer = @xml.BiliXmlTransformer::with_options(
    true,
    @adapter_api.ExportEmbedPolicy::Lossy,
  )
  let pure : &@adapter_api.DanmakuTransformer = @xml.BiliXmlTransformer::with_options(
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
test "contract：bili-xml 多来源顺序无关" {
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
    format="bili.xml",
    adapter_id=@xml.BILI_XML_ID,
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
  let transformer : &@adapter_api.DanmakuTransformer = @xml.BiliXmlTransformer::new()
  @contract.assert_origin_order_invariant(
    transformer,
    record,
    native_origin,
    restored_origin,
    foreign_origin,
    origin_metas=[
  {
    platform: "bili",
    format: "bili.xml",
    source_media: Some({ platform: "bili", media_id: "native-media-1" }),
    adapter_id: @xml.BILI_XML_ID,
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

///|
test "contract：bili-xml 无官方 ID 往返稳定" {
  let adapter : &@adapter_api.DanmakuAdapter = @xml.BiliXmlAdapter::new()
  let transformer : &@adapter_api.DanmakuTransformer = @xml.BiliXmlTransformer::new()
  let sample = "<?xml version=\"1.0\" encoding=\"UTF-8\"?><i><chatid>1176840</chatid><d p=\"15.50,1,25,16777215,1516810212,0,f5b70f3d,0,10\">无官方 ID 弹幕 A</d><d p=\"15.50,1,25,16777215,1516810212,0,f5b70f3d,0,10\">无官方 ID 弹幕 A</d></i>"
  @contract.assert_no_id_roundtrip_stable(
    adapter,
    transformer,
    @utf8.encode(sample),
  )
}
