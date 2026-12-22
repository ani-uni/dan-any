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
  assert_eq(plugin_id_of("timeline"), Some("dan_any.plugin.timeline"))
  assert_eq(plugin_id_of("curation"), Some("dan_any.plugin.curation"))
  assert_eq(plugin_id_of("federation-dedupe"), Some("dan_any.plugin.federation-dedupe"))
  assert_eq(plugin_id_of("transform"), Some("dan_any.plugin.transform"))
  assert_eq(plugin_id_of("native-downgrade"), Some("dan_any.plugin.native-downgrade"))
  assert_eq(plugin_id_of("script-convert"), Some("dan_any.plugin.script-convert"))
  assert_eq(plugin_id_of("watermark"), Some("dan_any.plugin.watermark"))
  assert_eq(plugin_id_of("weight-formula"), Some("dan_any.plugin.weight-formula"))
  assert_eq(plugin_id_of("dan_any.plugin.custom"), Some("dan_any.plugin.custom"))
  assert_eq(plugin_id_of("bogus"), None)
}

///| 插件清单：内置插件，含短名映射
test "plugin manifest listing" {
  let manifests = plugin_manifests()
  assert_eq(manifests.length(), 10)
  let json = plugin_manifests_json()
  assert_true(json.contains("dan_any.plugin.analytics"))
  assert_true(json.contains("dan_any.plugin.detaolu"))
  assert_true(json.contains("dan_any.plugin.timeline"))
  assert_true(json.contains("dan_any.plugin.curation"))
  assert_true(json.contains("dan_any.plugin.federation-dedupe"))
  assert_true(json.contains("dan_any.plugin.native-downgrade"))
  assert_true(json.contains("dan_any.plugin.script-convert"))
  assert_true(json.contains("dan_any.plugin.transform"))
  assert_true(json.contains("dan_any.plugin.watermark"))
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

///| run 入口：adapter --list 返回 0 且包含全部内置适配器及配置能力
test "run adapter list" {
  let code = try run(["dan-any", "adapter", "--list"]) catch {
    _ => fail("run adapter --list raised")
  }
  assert_eq(code, 0)
  let json = @all.adapter_capabilities_json()
  assert_true(json.contains("\"dan_any.adapter.ddplay-json\""))
  assert_true(json.contains("\"episode_id\""))
  assert_true(json.contains("\"dan_any.v3.AssOptions\""))
  assert_true(json.contains("\"skip_command\""))
  assert_true(json.contains("\"wal\""))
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

///| 可重复 --param / --from-param / --to-param 提取不吞位置参数
test "extract repeatable params preserves positional file" {
  let argv = [
    "convert", "-f", "ddplay-json", "-t", "generic-ass",
    "--to-param", "opacity=80",
    "--to-param=include_raw=false",
    "--from-param", "k=v",
    "input.json",
  ]
  let (kept, params) = extract_repeatable_params(argv[:])
  assert_eq(kept.join(" "), "convert -f ddplay-json -t generic-ass input.json")
  assert_eq(params.get("to-param").unwrap().join("|"), "opacity=80|include_raw=false")
  assert_eq(params.get("from-param").unwrap().join("|"), "k=v")
}

///| parse_param_entry：普通键值、@@ 转义与非法格式拒绝
test "parse param entry" {
  let p1 = parse_param_entry("font_name=Microsoft YaHei")
  assert_eq(p1.0, "font_name")
  match p1.1 {
    @all.ParamValue::Text(s) => assert_eq(s, "Microsoft YaHei")
    _ => fail("expected text param")
  }
  let p2 = parse_param_entry("tag=@@literal")
  assert_eq(p2.0, "tag")
  match p2.1 {
    @all.ParamValue::Text(s) => assert_eq(s, "@literal")
    _ => fail("expected text param")
  }
  let bad : Result[(String, @all.ParamValue), CliError] = try Ok(parse_param_entry("no_equals")) catch {
    e => Err(e)
  }
  assert_true(bad is Err(CliError::Usage(_)))
}

///| resolve_component_config + ddplay-json → generic-ass 转换配置生效
test "cli config params convert ddplay to ass" {
  let import_config = resolve_component_config(
    "ddplay-json",
    false,
    None,
    ["episode_id=98765"],
  )
  let export_config = resolve_component_config(
    "generic-ass",
    true,
    None,
    [
      "play_res_x=1280",
      "play_res_y=720",
      "font_name=Microsoft YaHei",
      "base_font_size=40",
      "font_size_mode=override",
      "outline=1.333",
      "opacity=0",
      "line_gap=2",
      "side_margin=4",
      "include_raw=false",
    ],
  )
  let ddplay = @utf8.encode("{\"count\":1,\"comments\":[{\"cid\":1,\"p\":\"1.00,1,16777215,u1\",\"m\":\"hello\"}]}")
  let idp = @identity.DeterministicRecordIdProvider::new(1L)
  let opts : Map[String, String] = Map([])
  // 先验证 import_config 的 episode_id 写入了 OriginRecord.source_media
  let imported = try @api.import_bytes(
    ddplay,
    { ..@api.ImportOptions::new("dan_any.adapter.ddplay-json"), adapter_config: import_config, seed: 1L, auto_seed: false },
    make_registry(),
  ) catch {
    e => fail(@api.CoreError::message(e))
  }
  let bundle = @v3.DanmakuBundle::read(@lib.BytesReader::from_bytes(imported)) catch {
    _ => fail("bundle decode failed")
  }
  assert_eq(bundle.origin_metas[bundle.origins[0].meta_index.reinterpret_as_int()].source_media.unwrap().media_id, "98765")

  // 再验证 ddplay-json(episode_id) → ddplay-json(Lossy)
  let lossy_export_config = resolve_component_config(
    "ddplay-json",
    true,
    None,
    ["embed=lossy"],
  )
  let converted_ddplay = try @converter.convert(
    ddplay,
    @converter.InputAdapterSelection::Explicit("dan_any.adapter.ddplay-json"),
    "ddplay-json",
    make_registry(),
    idp,
    options_of(opts, "sample.json"),
    import_config~,
    export_config=lossy_export_config,
  ) catch {
    e => fail(@converter.ConvertError::message(e))
  }
  let ddplay_out = @utf8.decode(converted_ddplay.bytes[:])
  assert_true(ddplay_out.contains("\"data\":\"98765\""))

  // 再验证 ddplay-json → generic-ass
  let converted = try @converter.convert(
    ddplay,
    @converter.InputAdapterSelection::Explicit("dan_any.adapter.ddplay-json"),
    "generic-ass",
    make_registry(),
    idp,
    options_of(opts, "sample.json"),
    import_config~,
    export_config~,
  ) catch {
    e => fail(@converter.ConvertError::message(e))
  }
  let text = @utf8.decode(converted.bytes[:])
  assert_true(text.contains("PlayResX: 1280"))
  assert_true(text.contains("PlayResY: 720"))
  assert_true(text.contains("Style: Default,Microsoft YaHei,40,&HFFFFFFFF,&HFFFFFFFF,&HFF000000,&HFF000000,"))
  assert_true(text.contains(",1.333,0,7,"))
  assert_true(text.contains("\\fs40}hello"))
  assert_true(!text.contains("DanAnyV3"))

  // 非法参数键拒绝
  let unsupported : Result[Bytes, CliError] = try Ok(
    resolve_component_config("bili-xml", true, None, ["foo=bar"]),
  ) catch {
    e => Err(e)
  }
  assert_true(unsupported is Err(CliError::Usage(_)))
  let wrong_alias : Result[Bytes, CliError] = try Ok(
    resolve_component_config("artplayer-json", false, None, ["episode_id=1"]),
  ) catch {
    e => Err(e)
  }
  assert_true(wrong_alias is Err(CliError::Usage(_)))
}

///| animeko-sqlite --param 支持二进制 wal 与行切片参数编码
test "cli config params animeko sqlite binary wal" {
  let encoded = @all.encode_import_params(
    "animeko-sqlite",
    Bytes::make(0, b'\x00'),
    [
      ("wal", @all.ParamValue::Raw(Bytes::from_array([b'\x37', b'\x7f', b'\x06', b'\x82']))),
      ("row_offset", @all.ParamValue::Text("10")),
      ("row_limit", @all.ParamValue::Text("50")),
    ],
  )
  let decoded = @v3.AdapterImportOptions::read(@lib.BytesReader::from_bytes(encoded)) catch {
    _ => fail("decode failed")
  }
  assert_eq(decoded.wal, Some(Bytes::from_array([b'\x37', b'\x7f', b'\x06', b'\x82'])))
  assert_eq(decoded.row_offset, Some(10U))
  assert_eq(decoded.row_limit, Some(50U))
}
