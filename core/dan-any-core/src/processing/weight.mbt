// 权重信号决议与重算（D2）。
// 多信号共存；有效权重由聚合策略决议。公式插件负责产出 0..1 信号。

///|
/// 权重聚合策略。
#derive(Eq, Debug)
pub(all) enum WeightAggregation {
  Max
  Sum
  WeightedAvg
}

///|
/// 权重决议策略：按 algorithm_id 前缀过滤 + 聚合。
#derive(Eq, Debug)
pub(all) struct WeightPolicy {
  prefixes : Array[String]
  aggregation : WeightAggregation
}

///|
pub fn WeightPolicy::default() -> Self {
  { prefixes: [], aggregation: WeightAggregation::Max, }
}

///|
pub fn WeightPolicy::new(prefixes : Array[String], aggregation : WeightAggregation) -> Self {
  { prefixes, aggregation, }
}

///|
/// 决议结果（可追溯有效值、参与信号来源）
#derive(Eq, Debug)
pub(all) struct EffectiveWeight {
  value : Double
  algorithm_id : String
  source_algorithm_ids : Array[String]
}

///| algorithm_id 是否命中前缀（空前缀表示全部）
fn matches_prefix(id : String, prefixes : Array[String]) -> Bool {
  if prefixes.length() == 0 {
    return true
  }
  for p in prefixes {
    if id.has_prefix(p) {
      return true
    }
  }
  false
}

///| 把值夹到 0..1
fn clamp01(v : Double) -> Double {
  if v < 0.0 { 0.0 } else if v > 1.0 { 1.0 } else { v }
}

///| 多信号聚合决议。
pub fn resolve_weight(
  record_id : String,
  signals : Array[@v3.WeightSignal],
  policy : WeightPolicy,
) -> EffectiveWeight? {
  let values : Array[Double] = []
  let ids : Array[String] = []
  for s in signals {
    if s.target_record_id != record_id { continue }
    if !matches_prefix(s.algorithm_id, policy.prefixes) { continue }
    values.push(clamp01(s.value))
    ids.push(s.algorithm_id)
  }
  if values.length() == 0 { return None }
  let mut result = 0.0
  match policy.aggregation {
    Max =>
      for v in values { if v > result { result = v } }
    Sum =>
      for v in values { result += v }
    WeightedAvg =>
      for v in values { result += v }
  }
  if policy.aggregation is WeightAggregation::WeightedAvg {
    result = result / values.length().to_double()
  }
  result = clamp01(result)
  Some(EffectiveWeight::{
    value: result,
    algorithm_id: "dan_any.processing.weight.resolve",
    source_algorithm_ids: ids,
  })
}

///|
/// 便捷：只取有效数值
pub fn effective_weight(
  record_id : String,
  signals : Array[@v3.WeightSignal],
  policy : WeightPolicy,
) -> Double? {
  match resolve_weight(record_id, signals, policy) {
    Some(w) => Some(w.value)
    None => None
  }
}

///| 权重重算算法（Host 注入）。
pub(open) trait WeightAlgorithm {
  fn info(self : Self) -> AlgorithmInfo
  fn compute(
    self : Self,
    record : @v3.DanmakuRecord,
    origins : Array[@v3.OriginRecord],
  ) -> Double?
}

///|
/// 按记录归并来源（record_id → 关联的 OriginRecord 列表）
pub fn origins_by_record(
  origins : Array[@v3.OriginRecord],
  origin_links : Array[@v3.OriginLink],
) -> Map[String, Array[@v3.OriginRecord]] {
  let by_id : Map[String, @v3.OriginRecord] = Map([])
  for o in origins {
    by_id[o.id] = o
  }
  let out : Map[String, Array[@v3.OriginRecord]] = Map([])
  for link in origin_links {
    let list = []
    for att in link.origins {
      match by_id.get(att.origin_id) {
        Some(o) => list.push(o)
        None => ()
      }
    }
    out[link.record_id] = list
  }
  out
}

///|
/// 重算：对每条记录跑所有注入算法，产出新信号（不覆盖旧信号——信号叠加）。
pub fn recompute_weights(
  records : Array[@v3.DanmakuRecord],
  origins : Array[@v3.OriginRecord],
  origin_links : Array[@v3.OriginLink],
  algorithms : Array[&WeightAlgorithm],
  computed_at_ms : UInt64?,
) -> Array[@v3.WeightSignal] {
  let by_record = origins_by_record(origins, origin_links)
  let out : Array[@v3.WeightSignal] = []
  for r in records {
    let ros = match by_record.get(r.id) {
      Some(v) => v
      None => []
    }
    for algo in algorithms {
      match algo.compute(r, ros) {
        Some(v) => {
          let info = algo.info()
          out.push({
            target_record_id: r.id,
            value: v,
            algorithm_id: info.id,
            algorithm_version: info.version,
            computed_at_ms,
          })
        }
        None => ()
      }
    }
  }
  out
}
