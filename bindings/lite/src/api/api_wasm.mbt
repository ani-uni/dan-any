// Standalone Lite WASM foreign-library exports (zero protobuf, zero Full core).

///|
let lite_input_buf : Ref[FixedArray[Byte]] = Ref(FixedArray::make(0, b'\x00'))

///|
let lite_output_buf : Ref[Bytes] = Ref(Bytes::make(0, b'\x00'))

///|
#export_name("lite_abi_version")
pub fn lite_abi_version() -> Int32 {
  @liteabi.LITE_ABI_VERSION
}

///|
#export_name("lite_alloc")
pub fn lite_alloc(len : Int32) -> Int32 {
  if len < 0 {
    return 0
  }
  if len > lite_input_buf.val.length() {
    lite_input_buf.val = FixedArray::make(len, b'\x00')
  }
  len
}

///|
#export_name("lite_write_byte")
pub fn lite_write_byte(offset : Int32, byte : Int32) -> Unit {
  if offset >= 0 && offset < lite_input_buf.val.length() {
    lite_input_buf.val[offset] = byte.to_byte()
  }
}

///|
fn write_u32_unchecked(
  buf : FixedArray[Byte],
  off : Int32,
  word : Int32,
) -> Unit {
  buf[off] = (word & 0xFF).to_byte()
  buf[off + 1] = ((word >> 8) & 0xFF).to_byte()
  buf[off + 2] = ((word >> 16) & 0xFF).to_byte()
  buf[off + 3] = ((word >> 24) & 0xFF).to_byte()
}

///|
#export_name("lite_write_u32")
pub fn lite_write_u32(offset : Int32, word : Int32) -> Unit {
  let buf = lite_input_buf.val
  if offset >= 0 && buf.length() >= 4 && offset <= buf.length() - 4 {
    write_u32_unchecked(buf, offset, word)
  }
}

///|
#export_name("lite_write_u32x8")
pub fn lite_write_u32x8(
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
  let buf = lite_input_buf.val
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

///|
#export_name("lite_process")
pub fn lite_process(op : Int32, len : Int32) -> Int32 {
  if len < 0 || len > lite_input_buf.val.length() {
    lite_output_buf.val = @utf8.encode("invalid lite input length")
    return -1
  }
  let frame = Bytes::from_array(lite_input_buf.val[:len])
  match @liteabi.handle_lite_op(op, frame) {
    Ok(out) => {
      lite_output_buf.val = out
      0
    }
    Err(msg) => {
      lite_output_buf.val = @utf8.encode(msg)
      1
    }
  }
}

///|
#export_name("lite_out_len")
pub fn lite_out_len() -> Int32 {
  lite_output_buf.val.length()
}

///|
#export_name("lite_read_byte")
pub fn lite_read_byte(offset : Int32) -> Int32 {
  match lite_output_buf.val.get(offset) {
    Some(b) => b.to_int()
    None => -1
  }
}

///|
#export_name("lite_read_u32")
pub fn lite_read_u32(offset : Int32) -> Int32 {
  let b = lite_output_buf.val
  if offset >= 0 && b.length() >= 4 && offset <= b.length() - 4 {
    b[offset].to_int() |
    (b[offset + 1].to_int() << 8) |
    (b[offset + 2].to_int() << 16) |
    (b[offset + 3].to_int() << 24)
  } else {
    0
  }
}

///|
#export_name("lite_release")
pub fn lite_release() -> Unit {
  if lite_input_buf.val.length() > 8 * 1024 * 1024 {
    lite_input_buf.val = FixedArray::make(0, b'\x00')
  }
  lite_output_buf.val = Bytes::make(0, b'\x00')
}
