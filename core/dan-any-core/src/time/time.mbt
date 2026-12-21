// 时间规范（计划 §5.2）：小数秒 → 毫秒的十进制精确解析。
// 规则：不使用浮点累计；最近毫秒、半值远离零；负值/指数/空白/畸形返回 None。
// 供 Adapter 与 Conformance 共用（时间向量见 conformance/vectors/time.json）。

///|
fn can_append_second_digit(prefix : Int64, digit : Int64) -> Bool where {
  proof_require: 0L <= prefix && 0L <= digit && digit <= 9L,
  proof_ensure: ok => ok == ((prefix * 10L + digit) * 1000L <= 9223372036854775807L),
} {
  prefix < 922337203685477L || (prefix == 922337203685477L && digit <= 5L)
}

///| 解析十进制秒字符串为毫秒。
///| 接受：`123`、`123.456`（整数部分至少 1 位；小数部分任意长度）。
///| 舍入：非负值下「最近毫秒、半值远离零」等价于看第 4 位小数：
///|      第 4 位 ≥ 5 → 进位；否则舍去（更远位的数字不影响该判定）。
pub fn decimal_seconds_to_ms(s : String) -> Int64? {
  let len = s.length()
  if len == 0 {
    return None
  }
  // ---- 整数部分 ----
  let mut i = 0
  let mut int_part : Int64 = 0L
  let mut int_digits = 0
  while i < len {
    match s.get_char(i) {
      Some(c) if c >= '0' && c <= '9' => {
        let digit = (c.to_int() - 48).to_int64()
        if !can_append_second_digit(int_part, digit) {
          return None
        }
        int_part = int_part * 10L + digit
        int_digits += 1
        i += 1
      }
      _ => break
    }
  }
  if int_digits == 0 {
    return None
  }
  let mut tenths_ms = 0
  if i < len {
    if s.get_char(i) != Some('.') {
      return None
    }
    i += 1
    if i == len {
      return None
    }
    let mut scale = 1000
    while i < len {
      match s.get_char(i) {
        Some(c) if c >= '0' && c <= '9' => {
          if scale > 0 {
            tenths_ms += (c.to_int() - 48) * scale
            scale = scale / 10
          }
          i += 1
        }
        _ => return None
      }
    }
  }
  rounded_millis(int_part, tenths_ms.to_int64())
}

///|
fn rounded_millis(seconds : Int64, tenths_ms : Int64) -> Int64? where {
  proof_require: 0L <= seconds && 0L <= tenths_ms && tenths_ms < 10000L,
  proof_ensure: result => rounded_millis_ok(seconds, tenths_ms, result),
} {
  if seconds > 9223372036854775807L / 1000L {
    None
  } else {
    let base = seconds * 1000L
    let extra = (tenths_ms + 5L) / 10L
    proof_assert 0L <= base && base <= 9223372036854775807L
    proof_assert 0L <= extra && extra <= 1000L
    if extra > 9223372036854775807L - base {
      None
    } else {
      Some(base + extra)
    }
  }
}

///| 毫秒是否在 uint32 时间轴范围内（计划 §5.2：约 49.7 天上限）
pub fn fits_position_ms(ms : Int64) -> Bool {
  ms >= 0L && ms <= 4294967295L
}

///| 毫秒 → 最短十进制秒字符串（0→"0"、65000→"65"、65500→"65.5"、65012→"65.012"）。
pub fn format_seconds_text(ms : UInt32) -> String {
  let sec = ms / 1000U
  let rem = ms % 1000U
  if rem == 0U {
    return sec.to_string()
  }
  let mut frac = rem.to_string()
  while frac.length() < 3 {
    frac = "0" + frac
  }
  let mut end = frac.length()
  while end > 1 && frac.get_char(end - 1) == Some('0') {
    end -= 1
  }
  "\{sec}.\{frac[0:end].to_owned()}"
}

///| 严格非负十进制文本规范化，用于精确数值相等比较（忽略前导/尾随零，无浮点误差）。
///| 拒绝空串、空白、正负号、科学计数法、孤立小数点（`.5`/`1.`）；合法零值统一为 `"0"`，
///| 非零值规范为 `<去首尾零有效数字>e<十进制指数>`。
pub fn canonical_decimal_text(s : String) -> String? {
  let n = s.length()
  if n == 0 {
    return None
  }
  let mut i = 0
  let mut int_digits = 0
  let mut frac_digits = 0
  let mut seen_dot = false
  let digits = StringBuilder()
  while i < n {
    let c = match s.get_char(i) {
      Some(c) => c
      None => return None
    }
    if c >= '0' && c <= '9' {
      digits.write_char(c)
      if seen_dot {
        frac_digits += 1
      } else {
        int_digits += 1
      }
    } else if c == '.' && !seen_dot && int_digits > 0 {
      seen_dot = true
    } else {
      return None
    }
    i += 1
  }
  if int_digits == 0 || (seen_dot && frac_digits == 0) {
    return None
  }
  let all = digits.to_string()
  let mut start_idx = 0
  while start_idx < all.length() - 1 && all.get_char(start_idx) == Some('0') {
    start_idx += 1
  }
  let mut end_idx = all.length()
  while end_idx > start_idx + 1 && all.get_char(end_idx - 1) == Some('0') {
    end_idx -= 1
  }
  if end_idx == start_idx + 1 && all.get_char(start_idx) == Some('0') {
    return Some("0")
  }
  let exp = (all.length() - end_idx - frac_digits).to_int64()
  Some("\{all[start_idx:end_idx].to_owned()}e\{exp.to_string()}")
}
