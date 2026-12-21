// 适配器统一契约测试套件（仅由各适配器测试引入，不进入生产产物）。

///| 构造跨格式标准测试批次（带独立外域 origin，供 Embed/Lossy/Pure 往返测试）。
pub fn sample_foreign_bundle(
  record_id~ : String = "foreign-rec-1",
  position_ms~ : UInt32 = 12345U,
  text~ : String = "跨格式测试弹幕",
  color_argb~ : UInt32 = 0xFF66CCFFU,
  placement~ : @v3.Placement = @v3.PLACEMENT_TOP,
) -> @v3.DanmakuBundle {
  let d : @v3.Danmaku = {
    time: Some({ position_ms, duration_ms: None }),
    author: Some({ id: Some({ domain: "foreign", id: "u-foreign" }) }),
    classification: Some({ tags: [] }),
    appearance: Some({
      placement,
      font: Some({
        size_px: Some(28U),
        color_argb: Some(color_argb),
        opacity: Some(80U),
        gradient: None,
        bold: Some(true),
      }),
    }),
    content: Some({ body: @v3.DanmakuContent_Body::Text(text) }),
    send_time: Some({ seconds: 1700000000L, nanos: 0 }),
  }
  let rec : @v3.DanmakuRecord = {
    id: record_id,
    data: Some(d),
    content_digest: Some(@digest.semantic_digest(d)),
  }
  let origin_id = @identity.origin_id_v1(
    "foreign",
    media_id="foreign-media",
    danmaku_id=record_id,
    author_id="u-foreign",
  )
  let default_fid : @v3.FidelitySummary = {
    byte_fidelity: @v3.FIDELITY_EXACT_BYTE,
    semantic_fidelity: @v3.FIDELITY_EXACT_SEMANTIC,
    note: None,
  }
  let meta : @v3.OriginMeta = {
    platform: "foreign",
    format: "foreign.json",
    source_media: Some({ platform: "foreign", media_id: "foreign-media" }),
    adapter_id: "dan_any.adapter.foreign",
    adapter_version: "0.1.0",
    default_fidelity: Some(default_fid),
    extensions: [],
  }
  let origin : @v3.OriginRecord = {
    id: origin_id,
    meta_index: 0U,
    source_danmaku: Some({ domain: "foreign", id: record_id }),
    source_author: Some({ domain: "foreign", id: "u-foreign" }),
    fidelity: None,
    imported_at_ms: None,
    extensions: [],
    platform_id: record_id,
  }
  {
    records: [rec],
    origins: [origin],
    origin_links: [
      {
        record_id,
        origins: [{ origin_id, locator: None, raw: None }],
      },
    ],
    attachments: [],
    preservation: None,
    weight_signals: [],
    relations: [],
    merge_groups: [],
    header: None,
    dedupe_report: None,
    origin_metas: [meta],
  }
}

///| 校验批次满足核心契约：
///| 1. 每条记录通过 @validation.validate_record
///| 2. origin_links 引用的 origin_id 全部存在
///| 3. 带 dan_any.restored_carrier 的 origin 必无 source_danmaku/source_author/dan_any.platform_id
pub fn assert_bundle_contract(bundle : @v3.DanmakuBundle) -> Unit raise {
  for r in bundle.records {
    let issues = @validation.validate_record(r)
    if !issues.is_empty() {
      fail("validate_record failed for \{r.id}: \{issues.length()} issues")
    }
  }
  let by_id = @dan_any.index_origins_by_id(bundle.origins)
  for link in bundle.origin_links {
    for att in link.origins {
      if !by_id.contains(att.origin_id) {
        fail("dangling origin_id in origin_links: \{att.origin_id}")
      }
    }
  }
  for o in bundle.origins {
    if @dan_any.is_restored_origin(o) {
      if o.source_danmaku is Some(_) {
        fail("restored origin \{o.id} must not set source_danmaku")
      }
      if o.source_author is Some(_) {
        fail("restored origin \{o.id} must not set source_author")
      }
      if @json_ext.read_platform_id(o) is Some(_) {
        fail("restored origin \{o.id} must not attach dan_any.platform_id")
      }
    }
  }
}

///| 查出记录关联的首个 OriginRecord。
pub fn first_origin_of(
  bundle : @v3.DanmakuBundle,
  record_id : String,
) -> @v3.OriginRecord? {
  let by_id = @dan_any.index_origins_by_id(bundle.origins)
  for link in bundle.origin_links {
    if link.record_id == record_id {
      for att in link.origins {
        match by_id.get(att.origin_id) {
          Some(o) => return Some(o)
          None => ()
        }
      }
    }
  }
  None
}

