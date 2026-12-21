// 统一适配器契约测试（@contract）。
///|
fn doc_ext(marker : String) -> @v3.ExtensionPayload {
  {
    payload_type: @sem.XIGUA_EXT_DOC,
    data: @utf8.encode("{\"start_time\":\"" + marker + "\"}"),
  }
}

///|
fn contract_origins(
  rec : @v3.DanmakuRecord,
  platform : String,
  format : String,
) -> (@v3.OriginRecord, @v3.OriginRecord, @v3.OriginRecord, Array[@v3.OriginMeta]) {
  let native_origin : @v3.OriginRecord = {
    id: @identity.origin_id_v1(
      platform,
      media_id="contract-media",
      danmaku_id="contract-native",
      author_id="anonymous",
    ),
    meta_index: 0U,
    source_danmaku: Some({ domain: platform, id: "contract-native" }),
    source_author: Some({ domain: platform, id: "anonymous" }),
    fidelity: None,
    imported_at_ms: None,
    extensions: [doc_ext("native-doc")],
    platform_id: "",
  }
  let (restored_origin, _) = @dan_any.build_restored_origin(
    platform=platform,
    format=format,
    adapter_id="dan_any.adapter.contract",
    adapter_version="0.1.0",
    restored=rec,
    media_id="contract-media",
    ordinal=0,
  )
  let foreign_origin : @v3.OriginRecord = {
    id: @identity.origin_id_v1(
      "foreign",
      media_id="foreign-media",
      danmaku_id=rec.id,
      author_id="u-foreign",
    ),
    meta_index: 1U,
    source_danmaku: Some({ domain: "foreign", id: rec.id }),
    source_author: Some({ domain: "foreign", id: "u-foreign" }),
    fidelity: None,
    imported_at_ms: None,
    extensions: [doc_ext("foreign-doc")],
    platform_id: "",
  }
  let origin_metas : Array[@v3.OriginMeta] = [
  {
    platform: platform,
    format: format,
    source_media: Some({ platform, media_id: "contract-media" }),
    adapter_id: "dan_any.adapter.contract",
    adapter_version: "0.1.0",
    default_fidelity: None,
    extensions: [],
  },
  {
    platform: "foreign",
    format: "foreign.json",
    source_media: Some({ platform: "foreign", media_id: "foreign-media" }),
    adapter_id: "dan_any.adapter.contract.foreign",
    adapter_version: "0.1.0",
    default_fidelity: None,
    extensions: [],
  }
  ]
  (native_origin, restored_origin, foreign_origin, origin_metas)
}

///|
fn contract_origin_order(
  transformer : &@adapter_api.DanmakuTransformer,
) -> Unit raise {
  let foreign = @contract.sample_foreign_bundle()
  let rec = foreign.records[0]
  let (native_origin, restored_origin, foreign_origin, origin_metas) = contract_origins(
    rec,
    "xigua",
    "xigua.json",
  )
  @contract.assert_origin_order_invariant(
    transformer,
    rec,
    native_origin,
    restored_origin,
    foreign_origin,
    origin_metas~,
  )
}

///|
test "contract：统一核心契约（import/export/restored/lossy/pure/order）" {
  let adapter : &@adapter_api.DanmakuAdapter = XiguaJsonAdapter::with_media_id("6551333775337325060")
  let embed : &@adapter_api.DanmakuTransformer = XiguaJsonTransformer::new()
  let input = @utf8.encode(real_segment)
  let idp = @identity.DeterministicRecordIdProvider::new(1700000000000L)
  let bundle = @adapter_api.DanmakuAdapter::import_bytes(adapter, input, idp)
  @contract.assert_bundle_contract(bundle)
  @contract.assert_native_roundtrip(adapter, embed, input)
  let foreign = @contract.sample_foreign_bundle()
  @contract.assert_restored_roundtrip(adapter, embed, foreign)
  let lossy : &@adapter_api.DanmakuTransformer = XiguaJsonTransformer::with_options(
    @adapter_api.ExportEmbedPolicy::Lossy,
  )
  let pure : &@adapter_api.DanmakuTransformer = XiguaJsonTransformer::with_options(
    @adapter_api.ExportEmbedPolicy::Pure,
  )
  @contract.assert_lossy_and_pure(adapter, lossy, pure, foreign)
  contract_origin_order(embed)
}

///|
test "contract：无官方 ID 往返稳定" {
  let adapter : &@adapter_api.DanmakuAdapter = XiguaJsonAdapter::with_media_id("6551333775337325060")
  let transformer : &@adapter_api.DanmakuTransformer = XiguaJsonTransformer::new()
  let input = @utf8.encode(
    "{\"start_time\":\"0\",\"end_time\":\"1\",\"count\":\"1\",\"data\":[{\"danmaku_id\":\"\",\"item_id\":\"6551333775337325060\",\"text\":\"no-id xigua\",\"offset_time\":\"1234\",\"text_color\":\"0xfdfdfd\",\"user_info\":{\"user_id\":\"7\"}}],\"base_resp\":{\"status_code\":0}}",
  )
  @contract.assert_no_id_roundtrip_stable(adapter, transformer, input)
}
