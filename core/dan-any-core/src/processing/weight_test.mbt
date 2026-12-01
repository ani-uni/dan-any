// 权重信号测试（P4：有效值决议规则可执行；信号可追溯算法与版本）

///|
/// 测试算法：把 position_ms/1000 作为权重
struct TestWeightAlgo {
  id : String
  version : String
}

///|
fn TestWeightAlgo::new(id : String, version : String) -> Self {
  { id, version, }
}

///|
impl WeightAlgorithm for TestWeightAlgo with fn info(self) {
  { id: self.id, version: self.version, }
}

///|
impl WeightAlgorithm for TestWeightAlgo with fn compute(self, record, origins) {
  ignore(origins)
  ignore(self)
  match record.data {
    Some(d) =>
      match d.time {
        Some(t) => Some(t.position_ms / 1000U)
        None => None
      }
    None => None
  }
}

///|
test "有效权重：类别优先级 ML > 反馈 > 导入" {
  let signals = [
    mk_signal("r1", 5U, "dan_any.bili.convert", "1", None),
    mk_signal("r1", 9U, "danuni.feedback", "1", None),
    mk_signal("r1", 3U, "danuni.ml", "2", None),
  ]
  let w = resolve_weight("r1", signals, WeightPolicy::default()).unwrap()
  assert_eq(w.value, 3U)
  assert_eq(w.algorithm_id, "danuni.ml")
  assert_eq(w.algorithm_version, "2")
}

///|
test "有效权重：同类取 computed_at 最新" {
  let signals = [
    mk_signal("r1", 1U, "danuni.feedback", "1", Some(100UL)),
    mk_signal("r1", 7U, "danuni.feedback", "1", Some(200UL)),
    mk_signal("r1", 4U, "danuni.feedback", "1", None),
  ]
  let w = resolve_weight("r1", signals, WeightPolicy::default()).unwrap()
  assert_eq(w.value, 7U)
  assert_eq(w.computed_at_ms, Some(200UL))
}

///|
test "有效权重：无信号 → None；未匹配前缀归最低优先级" {
  assert_true(resolve_weight("x", [], WeightPolicy::default()) is None)
  let signals = [
    mk_signal("r1", 4U, "custom.algo", "1", None),
    mk_signal("r1", 2U, "dan_any.bili.convert", "1", None),
  ]
  // dan_any 命中优先级列表，custom 未匹配 → dan_any 胜
  assert_eq(
    resolve_weight("r1", signals, WeightPolicy::default()).unwrap().value,
    2U,
  )
  // 自定义策略反转优先级 → custom 胜
  let custom = WeightPolicy::new(["custom"])
  assert_eq(resolve_weight("r1", signals, custom).unwrap().value, 4U)
}

///|
test "有效权重：不同记录互不影响" {
  let signals = [
    mk_signal("r1", 8U, "dan_any.bili.convert", "1", None),
    mk_signal("r2", 2U, "dan_any.bili.convert", "1", None),
  ]
  assert_eq(effective_weight("r1", signals, WeightPolicy::default()), Some(8U))
  assert_eq(effective_weight("r2", signals, WeightPolicy::default()), Some(2U))
  assert_eq(effective_weight("r3", signals, WeightPolicy::default()), None)
}

///|
test "重算：注入算法产出带算法标识的新信号" {
  let records = [
    mk_record("r1", "hi", 2500U, None, []),
    mk_record("r2", "yo", 700U, None, []),
  ]
  let algos : Array[&WeightAlgorithm] = [
    TestWeightAlgo::new("danuni.ml", "3"),
    TestWeightAlgo::new("danuni.feedback", "1"),
  ]
  let out = recompute_weights(records, [], [], algos, Some(999UL))
  // 2 记录 × 2 算法
  assert_eq(out.length(), 4)
  // 按记录+算法可追溯
  let mut r1_ml : UInt32? = None
  for s in out {
    if s.target_record_id == "r1" && s.algorithm_id == "danuni.ml" {
      r1_ml = Some(s.value)
      assert_eq(s.algorithm_version, "3")
      assert_eq(s.computed_at_ms, Some(999UL))
    }
  }
  assert_eq(r1_ml, Some(2U))
  // 重算信号参与决议且 ML 优先
  let combined = [mk_signal("r1", 9U, "dan_any.bili.convert", "1", None)]
  for s in out {
    if s.target_record_id == "r1" {
      combined.push(s)
    }
  }
  assert_eq(effective_weight("r1", combined, WeightPolicy::default()), Some(2U))
}

///|
test "重算：算法返回 None 不产出信号" {
  let records = [mk_record_no_digest("r1", "x", 0U)]
  let algos : Array[&WeightAlgorithm] = [TestWeightAlgo::new("danuni.ml", "1")]
  // r1 有 data，position 0 → Some(0)；改用无 data 的记录验证 None 分支
  let bare : @v3.DanmakuRecord = { id: "r2", data: None, content_digest: None, }
  let out = recompute_weights([bare], [], [], algos, None)
  assert_eq(out.length(), 0)
  ignore(records)
}