///| 原生往返不变量：import → export(Embed) → re-import 后 record.id / content_digest /
///| origin.id / source_danmaku / dan_any.platform_id 均保持一致。
pub fn assert_native_roundtrip(
  adapter : &@adapter_api.DanmakuAdapter,
  transformer : &@adapter_api.DanmakuTransformer,
  input : Bytes,
) -> Unit raise {
  let idp1 = @identity.DeterministicRecordIdProvider::new(1700000000000L)
  let b1 = @adapter_api.DanmakuAdapter::import_bytes(adapter, input, idp1)
  assert_bundle_contract(b1)
  let exported = @adapter_api.DanmakuTransformer::export_bytes(transformer, b1)
  let idp2 = @identity.DeterministicRecordIdProvider::new(1700000000000L)
  let b2 = @adapter_api.DanmakuAdapter::import_bytes(adapter, exported, idp2)
  assert_bundle_contract(b2)
  if b1.records.length() != b2.records.length() {
    fail(
      "native roundtrip record count changed: \{b1.records.length()} -> \{b2.records.length()}",
    )
  }
  for i in 0..<b1.records.length() {
    let r1 = b1.records[i]
    let r2 = b2.records[i]
    if r1.id != r2.id {
      fail("native roundtrip record.id changed at [\{i}]: \{r1.id} -> \{r2.id}")
    }
    if r1.content_digest != r2.content_digest {
      fail("native roundtrip content_digest changed at [\{i}]")
    }
    match (first_origin_of(b1, r1.id), first_origin_of(b2, r2.id)) {
      (Some(o1), Some(o2)) => {
        if o1.id != o2.id {
          fail("native roundtrip origin.id changed at [\{i}]: \{o1.id} -> \{o2.id}")
        }
        if o1.source_danmaku != o2.source_danmaku {
          fail("native roundtrip source_danmaku changed at [\{i}]")
        }
        if @json_ext.read_platform_id(o1) != @json_ext.read_platform_id(o2) {
          fail("native roundtrip dan_any.platform_id changed at [\{i}]")
        }
      }
      _ => fail("missing origin in native roundtrip at [\{i}]")
    }
  }
}

///| 跨格式无损还原往返不变量：export(Embed) → re-import → 二次 export(Embed) → 二次 re-import，
///| 两次导入均带 dan_any.restored_carrier、无平台身份、且 record.id / content_digest / origin.id 恒定。
pub fn assert_restored_roundtrip(
  adapter : &@adapter_api.DanmakuAdapter,
  transformer : &@adapter_api.DanmakuTransformer,
  foreign_bundle : @v3.DanmakuBundle,
) -> Unit raise {
  let out1 = @adapter_api.DanmakuTransformer::export_bytes(
    transformer,
    foreign_bundle,
  )
  let idp1 = @identity.DeterministicRecordIdProvider::new(1700000000000L)
  let b1 = @adapter_api.DanmakuAdapter::import_bytes(adapter, out1, idp1)
  assert_bundle_contract(b1)
  if b1.records.length() != foreign_bundle.records.length() {
    fail(
      "restored import1 count mismatch: \{b1.records.length()} vs \{foreign_bundle.records.length()}",
    )
  }
  for i in 0..<b1.records.length() {
    let orig = foreign_bundle.records[i]
    let r1 = b1.records[i]
    if r1.id != orig.id {
      fail("restored import1 record.id mismatch: \{r1.id} vs \{orig.id}")
    }
    if r1.content_digest != orig.content_digest {
      fail("restored import1 content_digest mismatch at [\{i}]")
    }
    match first_origin_of(b1, r1.id) {
      Some(o1) =>
        if !@dan_any.is_restored_origin(o1) {
          fail("restored import1 origin missing dan_any.restored_carrier")
        }
      None => fail("restored import1 missing origin")
    }
  }
  let out2 = @adapter_api.DanmakuTransformer::export_bytes(transformer, b1)
  let idp2 = @identity.DeterministicRecordIdProvider::new(1700000000000L)
  let b2 = @adapter_api.DanmakuAdapter::import_bytes(adapter, out2, idp2)
  assert_bundle_contract(b2)
  if b2.records.length() != b1.records.length() {
    fail("restored import2 count mismatch")
  }
  for i in 0..<b2.records.length() {
    let r1 = b1.records[i]
    let r2 = b2.records[i]
    if r1.id != r2.id || r1.content_digest != r2.content_digest {
      fail("restored roundtrip2 drifted at [\{i}]")
    }
    match (first_origin_of(b1, r1.id), first_origin_of(b2, r2.id)) {
      (Some(o1), Some(o2)) => {
        if !@dan_any.is_restored_origin(o2) {
          fail("restored import2 lost dan_any.restored_carrier")
        }
        if o1.id != o2.id {
          fail("restored import2 origin.id drifted: \{o1.id} -> \{o2.id}")
        }
      }
      _ => fail("restored import2 missing origin")
    }
  }
}

