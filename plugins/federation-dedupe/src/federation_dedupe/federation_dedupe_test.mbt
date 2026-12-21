// federation-dedupe：外部实例来源按 digest 判重、自身来源保留。

fn d_data(text : String) -> @v3.Danmaku {
  {
    time: Some({ position_ms: 1000U, duration_ms: None }),
    author: None, classification: None, appearance: None,
    content: Some({ body: @v3.DanmakuContent_Body::Text(text) }), send_time: None,
  }
}

fn d_record(id : String) -> @v3.DanmakuRecord {
  let data = d_data("same")
  { id, data: Some(data), content_digest: Some(@digest.semantic_digest(data)), }
}

fn d_origin(id : String, instance : String) -> @v3.OriginRecord {
  {
    id,
    meta_index: 0U,
    source_danmaku: Some({ domain: "danuni", id: "d1" }),
    source_author: None,
    fidelity: None, imported_at_ms: None,
    extensions: if instance.is_empty() { [] } else { [@json_ext.make_instance_id_ext("danuni", instance)] },
    platform_id: "",
  }
}

fn d_call(digests : Array[@v3.DanmakuRecord], origins : Array[@v3.OriginRecord]) -> @v3.PluginResponse {
  let links = []
  for i in 0..<digests.length() {
    let link : @v3.OriginLink = { record_id: digests[i].id, origins: [{ origin_id: origins[i].id, locator: None, raw: None }] }
    links.push(link)
  }
  let batch : @v3.DanmakuBundle = {
    records: digests, origins, origin_links: links, attachments: [],
    preservation: None, weight_signals: [], relations: [], merge_groups: [],
    dedupe_report: None, header: None,
    origin_metas: [{
      platform: "danuni", format: "danuni.v3.bundle", source_media: None,
      adapter_id: "dan_any.adapter.danuni-v3-bundle", adapter_version: "1",
      default_fidelity: None, extensions: [],
    }],
  }
  let buf : @buffer.Buffer = Buffer()
  let wr : Result[Unit, Error] = try { batch.write(buf); Ok(()) } catch { e => Err(e) }
  ignore(wr)
  let cfg : @v3.FederationDedupeConfig = { self_instance_id: "self", instance_ext_type: None }
  let cbuf : @buffer.Buffer = Buffer()
  let cr : Result[Unit, Error] = try { cfg.write(cbuf); Ok(()) } catch { e => Err(e) }
  ignore(cr)
  let req : @v3.PluginRequest = {
    ..Default::default(),
    plugin_id: "dan_any.plugin.federation-dedupe",
    method_: "dedupe",
    payload: buf.to_bytes(),
    config: cbuf.to_bytes(),
    created_at_ms: 0UL,
  }
  run_plugin(req)
}

///|
test "外部实例来源按 digest 判重；自身实例来源保留" {
  let resp = d_call(
    [d_record("r1"), d_record("r2"), d_record("r3")],
    [d_origin("o1", "peer-a"), d_origin("o2", "peer-b"), d_origin("o3", "self")],
  )
  assert_eq(resp.status, @v3.PluginStatus::PLUGIN_STATUS_OK)
  let out = @v3.DanmakuBundle::read(@lib.BytesReader::from_bytes(resp.output_bundle))
  assert_eq(out.records.length(), 2) // 外部重复删 1，自身保留
  let report = @v3.FederationDedupeReport::read(@lib.BytesReader::from_bytes(resp.report))
  assert_eq(report.input_count, 3)
  assert_eq(report.external_duplicate_count, 1)
  assert_eq(report.self_source_count, 1)
}

fn d_call_with(
  plugin_id : String,
  cfg : @v3.FederationDedupeConfig,
) -> @v3.PluginResponse {
  let batch : @v3.DanmakuBundle = {
    records: [], origins: [], origin_links: [], attachments: [],
    preservation: None, weight_signals: [], relations: [], merge_groups: [],
    dedupe_report: None, header: None, origin_metas: [],
  }
  let buf : @buffer.Buffer = Buffer()
  ignore(try { batch.write(buf); Ok(()) } catch { e => Err(e) })
  let cbuf : @buffer.Buffer = Buffer()
  ignore(try { cfg.write(cbuf); Ok(()) } catch { e => Err(e) })
  run_plugin(@v3.PluginRequest::{
    ..Default::default(),
    plugin_id,
    method_: "dedupe",
    payload: buf.to_bytes(),
    config: cbuf.to_bytes(),
    created_at_ms: 0UL,
  })
}

