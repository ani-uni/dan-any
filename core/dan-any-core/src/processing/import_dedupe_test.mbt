// 导入期无重复约束测试：platform_id 严格键优先；content_digest 只对无可靠 platform_id 的记录兜底。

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

fn d_mk_origin_with_pid(id : String, adapter : String, platform : String, pid : String) -> (@v3.OriginRecord, @v3.OriginMeta) {
  (
    {
      id,
      meta_index: 0U,
      source_danmaku: None,
      source_author: None,
      fidelity: None,
      imported_at_ms: None,
      extensions: [],
      platform_id: pid,
    },
    {
      platform,
      format: "test",
      source_media: None,
      adapter_id: adapter,
      adapter_version: "1",
      default_fidelity: None,
      extensions: [],
    },
  )
}

fn d_mk_origin_no_pid(id : String, adapter : String, platform : String) -> (@v3.OriginRecord, @v3.OriginMeta) {
  d_mk_origin_with_pid(id, adapter, platform, "")
}

fn d_mk_batch(
  recs : Array[@v3.DanmakuRecord],
  origin_pairs : Array[(@v3.OriginRecord, @v3.OriginMeta)],
) -> @v3.DanmakuBundle {
  let origins : Array[@v3.OriginRecord] = []
  let origin_metas : Array[@v3.OriginMeta] = []
  let links = []
  for i in 0..<origin_pairs.length() {
    let (o, m) = origin_pairs[i]
    let idx = @json_ext.intern_origin_meta(origin_metas, m)
    origins.push({ ..o, meta_index: idx })
  }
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
    header: None,
    dedupe_report: None,
    origin_metas,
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
test "严格键优先：不同 platform_id 同 digest 不折叠" {
  let batch = d_mk_batch(
    [d_mk_rec("r1", "same"), d_mk_rec("r2", "same")],
    [
      d_mk_origin_with_pid("o1", "dan_any.adapter.test", "bili", "d1"),
      d_mk_origin_with_pid("o2", "dan_any.adapter.test", "bili", "d2"),
    ],
  )
  let (out, stats) = import_dedupe(batch)
  assert_eq(out.records.length(), 2)
  assert_eq(stats.platform_id_removed, 0)
  assert_eq(stats.content_key_removed, 0)
  assert_eq(out.origin_links.length(), 2)
}

///|
test "内容兜底：仅无 platform_id 的记录按 digest 合并" {
  let batch = d_mk_batch(
    [d_mk_rec("r1", "same"), d_mk_rec("r2", "same")],
    [
      d_mk_origin_no_pid("o1", "dan_any.adapter.test", "bili"),
      d_mk_origin_no_pid("o2", "dan_any.adapter.test", "bili"),
    ],
  )
  let (out, stats) = import_dedupe(batch)
  assert_eq(out.records.length(), 1)
  assert_eq(stats.platform_id_removed, 0)
  assert_eq(stats.content_key_removed, 1)
  assert_eq(out.origin_links[0].origins.length(), 2)
  assert_eq(out.origins.length(), 2)
}

///|
test "内容兜底不跨层：有 ID 与无 ID 同 digest 都保留" {
  let batch = d_mk_batch(
    [d_mk_rec("r1", "same"), d_mk_rec("r2", "same")],
    [
      d_mk_origin_with_pid("o1", "dan_any.adapter.test", "bili", "d1"),
      d_mk_origin_no_pid("o2", "dan_any.adapter.test", "bili"),
    ],
  )
  let (out, stats) = import_dedupe(batch)
  assert_eq(out.records.length(), 2)
  assert_eq(stats.content_key_removed, 0)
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
test "同 dmid 的重复记录（record id 相同）折叠为一条" {
  let batch = d_mk_batch(
    [d_mk_rec("same-id", "x"), d_mk_rec("same-id", "x")],
    [
      d_mk_origin_with_pid("o1", "dan_any.adapter.test", "bili", "d1"),
      d_mk_origin_with_pid("o2", "dan_any.adapter.test", "bili", "d1"),
    ],
  )
  let (out, stats) = import_dedupe(batch)
  assert_eq(out.records.length(), 1)
  assert_eq(out.dedupe_report.unwrap().output_count, 1U)
  assert_eq(stats.platform_id_removed, 1)
}

///|
test "严格键组内最后一条胜出，异 dmid 记录保留" {
  let batch = d_mk_batch(
    [d_mk_rec("r1", "old"), d_mk_rec("r2", "new"), d_mk_rec("r3", "new")],
    [
      d_mk_origin_with_pid("o1", "dan_any.adapter.test", "bili", "d1"),
      d_mk_origin_with_pid("o2", "dan_any.adapter.test", "bili", "d1"),
      d_mk_origin_with_pid("o3", "dan_any.adapter.test", "bili", "d2"),
    ],
  )
  let (out, _) = import_dedupe(batch)
  assert_eq(out.records.length(), 2)
  assert_eq(d_text(out.records[0]), "new")
}

///|
test "extract_dedupe_keys：有严格键的记录不吐内容键，只有兜底记录吐" {
  let batch = d_mk_batch(
    [d_mk_rec("r1", "x"), d_mk_rec("r2", "x"), d_mk_rec("r3", "y"), d_mk_rec("r4", "z"), d_mk_rec("r5", "z")],
    [
      d_mk_origin_with_pid("o1", "dan_any.adapter.test", "bili", "d1"),
      d_mk_origin_with_pid("o2", "dan_any.adapter.test", "bili", "d1"),
      d_mk_origin_with_pid("o3", "dan_any.adapter.test", "bili", "d2"),
      d_mk_origin_no_pid("o4", "dan_any.adapter.test", "bili"),
      d_mk_origin_no_pid("o5", "dan_any.adapter.test", "bili"),
    ],
  )
  let keys = extract_dedupe_keys(batch)
  assert_eq(keys.strict.length(), 2)
  assert_eq(keys.content.length(), 1)
  assert_eq(keys.strict[0] != keys.strict[1], true)
}

///|
test "filter_by_keys：严格键过滤有 ID 记录，内容兜底只作用于无 ID 记录" {
  let first = d_mk_batch(
    [d_mk_rec("r1", "x")],
    [d_mk_origin_with_pid("o1", "dan_any.adapter.test", "bili", "d1")],
  )
  let keys = extract_dedupe_keys(first)
  assert_eq(keys.strict.length(), 1)
  assert_eq(keys.content.length(), 0)
  let seen_strict : Map[String, Bool] = Map([])
  let seen_content : Map[String, Bool] = Map([])
  for k in keys.strict { seen_strict[k] = true }
  for k in keys.content { seen_content[k] = true }
  let second = d_mk_batch(
    [d_mk_rec("r1", "x"), d_mk_rec("r2", "y"), d_mk_rec("r3", "x")],
    [
      d_mk_origin_with_pid("o1", "dan_any.adapter.test", "bili", "d1"),
      d_mk_origin_with_pid("o2", "dan_any.adapter.test", "bili", "d2"),
      d_mk_origin_no_pid("o3", "dan_any.adapter.test", "bili"),
    ],
  )
  let (out, new_keys, stats) = filter_by_keys(second, seen_strict, seen_content)
  assert_eq(out.records.length(), 2)
  assert_eq(d_text(out.records[0]), "y")
  assert_eq(d_text(out.records[1]), "x")
  assert_eq(new_keys.strict.length(), 1)
  assert_eq(new_keys.content.length(), 1)
  assert_eq(stats.platform_id_removed, 1)
}

///|
test "filter_by_keys：seen_content 不作用于有 platform_id 的记录" {
  let no_id = d_mk_batch(
    [d_mk_rec("r0", "x")],
    [d_mk_origin_no_pid("o0", "dan_any.adapter.test", "bili")],
  )
  let no_id_keys = extract_dedupe_keys(no_id)
  assert_eq(no_id_keys.content.length(), 1)
  let seen_content : Map[String, Bool] = Map([])
  for k in no_id_keys.content { seen_content[k] = true }
  let with_id = d_mk_batch(
    [d_mk_rec("r1", "x")],
    [d_mk_origin_with_pid("o1", "dan_any.adapter.test", "bili", "d1")],
  )
  let (out, _, stats) = filter_by_keys(with_id, Map([]), seen_content)
  assert_eq(out.records.length(), 1)
  assert_eq(stats.content_key_removed, 0)
}

///|
test "dedupe_report 写入 DanmakuBundle：计数与 stats 一致" {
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
      assert_eq(report.content_key_removed, 0U)
      assert_eq(report.algorithm_id, "dan_any.processing.import_dedupe")
    }
    None => assert_eq(1, 0)
  }
}

