// 通用分隔文本适配器/转换器测试。

///|
fn test_encode_imp_opts(o : @v3.AdapterImportOptions) -> Bytes {
  let buf : @buffer.Buffer = Buffer()
  ignore(try {
    o.write(buf)
    Ok(())
  } catch {
    e => Err(e)
  })
  buf.to_bytes()
}

///|
fn test_detect_bytes(bytes : Bytes) -> Bool {
  let adapter : &@adapter_api.DanmakuAdapter = DelimitedAdapter::new()
  adapter.detect(bytes)
}

///|
fn test_detect_text(text : String) -> Bool {
  test_detect_bytes(@utf8.encode(text))
}

///|
test "delimited：元信息与 CSV 导入字段映射" {
  let adapter : &@adapter_api.DanmakuAdapter = DelimitedAdapter::new()
  let info = adapter.info()
  assert_eq(info.id, "dan_any.adapter.generic-delimited")
  assert_eq(info.platform, "generic")
  assert_eq(info.carrier, "delimited")
  assert_eq(info.format_string(), "generic.delimited")
  let transformer : &@adapter_api.DanmakuTransformer = DelimitedTransformer::new()
  let tinfo = transformer.info()
  assert_eq(tinfo.id, "dan_any.transformer.generic-delimited")
  assert_eq(tinfo.platform, "generic")
  assert_eq(tinfo.carrier, "delimited")
  assert_eq(tinfo.format_string(), "generic.delimited")

  let raw = "12.5,hello\n0,first\n3.25,with,comma\n"
  let bytes = @utf8.encode(raw)
  let idp = @identity.DeterministicRecordIdProvider::new(1L)
  assert_true(adapter.detect(bytes))
  let batch = adapter.import_bytes(bytes, idp)
  assert_eq(batch.records.length(), 3)
  assert_eq(batch.origins.length(), 3)
  assert_eq(batch.origin_links.length(), 3)
  assert_eq(batch.weight_signals.length(), 0)
  let d0 = batch.records[0].data.unwrap()
  assert_eq(d0.time.unwrap().position_ms, 12500U)
  assert_true(d0.author is None)
  assert_true(d0.classification is None)
  assert_true(d0.send_time is None)
  let app0 = d0.appearance.unwrap()
  assert_eq(app0.placement, @v3.Placement::PLACEMENT_SCROLL_RTL)
  let f0 = app0.font.unwrap()
  assert_true(f0.size_px is None)
  assert_eq(f0.color_argb, Some(0xFFFFFFFFU))
  assert_true(f0.opacity is None)
  assert_true(f0.bold is None)
  assert_true(f0.gradient is None)
  assert_eq(d0.content.unwrap().body, @v3.DanmakuContent_Body::Text("hello"))
  assert_eq(batch.records[1].data.unwrap().time.unwrap().position_ms, 0U)
  assert_eq(
    batch.records[1].data.unwrap().content.unwrap().body,
    @v3.DanmakuContent_Body::Text("first"),
  )
  assert_eq(batch.records[2].data.unwrap().time.unwrap().position_ms, 3250U)
  assert_eq(
    batch.records[2].data.unwrap().content.unwrap().body,
    @v3.DanmakuContent_Body::Text("with,comma"),
  )
  let o0 = batch.origins[0]
  let origin_tracker = @identity.DigestOriginTracker::new()
  assert_eq(
    o0.id,
    @identity.origin_id_v1(
      "generic",
      danmaku_id=origin_tracker.next_fallback_danmaku_id(
        batch.records[0].content_digest.unwrap(),
      ),
    ),
  )
  assert_eq(@json_ext.origin_platform(batch.origin_metas, o0), "generic")
  assert_eq(@json_ext.origin_format(batch.origin_metas, o0), "generic.delimited")
  assert_true(@json_ext.origin_source_media(batch.origin_metas, o0) is None)
  assert_true(o0.source_danmaku is None)
  assert_true(o0.source_author is None)
  assert_eq(@json_ext.origin_adapter_id(batch.origin_metas, o0), "dan_any.adapter.generic-delimited")
  assert_eq(@json_ext.origin_adapter_version(batch.origin_metas, o0), "0.1.0")
  assert_true(o0.imported_at_ms is None)
  assert_true(o0.extensions.is_empty())
  let fidelity = @json_ext.origin_fidelity(batch.origin_metas, o0).unwrap()
  assert_eq(fidelity.byte_fidelity, @v3.FIDELITY_EXACT_BYTE)
  assert_eq(fidelity.semantic_fidelity, @v3.FIDELITY_EXACT_SEMANTIC)
  guard! batch.origin_links[0].origins[0].locator is Some(loc0)
  guard! loc0.locator is @v3.RecordLocator_Locator::Ordinal(i0)
  assert_eq(i0, 0U)
  guard! batch.origin_links[2].origins[0].locator is Some(loc2)
  guard! loc2.locator is @v3.RecordLocator_Locator::Ordinal(i2)
  assert_eq(i2, 2U)
  assert_eq(batch.attachments.length(), 1)
  assert_eq(batch.attachments[0].data, bytes)
  assert_eq(
    batch.attachments[0].sha256,
    Bytes::from_array(@crypto.sha256(bytes)),
  )
  let preservation = batch.preservation.unwrap()
  assert_eq(preservation.field_losses.length(), 0)
  assert_true(preservation.note is Some(_))
  for r in batch.records {
    assert_eq(@validation.validate_record(r).length(), 0)
  }
}

