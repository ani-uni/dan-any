// dan_any 有损导出标记与有损重导入守卫测试。

///|
fn mk_text_record(id : String, text : String) -> @v3.DanmakuRecord {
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
fn record_text_of(r : @v3.DanmakuRecord) -> String? {
  match r.data {
    Some(d) =>
      match d.content {
        Some(c) =>
          match c.body {
            @v3.DanmakuContent_Body::Text(t) => Some(t)
            _ => None
          }
        None => None
      }
    None => None
  }
}

///|
fn lm_meta(
  platform : String,
  format : String,
  exts : Array[@v3.ExtensionPayload],
) -> @v3.OriginMeta {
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
    extensions: exts,
  }
}

///|
fn mk_bundle(
  records : Array[@v3.DanmakuRecord],
  metas : Array[@v3.OriginMeta],
) -> @v3.DanmakuBundle {
  {
    records,
    origins: [],
    origin_links: [],
    attachments: [],
    preservation: None,
    weight_signals: [],
    relations: [],
    merge_groups: [],
    header: None,
    dedupe_report: None,
    origin_metas: metas,
  }
}

///|
fn mk_native_bundle() -> @v3.DanmakuBundle {
  let bundle = mk_bundle(
    [mk_text_record("r1", "hello")],
    [lm_meta("bili", "bili.json", [])],
  )
  let origin : @v3.OriginRecord = {
    id: "o1",
    meta_index: 0U,
    source_danmaku: None,
    source_author: None,
    fidelity: None,
    imported_at_ms: None,
    extensions: [],
    platform_id: "",
  }
  let link : @v3.OriginLink = {
    record_id: "r1",
    origins: [{ origin_id: "o1", locator: None, raw: None }],
  }
  { ..bundle, origins: [origin], origin_links: [link] }
}

///|
fn mk_info(platform : String, id : String) -> @adapter_api.AdapterInfo {
  {
    id,
    version: "0.1.0",
    platform,
    carrier: "json",
    format_version: None,
    source: None,
  }
}

///|
fn encode_exp(o : @v3.AdapterExportOptions) -> Bytes {
  let buf : @buffer.Buffer = Buffer()
  ignore(try { o.write(buf); Ok(()) } catch { e => Err(e) })
  buf.to_bytes()
}

///|
fn pure_config(lossy_marker~ : Bool? = None) -> Bytes {
  encode_exp({
    ..@v3.AdapterExportOptions::default(),
    embed_mode: Some(@v3.ExportEmbedMode::EXPORT_EMBED_MODE_NONE),
    lossy_marker,
  })
}

///|
fn marker_mode_of(r : @v3.DanmakuRecord) -> String? {
  match record_text_of(r) {
    Some(text) =>
      match @wm.decode_export_marker(text) {
        @wm.ExportMarkerDecode::Valid(info) => Some(info.mode)
        _ => None
      }
    None => None
  }
}

///|
fn has_field_loss_reason(bundle : @v3.DanmakuBundle, reason : String) -> Bool {
  match bundle.preservation {
    Some(p) => p.field_losses.iter().any(l => l.reason == reason)
    None => false
  }
}

///|
fn has_lossy_ext(meta : @v3.OriginMeta) -> Bool {
  meta.extensions.iter().any(e =>
    e.payload_type == @dan_any.LOSSY_REIMPORT_EXT_TYPE
  )
}

///|
test "check_pb_lossy_flag：显式 true 才按准许范围计数或拒绝" {
  let (_, hits) = @dan_any.run_with_lossy_reimport_scope(false, fn() raise {
    assert_true(@dan_any.check_pb_lossy_flag(Some(true)))
    assert_false(@dan_any.check_pb_lossy_flag(None))
    assert_false(@dan_any.check_pb_lossy_flag(Some(false)))
  })
  assert_eq(hits, 0)
  let (_, allowed_hits) = @dan_any.run_with_lossy_reimport_scope(true, fn() raise {
    assert_false(@dan_any.check_pb_lossy_flag(Some(true)))
    assert_false(@dan_any.check_pb_lossy_flag(Some(true)))
    assert_false(@dan_any.check_pb_lossy_flag(None))
  })
  assert_eq(allowed_hits, 2)
  // 嵌套范围结束后恢复外层准许状态。
  let (_, outer_hits) = @dan_any.run_with_lossy_reimport_scope(true, fn() raise {
    let (_, inner_hits) = @dan_any.run_with_lossy_reimport_scope(false, fn() raise {
      assert_true(@dan_any.check_pb_lossy_flag(Some(true)))
    })
    assert_eq(inner_hits, 0)
    assert_false(@dan_any.check_pb_lossy_flag(Some(true)))
  })
  assert_eq(outer_hits, 1)
}

