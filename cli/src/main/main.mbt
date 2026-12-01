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

///| 全部内置 adapter 注册表（静态链接）
fn make_registry() -> @adapter_api.Registry {
  let reg = @adapter_api.Registry::new()
  reg.register(@bili_xml.BiliXmlAdapter::new())
  reg.register(@bili_pb.BiliPbAdapter::new())
  reg.register(@danuni_json.DanuniV2JsonAdapter::new())
  reg.register(@danuni_pb.DanuniV2PbAdapter::new())
  reg.register(@danuni_bundle.DanuniV3BundleAdapter::new())
  reg.register_transformer(@bili_xml.BiliXmlTransformer::new())
  reg.register_transformer(@bili_pb.BiliPbTransformer::new())
  reg.register_transformer(@danuni_json.DanuniV2JsonTransformer::new())
  reg.register_transformer(@danuni_pb.DanuniV2PbTransformer::new())
  reg.register_transformer(@danuni_bundle.DanuniV3BundleTransformer::new())
  reg
}

///| 解析 --key value / -o value 参数
fn parse_options(args : Array[String], start : Int) -> Map[String, String] raise CliError {
  let opts : Map[String, String] = Map([])
  let mut i = start
  while i < args.length() {
    let a = args[i]
    if a.has_prefix("--") || (a.has_prefix("-") && a.length() == 2) {
      if i + 1 >= args.length() {
        raise CliError::Usage("缺少 \{a} 的值")
      }
      let key = if a.has_prefix("--") {
        a[2:].to_owned()
      } else {
        a[1:].to_owned()
      }
      opts[key] = args[i + 1]
      i += 2
    } else {
      raise CliError::Usage("未知参数: \{a}")
    }
  }
  opts
}

///|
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

///|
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
fn options_of(opts : Map[String, String]) -> @parser.DetectOptions {
  let hint : @parser.SourceHint = {
    filename: None,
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

///|
fn usage() -> Unit {
  println("usage: dan-any <detect|import|export> <file> [options]")
  println("  detect <file> [--platform X] [--adapter ID] [--codec gzip|zlib|deflate|brotli|none] [--slow]")
  println("  import <file> [--platform X] [--adapter ID] [--codec C] [-o out.binpb]")
  println("  export <in.binpb> [--adapter ID|auto] [-o out.file]")
  println("  convert <file> --to ADAPTER [--from auto|platform:<p>|group:id1,id2|ID] [--platform X] [--codec C] [-o out.file]")
  println("    输入选择：auto=全量检测；platform:<p>=平台内检测；group:id1,id2=组内检测（逗号分隔，无空格）；ID=直接指定")
  println("    --to 支持 adapter id / transformer id / 裸 slug")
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

///| 运行命令（返回退出码）
fn run(args : Array[String]) -> Int32 raise CliError {
  if args.length() < 3 {
    usage()
    return EXIT_USAGE
  }
  let cmd = args[1]
  let path = args[2]
  let opts = parse_options(args, 3)
  match cmd {
    "detect" => {
      let bytes = try @fs.read_file_to_bytes(path) catch {
        _ => raise CliError::Format("无法读取文件: \{path}")
      }
      let result = @core_parser.detect_all(bytes, make_registry(), options_of(opts))
      println(detect_json(result))
      EXIT_USAGE - 2 // 0
    }
    "import" => {
      let bytes = try @fs.read_file_to_bytes(path) catch {
        _ => raise CliError::Format("无法读取文件: \{path}")
      }
      let options = options_of(opts)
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
      let options = options_of(opts)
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
      let out = try @adapter_api.DanmakuTransformer::export_bytes(transformer, batch) catch {
        e => raise CliError::Import(e.to_string())
      }
      write_output(opts.get("o"), out)
      EXIT_USAGE - 2
    }
    _ => {
      usage()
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
