// Int64 乘法溢出回归：`times * 1000L` 在极端输入下会回绕，
// 若只检查乘积是否超 uint32，回绕后的小值会绕过检查、产出错误的 position_ms。
//
// 实测（修复前）：
//   9223372036854775L × 1000 → 回绕成负数 → None（碰巧正确）
//   9223372036854776L × 1000 → 回绕成 192 → Some(192)（错误！）
//   9223372036854775807L × 1000 → 回绕成 4294966296 → Some(...)（错误！）
// 修复：先按秒比较 `times > 4294967` 再乘，从源头阻断溢出。

///|
test "times_to_position_ms：极端 Int64 输入不回绕" {
  let cases = [
    (9223372036854776L, "回绕成 192"),
    (9223372036854775807L, "回绕成 4294966296"),
    (18446744073709552L, "审查 agent 举的输入：×1000 = 2^64+384 → 回绕成 384"),
    (9007199254740993L, "中间值"),
    (4294967L, "uint32 内最大值 4294967000 ms"),
  ]
  for (t, _desc) in cases {
    if t <= 4294967L {
      // 4294967 秒合法
      assert_eq(Some(4294967000U), times_to_position_ms(t))
    } else {
      // 所有超过 4294967 秒的输入一律 None，不因回绕而误判为合法
      assert_eq(None, times_to_position_ms(t))
    }
  }
}

///|
test "times_to_position_ms：紧邻边界值" {
  assert_eq(Some(4294967000U), times_to_position_ms(4294967L))
  assert_eq(None, times_to_position_ms(4294968L))
  assert_eq(None, times_to_position_ms(4294969L))
}
