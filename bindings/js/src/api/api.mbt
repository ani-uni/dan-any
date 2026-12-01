// dan-any JS 绑定（计划 §7）：ESM 导出，Bytes ↔ Uint8Array 由 MoonBit JS 后端直接映射。
// 输入 Request 二进制，输出 Response 二进制；业务状态在 Response.status。

///| ABI 版本（与 dan_any.abi.v1 协议同步演进）
#export_name("dan_any_js_abi_version")
pub fn dan_any_js_abi_version() -> Int32 {
  @abi.ABI_VERSION
}

///| 处理 Request（Uint8Array）→ Response（Uint8Array）。
///| 任何输入都返回可解码的 Response；仅极端编码失败返回空 Uint8Array。
#export_name("dan_any_js_process")
pub fn dan_any_js_process(request : Bytes) -> Bytes {
  @abi.handle_request(request)
}
