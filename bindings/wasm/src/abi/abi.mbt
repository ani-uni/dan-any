// dan-any v3 WASM 线性内存 ABI PoC（计划 §7）。
// 目标：验证 分配→写入→执行→读取→释放 的完整生命周期。
// 全部导出签名使用标量（Int32/Unit）；错误以负数状态码返回，不跨 ABI 抛异常；
// 不暴露 MoonBit Struct 内存布局。批量传输方式在 ABI 冻结前再评估（当前逐字节，
// 仅验证生命周期语义正确性）。

///|
/// ABI 版本
const ABI_VERSION : Int32 = 1

///|
/// 错误码（对应计划 §6.2 的结构化错误，ABI 层为负数状态码）
const ERR_DECODE : Int32 = -1

///|
/// 模块内输入缓冲：宿主经 alloc + input_write_byte 填充
let input_buf : Ref[FixedArray[Byte]] = Ref(FixedArray::make(0, b'\x00'))

///|
/// 模块内输出缓冲：process 的执行结果
let output_buf : Ref[Bytes] = Ref(Bytes::make(0, b'\x00'))

///|
#export_name("dan_any_abi_version")
pub fn dan_any_abi_version() -> Int32 {
  ABI_VERSION
}

///|
/// 分配：确保输入缓冲可容纳 len 字节，返回实际容量
#export_name("dan_any_alloc")
pub fn dan_any_alloc(len : Int32) -> Int32 {
  input_buf.val = FixedArray::make(len, b'\x00')
  len
}

///|
/// 写入：宿主向输入缓冲 offset 处写一个字节（0-255）
#export_name("dan_any_input_write_byte")
pub fn dan_any_input_write_byte(offset : Int32, byte : Int32) -> Unit {
  input_buf.val[offset] = byte.to_byte()
}

///| 执行：解码输入 TestRecord → 原样重编码 → 结果存入输出缓冲。

///|
/// 返回 0 表示成功；负数为结构化错误码。
#export_name("dan_any_process")
pub fn dan_any_process(input_len : Int32) -> Int32 {
  let bytes = Bytes::from_fixedarray(input_buf.val, len=input_len)
  try {
    let msg = @poc.TestRecord::read(@lib.BytesReader::from_bytes(bytes))
    let buf : @buffer.Buffer = Buffer()
    msg.write(buf)
    output_buf.val = buf.to_bytes()
    0
  } catch {
    _ => ERR_DECODE
  }
}

///|
/// 读取：输出结果的字节长度
#export_name("dan_any_result_len")
pub fn dan_any_result_len() -> Int32 {
  output_buf.val.length()
}

///|
/// 读取：输出结果 offset 处的字节（0-255），越界返回 -1
#export_name("dan_any_result_read_byte")
pub fn dan_any_result_read_byte(offset : Int32) -> Int32 {
  match output_buf.val.get(offset) {
    Some(b) => b.to_int()
    None => -1
  }
}

///|
/// 释放：清空输入与输出缓冲；释放后宿主不得再读取任何结果
#export_name("dan_any_release")
pub fn dan_any_release() -> Unit {
  input_buf.val = FixedArray::make(0, b'\x00')
  output_buf.val = Bytes::make(0, b'\x00')
}
