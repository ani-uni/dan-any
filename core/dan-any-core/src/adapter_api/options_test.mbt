// 通用配置解码与能力校验测试。

///|
fn encode_imp(o : @v3.AdapterImportOptions) -> Bytes {
  let buf : @buffer.Buffer = Buffer()
  ignore(try { o.write(buf); Ok(()) } catch { e => Err(e) })
  buf.to_bytes()
}

///|
fn encode_exp(o : @v3.AdapterExportOptions) -> Bytes {
  let buf : @buffer.Buffer = Buffer()
  ignore(try { o.write(buf); Ok(()) } catch { e => Err(e) })
  buf.to_bytes()
}

///|
test "decode_media_id_import_option：接受 media_id，拒绝 wal" {
  let ok = encode_imp({
    ..@v3.AdapterImportOptions::default(),
    media_id: Some("12345"),
  })
  assert_eq(@adapter_api.decode_media_id_import_option("ddplay", ok), Some("12345"))
  assert_eq(@adapter_api.decode_media_id_import_option("ddplay", Bytes::make(0, b'\x00')), None)

  let bad = encode_imp({
    ..@v3.AdapterImportOptions::default(),
    wal: Some(b"wal"),
  })
  let r : Result[String?, Error] = try Ok(@adapter_api.decode_media_id_import_option("ddplay", bad)) catch {
    e => Err(e)
  }
  assert_true(r is Err(@adapter_api.AdapterError::UnsupportedFeature(_)))
}

///|
test "decode_embed_policy_export_option：Embed/Lossy/Pure 与字段拒绝" {
  let embed = encode_exp({
    ..@v3.AdapterExportOptions::default(),
    embed_mode: Some(@v3.ExportEmbedMode::EXPORT_EMBED_MODE_EMBED),
  })
  assert_eq(
    @adapter_api.decode_embed_policy_export_option("ddplay", embed),
    Some(@adapter_api.ExportEmbedPolicy::Embed),
  )

  let lossy = encode_exp({
    ..@v3.AdapterExportOptions::default(),
    embed_mode: Some(@v3.ExportEmbedMode::EXPORT_EMBED_MODE_LOSSY),
  })
  assert_eq(
    @adapter_api.decode_embed_policy_export_option("ddplay", lossy),
    Some(@adapter_api.ExportEmbedPolicy::Lossy),
  )

  let pure = encode_exp({
    ..@v3.AdapterExportOptions::default(),
    embed_mode: Some(@v3.ExportEmbedMode::EXPORT_EMBED_MODE_NONE),
  })
  assert_eq(
    @adapter_api.decode_embed_policy_export_option("ddplay", pure),
    Some(@adapter_api.ExportEmbedPolicy::Pure),
  )
  assert_eq(
    @adapter_api.decode_embed_policy_export_option("ddplay", Bytes::make(0, b'\x00')),
    None,
  )

  let with_skip = encode_exp({
    ..@v3.AdapterExportOptions::default(),
    embed_mode: Some(@v3.ExportEmbedMode::EXPORT_EMBED_MODE_EMBED),
    skip_command: Some(false),
  })
  let bad : Result[@adapter_api.ExportEmbedPolicy?, Error] = try Ok(@adapter_api.decode_embed_policy_export_option("ddplay", with_skip)) catch {
    e => Err(e)
  }
  assert_true(bad is Err(@adapter_api.AdapterError::UnsupportedFeature(_)))

  let with_legacy = encode_exp({
    ..@v3.AdapterExportOptions::default(),
    bili_xml_legacy_p8: Some(true),
  })
  let bad_legacy : Result[@adapter_api.ExportEmbedPolicy?, Error] = try Ok(@adapter_api.decode_embed_policy_export_option("ddplay", with_legacy)) catch {
    e => Err(e)
  }
  assert_true(bad_legacy is Err(@adapter_api.AdapterError::UnsupportedFeature(_)))

  let with_color_v2 = encode_exp({
    ..@v3.AdapterExportOptions::default(),
    ddplay_emit_color_v2: Some(true),
  })
  let bad_color : Result[@adapter_api.ExportEmbedPolicy?, Error] = try Ok(@adapter_api.decode_embed_policy_export_option("ddplay", with_color_v2)) catch {
    e => Err(e)
  }
  assert_true(bad_color is Err(@adapter_api.AdapterError::UnsupportedFeature(_)))
}

///|
test "decode_bili_export_options：Pure 与拒绝新字段" {
  let with_skip = encode_exp({
    ..@v3.AdapterExportOptions::default(),
    embed_mode: Some(@v3.ExportEmbedMode::EXPORT_EMBED_MODE_EMBED),
    skip_command: Some(false),
  })
  assert_eq(
    @adapter_api.decode_bili_export_options("bili-pb", with_skip),
    (Some(@adapter_api.ExportEmbedPolicy::Embed), Some(false)),
  )

  let pure = encode_exp({
    ..@v3.AdapterExportOptions::default(),
    embed_mode: Some(@v3.ExportEmbedMode::EXPORT_EMBED_MODE_NONE),
    skip_command: Some(true),
  })
  assert_eq(
    @adapter_api.decode_bili_export_options("bili-pb", pure),
    (Some(@adapter_api.ExportEmbedPolicy::Pure), Some(true)),
  )

  let with_legacy = encode_exp({
    ..@v3.AdapterExportOptions::default(),
    bili_xml_legacy_p8: Some(true),
  })
  let r1 : Result[( @adapter_api.ExportEmbedPolicy?, Bool?), Error] = try Ok(@adapter_api.decode_bili_export_options("bili-pb", with_legacy)) catch {
    e => Err(e)
  }
  assert_true(r1 is Err(@adapter_api.AdapterError::UnsupportedFeature(_)))

  let with_color = encode_exp({
    ..@v3.AdapterExportOptions::default(),
    ddplay_emit_color_v2: Some(false),
  })
  let r2 : Result[( @adapter_api.ExportEmbedPolicy?, Bool?), Error] = try Ok(@adapter_api.decode_bili_export_options("bili-pb", with_color)) catch {
    e => Err(e)
  }
  assert_true(r2 is Err(@adapter_api.AdapterError::UnsupportedFeature(_)))
}

