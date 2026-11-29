// sem 包单元测试（反向转换器辅助）

///|
test "hex 编解码往返与容错" {
  let b = @utf8.encode("dan-any 内嵌测试")
  let h = @sem.hex_encode(b)
  assert_eq(h.length(), b.length() * 2)
  assert_eq(@sem.hex_decode(h), Some(b))
  assert_true(@sem.hex_decode("ZZ") is None)
  assert_true(@sem.hex_decode("abc") is None) // 奇数长度
  assert_eq(@sem.hex_decode(""), Some(@utf8.encode("")))
  assert_eq(@sem.hex_encode(@utf8.encode("")), "")
}

///|
test "BiliEmbedMode 枚举构造" {
  let m : @sem.BiliEmbedMode = @sem.BiliEmbedMode::Embed
  let l : @sem.BiliEmbedMode = @sem.BiliEmbedMode::Lossy
  assert_true(m is @sem.BiliEmbedMode::Embed)
  assert_true(l is @sem.BiliEmbedMode::Lossy)
}