///| Lossy 与 Pure 模式契约：Lossy 重导入必抛 LossyReimportRejected；
///| Pure 重导入不带 dan_any.restored_carrier。
pub fn assert_lossy_and_pure(
  adapter : &@adapter_api.DanmakuAdapter,
  lossy_transformer : &@adapter_api.DanmakuTransformer,
  pure_transformer : &@adapter_api.DanmakuTransformer,
  foreign_bundle : @v3.DanmakuBundle,
) -> Unit raise {
  let lossy_bytes = @adapter_api.DanmakuTransformer::export_bytes(
    lossy_transformer,
    foreign_bundle,
  )
  let idp1 = @identity.DeterministicRecordIdProvider::new(1700000000000L)
  let r : Result[@v3.DanmakuBundle, Error] = try
    Ok(@adapter_api.DanmakuAdapter::import_bytes(adapter, lossy_bytes, idp1))
  catch {
    e => Err(e)
  }
  match r {
    Err(@adapter_api.AdapterError::LossyReimportRejected(_)) => ()
    Err(e) => fail("expected LossyReimportRejected, got other error: \{e}")
    Ok(_) => fail("expected LossyReimportRejected, but import succeeded")
  }
  let pure_bytes = @adapter_api.DanmakuTransformer::export_bytes(
    pure_transformer,
    foreign_bundle,
  )
  let idp2 = @identity.DeterministicRecordIdProvider::new(1700000000000L)
  let pure_bundle = @adapter_api.DanmakuAdapter::import_bytes(
    adapter,
    pure_bytes,
    idp2,
  )
  assert_bundle_contract(pure_bundle)
  for o in pure_bundle.origins {
    if @dan_any.is_restored_origin(o) {
      fail("pure export should not re-import with dan_any.restored_carrier")
    }
  }
}

///| 多 origin 排列无关契约：同一记录挂 [Native, Restored, Foreign] 任意顺序，导出字节逐字节一致。
pub fn assert_origin_order_invariant(
  transformer : &@adapter_api.DanmakuTransformer,
  record : @v3.DanmakuRecord,
  native_origin : @v3.OriginRecord,
  restored_origin : @v3.OriginRecord,
  foreign_origin : @v3.OriginRecord,
  origin_metas~ : Array[@v3.OriginMeta] = [],
) -> Unit raise {
  let perms : Array[(Array[@v3.OriginRecord], Array[@v3.OriginAttachment])] = [
    (
      [native_origin, restored_origin, foreign_origin],
      [
        { origin_id: native_origin.id, locator: None, raw: None },
        { origin_id: restored_origin.id, locator: None, raw: None },
        { origin_id: foreign_origin.id, locator: None, raw: None },
      ],
    ),
    (
      [foreign_origin, restored_origin, native_origin],
      [
        { origin_id: foreign_origin.id, locator: None, raw: None },
        { origin_id: restored_origin.id, locator: None, raw: None },
        { origin_id: native_origin.id, locator: None, raw: None },
      ],
    ),
    (
      [restored_origin, foreign_origin, native_origin],
      [
        { origin_id: restored_origin.id, locator: None, raw: None },
        { origin_id: foreign_origin.id, locator: None, raw: None },
        { origin_id: native_origin.id, locator: None, raw: None },
      ],
    ),
  ]
  let mut baseline : Bytes? = None
  for pair in perms {
    let bundle : @v3.DanmakuBundle = {
      records: [record],
      origins: pair.0,
      origin_links: [{ record_id: record.id, origins: pair.1 }],
      attachments: [],
      preservation: None,
      weight_signals: [],
      relations: [],
      merge_groups: [],
      header: None,
      dedupe_report: None,
      origin_metas,
    }
    let out = @adapter_api.DanmakuTransformer::export_bytes(transformer, bundle)
    match baseline {
      Some(b) =>
        if out != b {
          fail("export output depends on origin attachment ordering")
        }
      None => baseline = Some(out)
    }
  }
}

///| 无官方 ID 记录往返稳定性：导出→重导入后 origin.id 与 content_digest 保持稳定。
pub fn assert_no_id_roundtrip_stable(
  adapter : &@adapter_api.DanmakuAdapter,
  transformer : &@adapter_api.DanmakuTransformer,
  input : Bytes,
) -> Unit raise {
  let idp1 = @identity.DeterministicRecordIdProvider::new(1700000000000L)
  let b1 = @adapter_api.DanmakuAdapter::import_bytes(adapter, input, idp1)
  assert_bundle_contract(b1)
  let exported = @adapter_api.DanmakuTransformer::export_bytes(transformer, b1)
  let idp2 = @identity.DeterministicRecordIdProvider::new(1700000000000L)
  let b2 = @adapter_api.DanmakuAdapter::import_bytes(adapter, exported, idp2)
  assert_bundle_contract(b2)
  if b1.records.length() != b2.records.length() {
    fail("no-id roundtrip record count changed")
  }
  for i in 0..<b1.records.length() {
    let r1 = b1.records[i]
    let r2 = b2.records[i]
    if r1.content_digest != r2.content_digest {
      fail("no-id roundtrip content_digest changed at [\{i}]")
    }
    match (first_origin_of(b1, r1.id), first_origin_of(b2, r2.id)) {
      (Some(o1), Some(o2)) =>
        if o1.id != o2.id {
          fail("no-id roundtrip origin.id drifted at [\{i}]: \{o1.id} -> \{o2.id}")
        }
      _ => fail("no-id roundtrip missing origin at [\{i}]")
    }
  }
}