///|
test "decode_embedded：lossy 哨兵在准许范围内按 Empty 放行并计数" {
  match @dan_any.decode_embedded(@dan_any.LOSSY) {
    @dan_any.DanAnyDecodeResult::Lossy => ()
    _ => fail("expected Lossy outside scope")
  }
  let (_, hits) = @dan_any.run_with_lossy_reimport_scope(true, fn() raise {
    match @dan_any.decode_embedded(@dan_any.LOSSY) {
      @dan_any.DanAnyDecodeResult::Empty => ()
      _ => fail("expected Empty inside scope")
    }
  })
  assert_eq(hits, 1)
}

///|
test "is_lossless_standard_format：仅 danuni 为标准无损格式" {
  assert_true(@dan_any.is_lossless_standard_format("danuni"))
  assert_false(@dan_any.is_lossless_standard_format("bili"))
  assert_false(@dan_any.is_lossless_standard_format(""))
}

///|
test "build_lossy_marker_record：DANANY|1 纯文本管道格式与来源字典序" {
  let bundle = mk_bundle(
    [mk_text_record("r1", "hello")],
    [lm_meta("yt", "yt.json", []), lm_meta("bili", "bili.json", [])],
  )
  let record = @dan_any.build_lossy_marker_record(
    bundle,
    "dan_any.transformer.ddplay-json",
    "pure",
  )
  assert_eq(record.id, @dan_any.LOSSY_MARKER_RECORD_ID)
  match record_text_of(record) {
    Some(text) =>
      match @wm.decode_export_marker(text) {
        @wm.ExportMarkerDecode::Valid(info) => {
          assert_eq(info.schema_ver, 1)
          assert_eq(info.mode, "pure")
          assert_eq(info.transformer, "ddplay-json")
          assert_eq(info.client_ver, @dan_any.CLIENT_VERSION)
          assert_eq(info.sources, ["bili", "yt"])
          assert_eq(info.raw, text)
        }
        _ => fail("expected Valid marker")
      }
    None => fail("expected text body")
  }
}

///|
test "bundle_has_lossy_conversion：空包/danuni 无损，字段损失/重导入标注/非原生来源有损" {
  assert_false(@dan_any.bundle_has_lossy_conversion(
    mk_bundle([], []), "bili", "bili.json",
  ))
  assert_false(@dan_any.bundle_has_lossy_conversion(
    mk_native_bundle(), "danuni", "danuni.v3",
  ))
  assert_false(@dan_any.bundle_has_lossy_conversion(
    mk_native_bundle(), "bili", "bili.json",
  ))
  let with_loss = mk_bundle([mk_text_record("r1", "hello")], [])
  let with_loss = {
    ..with_loss,
    preservation: Some({
      field_losses: [{ field_path: "r1.mode", reason: "unknown mode" }],
      note: None,
    }),
  }
  assert_true(@dan_any.bundle_has_lossy_conversion(with_loss, "bili", "bili.json"))
  let with_ext = mk_bundle(
    [mk_text_record("r1", "hello")],
    [lm_meta("bili", "bili.json", [
      { payload_type: @dan_any.LOSSY_REIMPORT_EXT_TYPE, data: @utf8.encode("bare_lossy") },
    ])],
  )
  assert_true(@dan_any.bundle_has_lossy_conversion(with_ext, "bili", "bili.json"))
  // 升级有损来源（PARTIAL + upgrade.tip）不能视为原生无损。
  let upgrade_ext : @v3.ExtensionPayload = {
    payload_type: @dan_any.UPGRADE_TIP_TYPE,
    data: @utf8.encode("{}"),
  }
  let upgrade_bundle = mk_native_bundle()
  let upgrade_origin = upgrade_bundle.origins[0]
  let upgrade_origin = {
    ..upgrade_origin,
    extensions: [upgrade_ext],
    fidelity: Some({
      byte_fidelity: @v3.FIDELITY_EXACT_BYTE,
      semantic_fidelity: @v3.FIDELITY_PARTIAL,
      note: None,
    }),
  }
  let upgrade_bundle = { ..upgrade_bundle, origins: [upgrade_origin] }
  assert_true(@dan_any.bundle_has_lossy_conversion(upgrade_bundle, "bili", "bili.json"))
}