///|
test "import_dedupe：Restored 来源无 platform_id，仅走内容摘要兜底且不误撞原生记录" {
  let r1 = d_mk_rec("ext-1", "same-text")
  let r2 = d_mk_rec("ext-2", "other-text")
  let (o1, l1) = @dan_any.build_restored_origin(
    platform="lanerc",
    format="lanerc.json",
    adapter_id="dan_any.adapter.lanerc-json",
    adapter_version="0.1.0",
    restored=r1,
    ordinal=0,
  )
  let (o2, l2) = @dan_any.build_restored_origin(
    platform="lanerc",
    format="lanerc.json",
    adapter_id="dan_any.adapter.lanerc-json",
    adapter_version="0.1.0",
    restored=r2,
    ordinal=1,
  )
  let native_rec = d_mk_rec("new:1", "same-text")
  let (native_o, native_m) = d_mk_origin_with_pid(
    "o-native",
    "dan_any.adapter.lanerc-json",
    "lanerc",
    "new:1",
  )
  let native_l : @v3.OriginLink = {
    record_id: "new:1",
    origins: [{ origin_id: "o-native", locator: None, raw: None }],
  }
  let batch : @v3.DanmakuBundle = {
    records: [r1, r2, native_rec],
    origins: [o1, o2, native_o],
    origin_links: [l1, l2, native_l],
    attachments: [],
    preservation: None,
    weight_signals: [],
    relations: [],
    merge_groups: [],
    header: None,
    dedupe_report: None,
    origin_metas: [native_m],
  }
  let (out, stats) = import_dedupe(batch)
  assert_eq(out.records.length(), 3)
  assert_eq(stats.platform_id_removed, 0)
  assert_eq(stats.content_key_removed, 0)
}

