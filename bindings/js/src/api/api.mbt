// dan-any JS 绑定（ABI v1）：仅暴露最小 ABI surface。
// Bytes ↔ Uint8Array 由 MoonBit JS 后端直接映射。

///| ABI 版本
#export_name("dan_any_js_abi_version")
pub fn dan_any_js_abi_version() -> Int32 {
  @abi.ABI_VERSION
}

///| 底层 Request → Response
#export_name("dan_any_js_process")
pub fn dan_any_js_process(request : Bytes) -> Bytes {
  @abi.handle_request(request)
}

///| 注册组件调用器：id → (payload, seed, config) → 结果字节。payload 与 config 原样透传。
#export_name("dan_any_register_component")
pub fn dan_any_register_component(
  id : String,
  handler : (Bytes, UInt64, Bytes) -> Bytes?,
) -> Unit {
  @abi.register_component(id, handler)
}

///| 注册可分片组件：begin/step/abort。
///| begin 返回 u32_be(总单位数)，0 表示不可分片；step 返回内部帧（0=running, 1+payload=done, 2+error=utf8=error）。
#export_name("dan_any_register_component_job")
pub fn dan_any_register_component_job(
  id : String,
  begin : (Bytes, Bytes) -> Bytes,
  step : (Int32) -> Bytes,
  abort : () -> Unit,
) -> Unit {
  @abi.register_component_job(id, begin, step, abort)
}

///| 语义 SHA-256 content_digest：Danmaku bytes -> Digest bytes
#export_name("dan_any_semantic_digest")
pub fn dan_any_semantic_digest(danmaku_bytes : Bytes) -> Bytes {
  @digest.semantic_digest_bytes(danmaku_bytes)
}

///| 批量补齐 DanmakuBundle 每条记录的 content_digest：DanmakuBundle bytes -> DanmakuBundle bytes
#export_name("dan_any_fill_bundle_digests")
pub fn dan_any_fill_bundle_digests(bundle_bytes : Bytes) -> Bytes {
  @digest.fill_bundle_digests_bytes(bundle_bytes)
}