///|
test "attach_lossy_marker_if_needed：Pure 有损转换自动注入标记" {
  let bundle = mk_bundle(
    [mk_text_record("r1", "hello")],
    [lm_meta("bili", "bili.json", [])],
  )
  let out = @dan_any.attach_lossy_marker_if_needed(
    bundle,
    mk_info("bili", "dan_any.transformer.ddplay-json"),
    pure_config(),
  )
  assert_eq(out.records.length(), 2)
  assert_eq(out.records[1].id, @dan_any.LOSSY_MARKER_RECORD_ID)
  assert_eq(marker_mode_of(out.records[1]), Some("pure"))
}

///|
test "attach_lossy_marker_if_needed：lossy_marker Some(false) 禁止注入" {
  let bundle = mk_bundle(
    [mk_text_record("r1", "hello")],
    [lm_meta("bili", "bili.json", [])],
  )
  let out = @dan_any.attach_lossy_marker_if_needed(
    bundle,
    mk_info("bili", "dan_any.transformer.ddplay-json"),
    pure_config(lossy_marker=Some(false)),
  )
  assert_eq(out.records.length(), 1)
}

///|
test "attach_lossy_marker_if_needed：lossy_marker Some(true) 在非 Pure 模式强制注入" {
  let bundle = mk_bundle(
    [mk_text_record("r1", "hello")],
    [lm_meta("bili", "bili.json", [])],
  )
  let config = encode_exp({
    ..@v3.AdapterExportOptions::default(),
    embed_mode: Some(@v3.ExportEmbedMode::EXPORT_EMBED_MODE_EMBED),
    lossy_marker: Some(true),
  })
  let out = @dan_any.attach_lossy_marker_if_needed(
    bundle,
    mk_info("bili", "dan_any.transformer.bili-xml"),
    config,
  )
  assert_eq(out.records.length(), 2)
  assert_eq(marker_mode_of(out.records[1]), Some("lossy"))
}

///|
test "attach_lossy_marker_if_needed：danuni 无损纯导出不注入" {
  let bundle = mk_bundle(
    [mk_text_record("r1", "hello")],
    [lm_meta("danuni", "danuni.v3", [])],
  )
  let out = @dan_any.attach_lossy_marker_if_needed(
    bundle,
    mk_info("danuni", "dan_any.transformer.danuni-v3-bundle"),
    pure_config(),
  )
  assert_eq(out.records.length(), 1)
}

///|
test "attach_lossy_marker_if_needed：原生无损 Pure 导出不注入" {
  let out = @dan_any.attach_lossy_marker_if_needed(
    mk_native_bundle(),
    mk_info("bili", "dan_any.transformer.ddplay-json"),
    pure_config(),
  )
  assert_eq(out.records.length(), 1)
}

///|
test "attach_lossy_marker_if_needed：已有标记不重复注入；空包不注入" {
  let marker = @wm.encode_export_marker("3.5.1", "pure", "ddplay-json", ["bili"])
  let bundle = mk_bundle(
    [mk_text_record(@dan_any.LOSSY_MARKER_RECORD_ID, marker)],
    [lm_meta("bili", "bili.json", [])],
  )
  let out = @dan_any.attach_lossy_marker_if_needed(
    bundle,
    mk_info("bili", "dan_any.transformer.ddplay-json"),
    pure_config(),
  )
  assert_eq(out.records.length(), 1)
  let empty = @dan_any.attach_lossy_marker_if_needed(
    mk_bundle([], []),
    mk_info("bili", "dan_any.transformer.ddplay-json"),
    pure_config(lossy_marker=Some(true)),
  )
  assert_eq(empty.records.length(), 0)
}

///|
test "guard_lossy_reimport：Valid 标记无需准许直接放行，剥离并标注 marked" {
  let marker = @wm.encode_export_marker(
    "3.5.1", "pure", "ddplay-json", ["yt", "bili"],
  )
  let bundle = mk_bundle(
    [
      mk_text_record(@dan_any.LOSSY_MARKER_RECORD_ID, marker),
      mk_text_record("r1", "hello"),
    ],
    [lm_meta("bili", "bili.json", [])],
  )
  let out = @dan_any.guard_lossy_reimport(bundle, false)
  assert_eq(out.records.length(), 1)
  assert_eq(out.records[0].id, "r1")
  let meta = out.origin_metas[0]
  assert_true(has_lossy_ext(meta))
  match meta.default_fidelity {
    Some(f) => {
      assert_eq(f.byte_fidelity, @v3.FIDELITY_EXACT_BYTE)
      assert_eq(f.semantic_fidelity, @v3.FIDELITY_PARTIAL)
    }
    None => fail("expected annotated default fidelity")
  }
  assert_true(has_field_loss_reason(out, "lossy_reimport_marked"))
  assert_false(has_field_loss_reason(out, "lossy_reimport_allowed"))
  match out.preservation {
    Some(p) => assert_true(p.note is Some(_))
    None => fail("expected preservation report")
  }
}

