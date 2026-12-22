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

// ---- 同源记录合并：完整度优先、字段互补、并列规则 ----

///| 可选字段按需填充的记录（默认仅有文本与位置）。
fn rm_rec(
  id : String,
  text : String,
  send_time~ : Bool = false,
  author~ : String = "",
  duration_ms~ : UInt? = None,
  opacity~ : UInt? = None,
  gradient~ : Bool = false,
  tags~ : Array[@v3.Tag] = [],
) -> @v3.DanmakuRecord {
  let data : @v3.Danmaku = {
    time: Some({ position_ms: 1000U, duration_ms }),
    author: if author == "" { None } else { Some({ id: Some({ domain: "bili", id: author }) }) },
    classification: Some({ tags, }),
    appearance: Some({
      placement: @v3.PLACEMENT_SCROLL_RTL,
      font: Some({
        size_px: None,
        color_argb: None,
        opacity,
        bold: None,
        gradient: if gradient {
          Some({
            stops: [
              { color_argb: 16711680U, position_permille: Some(0U) },
              { color_argb: 255U, position_permille: Some(1000U) },
            ],
            angle_deg: None,
          })
        } else {
          None
        },
      }),
    }),
    content: Some({ body: @v3.DanmakuContent_Body::Text(text) }),
    send_time: if send_time { Some({ seconds: 1700000000L, nanos: 0 }) } else { None },
  }
  { id, data: Some(data), content_digest: Some(@digest.semantic_digest(data)) }
}

///| 两条记录 + 各自来源（同 platform_id）的批。
fn rm_pair_batch(
  r1 : @v3.DanmakuRecord,
  adapter1 : String,
  r2 : @v3.DanmakuRecord,
  adapter2 : String,
) -> @v3.DanmakuBundle {
  d_mk_batch(
    [r1, r2],
    [
      d_mk_origin_with_pid("o1", adapter1, "bili", "d1"),
      d_mk_origin_with_pid("o2", adapter2, "bili", "d1"),
    ],
  )
}

///| 带标记扩展的来源元数据。
fn rm_lossy_pair(
  id : String,
  adapter : String,
  pid : String,
) -> (@v3.OriginRecord, @v3.OriginMeta) {
  let (o, m) = d_mk_origin_with_pid(id, adapter, "bili", pid)
  (o, { ..m, extensions: [{ payload_type: "dan_any.lossy_reimport", data: b"1" }] })
}

///|
test "同源合并：后到的不完整记录不覆盖更完整的先到记录" {
  let rich = rm_rec("r1", "hi", send_time=true, author="u1", tags=[@v3.Tag::TAG_SUBTITLE])
  let bare = rm_rec("r2", "hi")
  let batch = rm_pair_batch(rich, "dan_any.adapter.test", bare, "dan_any.adapter.test")
  let (out, stats) = import_dedupe(batch)
  assert_eq(stats.platform_id_removed, 1)
  assert_eq(out.records.length(), 1)
  let kept = out.records[0]
  // 胜出记录沿用自身 id，来源关联指向同一 id
  assert_eq(kept.id, "r1")
  assert_eq(out.origin_links.length(), 1)
  assert_eq(out.origin_links[0].record_id, kept.id)
  assert_eq(out.origin_links[0].origins.map(fn(a) { a.origin_id }), ["o1", "o2"])
  let data = kept.data.unwrap()
  assert_true(data.send_time is Some(_))
  assert_eq(data.author.unwrap().id.unwrap().id, "u1")
  assert_eq(data.classification.unwrap().tags, [@v3.Tag::TAG_SUBTITLE])
  // 无字段变化时 digest 保持
  assert_eq(kept.content_digest, rich.content_digest)
}

