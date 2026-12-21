// wire 边界、截断与非法输入测试。

///|
test "read_varint：合法边界与 write_varint 往返" {
  let values : Array[UInt64] = [
    0UL, 1UL, 127UL, 128UL, 16383UL, 16384UL, 0xFFFFFFFFUL, 0x7FFFFFFFFFFFFFFFUL,
    0xFFFFFFFFFFFFFFFFUL,
  ]
  for v in values {
    let buf = Buffer()
    @wire.write_varint(buf, v)
    let encoded = buf.to_bytes()
    match @wire.read_varint(encoded, 0) {
      Some((got, end_pos)) => {
        assert_eq(got, v)
        assert_eq(end_pos, encoded.length())
      }
      None => abort("read_varint 往返失败")
    }
  }
}

///|
test "read_varint：负偏移、越界、截断与超长 varint 返回 None" {
  let one = Bytes::from_array([b'\x08'])
  assert_true(@wire.read_varint(one, -1) is None)
  assert_true(@wire.read_varint(one, -2147483648) is None)
  assert_true(@wire.read_varint(one, 1) is None)
  assert_true(@wire.read_varint(Bytes::from_array([]), 0) is None)
  assert_true(@wire.read_varint(Bytes::from_array([b'\x80']), 0) is None)
  assert_true(
    @wire.read_varint(Bytes::from_array([b'\xFF', b'\x80']), 0) is None,
  )
  let overlong = Bytes::from_array([
    b'\x80', b'\x80', b'\x80', b'\x80', b'\x80', b'\x80', b'\x80', b'\x80',
    b'\x80', b'\x80', b'\x01',
  ])
  assert_true(@wire.read_varint(overlong, 0) is None)
}

///|
test "next_field：四类合法 wire type 与严格游标推进" {
  let buf = Buffer()
  @wire.write_varint(buf, (1UL << 3) | 0UL)
  @wire.write_varint(buf, 300UL)
  @wire.write_varint(buf, (2UL << 3) | 1UL)
  for _ in 0..<8 {
    buf.write_byte(b'\x11')
  }
  @wire.write_varint(buf, (3UL << 3) | 2UL)
  @wire.write_varint(buf, 0UL)
  @wire.write_varint(buf, (4UL << 3) | 2UL)
  @wire.write_varint(buf, 3UL)
  buf.write_bytesview(b"abc"[:])
  @wire.write_varint(buf, (5UL << 3) | 5UL)
  for _ in 0..<4 {
    buf.write_byte(b'\x22')
  }
  let bytes = buf.to_bytes()
  let mut cursor = 0
  let expected_numbers = [1, 2, 3, 4, 5]
  let expected_types = [0, 1, 2, 2, 5]
  let mut idx = 0
  while cursor < bytes.length() {
    let (f, next) = match @wire.next_field(bytes, cursor, bytes.length()) {
      Ok(v) => v
      Err(e) => abort("next_field 意外失败: \{e}")
    }
    assert_eq(f.number, expected_numbers[idx])
    assert_eq(f.wire_type, expected_types[idx])
    assert_eq(f.tag_start, cursor)
    assert_true(f.tag_start < f.tag_end)
    assert_true(f.tag_end <= f.value_start)
    assert_true(f.value_start <= f.value_end)
    assert_eq(f.value_end, f.field_end)
    assert_eq(f.field_end, next)
    assert_true(cursor < next && next <= bytes.length())
    cursor = next
    idx += 1
  }
  assert_eq(idx, 5)
  assert_eq(cursor, bytes.length())
}

///|
test "next_field：负偏移、边界越界与嵌套 limit 越界拒绝" {
  let valid = Bytes::from_array([b'\x08', b'\x01'])
  assert_true(@wire.next_field(valid, -1, 2) is Err(_))
  assert_true(@wire.next_field(valid, -5, 1) is Err(_))
  assert_true(@wire.next_field(valid, 2, 2) is Err(_))
  assert_true(@wire.next_field(valid, 1, 0) is Err(_))
  assert_true(@wire.next_field(valid, 0, 3) is Err(_))
  assert_true(@wire.next_field(valid, 0, -1) is Err(_))
  let nested_trunc_tag = Bytes::from_array([b'\x88', b'\x01', b'\x00'])
  assert_true(@wire.next_field(nested_trunc_tag, 0, 1) is Err(_))
  let nested_trunc_val = Bytes::from_array([b'\x08', b'\x80', b'\x01'])
  assert_true(@wire.next_field(nested_trunc_val, 0, 2) is Err(_))
  let nested_trunc_len = Bytes::from_array([b'\x0A', b'\x80', b'\x00'])
  assert_true(@wire.next_field(nested_trunc_len, 0, 2) is Err(_))
}

