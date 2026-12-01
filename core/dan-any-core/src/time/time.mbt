// 时间规范（计划 §5.2）：小数秒 → 毫秒的十进制精确解析。
// 规则：不使用浮点累计；最近毫秒、半值远离零；负值/指数/空白/畸形返回 None。
// 供 Adapter 与 Conformance 共用（时间向量见 conformance/vectors/time.json）。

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
        // 溢出检查在乘之前
        if int_part > (9223372036854775807L - 9L) / 10L {
          return None
        }
        int_part = int_part * 10L + (c.to_int() - 48).to_int64()
        int_digits += 1
        i += 1
      }
      _ => break
    }
  }
  if int_digits == 0 {
    return None
  }
  if int_part > 9223372036854775807L / 1000L {
    return None
  }
  let mut ms = int_part * 1000L
  // ---- 小数部分 ----
  if i < len {
    if s.get_char(i) != Some('.') {
      return None // 负号/指数/空白等非法字符
    }
    i += 1
    let mut frac_digits = 0
    let mut scale = 100
    let mut fourth : Int = -1
    while i < len {
      match s.get_char(i) {
        Some(c) if c >= '0' && c <= '9' => {
          let d = c.to_int() - 48
          if frac_digits < 3 {
            ms += (d * scale).to_int64()
            scale = scale / 10
          } else if frac_digits == 3 {
            fourth = d
          }
          frac_digits += 1
          i += 1
        }
        _ => return None
      }
    }
    if frac_digits == 0 {
      return None // "12." 非法
    }
    if fourth >= 5 {
      ms += 1L
    }
  }
  Some(ms)
}

///| 毫秒是否在 uint32 时间轴范围内（计划 §5.2：约 49.7 天上限）
pub fn fits_position_ms(ms : Int64) -> Bool {
  ms >= 0L && ms <= 4294967295L
}
