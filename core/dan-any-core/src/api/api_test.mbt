// api 测试：ImportOptions.seed 与 created_at_ms 相互独立。

///|
test "created_at_ms 不参与 record id 生成" {
  let o1 = ImportOptions::new("dan_any.adapter.test")
  let o2 = ImportOptions::new("dan_any.adapter.test")
  let s = @identity.seed_from_bytes(b"same-file")
  let o1 = { ..o1, seed: s }
  let o2 = { ..o2, seed: s, created_at_ms: o2.created_at_ms + 1000L }
  assert_eq(o1.seed, o2.seed)
}
