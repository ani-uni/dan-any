// dan-any wasm-gc 绑定（ABI v1）：仅暴露最小 ABI surface。

///| ABI 版本
#export_name("dan_any_gc_abi_version")
pub fn dan_any_gc_abi_version() -> Int32 {
  @abi.ABI_VERSION
}

///| 底层 Request → Response
#export_name("dan_any_gc_process")
pub fn dan_any_gc_process(request : Bytes) -> Bytes {
  @abi.handle_request(request)
}

///| 注册组件调用器：id → (payload, seed, config) → 结果字节。
#export_name("dan_any_gc_register_component")
pub fn dan_any_gc_register_component(
  id : String,
  handler : (Bytes, UInt64, Bytes) -> Bytes?,
) -> Unit {
  @abi.register_component(id, handler)
}

///| 注册可分片组件：begin/step/abort。
#export_name("dan_any_gc_register_component_job")
pub fn dan_any_gc_register_component_job(
  id : String,
  begin : (Bytes, Bytes) -> Bytes,
  step : (Int32) -> Bytes,
  abort : () -> Unit,
) -> Unit {
  @abi.register_component_job(id, begin, step, abort)
}
