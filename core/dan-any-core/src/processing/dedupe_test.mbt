// 精确去重测试（P4：不删除 Origin/Raw，不误合并来源身份不同的记录）

///|
test "Origin 去重：同 id 合并扩展并集 + 保守保真 + 适配器记录" {
  let ext1 = mk_ext("bili", "bili.attr", "A")
  let ext2 = mk_ext("bili", "bili.attr", "B")
  let o1 = mk_origin("o1", "bili", "adapter.a", @v3.FIDELITY_EXACT_SEMANTIC, [
    ext1,
  ])
  let o2 = mk_origin("o1", "bili", "adapter.b", @v3.FIDELITY_PARTIAL, [
    ext1, ext2,
  ])
  let result = exact_dedupe([], [o1, o2], [], None)
  assert_eq(result.origin_duplicates.length(), 1)
  assert_eq(result.origin_duplicates[0].occurrences, 2)
  assert_eq(result.deduped_origins.length(), 1)
  let merged = result.deduped_origins[0]
  // 扩展并集（ext1 不重复）
  assert_eq(merged.extensions.length(), 2)
  // 语义保真取最差（保守），字节保真取最好（证据存在）
  assert_eq(merged.fidelity.unwrap().semantic_fidelity, @v3.FIDELITY_PARTIAL)
  assert_eq(merged.fidelity.unwrap().byte_fidelity, @v3.FIDELITY_EXACT_BYTE)
  // 适配器差异记录在 note
  assert_true(merged.fidelity.unwrap().note.unwrap().contains("adapter.a"))
  assert_true(merged.fidelity.unwrap().note.unwrap().contains("adapter.b"))
  // 输入未修改
  assert_eq(o1.extensions.length(), 1)
}

///|
test "语义重复：同 digest 标注关系，不删除记录" {
  // 同一语义体（同 position/作者/tags/文本）→ 同 digest
  let r1 = mk_record("a", "same", 100U, None, [])
  let r2 = mk_record("b", "same", 100U, None, [])
  let r3 = mk_record("c", "other", 100U, None, [])
  let records = [r1, r2, r3]
  let result = exact_dedupe(records, [], [], Some(1234UL))
  assert_eq(result.semantic_duplicates.length(), 1)
  assert_eq(result.semantic_duplicates[0].record_ids, ["a", "b"])
  assert_eq(result.relations.length(), 1)
  assert_eq(result.relations[0].source_id, "a")
  assert_eq(result.relations[0].target_id, "b")
  assert_eq(result.relations[0].kind, @v3.RELATION_DUPLICATE)
  assert_eq(result.relations[0].confidence, Some(1.0))
  assert_eq(result.relations[0].created_at_ms, Some(1234UL))
  // 输入记录未被删除/修改
  assert_eq(records.length(), 3)
}

///|
test "语义重复：来源身份不同不合并记录（只标注）" {
  let r1 = mk_record("a", "same", 100U, None, [])
  let r2 = mk_record("b", "same", 100U, None, [])
  let o1 = mk_origin("o1", "bili", "adapter", @v3.FIDELITY_EXACT_SEMANTIC, [])
  let o2 = mk_origin("o2", "youku", "adapter", @v3.FIDELITY_EXACT_SEMANTIC, [])
  let links = [mk_link("a", "o1", 0U), mk_link("b", "o2", 0U)]
  let result = exact_dedupe([r1, r2], [o1, o2], links, None)
  // 关系存在，但 origins 各自保留（无 origin 重复组）
  assert_eq(result.relations.length(), 1)
  assert_eq(result.deduped_origins.length(), 2)
  assert_eq(result.origin_duplicates.length(), 0)
}

///|
test "语义重复：三记录同 digest 星形标注（字典序 source）" {
  let r1 = mk_record("c", "same", 100U, None, [])
  let r2 = mk_record("a", "same", 100U, None, [])
  let r3 = mk_record("b", "same", 100U, None, [])
  let result = exact_dedupe([r1, r2, r3], [], [], None)
  assert_eq(result.relations.length(), 2)
  assert_eq(result.semantic_duplicates[0].record_ids, ["a", "b", "c"])
  for rel in result.relations {
    assert_eq(rel.source_id, "a")
  }
}

///|
test "语义重复：缺 digest/非法 digest 不参与并计数" {
  let ok = mk_record("a", "x", 1U, None, [])
  let none = mk_record_no_digest("b", "y", 2U)
  let bad : @v3.DanmakuRecord = {
    id: "c",
    data: Some(mk_data("z", 3U, None, [])),
    content_digest: Some({
      algorithm: "sha256",
      value: Bytes::make(16, b'\x00'),
    }),
  }
  let result = exact_dedupe([ok, none, bad], [], [], None)
  assert_eq(result.stats.records_without_digest, 2)
  assert_eq(result.semantic_duplicates.length(), 0)
}

///|
test "Origin 冲突：同一 origin 指向不同内容 digest 被报告" {
  let r1 = mk_record("a", "x", 1U, None, [])
  let r2 = mk_record("b", "y", 2U, None, [])
  let o = mk_origin("o1", "bili", "adapter", @v3.FIDELITY_EXACT_SEMANTIC, [])
  let links = [mk_link("a", "o1", 0U), mk_link("b", "o1", 1U)]
  let result = exact_dedupe([r1, r2], [o], links, None)
  assert_eq(result.conflicting_origin_ids, ["o1"])
  assert_eq(result.stats.origin_conflicts, 1)
}

///|
test "统计：空输入与基本计数" {
  let result = exact_dedupe([], [], [], None)
  assert_eq(result.stats.total_records, 0)
  assert_eq(result.stats.total_origins, 0)
  assert_eq(result.stats.relations_added, 0)
  let r = mk_record("a", "x", 1U, None, [])
  let o = mk_origin("o1", "bili", "adapter", @v3.FIDELITY_EXACT_SEMANTIC, [])
  let result2 = exact_dedupe([r], [o], [mk_link("a", "o1", 0U)], None)
  assert_eq(result2.stats.total_records, 1)
  assert_eq(result2.stats.unique_origin_groups, 1)
  assert_eq(result2.stats.duplicate_origin_groups, 0)
}
