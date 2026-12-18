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
test "decode_embed_lossy_export_option 与 decode_bili_export_options" {
  let lossy = encode_exp({
    ..@v3.AdapterExportOptions::default(),
    embed_mode: Some(@v3.ExportEmbedMode::EXPORT_EMBED_MODE_LOSSY),
  })
  assert_eq(@adapter_api.decode_embed_lossy_export_option("ddplay", lossy), Some(true))

  let with_skip = encode_exp({
    ..@v3.AdapterExportOptions::default(),
    embed_mode: Some(@v3.ExportEmbedMode::EXPORT_EMBED_MODE_EMBED),
    skip_command: Some(false),
  })
  assert_eq(@adapter_api.decode_bili_export_options("bili-xml", with_skip), (Some(false), Some(false)))
  let bad : Result[Bool?, Error] = try Ok(@adapter_api.decode_embed_lossy_export_option("ddplay", with_skip)) catch {
    e => Err(e)
  }
  assert_true(bad is Err(@adapter_api.AdapterError::UnsupportedFeature(_)))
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
