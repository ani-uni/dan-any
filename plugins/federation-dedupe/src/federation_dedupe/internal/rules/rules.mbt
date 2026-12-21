///|
pub fn classify_record(
  is_self : Bool,
  has_valid_digest : Bool,
  seen_digest : Bool,
) -> Int where {
  proof_ensure: r => 0 <= r && r <= 3,
  proof_ensure: r => (r == 0) == is_self,
  proof_ensure: r => (r == 1) == (!is_self && !has_valid_digest),
  proof_ensure: r => (r == 2) == (!is_self && has_valid_digest && seen_digest),
  proof_ensure: r => (r == 3) == (!is_self && has_valid_digest && !seen_digest),
} {
  if is_self {
    0
  } else if !has_valid_digest {
    1
  } else if seen_digest {
    2
  } else {
    3
  }
}
