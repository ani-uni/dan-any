// P4 集成：去重/合并/相似度产物装入 DanmakuBundle 并可往返。

///|
test "P4 集成：关系与合并组随 bundle 往返" {
  let r1 = mk_record("a", "same", 1000U, None, [])
  let r2 = mk_record("b", "same", 1000U, None, [])
  let r3 = mk_record("c", "same", 2000U, None, [])
  let records = [r1, r2, r3]
  // 去重（a/b 同 digest）
  let dedupe = exact_dedupe(records, [], [], None)
  // 合并（窗口内三条合并为一）
  let idp = @identity.DeterministicRecordIdProvider::new(1764312000000L)
  let merged = merge_duplicates(records, [], [], idp, MergeConfig::new(2000U), None)
  // 相似度（同文本 + 时间近）
  let similar = find_similar(records, SimpleSimilarity::default(), 0.5, None)
  let relations : Array[@v3.DanmakuRelation] = []
  for rel in dedupe.relations {
    relations.push(rel)
  }
  for rel in merged.relations {
    relations.push(rel)
  }
  for rel in similar {
    relations.push(rel)
  }
  assert_eq(relations.length(), 7) // 1 duplicate + 3 derived + 3 similar
  let bundle : @v3.DanmakuBundle = {
    header: Some({ format_version: 1U, title: None, media: [] }),
    records: merged.records,
    origins: dedupe.deduped_origins,
    origin_links: [],
    attachments: [],
    weight_signals: [],
    relations,
    merge_groups: merged.merge_groups,
  }
  let buf : @buffer.Buffer = Buffer()
  bundle.write(buf)
  let decoded = @v3.DanmakuBundle::read(@protobuf.BytesReader::from_bytes(buf.to_bytes()))
  assert_eq(decoded, bundle)
  assert_eq(decoded.merge_groups.length(), 1)
  assert_eq(decoded.merge_groups[0].member_count, 3U)
  assert_eq(decoded.relations.length(), 7)
  // 关系按类别可查询
  let of_merged = relations_of(decoded.relations, decoded.merge_groups[0].merged_record_id)
  assert_eq(of_merged.length(), 3)
}
