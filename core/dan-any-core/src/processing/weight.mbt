// 权重信号决议与重算（计划 §6.5，D2）。
// 语义体不动；信号叠加共存；有效值按「算法类别优先级 + 同类 computed_at 最新」决议。
// 重算算法由 Host 注入（反馈/ML 等），核心只提供接口与信号产出。

///|
/// 算法类别优先级：按 algorithm_id 前缀匹配，靠前者优先；未匹配归最低优先级。
#derive(Eq, Debug)
pub(all) struct WeightPolicy {
  priority : Array[String]
}

///|
/// 默认策略：ML 重算 > 用户反馈 > 平台导入转换
pub fn WeightPolicy::default() -> Self {
  { priority: ["danuni.ml", "danuni.feedback", "dan_any"], }
}

///|
pub fn WeightPolicy::new(priority : Array[String]) -> Self {
  { priority, }
}

///|
/// 决议结果（可追溯胜出信号的算法与版本）
#derive(Eq, Debug)
pub(all) struct EffectiveWeight {
  value : UInt32
  algorithm_id : String
  algorithm_version : String
  computed_at_ms : UInt64?
}

///|
/// 算法类别序号：命中优先级列表的下标，未匹配返回列表长度（最低）
fn category_rank(algorithm_id : String, policy : WeightPolicy) -> Int32 {
  let mut i = 0
  for prefix in policy.priority {
    if algorithm_id.has_prefix(prefix) {
      return i
    }
    i += 1
  }
  policy.priority.length()
}

///| 有效权重决议。

///| 规则：类别优先级高者胜；同类别内 computed_at 最新者胜（缺省视为 0）；

///|
/// 完全并列时输入顺序靠后者胜（确定性由输入顺序保证）。
pub fn resolve_weight(
  record_id : String,
  signals : Array[@v3.WeightSignal],
  policy : WeightPolicy,
) -> EffectiveWeight? {
  let mut best : EffectiveWeight? = None
  let mut best_rank = 0
  let mut best_time = 0UL
  for s in signals {
    if s.target_record_id != record_id {
      continue
    }
    let rank = category_rank(s.algorithm_id, policy)
    let t = match s.computed_at_ms {
      Some(v) => v
      None => 0UL
    }
    let better = match best {
      None => true
      Some(_) => rank < best_rank || (rank == best_rank && t >= best_time)
    }
    if better {
      best = Some({
        value: s.value,
        algorithm_id: s.algorithm_id,
        algorithm_version: s.algorithm_version,
        computed_at_ms: s.computed_at_ms,
      })
      best_rank = rank
      best_time = t
    }
  }
  best
}

///|
/// 便捷：只取有效数值
pub fn effective_weight(
  record_id : String,
  signals : Array[@v3.WeightSignal],
  policy : WeightPolicy,
) -> UInt32? {
  match resolve_weight(record_id, signals, policy) {
    Some(w) => Some(w.value)
    None => None
  }
}

///| 权重重算算法（Host 注入：用户反馈、ML 等）。

///|
/// 返回 None 表示该记录不产出信号（不参与决议）。
pub(open) trait WeightAlgorithm {
  fn info(self : Self) -> AlgorithmInfo
  fn compute(
    self : Self,
    record : @v3.DanmakuRecord,
    origins : Array[@v3.OriginRecord],
  ) -> UInt32?
}

///|
/// 按记录归并来源（record_id → 关联的 OriginRecord 列表）
pub fn origins_by_record(
  origins : Array[@v3.OriginRecord],
  origin_links : Array[@v3.OriginLink],
) -> Map[String, Array[@v3.OriginRecord]] {
  let by_id : Map[String, @v3.OriginRecord] = Map::new()
  for o in origins {
    by_id[o.id] = o
  }
  let out : Map[String, Array[@v3.OriginRecord]] = Map::new()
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
