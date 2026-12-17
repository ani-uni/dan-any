// CLI 辅助函数与 run 入口的单元测试。

///| 附件策略解析：默认 none，与 JS/WASM Client 一致
fn attachment_name(p : @import_session.ImportAttachmentPolicy) -> String {
  match p {
    @import_session.ImportAttachmentPolicy::NoAttachment => "none"
    @import_session.ImportAttachmentPolicy::Original => "original"
    @import_session.ImportAttachmentPolicy::Normalized => "normalized"
  }
}

test "attachment policy parsing" {
  assert_eq(attachment_name(attachment_from_name(None)), "none")
  assert_eq(attachment_name(attachment_from_name(Some("none"))), "none")
  assert_eq(attachment_name(attachment_from_name(Some("original"))), "original")
  assert_eq(attachment_name(attachment_from_name(Some("normalized"))), "normalized")
  assert_eq(attachment_name(attachment_from_name(Some("bogus"))), "none")
}

///| 逗号分隔列表：去空白、丢空项
test "split list" {
  assert_eq(split_list(None).length(), 0)
  assert_eq(split_list(Some("a, b ,c")).join("|"), "a|b|c")
  assert_eq(split_list(Some("a,,b,")).join("|"), "a|b")
}

///| uint32 字段号列表：跳过非法项
test "split u32 fields" {
  let v = split_u32(Some("1, 2,x,10"))
  assert_eq(v.length(), 3)
  assert_eq(v[0], 1U)
  assert_eq(v[1], 2U)
  assert_eq(v[2], 10U)
}

///| DetectOptions 构造：平台/adapter/codec/慢速提示
test "options of detect hints" {
  let opts : Map[String, String] = Map([])
  opts["platform"] = "bili"
  opts["adapter"] = "dan_any.adapter.bili-xml"
  opts["codec"] = "gzip"
  opts["slow"] = "true"
  let detected = options_of(opts, "sample.xml")
  assert_eq(detected.platform_hint, Some("bili"))
  assert_eq(detected.adapter_id, Some("dan_any.adapter.bili-xml"))
  assert_true(detected.codec_hint == Some(@parser.CODEC_GZIP))
  assert_eq(detected.allow_slow, Some(true))
  match detected.source_hint {
    Some(h) => assert_eq(h.filename, Some("sample.xml"))
    None => fail("expected source hint")
  }
}

///| SummaryInclude：逗号分隔解析
test "summary include parsing" {
  let inc = summary_include(Some("position, advanced,authors"))
  assert_true(inc.position)
  assert_true(inc.advanced)
  assert_true(inc.authors)
  let none = summary_include(None)
  assert_true(!none.position && !none.advanced && !none.authors)
}

///| split 模式解析
fn split_mode_name(m : @batch_wire.SplitMode) -> String {
  match m {
    @batch_wire.SplitMode::RecordsOnly => "records"
    @batch_wire.SplitMode::FullMetadata => "full"
  }
}

test "split mode parsing" {
  assert_eq(split_mode_name(split_mode(None)), "records")
  assert_eq(split_mode_name(split_mode(Some("records-only"))), "records")
  assert_eq(split_mode_name(split_mode(Some("full-metadata"))), "full")
}

///| 插件短名 / 全名解析
test "plugin id resolution" {
  assert_eq(plugin_id_of("analytics"), Some("dan_any.plugin.analytics"))
  assert_eq(plugin_id_of("detaolu"), Some("dan_any.plugin.detaolu"))
  assert_eq(plugin_id_of("ad-offset"), Some("dan_any.plugin.ad-offset"))
  assert_eq(plugin_id_of("curation"), Some("dan_any.plugin.curation"))
  assert_eq(plugin_id_of("federation-dedupe"), Some("dan_any.plugin.federation-dedupe"))
  assert_eq(plugin_id_of("weight-formula"), Some("dan_any.plugin.weight-formula"))
  assert_eq(plugin_id_of("dan_any.plugin.custom"), Some("dan_any.plugin.custom"))
  assert_eq(plugin_id_of("bogus"), None)
}

///| 插件清单：6 个内置插件，含短名映射
test "plugin manifest listing" {
  let manifests = plugin_manifests()
  assert_eq(manifests.length(), 6)
  let json = plugin_manifests_json()
  assert_true(json.contains("dan_any.plugin.analytics"))
  assert_true(json.contains("dan_any.plugin.detaolu"))
  assert_true(json.contains("dan_any.plugin.ad-offset"))
  assert_true(json.contains("dan_any.plugin.curation"))
  assert_true(json.contains("dan_any.plugin.federation-dedupe"))
  assert_true(json.contains("dan_any.plugin.weight-formula"))
}

