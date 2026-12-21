///|
pub fn accumulate_decimal_digit(acc : Int64, digit : Int64) -> Int64 where {
  proof_require: 0L <= acc && acc <= 99999999999999L && 0L <= digit && digit <= 9L,
  proof_ensure: next => 0L <= next && next <= 999999999999999L,
  proof_ensure: next => next == acc * 10L + digit && next < 9007199254740992L,
} {
  acc * 10L + digit
}

///|
pub fn choose_like_max(
  found : Bool,
  current_best : UInt64,
  candidate : UInt64,
) -> UInt64 where {
  proof_ensure: r => r >= candidate,
  proof_ensure: r => !found || r >= current_best,
  proof_ensure: r => r == candidate || (found && r == current_best),
} {
  if !found || candidate > current_best { candidate } else { current_best }
}

///|
pub fn bounded_meta_index(idx : Int, len : Int) -> Int where {
  proof_require: len >= 0,
  proof_ensure: r => r == -1 || (0 <= r && r < len),
  proof_ensure: r => (0 <= idx && idx < len) == (r == idx && r >= 0),
} {
  if idx >= 0 && idx < len { idx } else { -1 }
}
