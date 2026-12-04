// dan-any v3 CLI：detect / import / export / convert。
// 静态链接全部内置 adapter；复用 core/parser 的三模式解析。

const EXIT_USAGE : Int32 = 2
const EXIT_FORMAT : Int32 = 3
const EXIT_IMPORT : Int32 = 4

///| CLI 结构化错误
pub(all) suberror CliError {
  Usage(String)
  Format(String)
  Import(String)
}

///| 全部内置 adapter 注册表（静态链接 adapters/all 模块）
fn make_registry() -> @adapter_api.Registry {
  @all.make_registry()
}

///| codec 枚举 → 名称（detect JSON）
fn codec_name(c : @parser.Codec) -> String {
  match c {
    @parser.CODEC_GZIP => "gzip"
    @parser.CODEC_ZLIB => "zlib"
    @parser.CODEC_DEFLATE => "deflate"
    @parser.CODEC_BROTLI => "brotli"
    @parser.CODEC_NONE => "none"
    _ => "unknown"
  }
}

///| 名称 → codec 枚举
fn codec_from_name(s : String?) -> @parser.Codec {
  match s {
    Some("gzip") => @parser.CODEC_GZIP
    Some("zlib") => @parser.CODEC_ZLIB
    Some("deflate") => @parser.CODEC_DEFLATE
    Some("brotli") => @parser.CODEC_BROTLI
    Some("none") => @parser.CODEC_NONE
    _ => @parser.CODEC_UNKNOWN
  }
}

///| 构造 DetectOptions
fn options_of(opts : Map[String, String], path : String) -> @parser.DetectOptions {
  let hint : @parser.SourceHint = {
    filename: Some(path),
    url: None,
    content_type: None,
    content_encoding: None,
  }
  {
    source_hint: Some(hint),
    platform_hint: opts.get("platform"),
    adapter_id: opts.get("adapter"),
    codec_hint: Some(codec_from_name(opts.get("codec"))),
    allow_slow: Some(opts.get("slow") == Some("true")),
  }
}

///| DetectResult → JSON 文本（人读）
fn detect_json(result : @parser.DetectResult) -> String {
  let parts = []
  for c in result.candidates {
    parts.push(
      "{\"adapter_id\":\"\{c.adapter_id}\",\"format\":\"\{c.format}\",\"platform\":\"\{c.platform}\",\"confidence\":\{c.confidence},\"evidence\":\"\{c.evidence}\"}",
    )
  }
  let err = match result.error {
    Some(e) => ",\"error\":\"\{e}\""
    None => ""
  }
  "{\"codec\":\"\{codec_name(result.codec)}\",\"original_size\":\{result.original_size},\"normalized_size\":\{result.normalized_size},\"candidates\":[\{parts.join(",")}]\{err}}"
}

///| 写输出（文件 path；stdout 时输出 hex）
fn write_output(path : String?, bytes : Bytes) -> Unit raise CliError {
  match path {
    Some(p) =>
      if p != "-" {
        try @fs.write_bytes_to_file(p, bytes) catch {
          _ => raise CliError::Format("无法写文件: \{p}")
        }
        return
      }
    None => ()
  }
  println(@crypto.bytes_to_hex_string(bytes))
}

///| parse_for 的错误归一
fn parse_for_safe(
  bytes : Bytes,
  adapter_id : String,
  options : @parser.DetectOptions,
) -> @parser.ParsedInput raise CliError {
  let r : Result[@parser.ParsedInput, String] = @core_parser.parse_for(
    bytes,
    adapter_id,
    make_registry(),
    options,
  )
  match r {
    Ok(p) => p
    Err(e) => raise CliError::Format(e)
  }
}

///| import_parsed 的错误归一
fn import_parsed_safe(parsed : @parser.ParsedInput) -> @v3.ImportBatch raise CliError {
  let r : Result[@v3.ImportBatch, String] = try @core_parser.import_parsed(
    parsed,
    make_registry(),
    @identity.DeterministicRecordIdProvider::new(@env.now().reinterpret_as_int64()),
  ) catch {
    e => Err(e.to_string())
  }
  match r {
    Ok(b) => b
    Err(e) => raise CliError::Import(e)
  }
}

