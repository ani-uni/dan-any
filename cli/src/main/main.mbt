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

///| 内置命令定义（clap 子命令：detect/import/export/convert）
fn parser() -> @clap.Parser {
  @clap.Parser::new(subcmds={
    "detect": @clap.SubCommand::new(
      args={
        "platform": @clap.Arg::named(short='p', help="平台提示"),
        "adapter": @clap.Arg::named(short='a', help="adapter id"),
        "codec": @clap.Arg::named(short='c', help="gzip|zlib|deflate|brotli|none"),
        "slow": @clap.Arg::flag(short='s', help="允许慢速全量检测"),
        "progress": @clap.Arg::flag(help="显示检测进度（已测试/总数 + 当前适配器）"),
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
        "dedupe": @clap.Arg::flag(help="入库前显式去重（platform_id 严格键；content 仅无 ID 记录兜底；默认关）"),
        "seed": @clap.Arg::named(help="record ID 种子（u64；缺省由输入文件哈希派生）"),
        "progress": @clap.Arg::flag(help="显示导入进度"),
        "file": @clap.Arg::positional(nargs=@clap.Nargs::Fixed(1), help="输入文件"),
      },
      help="导入（ImportBatch 或帧流）",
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
        "seed": @clap.Arg::named(help="record ID 种子（u64；缺省由输入文件哈希派生）"),
        "file": @clap.Arg::positional(nargs=@clap.Nargs::Fixed(1), help="输入文件"),
      },
      help="文件直接转换为目标格式",
    ),
    "merge": @clap.SubCommand::new(
      args={
        "dedupe": @clap.Arg::flag(help="合并后运行 import_dedupe（合并结果去重）"),
        "output": @clap.Arg::named(short='o', help="输出文件（缺省 stdout）"),
        "file": @clap.Arg::positional(nargs=@clap.Nargs::AtLeast(2), help="两个或更多 ImportBatch 文件"),
      },
      help="合并多个 ImportBatch",
    ),
  })
}

///| 从 clap 子命令取值构造旧的 opts（供现有命令实现复用）
fn opts_of(value : @clap.SimpleValue, slow : Bool) -> Map[String, String] raise @clap.ParserError {
  let opts : Map[String, String] = Map([])
  for key in ["adapter", "to", "from", "platform", "codec", "output", "chunk", "seed"] {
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

///| --seed <u64> → Int64；缺省由输入字节哈希派生。解析失败由 clap 报 ParserError。
fn seed_of(sub : @clap.SimpleValue, bytes : Bytes) -> Int64 raise @clap.ParserError {
  let seed : UInt64? = sub.get_option("seed")
  match seed {
    Some(s) => s.reinterpret_as_int64()
    None => @identity.seed_from_bytes(bytes)
  }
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
    None => raise CliError::Usage("缺少子命令: detect|import|export|convert|merge；import/convert 支持 --seed <u64>")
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
  match sub.get_flag("dedupe") {
    Some(true) => opts["dedupe"] = "1"
    _ => ()
  }
  match sub.get_flag("frames") {
    Some(true) => opts["frames"] = "1"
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
      let result = if opts.get("progress") == Some("1") {
        let sink = fn(processed : Int, total : Int) {
          let snap = @progress.snapshot()
          println("\r[detect] \{processed}/\{total} \{snap.component_id}")
        }
        @progress.register_progress_sink("detect", sink)
        let r = @core_parser.detect_all(bytes, make_registry(), options_of(opts, path))
        @progress.unregister_progress_sink("detect")
        println("")
        r
      } else {
        @core_parser.detect_all(bytes, make_registry(), options_of(opts, path))
      }
      println(detect_json(result))
      EXIT_USAGE - 2 // 0
    }
    "import" => {
      let bytes = try @fs.read_file_to_bytes(path) catch {
        _ => raise CliError::Format("无法读取文件: \{path}")
      }
      let options = options_of(opts, path)
      let seed = try seed_of(sub, bytes) catch {
        e => raise CliError::Usage(@clap.ParserError::to_string(e))
      }
      let adapter_id = match opts.get("adapter") {
        Some(a) => a
        None => {
          let detected = @api.detect(bytes, make_registry(), options)
          if detected.candidates.length() == 0 {
            raise CliError::Format("无法识别格式，请指定 --adapter")
          }
          detected.candidates[0].adapter_id
        }
      }
      let import_options : @api.ImportOptions = {
        ..@api.ImportOptions::new(adapter_id),
        source_hint: options.source_hint,
        codec_hint: options.codec_hint,
        total_bytes: bytes.length().to_int64(),
        attachment: @import_session.ImportAttachmentPolicy::Original,
        dedupe: opts.get("dedupe") == Some("1"),
        seed,
        // CLI 已在 seed_of 中按 --seed 或文件哈希得到显式种子（含显式 0）。
        auto_seed: false,
      }
      if opts.get("progress") == Some("1") {
        install_import_progress()
      }
      let out = try @api.import_bytes(bytes, import_options, make_registry()) catch {
        e => {
          if opts.get("progress") == Some("1") { uninstall_import_progress() }
          raise CliError::Import(e.message())
        }
      }
      if opts.get("progress") == Some("1") {
        uninstall_import_progress()
      }
      write_output(opts.get("o"), out)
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
      let seed = try seed_of(sub, bytes) catch {
        e => raise CliError::Usage(@clap.ParserError::to_string(e))
      }
      let idp = @identity.DeterministicRecordIdProvider::new(seed)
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
        @progress.begin_export(transformer.info().id, batch.records.length(), false)
        @progress.begin_batch(batch.records.length())
        bar.update(0)
        let out = try @adapter_api.DanmakuTransformer::export_bytes(transformer, batch) catch {
          e => {
            @progress.abort_run(e.to_string())
            raise CliError::Import(e.to_string())
          }
        }
        @progress.finish_batch()
        @progress.finish_run()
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
    "merge" => {
      if file_values.length() < 2 {
        raise CliError::Usage("merge 需要两个或更多 ImportBatch 文件")
      }
      let all_bytes : Array[Bytes] = []
      for p in file_values {
        let bytes = try @fs.read_file_to_bytes(p) catch {
          _ => raise CliError::Format("无法读取文件: \{p}")
        }
        all_bytes.push(bytes)
      }
      let merged = try @api.merge_batches(all_bytes, dedupe=opts.get("dedupe") == Some("1")) catch {
        e =>
          match e {
            @api.CoreError::MergeError(msg) => raise CliError::Import(msg)
            _ => raise CliError::Format(e.message())
          }
      }
      write_output(opts.get("o"), merged)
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
