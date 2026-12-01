// 相似度测试（P4：算法、版本、置信度可追踪；不作为破坏性去重）

///|
test "相似度：同文本 + 时间近 → 高置信关系（算法可追溯）" {
  let a = mk_record("a", "hello", 10000U, Some("u1@dan_any"), [])
  let b = mk_record("b", "hello", 10500U, Some("u2@dan_any"), [])
  let algo : &SimilarityAlgorithm = SimpleSimilarity::default()
  let rels = find_similar([a, b], algo, 0.7, Some(42UL))
  assert_eq(rels.length(), 1)
  let rel = rels[0]
  assert_eq(rel.kind, @v3.RELATION_SIMILAR)
  assert_eq(rel.source_id, "a")
  assert_eq(rel.target_id, "b")
  assert_eq(rel.algorithm_id, Some("dan_any.processing.similarity.simple"))
  assert_eq(rel.algorithm_version, Some("1"))
  assert_eq(rel.created_at_ms, Some(42UL))
  let score = rel.confidence.unwrap()
  assert_true(score >= 0.7 && score <= 1.0)
}

///|
test "相似度：文本不同 → 无关系（require_exact_text 保守）" {
  let a = mk_record("a", "hello", 1000U, None, [])
  let b = mk_record("b", "world", 1000U, None, [])
  let rels = find_similar([a, b], SimpleSimilarity::default(), 0.0, None)
  assert_eq(rels.length(), 0)
}

///|
test "相似度：超出时间窗后分数不足阈值" {
  let a = mk_record("a", "hello", 0U, None, [])
  let b = mk_record("b", "hello", 60000U, None, [])
  // 同文本但时间远离：text 0.6/1.0 = 0.6 < 0.75
  assert_eq(
    find_similar([a, b], SimpleSimilarity::default(), 0.75, None).length(),
    0,
  )
  // 降低阈值则命中（仍 >0）
  assert_eq(
    find_similar([a, b], SimpleSimilarity::default(), 0.5, None).length(),
    1,
  )
}

///|
test "相似度：同作者提高置信度" {
  let a = mk_record("a", "hello", 1000U, Some("u1@dan_any"), [])
  let b = mk_record("b", "hello", 1000U, Some("u1@dan_any"), [])
  let c = mk_record("c", "hello", 1000U, Some("u2@dan_any"), [])
  let algo : &SimilarityAlgorithm = SimpleSimilarity::default()
  let same_author = find_similar([a, b], algo, 0.9, None)
  let diff_author = find_similar([a, c], algo, 0.9, None)
  assert_eq(same_author.length(), 1) // 1.0 全匹配
  assert_eq(diff_author.length(), 0) // 0.85 < 0.9
}

///|
test "相似度：非文本内容不参与比较" {
  let a = mk_record("a", "hello", 1000U, None, [])
  let native : @v3.Danmaku = {
    time: Some({ position_ms: 1000U, duration_ms: None, }),
    author: None,
    classification: None,
    appearance: None,
    content: Some({ body: @v3.DanmakuContent_Body::Native(utf8("x")), }),
    send_time: None,
  }
  let b : @v3.DanmakuRecord = {
    id: "b",
    data: Some(native),
    content_digest: Some(@digest.semantic_digest(native)),
  }
  assert_eq(
    find_similar([a, b], SimpleSimilarity::default(), 0.0, None).length(),
    0,
  )
}

///|
test "相似度：结果按 id 字典序定向（与输入顺序无关）" {
  let a = mk_record("z", "hello", 1000U, None, [])
  let b = mk_record("a", "hello", 1000U, None, [])
  let rels = find_similar([a, b], SimpleSimilarity::default(), 0.5, None)
  assert_eq(rels[0].source_id, "a")
  assert_eq(rels[0].target_id, "z")
}