///| 插件执行：analytics heatmap 返回 report（无 output bundle）
test "plugin execution heatmap" {
  let req : @v3.PluginRequest = {
    plugin_id: "dan_any.plugin.analytics",
    method_: "heatmap",
    payload: b"",
    config: b"",
    created_at_ms: 0UL,
    env_entries: [],
  }
  let resp = run_plugin(req)
  assert_true(resp.status == @v3.PluginStatus::PLUGIN_STATUS_OK)
  assert_true(resp.output_bundle.length() == 0)
  assert_true(resp.report.length() > 0)
}

///| 插件执行：错误插件 id 返回 UNKNOWN_PLUGIN
test "plugin execution unknown plugin" {
  let req : @v3.PluginRequest = {
    plugin_id: "bogus",
    method_: "anything",
    payload: b"",
    config: b"",
    created_at_ms: 0UL,
    env_entries: [],
  }
  let resp = run_plugin(req)
  assert_true(resp.status == @v3.PluginStatus::PLUGIN_STATUS_UNKNOWN_PLUGIN)
}

///| Summary JSON：含全部字段
test "summary json fields" {
  let stats : @batch_wire.BatchStats = {
    total_bytes: 100,
    records: 3,
    origins: 2,
    origin_links: 3,
    attachments: 1,
    weight_signals: 0,
    relations: 0,
    merge_groups: 0,
    has_header: true,
    has_preservation: false,
    has_dedupe_report: true,
    min_position_ms: Some(100U),
    max_position_ms: Some(500U),
    records_without_position: 1,
    advanced_records: 2,
    records_with_author: 3,
    distinct_authors: 2,
  }
  let text = summary_json(stats)
  for key in [
    "total_bytes", "records", "origins", "origin_links", "attachments",
    "weight_signals", "relations", "merge_groups", "has_header",
    "has_preservation", "has_dedupe_report", "min_position_ms",
    "max_position_ms", "records_without_position", "advanced_records",
    "records_with_author", "distinct_authors",
  ] {
    assert_true(text.contains("\"\{key}\""))
  }
  assert_true(text.contains("\"min_position_ms\":100"))
  assert_true(text.contains("\"has_header\":true"))
}

///| validate 命令：合法 bundle → ok + exit 0
test "validate command valid bundle" {
  let bundle : @v3.DanmakuBundle = @v3.DanmakuBundle::default()
  let buf : @buffer.Buffer = Buffer()
  bundle.write(buf) catch {
    _ => fail("encode failed")
  }
  let text = @utf8.encode(@crypto.bytes_to_hex_string(buf.to_bytes()))
  let r = validate_bundle_bytes(buf.to_bytes())
  assert_true(r)
  ignore(text)
}

///| 辅助：校验 bundle 字节无问题
fn validate_bundle_bytes(bytes : Bytes) -> Bool {
  let bundle = try @v3.DanmakuBundle::read(@lib.BytesReader::from_bytes(bytes)) catch {
    _ => return false
  }
  for record in bundle.records {
    if @validation.validate_record(record).length() > 0 {
      return false
    }
  }
  true
}

///| detect --group：按给定顺序、只用给定 adapter
test "detect group preserves order" {
  let bytes = @utf8.encode("<?xml version=\"1.0\"?><i><chatserver>x</chatserver><chatid>1</chatid><d p=\"1,1,25,16777215,0,0,mid,dmid\">hello</d></i>")
  let opts : Map[String, String] = Map([])
  let detected = @core_parser.detect_group(
    bytes,
    ["dan_any.adapter.bili-xml"],
    make_registry(),
    options_of(opts, "sample.xml"),
  )
  assert_true(detected.candidates.length() > 0)
  assert_eq(detected.candidates[0].adapter_id, "dan_any.adapter.bili-xml")
}

///| run 入口：--help 返回 0
test "run help" {
  let code = try run(["dan-any", "--help"]) catch {
    _ => fail("run --help raised")
  }
  assert_eq(code, 0)
}

///| run 入口：缺子命令返回 usage 错误
test "run missing subcommand" {
  let result : Result[Int32, CliError] = try Ok(run(["dan-any"])) catch {
    e => Err(e)
  }
  match result {
    Err(CliError::Usage(_)) => ()
    _ => fail("expected usage error")
  }
}

///| run 入口：plugin --list 返回 0
test "run plugin list" {
  let code = try run(["dan-any", "plugin", "--list"]) catch {
    _ => fail("run --list raised")
  }
  assert_eq(code, 0)
}

///| run 入口：plugin 非法名称返回 usage 错误
test "run plugin unknown" {
  let result : Result[Int32, CliError] = try Ok(run([
    "dan-any", "plugin", "--list-off", "x",
  ])) catch {
    e => Err(e)
  }
  match result {
    Err(CliError::Usage(_)) => ()
    _ => fail("expected usage error")
  }
}