///|
test "同源合并：互补字段合并为一条并重算 digest，来源关联与权重信号并到保留记录" {
  let a = rm_rec(
    "ra",
    "hello",
    send_time=true,
    author="ua",
    tags=[@v3.Tag::TAG_SUBTITLE],
  )
  let b = rm_rec(
    "rb",
    "hello",
    duration_ms=Some(4000U),
    opacity=Some(80U),
    gradient=true,
    tags=[@v3.Tag::TAG_ADVANCED],
  )
  let batch : @v3.DanmakuBundle = {
    ..rm_pair_batch(a, "dan_any.adapter.test", b, "dan_any.adapter.test"),
    weight_signals: [
      { target_record_id: "ra", value: 0.5, algorithm_id: "w", algorithm_version: "1", computed_at_ms: None },
      { target_record_id: "rb", value: 0.7, algorithm_id: "w", algorithm_version: "1", computed_at_ms: None },
      { target_record_id: "rb", value: 0.1, algorithm_id: "heat", algorithm_version: "2", computed_at_ms: None },
    ],
  }
  let (out, _) = import_dedupe(batch)
  assert_eq(out.records.length(), 1)
  let merged = out.records[0]
  assert_eq(merged.id, "ra")
  let data = merged.data.unwrap()
  assert_true(data.send_time is Some(_))
  assert_eq(data.author.unwrap().id.unwrap().id, "ua")
  assert_eq(data.time.unwrap().duration_ms, Some(4000U))
  let font = data.appearance.unwrap().font.unwrap()
  assert_eq(font.opacity, Some(80U))
  assert_eq(font.gradient.unwrap().stops.length(), 2)
  assert_eq(
    data.classification.unwrap().tags,
    [@v3.Tag::TAG_SUBTITLE, @v3.Tag::TAG_ADVANCED],
  )
  // 字段有变化 → digest 按合并后的语义体重算
  assert_eq(merged.content_digest, Some(@digest.semantic_digest(data)))
  assert_true(merged.content_digest != a.content_digest)
  assert_eq(out.origin_links.length(), 1)
  assert_eq(out.origin_links[0].record_id, "ra")
  assert_eq(out.origin_links[0].origins.map(fn(a) { a.origin_id }), ["o1", "o2"])
  assert_eq(out.origins.length(), 2)
  // 权重信号改指保留记录，顺序不变
  assert_eq(
    out.weight_signals.map(fn(s) { "\{s.target_record_id}:\{s.algorithm_id}:\{s.value}" }),
    ["ra:w:0.5", "ra:w:0.7", "ra:heat:0.1"],
  )
  // 输入不被修改
  assert_eq(batch.records.length(), 2)
  assert_true(batch.records[1].data.unwrap().send_time is None)
  assert_eq(batch.weight_signals[1].target_record_id, "rb")
  let report = out.dedupe_report.unwrap()
  assert_eq(report.input_count, 2U)
  assert_eq(report.output_count, 1U)
  assert_eq(report.platform_id_removed, 1U)
}

///|
test "同源合并：原生记录胜过后到的 dan_any.lossy_reimport 记录" {
  let native = rm_rec("r1", "hi")
  let lossy = rm_rec("r2", "hi", send_time=true, author="u2")
  let (o_lossy, m_lossy) = rm_lossy_pair("o2", "dan_any.adapter.test", "d1")
  let (o_native, m_native) = d_mk_origin_with_pid("o1", "dan_any.adapter.test", "bili", "d1")
  let metas : Array[@v3.OriginMeta] = []
  let batch : @v3.DanmakuBundle = {
    records: [native, lossy],
    origins: [
      { ..o_native, meta_index: @json_ext.intern_origin_meta(metas, m_native) },
      { ..o_lossy, meta_index: @json_ext.intern_origin_meta(metas, m_lossy) },
    ],
    origin_links: [
      { record_id: "r1", origins: [{ origin_id: "o1", locator: None, raw: None }] },
      { record_id: "r2", origins: [{ origin_id: "o2", locator: None, raw: None }] },
    ],
    attachments: [],
    preservation: None,
    weight_signals: [],
    relations: [],
    merge_groups: [],
    header: None,
    dedupe_report: None,
    origin_metas: metas,
  }
  let (out, _) = import_dedupe(batch)
  assert_eq(out.records.length(), 1)
  assert_eq(out.records[0].id, "r1")
  // 胜出记录缺失的字段仍由另一条补齐，digest 重算
  assert_true(out.records[0].data.unwrap().send_time is Some(_))
  assert_eq(
    out.records[0].content_digest,
    Some(@digest.semantic_digest(out.records[0].data.unwrap())),
  )
  // 跨 adapter 同 (platform, platform_id)：原生同样胜过迟到的有损重导入
  let (o_pb, m_pb) = d_mk_origin_with_pid("o3", "dan_any.adapter.bili-pb", "bili", "d1")
  let (o_xml_lossy, m_xml_lossy) = rm_lossy_pair("o4", "dan_any.adapter.bili-xml", "d1")
  let metas2 : Array[@v3.OriginMeta] = []
  let cross : @v3.DanmakuBundle = {
    records: [native, lossy],
    origins: [
      { ..o_pb, meta_index: @json_ext.intern_origin_meta(metas2, m_pb) },
      {
        ..o_xml_lossy,
        meta_index: @json_ext.intern_origin_meta(metas2, m_xml_lossy),
      },
    ],
    origin_links: [
      { record_id: "r1", origins: [{ origin_id: "o3", locator: None, raw: None }] },
      { record_id: "r2", origins: [{ origin_id: "o4", locator: None, raw: None }] },
    ],
    attachments: [],
    preservation: None,
    weight_signals: [],
    relations: [],
    merge_groups: [],
    header: None,
    dedupe_report: None,
    origin_metas: metas2,
  }
  let (crossed, cross_stats) = merge_same_platform_origins(cross)
  assert_eq(cross_stats.platform_id_removed, 1)
  assert_eq(crossed.records.length(), 1)
  assert_eq(crossed.records[0].id, "r1")
}

