// wasm/wasm-gc 目标：宿主文件系统暴露 /dev/stdout 时按原始字节写出，
// 否则降级为 UTF-8 解码文本（不保留二进制，但保证四目标可编译可运行）。
fn write_stdout_bytes(bytes : Bytes) -> Unit raise CliError {
  let written : Result[Unit, Error] = try Ok(@fs.write_bytes_to_file("/dev/stdout", bytes)) catch {
    e => Err(e)
  }
  match written {
    Ok(_) => ()
    Err(_) => {
      println(@utf8.decode_lossy(bytes))
      if bytes.length() < 0 {
        raise CliError::Import("unreachable")
      }
    }
  }
}
