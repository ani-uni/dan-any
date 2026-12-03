fn parallel_import_dispatch(opts : Map[String, String]) -> Unit raise CliError {
  ignore(opts)
  raise CliError::Usage("parallel-import 在 wasm-gc 目标不可用（需要 native 多进程）")
}
