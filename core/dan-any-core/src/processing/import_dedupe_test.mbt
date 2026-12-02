// 导入期无重复约束测试：platform_id 严格去重 + 内容主键 upsert（namespace = adapter_id）。

///| 从 record 读出显示文本（断言最后一条胜出）。
fn d_text(r : @v3.DanmakuRecord) -> String {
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
    dedupe_report: None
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

///|
test "严格去重：组内最后一条整条记录胜出" {
  let batch = d_mk_batch(
    [d_mk_rec("r1", "old"), d_mk_rec("r2", "new")],
    [
      d_mk_origin_with_pid("o1", "dan_any.adapter.test", "bili", "d1"),
      d_mk_origin_with_pid("o2", "dan_any.adapter.test", "bili", "d1"),
    ],
  )
  let (out, stats) = import_dedupe(batch)
  assert_eq(out.records.length(), 1)
  assert_eq(d_text(out.records[0]), "new")
  assert_eq(stats.platform_id_removed, 1)
  assert_eq(out.origin_links[0].origins.length(), 2)
}

///|
test "内容主键 upsert：同键最后一条整条记录胜出（不同 platform_id）" {
  // 文本不同 → digest 不同，不应被内容主键合并；同文本不同 ID → 严格键不命中，内容键合并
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
}

///|
test "extract_dedupe_keys：严格键 + 内容键按记录顺序抽取，重复键只出现一次" {
  let batch = d_mk_batch(
    [d_mk_rec("r1", "x"), d_mk_rec("r2", "x"), d_mk_rec("r3", "y")],
    [
      d_mk_origin_with_pid("o1", "dan_any.adapter.test", "bili", "d1"),
      d_mk_origin_with_pid("o2", "dan_any.adapter.test", "bili", "d1"),
      d_mk_origin_with_pid("o3", "dan_any.adapter.test", "bili", "d2"),
    ],
  )
  let keys = extract_dedupe_keys(batch)
  assert_eq(keys.strict.length(), 2)
  assert_eq(keys.content.length(), 2)
  assert_eq(keys.strict[0] != keys.strict[1], true)
  assert_eq(keys.content[0] != keys.content[1], true)
}

///|
test "filter_by_keys：跨批次——外部已存键的记录全部过滤，新键返回" {
  let first = d_mk_batch(
    [d_mk_rec("r1", "x")],
    [d_mk_origin_with_pid("o1", "dan_any.adapter.test", "bili", "d1")],
  )
  let keys = extract_dedupe_keys(first)
  let seen_strict : Map[String, Bool] = Map([])
  let seen_content : Map[String, Bool] = Map([])
  for k in keys.strict { seen_strict[k] = true }
  for k in keys.content { seen_content[k] = true }
  let second = d_mk_batch(
    [d_mk_rec("r1", "x"), d_mk_rec("r2", "y")],
    [
      d_mk_origin_with_pid("o1", "dan_any.adapter.test", "bili", "d1"),
      d_mk_origin_with_pid("o2", "dan_any.adapter.test", "bili", "d2"),
    ],
  )
  let (out, new_keys, stats) = filter_by_keys(second, seen_strict, seen_content)
  assert_eq(out.records.length(), 1)
  assert_eq(d_text(out.records[0]), "y")
  assert_eq(new_keys.strict.length(), 1)
  assert_eq(new_keys.content.length(), 1)
  assert_eq(stats.platform_id_removed, 1)
}

///|
test "dedupe_report 写入 ImportBatch：计数与 stats 一致" {
  let batch = d_mk_batch(
    [d_mk_rec("r1", "a"), d_mk_rec("r2", "a")],
    [
      d_mk_origin_with_pid("o1", "dan_any.adapter.test", "bili", "d1"),
      d_mk_origin_with_pid("o2", "dan_any.adapter.test", "bili", "d1"),
    ],
  )
  let (out, _) = import_dedupe(batch)
  match out.dedupe_report {
    Some(report) => {
      assert_eq(report.input_count, 2U)
      assert_eq(report.output_count, 1U)
      assert_eq(report.platform_id_removed, 1U)
      assert_eq(report.algorithm_id, "dan_any.processing.import_dedupe")
    }
    None => assert_eq(1, 0)
  }
}

///|
test "严格键胜出优先于内容键：同 dmid 的最后提交不被异内容键覆盖" {
  // r1/r2 同 dmid d1（严格键组），r2 胜出；r3 与 r2 同文本（内容键），
  // 但 r3 走的是另一 dmid d2 → 内容键尝试覆盖时应保留 r2
  let batch = d_mk_batch(
    [d_mk_rec("r1", "old"), d_mk_rec("r2", "new"), d_mk_rec("r3", "new")],
    [
      d_mk_origin_with_pid("o1", "dan_any.adapter.test", "bili", "d1"),
      d_mk_origin_with_pid("o2", "dan_any.adapter.test", "bili", "d1"),
      d_mk_origin_with_pid("o3", "dan_any.adapter.test", "bili", "d2"),
    ],
  )
  let (out, _) = import_dedupe(batch)
  assert_eq(d_text(out.records[0]), "new")
}