///|
test "同源合并并列：同 adapter 后到胜出，跨 adapter 先出现胜出" {
  let r1 = rm_rec("r1", "same")
  let r2 = rm_rec("r2", "same")
  let no_origins : Map[String, Array[@v3.OriginRecord]] = Map([])
  assert_eq(
    merge_same_origin_records([r1, r2], no_origins, [], prefer_later_on_tie=true).id,
    "r2",
  )
  assert_eq(
    merge_same_origin_records([r1, r2], no_origins, [], prefer_later_on_tie=false).id,
    "r1",
  )
  let same_adapter = rm_pair_batch(r1, "dan_any.adapter.test", r2, "dan_any.adapter.test")
  let (within, _) = import_dedupe(same_adapter)
  assert_eq(within.records.map(fn(r) { r.id }), ["r2"])
  assert_eq(within.origin_links[0].record_id, "r2")
  let cross : @v3.DanmakuBundle = {
    ..rm_pair_batch(r1, "dan_any.adapter.bili-xml", r2, "dan_any.adapter.bili-pb"),
    weight_signals: [
      { target_record_id: "r2", value: 0.9, algorithm_id: "w", algorithm_version: "1", computed_at_ms: None },
    ],
  }
  let (separate, _) = import_dedupe(cross)
  assert_eq(separate.records.length(), 2)
  let (merged, stats) = merge_same_platform_origins(cross)
  assert_eq(stats.input_records, 2)
  assert_eq(stats.output_records, 1)
  assert_eq(stats.platform_id_removed, 1)
  assert_eq(merged.records.map(fn(r) { r.id }), ["r1"])
  assert_eq(merged.origin_links.length(), 1)
  assert_eq(merged.origin_links[0].record_id, "r1")
  assert_eq(merged.origin_links[0].origins.map(fn(a) { a.origin_id }), ["o1", "o2"])
  assert_eq(merged.origins.length(), 2)
  assert_eq(merged.weight_signals.map(fn(s) { s.target_record_id }), ["r1"])
  // 幂等：再次合并不再有移除
  let (again, again_stats) = merge_same_platform_origins(merged)
  assert_eq(again.records.map(fn(r) { r.id }), ["r1"])
  assert_eq(again_stats.platform_id_removed, 0)
}

