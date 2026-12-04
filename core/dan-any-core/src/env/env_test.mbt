///|
test "env：字节和字符串读写、覆盖与清理" {
  clear_env()
  set_env("BIN", b"abc")
  assert_eq(get_env("BIN"), Some(b"abc"))
  set_env_string("TZ", "Asia/Shanghai")
  assert_eq(get_env_string("TZ"), Some("Asia/Shanghai"))
  set_env_string("TZ", "UTC")
  assert_eq(get_env_string("TZ"), Some("UTC"))
  assert_eq(get_env_string("MISSING"), None)
  clear_env()
  assert_eq(get_env("BIN"), None)
}
