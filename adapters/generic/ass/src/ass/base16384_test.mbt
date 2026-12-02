// base16384 编解码：v2 ASS raw 的默认 BaseType。

///|
test "base16384：已知向量 Example" {
  let encoded = encode_base16384(@utf8.encode("Example"))
  assert_eq(encoded, "彞吖菁穥㴀")
  assert_eq(decode_base16384(encoded).unwrap(), @utf8.encode("Example"))
}

///|
test "base16384：空输入往返" {
  let encoded = encode_base16384(Bytes::make(0, b'\x00'))
  assert_eq(encoded.length(), 1)
  assert_eq(decode_base16384(encoded).unwrap().length(), 0)
}

///|
test "base16384：任意字节往返" {
  let data = Bytes::from_array([0x00, 0x01, 0x7F, 0x80, 0xFF, 0x42, 0x43, 0x44, 0x45])
  let encoded = encode_base16384(data)
  assert_eq(decode_base16384(encoded).unwrap(), data)
}

///|
test "base16384：非法数据返回 None" {
  assert_eq(decode_base16384("A"), None)
  assert_eq(decode_base16384("abc"), None)
}