///|
test "同源合并：纯文本升级为同文富文本；匿名作者与零值时间视为缺失" {
  let plain = rm_rec("rp", "abc", send_time=true, author="u9")
  let rich_body : @v3.Danmaku = {
    time: Some({ position_ms: 0U, duration_ms: None }),
    author: None,
    classification: None,
    appearance: None,
    content: Some({
      body: @v3.DanmakuContent_Body::RichText({
        blocks: [{ block: @v3.RichTextBlock_Block::Text("abc") }],
      }),
    }),
    send_time: Some({ seconds: 0L, nanos: 0 }),
  }
  let rich : @v3.DanmakuRecord = {
    id: "rr",
    data: Some(rich_body),
    content_digest: None,
  }
  let no_origins : Map[String, Array[@v3.OriginRecord]] = Map([])
  let merged = merge_same_origin_records(
    [plain, rich],
    no_origins,
    [],
    prefer_later_on_tie=false,
  )
  // 更完整的纯文本记录胜出，内容升级为同文富文本；零值发送时间与匿名作者不回填
  assert_eq(merged.id, "rp")
  let data = merged.data.unwrap()
  guard! data.content.unwrap().body is @v3.DanmakuContent_Body::RichText(rt)
  assert_eq(rt.blocks.length(), 1)
  assert_eq(data.send_time, plain.data.unwrap().send_time)
  assert_eq(data.author.unwrap().id.unwrap().id, "u9")
  assert_eq(merged.content_digest, Some(@digest.semantic_digest(data)))
  // 文本不同的富文本不升级
  let other : @v3.DanmakuRecord = {
    ..rich,
    data: Some({
      ..rich_body,
      content: Some({
        body: @v3.DanmakuContent_Body::RichText({
          blocks: [{ block: @v3.RichTextBlock_Block::Text("zzz") }],
        }),
      }),
    }),
  }
  let kept = merge_same_origin_records([plain, other], no_origins, [], prefer_later_on_tie=false)
  guard! kept.data.unwrap().content.unwrap().body is @v3.DanmakuContent_Body::Text(t)
  assert_eq(t, "abc")
  // 无 digest 的记录即使没有字段变化也补算 digest
  let bare = merge_same_origin_records([rich], no_origins, [], prefer_later_on_tie=true)
  assert_eq(bare.content_digest, Some(@digest.semantic_digest(rich_body)))
  assert_eq(bare.id, "rr")
}

///|
test "内容兜底层：同摘要记录互补缺失字段并重算 digest，权重信号改指保留记录" {
  let base = rm_rec("r1", "x", author="u1")
  let later = rm_rec("r2", "x", send_time=true)
  let stale : @v3.DanmakuRecord = { ..later, content_digest: base.content_digest }
  let batch : @v3.DanmakuBundle = {
    ..d_mk_batch(
      [base, stale],
      [
        d_mk_origin_no_pid("o1", "dan_any.adapter.test", "bili"),
        d_mk_origin_no_pid("o2", "dan_any.adapter.test", "bili"),
      ],
    ),
    weight_signals: [
      { target_record_id: "r1", value: 0.3, algorithm_id: "w", algorithm_version: "1", computed_at_ms: None },
      { target_record_id: "r2", value: 0.3, algorithm_id: "w", algorithm_version: "1", computed_at_ms: None },
    ],
  }
  let (out, stats) = import_dedupe(batch)
  assert_eq(stats.content_key_removed, 1)
  assert_eq(out.records.length(), 1)
  let kept = out.records[0]
  assert_eq(kept.id, "r1")
  let data = kept.data.unwrap()
  assert_eq(data.author.unwrap().id.unwrap().id, "u1")
  assert_true(data.send_time is Some(_))
  assert_eq(kept.content_digest, Some(@digest.semantic_digest(data)))
  assert_eq(out.origin_links[0].record_id, "r1")
  assert_eq(out.origin_links[0].origins.map(fn(a) { a.origin_id }), ["o1", "o2"])
  // 两条信号改指同一记录且数值相同 → 只保留一条
  assert_eq(out.weight_signals.length(), 1)
  assert_eq(out.weight_signals[0].target_record_id, "r1")
}

///|
test "rebind_weight_signals：按映射改写目标并去重，未映射的信号原样保留" {
  let signals : Array[@v3.WeightSignal] = [
    { target_record_id: "a", value: 1.0, algorithm_id: "w", algorithm_version: "1", computed_at_ms: None },
    { target_record_id: "b", value: 1.0, algorithm_id: "w", algorithm_version: "1", computed_at_ms: Some(9UL) },
    { target_record_id: "b", value: 2.0, algorithm_id: "w", algorithm_version: "1", computed_at_ms: None },
    { target_record_id: "c", value: 1.0, algorithm_id: "w", algorithm_version: "1", computed_at_ms: None },
    { target_record_id: "b", value: 1.0, algorithm_id: "w", algorithm_version: "2", computed_at_ms: None },
  ]
  let remap : Map[String, String] = Map([])
  remap["b"] = "a"
  let out = rebind_weight_signals(signals, remap)
  assert_eq(
    out.map(fn(s) { "\{s.target_record_id}:\{s.algorithm_version}:\{s.value}" }),
    ["a:1:1", "a:1:2", "c:1:1", "a:2:1"],
  )
  assert_eq(signals[1].target_record_id, "b")
  assert_eq(rebind_weight_signals(signals, Map([])).length(), 5)
}
