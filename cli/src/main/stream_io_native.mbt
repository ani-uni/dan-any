// stream-import 的分块读：native/js/wasm（moonbitlang/x/fs 支持的目标）。
// 使用同步 File API 逐块读取，输入文件不会一次性整体载入内存。

///| 增量写盘输出（native/js/wasm）：按块拉取帧流，避免整块驻留。
///| 已知限制：x/fs 无同步 rename，直接写目标文件；中途 I/O 失败会留下部分内容。


///| native/js/wasm：完整流式导入（边读边写，双向限内存）。
fn run_stream_import(
  session : @stream.StreamSession,
  path : String,
  chunk_size : Int,
  registry : @adapter_api.Registry,
  idp : &@identity.RecordIdProvider,
  out_path : String?,
) -> Unit raise CliError {
  let file = try @fs.open(path, mode=@fs.Mode::ReadOnly) catch {
    _ => raise CliError::Format("无法读取文件: \{path}")
  }
  defer file.close()
  let out : @fs.File? = match out_path {
    Some(p) if p != "-" =>
      Some(try @fs.create(p) catch { _ => raise CliError::Format("无法写文件: \{p}") })
    _ => None
  }
  defer {
    match out {
      Some(f) => f.close()
      None => ()
    }
  }
  // 设置输出汇：finish 期间逐块写盘，避免帧缓冲随输出大小线性增长。
  match out {
    Some(f) =>
      session.set_output_sink((bytes) => {
        let wr : Result[Unit, Unit] = try { f.write(bytes[:]); Ok(()) } catch { _ => Err(()) }
        ignore(wr)
      })
    None => ()
  }
  let buffer : FixedArray[Byte] = FixedArray::make(chunk_size, 0)
  while true {
    let n = try file.read_into(buffer.mut_view()) catch {
      _ => raise CliError::Format("读取文件失败: \{path}")
    }
    if n == 0 { break }
    session.push(buffer.unsafe_reinterpret_as_bytes()[:n].to_owned())
    match out {
      Some(f) =>
        while session.has_output() {
          let part = session.pull(65536)
          if part.length() == 0 { break }
          try f.write(part[:]) catch { _ => raise CliError::Format("写文件失败") }
        }
      None => ()
    }
  }
  session.finish(registry, idp)
  match session.take_error() {
    Some(e) => raise CliError::Import(e)
    None => ()
  }
  match out {
    Some(f) =>
      while session.has_output() {
        let part = session.pull(65536)
        if part.length() == 0 { break }
        try f.write(part[:]) catch { _ => raise CliError::Format("写文件失败") }
      }
    None =>
      // stdout：增量 hex 输出，避免 pull(0) 一次性驻留 + 整块 hex 字符串。
      while session.has_output() {
        let part = session.pull(8192)
        if part.length() == 0 { break }
        println(@crypto.bytes_to_hex_string(part))
      }
  }
}
