// 本适配器的 native 降级入口：委托 bili 平台共享实现（含 bili.command 卡片分支）。

///|
pub fn downgrade_native(
  input : @adapter_api.NativeDowngradeInput,
) -> @adapter_api.NativeDowngradeResult? {
  @sem.downgrade_native(input)
}

///|
pub const DOWNGRADE_PLATFORM : String = @sem.BILI_PLATFORM
