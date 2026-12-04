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
fn batch(records : Array[@v3.DanmakuRecord]) -> @v3.ImportBatch {
  { records, origins: [], origin_links: [], attachments: [], preservation: None, weight_signals: [], relations: [], merge_groups: [], dedupe_report: None }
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