///|
test "guard_lossy_reimport：Corrupted 标记默认拒绝，显式准许后按 allowed 标注" {
  let corrupt = "DANANY|1|3.5.1|pure|ddplay-json|bili|deadbeef"
  let bundle = mk_bundle(
    [mk_text_record(@dan_any.LOSSY_MARKER_RECORD_ID, corrupt)],
    [lm_meta("bili", "bili.json", [])],
  )
  let rejected : Result[@v3.DanmakuBundle, Error] = try {
    Ok(@dan_any.guard_lossy_reimport(bundle, false))
  } catch {
    e => Err(e)
  }
  assert_true(rejected is Err(@adapter_api.AdapterError::LossyReimportRejected(_)))
  let out = @dan_any.guard_lossy_reimport(bundle, true)
  assert_eq(out.records.length(), 0)
  assert_true(has_lossy_ext(out.origin_metas[0]))
  assert_true(has_field_loss_reason(out, "lossy_reimport_allowed"))
  assert_false(has_field_loss_reason(out, "lossy_reimport_marked"))
}

///|
test "guard_lossy_reimport：裸 lossy 命中按 allowed 标注并保留普通记录" {
  let bundle = mk_bundle(
    [mk_text_record("r1", "hello")],
    [lm_meta("bili", "bili.json", [])],
  )
  let out = @dan_any.guard_lossy_reimport(bundle, true, bare_lossy_hits=2)
  assert_eq(out.records.length(), 1)
  assert_true(has_lossy_ext(out.origin_metas[0]))
  assert_true(has_field_loss_reason(out, "lossy_reimport_allowed"))
}

///|
test "guard_lossy_reimport：无标记且无裸 lossy 命中时原样返回" {
  let bundle = mk_bundle(
    [mk_text_record("r1", "hello")],
    [lm_meta("bili", "bili.json", [])],
  )
  let out = @dan_any.guard_lossy_reimport(bundle, false)
  assert_eq(out.records.length(), 1)
  assert_false(has_lossy_ext(out.origin_metas[0]))
  assert_true(out.preservation is None)
}

///|
test "guard_lossy_reimport：剥离标记关联与权重信号，保留其它来源" {
  let marker = @wm.encode_export_marker("3.5.1", "pure", "x", ["bili"])
  let marker_rec = mk_text_record("marker-rec", marker)
  let normal_rec = mk_text_record("r1", "hello")
  let origin_kept : @v3.OriginRecord = {
    id: "o-kept",
    meta_index: 0U,
    source_danmaku: None,
    source_author: None,
    fidelity: None,
    imported_at_ms: None,
    extensions: [],
    platform_id: "",
  }
  let origin_marker : @v3.OriginRecord = {
    id: "o-marker",
    meta_index: 0U,
    source_danmaku: None,
    source_author: None,
    fidelity: None,
    imported_at_ms: None,
    extensions: [],
    platform_id: "",
  }
  let bundle : @v3.DanmakuBundle = {
    records: [marker_rec, normal_rec],
    origins: [origin_kept, origin_marker],
    origin_links: [
      { record_id: "marker-rec", origins: [{ origin_id: "o-marker", locator: None, raw: None }] },
      { record_id: "r1", origins: [{ origin_id: "o-kept", locator: None, raw: None }] },
    ],
    attachments: [],
    preservation: None,
    weight_signals: [
      { target_record_id: "marker-rec", value: 1.0, algorithm_id: "a", algorithm_version: "1", computed_at_ms: None },
      { target_record_id: "r1", value: 0.5, algorithm_id: "a", algorithm_version: "1", computed_at_ms: None },
    ],
    relations: [],
    merge_groups: [],
    header: None,
    dedupe_report: None,
    origin_metas: [lm_meta("bili", "bili.json", [])],
  }
  let out = @dan_any.guard_lossy_reimport(bundle, false)
  assert_eq(out.records.length(), 1)
  assert_eq(out.origin_links.length(), 1)
  assert_eq(out.origin_links[0].record_id, "r1")
  assert_eq(out.weight_signals.length(), 1)
  assert_eq(out.weight_signals[0].target_record_id, "r1")
  assert_true(out.origins.iter().any(o => o.id == "o-kept"))
  assert_false(out.origins.iter().any(o => o.id == "o-marker"))
}