///| 解析十进制正整数；失败返回 None
fn parse_positive_int(s : String) -> Int? {
  let len = s.length()
  if len == 0 {
    return None
  }
  let mut v = 0
  for i = 0; i < len; i = i + 1 {
    match s.get_char(i) {
      Some(c) if c >= '0' && c <= '9' => v = v * 10 + (c.to_int() - 48)
      _ => return None
    }
  }
  if v > 0 { Some(v) } else { None }
}

///| stream-import：逐块读取输入文件，喂给流式会话后输出帧流
fn stream_import(opts : Map[String, String], path : String) -> Unit raise CliError {
  let adapter_id = match opts.get("adapter") {
    Some(a) => a
    None => raise CliError::Usage("stream-import 需要 --adapter ADAPTER")
  }
  let chunk_size = match opts.get("chunk") {
    Some(s) => match parse_positive_int(s) {
      Some(n) => n
      None => raise CliError::Usage("分块大小必须为正整数")
    }
    None => 65536
  }
  let file_size = progress_file_size(path)
  let cfg : @stream.StreamConfig = {
    ..@stream.StreamConfig::default(adapter_id),
    chunk_size,
    source_hint_filename: Some(path),
    disable_stream_dedupe: true,
    total_bytes: if opts.get("progress") == Some("1") { file_size } else { 0L },
  }
  // SQLite 载体特化：文件直读 RangeSource（DB 不进入内存），逐行吐帧。
  if adapter_id == "dan_any.adapter.animeko-sqlite" {
    match try_sqlite_direct(opts.get("o"), path) {
      Some(_) => return
      None => ()
    }
  }
  let registry = make_registry()
  let idp = @identity.DeterministicRecordIdProvider::new(@env.now().reinterpret_as_int64())
  let session = @stream.StreamSession::new_with_context(cfg, registry, idp)
  if opts.get("progress") == Some("1") {
    install_progress_bar(session, file_size)
  }
  run_stream_import(session, path, chunk_size, registry, idp, opts.get("o"))
}

///| 内置命令定义（clap 子命令：detect/import/export/convert）
fn parser() -> @clap.Parser {
  @clap.Parser::new(subcmds={
    "detect": @clap.SubCommand::new(
      args={
        "platform": @clap.Arg::named(short='p', help="平台提示"),
        "adapter": @clap.Arg::named(short='a', help="adapter id"),
        "codec": @clap.Arg::named(short='c', help="gzip|zlib|deflate|brotli|none"),
        "slow": @clap.Arg::flag(short='s', help="允许慢速全量检测"),
        "file": @clap.Arg::positional(nargs=@clap.Nargs::Fixed(1), help="输入文件"),
      },
      help="按文件识别格式",
    ),
    "import": @clap.SubCommand::new(
      args={
        "platform": @clap.Arg::named(short='p', help="平台提示"),
        "adapter": @clap.Arg::named(short='a', help="输入 adapter id（缺省 auto）"),
        "codec": @clap.Arg::named(short='c', help="gzip|zlib|deflate|brotli|none"),
        "output": @clap.Arg::named(short='o', help="输出文件（缺省 stdout）"),
        "file": @clap.Arg::positional(nargs=@clap.Nargs::Fixed(1), help="输入文件"),
      },
      help="导入为 ImportBatch",
    ),
    "export": @clap.SubCommand::new(
      args={
        "adapter": @clap.Arg::named(short='a', help="输出 adapter id（缺省 auto）"),
        "output": @clap.Arg::named(short='o', help="输出文件（缺省 stdout）"),
        "progress": @clap.Arg::flag(help="显示按记录数的进度"),
        "file": @clap.Arg::positional(nargs=@clap.Nargs::Fixed(1), help="ImportBatch 文件"),
      },
      help="导出目标格式",
    ),
    "convert": @clap.SubCommand::new(
      args={
        "to": @clap.Arg::named(short='t', help="输出 adapter id（必填）"),
        "from": @clap.Arg::named(short='f', help="auto|platform:<p>|group:id1,id2|ID"),
        "platform": @clap.Arg::named(short='p', help="平台提示"),
        "codec": @clap.Arg::named(short='c', help="gzip|zlib|deflate|brotli|none"),
        "output": @clap.Arg::named(short='o', help="输出文件（缺省 stdout）"),
        "file": @clap.Arg::positional(nargs=@clap.Nargs::Fixed(1), help="输入文件"),
      },
      help="文件直接转换为目标格式",
    ),
    "stream-import": @clap.SubCommand::new(
      args={
        "adapter": @clap.Arg::named(short='a', nargs=@clap.Nargs::One, help="输入 adapter id（必填）"),
        "output": @clap.Arg::named(short='o', help="输出文件（缺省 stdout）"),
        // -c 已被 codec 占用，这里用 --chunk 指定分块大小
        "chunk": @clap.Arg::named(help="分块大小（字节，缺省 65536）"),
        "progress": @clap.Arg::flag(help="显示输入字节进度条"),
        "file": @clap.Arg::positional(nargs=@clap.Nargs::Fixed(1), help="输入文件"),
      },
      help="分块流式导入为帧流",
    ),
    "parallel-import": @clap.SubCommand::new(
      args={
        "adapter": @clap.Arg::named(short='a', help="输入 adapter id（必填）"),
        "chunk": @clap.Arg::named(help="分块大小（缺省 65536）"),
        "progress": @clap.Arg::flag(short='r', help="显示输入字节进度条"),
        "spec": @clap.Arg::positional(nargs=@clap.Nargs::Any, help="成对的 <输出文件> <输入文件>"),
      },
      help="native 多进程并行导入多个文件",
    ),
  })
}

