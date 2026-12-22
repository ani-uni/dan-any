// 多 DanmakuBundle 合并测试：顺序保留、对撞检测、同 digest 合并、attachments 去重、
// dedupe 开关，以及 preservation/relations/weights/merge_groups/空输入。
//
// 说明：brief 中的 helper 为示意；此处按真实 builder（mk_record/mk_origin/mk_link）实现，
// 保持每个 test 的断言意图不变（例如 dedupe 用例需要 origin 携带 platform_id 才能触发严格去重）。

///| 构造唯一名批：仅记录，不含来源。
fn mk_batch(recs : Array[@v3.DanmakuRecord]) -> @v3.DanmakuBundle {
  mb_batch(recs, [], [], [])
}

///|
fn mb_batch(
  recs : Array[@v3.DanmakuRecord],
  origins : Array[@v3.OriginRecord],
  links : Array[@v3.OriginLink],
  atts : Array[@v3.BlobAttachment],
  origin_metas? : Array[@v3.OriginMeta] = [],
) -> @v3.DanmakuBundle {
  {
    records: recs,
    origins,
    origin_links: links,
    attachments: atts,
    preservation: None,
    weight_signals: [],
    relations: [],
    merge_groups: [],
    header: None,
    dedupe_report: None,
    origin_metas,
  }
}

///| 记录：digest 由语义体（text = id）确定性派生。
fn rec(id : String) -> @v3.DanmakuRecord {
  mk_record(id, id, 0U, None, [])
}

///| 记录：digest 由给定的语义文本派生（同 id + 不同 tag ⇒ 不同 digest）。
fn rec_with_digest(id : String, tag : String) -> @v3.DanmakuRecord {
  mk_record(id, tag, 0U, None, [])
}

///| 单记录 + 单来源关联的批。
fn batch_with_origin(r : @v3.DanmakuRecord, oid : String) -> @v3.DanmakuBundle {
  let origin = mk_origin(oid, "test", "dan_any.adapter.test", @v3.FIDELITY_EXACT_SEMANTIC, [])
  let link = mk_link(r.id, oid, 0U)
  mb_batch([r], [origin], [link], [], origin_metas=[mk_origin_meta("test", "dan_any.adapter.test")])
}

///| 只含一个内嵌附件的批。
fn batch_with_attachment(data : Bytes) -> @v3.DanmakuBundle {
  mb_batch([], [], [], [{ sha256: Bytes::from_array(@crypto.sha256(data)), data }])
}

///| 单记录 + 携带 platform_id 的来源（用于触发 import_dedupe 的严格去重）。
fn batch_with_pid(id : String, pid : String) -> @v3.DanmakuBundle {
  let r = rec(id)
  let oid = "orig-\{id}"
  let origin = mk_origin(
    oid,
    "bili",
    "dan_any.adapter.test",
    @v3.FIDELITY_EXACT_SEMANTIC,
    [],
    platform_id=pid,
  )
  let link = mk_link(r.id, oid, 0U)
  mb_batch([r], [origin], [link], [], origin_metas=[mk_origin_meta("bili", "dan_any.adapter.test")])
}

///| 断言成功返回合并结果；失败则 abort（便于 test 中直接解构）。
fn merge_ok(batches : Array[@v3.DanmakuBundle]) -> (@v3.DanmakuBundle, MergeReport) {
  try merge_import_batches(batches) catch {
    _ => abort("unexpected merge error")
  }
}

///|
fn merge_ok_dedupe(batches : Array[@v3.DanmakuBundle]) -> (@v3.DanmakuBundle, MergeReport) {
  try merge_import_batches(batches, dedupe=true) catch {
    _ => abort("unexpected merge error")
  }
}

///|
test "merge: 合并保留全部记录并按顺序拼接" {
  let a = mk_batch([rec("1"), rec("2")])
  let b = mk_batch([rec("3")])
  let (out, _) = merge_ok([a, b])
  assert_eq(out.records.map(fn(r) { r.id }), ["1", "2", "3"])
}

///|
test "merge: 相同 record.id + 不同 digest 报错" {
  let a = mk_batch([rec_with_digest("same", "aa")])
  let b = mk_batch([rec_with_digest("same", "bb")])
  let r : Result[(@v3.DanmakuBundle, MergeReport), MergeError] = try Ok(
    merge_import_batches([a, b]),
  ) catch {
    e => Err(e)
  }
  assert_true(r is Err(RecordIdCollision(_)))
}

