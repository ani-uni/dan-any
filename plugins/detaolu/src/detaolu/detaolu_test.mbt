// detaolu 测试：黑名单删除、白名单跳过、时间窗相似合并、代表记录。

///|
fn mk(id : String, pos : UInt, text : String, placement : @v3.Placement) -> @v3.DanmakuRecord {
  let d : @v3.Danmaku = {
    time: Some({ position_ms: pos, duration_ms: None }),
    author: Some({ id: Some({ domain: "bili", id: id }) }),
    classification: None,
    appearance: Some({ placement, font: None }),
    content: Some({ body: @v3.DanmakuContent_Body::Text(text) }),
    send_time: None,
  }
  { id, data: Some(d), content_digest: None }
}

///|
fn config() -> @v3.DetaoluConfig {
  @v3.DetaoluConfig::{
    time_window_ms: 30000U,
    max_edit_distance: 2U,
    max_cosine: 100U,
    trim_ending: true,
    trim_space: true,
    trim_width: true,
    force_rules: [],
    whitelist: [],
    blacklist: [],
    cross_mode: true,
    keep_whitelist_untouched: false,
    min_weight: 0.0,
    weight_prefixes: [],
    non_strict: false,
  }
}

///|
fn batch(records : Array[@v3.DanmakuRecord]) -> @v3.DanmakuBundle {
  { records, origins: [], origin_links: [], attachments: [], preservation: None, weight_signals: [], relations: [], merge_groups: [], dedupe_report: None, header: None }
}

///|
fn idp() -> @identity.DeterministicRecordIdProvider {
  @identity.DeterministicRecordIdProvider::new(1L)
}

///|
test "identical 文本在时间窗内合并，代表文本取出现最多者" {
  let recs = [
    mk("a", 1000U, "2333", @v3.PLACEMENT_SCROLL_RTL),
    mk("b", 2000U, "2333", @v3.PLACEMENT_SCROLL_RTL),
    mk("c", 3000U, "666", @v3.PLACEMENT_SCROLL_RTL),
    mk("d", 4000U, "2333", @v3.PLACEMENT_SCROLL_RTL),
  ]
  let out = detaolu(batch(recs), config(), idp(), None)
  assert_eq(out.batch.records.length(), 2)
  assert_eq(out.report.merged_count, 1U)
  let merged = out.batch.records[0]
  guard! merged.data is Some(d)
  match d.content.unwrap().body {
    @v3.DanmakuContent_Body::Text(t) => assert_eq(t, "2333")
    _ => fail("text expected")
  }
  assert_eq(out.batch.merge_groups[0].member_count, 3U)
  assert_eq(out.batch.relations.length(), 3)
}

///|
test "edit distance 合并相近错别字" {
  let recs = [
    mk("a", 1000U, "你指尖跃动的电光", @v3.PLACEMENT_SCROLL_RTL),
    mk("b", 2000U, "你之间跃动的电光", @v3.PLACEMENT_SCROLL_RTL),
  ]
  let out = detaolu(batch(recs), config(), idp(), None)
  assert_eq(out.report.merged_count, 1U)
}

///|
test "blacklist 删除并出报告；whitelist 可跳过合并" {
  let c = config()
  c.blacklist = [@v3.DetaoluRegexRule::{ pattern: "广告", is_regex: false }]
  let recs = [mk("a", 1000U, "广告", @v3.PLACEMENT_SCROLL_RTL), mk("b", 2000U, "正常", @v3.PLACEMENT_SCROLL_RTL)]
  let out = detaolu(batch(recs), c, idp(), None)
  assert_eq(out.batch.records.length(), 1)
  assert_eq(out.report.dropped_count, 1U)
  match out.report.filter_decisions[0].rule_id {
    Some(r) => assert_eq(r, "blacklist")
    None => fail("rule expected")
  }
  let c2 = config()
  c2.whitelist = [@v3.DetaoluRegexRule::{ pattern: "OK", is_regex: false }]
  c2.keep_whitelist_untouched = true
  let recs2 = [mk("a", 1000U, "OK", @v3.PLACEMENT_SCROLL_RTL), mk("b", 2000U, "OK", @v3.PLACEMENT_SCROLL_RTL)]
  let out2 = detaolu(batch(recs2), c2, idp(), None)
  assert_eq(out2.report.merged_count, 0U)
}

///|
test "cross_mode=false 不跨滚动/顶部合并" {
  let c = config()
  c.cross_mode = false
  let recs = [mk("a", 1000U, "同文", @v3.PLACEMENT_SCROLL_RTL), mk("b", 2000U, "同文", @v3.PLACEMENT_TOP)]
  let out = detaolu(batch(recs), c, idp(), None)
  assert_eq(out.batch.records.length(), 2)
}

///|
test "归一化：末尾标点/全半角/空白" {
  let recs = [
    mk("a", 1000U, "hello！", @v3.PLACEMENT_SCROLL_RTL),
    mk("b", 2000U, "hello", @v3.PLACEMENT_SCROLL_RTL),
  ]
  let out = detaolu(batch(recs), config(), idp(), None)
  assert_eq(out.report.merged_count, 1U)
}

