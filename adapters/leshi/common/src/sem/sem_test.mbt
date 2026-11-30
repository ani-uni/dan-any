// 乐视视频共享语义测试：浮点秒→毫秒、Unix 秒、官方位置、颜色、字号。

///|
fn ts_of(seconds : Int64) -> (Int64, Int) {
  match @sem.unix_seconds_to_timestamp(seconds) {
    Some(ts) => (ts.seconds, ts.nanos)
    None => abort("expect timestamp")
  }
}

test "parse_seconds_decimal：一手样本与整数" {
  assert_eq(@sem.parse_seconds_decimal("159.148"), Some((159L, 148000000L)))
  assert_eq(@sem.parse_seconds_decimal("0.509"), Some((0L, 509000000L)))
  assert_eq(@sem.parse_seconds_decimal("5"), Some((5L, 0L)))
  assert_eq(@sem.parse_seconds_decimal("300"), Some((300L, 0L)))
  assert_eq(@sem.parse_seconds_decimal("  123.5  "), Some((123L, 500000000L)))
}

test "parse_seconds_decimal：超长小数截断与非法输入" {
  assert_eq(@sem.parse_seconds_decimal("1.1234567891"), Some((1L, 123456789L)))
  assert_eq(@sem.parse_seconds_decimal("1.5x"), None)
  assert_eq(@sem.parse_seconds_decimal("-1"), None)
  assert_eq(@sem.parse_seconds_decimal(""), None)
  assert_eq(@sem.parse_seconds_decimal("abc"), None)
}

test "seconds_to_ms：浮点秒转毫秒与边界" {
  assert_eq(@sem.seconds_to_ms(159L, 148000000L), Some(159148U))
  assert_eq(@sem.seconds_to_ms(0L, 509000000L), Some(509U))
  assert_eq(@sem.seconds_to_ms(4294967L, 0L), Some(4294967000U))
  assert_eq(@sem.seconds_to_ms(4294967L, 999000000L), None)
  assert_eq(@sem.seconds_to_ms(4294968L, 0L), None)
  assert_eq(@sem.seconds_to_ms(-1L, 0L), None)
}

test "fmt_ms / fmt_seconds：导出文本" {
  assert_eq(@sem.fmt_ms(159148U), "159148")
  assert_eq(@sem.fmt_ms(0U), "0")
  assert_eq(@sem.fmt_seconds(159L, 148000000L), "159.148")
  assert_eq(@sem.fmt_seconds(5L, 0L), "5")
  assert_eq(@sem.fmt_seconds(5L, 100000000L), "5.100")
}

test "unix_seconds_to_timestamp：一手样本与边界" {
  assert_eq(ts_of(1795960009L), (1795960009L, 0))
  assert_eq(ts_of(946684800L), (946684800L, 0))
  assert_eq(ts_of(4102444800L), (4102444800L, 0))
  assert_eq(@sem.unix_seconds_to_timestamp(946684799L), None)
  assert_eq(@sem.unix_seconds_to_timestamp(4102444801L), None)
  assert_eq(@sem.unix_seconds_to_timestamp(-1L), None)
}

test "timestamp_to_unix_seconds：秒级源四舍五入" {
  assert_eq(@sem.timestamp_to_unix_seconds({ seconds: 1795960009L, nanos: 0 }), 1795960009L)
  assert_eq(@sem.timestamp_to_unix_seconds({ seconds: 1795960009L, nanos: 499999999 }), 1795960009L)
  assert_eq(@sem.timestamp_to_unix_seconds({ seconds: 1795960009L, nanos: 500000000 }), 1795960010L)
}

test "position_of：官方 1顶/3底/其余滚" {
  assert_eq(@sem.position_of(1L), @v3.Placement::PLACEMENT_TOP)
  assert_eq(@sem.position_of(3L), @v3.Placement::PLACEMENT_BOTTOM)
  assert_eq(@sem.position_of(2L), @v3.Placement::PLACEMENT_SCROLL_RTL)
  assert_eq(@sem.position_of(4L), @v3.Placement::PLACEMENT_SCROLL_RTL)
  assert_eq(@sem.position_of(999L), @v3.Placement::PLACEMENT_SCROLL_RTL)
}

test "placement_to_position：导出映射" {
  assert_eq(@sem.placement_to_position(@v3.Placement::PLACEMENT_TOP), 1L)
  assert_eq(@sem.placement_to_position(@v3.Placement::PLACEMENT_BOTTOM), 3L)
  assert_eq(@sem.placement_to_position(@v3.Placement::PLACEMENT_SCROLL_RTL), 4L)
  assert_eq(@sem.placement_to_position(@v3.Placement::PLACEMENT_SCROLL_LTR), 4L)
  assert_eq(@sem.placement_to_position(@v3.Placement::PLACEMENT_UNSPECIFIED), 4L)
}

test "hex_color_to_argb：大小写与一手样本" {
  assert_eq(@sem.hex_color_to_argb("ffffff"), Some(4294967295U))
  assert_eq(@sem.hex_color_to_argb("FFFFFF"), Some(4294967295U))
  assert_eq(@sem.hex_color_to_argb("FF9EE4"), Some(4294942436U))
  assert_eq(@sem.hex_color_to_argb("000000"), Some(4278190080U))
  assert_eq(@sem.hex_color_to_argb("red"), None)
  assert_eq(@sem.hex_color_to_argb("12345"), None)
}

test "argb_to_hex：小写 6 位" {
  assert_eq(@sem.argb_to_hex(4294967295U), "ffffff")
  assert_eq(@sem.argb_to_hex(4278190080U), "000000")
  assert_eq(@sem.argb_to_hex(4294942436U), "ff9ee4")
}

test "font_to_px / px_to_font：官方档位" {
  assert_eq(@sem.font_to_px("l"), Some(24U))
  assert_eq(@sem.font_to_px("m"), Some(20U))
  assert_eq(@sem.font_to_px("s"), Some(18U))
  assert_eq(@sem.font_to_px("x"), None)
  assert_eq(@sem.px_to_font(24U), Some("l"))
  assert_eq(@sem.px_to_font(20U), Some("m"))
  assert_eq(@sem.px_to_font(18U), Some("s"))
  assert_eq(@sem.px_to_font(25U), None)
}

test "decode_dan_any：lossy 标记" {
  match @sem.decode_dan_any("lossy") {
    @sem.DanAnyDecodeResult::Lossy => ()
    _ => abort("expect Lossy")
  }
}