///|
test "merge: 相同 record.id + 相同 digest 合并 links/origins" {
  let a = batch_with_origin(rec("same"), "o1")
  let b = batch_with_origin(rec("same"), "o2")
  let (out, _) = merge_ok([a, b])
  assert_eq(out.records.length(), 1)
  assert_eq(out.origin_links.length(), 1)
  assert_eq(out.origin_links[0].origins.length(), 2)
  assert_eq(out.origins.length(), 2)
}

///|
test "merge: attachments 按 sha256 去重" {
  let a = batch_with_attachment(b"raw")
  let b = batch_with_attachment(b"raw")
  let (out, _) = merge_ok([a, b])
  assert_eq(out.attachments.length(), 1)
}

///|
test "merge: dedupe=true 调用 import_dedupe 写报告" {
  let a = batch_with_pid("x", "same-pid")
  let b = batch_with_pid("y", "same-pid")
  let (out, _) = merge_ok_dedupe([a, b])
  assert_eq(out.records.length(), 1)
  assert_true(out.dedupe_report is Some(_))
}

///|
test "merge: 空输入返回空 batch" {
  let (out, report) = merge_ok([])
  assert_eq(out.records.length(), 0)
  assert_eq(out.origins.length(), 0)
  assert_eq(out.origin_links.length(), 0)
  assert_eq(out.attachments.length(), 0)
  assert_true(out.preservation is None)
  assert_eq(report.input_batches, 0)
}

///|
test "merge: preservation 拼接去重、relations 去重、weights/merge_groups 拼接" {
  let rel = make_relation("s1", "t1", @v3.RELATION_DUPLICATE, "algo", "1", None, None)
  let a : @v3.DanmakuBundle = {
    records: [],
    origins: [],
    origin_links: [],
    attachments: [],
    preservation: Some({
      field_losses: [{ field_path: "p", reason: "r" }],
      note: Some("n1"),
    }),
    weight_signals: [
      {
        target_record_id: "t1",
        value: 1.0,
        algorithm_id: "a",
        algorithm_version: "1",
        computed_at_ms: None,
      },
    ],
    relations: [rel],
    merge_groups: [
      {
        merged_record_id: "m1",
        member_ids: ["x"],
        senders: [],
        member_count: 1U,
        duration_ms: 0U,
        algorithm_id: "alg",
        algorithm_version: "1",
      },
    ],
    header: None,
    dedupe_report: None,
    origin_metas: [],
  }
  let b : @v3.DanmakuBundle = {
    records: [],
    origins: [],
    origin_links: [],
    attachments: [],
    preservation: Some({
      field_losses: [{ field_path: "p", reason: "r" }, { field_path: "q", reason: "r2" }],
      note: Some("n2"),
    }),
    weight_signals: [
      {
        target_record_id: "t2",
        value: 2.0,
        algorithm_id: "a",
        algorithm_version: "1",
        computed_at_ms: None,
      },
    ],
    relations: [rel],
    merge_groups: [
      {
        merged_record_id: "m2",
        member_ids: ["y"],
        senders: [],
        member_count: 1U,
        duration_ms: 0U,
        algorithm_id: "alg",
        algorithm_version: "1",
      },
    ],
    header: None,
    dedupe_report: None,
    origin_metas: [],
  }
  let (out, report) = merge_ok([a, b])
  // (p, r) 重复折叠；(q, r2) 保留
  assert_eq(out.preservation.unwrap().field_losses.length(), 2)
  assert_eq(out.relations.length(), 1)
  assert_eq(out.weight_signals.length(), 2)
  assert_eq(out.merge_groups.length(), 2)
  assert_eq(report.relations_added, 1)
}

