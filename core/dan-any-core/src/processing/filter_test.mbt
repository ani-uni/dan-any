// 过滤测试（P4：可组合过滤器与规则结果；过滤不等于物理删除）

///|
test "过滤：tag 规则 + 逐条报告" {
  let r1 = mk_record("a", "x", 1U, None, [@v3.Tag::TAG_SUBTITLE])
  let r2 = mk_record("b", "y", 2U, None, [])
  let f : &Filter = TagFilter::new(@v3.Tag::TAG_SUBTITLE, true)
  let out = apply_filter([r1, r2], f, FilterContext::new())
  assert_eq(out.kept.length(), 1)
  assert_eq(out.kept[0].id, "a")
  assert_eq(out.report.kept_count, 1U)
  assert_eq(out.report.dropped_count, 1U)
  assert_eq(out.report.algorithm_id, "dan_any.processing.filter")
  assert_eq(out.report.decisions.length(), 2)
  // 被丢弃的决策带规则 id 与原因
  let mut dropped_rule : String? = None
  for d in out.report.decisions {
    if !d.kept {
      dropped_rule = d.rule_id
      assert_true(d.reason is Some(_))
    }
  }
  assert_true(dropped_rule.unwrap().contains("dan_any.filter.tag"))
}

///|
test "过滤：时间范围（闭区间）" {
  let r1 = mk_record("a", "x", 100U, None, [])
  let r2 = mk_record("b", "y", 5000U, None, [])
  let r3 = mk_record("c", "z", 10000U, None, [])
  let f : &Filter = TimeRangeFilter::new(Some(100U), Some(5000U))
  let out = apply_filter([r1, r2, r3], f, FilterContext::new())
  assert_eq(out.kept.length(), 2)
  assert_eq(out.kept[0].id, "a")
  assert_eq(out.kept[1].id, "b")
}

///|
test "过滤：作者（domain/id 可选约束）" {
  let r1 = mk_record("a", "x", 1U, Some("u1@dan_any"), [])
  let r2 = mk_record("b", "y", 2U, Some("u2@bili"), [])
  let by_id : &Filter = AuthorFilter::new(None, Some("u1"))
  assert_eq(
    apply_filter([r1, r2], by_id, FilterContext::new()).kept.length(),
    1,
  )
  let by_domain : &Filter = AuthorFilter::new(Some("bili"), None)
  let out = apply_filter([r1, r2], by_domain, FilterContext::new())
  assert_eq(out.kept.length(), 1)
  assert_eq(out.kept[0].id, "b")
  let no_constraint : &Filter = AuthorFilter::new(None, None)
  assert_eq(
    apply_filter([r1, r2], no_constraint, FilterContext::new()).kept.length(),
    2,
  )
}

///|
test "过滤：文本包含（非文本内容不匹配）" {
  let r1 = mk_record("a", "hello world", 1U, None, [])
  let r2 = mk_record("b", "hello", 2U, None, [])
  let f : &Filter = TextContainsFilter::new("world")
  let out = apply_filter([r1, r2], f, FilterContext::new())
  assert_eq(out.kept.length(), 1)
  assert_eq(out.kept[0].id, "a")
}

///|
test "过滤：And/Or/Not 组合" {
  let r1 = mk_record("a", "hello world", 5000U, None, [@v3.Tag::TAG_PROTECTED])
  let r2 = mk_record("b", "hello", 5000U, None, [])
  let text = TextContainsFilter::new("world")
  let tag = TagFilter::new(@v3.Tag::TAG_PROTECTED, true)
  let all : &Filter = AllFilter::new([text, tag])
  assert_eq(apply_filter([r1, r2], all, FilterContext::new()).kept.length(), 1)
  let any : &Filter = AnyFilter::new([
    TagFilter::new(@v3.Tag::TAG_PROTECTED, true),
    TextContainsFilter::new("hello"),
  ])
  assert_eq(apply_filter([r1, r2], any, FilterContext::new()).kept.length(), 2)
  let not : &Filter = NotFilter::new(
    TagFilter::new(@v3.Tag::TAG_PROTECTED, true),
  )
  let out = apply_filter([r1, r2], not, FilterContext::new())
  assert_eq(out.kept.length(), 1)
  assert_eq(out.kept[0].id, "b")
}

///|
test "过滤：权重下限 + 平台上下文" {
  let r1 = mk_record("a", "x", 1U, None, [])
  let r2 = mk_record("b", "y", 2U, None, [])
  let o1 = mk_origin("o1", "bili", "adapter", @v3.FIDELITY_EXACT_SEMANTIC, [], meta_index=0U)
  let o2 = mk_origin("o2", "youku", "adapter", @v3.FIDELITY_EXACT_SEMANTIC, [], meta_index=1U)
  let links = [mk_link("a", "o1", 0U), mk_link("b", "o2", 0U)]
  let signals = [mk_signal("a", 0.8, "dan_any.bili.convert", "1", None)]
  let ctx = FilterContext::from_batch(
    [r1, r2],
    [o1, o2],
    links,
    signals,
    WeightPolicy::default(),
    origin_metas=[mk_origin_meta("bili", "adapter"), mk_origin_meta("youku", "adapter")],
  )
  let wf : &Filter = WeightAtLeastFilter::new(0.5)
  let out = apply_filter([r1, r2], wf, ctx)
  assert_eq(out.kept.length(), 1)
  assert_eq(out.kept[0].id, "a")
  let pf : &Filter = PlatformFilter::new("youku")
  let out2 = apply_filter([r1, r2], pf, ctx)
  assert_eq(out2.kept.length(), 1)
  assert_eq(out2.kept[0].id, "b")
}

///|
test "过滤：输入记录不被修改（过滤≠物理删除）" {
  let records = [
    mk_record("a", "x", 1U, None, []),
    mk_record("b", "y", 2U, None, []),
  ]
  let f : &Filter = TextContainsFilter::new("x")
  let out = apply_filter(records, f, FilterContext::new())
  assert_eq(out.kept.length(), 1)
  assert_eq(records.length(), 2) // 输入未被删除
  assert_eq(records[1].id, "b")
}