///|
test "delimited：TSV/管道符优先级、BOM、注释与时间格式/FieldLoss" {
  let body = "# header\n\n1\tfoo, bar\n2.5|pipe|text\n3\twith|pipe\n00:01:02,500,comma-ms\n01:02.500,mmss\n1:02:03.5,hhmmss-frac\n1:02:03,hhmmss\nbad,oops\n4\n5,   \n-1,neg\n0:00:60.000,sec60\n1:2:3:4,too-many\n6,ok\n"
  let sb = StringBuilder()
  sb.write_char((0xFEFF).unsafe_to_char())
  sb.write_string(body)
  let text = sb.to_string()
  let bytes = @utf8.encode(text)
  let idp = @identity.DeterministicRecordIdProvider::new(2L)
  let adapter : &@adapter_api.DanmakuAdapter = DelimitedAdapter::new()
  let batch = adapter.import_bytes(bytes, idp)
  assert_eq(batch.records.length(), 8)
  let expected_texts : Array[String] = [
    "foo, bar",
    "pipe|text",
    "with|pipe",
    "comma-ms",
    "mmss",
    "hhmmss-frac",
    "hhmmss",
    "ok",
  ]
  let expected_times : Array[UInt] = [
    1000U, 2500U, 3000U, 62500U, 62500U, 3723500U, 3723000U, 6000U,
  ]
  for i in 0..<batch.records.length() {
    let data = batch.records[i].data.unwrap()
    assert_eq(data.time.unwrap().position_ms, expected_times[i])
    assert_eq(
      data.content.unwrap().body,
      @v3.DanmakuContent_Body::Text(expected_texts[i]),
    )
  }
  let expected_ordinals : Array[Int] = [2, 3, 4, 5, 6, 7, 8, 15]
  for i in 0..<batch.records.length() {
    guard! batch.origin_links[i].origins[0].locator is Some(loc)
    guard! loc.locator is @v3.RecordLocator_Locator::Ordinal(ordinal)
    assert_eq(ordinal, expected_ordinals[i].reinterpret_as_uint())
  }
  let preservation = batch.preservation.unwrap()
  assert_eq(preservation.field_losses.length(), 6)
  let paths = preservation.field_losses.map(l => l.field_path)
  assert_true(paths.contains("line:9.time"))
  assert_true(paths.contains("line:10"))
  assert_true(paths.contains("line:11.text"))
  assert_true(paths.contains("line:12.time"))
  assert_true(paths.contains("line:13.time"))
  assert_true(paths.contains("line:14.time"))
  for origin in batch.origins {
    assert_eq(origin.fidelity.unwrap().semantic_fidelity, @v3.FIDELITY_PARTIAL)
  }
  for r in batch.records {
    assert_eq(@validation.validate_record(r).length(), 0)
  }
}