///|
test "merge: 同 id 来源与 links/field_losses 集合去重并保留首现顺序；dedupe 不造 FieldLoss" {
  let r1 = rec("r1")
  let r2 = rec("r2")
  let meta_a = mk_origin_meta("bili", "dan_any.adapter.a")
  let o_shared_1 : @v3.OriginRecord = {
    id: "orig-shared",
    meta_index: 0U,
    source_danmaku: None,
    source_author: None,
    fidelity: Some({
      byte_fidelity: @v3.FIDELITY_PARTIAL,
      semantic_fidelity: @v3.FIDELITY_EXACT_SEMANTIC,
      note: None,
    }),
    imported_at_ms: None,
    extensions: [{ payload_type: "ext.1", data: b"a" }],
    platform_id: "pid-1",
  }
  let o_shared_2 : @v3.OriginRecord = {
    id: "orig-shared",
    meta_index: 0U,
    source_danmaku: None,
    source_author: None,
    fidelity: Some({
      byte_fidelity: @v3.FIDELITY_EXACT_BYTE,
      semantic_fidelity: @v3.FIDELITY_PARTIAL,
      note: None,
    }),
    imported_at_ms: None,
    extensions: [
      { payload_type: "ext.1", data: b"a" },
      { payload_type: "ext.2", data: b"b" },
    ],
    platform_id: "pid-1",
  }
  let o_other : @v3.OriginRecord = {
    id: "orig-other",
    meta_index: 0U,
    source_danmaku: None,
    source_author: None,
    fidelity: Some({
      byte_fidelity: @v3.FIDELITY_UNSPECIFIED,
      semantic_fidelity: @v3.FIDELITY_UNSPECIFIED,
      note: None,
    }),
    imported_at_ms: None,
    extensions: [],
    platform_id: "pid-2",
  }
  let b1 : @v3.DanmakuBundle = {
    ..mb_batch(
      [r1],
      [o_shared_1],
      [mk_link("r1", "orig-shared", 0U)],
      [],
      origin_metas=[meta_a],
    ),
    preservation: Some({
      field_losses: [
        { field_path: "a.x", reason: "r1" },
        { field_path: "a.y", reason: "r1" },
      ],
      note: Some("n1"),
    }),
  }
  let b2 : @v3.DanmakuBundle = {
    ..mb_batch(
      [r1, r2],
      [o_other, o_shared_2],
      [mk_link("r1", "orig-shared", 1U), mk_link("r1", "orig-other", 2U), mk_link("r2", "orig-other", 0U)],
      [],
      origin_metas=[meta_a],
    ),
    preservation: Some({
      field_losses: [
        { field_path: "a.x", reason: "r1" },
        { field_path: "a.x", reason: "r2" },
      ],
      note: Some("n1"),
    }),
  }
  let (out, report) = merge_ok_dedupe([b1, b2])
  assert_eq(out.records.map(fn(r) { r.id }), ["r1", "r2"])
  // origins 按首现保序：[orig-shared, orig-other]
  assert_eq(out.origins.map(fn(o) { o.id }), ["orig-shared", "orig-other"])
  assert_eq(report.origins_merged, 1)
  assert_eq(out.origins[0].extensions.length(), 2)
  assert_eq(out.origins[0].fidelity.unwrap().byte_fidelity, @v3.FIDELITY_EXACT_BYTE)
  assert_eq(out.origins[0].fidelity.unwrap().semantic_fidelity, @v3.FIDELITY_PARTIAL)
  // origin_links 对 r1 去重重复 orig-shared，保序 [orig-shared, orig-other]
  assert_eq(report.origin_links_merged, 1)
  assert_eq(
    out.origin_links[0].origins.map(fn(a) { a.origin_id }),
    ["orig-shared", "orig-other"],
  )
  // field_losses 去重保序且 dedupe=true 不注入额外 FieldLoss；重复 note 折叠
  let pres = out.preservation.unwrap()
  assert_eq(
    pres.field_losses.map(fn(fl) { "\{fl.field_path}:\{fl.reason}" }),
    ["a.x:r1", "a.y:r1", "a.x:r2"],
  )
  assert_eq(pres.note, Some("n1"))
  assert_eq(report.field_losses, 3)
  assert_true(report.dedupe_applied)
}

///| 单记录 + 指定 adapter / platform_id 来源 + 权重信号的批。
fn mb_batch_with_pid(
  r : @v3.DanmakuRecord,
  oid : String,
  adapter : String,
  pid : String,
  signal_value : Double,
) -> @v3.DanmakuBundle {
  let meta = mk_origin_meta("bili", adapter)
  let origin = mk_origin(oid, "bili", adapter, @v3.FIDELITY_EXACT_SEMANTIC, [], platform_id=pid)
  let link = mk_link(r.id, oid, 0U)
  let weight_signals = [
    mk_signal(r.id, signal_value, "dan_any.signal.test", "1", None),
  ]
  {
    ..mb_batch([r], [origin], [link], [], origin_metas=[meta]),
    weight_signals,
  }
}

