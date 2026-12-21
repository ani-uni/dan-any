///|
pub(all) enum TagConsistency {
  TagOk
  AdvancedNeedsNative
  DowngradedStillNative
  DowngradedNeedsAdvanced
}

///| TAG_ADVANCED / TAG_DOWNGRADED 与 native 载体一致性判定。
pub fn check_tag_consistency(
  has_advanced : Bool,
  has_downgraded : Bool,
  is_native : Bool,
) -> TagConsistency where {
  proof_ensure: res => tag_consistency_ok(
    has_advanced,
    has_downgraded,
    is_native,
    res,
  ),
} {
  if has_advanced {
    if !is_native && !has_downgraded {
      AdvancedNeedsNative
    } else if is_native && has_downgraded {
      DowngradedStillNative
    } else {
      TagOk
    }
  } else if has_downgraded {
    DowngradedNeedsAdvanced
  } else {
    TagOk
  }
}

///| 渐变色标数量至少 2 个。
pub fn is_valid_gradient_stop_count(count : Int) -> Bool where {
  proof_require: count >= 0,
  proof_ensure: ok => (!ok || count >= 2) && (count < 2 || ok),
} {
  count >= 2
}

///| 渐变色标千分位位置必须在 0..1000。
pub fn is_valid_permille(pos : UInt) -> Bool where {
  proof_ensure: ok => (!ok || pos <= 1000U) && (pos > 1000U || ok),
} {
  pos <= 1000U
}

///| 渐变角度必须在 0..360。
pub fn is_valid_angle_deg(angle : UInt) -> Bool where {
  proof_ensure: ok => (!ok || angle <= 360U) && (angle > 360U || ok),
} {
  angle <= 360U
}

///| 摘要字节长度校验：未登记算法（None）跳过检查，已登记算法（Some(n)）要求严格相等。
pub fn is_digest_length_valid(expected_len : Int?, actual_len : Int) -> Bool where {
  proof_require: actual_len >= 0,
  proof_ensure: ok => digest_length_ok(expected_len, actual_len, ok),
} {
  match expected_len {
    Some(n) => actual_len == n
    None => true
  }
}
