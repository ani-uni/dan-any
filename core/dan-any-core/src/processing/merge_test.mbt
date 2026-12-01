// 合并测试（P4：v2 MergePlugin 语义迁移；结果可追溯到所有输入记录）

///|
test "合并：窗口内同文本合并为派生记录，成员关系与统计完整" {
  let idp = @identity.DeterministicRecordIdProvider::new(1764312000000L)
  let r1 = mk_record("a", "2333", 1000U, Some("u1@dan_any"), [])
  let r2 = mk_record("b", "2333", 2000U, Some("u2@dan_any"), [])
  let r3 = mk_record("c", "2333", 5000U, Some("u3@dan_any"), [])
  let out = merge_duplicates(
    [r1, r2, r3],
    [],
    [],
    idp,
    MergeConfig::new(1500U),
    None,
  )
  // r1/r2 合并（间隔 1000 ≤ 1500）；r3 距 r2 3000 > 1500 → 独立组
  assert_eq(out.stats.merged_group_count, 1)
  assert_eq(out.stats.merged_record_count, 1)
  assert_eq(out.records.length(), 2)
  assert_eq(out.merge_groups.length(), 1)
  let mg = out.merge_groups[0]
  assert_eq(mg.member_ids, ["a", "b"])
  assert_eq(mg.member_count, 2U)
  assert_eq(mg.senders, ["u1@dan_any", "u2@dan_any"])
  assert_eq(mg.duration_ms, 1000U)
  assert_eq(mg.algorithm_id, "dan_any.processing.merge")
  // 合并记录：作者 merge[bot]、TAG_PROTECTED、digest 重算
  let merged = out.merged_records[0]
  let d = merged.data.unwrap()
  assert_eq(d.author.unwrap().id.unwrap().id, "merge[bot]")
  assert_eq(d.author.unwrap().id.unwrap().domain, "dan_any")
  assert_true(d.classification.unwrap().tags.contains(@v3.Tag::TAG_PROTECTED))
  assert_true(
    merged.content_digest.unwrap().value != r1.content_digest.unwrap().value,
  )
  // 关系：merged → 每个成员（DERIVED）
  assert_eq(out.relations.length(), 2)
  for rel in out.relations {
    assert_eq(rel.kind, @v3.RELATION_DERIVED)
    assert_eq(rel.source_id, merged.id)
  }
  // 输入未被修改（成员仍是原作者）
  assert_eq(r1.data.unwrap().author.unwrap().id.unwrap().id, "u1")
}

///|
test "合并：超出 lifetime 不合并；lifetime=0 仅排序" {
  let idp = @identity.DeterministicRecordIdProvider::new(1764312000000L)
  let r1 = mk_record("a", "same", 1000U, None, [])
  let r2 = mk_record("b", "same", 9000U, None, [])
  let out = merge_duplicates(
    [r1, r2],
    [],
    [],
    idp,
    MergeConfig::new(1000U),
    None,
  )
  assert_eq(out.stats.merged_group_count, 0)
  assert_eq(out.records.length(), 2)
  // lifetime 0：不合并，但按 position 排序
  let r3 = mk_record("c", "same", 500U, None, [])
  let out0 = merge_duplicates([r2, r3], [], [], idp, MergeConfig::new(0U), None)
  assert_eq(out0.stats.merged_group_count, 0)
  assert_eq(out0.records.length(), 2)
  assert_eq(out0.records[0].id, "c") // 500 在 9000 之前
}

///|
test "合并：不同文本/不同 tag 不合并" {
  let idp = @identity.DeterministicRecordIdProvider::new(1764312000000L)
  let r1 = mk_record("a", "x", 1000U, None, [])
  let r2 = mk_record("b", "y", 1100U, None, [])
  let r3 = mk_record("c", "x", 1200U, None, [@v3.Tag::TAG_SUBTITLE])
  let out = merge_duplicates(
    [r1, r2, r3],
    [],
    [],
    idp,
    MergeConfig::new(5000U),
    None,
  )
  assert_eq(out.stats.merged_group_count, 0)
  assert_eq(out.records.length(), 3)
}

///|
test "合并：高级（Native）内容不参与" {
  let idp = @identity.DeterministicRecordIdProvider::new(1764312000000L)
  let native : @v3.Danmaku = {
    time: Some({ position_ms: 1000U, duration_ms: None, }),
    author: None,
    classification: Some({ tags: [@v3.Tag::TAG_ADVANCED], }),
    appearance: None,
    content: Some({ body: @v3.DanmakuContent_Body::Native(utf8("code")), }),
    send_time: None,
  }
  let r1 : @v3.DanmakuRecord = {
    id: "n1",
    data: Some(native),
    content_digest: Some(@digest.semantic_digest(native)),
  }
  let r2 : @v3.DanmakuRecord = {
    id: "n2",
    data: Some(native),
    content_digest: Some(@digest.semantic_digest(native)),
  }
  let out = merge_duplicates(
    [r1, r2],
    [],
    [],
    idp,
    MergeConfig::new(5000U),
    None,
  )
  assert_eq(out.stats.merged_group_count, 0)
}

///|
test "合并：不同来源平台/媒体不合并" {
  let idp = @identity.DeterministicRecordIdProvider::new(1764312000000L)
  let r1 = mk_record("a", "same", 1000U, None, [])
  let r2 = mk_record("b", "same", 1100U, None, [])
  let o1 = mk_origin("o1", "bili", "adapter", @v3.FIDELITY_EXACT_SEMANTIC, [])
  let o2 = mk_origin("o2", "youku", "adapter", @v3.FIDELITY_EXACT_SEMANTIC, [])
  let links = [mk_link("a", "o1", 0U), mk_link("b", "o2", 0U)]
  let out = merge_duplicates(
    [r1, r2],
    [o1, o2],
    links,
    idp,
    MergeConfig::new(5000U),
    None,
  )
  assert_eq(out.stats.merged_group_count, 0)
}

///|
test "合并：单成员组不产生合并记录" {
  let idp = @identity.DeterministicRecordIdProvider::new(1764312000000L)
  let r1 = mk_record("a", "only", 1000U, None, [])
  let out = merge_duplicates([r1], [], [], idp, MergeConfig::new(5000U), None)
  assert_eq(out.merged_records.length(), 0)
  assert_eq(out.merge_groups.length(), 0)
  assert_eq(out.relations.length(), 0)
  assert_eq(out.records[0].id, "a")
}
