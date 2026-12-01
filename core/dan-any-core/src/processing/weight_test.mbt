// 权重信号测试：多信号聚合决议。

///|
fn sig(id : String, value : Double, algo : String) -> @v3.WeightSignal {
  { target_record_id: id, value, algorithm_id: algo, algorithm_version: "1", computed_at_ms: None, }
}

///|
test "resolve_weight：Max / Sum / WeightedAvg" {
  let signals = [sig("r1", 0.2, "formula.a"), sig("r1", 0.8, "formula.b")]
  let max = resolve_weight("r1", signals, WeightPolicy::new([], WeightAggregation::Max)).unwrap()
  assert_eq(max.value, 0.8)
  assert_eq(max.source_algorithm_ids.length(), 2)
  let sum = resolve_weight("r1", signals, WeightPolicy::new([], WeightAggregation::Sum)).unwrap()
  assert_eq(sum.value, 1.0)
  let avg = resolve_weight("r1", signals, WeightPolicy::new([], WeightAggregation::WeightedAvg)).unwrap()
  assert_eq(avg.value, 0.5)
}

///|
test "resolve_weight：前缀过滤 / clamp / 无信号" {
  assert_true(resolve_weight("x", [], WeightPolicy::default()) is None)
  let signals = [sig("r1", 1.5, "ml.a"), sig("r1", -0.2, "feedback.a"), sig("r1", 0.3, "other")]
  let p = WeightPolicy::new(["ml", "feedback"], WeightAggregation::Max)
  let w = resolve_weight("r1", signals, p).unwrap()
  assert_eq(w.value, 1.0)
  assert_eq(w.source_algorithm_ids.length(), 2)
  let only = WeightPolicy::new(["other"], WeightAggregation::Max)
  assert_eq(resolve_weight("r1", signals, only).unwrap().value, 0.3)
}

///|
test "resolve_weight：不同记录互不影响" {
  let signals = [sig("r1", 0.8, "a"), sig("r2", 0.2, "a")]
  assert_eq(effective_weight("r1", signals, WeightPolicy::default()), Some(0.8))
  assert_eq(effective_weight("r2", signals, WeightPolicy::default()), Some(0.2))
  assert_eq(effective_weight("r3", signals, WeightPolicy::default()), None)
}

///|
struct TestAlgo {}

///|
impl WeightAlgorithm for TestAlgo with fn info(self) {
  ignore(self)
  { id: "test.algo", version: "1" }
}

///|
impl WeightAlgorithm for TestAlgo with fn compute(self, record, origins) {
  ignore(self)
  ignore(origins)
  match record.data {
    Some(d) => {
      match d.time {
        Some(t) => Some(t.position_ms.to_double() / 10000.0)
        None => None
      }
    }
    None => None
  }
}

///|
test "recompute_weights：注入算法产出 Double 信号" {
  let d : @v3.Danmaku = {
    time: Some({ position_ms: 5000U, duration_ms: None }),
    author: None, classification: None, appearance: None,
    content: Some({ body: @v3.DanmakuContent_Body::Text("x") }),
    send_time: None,
  }
  let records : Array[@v3.DanmakuRecord] = [{ id: "r1", data: Some(d), content_digest: None }]
  let algos : Array[&WeightAlgorithm] = [TestAlgo::{}]
  let out = recompute_weights(records, [], [], algos, Some(999UL))
  assert_eq(out.length(), 1)
  assert_eq(out[0].value, 0.5)
  assert_eq(out[0].algorithm_id, "test.algo")
  assert_eq(out[0].computed_at_ms, Some(999UL))
}
