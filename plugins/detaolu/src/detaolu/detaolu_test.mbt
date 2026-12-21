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
    append_count_suffix: None,
    count_suffix_format: None,
    normalize_by_distinct_origins: None,
    blacklist_sample_limit: None,
  }
}

///|
fn batch(records : Array[@v3.DanmakuRecord]) -> @v3.DanmakuBundle {
  { records, origins: [], origin_links: [], attachments: [], preservation: None, weight_signals: [], relations: [], merge_groups: [], dedupe_report: None, header: None, origin_metas: [] }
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

///|
fn record_text(r : @v3.DanmakuRecord) -> String {
  match r.data {
    Some(d) =>
      match d.content {
        Some(c) =>
          match c.body {
            @v3.DanmakuContent_Body::Text(t) => t
            _ => ""
          }
        None => ""
      }
    None => ""
  }
}

///|
fn mk_origin_meta(platform : String) -> @v3.OriginMeta {
  {
    platform,
    format: "\{platform}.json",
    source_media: None,
    adapter_id: "",
    adapter_version: "",
    default_fidelity: None,
    extensions: [],
  }
}

///|
fn mk_origin(id : String, meta_index : UInt) -> @v3.OriginRecord {
  {
    id,
    meta_index,
    source_danmaku: None,
    source_author: None,
    fidelity: None,
    imported_at_ms: None,
    extensions: [],
    platform_id: "",
  }
}

///|
test "append_count_suffix：默认后缀追加计数" {
  let c = config()
  c.append_count_suffix = Some(true)
  let recs = [
    mk("a", 1000U, "同文", @v3.PLACEMENT_SCROLL_RTL),
    mk("b", 2000U, "同文", @v3.PLACEMENT_SCROLL_RTL),
  ]
  let out = detaolu(batch(recs), c, idp(), None)
  assert_eq(out.batch.records.length(), 1)
  assert_eq(record_text(out.batch.records[0]), "同文\u{200A}x\u{200A}2")
  assert_true(out.batch.records[0].content_digest is Some(_))
  assert_eq(out.report.clusters[0].representative_text, "同文")
}

///|
test "append_count_suffix：自定义格式" {
  let c = config()
  c.append_count_suffix = Some(true)
  c.count_suffix_format = Some("{text} ({count})")
  let recs = [
    mk("a", 1000U, "同文", @v3.PLACEMENT_SCROLL_RTL),
    mk("b", 2000U, "同文", @v3.PLACEMENT_SCROLL_RTL),
    mk("c", 3000U, "同文", @v3.PLACEMENT_SCROLL_RTL),
  ]
  let out = detaolu(batch(recs), c, idp(), None)
  assert_eq(record_text(out.batch.records[0]), "同文 (3)")
}

///|
test "normalize_by_distinct_origins：按不同来源数归一化计数" {
  let c = config()
  c.append_count_suffix = Some(true)
  c.normalize_by_distinct_origins = Some(true)
  let recs = [
    mk("r1", 1000U, "同文", @v3.PLACEMENT_SCROLL_RTL),
    mk("r2", 2000U, "同文", @v3.PLACEMENT_SCROLL_RTL),
    mk("r3", 3000U, "同文", @v3.PLACEMENT_SCROLL_RTL),
    mk("r4", 4000U, "同文", @v3.PLACEMENT_SCROLL_RTL),
  ]
  let b : @v3.DanmakuBundle = {
    ..batch(recs),
    origins: [mk_origin("o1", 0U), mk_origin("o2", 1U)],
    origin_metas: [mk_origin_meta("renren"), mk_origin_meta("bili")],
    origin_links: [
      { record_id: "r1", origins: [{ origin_id: "o1", locator: None, raw: None }] },
      { record_id: "r2", origins: [{ origin_id: "o1", locator: None, raw: None }] },
      { record_id: "r3", origins: [{ origin_id: "o2", locator: None, raw: None }] },
      { record_id: "r4", origins: [{ origin_id: "o2", locator: None, raw: None }] },
    ],
  }
  let out = detaolu(b, c, idp(), None)
  assert_eq(out.batch.records.length(), 1)
  assert_eq(record_text(out.batch.records[0]), "同文\u{200A}x\u{200A}2")
  // 无来源时按 1 个来源计，计数不变。
  let recs2 = [
    mk("a", 1000U, "同文", @v3.PLACEMENT_SCROLL_RTL),
    mk("b", 2000U, "同文", @v3.PLACEMENT_SCROLL_RTL),
  ]
  let out2 = detaolu(batch(recs2), c, idp(), None)
  assert_eq(record_text(out2.batch.records[0]), "同文\u{200A}x\u{200A}2")
  // 归一化结果小于等于 1 时不追加后缀。
  let recs3 = [
    mk("a", 1000U, "同文", @v3.PLACEMENT_SCROLL_RTL),
    mk("b", 2000U, "同文", @v3.PLACEMENT_SCROLL_RTL),
  ]
  let b3 : @v3.DanmakuBundle = {
    ..batch(recs3),
    origins: [mk_origin("o1", 0U), mk_origin("o2", 1U)],
    origin_metas: [mk_origin_meta("renren"), mk_origin_meta("bili")],
    origin_links: [
      { record_id: "a", origins: [{ origin_id: "o1", locator: None, raw: None }] },
      { record_id: "b", origins: [{ origin_id: "o2", locator: None, raw: None }] },
    ],
  }
  let out3 = detaolu(b3, c, idp(), None)
  assert_eq(record_text(out3.batch.records[0]), "同文")
}

///|
test "blacklist_stats：按规则统计命中与样本上限" {
  let c = config()
  c.blacklist = [
    @v3.DetaoluRegexRule::{ pattern: "广告", is_regex: false },
    @v3.DetaoluRegexRule::{ pattern: "刷屏", is_regex: false },
    @v3.DetaoluRegexRule::{ pattern: "未命中", is_regex: false },
  ]
  c.blacklist_sample_limit = Some(2U)
  let recs = [
    mk("a", 1000U, "广告1", @v3.PLACEMENT_SCROLL_RTL),
    mk("b", 2000U, "广告2", @v3.PLACEMENT_SCROLL_RTL),
    mk("c", 3000U, "广告3", @v3.PLACEMENT_SCROLL_RTL),
    mk("d", 4000U, "刷屏X", @v3.PLACEMENT_SCROLL_RTL),
    mk("e", 5000U, "正常", @v3.PLACEMENT_SCROLL_RTL),
  ]
  let out = detaolu(batch(recs), c, idp(), None)
  assert_eq(out.report.blacklist_stats.length(), 3)
  assert_eq(out.report.blacklist_stats[0].pattern, "广告")
  assert_eq(out.report.blacklist_stats[0].hit_count, 3U)
  assert_eq(out.report.blacklist_stats[0].samples.length(), 2)
  assert_eq(out.report.blacklist_stats[0].samples[0], "广告1")
  assert_eq(out.report.blacklist_stats[0].samples[1], "广告2")
  assert_eq(out.report.blacklist_stats[1].pattern, "刷屏")
  assert_eq(out.report.blacklist_stats[1].hit_count, 1U)
  assert_eq(out.report.blacklist_stats[1].samples.length(), 1)
  assert_eq(out.report.blacklist_stats[1].samples[0], "刷屏X")
  assert_eq(out.report.blacklist_stats[2].pattern, "未命中")
  assert_eq(out.report.blacklist_stats[2].hit_count, 0U)
  assert_eq(out.report.blacklist_stats[2].samples.length(), 0)
  // 样本上限为 0 时不收集样本；默认上限为 5。
  let c0 = config()
  c0.blacklist = [@v3.DetaoluRegexRule::{ pattern: "广告", is_regex: false }]
  c0.blacklist_sample_limit = Some(0U)
  let out0 = detaolu(batch(recs), c0, idp(), None)
  assert_eq(out0.report.blacklist_stats[0].hit_count, 3U)
  assert_eq(out0.report.blacklist_stats[0].samples.length(), 0)
  let c5 = config()
  c5.blacklist = [@v3.DetaoluRegexRule::{ pattern: "广告", is_regex: false }]
  let many : Array[@v3.DanmakuRecord] = []
  for i in 0..<7 {
    many.push(mk("x\{i}", (i * 1000).reinterpret_as_uint(), "广告\{i}", @v3.PLACEMENT_SCROLL_RTL))
  }
  let out5 = detaolu(batch(many), c5, idp(), None)
  assert_eq(out5.report.blacklist_stats[0].hit_count, 7U)
  assert_eq(out5.report.blacklist_stats[0].samples.length(), 5)
  // 未配置黑名单时报告为空数组。
  let out_empty = detaolu(batch(recs), config(), idp(), None)
  assert_eq(out_empty.report.blacklist_stats.length(), 0)
}

///|
test "detaolu：不篡改输入、不误删、计数守恒、cosine_2gram 与 min_weight 边界" {
  let r1 = mk("r1", 1000U, "前方高能预警", @v3.PLACEMENT_SCROLL_RTL)
  let r2 = mk("r2", 2000U, "前方高能预警啊", @v3.PLACEMENT_SCROLL_RTL)
  let r3 = mk("r3", 3000U, "完全不同的句子", @v3.PLACEMENT_SCROLL_RTL)
  let b : @v3.DanmakuBundle = {
    ..batch([r1, r2, r3]),
    weight_signals: [
      { target_record_id: "r1", value: 0.5, algorithm_id: "w", algorithm_version: "1", computed_at_ms: None },
      { target_record_id: "r2", value: 0.5, algorithm_id: "w", algorithm_version: "1", computed_at_ms: None },
      { target_record_id: "r3", value: 0.49, algorithm_id: "w", algorithm_version: "1", computed_at_ms: None },
    ],
  }
  let snapshot = b |> to_bytes
  let c = config()
  c.max_edit_distance = 0U
  c.max_cosine = 80U
  c.min_weight = 0.5
  let out = detaolu(b, c, idp(), Some(10UL))
  assert_eq(b |> to_bytes, snapshot)
  assert_eq(out.report.input_count, 3U)
  assert_eq(out.report.kept_count, 2U)
  assert_eq(out.report.dropped_count, 1U)
  assert_eq(out.report.input_count, out.report.kept_count + out.report.dropped_count)
  assert_eq(out.report.filter_decisions.length(), 3)
  assert_eq(out.report.merged_count, 1U)
  assert_eq(out.batch.records.length(), 1)
  assert_eq(out.report.clusters[0].similarity_reasons, ["cosine_2gram"])
  assert_eq(out.report.clusters[0].representative_text, "前方高能预警")
  assert_eq(out.batch.weight_signals, b.weight_signals)
}

///|
test "run_plugin：strict_deduplicate / dedupe / merge / similar 保序不误删与阈值边界" {
  let o1 : @v3.OriginRecord = { ..mk_origin("o1", 0U), platform_id: "pid-1" }
  let o2 : @v3.OriginRecord = { ..mk_origin("o2", 0U), platform_id: "pid-1" }
  let o3 : @v3.OriginRecord = { ..mk_origin("o3", 0U), platform_id: "" }
  let r1 = mk("r1", 1000U, "same", @v3.PLACEMENT_SCROLL_RTL)
  let r2 = mk("r2", 2000U, "same", @v3.PLACEMENT_SCROLL_RTL)
  let r3 = mk("r3", 3000U, "unkeyed", @v3.PLACEMENT_SCROLL_RTL)
  let b_strict : @v3.DanmakuBundle = {
    ..batch([r1, r2, r3]),
    origin_metas: [mk_origin_meta("bili")],
    origins: [o1, o2, o3],
    origin_links: [
      { record_id: "r1", origins: [{ origin_id: "o1", locator: None, raw: None }] },
      { record_id: "r2", origins: [{ origin_id: "o2", locator: None, raw: None }] },
      { record_id: "r3", origins: [{ origin_id: "o3", locator: None, raw: None }] },
    ],
  }
  let strict_resp = run_plugin({
    ..Default::default(),
    plugin_id: "dan_any.plugin.detaolu",
    method_: "strict_deduplicate",
    payload: b_strict |> to_bytes,
  })
  assert_eq(strict_resp.status, @v3.PluginStatus::PLUGIN_STATUS_OK)
  let strict_out = @v3.DanmakuBundle::read(@lib.BytesReader::from_bytes(strict_resp.output_bundle))
  let strict_rep = @v3.DetaoluReport::read(@lib.BytesReader::from_bytes(strict_resp.report))
  assert_eq(strict_rep.kept_count, 2U)
  assert_eq(strict_rep.dropped_count, 1U)
  assert_eq(strict_out.records.length(), 2)
  assert_eq(strict_out.records[0].id, "r1")
  assert_eq(strict_out.records[1].id, "r3")
  assert_eq(strict_out.origin_links[0].origins.length(), 2)

  // dedupe 不删除任何记录，仅对合法 sha256 32 字节重复添加 RELATION_DUPLICATE。
  let d = r1.data.unwrap()
  let dig = @digest.semantic_digest(d)
  let rd1 : @v3.DanmakuRecord = { ..r1, content_digest: Some(dig) }
  let rd2 : @v3.DanmakuRecord = { ..r2, content_digest: Some(dig) }
  let rd3 : @v3.DanmakuRecord = { ..r3, content_digest: Some({ algorithm: "md5", value: Bytes::make(32, b'\x01') }) }
  let dedupe_resp = run_plugin({
    ..Default::default(),
    plugin_id: "dan_any.plugin.detaolu",
    method_: "dedupe",
    payload: batch([rd2, rd1, rd3]) |> to_bytes,
  })
  assert_eq(dedupe_resp.status, @v3.PluginStatus::PLUGIN_STATUS_OK)
  let dedupe_out = @v3.DanmakuBundle::read(@lib.BytesReader::from_bytes(dedupe_resp.output_bundle))
  assert_eq(dedupe_out.records.length(), 3)
  assert_eq(dedupe_out.relations.length(), 1)
  assert_eq(dedupe_out.relations[0].source_id, "r1")
  assert_eq(dedupe_out.relations[0].target_id, "r2")

  // merge：time_window_ms == 0 不合并；非文本不合并且不删除。
  let r_native : @v3.DanmakuRecord = {
    id: "rn",
    data: Some({
      time: Some({ position_ms: 1500U, duration_ms: None }),
      author: None, classification: None, appearance: None,
      content: Some({ body: @v3.DanmakuContent_Body::Native(@utf8.encode("bin")) }),
      send_time: None,
    }),
    content_digest: None,
  }
  let c_zero = config()
  c_zero.time_window_ms = 0U
  let merge_zero = run_plugin({
    ..Default::default(),
    plugin_id: "dan_any.plugin.detaolu",
    method_: "merge",
    payload: batch([r2, r1, r_native]) |> to_bytes,
    config: c_zero |> to_bytes,
  })
  assert_eq(merge_zero.status, @v3.PluginStatus::PLUGIN_STATUS_OK)
  let mz_out = @v3.DanmakuBundle::read(@lib.BytesReader::from_bytes(merge_zero.output_bundle))
  assert_eq(mz_out.records.length(), 3)
  assert_eq(mz_out.merge_groups.length(), 0)
  assert_eq(mz_out.records[0].id, "r1")
  assert_eq(mz_out.records[1].id, "rn")
  assert_eq(mz_out.records[2].id, "r2")

  // similar：不同作者 diff=4000 刚好达 0.75，diff=4001 不达；不删记录。
  let s_a = mk("zb", 1000U, "wow", @v3.PLACEMENT_SCROLL_RTL)
  let s_b = mk("za", 5000U, "wow", @v3.PLACEMENT_SCROLL_RTL)
  let s_c = mk("zc", 5001U, "wow", @v3.PLACEMENT_SCROLL_RTL)
  let sim_resp = run_plugin({
    ..Default::default(),
    plugin_id: "dan_any.plugin.detaolu",
    method_: "similar",
    payload: batch([s_a, s_b, s_c]) |> to_bytes,
  })
  assert_eq(sim_resp.status, @v3.PluginStatus::PLUGIN_STATUS_OK)
  let sim_out = @v3.DanmakuBundle::read(@lib.BytesReader::from_bytes(sim_resp.output_bundle))
  assert_eq(sim_out.records.length(), 3)
  let mut has_ab = false
  let mut has_ac = false
  for rel in sim_out.relations {
    if rel.source_id == "za" && rel.target_id == "zb" { has_ab = true }
    if (rel.source_id == "zb" && rel.target_id == "zc") || (rel.source_id == "zc" && rel.target_id == "zb") {
      has_ac = true
    }
  }
  assert_true(has_ab)
  assert_false(has_ac)

  assert_eq(
    run_plugin({ ..Default::default(), plugin_id: "dan_any.plugin.detaolu", method_: "nope" }).status,
    @v3.PluginStatus::PLUGIN_STATUS_UNKNOWN_METHOD,
  )
  assert_eq(
    run_plugin({ ..Default::default(), plugin_id: "dan_any.plugin.detaolu", method_: "run", payload: Bytes::from_array([0x0F]) }).status,
    @v3.PluginStatus::PLUGIN_STATUS_BAD_INPUT,
  )
  assert_eq(
    run_plugin({ ..Default::default(), plugin_id: "dan_any.plugin.detaolu", method_: "run", payload: batch([]) |> to_bytes, config: Bytes::from_array([0x0F]) }).status,
    @v3.PluginStatus::PLUGIN_STATUS_BAD_INPUT,
  )
}
