// dan-any v3 CLI：detect / import / export / convert / merge /
// validate / summary / project / split / plugin。
// 静态链接全部内置 adapter 与插件；复用 core 的唯一实现。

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
pub fn make_registry() -> @adapter_api.Registry {
  @all.make_registry()
}

///| codec 枚举 → 名称（detect JSON）
pub fn codec_name(c : @parser.Codec) -> String {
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
pub fn codec_from_name(s : String?) -> @parser.Codec {
  match s {
    Some("gzip") => @parser.CODEC_GZIP
    Some("zlib") => @parser.CODEC_ZLIB
    Some("deflate") => @parser.CODEC_DEFLATE
    Some("brotli") => @parser.CODEC_BROTLI
    Some("none") => @parser.CODEC_NONE
    _ => @parser.CODEC_UNKNOWN
  }
}

///| 附件策略：默认 none，与 JS/WASM Client 一致
pub fn attachment_from_name(s : String?) -> @import_session.ImportAttachmentPolicy {
  match s {
    Some("original") => @import_session.ImportAttachmentPolicy::Original
    Some("normalized") => @import_session.ImportAttachmentPolicy::Normalized
    _ => @import_session.ImportAttachmentPolicy::NoAttachment
  }
}

///| 构造 DetectOptions
pub fn options_of(opts : Map[String, String], path : String) -> @parser.DetectOptions {
  {
    source_hint: Some({
      filename: Some(path),
      url: None,
      content_type: None,
      content_encoding: None,
    }),
    platform_hint: opts.get("platform"),
    adapter_id: opts.get("adapter"),
    codec_hint: Some(codec_from_name(opts.get("codec"))),
    allow_slow: Some(opts.get("slow") == Some("true")),
  }
}

///| detect 结果 → JSON 文本
pub fn detect_json(result : @parser.DetectResult) -> String {
  let items = []
  for c in result.candidates {
    let codec = match c.codec {
      Some(v) => codec_name(v)
      None => "unknown"
    }
    items.push(@json_ext.jobj([
      ("adapter_id", @json.Json::string(c.adapter_id)),
      ("format", @json.Json::string(c.format)),
      ("platform", @json.Json::string(c.platform)),
      ("confidence", @json.Json::number(c.confidence)),
      ("codec", @json.Json::string(codec)),
    ]))
  }
  @json_ext.jobj([
    ("candidates", @json.Json::array(items)),
    ("codec", @json.Json::string(codec_name(result.codec))),
  ]).stringify()
}

///| 逗号分隔列表 → 去空白后的数组
pub fn split_list(s : String?) -> Array[String] {
  match s {
    None => []
    Some(v) => v.split(",").map(x => x.trim().to_owned()).filter(x => !x.is_empty()).collect()
  }
}

///| 逗号分隔 uint32 字段号列表
pub fn split_u32(s : String?) -> Array[UInt32] {
  let out : Array[UInt32] = []
  for item in split_list(s) {
    let parsed : Result[UInt32, Error] = try Ok(@string.parse_uint(item)) catch {
      e => Err(e)
    }
    match parsed {
      Ok(n) => out.push(n)
      Err(_) => ()
    }
  }
  out
}

///| 原始字节写 stdout 或文件；hex 模式输出十六进制文本。
pub fn write_output(path : String?, bytes : Bytes, hex : Bool) -> Unit raise CliError {
  let out = if hex { @utf8.encode(@crypto.bytes_to_hex_string(bytes)) } else { bytes }
  match path {
    Some(p) if p != "-" => {
      try @fs.write_bytes_to_file(p, out) catch {
        _ => raise CliError::Format("无法写文件: \{p}")
      }
    }
    _ => {
      write_stdout_bytes(out)
    }
  }
}

///| 读取文件；`-` 表示 stdin。
pub fn read_input(path : String) -> Bytes raise CliError {
  if path == "-" {
    try @fs.read_file_to_bytes("/dev/stdin") catch {
      _ => raise CliError::Format("无法读取 stdin")
    }
  } else {
    try @fs.read_file_to_bytes(path) catch {
      _ => raise CliError::Format("无法读取文件: \{path}")
    }
  }
}

///| CLI 子命令定义
pub fn parser() -> @clap.Parser {
  @clap.Parser::new(subcmds={
    "detect": @clap.SubCommand::new(
      args={
        "platform": @clap.Arg::named(short='p', nargs=@clap.Nargs::AtMost(1), help="平台提示"),
        "adapter": @clap.Arg::named(short='a', nargs=@clap.Nargs::AtMost(1), help="adapter id 列表（组检测）"),
        "group": @clap.Arg::named(nargs=@clap.Nargs::AtMost(1), help="adapter id 列表（组内保序检测）"),
        "codec": @clap.Arg::named(short='c', nargs=@clap.Nargs::AtMost(1), help="gzip|zlib|deflate|brotli|none"),
        "slow": @clap.Arg::flag(short='s', help="允许慢速全量检测"),
        "progress": @clap.Arg::flag(help="显示检测进度"),
        "file": @clap.Arg::positional(nargs=@clap.Nargs::AtMost(1), help="输入文件"),
      },
      help="按文件识别格式",
    ),
    "import": @clap.SubCommand::new(
      args={
        "platform": @clap.Arg::named(short='p', nargs=@clap.Nargs::AtMost(1), help="平台提示"),
        "adapter": @clap.Arg::named(short='a', nargs=@clap.Nargs::AtMost(1), help="输入 adapter id（缺省 auto）"),
        "codec": @clap.Arg::named(short='c', nargs=@clap.Nargs::AtMost(1), help="gzip|zlib|deflate|brotli|none"),
        "attachment": @clap.Arg::named(nargs=@clap.Nargs::AtMost(1), help="none|original|normalized（缺省 none）"),
        "config": @clap.Arg::named(nargs=@clap.Nargs::AtMost(1), help="适配器配置 binpb 文件"),
        "param": @clap.Arg::named(nargs=@clap.Nargs::AtMost(1), help="适配器参数 key=value（可重复，值支持 @文件路径）"),
        "output": @clap.Arg::named(short='o', nargs=@clap.Nargs::AtMost(1), help="输出文件（缺省 stdout 原始字节）"),
        "hex": @clap.Arg::flag(help="stdout/文件输出十六进制文本"),
        "dedupe": @clap.Arg::flag(help="入库前显式去重（默认关）"),
        "seed": @clap.Arg::named(nargs=@clap.Nargs::AtMost(1), help="record ID 种子（u64；缺省由输入字节哈希派生）"),
        "progress": @clap.Arg::flag(help="显示导入进度"),
        "file": @clap.Arg::positional(nargs=@clap.Nargs::AtMost(1), help="输入文件"),
      },
      help="导入为 DanmakuBundle",
    ),
    "export": @clap.SubCommand::new(
      args={
        "adapter": @clap.Arg::named(short='a', nargs=@clap.Nargs::AtMost(1), help="输出 adapter/transformer id 或 auto"),
        "config": @clap.Arg::named(nargs=@clap.Nargs::AtMost(1), help="导出器配置 binpb 文件"),
        "param": @clap.Arg::named(nargs=@clap.Nargs::AtMost(1), help="导出器参数 key=value（可重复，值支持 @文件路径）"),
        "output": @clap.Arg::named(short='o', nargs=@clap.Nargs::AtMost(1), help="输出文件（缺省 stdout 原始字节）"),
        "hex": @clap.Arg::flag(help="stdout/文件输出十六进制文本"),
        "progress": @clap.Arg::flag(help="显示按记录数的进度"),
        "file": @clap.Arg::positional(nargs=@clap.Nargs::AtMost(1), help="DanmakuBundle 文件"),
      },
      help="导出目标格式",
    ),
    "convert": @clap.SubCommand::new(
      args={
        "to": @clap.Arg::named(short='t', nargs=@clap.Nargs::AtMost(1), help="输出 adapter id（必填）"),
        "from": @clap.Arg::named(short='f', nargs=@clap.Nargs::AtMost(1), help="auto|platform:<p>|group:id1,id2|ID"),
        "platform": @clap.Arg::named(short='p', nargs=@clap.Nargs::AtMost(1), help="平台提示"),
        "codec": @clap.Arg::named(short='c', nargs=@clap.Nargs::AtMost(1), help="gzip|zlib|deflate|brotli|none"),
        "from-config": @clap.Arg::named(nargs=@clap.Nargs::AtMost(1), help="输入适配器配置 binpb 文件"),
        "from-param": @clap.Arg::named(nargs=@clap.Nargs::AtMost(1), help="输入适配器参数 key=value（可重复，值支持 @文件路径）"),
        "to-config": @clap.Arg::named(nargs=@clap.Nargs::AtMost(1), help="输出导出器配置 binpb 文件"),
        "to-param": @clap.Arg::named(nargs=@clap.Nargs::AtMost(1), help="输出导出器参数 key=value（可重复，值支持 @文件路径）"),
        "output": @clap.Arg::named(short='o', nargs=@clap.Nargs::AtMost(1), help="输出文件（缺省 stdout 原始字节）"),
        "hex": @clap.Arg::flag(help="stdout/文件输出十六进制文本"),
        "progress": @clap.Arg::flag(help="显示进度"),
        "seed": @clap.Arg::named(nargs=@clap.Nargs::AtMost(1), help="record ID 种子（u64）"),
        "file": @clap.Arg::positional(nargs=@clap.Nargs::AtMost(1), help="输入文件"),
      },
      help="文件直接转换为目标格式",
    ),
    "merge": @clap.SubCommand::new(
      args={
        "dedupe": @clap.Arg::flag(help="合并后去重"),
        "output": @clap.Arg::named(short='o', nargs=@clap.Nargs::AtMost(1), help="输出文件（缺省 stdout 原始字节）"),
        "hex": @clap.Arg::flag(help="stdout/文件输出十六进制文本"),
        "file": @clap.Arg::positional(nargs=@clap.Nargs::AtLeast(2), help="两个或更多 DanmakuBundle 文件"),
      },
      help="合并多个 DanmakuBundle",
    ),
    "validate": @clap.SubCommand::new(
      args={
        "file": @clap.Arg::positional(nargs=@clap.Nargs::AtMost(1), help="DanmakuBundle 文件"),
      },
      help="校验 DanmakuBundle 全部记录，输出 JSON 摘要",
    ),
    "summary": @clap.SubCommand::new(
      args={
        "include": @clap.Arg::named(nargs=@clap.Nargs::AtMost(1), help="逗号分隔：position,advanced,authors"),
        "file": @clap.Arg::positional(nargs=@clap.Nargs::AtMost(1), help="DanmakuBundle 文件"),
      },
      help="字节级摘要（不解码 bundle）",
    ),
    "project": @clap.SubCommand::new(
      args={
        "top": @clap.Arg::named(nargs=@clap.Nargs::AtMost(1), help="顶层保留字段号，逗号分隔；空=全保留"),
        "record": @clap.Arg::named(nargs=@clap.Nargs::AtMost(1), help="record 保留字段号，逗号分隔"),
        "origin": @clap.Arg::named(nargs=@clap.Nargs::AtMost(1), help="origin 保留字段号，逗号分隔"),
        "link": @clap.Arg::named(nargs=@clap.Nargs::AtMost(1), help="origin_link 保留字段号，逗号分隔"),
        "output": @clap.Arg::named(short='o', nargs=@clap.Nargs::AtMost(1), help="输出文件（缺省 stdout 原始字节）"),
        "hex": @clap.Arg::flag(help="stdout/文件输出十六进制文本"),
        "file": @clap.Arg::positional(nargs=@clap.Nargs::AtMost(1), help="DanmakuBundle 文件"),
      },
      help="按字段号投影 bundle 字节",
    ),
    "split": @clap.SubCommand::new(
      args={
        "records-per-chunk": @clap.Arg::named(nargs=@clap.Nargs::AtMost(1), help="每片记录数（必填）"),
        "mode": @clap.Arg::named(nargs=@clap.Nargs::AtMost(1), help="records-only|full-metadata（缺省 records-only）"),
        "output": @clap.Arg::named(short='o', nargs=@clap.Nargs::AtMost(1), help="输出前缀或目录（必填）"),
        "file": @clap.Arg::positional(nargs=@clap.Nargs::AtMost(1), help="DanmakuBundle 文件"),
      },
      help="按记录数分片输出 bundle 字节",
    ),
    "plugin": @clap.SubCommand::new(
      args={
        "list": @clap.Arg::flag(help="列出全部内置插件清单（JSON）"),
        "plugin": @clap.Arg::named(nargs=@clap.Nargs::AtMost(1), help="插件 id 或短名"),
        "method": @clap.Arg::named(nargs=@clap.Nargs::AtMost(1), help="插件方法名"),
        "config": @clap.Arg::named(nargs=@clap.Nargs::AtMost(1), help="插件配置 binpb 文件"),
        "report": @clap.Arg::named(nargs=@clap.Nargs::AtMost(1), help="报告输出文件"),
        "output": @clap.Arg::named(short='o', nargs=@clap.Nargs::AtMost(1), help="输出 bundle 文件"),
        "hex": @clap.Arg::flag(help="输出十六进制文本"),
        "file": @clap.Arg::positional(nargs=@clap.Nargs::Range(0, 2), help="输入 bundle 文件"),
      },
      help="调用内置插件（--list 列出清单）",
    ),
    "adapter": @clap.SubCommand::new(
      args={
        "list": @clap.Arg::flag(help="列出全部内置适配器与导入/导出配置能力清单（JSON）"),
      },
      help="查询内置适配器清单（--list）",
    ),
  })
}

///| 取 flag（缺省 false）
pub fn flag_of(sub : @clap.SimpleValue, name : String) -> Bool {
  match sub.get_flag(name) {
    Some(true) => true
    _ => false
  }
}

///| 取选项（解析后 clap 已校验；如遇异常返回 None）
pub fn opt_of(sub : @clap.SimpleValue, name : String) -> String? {
  try sub.get_option(name) catch {
    _ => None
  }
}

///| --seed <u64> → Int64；缺省由输入字节哈希派生。
pub fn seed_of(sub : @clap.SimpleValue, bytes : Bytes) -> Int64 raise CliError {
  let seed : UInt64? = match opt_of(sub, "seed") {
    Some(s) => {
      let parsed : Result[UInt64, Error] = try Ok(@string.parse_uint64(s)) catch {
        e => Err(e)
      }
      match parsed {
        Ok(v) => Some(v)
        Err(_) => raise CliError::Usage("无效 seed: \{s}")
      }
    }
    None => None
  }
  match seed {
    Some(s) => s.reinterpret_as_int64()
    None => @identity.seed_from_bytes(bytes)
  }
}

///| 进度 sink：detect 进度条
pub fn with_detect_progress(bytes : Bytes, opts : Map[String, String]) -> @parser.DetectResult {
  let sink = fn(processed : Int, total : Int) {
    let snap = @progress.snapshot()
    println("\r[detect] \{processed}/\{total} \{snap.component_id}")
  }
  @progress.register_progress_sink("detect", sink)
  let result = if split_list(opts.get("group")).length() > 0 {
    @core_parser.detect_group(bytes, split_list(opts.get("group")), make_registry(), options_of(opts, ""))
  } else {
    @core_parser.detect_all(bytes, make_registry(), options_of(opts, ""))
  }
  @progress.unregister_progress_sink("detect")
  println("")
  result
}

///| 记录 validate 问题 → JSON 数组
pub fn validation_issues_json(issues : Array[@validation.ValidationIssue]) -> Array[@json.Json] {
  let items = []
  for i in issues {
    items.push(@json_ext.jobj([
      ("code", @json.Json::string(i.code)),
      ("path", @json.Json::string(i.path)),
      ("message", @json.Json::string(i.message)),
    ]))
  }
  items
}

///| BatchStats → JSON 文本
pub fn summary_json(stats : @batch_wire.BatchStats) -> String {
  let num = fn(n : Int) { @json.Json::number(n.to_double()) }
  let pos = fn(p : UInt32?) {
    match p {
      Some(v) => @json.Json::number(v.to_double())
      None => @json.Json::null()
    }
  }
  @json_ext.jobj([
    ("total_bytes", num(stats.total_bytes)),
    ("records", num(stats.records)),
    ("origins", num(stats.origins)),
    ("origin_links", num(stats.origin_links)),
    ("attachments", num(stats.attachments)),
    ("weight_signals", num(stats.weight_signals)),
    ("relations", num(stats.relations)),
    ("merge_groups", num(stats.merge_groups)),
    ("has_header", @json.Json::boolean(stats.has_header)),
    ("has_preservation", @json.Json::boolean(stats.has_preservation)),
    ("has_dedupe_report", @json.Json::boolean(stats.has_dedupe_report)),
    ("min_position_ms", pos(stats.min_position_ms)),
    ("max_position_ms", pos(stats.max_position_ms)),
    ("records_without_position", num(stats.records_without_position)),
    ("advanced_records", num(stats.advanced_records)),
    ("records_with_author", num(stats.records_with_author)),
    ("distinct_authors", num(stats.distinct_authors)),
  ]).stringify()
}

///| SummaryInclude 解析：逗号分隔 position,advanced,authors
pub fn summary_include(s : String?) -> @batch_wire.SummaryInclude {
  let list = split_list(s)
  {
    position: list.contains("position"),
    advanced: list.contains("advanced"),
    authors: list.contains("authors"),
  }
}

///| split 模式解析
pub fn split_mode(s : String?) -> @batch_wire.SplitMode {
  match s {
    Some("full-metadata") => @batch_wire.SplitMode::FullMetadata
    _ => @batch_wire.SplitMode::RecordsOnly
  }
}

///| 插件短名解析 → 完整 plugin id
pub fn plugin_id_of(name : String) -> String? {
  if name.has_prefix("dan_any.plugin.") {
    return Some(name)
  }
  match name {
    "analytics" => Some("dan_any.plugin.analytics")
    "detaolu" => Some("dan_any.plugin.detaolu")
    "timeline" => Some("dan_any.plugin.timeline")
    "curation" => Some("dan_any.plugin.curation")
    "federation-dedupe" | "federation_dedupe" => Some("dan_any.plugin.federation-dedupe")
    "native-downgrade" | "native_downgrade" => Some("dan_any.plugin.native-downgrade")
    "script-convert" | "script_convert" => Some("dan_any.plugin.script-convert")
    "transform" => Some("dan_any.plugin.transform")
    "watermark" => Some("dan_any.plugin.watermark")
    "weight-formula" | "weight_formula" => Some("dan_any.plugin.weight-formula")
    _ => None
  }
}

///| 全部内置插件清单（供 --list 与测试共用）
pub fn plugin_manifests() -> Array[@v3.PluginManifest] {
  [
    @timeline.plugin_manifest(),
    @analytics.plugin_manifest(),
    @curation.plugin_manifest(),
    @detaolu.plugin_manifest(),
    @federation_dedupe.plugin_manifest(),
    @native_downgrade.plugin_manifest(),
    @script_convert.plugin_manifest(),
    @transform.plugin_manifest(),
    @watermark.plugin_manifest(),
    @weight_formula.plugin_manifest(),
  ]
}

///| 插件清单 → JSON 文本
pub fn plugin_manifests_json() -> String {
  let items = []
  for m in plugin_manifests() {
    let methods = []
    for spec in m.methods {
      methods.push(@json_ext.jobj([
        ("name", @json.Json::string(spec.name)),
        ("input_type", @json.Json::string(spec.input_type)),
        ("config_type", @json.Json::string(spec.config_type)),
        ("report_type", @json.Json::string(spec.report_type)),
        ("returns_bundle", @json.Json::boolean(spec.returns_bundle)),
        ("resumable", @json.Json::boolean(spec.resumable)),
      ]))
    }
    items.push(@json_ext.jobj([
      ("plugin_id", @json.Json::string(m.plugin_id)),
      ("version", @json.Json::string(m.version)),
      ("methods", @json.Json::array(methods)),
    ]))
  }
  @json.Json::array(items).stringify()
}

///| 插件调用分发
pub fn run_plugin(req : @v3.PluginRequest) -> @v3.PluginResponse {
  match req.plugin_id {
    "dan_any.plugin.timeline" => @timeline.run_plugin(req)
    "dan_any.plugin.analytics" => @analytics.run_plugin(req)
    "dan_any.plugin.curation" => @curation.run_plugin(req)
    "dan_any.plugin.detaolu" => @detaolu.run_plugin(req)
    "dan_any.plugin.federation-dedupe" => @federation_dedupe.run_plugin(req)
    "dan_any.plugin.native-downgrade" =>
      @native_downgrade.run_plugin_with_registry(req, make_registry())
    "dan_any.plugin.script-convert" => @script_convert.run_plugin(req)
    "dan_any.plugin.transform" => @transform.run_plugin(req)
    "dan_any.plugin.watermark" => @watermark.run_plugin(req)
    "dan_any.plugin.weight-formula" =>
      @weight_formula.run_plugin_with_registry(req, make_registry())
    _ => @v3.PluginResponse::PluginResponse(
      @v3.PluginStatus::PLUGIN_STATUS_UNKNOWN_PLUGIN,
      b"", b"", "unknown plugin: \{req.plugin_id}",
    )
  }
}

///| 从 ParserError 构造 Usage 错误
pub fn usage_error(e : @clap.ParserError) -> CliError {
  CliError::Usage(@clap.ParserError::to_string(e))
}

///| 解析单条 key=value；若值以 `@` 开头，读取对应文件原始字节（`@@` 转义字面 `@`）。
pub fn parse_param_entry(raw : String) -> (String, @all.ParamValue) raise CliError {
  let eq_idx = match raw.find("=") {
    Some(i) if i > 0 => i
    _ => raise CliError::Usage("无效参数格式（应为 key=value）: \{raw}")
  }
  let key = raw[:eq_idx].trim().to_owned()
  if key.is_empty() {
    raise CliError::Usage("参数名不能为空: \{raw}")
  }
  let raw_val = raw[eq_idx + 1:].to_owned()
  let value : @all.ParamValue = if raw_val.has_prefix("@@") {
    @all.ParamValue::Text(raw_val[1:].to_owned())
  } else if raw_val.has_prefix("@") {
    let file_path = raw_val[1:].to_owned()
    @all.ParamValue::Raw(read_input(file_path))
  } else {
    @all.ParamValue::Text(raw_val)
  }
  (key, value)
}

///| 提取可重复的 --param / --from-param / --to-param（支持 `--flag k=v` 与 `--flag=k=v`），
///| 避免 clap Nargs::Any 吞并后续位置参数。
pub fn extract_repeatable_params(
  raw_args : ArrayView[String],
) -> (Array[String], Map[String, Array[String]]) raise CliError {
  let kept : Array[String] = []
  let collected : Map[String, Array[String]] = Map([])
  let push_param = fn(name : String, val : String) {
    match collected.get(name) {
      Some(arr) => arr.push(val)
      None => collected[name] = [val]
    }
  }
  let mut i = 0
  let n = raw_args.length()
  while i < n {
    let arg = raw_args[i]
    if arg == "--param" || arg == "--from-param" || arg == "--to-param" {
      if i + 1 >= n {
        raise CliError::Usage("\{arg} 需要 key=value 参数")
      }
      push_param(arg[2:].to_owned(), raw_args[i + 1])
      i += 2
    } else if arg.has_prefix("--param=") {
      push_param("param", arg[8:].to_owned())
      i += 1
    } else if arg.has_prefix("--from-param=") {
      push_param("from-param", arg[13:].to_owned())
      i += 1
    } else if arg.has_prefix("--to-param=") {
      push_param("to-param", arg[11:].to_owned())
      i += 1
    } else {
      kept.push(arg)
      i += 1
    }
  }
  (kept, collected)
}

///| 解析组件配置：先读可选 binpb 文件，再按导入/导出方向叠加可选 key=value 参数列表。
pub fn resolve_component_config(
  component_id : String,
  is_export : Bool,
  config_path : String?,
  raw_params : Array[String],
) -> Bytes raise CliError {
  let base_bytes = match config_path {
    Some(p) => read_input(p)
    None => Bytes::make(0, b'\x00')
  }
  if raw_params.length() == 0 {
    return base_bytes
  }
  let parsed : Array[(String, @all.ParamValue)] = []
  for raw in raw_params {
    parsed.push(parse_param_entry(raw))
  }
  if is_export {
    try @all.encode_export_params(component_id, base_bytes, parsed) catch {
      e => raise CliError::Usage(e.to_string())
    }
  } else {
    try @all.encode_import_params(component_id, base_bytes, parsed) catch {
      e => raise CliError::Usage(e.to_string())
    }
  }
}

///| 运行命令（返回退出码）
pub fn run(args : Array[String]) -> Int32 raise CliError {
  let p = parser()
  let (filtered_args, extracted_params) = extract_repeatable_params(args[1:])
  let value = @clap.SimpleValue::new(p.prog)
  let help = try p.parse(value, filtered_args[:]) catch {
    e => raise usage_error(e)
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
    None => raise CliError::Usage("缺少子命令: detect|import|export|convert|merge|validate|summary|project|split|plugin|adapter")
  }
  let cmd = sub.name
  let files = try sub.get_positional() catch {
    e => raise usage_error(e)
  }
  let path = if files.length() > 0 { files[0] } else { "" }
  let hex = flag_of(sub, "hex")
  let progress = flag_of(sub, "progress")
  match cmd {
    "detect" => {
      let bytes = read_input(path)
      let opts : Map[String, String] = Map([])
      for key in ["platform", "adapter", "group", "codec"] {
        match opt_of(sub, key) {
          Some(v) => opts[key] = v
          None => ()
        }
      }
      if flag_of(sub, "slow") {
        opts["slow"] = "true"
      }
      let result = if progress {
        with_detect_progress(bytes, opts)
      } else if split_list(opts.get("group")).length() > 0 {
        @core_parser.detect_group(bytes, split_list(opts.get("group")), make_registry(), options_of(opts, path))
      } else {
        @core_parser.detect_all(bytes, make_registry(), options_of(opts, path))
      }
      println(detect_json(result))
      EXIT_USAGE - 2
    }
    "import" => {
      let bytes = read_input(path)
      let opts : Map[String, String] = Map([])
      for key in ["platform", "adapter", "codec", "attachment"] {
        match opt_of(sub, key) {
          Some(v) => opts[key] = v
          None => ()
        }
      }
      let seed = seed_of(sub, bytes)
      let adapter_id = match opts.get("adapter") {
        Some(a) => a
        None => {
          let detected = @api.detect(bytes, make_registry(), options_of(opts, path))
          if detected.candidates.length() == 0 {
            raise CliError::Format("无法识别格式，请指定 --adapter")
          }
          detected.candidates[0].adapter_id
        }
      }
      let import_params = match extracted_params.get("param") {
        Some(v) => v
        None => []
      }
      let adapter_config = resolve_component_config(
        adapter_id,
        false,
        opt_of(sub, "config"),
        import_params,
      )
      let import_options : @api.ImportOptions = {
        ..@api.ImportOptions::new(adapter_id),
        source_hint: options_of(opts, path).source_hint,
        codec_hint: options_of(opts, path).codec_hint,
        total_bytes: bytes.length().to_int64(),
        attachment: attachment_from_name(opts.get("attachment")),
        dedupe: flag_of(sub, "dedupe"),
        seed,
        auto_seed: false,
        adapter_config,
      }
      if progress { install_import_progress() }
      let out = try @api.import_bytes(bytes, import_options, make_registry()) catch {
        e => {
          if progress { uninstall_import_progress() }
          raise CliError::Import(@api.CoreError::message(e))
        }
      }
      if progress { uninstall_import_progress() }
      write_output(opt_of(sub, "output"), out, hex)
      EXIT_USAGE - 2
    }
    "export" => {
      let bytes = read_input(path)
      let adapter = opt_of(sub, "adapter")
      let export_params = match extracted_params.get("param") {
        Some(v) => v
        None => []
      }
      let target_id = match adapter {
        Some(id) if id != "" && id != "auto" => id
        _ => {
          if export_params.length() > 0 {
            let bundle = try @v3.DanmakuBundle::read(@lib.BytesReader::from_bytes(bytes)) catch {
              e => raise CliError::Format("DanmakuBundle 解码失败: \{e}")
            }
            let inferred = try @converter.infer_transformer(bundle, make_registry()) catch {
              e => raise CliError::Import(@converter.ConvertError::message(e))
            }
            @adapter_api.DanmakuTransformer::info(inferred).id
          } else {
            ""
          }
        }
      }
      let export_config = resolve_component_config(
        target_id,
        true,
        opt_of(sub, "config"),
        export_params,
      )
      let out = try @api.export_bytes(bytes, adapter, make_registry(), config=export_config) catch {
        e => raise CliError::Import(@api.CoreError::message(e))
      }
      write_output(opt_of(sub, "output"), out, hex)
      EXIT_USAGE - 2
    }
    "convert" => {
      let bytes = read_input(path)
      let output = match opt_of(sub, "to") {
        Some(a) => a
        None => raise CliError::Usage("convert 需要 --to ADAPTER")
      }
      let input_spec = opt_of(sub, "from")
      let platform_hint = opt_of(sub, "platform")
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
            @converter.InputAdapterSelection::GroupAuto(split_list(Some(spec[6:].to_owned())))
          } else {
            @converter.InputAdapterSelection::Explicit(spec)
          }
      }
      let opts : Map[String, String] = Map([])
      for key in ["platform", "codec"] {
        match opt_of(sub, key) {
          Some(v) => opts[key] = v
          None => ()
        }
      }
      let from_params = match extracted_params.get("from-param") {
        Some(v) => v
        None => []
      }
      let to_params = match extracted_params.get("to-param") {
        Some(v) => v
        None => []
      }
      let from_id = match selection {
        @converter.InputAdapterSelection::Explicit(id) => id
        _ =>
          if from_params.length() > 0 {
            let chosen = try @converter.select_input_adapter(
              bytes,
              selection,
              make_registry(),
              options_of(opts, path),
            ) catch {
              e => raise CliError::Format(@converter.ConvertError::message(e))
            }
            chosen.adapter_id
          } else {
            ""
          }
      }
      let import_config = resolve_component_config(
        from_id,
        false,
        opt_of(sub, "from-config"),
        from_params,
      )
      let export_config = resolve_component_config(
        output,
        true,
        opt_of(sub, "to-config"),
        to_params,
      )
      let seed = seed_of(sub, bytes)
      let idp = @identity.DeterministicRecordIdProvider::new(seed)
      let result = try @converter.convert(
        bytes,
        selection,
        output,
        make_registry(),
        idp,
        options_of(opts, path),
        import_config~,
        export_config~,
      ) catch {
        e => raise CliError::Format(@converter.ConvertError::message(e))
      }
      write_output(opt_of(sub, "output"), result.bytes, hex)
      EXIT_USAGE - 2
    }
    "merge" => {
      if files.length() < 2 {
        raise CliError::Usage("merge 需要两个或更多 DanmakuBundle 文件")
      }
      let all_bytes : Array[Bytes] = []
      for p in files {
        all_bytes.push(read_input(p))
      }
      let merged = try @api.merge_bundles(all_bytes, dedupe=flag_of(sub, "dedupe")) catch {
        e => raise CliError::Import(@api.CoreError::message(e))
      }
      write_output(opt_of(sub, "output"), merged, hex)
      EXIT_USAGE - 2
    }
    "validate" => {
      let bytes = read_input(path)
      let bundle = try @v3.DanmakuBundle::read(@lib.BytesReader::from_bytes(bytes)) catch {
        _ => raise CliError::Format("输入不是合法 DanmakuBundle")
      }
      let issues : Array[@validation.ValidationIssue] = []
      for r in bundle.records {
        issues.append(@validation.validate_record(r))
      }
      let ok = issues.length() == 0
      println(@json_ext.jobj([
        ("ok", @json.Json::boolean(ok)),
        ("errors", @json.Json::array(validation_issues_json(issues))),
      ]).stringify())
      if ok { EXIT_USAGE - 2 } else { EXIT_IMPORT }
    }
    "summary" => {
      let bytes = read_input(path)
      let stats = try @api.batch_summary(bytes, summary_include(opt_of(sub, "include"))) catch {
        e => raise CliError::Format(@api.CoreError::message(e))
      }
      println(summary_json(stats))
      EXIT_USAGE - 2
    }
    "project" => {
      let bytes = read_input(path)
      let out = try @api.project_batch(
        bytes,
        split_u32(opt_of(sub, "top")),
        split_u32(opt_of(sub, "record")),
        split_u32(opt_of(sub, "origin")),
        split_u32(opt_of(sub, "link")),
      ) catch {
        e => raise CliError::Format(@api.CoreError::message(e))
      }
      write_output(opt_of(sub, "output"), out, hex)
      EXIT_USAGE - 2
    }
    "split" => {
      let bytes = read_input(path)
      let n : Int32 = match opt_of(sub, "records-per-chunk") {
        Some(v) => {
          let parsed : Result[Int32, Error] = try Ok(@string.parse_int(v)) catch {
            e => Err(e)
          }
          match parsed {
            Ok(x) => x
            Err(_) => raise CliError::Usage("无效 --records-per-chunk: \{v}")
          }
        }
        None => raise CliError::Usage("split 需要 --records-per-chunk N")
      }
      let prefix = match opt_of(sub, "output") {
        Some(v) => v
        None => raise CliError::Usage("split 需要 -o 输出前缀或目录")
      }
      let chunks = match @api.split_batch(bytes, n, split_mode(opt_of(sub, "mode"))) {
        Ok(c) => c
        Err(e) => raise CliError::Format("分片失败: \{e}")
      }
      let paths = []
      for i in 0..<chunks.length() {
        let idx = if i < 10 { "00\{i}" } else if i < 100 { "0\{i}" } else { "\{i}" }
        let name = "\{prefix}.\{idx}.binpb"
        try @fs.write_bytes_to_file(name, chunks[i]) catch {
          _ => raise CliError::Format("无法写文件: \{name}")
        }
        paths.push(@json.Json::string(name))
      }
      println(
        @json_ext.jobj([
          ("chunks", @json.Json::number(chunks.length().to_double())),
          ("paths", @json.Json::array(paths)),
        ]).stringify(),
      )
      EXIT_USAGE - 2
    }
    "plugin" => {
      if flag_of(sub, "list") {
        println(plugin_manifests_json())
        return EXIT_USAGE - 2
      }
      let name = match opt_of(sub, "plugin") {
        Some(v) => v
        None => raise CliError::Usage("plugin 需要 --plugin ID 或 --list")
      }
      let full_id = match plugin_id_of(name) {
        Some(v) => v
        None => raise CliError::Usage("未知插件: \{name}（可用 --list 查看）")
      }
      let method_name = match opt_of(sub, "method") {
        Some(v) => v
        None => raise CliError::Usage("plugin 需要 --method NAME")
      }
      let payload = if files.length() > 0 { read_input(files[0]) } else { b"" }
      let config = match opt_of(sub, "config") {
        Some(p) => read_input(p)
        None => b""
      }
      let req : @v3.PluginRequest = {
        plugin_id: full_id,
        method_: method_name,
        payload,
        config,
        created_at_ms: 0UL,
        env_entries: [],
      }
      let resp = run_plugin(req)
      if resp.status != @v3.PluginStatus::PLUGIN_STATUS_OK {
        raise CliError::Import("插件调用失败: \{resp.error}")
      }
      match opt_of(sub, "report") {
        Some(rp) => write_output(Some(rp), resp.report, hex)
        None => ()
      }
      if resp.output_bundle.length() > 0 {
        match opt_of(sub, "output") {
          Some(op) => write_output(Some(op), resp.output_bundle, hex)
          None => match opt_of(sub, "report") {
            None => write_output(None, resp.output_bundle, hex)
            Some(_) => ()
          }
        }
      } else {
        match opt_of(sub, "report") {
          Some(_) => ()
          None => write_output(opt_of(sub, "output"), resp.report, hex)
        }
      }
      EXIT_USAGE - 2
    }
    "adapter" => {
      if flag_of(sub, "list") {
        println(@all.adapter_capabilities_json())
        return EXIT_USAGE - 2
      }
      raise CliError::Usage("adapter 需要 --list")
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