///|
test "delimited：导出格式、换行替换与往返" {
  let raw = "12.5,hello\n0,first\n3.25,with,comma\n"
  let bytes = @utf8.encode(raw)
  let adapter : &@adapter_api.DanmakuAdapter = DelimitedAdapter::new()
  let idp = @identity.DeterministicRecordIdProvider::new(3L)
  let batch = adapter.import_bytes(bytes, idp)
  let transformer : &@adapter_api.DanmakuTransformer = DelimitedTransformer::new()
  let out_bytes = transformer.export_bytes(batch)
  assert_eq(@utf8.decode(out_bytes), raw)
  let idp2 = @identity.DeterministicRecordIdProvider::new(4L)
  let back = adapter.import_bytes(out_bytes, idp2)
  assert_eq(back.records.length(), 3)
  assert_eq(
    back.records[0].data.unwrap().content.unwrap().body,
    @v3.DanmakuContent_Body::Text("hello"),
  )
  assert_eq(back.records[0].data.unwrap().time.unwrap().position_ms, 12500U)
  assert_eq(
    back.records[2].data.unwrap().content.unwrap().body,
    @v3.DanmakuContent_Body::Text("with,comma"),
  )
  for r in back.records {
    assert_eq(@validation.validate_record(r).length(), 0)
  }
}

///|
fn test_make_record(
  id : String,
  text : String,
  position_ms : UInt,
) -> @v3.DanmakuRecord {
  let data : @v3.Danmaku = {
    time: Some({ position_ms, duration_ms: None }),
    author: None,
    classification: None,
    appearance: None,
    content: Some({ body: @v3.DanmakuContent_Body::Text(text) }),
    send_time: None,
  }
  {
    id,
    data: Some(data),
    content_digest: Some(@digest.semantic_digest(data)),
  }
}

///|
fn test_export_batch() -> @v3.DanmakuBundle {
  let not_text : @v3.DanmakuRecord = {
    id: "r1",
    data: Some({
      time: Some({ position_ms: 2000U, duration_ms: None }),
      author: None,
      classification: None,
      appearance: None,
      content: Some({ body: @v3.DanmakuContent_Body::NotSet }),
      send_time: None,
    }),
    content_digest: None,
  }
  {
    records: [
      test_make_record("r0", "line1\nline2\rline3", 12500U),
      not_text,
      test_make_record("r2", "  ", 3000U),
      test_make_record("r3", "tail", 65000U),
    ],
    origins: [],
    origin_links: [],
    attachments: [],
    preservation: None,
    weight_signals: [],
    relations: [],
    merge_groups: [],
    header: None,
    dedupe_report: None,
    origin_metas: [],
  }
}

///|
test "delimited：导出替换换行、跳过非文本与空白、分片会话一致" {
  let batch = test_export_batch()
  let transformer = DelimitedTransformer::new()
  let one_shot = @adapter_api.DanmakuTransformer::export_bytes(transformer, batch)
  assert_eq(@utf8.decode(one_shot), "12.5,line1 line2 line3\n65,tail\n")
  for budget in [1, 7, 1000] {
    let session = DelimitedExportSession::new(DelimitedTransformer::new(), batch)
    let mut out : Bytes = Bytes::make(0, b'\x00')
    let mut steps = 0
    while steps < 1000 {
      steps += 1
      match session.step(budget) {
        @adapter_api.ExportStep::Running(_, _) => ()
        @adapter_api.ExportStep::Done(bytes) => {
          out = bytes
          break
        }
      }
    }
    if budget == 1 {
      assert_true(steps > 1)
    }
    assert_eq(out, one_shot)
  }
}

