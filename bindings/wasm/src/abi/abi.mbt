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
  if len > input_buf.val.length() {
    input_buf.val = FixedArray::make(len, b'\x00')
  }
  len
}

///| 写入输入缓冲：offset 处写一个字节（0-255）；越界忽略
#export_name("dan_any_input_write_byte")
pub fn dan_any_input_write_byte(offset : Int32, byte : Int32) -> Unit {
  if offset >= 0 && offset < input_buf.val.length() {
    input_buf.val[offset] = byte.to_byte()
  }
}

fn write_u32_unchecked(buf : FixedArray[Byte], off : Int32, word : Int32) -> Unit {
  buf[off] = (word & 0xFF).to_byte()
  buf[off + 1] = ((word >> 8) & 0xFF).to_byte()
  buf[off + 2] = ((word >> 16) & 0xFF).to_byte()
  buf[off + 3] = ((word >> 24) & 0xFF).to_byte()
}

///| 批量写入输入缓冲：offset 处写 4 字节小端整数；越界忽略
#export_name("dan_any_input_write_u32")
pub fn dan_any_input_write_u32(offset : Int32, word : Int32) -> Unit {
  let buf = input_buf.val
  if offset >= 0 && buf.length() >= 4 && offset <= buf.length() - 4 {
    write_u32_unchecked(buf, offset, word)
  }
}

///| 批量写入输入缓冲：offset 处写 32 字节（8 个小端 u32）；越界忽略
#export_name("dan_any_input_write_u32x8")
pub fn dan_any_input_write_u32x8(
  offset : Int32,
  w0 : Int32,
  w1 : Int32,
  w2 : Int32,
  w3 : Int32,
  w4 : Int32,
  w5 : Int32,
  w6 : Int32,
  w7 : Int32,
) -> Unit {
  let buf = input_buf.val
  if offset >= 0 && buf.length() >= 32 && offset <= buf.length() - 32 {
    write_u32_unchecked(buf, offset, w0)
    write_u32_unchecked(buf, offset + 4, w1)
    write_u32_unchecked(buf, offset + 8, w2)
    write_u32_unchecked(buf, offset + 12, w3)
    write_u32_unchecked(buf, offset + 16, w4)
    write_u32_unchecked(buf, offset + 20, w5)
    write_u32_unchecked(buf, offset + 24, w6)
    write_u32_unchecked(buf, offset + 28, w7)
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

///| 批量读取：输出结果 offset 处的 4 字节小端整数；越界返回 0
#export_name("dan_any_result_read_u32")
pub fn dan_any_result_read_u32(offset : Int32) -> Int32 {
  let b = output_buf.val
  if offset >= 0 && b.length() >= 4 && offset <= b.length() - 4 {
    b[offset].to_int() |
    (b[offset + 1].to_int() << 8) |
    (b[offset + 2].to_int() << 16) |
    (b[offset + 3].to_int() << 24)
  } else {
    0
  }
}

///| 释放：清空输入与输出缓冲；释放后宿主不得再读取结果
#export_name("dan_any_release")
pub fn dan_any_release() -> Unit {
  input_buf.val = FixedArray::make(0, b'\x00')
  output_buf.val = Bytes::make(0, b'\x00')
}