///| 从 clap 子命令取值构造旧的 opts（供现有命令实现复用）
fn opts_of(value : @clap.SimpleValue, slow : Bool) -> Map[String, String] raise @clap.ParserError {
  let opts : Map[String, String] = Map([])
  for key in ["adapter", "to", "from", "platform", "codec", "output", "chunk"] {
    match value.get_option(key) {
      Some(v) => opts[key] = v
      None => ()
    }
  }
  if slow {
    opts["slow"] = "true"
  }
  match value.get_option("output") {
    Some(v) => opts["o"] = v
    None => ()
  }
  opts
}

///| 运行命令（返回退出码）
fn run(args : Array[String]) -> Int32 raise CliError {
  let p = parser()
  let value = @clap.SimpleValue::new(p.prog)
  let help = try p.parse(value, args[1:]) catch {
    e => raise CliError::Usage(@clap.ParserError::to_string(e))
  }
  match help {
    Some(msg) => {
      println(msg)
      return 0
    }
    None => ()
  }
  let sub = match value.subcmd {
    Some(s) => s
    None => raise CliError::Usage("缺少子命令: detect|import|export|convert|stream-import")
  }
  let cmd = sub.name
  let slow = match sub.get_flag("slow") {
    Some(v) => v
    None => false
  }
  let opts : Map[String, String] = try opts_of(sub, slow) catch {
    e => raise CliError::Usage(@clap.ParserError::to_string(e))
  }
  match sub.get_flag("progress") {
    Some(true) => opts["progress"] = "1"
    _ => ()
  }
  let file_values = try sub.get_positional() catch {
    e => raise CliError::Usage(@clap.ParserError::to_string(e))
  }
  let path = if file_values.length() > 0 { file_values[0] } else { "" }
  match cmd {
    "detect" => {
      let bytes = try @fs.read_file_to_bytes(path) catch {
        _ => raise CliError::Format("无法读取文件: \{path}")
      }
      let result = @core_parser.detect_all(bytes, make_registry(), options_of(opts, path))
      println(detect_json(result))
      EXIT_USAGE - 2 // 0
    }
    "import" => {
      let bytes = try @fs.read_file_to_bytes(path) catch {
        _ => raise CliError::Format("无法读取文件: \{path}")
      }
      let options = options_of(opts, path)
      let adapter_id = match opts.get("adapter") {
        Some(a) => a
        None => {
          let detected = @core_parser.detect_all(bytes, make_registry(), options)
          if detected.candidates.length() == 0 {
            raise CliError::Format("无法识别格式，请指定 --adapter")
          }
          detected.candidates[0].adapter_id
        }
      }
      let parsed = parse_for_safe(bytes, adapter_id, options)
      let batch = import_parsed_safe(parsed)
      let buf : @buffer.Buffer = Buffer()
      let write_result : Result[Unit, Error] = try Ok(batch.write(buf)) catch { e => Err(e) }
      match write_result {
        Ok(_) => ()
        Err(_) => raise CliError::Import("ImportBatch 编码失败")
      }
      write_output(opts.get("o"), buf.to_bytes())
      EXIT_USAGE - 2
    }
    "convert" => {
      let bytes = try @fs.read_file_to_bytes(path) catch {
        _ => raise CliError::Format("无法读取文件: \{path}")
      }
      let output = match opts.get("to") {
        Some(a) => a
        None => match opts.get("transformer") {
          Some(a) => a
          None => raise CliError::Usage("convert 需要 --to ADAPTER 或 --transformer ID")
        }
      }
      let input_spec = opts.get("from")
      let platform_hint = opts.get("platform")
      let selection : @converter.InputAdapterSelection = match input_spec {
        None => match platform_hint {
          Some(p) => @converter.InputAdapterSelection::PlatformAuto(p)
          None => @converter.InputAdapterSelection::Auto
        }
        Some(spec) =>
          if spec == "auto" {
            @converter.InputAdapterSelection::Auto
          } else if spec.has_prefix("platform:") {
            @converter.InputAdapterSelection::PlatformAuto(spec[9:].to_owned())
          } else if spec.has_prefix("group:") {
            let group = spec[6:].to_owned()
            let ids = group.split(",").map(id => id.trim().to_owned()).collect()
            @converter.InputAdapterSelection::GroupAuto(ids)
          } else {
            @converter.InputAdapterSelection::Explicit(spec)
          }
      }
      let options = options_of(opts, path)
      let idp = @identity.DeterministicRecordIdProvider::new(@env.now().reinterpret_as_int64())
      let result : @converter.ConvertResult = try @converter.convert(
        bytes,
        selection,
        output,
        make_registry(),
        idp,
        options,
      ) catch {
        e => raise CliError::Format(@converter.ConvertError::message(e))
      }
      write_output(opts.get("o"), result.bytes)
      EXIT_USAGE - 2
    }
    "export" => {
      let bytes = try @fs.read_file_to_bytes(path) catch {
        _ => raise CliError::Format("无法读取文件: \{path}")
      }
      let batch = try @v3.ImportBatch::read(@lib.BytesReader::from_bytes(bytes)) catch {
        _ => raise CliError::Format("输入不是合法 ImportBatch")
      }
      let adapter_id = opts.get("adapter")
      let transformer : &@adapter_api.DanmakuTransformer = match adapter_id {
        Some(id) if id != "auto" =>
          try @converter.resolve_transformer(id, make_registry()) catch {
            e => raise CliError::Usage(@converter.ConvertError::message(e))
          }
        _ =>
          try @converter.infer_transformer(batch, make_registry()) catch {
            e => raise CliError::Usage(@converter.ConvertError::message(e))
          }
      }
      if opts.get("progress") == Some("1") {
        let bar = ComputeProgressBar::new(batch.records.length())
        bar.update(0)
        let out = try @adapter_api.DanmakuTransformer::export_bytes(transformer, batch) catch {
          e => raise CliError::Import(e.to_string())
        }
        bar.update(batch.records.length())
        write_output(opts.get("o"), out)
      } else {
        let out = try @adapter_api.DanmakuTransformer::export_bytes(transformer, batch) catch {
          e => raise CliError::Import(e.to_string())
        }
        write_output(opts.get("o"), out)
      }
      EXIT_USAGE - 2
    }
    "stream-import" => {
      stream_import(opts, path)
      EXIT_USAGE - 2
    }
    "parallel-import" => {
      parallel_import_dispatch(opts)
      EXIT_USAGE - 2
    }
    _ => {
      println("unknown subcommand")
      EXIT_USAGE
    }
  }
}

///|
fn main {
  let args = @env.args()
  let outcome : Result[Int32, CliError] = try Ok(run(args)) catch {
    e => Err(e)
  }
  let code = match outcome {
    Ok(c) => c
    Err(CliError::Usage(msg)) => {
      println("usage error: \{msg}")
      EXIT_USAGE
    }
    Err(CliError::Format(msg)) => {
      println("format error: \{msg}")
      EXIT_FORMAT
    }
    Err(CliError::Import(msg)) => {
      println("import error: \{msg}")
      EXIT_IMPORT
    }
  }
  @env.exit(code)
}
