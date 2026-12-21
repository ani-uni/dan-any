///|
pub fn cluster_duration_ms(first_pos : UInt, last_pos : UInt) -> UInt where {
  proof_require: 0U <= first_pos && first_pos <= 4294967295U && 0U <= last_pos && last_pos <= 4294967295U,
  proof_ensure: r => 0U <= r && r <= last_pos,
  proof_ensure: r => (last_pos < first_pos || first_pos + r == last_pos) && (last_pos >= first_pos || r == 0U),
} {
  if last_pos >= first_pos { last_pos - first_pos } else { 0U }
}

///|
pub fn step_stop(cursor : Int, budget : Int, total : Int) -> Int where {
  proof_require: 0 <= cursor && cursor <= total && total <= 2147483647,
  proof_ensure: stop => cursor <= stop && stop <= total,
  proof_ensure: stop => budget <= 0 || stop - cursor <= budget,
  proof_ensure: stop => stop == total || stop - cursor == budget,
} {
  if budget <= 0 || budget >= total - cursor { total } else { cursor + budget }
}
