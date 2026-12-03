fn parallel_import_dispatch(opts : Map[String, String]) -> Unit raise CliError {
  let adapter = match opts.get("adapter") {
    Some(a) => a
    None => raise CliError::Usage("parallel-import 需要 --adapter")
  }
  let chunk = match opts.get("chunk") {
    Some(s) => match parse_positive_int(s) {
      Some(n) => n
      None => raise CliError::Usage("chunk 必须为正整数")
    }
    None => 65536
  }
  // 位置参数从 env.args() 手工取（clap 的 positional 由 run 处理，这里重新解析）。
  let args = @env.args()
  let pairs : Array[(String, String)] = []
  let mut i = 2
  while i + 1 < args.length() {
    if args[i] == "-a" || args[i] == "--adapter" || args[i] == "--chunk" {
      i += 2
    } else if args[i] == "--" {
      i += 1
    } else if args[i] == "--progress" || args[i] == "-r" {
      i += 1
    } else {
      pairs.push((args[i], args[i + 1]))
      i += 2
    }
  }
  if pairs.length() == 0 {
    raise CliError::Usage("parallel-import 需要成对的 <输出> <输入>")
  }
  let progress = opts.get("progress") == Some("1")
  @async.run_async_main(async fn() { parallel_import_native(adapter, pairs, chunk, progress) })
}
