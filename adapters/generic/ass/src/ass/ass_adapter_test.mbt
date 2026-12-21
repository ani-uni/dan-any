// ASS 适配器/转换器与 raw 兼容集成测试。

///|
fn ass_record(
  id : String,
  text : String,
  placement : @v3.Placement,
  position : UInt,
  color : UInt,
  size : UInt,
) -> @v3.DanmakuRecord {
  let data : @v3.Danmaku = {
    time: Some({ position_ms: position, duration_ms: None }),
    author: Some({ id: Some({ domain: "bili", id: "u1" }) }),
    classification: None,
    appearance: Some({
      placement,
      font: Some({
        size_px: Some(size),
        color_argb: Some(color),
        opacity: Some(100U),
        bold: Some(false),
        gradient: None,
      }),
    }),
    content: Some({ body: @v3.DanmakuContent_Body::Text(text) }),
    send_time: None,
  }
  { id, data: Some(data), content_digest: Some(@digest.semantic_digest(data)) }
}

///|
fn ass_origin(id : String) -> @v3.OriginRecord {
  {
    id,
    meta_index: 0U,
    source_danmaku: Some({ domain: "bili", id }),
    source_author: None,
    fidelity: None,
    imported_at_ms: None,
    extensions: [],
    platform_id: id,
  }
}

///|
fn ass_batch() -> @v3.DanmakuBundle {
  let r0 = ass_record("r0", "hello", @v3.Placement::PLACEMENT_SCROLL_RTL, 1000U, 0xFFFF0000U, 25U)
  let r1 = ass_record("r1", "top", @v3.Placement::PLACEMENT_TOP, 2000U, 0xFFFFFFFFU, 30U)
  {
    records: [r0, r1],
    origins: [ass_origin("o0"), ass_origin("o1")],
    origin_links: [
      { record_id: "r0", origins: [{ origin_id: "o0", locator: None, raw: None }] },
      { record_id: "r1", origins: [{ origin_id: "o1", locator: None, raw: None }] },
    ],
    attachments: [],
    preservation: None,
    weight_signals: [],
    relations: [],
    merge_groups: [],
    header: None,
    dedupe_report: None,
    origin_metas: [{
      platform: "bili",
      format: "bili.xml",
      source_media: None,
      adapter_id: "dan_any.adapter.bili-xml",
      adapter_version: "0.1.0",
      default_fidelity: None,
      extensions: [],
    }],
  }
}

///|
test "ass adapter：detect 命中/拒绝" {
  let adapter : &@adapter_api.DanmakuAdapter = AssAdapter::new()
  assert_true(adapter.detect(@utf8.encode(ASS_SAMPLE)))
  assert_true(!adapter.detect(@utf8.encode("just text")))
}

///|
test "ass transformer：导出含 v3/v2 raw，导入优先 v3 raw" {
  let batch = ass_batch()
  let transformer : &@adapter_api.DanmakuTransformer = AssTransformer::new()
  let bytes = transformer.export_bytes(batch)
  let text = @utf8.decode(bytes)
  assert_true(text.contains("[Script Info]"))
  assert_true(text.contains("DanAnyV3"))
  assert_true(text.contains("RawPb"))
  let idp : &@identity.RecordIdProvider = @identity.DeterministicRecordIdProvider::new(1L)
  let adapter : &@adapter_api.DanmakuAdapter = AssAdapter::new()
  let back = adapter.import_bytes(bytes, idp)
  assert_eq(back.records.length(), 2)
  let d0 = back.records[0].data.unwrap()
  assert_eq(d0.time.unwrap().position_ms, 1000U)
  assert_eq(d0.appearance.unwrap().placement, @v3.Placement::PLACEMENT_SCROLL_RTL)
  assert_eq(d0.appearance.unwrap().font.unwrap().color_argb, Some(0xFFFF0000U))
  assert_eq(d0.content.unwrap().body, @v3.DanmakuContent_Body::Text("hello"))
  // v3 raw 原样恢复 record id 与 digest
  assert_eq(back.records[0].id, "r0")
}

