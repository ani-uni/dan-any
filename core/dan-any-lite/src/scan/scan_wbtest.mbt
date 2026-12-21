test "json scanner handles unicode escapes and nested arrays" {
  let raw = @utf8.encode(
    "{\"data\":{\"items\":[{\"id\":\"1\",\"t\":12.5,\"m\":\"hi \\u4e2d\\u6587 \\uD83D\\uDE00 \\\"ok\\\"\"}]}}",
  )
  let arr_start = locate_array_path(raw, ["data", "items"])
  assert_true(arr_start > 0)
  let texts : Array[String] = []
  let times : Array[UInt] = []
  for_each_array_elem(raw, arr_start, fn(pos) {
    for_each_obj_field(raw, pos, fn(ks, ke, vp) {
      if key_eq(raw, ks, ke, "m") {
        let (s, next) = read_json_str_or_num(raw, vp, raw.length())
        texts.push(s)
        next
      } else if key_eq(raw, ks, ke, "t") {
        let (ms, next) = read_json_sec_ms(raw, vp, raw.length())
        times.push(ms)
        next
      } else {
        skip_json_val(raw, vp, raw.length())
      }
    })
  })
  assert_eq(texts.length(), 1)
  assert_eq(texts[0], "hi 中文 😀 \"ok\"")
  assert_eq(times[0], 12500U)
}

test "pb wire roundtrip" {
  let buf = Buffer()
  pb_write_str(buf, 1, "hello")
  pb_write_u64(buf, 2, 123456UL)
  let bytes = buf.to_bytes()
  let mut got_s = ""
  let mut got_n = 0UL
  let mut i = 0
  let n = bytes.length()
  while i < n {
    let (tag, i1) = pb_read_varint(bytes, i, n)
    let fnum = (tag >> 3).to_int()
    let wt = (tag & 7UL).to_int()
    if fnum == 1 && wt == 2 {
      let (l, s) = pb_read_varint(bytes, i1, n)
      got_s = @model.decode_utf8_lossy(bytes, s, s + l.to_int())
      i = s + l.to_int()
    } else if fnum == 2 && wt == 0 {
      let (v, next) = pb_read_varint(bytes, i1, n)
      got_n = v
      i = next
    } else {
      i = pb_skip_field(bytes, wt, i1, n)
    }
  }
  assert_eq(got_s, "hello")
  assert_eq(got_n, 123456UL)
}
