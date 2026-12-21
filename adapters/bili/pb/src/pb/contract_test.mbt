///|
test "contract：bili-pb 导入批次契约" {
  let adapter : &@adapter_api.DanmakuAdapter = @pb.BiliPbAdapter::new()
  let idp : &@identity.RecordIdProvider = @identity.DeterministicRecordIdProvider::new(
    1700000000000L,
  )
  let batch = adapter.import_bytes(seg_sample_bytes(), idp)
  @contract.assert_bundle_contract(batch)
}

///|
test "contract：bili-pb 原生往返" {
  let adapter : &@adapter_api.DanmakuAdapter = @pb.BiliPbAdapter::new()
  let transformer : &@adapter_api.DanmakuTransformer = @pb.BiliPbTransformer::new()
  @contract.assert_native_roundtrip(adapter, transformer, seg_sample_bytes())
}

///|
test "contract：bili-pb 内嵌还原往返" {
  let adapter : &@adapter_api.DanmakuAdapter = @pb.BiliPbAdapter::new()
  let transformer : &@adapter_api.DanmakuTransformer = @pb.BiliPbTransformer::new()
  @contract.assert_restored_roundtrip(
    adapter,
    transformer,
    @contract.sample_foreign_bundle(),
  )
}

///|
test "contract：bili-pb Lossy 与 Pure 模式" {
  let adapter : &@adapter_api.DanmakuAdapter = @pb.BiliPbAdapter::new()
  let lossy : &@adapter_api.DanmakuTransformer = @pb.BiliPbTransformer::with_options(
    true,
    @adapter_api.ExportEmbedPolicy::Lossy,
  )
  let pure : &@adapter_api.DanmakuTransformer = @pb.BiliPbTransformer::with_options(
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
test "contract：bili-pb 多来源顺序无关" {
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
    adapter_id=@pb.BILI_PB_ID,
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
  let transformer : &@adapter_api.DanmakuTransformer = @pb.BiliPbTransformer::new()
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
    source_media: Some({ platform: "bili", media_id: "native-media-1" }),
    adapter_id: @pb.BILI_PB_ID,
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
fn contract_no_id_pb() -> Bytes raise {
  let mk = fn(content : String, progress : Int) -> @bilidm.DanmakuElem {
    let e : @bilidm.DanmakuElem = Default::default()
    e.content = content
    e.progress = progress
    e.mode = 1
    e.fontsize = 25
    e.color = 16777215U
    e.ctime = 1600000000L
    e.oid = 1176840L
    e
  }
  let reply : @bilidm.DmSegMobileReply = Default::default()
  reply.elems = [mk("无 id 甲", 1000), mk("无 id 乙", 2000)]
  let buf : @buffer.Buffer = Buffer()
  reply.write(buf)
  buf.to_bytes()
}

///|
test "contract：bili-pb 无官方 ID 往返稳定" {
  let adapter : &@adapter_api.DanmakuAdapter = @pb.BiliPbAdapter::new()
  let transformer : &@adapter_api.DanmakuTransformer = @pb.BiliPbTransformer::new()
  @contract.assert_no_id_roundtrip_stable(
    adapter,
    transformer,
    contract_no_id_pb(),
  )
}
