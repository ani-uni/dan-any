///| 时间前移：原位置小于前移量时丢弃，否则返回前移后的非负位置（无下溢）。
pub fn timeline_shift(original : UInt, shift_ms : UInt) -> UInt? where {
  proof_require: 0U <= original && original <= 4294967295U &&
    0U <= shift_ms && shift_ms <= 4294967295U,
  proof_ensure: res => timeline_shift_ok(original, shift_ms, res),
} {
  if original < shift_ms {
    None
  } else {
    Some(original - shift_ms)
  }
}

///| 缩放基准位置与有符号偏移合成：负结果丢弃，超 UInt32 上限饱和（防 Int64 回绕）。
pub fn combine_scaled_offset(base : Int64, offset_ms : Int64) -> Int64? where {
  proof_require: 0L <= base && base <= 9223372036854775807L &&
    -9223372036854775808L <= offset_ms && offset_ms <= 9223372036854775807L,
  proof_ensure: res => combine_scaled_offset_ok(base, offset_ms, res),
} {
  if offset_ms >= 0L {
    if base > 4294967295L || offset_ms > 4294967295L - base {
      Some(4294967295L)
    } else {
      Some(base + offset_ms)
    }
  } else {
    let sum = base + offset_ms
    if sum < 0L {
      None
    } else if sum > 4294967295L {
      Some(4294967295L)
    } else {
      Some(sum)
    }
  }
}

///| 处理 scaled_f ∈ [2^63, 2^63 + 2^32) 且 offset_ms < 0：excess = scaled_f - 2^63。
pub fn combine_high_offset(excess : Int64, offset_ms : Int64) -> Int64 where {
  proof_require: 0L <= excess && excess <= 4294967295L &&
    -9223372036854775808L <= offset_ms && offset_ms < 0L,
  proof_ensure: r => combine_high_offset_ok(excess, offset_ms, r),
} {
  let delta = offset_ms + 9223372036854775807L + 1L
  proof_assert 0L <= delta && delta <= 9223372036854775807L
  if delta > 4294967295L - excess {
    4294967295L
  } else {
    excess + delta
  }
}

///| 闭区间裁剪判定：`clip_start_ms <= position_ms <= clip_end_ms`。
pub fn in_clip_window(
  position_ms : UInt,
  clip_start_ms : UInt,
  clip_end_ms : UInt,
) -> Bool where {
  proof_require: 0U <= position_ms && position_ms <= 4294967295U &&
    0U <= clip_start_ms && clip_start_ms <= 4294967295U &&
    0U <= clip_end_ms && clip_end_ms <= 4294967295U,
  proof_ensure: res =>
    res == (position_ms >= clip_start_ms && position_ms <= clip_end_ms),
} {
  position_ms >= clip_start_ms && position_ms <= clip_end_ms
}

///| 负值策略：policy=0 丢弃，policy=1 夹到 0；非负值原样返回。
pub fn apply_negative_policy(adjusted : Int64, policy : Int) -> Int64? where {
  proof_require: -9223372036854775808L <= adjusted &&
    adjusted <= 9223372036854775807L && (policy == 0 || policy == 1),
  proof_ensure: res => apply_negative_policy_ok(adjusted, policy, res),
} {
  if adjusted < 0L {
    if policy == 1 {
      Some(0L)
    } else {
      None
    }
  } else {
    Some(adjusted)
  }
}
