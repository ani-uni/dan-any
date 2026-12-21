///|
pub fn clamp_byte(iv : Int) -> Int where {
  proof_ensure: r => 0 <= r && r <= 255,
  proof_ensure: r => (iv >= 0 || r == 0) && (iv <= 255 || r == 255) && (iv < 0 || iv > 255 || r == iv),
} {
  if iv < 0 { 0 } else if iv > 255 { 255 } else { iv }
}

///|
pub fn resolve_cycle_ms(cycle_raw : UInt) -> UInt where {
  proof_require: 0U <= cycle_raw && cycle_raw <= 4294967295U,
  proof_ensure: r => r > 0U,
  proof_ensure: r => (cycle_raw != 0U || r == 60000U) && (cycle_raw == 0U || r == cycle_raw),
} {
  if cycle_raw == 0U { 60000U } else { cycle_raw }
}

///|
pub fn compare_pos_index(pa : UInt, a : Int, pb : UInt, b : Int) -> Int where {
  proof_ensure: r => r == -1 || r == 0 || r == 1,
  proof_ensure: r => (r == 0) == (pa == pb && a == b),
  proof_ensure: r => (r == -1) == (pa < pb || (pa == pb && a < b)),
  proof_ensure: r => (r == 1) == (pa > pb || (pa == pb && a > b)),
} {
  if pa < pb {
    -1
  } else if pa > pb {
    1
  } else if a < b {
    -1
  } else if a > b {
    1
  } else {
    0
  }
}

///|
pub fn clamp_sample_index(idx : Int, total : Int) -> Int where {
  proof_require: total > 0,
  proof_ensure: r => 0 <= r && r < total,
  proof_ensure: r => (idx >= 0 || r == 0) && (idx < total || r == total - 1) && (idx < 0 || idx >= total || r == idx),
} {
  if idx < 0 { 0 } else if idx >= total { total - 1 } else { idx }
}