///|
test "non_strict 默认关闭：报告使用严格算法 id" {
  let recs = [
    mk("a", 1000U, "同文", @v3.PLACEMENT_SCROLL_RTL),
    mk("b", 2000U, "同文", @v3.PLACEMENT_SCROLL_RTL),
  ]
  let out = detaolu(batch(recs), config(), idp(), None)
  assert_eq(out.report.algorithm_id, "dan_any.plugin.detaolu")
  assert_eq(out.report.merged_count, 1U)
}

///|
test "non_strict 只改作用域：批内聚类不变、报告标注模式" {
  let c = config()
  c.non_strict = true
  let recs = [
    mk("a", 1000U, "同文", @v3.PLACEMENT_SCROLL_RTL),
    mk("b", 2000U, "同文", @v3.PLACEMENT_SCROLL_RTL),
    mk("c", 3000U, "另一条", @v3.PLACEMENT_SCROLL_RTL),
  ]
  let out = detaolu(batch(recs), c, idp(), None)
  // 批内仍合并（算法不变），只是模式标注为 non_strict。
  assert_eq(out.batch.records.length(), 2)
  assert_eq(out.report.merged_count, 1U)
  assert_eq(out.report.algorithm_id, "dan_any.plugin.detaolu.non_strict")
  assert_eq(out.batch.merge_groups[0].algorithm_id, "dan_any.plugin.detaolu.non_strict")
}


///|
fn[T : @lib.Write] to_bytes(msg : T) -> Bytes {
  let buf : @buffer.Buffer = Buffer()
  ignore(try { msg.write(buf); Ok(()) } catch { e => Err(e) })
  buf.to_bytes()
}

///|
test "plugin_manifest：声明五个方法的精确类型与能力" {
  let manifest = plugin_manifest()
  assert_eq(manifest.plugin_id, "dan_any.plugin.detaolu")
  assert_eq(manifest.version, "0.1.0")
  assert_eq(manifest.methods.length(), 5)
  let names = ["run", "strict_deduplicate", "dedupe", "merge", "similar"]
  let reports = ["dan_any.v3.DetaoluReport", "dan_any.v3.DetaoluReport", "", "", ""]
  let resumable = [true, false, false, false, true]
  for i in 0..<names.length() {
    let spec = manifest.methods[i]
    assert_eq(spec.name, names[i])
    assert_eq(spec.input_type, "dan_any.v3.DanmakuBundle")
    assert_eq(spec.config_type, "dan_any.v3.DetaoluConfig")
    assert_eq(spec.report_type, reports[i])
    assert_eq(spec.returns_bundle, true)
    assert_eq(spec.resumable, resumable[i])
  }
}

///|
test "run_plugin / 会话：错误 plugin_id 返回 UNKNOWN_PLUGIN" {
  let req : @v3.PluginRequest = {
    ..Default::default(),
    plugin_id: "wrong-plugin",
    method_: "run",
    payload: (batch([])) |> to_bytes,
  }
  assert_eq(run_plugin(req).status, @v3.PluginStatus::PLUGIN_STATUS_UNKNOWN_PLUGIN)
  let session = DetaoluPluginSession::new(req)
  match session.step(1) {
    @adapter_api.ExportStep::Done(bytes) => {
      let sresp = @v3.PluginResponse::read(@lib.BytesReader::from_bytes(bytes))
      assert_eq(sresp.status, @v3.PluginStatus::PLUGIN_STATUS_UNKNOWN_PLUGIN)
    }
    @adapter_api.ExportStep::Running(_, _) => abort("expected Done")
  }
}

///|
test "run_plugin / PluginResponse 往返：run 产出 bundle 与 report" {
  let req : @v3.PluginRequest = {
    ..Default::default(),
    plugin_id: "dan_any.plugin.detaolu",
    method_: "run",
    payload: (batch([])) |> to_bytes,
    created_at_ms: 100UL,
  }
  let resp = run_plugin(req)
  assert_eq(resp.status, @v3.PluginStatus::PLUGIN_STATUS_OK)
  let out = @v3.DanmakuBundle::read(@lib.BytesReader::from_bytes(resp.output_bundle))
  assert_eq(out.records.length(), 0)
  let report = @v3.DetaoluReport::read(@lib.BytesReader::from_bytes(resp.report))
  assert_eq(report.input_count, 0U)
  let resp2 = @v3.PluginResponse::read(@lib.BytesReader::from_bytes(resp |> to_bytes))
  assert_eq(resp2.status, resp.status)
  assert_eq(resp2.output_bundle, resp.output_bundle)
  assert_eq(resp2.report, resp.report)
  let req2 = @v3.PluginRequest::read(@lib.BytesReader::from_bytes(req |> to_bytes))
  assert_eq(req2.plugin_id, req.plugin_id)
  assert_eq(req2.created_at_ms, req.created_at_ms)
}