///|
fn ass_without_v3_raw(batch : @v3.DanmakuBundle) -> String {
  let lines : Array[String] = []
  for line in build_raw_lines(batch) {
    if !line.has_prefix(";DanAnyV3") {
      lines.push(line)
    }
  }
  "[Script Info]\nPlayResX: 1920\nPlayResY: 1080\n\n[V4+ Styles]\nFormat: Name, Fontname, Fontsize, PrimaryColour, SecondaryColour, OutlineColour, BackColour, Bold, Italic, Underline, StrikeOut, ScaleX, ScaleY, Spacing, Angle, BorderStyle, Outline, Shadow, Alignment, MarginL, MarginR, MarginV, Encoding\nStyle: Default,SimHei,25,&H00FFFFFF,&H00FFFFFF,&H00000000,&H00000000,0,0,0,0,100,100,0,0,1,2,0,7,0,0,0,0\n\n[Events]\nFormat: Layer, Start, End, Style, Name, MarginL, MarginR, MarginV, Effect, Text\nDialogue: 0,0:00:01.00,0:00:09.00,Default,,0,0,0,,{\\an7\\move(1920,0,-100,0)}hello\n\n" +
  lines.join("\n") + "\n"
}

///|
test "ass adapter：v2 ;RawPb（base64）兼容" {
  let batch = ass_batch()
  let text = ass_without_v3_raw(batch)
  let idp : &@identity.RecordIdProvider = @identity.DeterministicRecordIdProvider::new(2L)
  let adapter : &@adapter_api.DanmakuAdapter = AssAdapter::new()
  let back = adapter.import_bytes(@utf8.encode(text), idp)
  assert_eq(back.records.length(), 2)
  assert_eq(
    back.records[0].data.unwrap().content.unwrap().body,
    @v3.DanmakuContent_Body::Text("hello"),
  )
  assert_eq(
    back.records[1].data.unwrap().appearance.unwrap().placement,
    @v3.Placement::PLACEMENT_TOP,
  )
}

///|
test "ass adapter：v2 ;RawPb（base16384）兼容" {
  let batch = ass_batch()
  let text = ass_without_v3_raw(batch)
  let replaced : Array[String] = []
  for line in text.split("\n") {
    let line = line.to_owned()
    if line.has_prefix(";RawPb:") {
      let value = line[";RawPb:".length():].trim().to_owned()
      let compressed = @base64.decode(value)
      let encoded = encode_base16384(compressed)
      replaced.push(";RawPb: \{encoded}")
    } else if line.has_prefix(";RawBaseType:") {
      replaced.push(";RawBaseType: base18384")
    } else {
      replaced.push(line)
    }
  }
  let idp : &@identity.RecordIdProvider = @identity.DeterministicRecordIdProvider::new(3L)
  let adapter : &@adapter_api.DanmakuAdapter = AssAdapter::new()
  let back = adapter.import_bytes(@utf8.encode(replaced.join("\n")), idp)
  assert_eq(back.records.length(), 2)
  assert_eq(
    back.records[0].data.unwrap().content.unwrap().body,
    @v3.DanmakuContent_Body::Text("hello"),
  )
}

///|
test "ass adapter：旧 ;Raw（biliy JSON）兼容" {
  let json = "{\"config\":{\"fontSize\":[25,25,36]},\"context\":{},\"list\":[{\"time\":1.5,\"type\":2,\"fontSizeType\":2,\"color\":{\"r\":255,\"g\":0,\"b\":0},\"content\":\"old\"}]}"
  let compressed = @gzip.gzip(@utf8.encode(json))
  let encoded = @base64.encode(compressed)
  let text = "[Script Info]\n[Events]\nDialogue: 0,0:00:00.00,0:00:01.00,Default,,0,0,0,,x\n\n;RawCompressType: gzip\n;RawBaseType: base64\n;Raw: \{encoded}\n"
  let idp : &@identity.RecordIdProvider = @identity.DeterministicRecordIdProvider::new(4L)
  let adapter : &@adapter_api.DanmakuAdapter = AssAdapter::new()
  let back = adapter.import_bytes(@utf8.encode(text), idp)
  assert_eq(back.records.length(), 1)
  let d = back.records[0].data.unwrap()
  assert_eq(d.time.unwrap().position_ms, 1500U)
  assert_eq(d.appearance.unwrap().placement, @v3.Placement::PLACEMENT_BOTTOM)
  assert_eq(d.appearance.unwrap().font.unwrap().size_px, Some(36U))
  assert_eq(d.appearance.unwrap().font.unwrap().color_argb, Some(0xFFFF0000U))
  assert_eq(d.content.unwrap().body, @v3.DanmakuContent_Body::Text("old"))
}

