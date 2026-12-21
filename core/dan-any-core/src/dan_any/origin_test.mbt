///|
fn mk_test_record(id : String, text : String) -> @v3.DanmakuRecord {
  let d : @v3.Danmaku = {
    time: Some({ position_ms: 1000U, duration_ms: None }),
    author: None,
    classification: Some({ tags: [] }),
    appearance: Some({ placement: @v3.PLACEMENT_SCROLL_RTL, font: None }),
    content: Some({ body: @v3.DanmakuContent_Body::Text(text) }),
    send_time: None,
  }
  { id, data: Some(d), content_digest: Some(@digest.semantic_digest(d)) }
}

///|
fn mk_meta(platform : String, format : String) -> @v3.OriginMeta {
  {
    platform,
    format,
    source_media: None,
    adapter_id: "dan_any.adapter.test",
    adapter_version: "0.1.0",
    default_fidelity: Some({
      byte_fidelity: @v3.FIDELITY_EXACT_BYTE,
      semantic_fidelity: @v3.FIDELITY_EXACT_SEMANTIC,
      note: None,
    }),
    extensions: [],
  }
}

///|
fn mk_origin(
  id : String,
  meta_index : UInt,
  extensions : Array[@v3.ExtensionPayload],
) -> @v3.OriginRecord {
  {
    id,
    meta_index,
    source_danmaku: None,
    source_author: None,
    fidelity: None,
    imported_at_ms: None,
    extensions,
    platform_id: "",
  }
}

///|
test "build_restored_origin：标准恢复载体且剥离平台身份" {
  let rec = mk_test_record("ext-rec-1", "hello")
  let (origin, link) = build_restored_origin(
    platform="lanerc",
    format="lanerc.json",
    adapter_id="dan_any.adapter.lanerc-json",
    adapter_version="0.1.0",
    restored=rec,
    media_id="m1",
    ordinal=3,
    extra_extensions=[],
  )
  assert_true(is_restored_origin(origin))
  assert_true(origin.source_danmaku is None)
  assert_true(origin.source_author is None)
  assert_true(@json_ext.read_platform_id(origin) is None)
  assert_eq(
    origin.id,
    @identity.origin_id_v1(
      "lanerc",
      media_id="m1",
      danmaku_id="restored:ext-rec-1",
      author_id="anonymous",
    ),
  )
  assert_eq(link.record_id, "ext-rec-1")
  assert_eq(link.origins.length(), 1)
  assert_eq(link.origins[0].origin_id, origin.id)
}

///|
test "select_primary_origins：按 Native > Restored > Foreign 与顺序无关" {
  let metas = [mk_meta("demo", "demo.json"), mk_meta("other", "other.json")]
  let native_o = mk_origin("o-native", 0U, [])
  let restored_o = mk_origin("o-restored", 0U, [
    make_restored_carrier_ext("demo", "dan_any"),
  ])
  let foreign_o = mk_origin("o-foreign", 1U, [])
  let perms : Array[Array[@v3.OriginAttachment]] = [
    [
      { origin_id: "o-foreign", locator: None, raw: None },
      { origin_id: "o-restored", locator: None, raw: None },
      { origin_id: "o-native", locator: None, raw: None },
    ],
    [
      { origin_id: "o-native", locator: None, raw: None },
      { origin_id: "o-foreign", locator: None, raw: None },
      { origin_id: "o-restored", locator: None, raw: None },
    ],
    [
      { origin_id: "o-restored", locator: None, raw: None },
      { origin_id: "o-native", locator: None, raw: None },
      { origin_id: "o-foreign", locator: None, raw: None },
    ],
  ]
  for atts in perms {
    let batch : @v3.DanmakuBundle = {
      records: [mk_test_record("r1", "a")],
      origins: [foreign_o, restored_o, native_o],
      origin_links: [{ record_id: "r1", origins: atts }],
      attachments: [],
      preservation: None,
      weight_signals: [],
      relations: [],
      merge_groups: [],
      header: None,
      dedupe_report: None,
      origin_metas: metas,
    }
    let selected = select_primary_origins(batch, "demo", "demo.json")
    assert_eq(selected.get("r1").map(o => o.id), Some("o-native"))
  }
  // 无 Native 时 Restored 优先于 Foreign
  let batch2 : @v3.DanmakuBundle = {
    records: [mk_test_record("r1", "a")],
    origins: [foreign_o, restored_o],
    origin_links: [
      {
        record_id: "r1",
        origins: [
          { origin_id: "o-foreign", locator: None, raw: None },
          { origin_id: "o-restored", locator: None, raw: None },
        ],
      },
    ],
    attachments: [],
    preservation: None,
    weight_signals: [],
    relations: [],
    merge_groups: [],
    header: None,
    dedupe_report: None,
    origin_metas: metas,
  }
  let selected2 = select_primary_origins(batch2, "demo", "demo.json")
  assert_eq(selected2.get("r1").map(o => o.id), Some("o-restored"))
}

///|
test "resolve_carrier_action：覆盖 Native/Restored/Foreign × Embed/Lossy/Pure 与升级有损" {
  let native_ok = mk_origin("o1", 0U, [])
  let native_upgrade_lossy : @v3.OriginRecord = {
    ..native_ok,
    fidelity: Some({
      byte_fidelity: @v3.FIDELITY_EXACT_BYTE,
      semantic_fidelity: @v3.FIDELITY_PARTIAL,
      note: None,
    }),
    extensions: [
      {
        payload_type: UPGRADE_TIP_TYPE,
        data: @utf8.encode("{}"),
      },
    ],
  }
  assert_eq(
    resolve_carrier_action(Some(native_ok), OriginKind::Native, @adapter_api.ExportEmbedPolicy::Embed),
    CarrierAction::Omit,
  )
  assert_eq(
    resolve_carrier_action(Some(native_upgrade_lossy), OriginKind::Native, @adapter_api.ExportEmbedPolicy::Embed),
    CarrierAction::Lossy,
  )
  assert_eq(
    resolve_carrier_action(Some(native_upgrade_lossy), OriginKind::Native, @adapter_api.ExportEmbedPolicy::Pure),
    CarrierAction::Omit,
  )
  assert_eq(
    resolve_carrier_action(None, OriginKind::Restored, @adapter_api.ExportEmbedPolicy::Embed),
    CarrierAction::Embed,
  )
  assert_eq(
    resolve_carrier_action(None, OriginKind::Restored, @adapter_api.ExportEmbedPolicy::Lossy),
    CarrierAction::Lossy,
  )
  assert_eq(
    resolve_carrier_action(None, OriginKind::Foreign, @adapter_api.ExportEmbedPolicy::Pure),
    CarrierAction::Omit,
  )
}
