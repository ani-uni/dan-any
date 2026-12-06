// wasm / wasm-gc 目标：不引入任何 import（标量 ABI 要求零导入）。
// elapsed_ms 在 WASM 上恒为 0，宿主按自己观测到的快照时间计算耗时。

///|
fn now_ms() -> UInt64 {
  0UL
}
