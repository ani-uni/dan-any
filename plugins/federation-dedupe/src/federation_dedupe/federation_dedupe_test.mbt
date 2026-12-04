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
    platform: "danuni",
    format: "danuni.v3.bundle",
    source_media: None,
    source_danmaku: Some({ domain: "danuni", id: "d1" }),
    source_author: None,
    adapter_id: "dan_any.adapter.danuni-v3-bundle",
    adapter_version: "1", fidelity: None, imported_at_ms: None,
    extensions: if instance.is_empty() { [] } else { [@json_ext.make_instance_id_ext("danuni", instance)] },
  }
}

fn d_call(digests : Array[@v3.DanmakuRecord], origins : Array[@v3.OriginRecord]) -> @v3.PluginResponse {
  let links = []
  for i in 0..<digests.length() {
    let link : @v3.OriginLink = { record_id: digests[i].id, origins: [{ origin_id: origins[i].id, locator: None, raw: None }] }
    links.push(link)
  }
  let batch : @v3.ImportBatch = {
    records: digests, origins, origin_links: links, attachments: [],
    preservation: None, weight_signals: [], relations: [], merge_groups: [],
    dedupe_report: None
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
    batch: buf.to_bytes(),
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
  assert_eq(resp.status, 0)
  let out = @v3.ImportBatch::read(@lib.BytesReader::from_bytes(resp.batch))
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
  let batch : @v3.ImportBatch = {
    records: [], origins: [], origin_links: [], attachments: [],
    preservation: None, weight_signals: [], relations: [], merge_groups: [],
    dedupe_report: None,
  }
  let buf : @buffer.Buffer = Buffer()
  ignore(try { batch.write(buf); Ok(()) } catch { e => Err(e) })
  let cbuf : @buffer.Buffer = Buffer()
  ignore(try { cfg.write(cbuf); Ok(()) } catch { e => Err(e) })
  run_plugin(@v3.PluginRequest::{
    ..Default::default(),
    plugin_id,
    method_: "dedupe",
    batch: buf.to_bytes(),
    config: cbuf.to_bytes(),
    created_at_ms: 0UL,
  })
}

///|
test "federation-dedupe：错误 plugin_id / 空 self_instance_id 返回 BAD_INPUT" {
  let cfg = @v3.FederationDedupeConfig::{ self_instance_id: "self", instance_ext_type: None }
  assert_eq(d_call_with("wrong-plugin", cfg).status, 3)
  let empty_cfg = @v3.FederationDedupeConfig::{ self_instance_id: "", instance_ext_type: None }
  assert_eq(d_call_with("dan_any.plugin.federation-dedupe", empty_cfg).status, 3)
}

///|
test "federation-dedupe：无 instance 扩展的记录被当外部，不被当自身" {
  let resp = d_call(
    [d_record("r1"), d_record("r2")],
    [d_origin("o1", ""), d_origin("o2", "self")],
  )
  assert_eq(resp.status, 0)
  let out = @v3.ImportBatch::read(@lib.BytesReader::from_bytes(resp.batch))
  assert_eq(out.records.length(), 2) // 一条自身保留 + 一条外部代表
  assert_eq(out.origins.length(), 2)
}
