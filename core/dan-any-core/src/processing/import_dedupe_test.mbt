// 导入期无重复约束测试：platform_id 严格去重 + 内容主键 upsert（namespace = adapter_id）。

fn d_mk_data(text : String) -> @v3.Danmaku {
  {
    time: Some({ position_ms: 1000U, duration_ms: None }),
    author: None,
    classification: None,
    appearance: None,
    content: Some({ body: @v3.DanmakuContent_Body::Text(text) }),
    send_time: None,
  }
}

fn d_mk_rec(id : String, text : String) -> @v3.DanmakuRecord {
  let data = d_mk_data(text)
  { id, data: Some(data), content_digest: Some(@digest.semantic_digest(data)), }
}

fn d_mk_origin_with_pid(id : String, adapter : String, platform : String, pid : String) -> @v3.OriginRecord {
  {
    id,
    platform,
    format: "test",
    source_media: None,
    source_danmaku: None,
    source_author: None,
    adapter_id: adapter,
    adapter_version: "1",
    fidelity: None,
    imported_at_ms: None,
    extensions: [@json_ext.make_platform_id_ext(platform, pid)],
  }
}

fn d_mk_batch(
  recs : Array[@v3.DanmakuRecord],
  origins : Array[@v3.OriginRecord],
) -> @v3.ImportBatch {
  let links = []
  for i in 0..<recs.length() {
    let link : @v3.OriginLink = { record_id: recs[i].id, origins: [{ origin_id: origins[i].id, locator: None, raw: None }] }
  links.push(link)
  }
  {
    records: recs,
    origins,
    origin_links: links,
    attachments: [],
    preservation: None,
    weight_signals: [],
    relations: [],
    merge_groups: [],
  }
}

///|
test "platform_id 严格去重：同 adapter 内同 ID 删后到，来源关联并入保留记录" {
  let batch = d_mk_batch(
    [d_mk_rec("r1", "a"), d_mk_rec("r2", "a")],
    [
      d_mk_origin_with_pid("o1", "dan_any.adapter.test", "bili", "d1"),
      d_mk_origin_with_pid("o2", "dan_any.adapter.test", "bili", "d1"),
    ],
  )
  let (out, stats) = import_dedupe(batch)
  assert_eq(out.records.length(), 1)
  assert_eq(stats.platform_id_removed, 1)
  assert_eq(out.origin_links.length(), 1)
  assert_eq(out.origin_links[0].origins.length(), 2)
  // 两个来源身份不同（origin_id 不同），平台 ID 相同只合并记录、不合并来源记录
  assert_eq(out.origins.length(), 2)
  assert_eq(out.relations.length(), 0)
  assert_eq(out.merge_groups.length(), 0)
}

///|
test "platform_id 严格去重：跨 adapter 同 ID 不去重（保留各自 raw 扩展）" {
  let batch = d_mk_batch(
    [d_mk_rec("r1", "a"), d_mk_rec("r2", "a")],
    [
      d_mk_origin_with_pid("o1", "dan_any.adapter.bili-pb", "bili", "d1"),
      d_mk_origin_with_pid("o2", "dan_any.adapter.bili-json-up", "bili", "d1"),
    ],
  )
  let (out, stats) = import_dedupe(batch)
  assert_eq(out.records.length(), 2)
  assert_eq(stats.platform_id_removed, 0)
  assert_eq(out.origins.length(), 2)
}

///|
test "内容主键 upsert：同 adapter 同 digest 不同来源合成一条 multi-origin" {
  let batch = d_mk_batch(
    [d_mk_rec("r1", "same"), d_mk_rec("r2", "same")],
    [
      d_mk_origin_with_pid("o1", "dan_any.adapter.test", "bili", "d1"),
      d_mk_origin_with_pid("o2", "dan_any.adapter.test", "bili", "d2"),
    ],
  )
  let (out, stats) = import_dedupe(batch)
  assert_eq(out.records.length(), 1)
  assert_eq(stats.content_key_removed, 1)
  assert_eq(out.origin_links[0].origins.length(), 2)
  assert_eq(out.origins.length(), 2)
}

///|
test "无可可靠 ID 的来源跳过 platform_id 去重；内容主键按 digest 仍生效" {
  let o1 = d_mk_origin_with_pid("o1", "dan_any.adapter.test", "bili", "d1")
  let o2 = d_mk_origin_with_pid("o2", "dan_any.adapter.test", "bili", "d1")
  o2.extensions = []
  let batch = d_mk_batch([d_mk_rec("r1", "x"), d_mk_rec("r2", "x")], [o1, o2])
  let (out, stats) = import_dedupe(batch)
  assert_eq(stats.platform_id_removed, 0)
  assert_eq(out.records.length(), 1) // 内容主键仍合并
}
