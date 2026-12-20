// 本适配器的 native 降级入口：供 adapters/all 汇总到注册表，由降级插件按 platform 调用。
// 特效弹幕（specialEffectType 1/2/3）的正文即用户文字。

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
pub const DOWNGRADE_PLATFORM : String = @sem.IQIYI_PLATFORM
