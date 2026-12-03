// stream-import 在 wasm-gc 的降级：moonbitlang/x/fs 不支持 wasm-gc，
// 由宿主把输入预先以字节注入。这里给出明确错误，而不是静默失败。

///| wasm-gc：无 @fs.create，流式输出不可用，明确报错。


fn run_stream_import(
  session : @stream.StreamSession,
  path : String,
  chunk_size : Int,
  registry : @adapter_api.Registry,
  idp : &@identity.RecordIdProvider,
  out_path : String?,
) -> Unit raise CliError {
  ignore(session); ignore(path); ignore(chunk_size); ignore(registry); ignore(idp); ignore(out_path)
  raise CliError::Format("stream-import 在 wasm-gc 目标不可用")
}