///|
test "delimited：detect 拒绝结构化文本/二进制并满足 60% 阈值" {
  assert_true(test_detect_text("1,a\n2,b\n"))
  assert_true(test_detect_text("1\ta\n2\tb\n"))
  assert_true(test_detect_text("1|a\n2|b\n"))
  assert_true(test_detect_text("00:01:02,500,comma-ms\n"))
  let bom_sb = StringBuilder()
  bom_sb.write_char((0xFEFF).unsafe_to_char())
  bom_sb.write_string("# comment\n1\ta\n2\tb\n")
  assert_true(test_detect_text(bom_sb.to_string()))
  assert_true(!test_detect_text(""))
  assert_true(!test_detect_text("{\"data\":[[1,\"a\"]]}"))
  assert_true(!test_detect_text("<root><d>1,a</d></root>"))
  assert_true(
    !test_detect_text(
      "[Script Info]\n[Events]\nDialogue: 0,0:00:01.00,0:00:02.00,Default,,0,0,0,,hi\n",
    ),
  )
  assert_true(!test_detect_text("just some prose\nmore, words here\n"))
  assert_true(!test_detect_text("   \n  [Script Info]\n1,a\n"))
  assert_true(!test_detect_text("# only comment\n# another\n"))
  let nul_bytes : Array[Byte] = [b'\x00', b'\x01', b'\x02']
  assert_true(!test_detect_bytes(Bytes::from_array(nul_bytes)))
  let gzip_magic : Array[Byte] = [b'\x1F', b'\x8B', b'\x08', b'\x00']
  assert_true(!test_detect_bytes(Bytes::from_array(gzip_magic)))
  let mut good6 = ""
  let mut bad5 = ""
  for i in 0..<10 {
    if i < 6 {
      good6 = good6 + "\{i},ok\n"
    } else {
      good6 = good6 + "bad line \{i}\n"
    }
    if i < 5 {
      bad5 = bad5 + "\{i},ok\n"
    } else {
      bad5 = bad5 + "bad line \{i}\n"
    }
  }
  assert_true(test_detect_text(good6))
  assert_true(!test_detect_text(bad5))
}

///|
test "delimited：非空输入无有效记录报 MalformedInput" {
  let adapter : &@adapter_api.DanmakuAdapter = DelimitedAdapter::new()
  let idp = @identity.DeterministicRecordIdProvider::new(5L)
  let bytes = @utf8.encode("garbage no sep\n# comment\n")
  let result : Result[@v3.DanmakuBundle, Error] = try {
    Ok(adapter.import_bytes(bytes, idp))
  } catch {
    e => Err(e)
  }
  match result {
    Err(@adapter_api.AdapterError::MalformedInput(_)) => ()
    _ => assert_true(false)
  }
  let empty_idp = @identity.DeterministicRecordIdProvider::new(6L)
  let empty = adapter.import_bytes(Bytes::make(0, b'\x00'), empty_idp)
  assert_eq(empty.records.length(), 0)
}

///|
test "delimited：import_bytes_with_config 注入 media_id" {
  let adapter : &@adapter_api.DanmakuAdapter = DelimitedAdapter::new()
  let raw = @utf8.encode("1,hi\n")
  let idp1 = @identity.DeterministicRecordIdProvider::new(7L)
  let plain = adapter.import_bytes(raw, idp1)
  assert_true(@json_ext.origin_source_media(plain.origin_metas, plain.origins[0]) is None)
  let cfg = test_encode_imp_opts({
    ..@v3.AdapterImportOptions::default(),
    media_id: Some("media-42"),
  })
  let idp2 = @identity.DeterministicRecordIdProvider::new(8L)
  let configured = adapter.import_bytes_with_config(raw, idp2, cfg)
  let media = @json_ext.origin_source_media(configured.origin_metas, configured.origins[0]).unwrap()
  assert_eq(media.platform, "generic")
  assert_eq(media.media_id, "media-42")
  assert_true(plain.origins[0].id != configured.origins[0].id)
  let idp3 = @identity.DeterministicRecordIdProvider::new(9L)
  let custom : &@adapter_api.DanmakuAdapter = DelimitedAdapter::with_media_id("media-42")
  let by_builder = custom.import_bytes(raw, idp3)
  assert_eq(by_builder.origins[0].id, configured.origins[0].id)
}

///|
test "delimited：StreamParsable 分块与会话入口" {
  let adapter : &@adapter_api.DanmakuAdapter = DelimitedAdapter::new()
  let stream = @adapter_api.parse_stream(adapter)
  stream.push(@utf8.encode("1,a\n"))
  stream.push(@utf8.encode("2.5,b\n6,c\n"))
  let idp = @identity.DeterministicRecordIdProvider::new(10L)
  let batch = stream.finish(idp)
  assert_eq(batch.records.length(), 3)
  assert_eq(
    batch.records[1].data.unwrap().content.unwrap().body,
    @v3.DanmakuContent_Body::Text("b"),
  )
}