///|
test "import_dedupe：跨层交错重复保首现顺序、末条胜出、origin_links 集合并集且幂等" {
  let r1 = d_mk_rec("r1", "d1-old")
  let r2 = d_mk_rec("r2", "d2-only")
  let r3 = d_mk_rec("r3", "d1-new")
  let r4 = d_mk_rec("r4", "content-dup")
  let r5 = d_mk_rec("r5", "content-uniq")
  let r6 = d_mk_rec("r6", "content-dup")
  let batch = d_mk_batch(
    [r1, r2, r3, r4, r5, r6],
    [
      d_mk_origin_with_pid("o1", "dan_any.adapter.test", "bili", "d1"),
      d_mk_origin_with_pid("o2", "dan_any.adapter.test", "bili", "d2"),
      d_mk_origin_with_pid("o3", "dan_any.adapter.test", "bili", "d1"),
      d_mk_origin_no_pid("o4", "dan_any.adapter.test", "bili"),
      d_mk_origin_no_pid("o5", "dan_any.adapter.test", "bili"),
      d_mk_origin_no_pid("o4", "dan_any.adapter.test", "bili"),
    ],
  )
  let existing_loss : @v3.PreservationReport = {
    field_losses: [{ field_path: "data.send_time", reason: "absent" }],
    note: Some("keep-me"),
  }
  let with_pres : @v3.DanmakuBundle = {
    ..batch,
    preservation: Some(existing_loss),
  }
  let (out1, stats1) = import_dedupe(with_pres)
  // 首现槽位保序：[d1 槽(末条胜出), d2 槽, content-dup 槽, content-uniq 槽]
  assert_eq(
    out1.records.map(fn(r) { d_text(r) }),
    ["d1-new", "d2-only", "content-dup", "content-uniq"],
  )
  assert_eq(stats1.platform_id_removed, 1)
  assert_eq(stats1.content_key_removed, 1)
  assert_eq(stats1.origin_merged, 1)
  // r1 槽合入 o1, o3 保序；r4 槽相同 origin_id("o4") 不重复追加
  assert_eq(
    out1.origin_links[0].origins.map(fn(a) { a.origin_id }),
    ["o1", "o3"],
  )
  assert_eq(out1.origin_links[2].origins.map(fn(a) { a.origin_id }), ["o4"])
  // 同 id origins 按首次出现保序合并
  assert_eq(out1.origins.map(fn(o) { o.id }), ["o1", "o2", "o3", "o4", "o5"])
  // 无损去重不改写既有 FieldLoss，不造新 FieldLoss
  assert_eq(out1.preservation, Some(existing_loss))
  // 幂等性：再次去重无新增移除/合并且记录序列不变
  let (out2, stats2) = import_dedupe(out1)
  assert_eq(out2.records.map(fn(r) { d_text(r) }), out1.records.map(fn(r) { d_text(r) }))
  assert_eq(out2.origins.map(fn(o) { o.id }), out1.origins.map(fn(o) { o.id }))
  assert_eq(stats2.platform_id_removed, 0)
  assert_eq(stats2.content_key_removed, 0)
  assert_eq(stats2.origin_merged, 0)
}