///|
test "federation-dedupe：错误 plugin_id / 空 self_instance_id 返回 BAD_INPUT" {
  let cfg = @v3.FederationDedupeConfig::{ self_instance_id: "self", instance_ext_type: None }
  assert_eq(d_call_with("wrong-plugin", cfg).status, @v3.PluginStatus::PLUGIN_STATUS_UNKNOWN_PLUGIN)
  let empty_cfg = @v3.FederationDedupeConfig::{ self_instance_id: "", instance_ext_type: None }
  assert_eq(d_call_with("dan_any.plugin.federation-dedupe", empty_cfg).status, @v3.PluginStatus::PLUGIN_STATUS_BAD_INPUT)
}

///|
test "federation-dedupe：无 instance 扩展的记录被当外部，不被当自身" {
  let resp = d_call(
    [d_record("r1"), d_record("r2")],
    [d_origin("o1", ""), d_origin("o2", "self")],
  )
  assert_eq(resp.status, @v3.PluginStatus::PLUGIN_STATUS_OK)
  let out = @v3.DanmakuBundle::read(@lib.BytesReader::from_bytes(resp.output_bundle))
  assert_eq(out.records.length(), 2) // 一条自身保留 + 一条外部代表
  assert_eq(out.origins.length(), 2)
}

///|
fn[T : @lib.Write] to_bytes(msg : T) -> Bytes {
  let buf : @buffer.Buffer = Buffer()
  ignore(try { msg.write(buf); Ok(()) } catch { e => Err(e) })
  buf.to_bytes()
}

///|
test "plugin_manifest：声明 dedupe 的精确类型与能力" {
  let manifest = plugin_manifest()
  assert_eq(manifest.plugin_id, "dan_any.plugin.federation-dedupe")
  assert_eq(manifest.version, "0.1.0")
  assert_eq(manifest.methods.length(), 1)
  let spec = manifest.methods[0]
  assert_eq(spec.name, "dedupe")
  assert_eq(spec.input_type, "dan_any.v3.DanmakuBundle")
  assert_eq(spec.config_type, "dan_any.v3.FederationDedupeConfig")
  assert_eq(spec.report_type, "dan_any.v3.FederationDedupeReport")
  assert_eq(spec.returns_bundle, true)
  assert_eq(spec.resumable, false)
}

///|
test "PluginRequest / PluginResponse 编解码往返" {
  let cfg = @v3.FederationDedupeConfig::{ self_instance_id: "self", instance_ext_type: None }
  let req : @v3.PluginRequest = {
    ..Default::default(),
    plugin_id: "dan_any.plugin.federation-dedupe",
    method_: "dedupe",
    payload: Bytes::make(0, b'\x00'),
    config: cfg |> to_bytes,
  }
  let req2 = @v3.PluginRequest::read(@lib.BytesReader::from_bytes(req |> to_bytes))
  assert_eq(req2.plugin_id, req.plugin_id)
  assert_eq(req2.method_, req.method_)
  assert_eq(req2.payload, req.payload)
  assert_eq(req2.config, req.config)
  let resp = run_plugin(req)
  let resp2 = @v3.PluginResponse::read(@lib.BytesReader::from_bytes(resp |> to_bytes))
  assert_eq(resp2.status, resp.status)
  assert_eq(resp2.output_bundle, resp.output_bundle)
  assert_eq(resp2.report, resp.report)
}

///|
fn d_record_text(id : String, text : String) -> @v3.DanmakuRecord {
  let data = d_data(text)
  { id, data: Some(data), content_digest: Some(@digest.semantic_digest(data)) }
}

