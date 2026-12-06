// native / js 目标：用宿主时钟记录运行耗时。

///|
fn now_ms() -> UInt64 {
  @env.now()
}
