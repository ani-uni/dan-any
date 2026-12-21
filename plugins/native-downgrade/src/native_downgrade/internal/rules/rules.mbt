///|
pub fn bounded_meta_index(idx : Int, len : Int) -> Int where {
  proof_require: len >= 0,
  proof_ensure: r => r == -1 || (0 <= r && r < len),
  proof_ensure: r => (0 <= idx && idx < len) == (r == idx && r >= 0),
} {
  if idx >= 0 && idx < len { idx } else { -1 }
}

///|
pub fn classify_unparseable(raw_fallback : Bool, printable : Bool) -> Int where {
  proof_ensure: r => r == 0 || r == 1,
  proof_ensure: r => (r == 0) == (raw_fallback && printable),
  proof_ensure: r => (r == 1) == (!raw_fallback || !printable),
} {
  if raw_fallback && printable { 0 } else { 1 }
}