///|
test "decode_bili_xml_export_options：legacy_p8 与拒绝 ddplay 字段" {
  let ok = encode_exp({
    ..@v3.AdapterExportOptions::default(),
    embed_mode: Some(@v3.ExportEmbedMode::EXPORT_EMBED_MODE_NONE),
    skip_command: Some(false),
    bili_xml_legacy_p8: Some(true),
  })
  assert_eq(
    @adapter_api.decode_bili_xml_export_options("bili-xml", ok),
    (Some(@adapter_api.ExportEmbedPolicy::Pure), Some(false), Some(true)),
  )

  let with_color = encode_exp({
    ..@v3.AdapterExportOptions::default(),
    ddplay_emit_color_v2: Some(true),
  })
  let r : Result[( @adapter_api.ExportEmbedPolicy?, Bool?, Bool?), Error] = try Ok(@adapter_api.decode_bili_xml_export_options("bili-xml", with_color)) catch {
    e => Err(e)
  }
  assert_true(r is Err(@adapter_api.AdapterError::UnsupportedFeature(_)))
}

///|
test "decode_ddplay_export_options：emit_color_v2 与拒绝 skip_command" {
  let ok = encode_exp({
    ..@v3.AdapterExportOptions::default(),
    embed_mode: Some(@v3.ExportEmbedMode::EXPORT_EMBED_MODE_NONE),
    ddplay_emit_color_v2: Some(true),
  })
  assert_eq(
    @adapter_api.decode_ddplay_export_options("ddplay-json", ok),
    (Some(@adapter_api.ExportEmbedPolicy::Pure), Some(true)),
  )

  let with_skip = encode_exp({
    ..@v3.AdapterExportOptions::default(),
    skip_command: Some(false),
  })
  let r1 : Result[( @adapter_api.ExportEmbedPolicy?, Bool?), Error] = try Ok(@adapter_api.decode_ddplay_export_options("ddplay-json", with_skip)) catch {
    e => Err(e)
  }
  assert_true(r1 is Err(@adapter_api.AdapterError::UnsupportedFeature(_)))

  let with_legacy = encode_exp({
    ..@v3.AdapterExportOptions::default(),
    bili_xml_legacy_p8: Some(true),
  })
  let r2 : Result[( @adapter_api.ExportEmbedPolicy?, Bool?), Error] = try Ok(@adapter_api.decode_ddplay_export_options("ddplay-json", with_legacy)) catch {
    e => Err(e)
  }
  assert_true(r2 is Err(@adapter_api.AdapterError::UnsupportedFeature(_)))
}

///|
test "decode_default_domain / decode_title 拒绝新字段" {
  let legacy = encode_exp({
    ..@v3.AdapterExportOptions::default(),
    bili_xml_legacy_p8: Some(true),
  })
  let r1 : Result[String?, Error] = try Ok(@adapter_api.decode_default_domain_export_option("v2", legacy)) catch {
    e => Err(e)
  }
  let r2 : Result[String?, Error] = try Ok(@adapter_api.decode_title_export_option("v3", legacy)) catch {
    e => Err(e)
  }
  assert_true(r1 is Err(@adapter_api.AdapterError::UnsupportedFeature(_)))
  assert_true(r2 is Err(@adapter_api.AdapterError::UnsupportedFeature(_)))

  let color = encode_exp({
    ..@v3.AdapterExportOptions::default(),
    ddplay_emit_color_v2: Some(false),
  })
  let r3 : Result[String?, Error] = try Ok(@adapter_api.decode_default_domain_export_option("v2", color)) catch {
    e => Err(e)
  }
  let r4 : Result[String?, Error] = try Ok(@adapter_api.decode_title_export_option("v3", color)) catch {
    e => Err(e)
  }
  assert_true(r3 is Err(@adapter_api.AdapterError::UnsupportedFeature(_)))
  assert_true(r4 is Err(@adapter_api.AdapterError::UnsupportedFeature(_)))
}

///|
test "decode_import_options / decode_export_options：非法 protobuf 报 MalformedInput" {
  let junk = Bytes::from_array([b'\xFF', b'\xFF', b'\xFF', b'\xFF', b'\xFF', b'\xFF', b'\xFF', b'\xFF', b'\xFF', b'\xFF', b'\xFF'])
  let r1 : Result[@v3.AdapterImportOptions, Error] = try Ok(@adapter_api.decode_import_options(junk)) catch {
    e => Err(e)
  }
  let r2 : Result[@v3.AdapterExportOptions, Error] = try Ok(@adapter_api.decode_export_options(junk)) catch {
    e => Err(e)
  }
  assert_true(r1 is Err(@adapter_api.AdapterError::MalformedInput(_)))
  assert_true(r2 is Err(@adapter_api.AdapterError::MalformedInput(_)))
}
