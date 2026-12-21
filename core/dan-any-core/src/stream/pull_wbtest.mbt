///|
test "pull 预算：输出保序、不重不漏、队首读取后继续追加" {
  for budget in [-1, 0, 1, 2, 3, 7, 2147483647] {
    let s = StreamSession::new(StreamConfig::default("test"))
    s.append_frames(b"abc")
    s.append_frames(b"")
    s.append_frames(b"defgh")
    assert_eq(s.pull(1), b"a")
    s.append_frames(b"ij")
    let out : Buffer = Buffer()
    for _ in 0..<9 {
      if !s.has_output() { break }
      let part = s.pull(budget)
      assert_true(part.length() > 0)
      assert_true(budget <= 0 || part.length() <= budget)
      out.write_bytesview(part[:])
    }
    assert_eq(out.to_bytes(), b"bcdefghij")
    assert_false(s.has_output())
    assert_eq(s.pull(budget), b"")
  }
}