///|
test "federation-dedupe：跨输入保序、自身/非法摘要不误删、来源归并去重、清理孤儿、不改无关字段" {
  let r_self1 = d_record_text("r_self1", "dup")
  let r_ext1 = d_record_text("r_ext1", "dup")
  let r_ext2 = d_record_text("r_ext2", "dup")
  let r_self2 = d_record_text("r_self2", "dup")
  let r_no_dig : @v3.DanmakuRecord = { id: "r_nodig", data: Some(d_data("x")), content_digest: None }
  let r_bad_alg : @v3.DanmakuRecord = {
    id: "r_md5",
    data: Some(d_data("x")),
    content_digest: Some({ algorithm: "md5", value: Bytes::make(32, b'\x01') }),
  }
  let r_short : @v3.DanmakuRecord = {
    id: "r_short",
    data: Some(d_data("x")),
    content_digest: Some({ algorithm: "sha256", value: Bytes::make(16, b'\x02') }),
  }
  let r_ext3 = d_record_text("r_ext3", "unique")
  let origins : Array[@v3.OriginRecord] = [
    d_origin("o_self1", "self"),
    d_origin("o_ext1", "peer-a"),
    d_origin("o_ext2", "peer-b"),
    d_origin("o_self2", "self"),
    d_origin("o_nodig", "peer-a"),
    d_origin("o_md5", "peer-a"),
    d_origin("o_short", "peer-b"),
    d_origin("o_ext3", "peer-c"),
    d_origin("o_orphan", "peer-z"),
  ]
  let links : Array[@v3.OriginLink] = [
    { record_id: "r_self1", origins: [{ origin_id: "o_self1", locator: None, raw: None }] },
    { record_id: "r_ext1", origins: [{ origin_id: "o_ext1", locator: None, raw: None }] },
    {
      record_id: "r_ext2",
      origins: [
        { origin_id: "o_ext1", locator: None, raw: None },
        { origin_id: "o_ext2", locator: None, raw: None },
      ],
    },
    { record_id: "r_self2", origins: [{ origin_id: "o_self2", locator: None, raw: None }] },
    { record_id: "r_nodig", origins: [{ origin_id: "o_nodig", locator: None, raw: None }] },
    { record_id: "r_md5", origins: [{ origin_id: "o_md5", locator: None, raw: None }] },
    { record_id: "r_short", origins: [{ origin_id: "o_short", locator: None, raw: None }] },
    { record_id: "r_ext3", origins: [{ origin_id: "o_ext3", locator: None, raw: None }] },
  ]
  let ws : Array[@v3.WeightSignal] = [
    { target_record_id: "r_self1", value: 0.9, algorithm_id: "a", algorithm_version: "1", computed_at_ms: None },
  ]
  let rels : Array[@v3.DanmakuRelation] = [
    {
      source_id: "r_self1", target_id: "r_ext1", kind: @v3.RELATION_SIMILAR,
      algorithm_id: None, algorithm_version: None, confidence: Some(0.8), created_at_ms: None,
    },
  ]
  let batch : @v3.DanmakuBundle = {
    records: [r_self1, r_ext1, r_ext2, r_self2, r_no_dig, r_bad_alg, r_short, r_ext3],
    origins,
    origin_links: links,
    attachments: [],
    preservation: None,
    weight_signals: ws,
    relations: rels,
    merge_groups: [],
    dedupe_report: None,
    header: None,
    origin_metas: [{
      platform: "danuni", format: "danuni.v3.bundle", source_media: None,
      adapter_id: "dan_any.adapter.danuni-v3-bundle", adapter_version: "1",
      default_fidelity: None, extensions: [],
    }],
  }
  let snapshot = batch |> to_bytes
  let cfg : @v3.FederationDedupeConfig = { self_instance_id: "self", instance_ext_type: None }
  let resp = run_plugin({
    ..Default::default(),
    plugin_id: "dan_any.plugin.federation-dedupe",
    method_: "dedupe",
    payload: snapshot,
    config: cfg |> to_bytes,
  })
  assert_eq(resp.status, @v3.PluginStatus::PLUGIN_STATUS_OK)
  assert_eq(batch |> to_bytes, snapshot)
  let out = @v3.DanmakuBundle::read(@lib.BytesReader::from_bytes(resp.output_bundle))
  let report = @v3.FederationDedupeReport::read(@lib.BytesReader::from_bytes(resp.report))
  assert_eq(report.input_count, 8U)
  assert_eq(report.output_count, 7U)
  assert_eq(report.self_source_count, 2U)
  assert_eq(report.external_unique_count, 2U)
  assert_eq(report.external_duplicate_count, 1U)
  assert_eq(report.without_digest_count, 3U)
  assert_eq(
    report.output_count,
    report.self_source_count + report.external_unique_count + report.without_digest_count,
  )
  assert_eq(report.input_count, report.output_count + report.external_duplicate_count)
  let expected_ids = ["r_self1", "r_ext1", "r_self2", "r_nodig", "r_md5", "r_short", "r_ext3"]
  assert_eq(out.records.length(), expected_ids.length())
  for i in 0..<expected_ids.length() {
    assert_eq(out.records[i].id, expected_ids[i])
  }
  let merged_ext1_origins : Array[String] = []
  for l in out.origin_links {
    if l.record_id == "r_ext1" {
      for a in l.origins { merged_ext1_origins.push(a.origin_id) }
    }
  }
  assert_eq(merged_ext1_origins, ["o_ext1", "o_ext2"])
  for o in out.origins {
    assert_true(o.id != "o_orphan")
  }
  assert_eq(out.origins.length(), 8)
  assert_eq(out.weight_signals, ws)
  assert_eq(out.relations, rels)
}