///|
test "merge dedupe=true：bili-xml 与 bili-pb 同 (bili, dmid) 互补字段合并为一条" {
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
  let xml = mb_batch_with_pid(a, "o-xml", "dan_any.adapter.bili-xml", "dmid", 0.5)
  let pb = mb_batch_with_pid(b, "o-pb", "dan_any.adapter.bili-pb", "dmid", 0.7)
  let (out, report) = merge_ok_dedupe([xml, pb])
  assert_eq(out.records.length(), 1)
  assert_eq(report.output_records, 1)
  assert_true(report.dedupe_applied)
  let merged = out.records[0]
  assert_eq(merged.id, "ra")
  let data = merged.data.unwrap()
  assert_true(data.send_time is Some(_))
  assert_eq(data.author.unwrap().id.unwrap().id, "ua")
  assert_eq(data.time.unwrap().duration_ms, Some(4000U))
  assert_eq(data.appearance.unwrap().font.unwrap().opacity, Some(80U))
  assert_true(data.appearance.unwrap().font.unwrap().gradient is Some(_))
  assert_eq(
    data.classification.unwrap().tags,
    [@v3.Tag::TAG_SUBTITLE, @v3.Tag::TAG_ADVANCED],
  )
  assert_eq(merged.content_digest, Some(@digest.semantic_digest(data)))
  assert_eq(out.origin_links.length(), 1)
  assert_eq(out.origin_links[0].record_id, "ra")
  assert_eq(
    out.origin_links[0].origins.map(fn(att) { att.origin_id }),
    ["o-xml", "o-pb"],
  )
  assert_eq(out.origins.length(), 2)
  assert_eq(
    out.weight_signals.map(fn(s) { "\{s.target_record_id}:\{s.value}" }),
    ["ra:0.5", "ra:0.7"],
  )
  let dedupe = out.dedupe_report.unwrap()
  assert_eq(dedupe.input_count, 2U)
  assert_eq(dedupe.output_count, 1U)
  assert_eq(dedupe.platform_id_removed, 1U)
  assert_eq(dedupe.content_key_removed, 0U)
  assert_eq(dedupe.algorithm_id, "dan_any.processing.import_dedupe")
}

///|
test "merge dedupe=false：跨 adapter 同 (bili, dmid) 保持两条独立记录" {
  let a = rm_rec("ra", "hello", send_time=true, author="ua")
  let b = rm_rec("rb", "hello", gradient=true)
  let xml = mb_batch_with_pid(a, "o-xml", "dan_any.adapter.bili-xml", "dmid", 0.5)
  let pb = mb_batch_with_pid(b, "o-pb", "dan_any.adapter.bili-pb", "dmid", 0.7)
  let (out, report) = merge_ok([xml, pb])
  assert_eq(out.records.map(fn(r) { r.id }), ["ra", "rb"])
  assert_false(report.dedupe_applied)
  assert_true(out.dedupe_report is None)
  assert_eq(out.records[0], a)
  assert_eq(out.records[1], b)
  assert_eq(
    out.origin_links.map(fn(l) { l.record_id + ":" + l.origins[0].origin_id }),
    ["ra:o-xml", "rb:o-pb"],
  )
  assert_eq(
    out.weight_signals.map(fn(s) { s.target_record_id }),
    ["ra", "rb"],
  )
}

///|
test "merge dedupe=true：先 adapter 内去重，再跨 adapter 合并，统计合并进报告" {
  let xml = mb_batch_with_pid(rm_rec("rx", "t"), "o-xml", "dan_any.adapter.bili-xml", "dmid", 1.0)
  let pb_old = mb_batch_with_pid(rm_rec("rp1", "t"), "o-pb1", "dan_any.adapter.bili-pb", "dmid", 2.0)
  let pb_new = mb_batch_with_pid(
    rm_rec("rp2", "t", send_time=true),
    "o-pb2",
    "dan_any.adapter.bili-pb",
    "dmid",
    3.0,
  )
  let (out, _) = merge_ok_dedupe([xml, pb_old, pb_new])
  assert_eq(out.records.length(), 1)
  let dedupe = out.dedupe_report.unwrap()
  assert_eq(dedupe.input_count, 3U)
  assert_eq(dedupe.output_count, 1U)
  assert_eq(dedupe.platform_id_removed, 2U)
  assert_eq(dedupe.origin_merged, 0U)
  assert_eq(out.origin_links.length(), 1)
  assert_eq(out.origin_links[0].record_id, out.records[0].id)
  assert_eq(out.origin_links[0].origins.length(), 3)
  assert_eq(out.weight_signals.length(), 3)
  assert_true(out.weight_signals.all(s => s.target_record_id == out.records[0].id))
}
