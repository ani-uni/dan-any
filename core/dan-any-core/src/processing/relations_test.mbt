// 关系模型测试（P4：可添加、查询、撤销，不破坏原记录）

///|
test "关系：添加/重复拒绝/查询/撤销" {
  let rels : Array[@v3.DanmakuRelation] = []
  let r = make_relation(
    "a",
    "b",
    @v3.RELATION_DUPLICATE,
    "algo",
    "1",
    Some(1.0),
    None,
  )
  assert_true(add_relation(rels, r))
  assert_true(!add_relation(rels, r)) // 重复（同 source/target/kind）
  assert_true(has_relation(rels, "a", "b", @v3.RELATION_DUPLICATE))
  // 双向查询
  assert_eq(relations_of(rels, "a").length(), 1)
  assert_eq(relations_of(rels, "b").length(), 1)
  assert_eq(relations_of(rels, "c").length(), 0)
  // 撤销
  assert_true(remove_relation(rels, "a", "b", @v3.RELATION_DUPLICATE))
  assert_true(!remove_relation(rels, "a", "b", @v3.RELATION_DUPLICATE))
  assert_eq(rels.length(), 0)
}

///|
test "关系：非法输入被拒绝（自环/未指定 kind/置信度越界/空 id）" {
  let rels : Array[@v3.DanmakuRelation] = []
  assert_true(
    !add_relation(
      rels,
      make_relation("a", "a", @v3.RELATION_DUPLICATE, "algo", "1", None, None),
    ),
  )
  assert_true(
    !add_relation(
      rels,
      make_relation("a", "b", @v3.RELATION_UNSPECIFIED, "algo", "1", None, None),
    ),
  )
  assert_true(
    !add_relation(
      rels,
      make_relation(
        "a",
        "b",
        @v3.RELATION_SIMILAR,
        "algo",
        "1",
        Some(1.5),
        None,
      ),
    ),
  )
  assert_true(
    !add_relation(
      rels,
      make_relation("", "b", @v3.RELATION_SIMILAR, "algo", "1", None, None),
    ),
  )
  assert_eq(rels.length(), 0)
}

///|
test "关系：校验信息可定位问题" {
  let bad = make_relation(
    "a",
    "a",
    @v3.RELATION_UNSPECIFIED,
    "algo",
    "1",
    Some(-0.1),
    None,
  )
  let issues = validate_relation(bad)
  assert_eq(issues.length(), 3) // 自环 + kind + confidence
  assert_true(
    is_valid_relation(
      make_relation(
        "a",
        "b",
        @v3.RELATION_SIMILAR,
        "algo",
        "1",
        Some(0.5),
        None,
      ),
    ),
  )
}