///|
test "federation-dedupe：自定义 instance_ext_type（含非法 UTF-8）与错误 envelope 分支" {
  let ext_key = "custom.inst"
  let o_self : @v3.OriginRecord = {
    id: "o1", meta_index: 0U, source_danmaku: None, source_author: None,
    fidelity: None, imported_at_ms: None,
    extensions: [{ payload_type: ext_key, data: @utf8.encode("self-node") }],
    platform_id: "",
  }
  let o_bad_utf8 : @v3.OriginRecord = {
    id: "o2", meta_index: 0U, source_danmaku: None, source_author: None,
    fidelity: None, imported_at_ms: None,
    extensions: [{ payload_type: ext_key, data: Bytes::from_array([0xFF, 0xFE]) }],
    platform_id: "",
  }
  let o_peer : @v3.OriginRecord = {
    id: "o3", meta_index: 0U, source_danmaku: None, source_author: None,
    fidelity: None, imported_at_ms: None,
    extensions: [{ payload_type: ext_key, data: @utf8.encode("peer-node") }],
    platform_id: "",
  }
  let batch : @v3.DanmakuBundle = {
    records: [d_record("r1"), d_record("r2"), d_record("r3")],
    origins: [o_self, o_bad_utf8, o_peer],
    origin_links: [
      { record_id: "r1", origins: [{ origin_id: "o1", locator: None, raw: None }] },
      { record_id: "r2", origins: [{ origin_id: "o2", locator: None, raw: None }] },
      { record_id: "r3", origins: [{ origin_id: "o3", locator: None, raw: None }] },
    ],
    attachments: [], preservation: None, weight_signals: [], relations: [],
    merge_groups: [], dedupe_report: None, header: None,
    origin_metas: [{
      platform: "danuni", format: "danuni.v3.bundle", source_media: None,
      adapter_id: "", adapter_version: "", default_fidelity: None, extensions: [],
    }],
  }
  let cfg : @v3.FederationDedupeConfig = {
    self_instance_id: "self-node",
    instance_ext_type: Some(ext_key),
  }
  let resp = run_plugin({
    ..Default::default(),
    plugin_id: "dan_any.plugin.federation-dedupe",
    method_: "dedupe",
    payload: batch |> to_bytes,
    config: cfg |> to_bytes,
  })
  assert_eq(resp.status, @v3.PluginStatus::PLUGIN_STATUS_OK)
  let out = @v3.DanmakuBundle::read(@lib.BytesReader::from_bytes(resp.output_bundle))
  assert_eq(out.records.length(), 2)
  assert_eq(out.records[0].id, "r1")
  assert_eq(out.records[1].id, "r2")

  let bad_method = run_plugin({
    ..Default::default(),
    plugin_id: "dan_any.plugin.federation-dedupe",
    method_: "other",
  })
  assert_eq(bad_method.status, @v3.PluginStatus::PLUGIN_STATUS_UNKNOWN_METHOD)

  let bad_payload = run_plugin({
    ..Default::default(),
    plugin_id: "dan_any.plugin.federation-dedupe",
    method_: "dedupe",
    payload: Bytes::from_array([0x0F]),
    config: cfg |> to_bytes,
  })
  assert_eq(bad_payload.status, @v3.PluginStatus::PLUGIN_STATUS_BAD_INPUT)

  let bad_config = run_plugin({
    ..Default::default(),
    plugin_id: "dan_any.plugin.federation-dedupe",
    method_: "dedupe",
    payload: batch |> to_bytes,
    config: Bytes::from_array([0x0F]),
  })
  assert_eq(bad_config.status, @v3.PluginStatus::PLUGIN_STATUS_BAD_INPUT)
}
