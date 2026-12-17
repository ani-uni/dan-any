// 原生目标 stdout 走 /dev/stdout 以保留原始字节（含 NUL / 非 UTF-8）。
fn write_stdout_bytes(bytes : Bytes) -> Unit raise CliError {
  try @fs.write_bytes_to_file("/dev/stdout", bytes) catch {
    _ => raise CliError::Import("stdout 写入失败")
  }
}