///|
test "ass adapter：旧 ;Raw（v2 extra）兼容" {
  let json = "{\"config\":{},\"context\":{},\"list\":[{\"time\":1.0,\"type\":1,\"fontSizeType\":1,\"color\":{\"r\":1,\"g\":2,\"b\":3},\"content\":\"outer\",\"extra\":{\"SOID\":\"9@bili\",\"progress\":1000,\"mode\":\"Top\",\"fontsize\":30,\"color\":16711680,\"senderID\":\"u1@bili\",\"content\":\"with-extra\",\"ctime\":\"2023-01-01T00:00:00.000Z\",\"weight\":0,\"pool\":\"Def\",\"attr\":[],\"platform\":\"bili\",\"extra\":null,\"DMID\":\"d1\"}}]}"
  let compressed = @gzip.gzip(@utf8.encode(json))
  let encoded = @base64.encode(compressed)
  let text = "[Script Info]\n[Events]\nDialogue: 0,0:00:00.00,0:00:01.00,Default,,0,0,0,,x\n\n;RawCompressType: gzip\n;RawBaseType: base64\n;Raw: \{encoded}\n"
  let idp : &@identity.RecordIdProvider = @identity.DeterministicRecordIdProvider::new(5L)
  let adapter : &@adapter_api.DanmakuAdapter = AssAdapter::new()
  let back = adapter.import_bytes(@utf8.encode(text), idp)
  assert_eq(back.records.length(), 1)
  let d = back.records[0].data.unwrap()
  assert_eq(d.time.unwrap().position_ms, 1000U)
  assert_eq(d.appearance.unwrap().placement, @v3.Placement::PLACEMENT_TOP)
  assert_eq(d.appearance.unwrap().font.unwrap().size_px, Some(30U))
  assert_eq(d.appearance.unwrap().font.unwrap().color_argb, Some(0xFFFF0000U))
  assert_eq(d.content.unwrap().body, @v3.DanmakuContent_Body::Text("with-extra"))
}

///|
test "ass transformer：无 raw 的可见 ASS 往返" {
  let batch = ass_batch()
  let options : AssOptions = { ..AssOptions::default(), include_raw: false }
  let transformer : &@adapter_api.DanmakuTransformer = AssTransformer::with_options(options)
  let bytes = transformer.export_bytes(batch)
  let text = @utf8.decode(bytes)
  assert_true(!text.contains("DanAnyV3"))
  let idp : &@identity.RecordIdProvider = @identity.DeterministicRecordIdProvider::new(6L)
  let adapter : &@adapter_api.DanmakuAdapter = AssAdapter::new()
  let back = adapter.import_bytes(bytes, idp)
  @contract.assert_bundle_contract(back)
  assert_eq(back.records.length(), 2)
  assert_eq(
    back.records[0].data.unwrap().content.unwrap().body,
    @v3.DanmakuContent_Body::Text("hello"),
  )
  assert_eq(
    back.records[0].data.unwrap().appearance.unwrap().placement,
    @v3.Placement::PLACEMENT_SCROLL_RTL,
  )
  assert_eq(
    back.records[1].data.unwrap().appearance.unwrap().placement,
    @v3.Placement::PLACEMENT_TOP,
  )
  assert_eq(back.records[1].data.unwrap().appearance.unwrap().font.unwrap().size_px, Some(30U))
}

///|
test "ass transformer：宿主测量回调影响移动终点" {
  let batch = ass_batch()
  let options : AssOptions = {
    ..AssOptions::default(),
    include_raw: false,
    outline: 0.0,
  }
  let measure : WidthMeasure = fn(_line, _size, _bold) { 1000 }
  let transformer : &@adapter_api.DanmakuTransformer = AssTransformer::with_options_and_measure(
    options,
    measure,
  )
  let text = @utf8.decode(transformer.export_bytes(batch))
  assert_true(text.contains("\\move(1920,0,-1000,0)"))
}
