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
