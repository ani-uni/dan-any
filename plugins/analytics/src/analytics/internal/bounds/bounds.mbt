///| 自动粒度计算：duration==0 取 1ms，否则 ceil(duration / effective_target)，保证恒 >= 1 且不溢出。
pub fn resolve_auto_granularity(duration : Int64, target_buckets : Int64) -> Int64 where {
  proof_require: 0L <= duration && duration <= 4294967295L &&
    0L <= target_buckets && target_buckets <= 4294967295L,
  proof_ensure: g => resolve_auto_granularity_ok(duration, target_buckets, g),
} {
  let target = if target_buckets == 0L { 400L } else { target_buckets }
  if duration == 0L {
    1L
  } else {
    let sum = duration + target - 1L
    proof_assert 1L <= sum && sum <= 4294967295L + 4294967295L - 1L
    let g = sum / target
    proof_assert 1L <= g && g <= duration
    g
  }
}

///| 热力图桶数：duration / granularity + 1，同时校验 max_buckets 与 Int32 上限防数组长度溢出。
pub fn heatmap_bucket_count(
  duration : Int64,
  granularity : Int64,
  max_buckets : Int64,
) -> Int64? where {
  proof_require: 0L <= duration && duration <= 4294967295L &&
    1L <= granularity && granularity <= 4294967295L &&
    0L <= max_buckets && max_buckets <= 4294967295L,
  proof_ensure: res => heatmap_bucket_count_ok(duration, granularity, max_buckets, res),
} {
  let q = duration / granularity
  proof_assert 0L <= q && q <= duration
  proof_assert q * granularity <= duration && duration < (q + 1L) * granularity
  let count = q + 1L
  if count > max_buckets || count > 2147483647L {
    None
  } else {
    Some(count)
  }
}

///| 热力图桶下标：证明 0 <= idx < bucket_count 且 idx * g <= pos < (idx + 1) * g。
pub fn heatmap_bucket_index(
  pos : Int64,
  duration : Int64,
  granularity : Int64,
  bucket_count : Int64,
) -> Int64 where {
  proof_require: 0L <= pos && pos <= duration && duration <= 4294967295L &&
    1L <= granularity && granularity <= 4294967295L &&
    1L <= bucket_count && bucket_count <= 2147483647L &&
    (bucket_count - 1L) * granularity <= duration &&
    duration < bucket_count * granularity,
  proof_ensure: idx => 0L <= idx && idx < bucket_count &&
    idx * granularity <= pos && pos < (idx + 1L) * granularity,
} {
  pos / granularity
}

///| 热力图桶起点时间：证明 index * granularity 绝不超过 duration（无 UInt32 回绕）。
pub fn heatmap_bucket_time_ms(
  index : Int64,
  duration : Int64,
  granularity : Int64,
  bucket_count : Int64,
) -> Int64 where {
  proof_require: 0L <= duration && duration <= 4294967295L &&
    1L <= granularity && granularity <= 4294967295L &&
    1L <= bucket_count && bucket_count <= 2147483647L &&
    (bucket_count - 1L) * granularity <= duration &&
    duration < bucket_count * granularity &&
    0L <= index && index < bucket_count,
  proof_ensure: t => 0L <= t && t <= duration && t <= 4294967295L &&
    t == index * granularity,
} {
  index * granularity
}

///| Top-N 截断上限：避免 UInt32 >= 2^31 转有符号 Int 回绕为负数。
pub fn take_limit(top_n : Int64, len : Int64) -> Int64 where {
  proof_require: 0L <= top_n && top_n <= 4294967295L &&
    0L <= len && len <= 2147483647L,
  proof_ensure: n => 0L <= n && n <= len && n <= top_n &&
    (n == len || n == top_n),
} {
  if top_n < len {
    top_n
  } else {
    len
  }
}

///| 分片会话步进上限：避免 cursor + budget 在 Int32 溢出为负导致死循环。
pub fn step_limit(cursor : Int, total : Int, budget : Int) -> Int where {
  proof_require: 0 <= cursor && cursor <= total && total <= 2147483647,
  proof_ensure: limit => cursor <= limit && limit <= total,
  proof_ensure: limit => budget > 0 || limit == total,
  proof_ensure: limit => budget <= 0 || limit - cursor <= budget,
  proof_ensure: limit => budget <= 0 || cursor == total || limit > cursor,
  proof_ensure: limit => budget <= 0 || limit == total || limit - cursor == budget,
} {
  if budget <= 0 || budget >= total - cursor {
    total
  } else {
    cursor + budget
  }
}
