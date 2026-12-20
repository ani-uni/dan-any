// 本适配器的 native 降级入口：供 adapters/all 汇总到注册表，由降级插件按 platform 调用。

///|
pub fn downgrade_native(
  input : @adapter_api.NativeDowngradeInput,
) -> @adapter_api.NativeDowngradeResult? {
  @bilisem.downgrade_native(input)
}

///|
pub const DOWNGRADE_PLATFORM : String = @bilisem.BILI_PLATFORM
