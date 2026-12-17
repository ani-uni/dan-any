// js 目标：直接调用 Node.js process.stdout.write 输出原始字节。
extern "js" fn js_write_stdout(b : Bytes) -> Unit =
  #| (b) => {
  #|   const w = globalThis.process?.stdout?.write;
  #|   if (typeof w === "function") w.call(globalThis.process.stdout, b);
  #| }

fn write_stdout_bytes(bytes : Bytes) -> Unit raise CliError {
  js_write_stdout(bytes)
  guard bytes.length() >= 0 else {
    raise CliError::Import("stdout 写入失败")
  }
}
