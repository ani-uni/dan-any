// dan-any WASM 线性内存 ABI v1（计划 §7）。
//
// 生命周期：dan_any_alloc → dan_any_input_write_byte* → dan_any_process
//          → dan_any_result_len / dan_any_result_read_byte* → dan_any_release。
// 输入/输出均为 dan_any.abi.v1.Request / Response 的二进制编码（见 proto）。
// 不使用指针暴露内部缓冲区：逐字节访问在所有宿主（浏览器/Wasmtime/Node）可用，
// 且不存在「扩容后旧视图失效」问题；批量指针 ABI 如需性能优化在 v2 评估。
// 错误不跨 ABI 抛异常：传输状态以返回值表示，业务状态在 Response.status。

///| 传输失败（模块内部异常；业务错误在 Response.status）
const ERR_TRANSPORT : Int32 = -1

///| PoC 解码失败（P0 跨语言互验）
const ERR_DECODE : Int32 = -1

///| 模块内输入缓冲：宿主经 alloc + input_write_byte 填充
let input_buf : Ref[FixedArray[Byte]] = Ref(FixedArray::make(0, b'\x00'))

///| 模块内输出缓冲：process 的 Response 编码
let output_buf : Ref[Bytes] = Ref(Bytes::make(0, b'\x00'))

///| ABI 版本（与 dan_any.abi.v1 协议同步演进）
#export_name("dan_any_abi_version")
pub fn dan_any_abi_version() -> Int32 {
  @abidispatch.ABI_VERSION
}

///| 分配输入缓冲：len 字节；返回容量（失败返回 0）
#export_name("dan_any_alloc")
pub fn dan_any_alloc(len : Int32) -> Int32 {
  if len < 0 {
    return 0
  }
  input_buf.val = FixedArray::make(len, b'\x00')
  len
}

///| 写入输入缓冲：offset 处写一个字节（0-255）；越界忽略
#export_name("dan_any_input_write_byte")
pub fn dan_any_input_write_byte(offset : Int32, byte : Int32) -> Unit {
  if offset >= 0 && offset < input_buf.val.length() {
    input_buf.val[offset] = byte.to_byte()
  }
}

///| 执行：input_len 字节的 Request → Response 写入输出缓冲。
///| 返回 0 表示传输成功（业务状态见 Response.status）；-1 为传输失败。
#export_name("dan_any_process")
pub fn dan_any_process(input_len : Int32) -> Int32 {
  if input_len < 0 || input_len > input_buf.val.length() {
    return ERR_TRANSPORT
  }
  let input = Bytes::from_array(input_buf.val[:input_len])
  // 空 Response 是合法编码（全默认字段不编码），不能视为传输失败
  output_buf.val = @abidispatch.handle_request(input)
  0
}

///| PoC 兼容入口：原始 dan_any.v3.poc.TestRecord → 解码 → 重编码。
///| 仅用于 P0 跨语言互验（TestRecord 的未知枚举/未知字段/oneof 边界），
///| 不参与 ABI v1 Request/Response 协议。
#export_name("dan_any_poc_process")
pub fn dan_any_poc_process(input_len : Int32) -> Int32 {
  if input_len < 0 || input_len > input_buf.val.length() {
    return ERR_TRANSPORT
  }
  let bytes = Bytes::from_array(input_buf.val[:input_len])
  let msg : @poc.TestRecord = try {
    @poc.TestRecord::read(@lib.BytesReader::from_bytes(bytes))
  } catch {
    _ => return ERR_DECODE
  }
  let buf : @buffer.Buffer = Buffer()
  let w : Result[Unit, Error] = try Ok(msg.write(buf)) catch { e => Err(e) }
  match w {
    Err(_) => return ERR_DECODE
    Ok(_) => ()
  }
  output_buf.val = buf.to_bytes()
  0
}

///| 读取：输出结果的字节长度
#export_name("dan_any_result_len")
pub fn dan_any_result_len() -> Int32 {
  output_buf.val.length()
}

///| 读取：输出结果 offset 处的字节（0-255）；越界返回 -1
#export_name("dan_any_result_read_byte")
pub fn dan_any_result_read_byte(offset : Int32) -> Int32 {
  match output_buf.val.get(offset) {
    Some(b) => b.to_int()
    None => -1
  }
}

///| 释放：清空输入与输出缓冲；释放后宿主不得再读取结果
#export_name("dan_any_release")
pub fn dan_any_release() -> Unit {
  input_buf.val = FixedArray::make(0, b'\x00')
  output_buf.val = Bytes::make(0, b'\x00')
}
