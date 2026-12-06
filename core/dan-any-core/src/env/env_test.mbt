///|
test "env：字节和字符串读写、覆盖与清理" {
  @env.clear_env()
  @env.set_env("BIN", b"abc")
  assert_eq(@env.get_env("BIN"), Some(b"abc"))
  @env.set_env_string("TZ", "Asia/Shanghai")
  assert_eq(@env.get_env_string("TZ"), Some("Asia/Shanghai"))
  @env.set_env_string("TZ", "UTC")
  assert_eq(@env.get_env_string("TZ"), Some("UTC"))
  assert_eq(@env.get_env_string("MISSING"), None)
  @env.clear_env()
  assert_eq(@env.get_env("BIN"), None)
}