///|
test "next_field：非法字段号 0、越界字段号与不支持的 wire type 拒绝" {
  assert_true(
    @wire.next_field(Bytes::from_array([b'\x00', b'\x01']), 0, 2) is Err(_),
  )
  assert_true(
    @wire.next_field(Bytes::from_array([b'\x02', b'\x00']), 0, 2) is Err(_),
  )
  assert_true(
    @wire.next_field(
      Bytes::from_array([
        b'\x01', b'\x00', b'\x00', b'\x00', b'\x00', b'\x00', b'\x00', b'\x00',
        b'\x00',
      ]),
      0,
      9,
    ) is Err(_),
  )
  assert_true(
    @wire.next_field(
      Bytes::from_array([b'\x05', b'\x00', b'\x00', b'\x00', b'\x00']),
      0,
      5,
    ) is Err(_),
  )
  let buf = Buffer()
  @wire.write_varint(buf, (1UL << 35) | 2UL)
  @wire.write_varint(buf, 0UL)
  let wrap_zero = buf.to_bytes()
  assert_true(@wire.next_field(wrap_zero, 0, wrap_zero.length()) is Err(_))
  let buf2 = Buffer()
  @wire.write_varint(buf2, (0x20000000UL << 3) | 0UL)
  @wire.write_varint(buf2, 1UL)
  let too_large = buf2.to_bytes()
  assert_true(@wire.next_field(too_large, 0, too_large.length()) is Err(_))
  assert_true(@wire.next_field(Bytes::from_array([b'\x0B']), 0, 1) is Err(_))
  assert_true(@wire.next_field(Bytes::from_array([b'\x0C']), 0, 1) is Err(_))
  assert_true(@wire.next_field(Bytes::from_array([b'\x0E']), 0, 1) is Err(_))
  assert_true(@wire.next_field(Bytes::from_array([b'\x0F']), 0, 1) is Err(_))
}

///|
test "next_field：各类截断负载与超大声明长度拒绝" {
  let trunc_f64 = Bytes::from_array([
    b'\x09', b'\x01', b'\x02', b'\x03', b'\x04', b'\x05', b'\x06', b'\x07',
  ])
  assert_true(@wire.next_field(trunc_f64, 0, trunc_f64.length()) is Err(_))
  let trunc_f32 = Bytes::from_array([b'\x0D', b'\x01', b'\x02', b'\x03'])
  assert_true(@wire.next_field(trunc_f32, 0, trunc_f32.length()) is Err(_))
  let trunc_ld = Bytes::from_array([b'\x0A', b'\x05', b'\x01', b'\x02'])
  assert_true(@wire.next_field(trunc_ld, 0, trunc_ld.length()) is Err(_))
  let buf = Buffer()
  @wire.write_varint(buf, (1UL << 3) | 2UL)
  @wire.write_varint(buf, 0xFFFFFFFFFFFFFFFFUL)
  let huge_ld = buf.to_bytes()
  assert_true(@wire.next_field(huge_ld, 0, huge_ld.length()) is Err(_))
}

///|
test "read_varint 与 next_field：覆盖全部 1..10 字节长度、逐长度截断与第 10 字节高位溢出" {
  for len in 1..<=10 {
    let raw : Array[Byte] = []
    for _ in 0..<(len - 1) {
      raw.push(b'\x81')
    }
    raw.push(b'\x01')
    let encoded = Bytes::from_array(raw)
    match @wire.read_varint(encoded, 0) {
      Some((_, end_pos)) => assert_eq(end_pos, len)
      None => abort("合法 \{len} 字节 varint 解析失败")
    }
    let msg_arr : Array[Byte] = [b'\x08']
    for b in raw {
      msg_arr.push(b)
    }
    let msg = Bytes::from_array(msg_arr)
    match @wire.next_field(msg, 0, msg.length()) {
      Ok((f, next)) => {
        assert_eq(f.number, 1)
        assert_eq(f.wire_type, 0)
        assert_eq(f.value_start, 1)
        assert_eq(f.value_end, 1 + len)
        assert_eq(next, msg.length())
      }
      Err(e) => abort("合法 \{len} 字节 varint 字段失败: \{e}")
    }
    if len > 1 {
      let trunc_arr : Array[Byte] = []
      for i in 0..<(len - 1) {
        trunc_arr.push(raw[i])
      }
      let trunc = Bytes::from_array(trunc_arr)
      assert_true(@wire.read_varint(trunc, 0) is None)
      let trunc_msg_arr : Array[Byte] = [b'\x08']
      for b in trunc_arr {
        trunc_msg_arr.push(b)
      }
      let trunc_msg = Bytes::from_array(trunc_msg_arr)
      assert_true(@wire.next_field(trunc_msg, 0, trunc_msg.length()) is Err(_))
    }
  }
  for bad_last in [b'\x02', b'\x03', b'\x7F', b'\x80', b'\xFF'] {
    let arr : Array[Byte] = [
      b'\x80', b'\x80', b'\x80', b'\x80', b'\x80', b'\x80', b'\x80', b'\x80',
      b'\x80', bad_last,
    ]
    let over = Bytes::from_array(arr)
    assert_true(@wire.read_varint(over, 0) is None)
    let msg_arr : Array[Byte] = [b'\x08']
    for b in arr {
      msg_arr.push(b)
    }
    let msg = Bytes::from_array(msg_arr)
    assert_true(@wire.next_field(msg, 0, msg.length()) is Err(_))
  }
}

///|
test "encode_length_delimited_frame：空与非空帧长度前缀一致" {
  for payload in [Bytes::from_array([]), b"hello"] {
    let buf = Buffer()
    @wire.encode_length_delimited_frame(buf, payload)
    let framed = buf.to_bytes()
    match @wire.read_varint(framed, 0) {
      Some((len, start)) => {
        assert_eq(len, payload.length().to_uint64())
        assert_eq(start + payload.length(), framed.length())
      }
      None => abort("frame 长度 varint 解码失败")
    }
  }
}
