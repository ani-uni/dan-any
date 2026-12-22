fn item(position_ms : UInt, text : String) -> @align.AlignItem {
  { position_ms, text }
}

fn default_params() -> @align.AlignParams {
  @align.AlignParams::default()
}

///|
test "normalize_align_text strips whitespace, punctuation and lowercases ASCII" {
  assert_eq(@align.normalize_align_text("  Hello, World! "), "helloworld")
  assert_eq(@align.normalize_align_text("你好，世界！"), "你好世界")
  assert_eq(@align.normalize_align_text("（测试）【弹幕】《片名》；：～"), "测试弹幕片名")
  assert_eq(@align.normalize_align_text("A_b-C (123)"), "a_b-c123")
  assert_eq(@align.normalize_align_text("\"引用'"), "引用")
}

///|
test "detect positive exact shift +15000ms" {
  let base = [item(1000U, "hello"), item(5000U, "world"), item(12000U, "foo")]
  let target = [
    item(16000U, "hello"),
    item(20000U, "world"),
    item(27000U, "foo"),
  ]
  let est = @align.estimate_offset(base, target, default_params())
  assert_true(est.should_apply)
  assert_eq(est.estimated_offset_ms, 15000)
  assert_eq(est.votes, 3)
  assert_eq(est.match_count, 3)
  assert_eq(est.match_ratio, 1.0)
  assert_eq(est.effective_ratio, 1.0)
  assert_eq(est.consensus_ratio, 1.0)
}

///|
test "detect negative shift -8000ms and normalization" {
  let base = [
    item(10000U, "Hello, World!"),
    item(15000U, "中文，弹幕！"),
    item(20000U, "A B C"),
  ]
  let target = [
    item(2000U, "hello world"),
    item(7000U, "中文弹幕"),
    item(12000U, "a b c"),
  ]
  let est = @align.estimate_offset(base, target, default_params())
  assert_true(est.should_apply)
  assert_eq(est.estimated_offset_ms, -8000)
  assert_eq(est.votes, 3)
  assert_eq(est.match_count, 3)
}

///|
test "bucket rounds to nearest bucket and earliest ref duplicate wins" {
  let base = [item(10000U, "same"), item(5000U, "same")]
  let target = [item(20400U, "same"), item(21000U, "same")]
  let est = @align.estimate_offset(base, target, default_params())
  assert_true(est.should_apply)
  assert_eq(est.estimated_offset_ms, 15000)
  assert_eq(est.votes, 1)
  assert_eq(est.match_count, 2)
}

///|
test "low match ratio is rejected" {
  let base : Array[@align.AlignItem] = []
  for i in 0..<10 {
    base.push(item((i * 1000).reinterpret_as_uint(), "ref-\{i}"))
  }
  let target : Array[@align.AlignItem] = []
  for i in 0..<10 {
    target.push(item(((i * 1000) + 5000).reinterpret_as_uint(), "target-\{i}"))
  }
  target[0] = item(16000U, "ref-0")
  target[1] = item(17000U, "ref-1")
  let est = @align.estimate_offset(base, target, default_params())
  assert_true(!est.should_apply)
  assert_eq(est.match_count, 2)
  assert_eq(est.votes, 2)
  assert_true(est.match_ratio < 0.8)
}

///|
test "below offset threshold is skipped" {
  let base = [item(1000U, "a"), item(2000U, "b"), item(3000U, "c")]
  let target = [item(1500U, "a"), item(2500U, "b"), item(3500U, "c")]
  let params : @align.AlignParams = {
    ..default_params(),
    bucket_ms: 1,
    offset_threshold_ms: 1000,
  }
  let est = @align.estimate_offset(base, target, params)
  assert_true(!est.should_apply)
  assert_eq(est.estimated_offset_ms, 500)
  assert_eq(est.votes, 3)
  assert_true(est.match_ratio >= params.min_match_ratio)
  assert_true(est.effective_ratio >= params.min_effective_ratio)
  assert_true(est.consensus_ratio >= params.min_consensus_ratio)
}

///|
test "below threshold on exact multiple boundary applies" {
  let base = [item(1000U, "a"), item(2000U, "b"), item(3000U, "c")]
  let target = [item(2000U, "a"), item(3000U, "b"), item(4000U, "c")]
  let params : @align.AlignParams = { ..default_params(), bucket_ms: 1 }
  let est = @align.estimate_offset(base, target, params)
  assert_true(est.should_apply)
  assert_eq(est.estimated_offset_ms, 1000)
  assert_eq(est.votes, 3)
}

///|
test "empty inputs and no matches" {
  let params = default_params()
  let empty : Array[@align.AlignItem] = []
  let items = [item(1000U, "a")]
  let e1 = @align.estimate_offset(empty, items, params)
  assert_true(!e1.should_apply)
  assert_eq(e1.estimated_offset_ms, 0)
  assert_eq(e1.votes, 0)
  let e2 = @align.estimate_offset(items, empty, params)
  assert_true(!e2.should_apply)
  let e3 = @align.estimate_offset(empty, empty, params)
  assert_true(!e3.should_apply)
  let e4 = @align.estimate_offset(
    [item(1000U, "a"), item(2000U, "b")],
    [item(5000U, "x"), item(6000U, "y")],
    params,
  )
  assert_true(!e4.should_apply)
  assert_eq(e4.match_count, 0)
  assert_eq(e4.votes, 0)
  assert_eq(e4.match_ratio, 0.0)
}
