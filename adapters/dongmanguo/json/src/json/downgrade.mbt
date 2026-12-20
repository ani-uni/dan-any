// 本适配器的 native 降级入口：供 adapters/all 汇总到注册表，由降级插件按 platform 调用。
// 皮肤/特效/高级弹幕的 text 即用户文字。

///|
pub fn downgrade_native(
  input : @adapter_api.NativeDowngradeInput,
) -> @adapter_api.NativeDowngradeResult? {
  ignore(input.extensions)
  let text : String = try @utf8.decode(input.payload.clamped_view()) catch {
    _ => return None
  }
  if text.trim().is_empty() {
    return None
  }
  Some({
    blocks: [{ text, size_px: None, color_argb: None, opacity: None, bold: None }],
  })
}

///|
pub const DOWNGRADE_PLATFORM : String = DONGMANGUO_PLATFORM
