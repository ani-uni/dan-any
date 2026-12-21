// 各平台适配器/转换器统一配置通道端到端单元测试。

///|
fn encode_imp_opts(o : @v3.AdapterImportOptions) -> Bytes {
  let buf : @buffer.Buffer = Buffer()
  ignore(try { o.write(buf); Ok(()) } catch { e => Err(e) })
  buf.to_bytes()
}

///|
fn encode_exp_opts(o : @v3.AdapterExportOptions) -> Bytes {
  let buf : @buffer.Buffer = Buffer()
  ignore(try { o.write(buf); Ok(()) } catch { e => Err(e) })
  buf.to_bytes()
}

///|
test "ddplay-json：import_bytes_with_config 注入 media_id 影响 source_media/origin_id/导出 data" {
  let reg = make_registry()
  let adapter = reg.get("dan_any.adapter.ddplay-json").unwrap()
  let transformer = reg.get_transformer("dan_any.transformer.ddplay-json").unwrap()
  let raw = @utf8.encode("{\"count\":1,\"comments\":[{\"cid\":101,\"p\":\"1.50,1,16777215,u1\",\"m\":\"hi\"}]}")
  let idp = @identity.DeterministicRecordIdProvider::new(1L)

  let b_def = adapter.import_bytes_with_config(raw, idp, Bytes::make(0, b'\x00'))
  let cfg = encode_imp_opts({ ..@v3.AdapterImportOptions::default(), media_id: Some("10086") })
  let b_ep = adapter.import_bytes_with_config(raw, idp, cfg)

  assert_eq(b_def.origin_metas[b_def.origins[0].meta_index.reinterpret_as_int()].source_media.unwrap().media_id, "0")
  assert_eq(b_ep.origin_metas[b_ep.origins[0].meta_index.reinterpret_as_int()].source_media.unwrap().media_id, "10086")
  assert_true(b_def.origins[0].id != b_ep.origins[0].id)

  let out = @utf8.decode(transformer.export_bytes_with_config(b_ep, Bytes::make(0, b'\x00'))[:])
  assert_true(out.contains("\"data\":\"10086\""))
}

///|
test "artplayer-json / xigua-json：export_bytes_with_config 切换 Embed 与 Lossy" {
  let reg = make_registry()
  let ddplay_adapter = reg.get("dan_any.adapter.ddplay-json").unwrap()
  let idp = @identity.DeterministicRecordIdProvider::new(2L)
  let raw = @utf8.encode("{\"count\":1,\"comments\":[{\"cid\":1,\"p\":\"2.00,1,16777215,u1\",\"m\":\"cross\"}]}")
  let bundle = ddplay_adapter.import_bytes(raw, idp)

  let lossy_cfg = encode_exp_opts({
    ..@v3.AdapterExportOptions::default(),
    embed_mode: Some(@v3.ExportEmbedMode::EXPORT_EMBED_MODE_LOSSY),
  })

  // EmbedMode 族：artplayer-json
  let art = reg.get_transformer("dan_any.transformer.artplayer-json").unwrap()
  let art_embed = @utf8.decode(art.export_bytes_with_config(bundle, Bytes::make(0, b'\x00'))[:])
  let art_lossy = @utf8.decode(art.export_bytes_with_config(bundle, lossy_cfg)[:])
  assert_true(!art_embed.contains("\"dan_any\":\"lossy\""))
  assert_true(art_lossy.contains("\"dan_any\":\"lossy\""))

  // ExportPolicy 族：xigua-json
  let xigua = reg.get_transformer("dan_any.transformer.xigua-json").unwrap()
  let xigua_embed = @utf8.decode(xigua.export_bytes_with_config(bundle, Bytes::make(0, b'\x00'))[:])
  let xigua_lossy = @utf8.decode(xigua.export_bytes_with_config(bundle, lossy_cfg)[:])
  assert_true(!xigua_embed.contains("\"dan_any\":\"lossy\""))
  assert_true(xigua_lossy.contains("\"dan_any\":\"lossy\""))
}

///|
test "bili-xml：export_bytes_with_config 支持 embed_mode 与 skip_command" {
  let reg = make_registry()
  let ddplay_adapter = reg.get("dan_any.adapter.ddplay-json").unwrap()
  let bili_xml = reg.get_transformer("dan_any.transformer.bili-xml").unwrap()
  let idp = @identity.DeterministicRecordIdProvider::new(3L)
  let raw = @utf8.encode("{\"count\":1,\"comments\":[{\"cid\":1,\"p\":\"2.00,1,16777215,u1\",\"m\":\"bili\"}]}")
  let bundle = ddplay_adapter.import_bytes(raw, idp)

  let cfg = encode_exp_opts({
    ..@v3.AdapterExportOptions::default(),
    embed_mode: Some(@v3.ExportEmbedMode::EXPORT_EMBED_MODE_LOSSY),
    skip_command: Some(false),
  })
  let out = @utf8.decode(bili_xml.export_bytes_with_config(bundle, cfg)[:])
  assert_true(out.contains("dan_any=\"lossy\""))
}

///|
test "danuni-v3-bundle：import instance_id 与 export title" {
  let reg = make_registry()
  let adapter = reg.get("dan_any.adapter.danuni-v3-bundle").unwrap()
  let transformer = reg.get_transformer("dan_any.transformer.danuni-v3-bundle").unwrap()
  let ddplay = reg.get("dan_any.adapter.ddplay-json").unwrap()
  let idp = @identity.DeterministicRecordIdProvider::new(4L)
  let bundle = ddplay.import_bytes(
    @utf8.encode("{\"count\":1,\"comments\":[{\"cid\":1,\"p\":\"1.00,1,16777215,u1\",\"m\":\"v3\"}]}"),
    idp,
  )

  let title_cfg = encode_exp_opts({
    ..@v3.AdapterExportOptions::default(),
    title: Some("EP01"),
  })
  let exported = transformer.export_bytes_with_config(bundle, title_cfg)
  let inst_cfg = encode_imp_opts({
    ..@v3.AdapterImportOptions::default(),
    instance_id: Some("node-a"),
  })
  let back = adapter.import_bytes_with_config(exported, idp, inst_cfg)
  assert_eq(back.header.unwrap().title, Some("EP01"))
  assert_true(
    back.origin_metas[back.origins[0].meta_index.reinterpret_as_int()].extensions.any(fn(e) { e.payload_type == "dan_any.instance_id" }),
  )
}
