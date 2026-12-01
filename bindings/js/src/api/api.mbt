// dan-any JS 绑定（ABI v1）。ESM，Bytes ↔ Uint8Array 由 MoonBit JS 后端直接映射。
// 两类入口：
//   ① 底层：dan_any_js_process(Request二进制) → Response二进制（宿主自组 protobuf）
//   ② 语义：dan_any_detect/import/call_component —— 宿主传原始字节与提示，
//          内部构造 Request，返回 Response 二进制（宿主用 generated TS 解码）。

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

///| 构造 Request 并编码
fn encode_request(req : @abiv1.Request) -> Bytes {
  let r : Result[Bytes, Error] = try Ok(encode_request_raise(req)) catch { e => Err(e) }
  match r {
    Ok(b) => b
    Err(_) => Bytes::make(0, b'\x00')
  }
}

fn encode_request_raise(req : @abiv1.Request) -> Bytes raise {
  let buf : @buffer.Buffer = Buffer()
  req.write(buf)
  buf.to_bytes()
}

///| 语义 detect：输入原始字节 + 平台/文件后缀提示 → DetectResult 编码
#export_name("dan_any_detect")
pub fn dan_any_detect(
  input : Bytes,
  platform_hint : String?,
  codec_hint : @parserproto.Codec?,
) -> Bytes {
  let hint : @parserproto.SourceHint = {
    filename: None,
    url: None,
    content_type: None,
    content_encoding: None,
  }
  let req : @abiv1.Request = {
    op: @abiv1.OP_DETECT,
    batch: Bytes::make(0, b'\x00'),
    lifetime_ms: None,
    threshold: None,
    created_at_ms: None,
    input_bytes: input,
    detect_options: Some({
      source_hint: Some(hint),
      platform_hint,
      adapter_id: None,
      codec_hint,
      allow_slow: None,
    }),
    adapter_id: None,
    component_id: None,
    component_payload: Bytes::make(0, b'\x00'),
    input_selection: None,
    output_adapter_id: None,
    adapter_registrations: [],
  }
  @abi.handle_request(encode_request(req))
}

///| 语义 import：输入原始字节 + adapter_id（必填）→ ImportBatch 编码
#export_name("dan_any_import")
pub fn dan_any_import(
  input : Bytes,
  adapter_id : String,
  codec_hint : @parserproto.Codec?,
) -> Bytes {
  let hint : @parserproto.SourceHint = {
    filename: None,
    url: None,
    content_type: None,
    content_encoding: None,
  }
  let req : @abiv1.Request = {
    op: @abiv1.OP_PARSE_IMPORT,
    batch: Bytes::make(0, b'\x00'),
    lifetime_ms: None,
    threshold: None,
    created_at_ms: None,
    input_bytes: input,
    detect_options: Some({
      source_hint: Some(hint),
      platform_hint: None,
      adapter_id: None,
      codec_hint,
      allow_slow: None,
    }),
    adapter_id: Some(adapter_id),
    component_id: None,
    component_payload: Bytes::make(0, b'\x00'),
    input_selection: None,
    output_adapter_id: None,
    adapter_registrations: [],
  }
  @abi.handle_request(encode_request(req))
}

///| 语义组件调用：component_id + payload → 组件返回字节
#export_name("dan_any_call_component")
pub fn dan_any_call_component(component_id : String, payload : Bytes) -> Bytes {
  let req : @abiv1.Request = {
    op: @abiv1.OP_COMPONENT_CALL,
    batch: Bytes::make(0, b'\x00'),
    lifetime_ms: None,
    threshold: None,
    created_at_ms: None,
    input_bytes: Bytes::make(0, b'\x00'),
    detect_options: None,
    adapter_id: None,
    component_id: Some(component_id),
    component_payload: payload,
    input_selection: None,
    output_adapter_id: None,
    adapter_registrations: [],
  }
  @abi.handle_request(encode_request(req))
}

///| 注册组件调用器（宿主注入）：id → (payload) → 结果字节
#export_name("dan_any_register_component")
pub fn dan_any_register_component(id : String, handler : (Bytes) -> Bytes?) -> Unit {
  @abi.register_component(id, handler)
}
