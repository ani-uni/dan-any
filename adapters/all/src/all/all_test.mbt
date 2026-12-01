// 全体注册表测试：确保数量与可执行校验一致。

///|
test "全体注册表包含所有内置 adapter/transformer" {
  let reg = make_registry()
  assert_eq(reg.list().length(), 32)
  assert_true(reg.list_transformers().length() >= 28)
}
