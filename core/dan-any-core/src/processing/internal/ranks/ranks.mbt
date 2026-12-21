///|
pub const FIDELITY_RANK_UNSPECIFIED : Int = 4

///| 字节保真单步合并：0..3 取更小（更好），4（UNSPECIFIED）不参与合并。
pub fn merge_byte_rank(acc : Int, incoming : Int) -> Int where {
  proof_require: valid_fidelity_rank(acc) && valid_fidelity_rank(incoming),
  proof_ensure: res => byte_rank_merge_ok(acc, incoming, res),
} {
  if incoming < FIDELITY_RANK_UNSPECIFIED && incoming < acc {
    incoming
  } else {
    acc
  }
}

///| 语义保真单步合并：0..3 取更大（更差），4（UNSPECIFIED）不参与合并。
pub fn merge_semantic_rank(acc : Int, incoming : Int) -> Int where {
  proof_require: valid_fidelity_rank(acc) && valid_fidelity_rank(incoming),
  proof_ensure: res => semantic_rank_merge_ok(acc, incoming, res),
} {
  if acc == FIDELITY_RANK_UNSPECIFIED {
    incoming
  } else if incoming < FIDELITY_RANK_UNSPECIFIED && incoming > acc {
    incoming
  } else {
    acc
  }
}

///| 同 ID 分组合并的折叠计数（保留 1 条，其余为合并数）。
pub fn group_merged_count(group_len : Int) -> Int where {
  proof_require: group_len >= 1,
  proof_ensure: res => res >= 0 && res + 1 == group_len,
  proof_ensure: res => group_len != 1 || res == 0,
} {
  group_len - 1
}

///| 分片合并步进预算规范化：保证每步至少推进 1 批。
pub fn normalize_step_budget(budget : Int) -> Int where {
  proof_ensure: res => res >= 1,
  proof_ensure: res => budget > 0 || res == 1,
  proof_ensure: res => budget <= 0 || res == budget,
} {
  if budget <= 0 {
    1
  } else {
    budget
  }
}

///| 闭区间时间范围判定（None 表示该侧不限）。
pub fn in_time_range(pos : UInt, min_ms : UInt?, max_ms : UInt?) -> Bool where {
  proof_ensure: ok => time_range_ok(pos, min_ms, max_ms, ok),
} {
  let too_early = match min_ms {
    Some(m) => pos < m
    None => false
  }
  let too_late = match max_ms {
    Some(m) => pos > m
    None => false
  }
  !too_early && !too_late
}
