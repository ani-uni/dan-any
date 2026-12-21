///|
fn sample_jiongciyuan() -> String {
  "{\"code\":200,\"message\":\"success\",\"data\":{\"total\":6,\"items\":[{\"id\":1,\"uid\":1001,\"time_point\":8040,\"content\":\"{\\\"content\\\":\\\"滚动\\\",\\\"color\\\":4294967295,\\\"type\\\":0}\"},{\"id\":2,\"uid\":0,\"time_point\":9000,\"content\":\"{\\\"content\\\":\\\"顶部\\\",\\\"color\\\":4278190335,\\\"type\\\":2}\"},{\"id\":\"n-3\",\"uid\":\"42\",\"time_point\":\"10000\",\"content\":\"{\\\"content\\\":\\\"底部\\\",\\\"color\\\":2147483648,\\\"type\\\":4}\"},{\"id\":4,\"uid\":7,\"time_point\":11000,\"content\":\"{\\\"content\\\":\\\"RGB\\\",\\\"color\\\":65535,\\\"type\\\":0}\"},{\"id\":5,\"uid\":8,\"time_point\":12000,\"content\":\"纯文本\"},{\"id\":6,\"uid\":null,\"time_point\":13000,\"content\":\"{\\\"content\\\":\\\"未知类型\\\",\\\"color\\\":4294967295,\\\"type\\\":9}\"}]}}"
}

///|
fn sample_invalid_items() -> String {
  "{\"code\":200,\"message\":\"success\",\"data\":{\"total\":7,\"items\":[{\"id\":\"bad-time\",\"uid\":1,\"time_point\":-1,\"content\":\"{\\\"content\\\":\\\"x\\\"}\"},{\"id\":\"empty\",\"uid\":1,\"time_point\":1000,\"content\":\"{\\\"content\\\":\\\"   \\\"}\"},{\"id\":\"bad-content\",\"uid\":1,\"time_point\":2000,\"content\":123},{\"id\":\"bad-color\",\"uid\":1,\"time_point\":3000,\"content\":\"{\\\"content\\\":\\\"c\\\",\\\"color\\\":\\\"bad\\\",\\\"type\\\":1}\"},{\"id\":\"ok\",\"uid\":1,\"time_point\":4000,\"content\":\"{\\\"content\\\":\\\" ok \\\",\\\"color\\\":4294967295,\\\"type\\\":0}\"},{\"id\":\"no-time\",\"uid\":1,\"content\":\"{\\\"content\\\":\\\"x\\\"}\"},42]}}"
}

///|
fn extra_of_origin(o : @v3.OriginRecord) -> Map[String, @jsonlib.Json] {
  @json_ext.read_ext_object(o, "jiongciyuan.extra")
}

///|
fn export_root(bytes : Bytes) -> Map[String, @jsonlib.Json] raise {
  match @jsonlib.parse(@utf8.decode(bytes.clamped_view())) {
    @jsonlib.Json::Object(m) => m
    _ => abort("export root is not object")
  }
}

///|
fn items_of_export(
  root : Map[String, @jsonlib.Json],
) -> Array[@jsonlib.Json] raise {
  match root.get("data") {
    Some(@jsonlib.Json::Object(d)) =>
      match d.get("items") {
        Some(@jsonlib.Json::Array(arr)) => arr
        _ => abort("missing data.items")
      }
    _ => abort("missing data")
  }
}

///|
test "detect：官方信封 / 多层 data / 裸数组命中；其它格式不命中" {
  let adapter : &@adapter_api.DanmakuAdapter = @json.JiongciyuanJsonAdapter::new()
  assert_true(adapter.detect(@utf8.encode(sample_jiongciyuan())))
  assert_true(
    adapter.detect(
      @utf8.encode(
        "{\"code\":200,\"message\":\"ok\",\"data\":{\"total\":0,\"items\":[]}}",
      ),
    ),
  )
  assert_true(
    adapter.detect(
      @utf8.encode(
        "{\"data\":{\"code\":200,\"message\":\"ok\",\"data\":{\"total\":0,\"items\":[]}}}",
      ),
    ),
  )
  assert_true(
    adapter.detect(
      @utf8.encode(
        "{\"data\":{\"data\":{\"data\":{\"items\":[{\"time_point\":1,\"content\":\"{}\"}]}}}}",
      ),
    ),
  )
  assert_true(
    adapter.detect(
      @utf8.encode(
        "{\"data\":{\"data\":{\"data\":{\"data\":{\"items\":[{\"time_point\":1,\"content\":\"{}\"}]}}}}}",
      ),
    ),
  )
  assert_true(
    adapter.detect(
      @utf8.encode(
        "{\"data\":{\"data\":{\"data\":{\"data\":{\"data\":{\"items\":[{\"time_point\":1,\"content\":\"{}\"}]}}}}}}",
      ),
    ) ==
    false,
  )
  assert_true(
    adapter.detect(
      @utf8.encode(
        "[{\"id\":1,\"uid\":2,\"time_point\":100,\"content\":\"{\\\"content\\\":\\\"a\\\"}\"}]",
      ),
    ),
  )
  // 反例：其它平台 JSON / 无信封空分页 / 空数组 / XML / 非 JSON
  assert_true(
    adapter.detect(
      @utf8.encode(
        "{\"count\":1,\"comments\":[{\"cid\":1,\"p\":\"1,1,1,1\",\"m\":\"x\"}]}",
      ),
    ) ==
    false,
  )
  assert_true(
    adapter.detect(
      @utf8.encode(
        "{\"danmakuList\":[{\"id\":\"u\",\"senderId\":\"s\",\"danmakuInfo\":{\"playTime\":1,\"color\":-1,\"text\":\"x\",\"location\":\"NORMAL\"}}]}",
      ),
    ) ==
    false,
  )
  assert_true(
    adapter.detect(
      @utf8.encode(
        "{\"old_barrages\":[{\"id\":1,\"second\":1,\"content\":\"a\"}]}",
      ),
    ) ==
    false,
  )
  assert_true(
    adapter.detect(@utf8.encode("{\"total\":0,\"items\":[]}")) == false,
  )
  assert_true(
    adapter.detect(@utf8.encode("{\"data\":{\"items\":[]}}")) == false,
  )
  assert_true(
    adapter.detect(@utf8.encode("<i><d p=\"1,1,1,1\">x</d></i>")) == false,
  )
  assert_true(adapter.detect(@utf8.encode("not json")) == false)
  assert_true(adapter.detect(@utf8.encode("{}")) == false)
  assert_true(adapter.detect(@utf8.encode("[1,2]")) == false)
}

///|
test "meta：AdapterInfo 与流式入口" {
  let adapter = @json.JiongciyuanJsonAdapter::with_media_id("m1")
  let info = @adapter_api.DanmakuAdapter::info(adapter)
  assert_eq(info.id, @json.JIONGCIYUAN_JSON_ID)
  assert_eq(info.id, "dan_any.adapter.jiongciyuan-json")
  assert_eq(info.version, "0.1.0")
  assert_eq(info.platform, "jiongciyuan")
  assert_eq(info.platform, @json.JIONGCIYUAN_PLATFORM)
  assert_eq(info.carrier, "json")
  assert_eq(info.format_version, None)
  assert_eq(info.source, None)
  assert_eq(info.format_string(), "jiongciyuan.json")
  let stream = @adapter_api.parse_stream(adapter)
  assert_eq(stream.info().id, @json.JIONGCIYUAN_JSON_ID)
  stream.push(@utf8.encode(sample_jiongciyuan()))
  let idp : &@identity.RecordIdProvider = @identity.DeterministicRecordIdProvider::new(
    1764312000000L,
  )
  let batch = stream.finish(idp)
  assert_eq(batch.records.length(), 6)
}

///|
test "字段映射：time_point 毫秒、content 嵌套 JSON、位置/颜色/作者/扩展" {
  let adapter : &@adapter_api.DanmakuAdapter = @json.JiongciyuanJsonAdapter::with_media_id(
    "media-42",
  )
  let idp : &@identity.RecordIdProvider = @identity.DeterministicRecordIdProvider::new(
    1764312000000L,
  )
  let bytes = @utf8.encode(sample_jiongciyuan())
  let batch = adapter.import_bytes(bytes, idp)
  assert_eq(batch.records.length(), 6)
  assert_eq(batch.records[0].id, "1")
  assert_eq(batch.records[1].id, "2")
  assert_eq(batch.records[2].id, "n-3")
  // 0：滚动 + 不透明白 + uid 作者
  let d0 = batch.records[0].data.unwrap()
  assert_eq(d0.time.unwrap().position_ms, 8040U)
  assert_eq(d0.appearance.unwrap().placement, @v3.PLACEMENT_SCROLL_RTL)
  let f0 = d0.appearance.unwrap().font.unwrap()
  assert_eq(f0.color_argb.unwrap(), 0xFFFFFFFFU)
  assert_eq(f0.opacity, None)
  assert_eq(f0.size_px, None)
  guard! d0.content.unwrap().body is @v3.DanmakuContent_Body::Text(t0)
  assert_eq(t0, "滚动")
  assert_eq(d0.author.unwrap().id.unwrap(), {
    domain: "jiongciyuan",
    id: "1001",
  })
  assert_true(d0.send_time is None)
  // 1：顶部 + uid=0 匿名
  let d1 = batch.records[1].data.unwrap()
  assert_eq(d1.time.unwrap().position_ms, 9000U)
  assert_eq(d1.appearance.unwrap().placement, @v3.PLACEMENT_TOP)
  let f1 = d1.appearance.unwrap().font.unwrap()
  assert_eq(f1.color_argb.unwrap(), 0xFF0000FFU)
  assert_eq(f1.opacity, None)
  assert_true(d1.author is None)
  // 2：底部 + alpha 128 → opacity 50 + 字符串 uid/time_point
  let d2 = batch.records[2].data.unwrap()
  assert_eq(d2.time.unwrap().position_ms, 10000U)
  assert_eq(d2.appearance.unwrap().placement, @v3.PLACEMENT_BOTTOM)
  let f2 = d2.appearance.unwrap().font.unwrap()
  assert_eq(f2.color_argb.unwrap(), 0x80000000U)
  assert_eq(f2.opacity.unwrap(), 50U)
  assert_eq(d2.author.unwrap().id.unwrap(), { domain: "jiongciyuan", id: "42", })
  // 3：24 位颜色按不透明 RGB
  let f3 = batch.records[3].data.unwrap().appearance.unwrap().font.unwrap()
  assert_eq(f3.color_argb.unwrap(), 0xFF00FFFFU)
  assert_eq(f3.opacity, None)
  // 4：纯文本 content 回退默认白色滚动
  let d4 = batch.records[4].data.unwrap()
  assert_eq(d4.appearance.unwrap().placement, @v3.PLACEMENT_SCROLL_RTL)
  let f4 = d4.appearance.unwrap().font.unwrap()
  assert_eq(f4.color_argb.unwrap(), 0xFFFFFFFFU)
  assert_eq(f4.opacity, None)
  guard! d4.content.unwrap().body is @v3.DanmakuContent_Body::Text(t4)
  assert_eq(t4, "纯文本")
  // 5：未知 type 回退滚动并记 FieldLoss
  let d5 = batch.records[5].data.unwrap()
  assert_eq(d5.appearance.unwrap().placement, @v3.PLACEMENT_SCROLL_RTL)
  assert_true(d5.author is None)
  assert_eq(
    @json_ext.origin_fidelity(batch.origin_metas, batch.origins[5]).unwrap().semantic_fidelity,
    @v3.FIDELITY_PARTIAL,
  )
  let paths = batch.preservation.unwrap().field_losses.map(l => l.field_path)
  assert_true(paths.contains("items[5].content.type"))
  for r in batch.records {
    assert_eq(@validation.validate_record(r).length(), 0)
  }
  // 来源、扩展、定位、附件
  let o0 = batch.origins[0]
  assert_eq(@json_ext.origin_platform(batch.origin_metas, o0), "jiongciyuan")
  assert_eq(@json_ext.origin_format(batch.origin_metas, o0), "jiongciyuan.json")
  assert_eq(
    o0.id,
    @identity.origin_id_v1(
      "jiongciyuan",
      media_id="media-42",
      danmaku_id="1",
      author_id="1001",
    ),
  )
  assert_eq(@json_ext.origin_source_media(batch.origin_metas, o0).unwrap(), {
    platform: "jiongciyuan",
    media_id: "media-42",
  })
  assert_eq(o0.source_danmaku.unwrap(), { domain: "jiongciyuan", id: "1", })
  assert_eq(o0.source_author.unwrap(), { domain: "jiongciyuan", id: "1001", })
  let extra0 = extra_of_origin(o0)
  assert_eq(extra0.get("id"), Some(@jsonlib.Json::number(1.0)))
  assert_eq(extra0.get("uid"), Some(@jsonlib.Json::number(1001.0)))
  assert_eq(extra0.get("time_point"), Some(@jsonlib.Json::number(8040.0)))
  assert_true(extra0.get("content") is Some(@jsonlib.Json::String(_)))
  assert_eq(@json_ext.read_platform_id(o0), Some("1"))
  // 匿名 origin 无 source_author、author_id 材料为空
  let o1 = batch.origins[1]
  assert_true(o1.source_author is None)
  assert_eq(
    o1.id,
    @identity.origin_id_v1(
      "jiongciyuan",
      media_id="media-42",
      danmaku_id="2",
      author_id="",
    ),
  )
  guard! batch.origin_links[2].origins[0].locator is Some(loc)
  guard! loc.locator is @v3.RecordLocator_Locator::Ordinal(ord)
  assert_eq(ord, 2U)
  assert_eq(batch.attachments.length(), 1)
  assert_eq(batch.attachments[0].data, bytes)
  assert_eq(
    batch.attachments[0].sha256,
    Bytes::from_array(@crypto.sha256(bytes)),
  )
  assert_eq(batch.weight_signals.length(), 0)
  let note = batch.preservation.unwrap().note.unwrap()
  assert_true(note.contains("time_point"))
}

///|
test "畸形字段：非法时间/空文本/非字符串 content 跳过，颜色与位置回退记 FieldLoss" {
  let adapter : &@adapter_api.DanmakuAdapter = @json.JiongciyuanJsonAdapter::new()
  let idp : &@identity.RecordIdProvider = @identity.DeterministicRecordIdProvider::new(
    1764312000000L,
  )
  let batch = adapter.import_bytes(@utf8.encode(sample_invalid_items()), idp)
  assert_eq(batch.records.length(), 2)
  assert_eq(batch.records[0].id, "bad-color")
  assert_eq(batch.records[1].id, "ok")
  let d0 = batch.records[0].data.unwrap()
  assert_eq(d0.appearance.unwrap().placement, @v3.PLACEMENT_SCROLL_RTL)
  let f0 = d0.appearance.unwrap().font.unwrap()
  assert_eq(f0.color_argb.unwrap(), 0xFFFFFFFFU)
  assert_eq(f0.opacity, None)
  let d = batch.records[1].data.unwrap()
  assert_eq(d.time.unwrap().position_ms, 4000U)
  guard! d.content.unwrap().body is @v3.DanmakuContent_Body::Text(t)
  assert_eq(t, " ok ")
  let paths = batch.preservation.unwrap().field_losses.map(l => l.field_path)
  assert_true(paths.contains("items[0].time_point"))
  assert_true(paths.contains("items[1].content"))
  assert_true(paths.contains("items[2].content"))
  assert_true(paths.contains("items[3].content.color"))
  assert_true(paths.contains("items[3].content.type"))
  assert_true(paths.contains("items[5].time_point"))
  assert_true(paths.contains("items[6]"))
  assert_eq(
    @json_ext.origin_fidelity(batch.origin_metas, batch.origins[0]).unwrap().semantic_fidelity,
    @v3.FIDELITY_PARTIAL,
  )
  assert_eq(
    @json_ext.origin_fidelity(batch.origin_metas, batch.origins[1]).unwrap().semantic_fidelity,
    @v3.FIDELITY_EXACT_SEMANTIC,
  )
  for r in batch.records {
    assert_eq(@validation.validate_record(r).length(), 0)
  }
}

///|
test "非法输入报 MalformedInput；缺失 id 时生成记录 ID 且 origin 退化稳定" {
  let adapter : &@adapter_api.DanmakuAdapter = @json.JiongciyuanJsonAdapter::new()
  let idp : &@identity.RecordIdProvider = @identity.DeterministicRecordIdProvider::new(
    1764312000000L,
  )
  for bad in ["not json", "{}", "{\"data\":{\"items\":{}}}", "{\"data\":[]}"] {
    let raised = Ref(false)
    let r : Result[Unit, Error] = try {
      ignore(adapter.import_bytes(@utf8.encode(bad), idp))
      Ok(())
    } catch {
      e => {
        if e is @adapter_api.AdapterError::MalformedInput(_) {
          raised.val = true
        }
        Ok(())
      }
    }
    ignore(r)
    assert_true(raised.val)
  }
  // 缺失 id：两个同内容同时间条目获得稳定 fallback origin 材料
  let input = "{\"code\":200,\"message\":\"success\",\"data\":{\"total\":2,\"items\":[{\"uid\":1,\"time_point\":1000,\"content\":\"{\\\"content\\\":\\\"same\\\"}\"},{\"uid\":1,\"time_point\":1000,\"content\":\"{\\\"content\\\":\\\"same\\\"}\"}]}}"
  let batch = adapter.import_bytes(@utf8.encode(input), idp)
  assert_eq(batch.records.length(), 2)
  assert_true(batch.origins[0].source_danmaku is None)
  assert_true(batch.origins[1].source_danmaku is None)
  assert_true(
    batch.origins[0].extensions
    .iter()
    .all(e => e.payload_type != "dan_any.platform_id"),
  )
  assert_true(batch.origins[0].id != batch.origins[1].id)
  for r in batch.records {
    assert_eq(@validation.validate_record(r).length(), 0)
  }
  @contract.assert_no_id_roundtrip_stable(
    adapter,
    @json.JiongciyuanJsonTransformer::new(),
    @utf8.encode(input),
  )
}

///|
test "import_bytes_with_config 注入 media_id" {
  let adapter : &@adapter_api.DanmakuAdapter = @json.JiongciyuanJsonAdapter::new()
  let idp : &@identity.RecordIdProvider = @identity.DeterministicRecordIdProvider::new(
    1764312000000L,
  )
  // AdapterImportOptions.media_id = 1 (string) -> tag 1, len 3, "vid-9"
  let cfg = Bytes::from_array([b'\x0a', b'\x05', b'v', b'i', b'd', b'-', b'9'])
  let batch = adapter.import_bytes_with_config(
    @utf8.encode(sample_jiongciyuan()),
    idp,
    cfg,
  )
  assert_eq(@json_ext.origin_source_media(batch.origin_metas, batch.origins[0]).unwrap().media_id, "vid-9")
}

///|
test "原生往返：id/uid 类型、time_point 原文、content 原文回放" {
  let adapter_plain = @json.JiongciyuanJsonAdapter::with_media_id("media-42")
  let adapter : &@adapter_api.DanmakuAdapter = adapter_plain
  let idp : &@identity.RecordIdProvider = @identity.DeterministicRecordIdProvider::new(
    1764312000000L,
  )
  let batch1 = adapter.import_bytes(@utf8.encode(sample_jiongciyuan()), idp)
  let transformer : &@adapter_api.DanmakuTransformer = @json.JiongciyuanJsonTransformer::new()
  let out = transformer.export_bytes(batch1)
  let root = export_root(out)
  guard! root.get("dan_any") is Some(@jsonlib.Json::Object(info))
  assert_eq(info.get("client"), Some(@jsonlib.Json::string("dan-any")))
  assert_eq(info.get("impl"), Some(@jsonlib.Json::string("mbt")))
  assert_eq(
    info.get("transformer"),
    Some(@jsonlib.Json::string(@json.JIONGCIYUAN_JSON_TRANSFORMER_ID)),
  )
  assert_eq(info.get("data"), Some(@jsonlib.Json::string("media-42")))
  assert_eq(root.get("code"), Some(@jsonlib.Json::number(200.0)))
  assert_eq(root.get("message"), Some(@jsonlib.Json::string("success")))
  let arr = items_of_export(root)
  assert_eq(arr.length(), 6)
  guard! arr[0] is @jsonlib.Json::Object(i0)
  assert_true(i0.get("dan_any") is None)
  assert_eq(i0.get("id"), Some(@jsonlib.Json::number(1.0)))
  assert_eq(i0.get("uid"), Some(@jsonlib.Json::number(1001.0)))
  assert_eq(i0.get("time_point"), Some(@jsonlib.Json::number(8040.0)))
  assert_eq(
    i0.get("content"),
    Some(
      @jsonlib.Json::string(
        "{\"content\":\"滚动\",\"color\":4294967295,\"type\":0}",
      ),
    ),
  )
  guard! arr[2] is @jsonlib.Json::Object(i2)
  assert_eq(i2.get("id"), Some(@jsonlib.Json::string("n-3")))
  assert_eq(i2.get("uid"), Some(@jsonlib.Json::string("42")))
  assert_eq(i2.get("time_point"), Some(@jsonlib.Json::string("10000")))
  guard! arr[5] is @jsonlib.Json::Object(i5)
  assert_true(i5.get("dan_any") is None)
  assert_eq(
    i5.get("content"),
    Some(
      @jsonlib.Json::string(
        "{\"content\":\"未知类型\",\"color\":4294967295,\"type\":9}",
      ),
    ),
  )
  // 重导入一致
  let batch2 = adapter.import_bytes(out, idp)
  assert_eq(batch2.records.length(), 6)
  for i in 0..<6 {
    assert_eq(batch2.records[i].id, batch1.records[i].id)
    assert_eq(batch2.records[i].data.unwrap(), batch1.records[i].data.unwrap())
    assert_eq(
      batch2.records[i].content_digest.unwrap(),
      batch1.records[i].content_digest.unwrap(),
    )
  }
}

///|
test "原生记录被编辑后：content 按语义重生成并保留原 content 未知键" {
  let input = "{\"data\":{\"total\":1,\"items\":[{\"id\":7,\"uid\":9,\"time_point\":1000,\"content\":\"{\\\"content\\\":\\\"旧\\\",\\\"color\\\":4294967295,\\\"type\\\":0,\\\"extra\\\":123}\"}]}}"
  let adapter : &@adapter_api.DanmakuAdapter = @json.JiongciyuanJsonAdapter::new()
  let idp = @identity.DeterministicRecordIdProvider::new(1764312000000L)
  let batch = adapter.import_bytes(@utf8.encode(input), idp)
  let d = batch.records[0].data.unwrap()
  let edited : @v3.Danmaku = {
    ..d,
    content: Some({ body: @v3.DanmakuContent_Body::Text("新"), }),
  }
  let rec2 : @v3.DanmakuRecord = {
    ..batch.records[0],
    data: Some(edited),
    content_digest: Some(@digest.semantic_digest(edited)),
  }
  let edited_batch : @v3.DanmakuBundle = { ..batch, records: [rec2], }
  let out = @adapter_api.DanmakuTransformer::export_bytes(
    @json.JiongciyuanJsonTransformer::new(),
    edited_batch,
  )
  let root = export_root(out)
  let arr = items_of_export(root)
  guard! arr[0] is @jsonlib.Json::Object(item)
  guard! item.get("content") is Some(@jsonlib.Json::String(content_str))
  guard! @jsonlib.parse(content_str) is @jsonlib.Json::Object(cm)
  assert_eq(cm.get("content"), Some(@jsonlib.Json::string("新")))
  assert_eq(cm.get("color"), Some(@jsonlib.Json::number(4294967295.0)))
  assert_eq(cm.get("type"), Some(@jsonlib.Json::number(0.0)))
  assert_eq(cm.get("extra"), Some(@jsonlib.Json::number(123.0)))
}

///|
test "跨格式 Embed：生成规范 content 与内嵌载体并还原；二次导出继续带载体" {
  let foreign = @contract.sample_foreign_bundle()
  let transformer : &@adapter_api.DanmakuTransformer = @json.JiongciyuanJsonTransformer::new()
  let out = transformer.export_bytes(foreign)
  let root = export_root(out)
  guard! root.get("dan_any") is Some(@jsonlib.Json::Object(info))
  assert_eq(info.get("data"), Some(@jsonlib.Json::string("foreign-media")))
  let arr = items_of_export(root)
  assert_eq(arr.length(), 1)
  guard! arr[0] is @jsonlib.Json::Object(item)
  assert_true(item.get("id") is Some(@jsonlib.Json::Null))
  assert_true(item.get("uid") is Some(@jsonlib.Json::Null))
  assert_eq(item.get("time_point"), Some(@jsonlib.Json::number(12345.0)))
  guard! item.get("content") is Some(@jsonlib.Json::String(content_str))
  guard! @jsonlib.parse(content_str) is @jsonlib.Json::Object(cm)
  assert_eq(
    cm.get("content"),
    Some(@jsonlib.Json::string("跨格式测试弹幕")),
  )
  assert_eq(
    cm.get("color"),
    Some(@jsonlib.Json::number(0xCC66CCFFU.to_double())),
  )
  assert_eq(cm.get("type"), Some(@jsonlib.Json::number(2.0)))
  guard! item.get("dan_any") is Some(@jsonlib.Json::String(embedded))
  assert_true(embedded != "lossy")
  assert_true(embedded.length() > 20)
  let adapter : &@adapter_api.DanmakuAdapter = @json.JiongciyuanJsonAdapter::new()
  let idp = @identity.DeterministicRecordIdProvider::new(1764312000000L)
  let batch2 = adapter.import_bytes(out, idp)
  assert_eq(batch2.records.length(), 1)
  assert_eq(batch2.records[0].id, "foreign-rec-1")
  assert_eq(
    batch2.records[0].content_digest.unwrap(),
    foreign.records[0].content_digest.unwrap(),
  )
  assert_eq(batch2.records[0].data.unwrap().author.unwrap().id.unwrap(), {
    domain: "foreign",
    id: "u-foreign",
  })
  assert_true(
    @json_ext.origin_fidelity(batch2.origin_metas, batch2.origins[0]).unwrap().note
    .unwrap()
    .contains("内嵌无损还原"),
  )
  assert_true(
    batch2.origins[0].extensions
    .iter()
    .any(e => e.payload_type == "jiongciyuan.extra"),
  )
  @contract.assert_bundle_contract(batch2)
  let out2 = transformer.export_bytes(batch2)
  let root2 = export_root(out2)
  let arr2 = items_of_export(root2)
  guard! arr2[0] is @jsonlib.Json::Object(item2)
  assert_true(item2.get("id") is Some(@jsonlib.Json::Null))
  guard! item2.get("dan_any") is Some(@jsonlib.Json::String(embedded2))
  assert_true(embedded2 != "lossy")
}

///|
test "恢复记录忽略外层不可信字段；纯文本原生 content 往返保持" {
  let transformer : &@adapter_api.DanmakuTransformer = @json.JiongciyuanJsonTransformer::new()
  let foreign = @contract.sample_foreign_bundle()
  let out = transformer.export_bytes(foreign)
  let root = export_root(out)
  let arr = items_of_export(root)
  guard! arr[0] is @jsonlib.Json::Object(item)
  guard! item.get("dan_any") is Some(@jsonlib.Json::String(embedded))
  let legacy = "{\"data\":{\"items\":[{\"id\":999,\"uid\":888,\"time_point\":1,\"content\":\"{\\\"content\\\":\\\"fake\\\",\\\"type\\\":4}\",\"dan_any\":\"" +
    embedded +
    "\"}]}}"
  let adapter : &@adapter_api.DanmakuAdapter = @json.JiongciyuanJsonAdapter::new()
  let idp = @identity.DeterministicRecordIdProvider::new(1764312000000L)
  let batch = adapter.import_bytes(@utf8.encode(legacy), idp)
  @contract.assert_bundle_contract(batch)
  assert_eq(batch.records[0].id, "foreign-rec-1")
  assert_true(batch.origins[0].source_danmaku is None)
  assert_true(batch.origins[0].source_author is None)
  assert_true(
    batch.origins[0].extensions
    .iter()
    .all(e => e.payload_type != "dan_any.platform_id"),
  )
  let out2 = transformer.export_bytes(batch)
  let root2 = export_root(out2)
  let arr2 = items_of_export(root2)
  guard! arr2[0] is @jsonlib.Json::Object(item2)
  assert_true(item2.get("id") is Some(@jsonlib.Json::Null))
  assert_true(item2.get("uid") is Some(@jsonlib.Json::Null))
  assert_true(item2.get("dan_any") is Some(@jsonlib.Json::String(_)))
  // 纯文本 content 往返
  let plain = "{\"data\":{\"total\":1,\"items\":[{\"id\":\"p\",\"uid\":1,\"time_point\":10,\"content\":\"纯文本\"}]}}"
  let b1 = adapter.import_bytes(@utf8.encode(plain), idp)
  let o1 = transformer.export_bytes(b1)
  let a1 = items_of_export(export_root(o1))
  guard! a1[0] is @jsonlib.Json::Object(p1)
  assert_eq(p1.get("content"), Some(@jsonlib.Json::string("纯文本")))
  let b2 = adapter.import_bytes(o1, idp)
  assert_eq(b2.records[0].id, "p")
  assert_eq(
    b2.records[0].data.unwrap().content.unwrap().body,
    @v3.DanmakuContent_Body::Text("纯文本"),
  )
}

///|
test "跨格式 Lossy 导出带 lossy；重导入抛 LossyReimportRejected；Pure 省略载体" {
  let transformer : &@adapter_api.DanmakuTransformer = @json.JiongciyuanJsonTransformer::with_options(
    @adapter_api.ExportEmbedPolicy::Lossy,
  )
  let foreign = @contract.sample_foreign_bundle()
  let out = transformer.export_bytes(foreign)
  let root = export_root(out)
  guard! root.get("dan_any") is Some(@jsonlib.Json::Object(_))
  let arr = items_of_export(root)
  for item in arr {
    guard! item is @jsonlib.Json::Object(obj)
    assert_eq(obj.get("dan_any"), Some(@jsonlib.Json::string("lossy")))
  }
  let adapter : &@adapter_api.DanmakuAdapter = @json.JiongciyuanJsonAdapter::new()
  let idp = @identity.DeterministicRecordIdProvider::new(1764312000000L)
  let raised = Ref(false)
  let r : Result[Unit, Error] = try {
    ignore(adapter.import_bytes(out, idp))
    Ok(())
  } catch {
    e => {
      if e is @adapter_api.AdapterError::LossyReimportRejected(_) {
        raised.val = true
      }
      Ok(())
    }
  }
  ignore(r)
  assert_true(raised.val)
  // Pure：根与逐条均无 dan_any
  let pure_cfg = Bytes::from_array([b'\x08', b'\x02'])
  let plain_tf : &@adapter_api.DanmakuTransformer = @json.JiongciyuanJsonTransformer::new()
  let pure_out = plain_tf.export_bytes_with_config(foreign, pure_cfg)
  let pure_root = export_root(pure_out)
  assert_true(pure_root.get("dan_any") is None)
  for item in items_of_export(pure_root) {
    guard! item is @jsonlib.Json::Object(obj)
    assert_true(obj.get("dan_any") is None)
  }
  // 原生 Pure 同样无 dan_any
  let native = adapter.import_bytes(@utf8.encode(sample_jiongciyuan()), idp)
  let native_pure = plain_tf.export_bytes_with_config(native, pure_cfg)
  let nr = export_root(native_pure)
  assert_true(nr.get("dan_any") is None)
  for item in items_of_export(nr) {
    guard! item is @jsonlib.Json::Object(obj)
    assert_true(obj.get("dan_any") is None)
  }
}

///|
test "内嵌 dan_any 被篡改 → MalformedInput；重复 id 保留并由 import_dedupe 折叠" {
  let transformer : &@adapter_api.DanmakuTransformer = @json.JiongciyuanJsonTransformer::new()
  let out_bytes = transformer.export_bytes(@contract.sample_foreign_bundle())
  let out = @utf8.decode(out_bytes.clamped_view())
  let needle = "\"dan_any\":\""
  let start = match find_sub(out, needle) {
    Some(i) => i + needle.length()
    None => abort("missing dan_any")
  }
  let tampered = out[:start].to_owned() + "b" + out[start + 1:].to_owned()
  let adapter : &@adapter_api.DanmakuAdapter = @json.JiongciyuanJsonAdapter::new()
  let idp = @identity.DeterministicRecordIdProvider::new(1764312000000L)
  let raised = Ref(false)
  let r : Result[Unit, Error] = try {
    ignore(adapter.import_bytes(@utf8.encode(tampered), idp))
    Ok(())
  } catch {
    e => {
      if e is @adapter_api.AdapterError::MalformedInput(_) {
        raised.val = true
      }
      Ok(())
    }
  }
  ignore(r)
  assert_true(raised.val)
  // 重复 id 不丢弃
  let dup = "{\"data\":{\"total\":2,\"items\":[{\"id\":1,\"uid\":1,\"time_point\":1,\"content\":\"{\\\"content\\\":\\\"a\\\"}\"},{\"id\":1,\"uid\":1,\"time_point\":2,\"content\":\"{\\\"content\\\":\\\"a\\\"}\"}]}}"
  let batch = adapter.import_bytes(@utf8.encode(dup), idp)
  assert_eq(batch.records.length(), 2)
  assert_eq(batch.records[0].id, "1")
  assert_eq(batch.records[1].id, "1")
  @contract.assert_bundle_contract(batch)
  let (deduped, _) = @processing.import_dedupe(batch)
  assert_eq(deduped.records.length(), 1)
}

///|
test "超大数字不回绕；裸根数组按 item/FieldLoss 处理" {
  let adapter : &@adapter_api.DanmakuAdapter = @json.JiongciyuanJsonAdapter::new()
  let idp : &@identity.RecordIdProvider = @identity.DeterministicRecordIdProvider::new(
    1764312000000L,
  )
  let huge = "{\"data\":{\"total\":2,\"items\":[{\"id\":1,\"uid\":1,\"time_point\":999999999999999999999999999999999999999999,\"content\":\"{\\\"content\\\":\\\"x\\\"}\"},{\"id\":2,\"uid\":1,\"time_point\":100,\"content\":\"{\\\"content\\\":\\\"y\\\",\\\"color\\\":999999999999999999999999999999}\"}]}}"
  let batch = adapter.import_bytes(@utf8.encode(huge), idp)
  assert_eq(batch.records.length(), 1)
  assert_eq(batch.records[0].id, "2")
  assert_eq(
    batch.records[0].data.unwrap().appearance.unwrap().font.unwrap().color_argb.unwrap(),
    0xFFFFFFFFU,
  )
  let paths = batch.preservation.unwrap().field_losses.map(l => l.field_path)
  assert_true(paths.contains("items[0].time_point"))
  assert_true(paths.contains("items[1].content.color"))
  let bare = adapter.import_bytes(@utf8.encode("[42]"), idp)
  assert_eq(bare.records.length(), 0)
  let bare_paths = bare.preservation.unwrap().field_losses.map(l => l.field_path)
  assert_true(bare_paths.contains("items[0]"))
}

///|
test "原生导出按当前语义回放或重建 id/uid/opacity" {
  let adapter : &@adapter_api.DanmakuAdapter = @json.JiongciyuanJsonAdapter::new()
  let idp : &@identity.RecordIdProvider = @identity.DeterministicRecordIdProvider::new(
    1764312000000L,
  )
  let input = "{\"data\":{\"total\":1,\"items\":[{\"id\":7,\"uid\":9,\"time_point\":1000,\"content\":\"{\\\"content\\\":\\\"x\\\",\\\"color\\\":2147483648,\\\"type\\\":0}\"}]}}"
  let batch = adapter.import_bytes(@utf8.encode(input), idp)
  // 未编辑：原始 content 原文回放（含精确 alpha 128）
  let raw_out = @adapter_api.DanmakuTransformer::export_bytes(
    @json.JiongciyuanJsonTransformer::new(),
    batch,
  )
  let raw_item = items_of_export(export_root(raw_out))[0]
  guard! raw_item is @jsonlib.Json::Object(rawm)
  guard! rawm.get("content") is Some(@jsonlib.Json::String(raw_content))
  guard! @jsonlib.parse(raw_content) is @jsonlib.Json::Object(rcm)
  assert_eq(
    rcm.get("color"),
    Some(@jsonlib.Json::number(0x80000000U.to_double())),
  )
  // 编辑 opacity/author/source_danmaku 后按当前语义重建
  let d = batch.records[0].data.unwrap()
  let font : @v3.FontStyle = {
    ..d.appearance.unwrap().font.unwrap(),
    opacity: Some(80U),
  }
  let app : @v3.Appearance = { ..d.appearance.unwrap(), font: Some(font), }
  let edited_d : @v3.Danmaku = {
    ..d,
    appearance: Some(app),
    author: Some({ id: Some({ domain: "jiongciyuan", id: "123", }), }),
  }
  let edited_rec : @v3.DanmakuRecord = {
    ..batch.records[0],
    data: Some(edited_d),
    content_digest: Some(@digest.semantic_digest(edited_d)),
  }
  let edited_origin : @v3.OriginRecord = {
    ..batch.origins[0],
    source_danmaku: Some({ domain: "jiongciyuan", id: "456", }),
  }
  let edited_batch : @v3.DanmakuBundle = {
    ..batch,
    records: [edited_rec],
    origins: [edited_origin],
  }
  let out = @adapter_api.DanmakuTransformer::export_bytes(
    @json.JiongciyuanJsonTransformer::new(),
    edited_batch,
  )
  let arr = items_of_export(export_root(out))
  guard! arr[0] is @jsonlib.Json::Object(item)
  assert_eq(item.get("id"), Some(@jsonlib.Json::number(456.0)))
  assert_eq(item.get("uid"), Some(@jsonlib.Json::number(123.0)))
  guard! item.get("content") is Some(@jsonlib.Json::String(content_str))
  guard! @jsonlib.parse(content_str) is @jsonlib.Json::Object(cm)
  assert_eq(cm.get("content"), Some(@jsonlib.Json::string("x")))
  assert_eq(
    cm.get("color"),
    Some(@jsonlib.Json::number(0xCC000000U.to_double())),
  )
  assert_eq(cm.get("type"), Some(@jsonlib.Json::number(0.0)))
}

///|
test "多 origin 归因：native/restored/foreign 顺序无关" {
  let adapter : &@adapter_api.DanmakuAdapter = @json.JiongciyuanJsonAdapter::new()
  let idp : &@identity.RecordIdProvider = @identity.DeterministicRecordIdProvider::new(
    1764312000000L,
  )
  let base = adapter.import_bytes(
    @utf8.encode(
      "{\"data\":{\"items\":[{\"id\":1,\"uid\":2,\"time_point\":1,\"content\":\"{\\\"content\\\":\\\"A\\\"}\"}]}}",
    ),
    idp,
  )
  let record = base.records[0]
  let native = base.origins[0]
  let restored : @v3.OriginRecord = {
    ..native,
    id: "restored-origin",
    extensions: [@dan_any.make_restored_carrier_ext("jiongciyuan", "dan_any")],
  }
  let foreign : @v3.OriginRecord = {
    ..native,
    id: "foreign-origin",
    meta_index: 1U,
    source_danmaku: None,
    source_author: None,
    extensions: [],
  }
  let order_metas : Array[@v3.OriginMeta] = [
    {
      platform: "jiongciyuan",
      format: "jiongciyuan.json",
      source_media: None,
      adapter_id: @json.JIONGCIYUAN_JSON_ID,
      adapter_version: "0.1.0",
      default_fidelity: None,
      extensions: [],
    },
    {
      platform: "bili",
      format: "bili.json",
      source_media: None,
      adapter_id: "dan_any.adapter.bili",
      adapter_version: "0.1.0",
      default_fidelity: None,
      extensions: [],
    },
  ]
  @contract.assert_origin_order_invariant(
    @json.JiongciyuanJsonTransformer::new(),
    record,
    native,
    restored,
    foreign,
    origin_metas=order_metas,
  )
}

///|
test "边界值：opacity/alpha 边界、负 int32 颜色与 32 位边界" {
  let adapter : &@adapter_api.DanmakuAdapter = @json.JiongciyuanJsonAdapter::new()
  let idp : &@identity.RecordIdProvider = @identity.DeterministicRecordIdProvider::new(
    1764312000000L,
  )
  let input = "{\"data\":{\"items\":[{\"id\":1,\"uid\":1,\"time_point\":1,\"content\":\"{\\\"content\\\":\\\"a\\\",\\\"color\\\":4261412864}\"},{\"id\":2,\"uid\":1,\"time_point\":2,\"content\":\"{\\\"content\\\":\\\"b\\\",\\\"color\\\":33488896}\"},{\"id\":3,\"uid\":1,\"time_point\":3,\"content\":\"{\\\"content\\\":\\\"c\\\",\\\"color\\\":-1}\"},{\"id\":4,\"uid\":1,\"time_point\":4,\"content\":\"{\\\"content\\\":\\\"d\\\",\\\"color\\\":-2147483648}\"},{\"id\":5,\"uid\":1,\"time_point\":5,\"content\":\"{\\\"content\\\":\\\"e\\\",\\\"color\\\":4294967296}\"},{\"id\":6,\"uid\":1,\"time_point\":6,\"content\":\"{\\\"content\\\":\\\"f\\\",\\\"color\\\":4294967295}\"}]}}"
  let batch = adapter.import_bytes(@utf8.encode(input), idp)
  assert_eq(batch.records.length(), 6)
  let font = fn(i : Int32) -> @v3.FontStyle {
    batch.records[i].data.unwrap().appearance.unwrap().font.unwrap()
  }
  assert_eq(font(0).color_argb.unwrap(), 0xFE000000U)
  assert_eq(font(0).opacity.unwrap(), 100U)
  assert_eq(font(1).color_argb.unwrap(), 0x01FF0000U)
  assert_eq(font(1).opacity.unwrap(), 0U)
  assert_eq(font(2).color_argb.unwrap(), 0xFFFFFFFFU)
  assert_eq(font(2).opacity, None)
  assert_eq(font(3).color_argb.unwrap(), 0x80000000U)
  assert_eq(font(3).opacity.unwrap(), 50U)
  assert_eq(font(4).color_argb.unwrap(), 0xFFFFFFFFU)
  assert_eq(font(4).opacity, None)
  assert_eq(font(5).color_argb.unwrap(), 0xFFFFFFFFU)
  assert_eq(font(5).opacity, None)
  let paths = batch.preservation.unwrap().field_losses.map(l => l.field_path)
  assert_true(paths.contains("items[4].content.color"))
  // 编辑文本触发重建：alpha=254/0 应精确保留（opacity 与 alpha 一致时不重算）
  let edited_records : Array[@v3.DanmakuRecord] = []
  for i in 0..<2 {
    let d = batch.records[i].data.unwrap()
    let edited_d : @v3.Danmaku = {
      ..d,
      content: Some({
        body: @v3.DanmakuContent_Body::Text(if i == 0 { "a2" } else { "b2" }),
      }),
    }
    edited_records.push({
      ..batch.records[i],
      data: Some(edited_d),
      content_digest: Some(@digest.semantic_digest(edited_d)),
    })
  }
  let bundle : @v3.DanmakuBundle = {
    ..batch,
    records: edited_records,
    origin_links: batch.origin_links[:2].to_owned(),
  }
  let out = @adapter_api.DanmakuTransformer::export_bytes(
    @json.JiongciyuanJsonTransformer::new(),
    bundle,
  )
  let arr = items_of_export(export_root(out))
  assert_eq(arr.length(), 2)
  guard! arr[0] is @jsonlib.Json::Object(i0)
  guard! i0.get("content") is Some(@jsonlib.Json::String(c0))
  guard! @jsonlib.parse(c0) is @jsonlib.Json::Object(cm0)
  assert_eq(
    cm0.get("color"),
    Some(@jsonlib.Json::number(0xFE000000U.to_double())),
  )
  guard! arr[1] is @jsonlib.Json::Object(i1)
  guard! i1.get("content") is Some(@jsonlib.Json::String(c1))
  guard! @jsonlib.parse(c1) is @jsonlib.Json::Object(cm1)
  assert_eq(
    cm1.get("color"),
    Some(@jsonlib.Json::number(0x01FF0000U.to_double())),
  )
}

///|
test "原生导出：无 extra / 非规范数字文本 / 外域 domain 与裸数组有效条目" {
  let adapter : &@adapter_api.DanmakuAdapter = @json.JiongciyuanJsonAdapter::new()
  let idp : &@identity.RecordIdProvider = @identity.DeterministicRecordIdProvider::new(
    1764312000000L,
  )
  let input = "{\"data\":{\"items\":[{\"id\":\"00123\",\"uid\":\" 42\",\"time_point\":100,\"content\":\"{\\\"content\\\":\\\"x\\\"}\"}]}}"
  let batch = adapter.import_bytes(@utf8.encode(input), idp)
  let transformer = @json.JiongciyuanJsonTransformer::new()
  // 无 extra：当前 source_danmaku/author 非规范文本原样输出字符串，不转数字
  let origin_no_extra : @v3.OriginRecord = {
    ..batch.origins[0],
    extensions: [],
  }
  let no_extra_batch : @v3.DanmakuBundle = {
    ..batch,
    origins: [origin_no_extra],
  }
  let out1 = @adapter_api.DanmakuTransformer::export_bytes(
    transformer, no_extra_batch,
  )
  let arr1 = items_of_export(export_root(out1))
  guard! arr1[0] is @jsonlib.Json::Object(item1)
  assert_eq(item1.get("id"), Some(@jsonlib.Json::string("00123")))
  assert_eq(item1.get("uid"), Some(@jsonlib.Json::string(" 42")))
  // 外域 domain：不把外域 ID 写成本平台 id/uid
  let foreign_id_origin : @v3.OriginRecord = {
    ..batch.origins[0],
    source_danmaku: Some({ domain: "other", id: "999", }),
  }
  let d = batch.records[0].data.unwrap()
  let foreign_author_d : @v3.Danmaku = {
    ..d,
    author: Some({ id: Some({ domain: "other", id: "999", }), }),
  }
  let foreign_author_rec : @v3.DanmakuRecord = {
    ..batch.records[0],
    data: Some(foreign_author_d),
    content_digest: Some(@digest.semantic_digest(foreign_author_d)),
  }
  let foreign_batch : @v3.DanmakuBundle = {
    ..batch,
    records: [foreign_author_rec],
    origins: [foreign_id_origin],
  }
  let out2 = @adapter_api.DanmakuTransformer::export_bytes(
    transformer, foreign_batch,
  )
  let arr2 = items_of_export(export_root(out2))
  guard! arr2[0] is @jsonlib.Json::Object(item2)
  assert_true(item2.get("id") is Some(@jsonlib.Json::Null))
  assert_true(item2.get("uid") is Some(@jsonlib.Json::Null))
  // 裸根数组有效条目正常导入
  let bare = adapter.import_bytes(
    @utf8.encode(
      "[{\"id\":1,\"uid\":2,\"time_point\":100,\"content\":\"{\\\"content\\\":\\\"a\\\"}\"}]",
    ),
    idp,
  )
  assert_eq(bare.records.length(), 1)
  assert_eq(bare.records[0].id, "1")
  // raw uid=0/缺失编辑作者时的导出
  let uid0 = adapter.import_bytes(
    @utf8.encode(
      "{\"data\":{\"items\":[{\"id\":1,\"uid\":0,\"time_point\":1,\"content\":\"{\\\"content\\\":\\\"a\\\"}\"},{\"id\":2,\"time_point\":1,\"content\":\"{\\\"content\\\":\\\"b\\\"}\"}]}}",
    ),
    idp,
  )
  let raw_out = @adapter_api.DanmakuTransformer::export_bytes(transformer, uid0)
  let raw_arr = items_of_export(export_root(raw_out))
  guard! raw_arr[0] is @jsonlib.Json::Object(ri0)
  assert_eq(ri0.get("uid"), Some(@jsonlib.Json::number(0.0)))
  guard! raw_arr[1] is @jsonlib.Json::Object(ri1)
  assert_true(ri1.get("uid") is Some(@jsonlib.Json::Null))
  // 编辑作者为规范数字字符串 → 输出 JSON number；非规范 → 字符串
  let d0 = uid0.records[0].data.unwrap()
  let edit_author : @v3.Danmaku = {
    ..d0,
    author: Some({ id: Some({ domain: "jiongciyuan", id: "0042", }), }),
  }
  let rec_edit : @v3.DanmakuRecord = {
    ..uid0.records[0],
    data: Some(edit_author),
    content_digest: Some(@digest.semantic_digest(edit_author)),
  }
  let b_edit : @v3.DanmakuBundle = {
    ..uid0,
    records: [rec_edit],
    origin_links: [uid0.origin_links[0]],
  }
  let out_edit = @adapter_api.DanmakuTransformer::export_bytes(
    transformer, b_edit,
  )
  let arr_edit = items_of_export(export_root(out_edit))
  guard! arr_edit[0] is @jsonlib.Json::Object(ie)
  assert_eq(ie.get("uid"), Some(@jsonlib.Json::string("0042")))
}

///|
test "uid=\"anonymous\" 字符串作者：导入/原生回放/重导入一致" {
  let adapter : &@adapter_api.DanmakuAdapter = @json.JiongciyuanJsonAdapter::new()
  let idp : &@identity.RecordIdProvider = @identity.DeterministicRecordIdProvider::new(
    1764312000000L,
  )
  let input = "{\"data\":{\"items\":[{\"id\":1,\"uid\":\"anonymous\",\"time_point\":100,\"content\":\"{\\\"content\\\":\\\"a\\\"}\"}]}}"
  let batch = adapter.import_bytes(@utf8.encode(input), idp)
  assert_eq(batch.records[0].data.unwrap().author.unwrap().id.unwrap(), {
    domain: "jiongciyuan",
    id: "anonymous",
  })
  let transformer = @json.JiongciyuanJsonTransformer::new()
  let out = @adapter_api.DanmakuTransformer::export_bytes(transformer, batch)
  let arr = items_of_export(export_root(out))
  guard! arr[0] is @jsonlib.Json::Object(item)
  assert_eq(item.get("uid"), Some(@jsonlib.Json::string("anonymous")))
  let again = adapter.import_bytes(out, idp)
  assert_eq(again.records[0].data.unwrap().author.unwrap().id.unwrap(), {
    domain: "jiongciyuan",
    id: "anonymous",
  })
  assert_eq(again.records[0].id, batch.records[0].id)
  assert_eq(again.records[0].content_digest, batch.records[0].content_digest)
}

///|
fn find_sub(s : String, needle : String) -> Int32? {
  let n = needle.length()
  let limit = s.length() - n
  let mut i = 0
  while i <= limit {
    let mut ok = true
    let mut k = 0
    while k < n {
      if s.get_char(i + k) != needle.get_char(k) {
        ok = false
        break
      }
      k += 1
    }
    if ok {
      return Some(i)
    }
    i += 1
  }
  None
}

///|
fn parity_batch() -> @v3.DanmakuBundle {
  let records : Array[@v3.DanmakuRecord] = []
  for i in 0..<5 {
    let danmaku : @v3.Danmaku = {
      time: Some({
        position_ms: (i * 1200).reinterpret_as_uint(),
        duration_ms: None,
      }),
      author: Some({ id: Some({ domain: "d", id: "u\{i}", }), }),
      classification: Some({ tags: [], }),
      appearance: Some({
        placement: @v3.Placement::PLACEMENT_SCROLL_RTL,
        font: Some({
          size_px: None,
          color_argb: Some(0xFFFFFFFFU),
          opacity: None,
          gradient: None,
          bold: None,
        }),
      }),
      content: Some({ body: @v3.DanmakuContent_Body::Text("文本\{i}"), }),
      send_time: None,
    }
    records.push({
      id: "r\{i}",
      data: Some(danmaku),
      content_digest: Some(@digest.semantic_digest(danmaku)),
    })
  }
  {
    records,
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
test "分片导出会话：budget 1/7/1000 与单次导出逐字节一致" {
  let batch = parity_batch()
  let one_shot = @adapter_api.DanmakuTransformer::export_bytes(
    @json.JiongciyuanJsonTransformer::new(),
    batch,
  )
  for budget in [1, 7, 1000] {
    let session = @json.JiongciyuanJsonExportSession::new(
      @json.JiongciyuanJsonTransformer::new(),
      batch,
    )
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
  let cfg = Bytes::from_array([b'\x08', b'\x01'])
  let one_shot_cfg = @adapter_api.DanmakuTransformer::export_bytes_with_config(
    @json.JiongciyuanJsonTransformer::new(),
    batch,
    cfg,
  )
  let session2 = @json.JiongciyuanJsonExportSession::new_with_config(
    @json.JiongciyuanJsonTransformer::new(),
    batch,
    cfg,
  )
  let mut out2 : Bytes = Bytes::make(0, b'\x00')
  let mut steps2 = 0
  while steps2 < 1000 {
    steps2 += 1
    match session2.step(1) {
      @adapter_api.ExportStep::Running(_, _) => ()
      @adapter_api.ExportStep::Done(bytes) => {
        out2 = bytes
        break
      }
    }
  }
  assert_eq(out2, one_shot_cfg)
}

///|
test "统一契约：native/restored/lossy/pure/order/no-id 往返" {
  let adapter : &@adapter_api.DanmakuAdapter = @json.JiongciyuanJsonAdapter::with_media_id(
    "media-42",
  )
  let native_transformer : &@adapter_api.DanmakuTransformer = @json.JiongciyuanJsonTransformer::new()
  @contract.assert_native_roundtrip(
    adapter,
    native_transformer,
    @utf8.encode(sample_jiongciyuan()),
  )
  @contract.assert_restored_roundtrip(
    adapter,
    native_transformer,
    @contract.sample_foreign_bundle(),
  )
  let lossy : &@adapter_api.DanmakuTransformer = @json.JiongciyuanJsonTransformer::with_options(
    @adapter_api.ExportEmbedPolicy::Lossy,
  )
  let pure : &@adapter_api.DanmakuTransformer = @json.JiongciyuanJsonTransformer::with_options(
    @adapter_api.ExportEmbedPolicy::Pure,
  )
  @contract.assert_lossy_and_pure(
    adapter,
    lossy,
    pure,
    @contract.sample_foreign_bundle(),
  )
}

///|
fn sample_jiongciyuan_bullet() -> String {
  "{\"code\":200,\"message\":\"操作成功\",\"data\":[{\"time\":12,\"list\":[{\"my\":false,\"content\":\"半透明\",\"color\":\"#80FF0000\"},{\"content\":\" 无颜色 \",\"unknown\":42}]},{\"time\":8,\"list\":[{\"my\":false,\"content\":\"滚动\",\"color\":\"#ffffff\"},{\"my\":true,\"content\":\"红色\",\"color\":\"#FF0000\",\"extra_key\":\"keep\"}]}],\"timestamp\":1797768906605,\"costMs\":10,\"traceId\":null}"
}

///|
test "detect：新格式官方信封 / 空分组数组 / 多层 data / 裸分组数组" {
  let adapter : &@adapter_api.DanmakuAdapter = @json.JiongciyuanJsonAdapter::new()
  assert_true(adapter.detect(@utf8.encode(sample_jiongciyuan_bullet())))
  assert_true(
    adapter.detect(
      @utf8.encode("{\"code\":200,\"message\":\"操作成功\",\"data\":[]}"),
    ),
  )
  assert_true(
    adapter.detect(
      @utf8.encode(
        "{\"data\":{\"code\":200,\"message\":\"ok\",\"data\":[{\"time\":1,\"list\":[{\"content\":\"a\",\"color\":\"#ffffff\"}]}]}}",
      ),
    ),
  )
  assert_true(
    adapter.detect(
      @utf8.encode(
        "[{\"time\":\"1\",\"list\":[{\"content\":\"a\",\"color\":\"#fff\"}]}]",
      ),
    ),
  )
  // 反例：非对象/空 data 无信封/旧格式伪分组/普通列表
  assert_true(adapter.detect(@utf8.encode("{\"data\":[]}")) == false)
  assert_true(
    adapter.detect(
      @utf8.encode(
        "{\"data\":[{\"time\":1,\"list\":[{\"time_point\":1,\"content\":\"x\"}]}]}",
      ),
    ) ==
    false,
  )
  assert_true(
    adapter.detect(@utf8.encode("[{\"time\":1,\"list\":[\"not-object\"]}]")) ==
    false,
  )
  assert_true(
    adapter.detect(
      @utf8.encode(
        "{\"code\":200,\"message\":\"ok\",\"data\":[{\"time\":\"bad\",\"list\":[{\"content\":\"a\",\"color\":\"#ffffff\"}]}]}",
      ),
    ) ==
    false,
  )
}

///|
test "新格式字段映射：秒→毫秒、hex 颜色、my 扩展、无作者/平台 ID" {
  let adapter : &@adapter_api.DanmakuAdapter = @json.JiongciyuanJsonAdapter::with_media_id(
    "media-bullet",
  )
  let idp : &@identity.RecordIdProvider = @identity.DeterministicRecordIdProvider::new(
    1764312000000L,
  )
  let bytes = @utf8.encode(sample_jiongciyuan_bullet())
  let batch = adapter.import_bytes(bytes, idp)
  assert_eq(batch.records.length(), 4)
  // 分组顺序保持：time=12 的两条在前，time=8 的两条在后
  assert_eq(batch.records[0].data.unwrap().time.unwrap().position_ms, 12000U)
  assert_eq(batch.records[1].data.unwrap().time.unwrap().position_ms, 12000U)
  assert_eq(batch.records[2].data.unwrap().time.unwrap().position_ms, 8000U)
  assert_eq(batch.records[3].data.unwrap().time.unwrap().position_ms, 8000U)
  let d0 = batch.records[0].data.unwrap()
  assert_eq(d0.appearance.unwrap().placement, @v3.PLACEMENT_SCROLL_RTL)
  let f0 = d0.appearance.unwrap().font.unwrap()
  assert_eq(f0.color_argb.unwrap(), 0x80FF0000U)
  assert_eq(f0.opacity, Some(50U))
  assert_eq(d0.author, None)
  let d1 = batch.records[1].data.unwrap()
  guard! d1.content.unwrap().body is @v3.DanmakuContent_Body::Text(t1)
  assert_eq(t1, " 无颜色 ")
  assert_eq(
    d1.appearance.unwrap().font.unwrap().color_argb.unwrap(),
    0xFFFFFFFFU,
  )
  let d2 = batch.records[2].data.unwrap()
  assert_eq(
    d2.appearance.unwrap().font.unwrap().color_argb.unwrap(),
    0xFFFFFFFFU,
  )
  let d3 = batch.records[3].data.unwrap()
  assert_eq(
    d3.appearance.unwrap().font.unwrap().color_argb.unwrap(),
    0xFFFF0000U,
  )
  // 无平台 ID / 作者 / 平台 ID 扩展
  for i in 0..<batch.origins.length() {
    let o = batch.origins[i]
    assert_eq(@json_ext.origin_platform(batch.origin_metas, o), "jiongciyuan")
    assert_eq(@json_ext.origin_format(batch.origin_metas, o), "jiongciyuan.json")
    assert_eq(o.source_danmaku, None)
    assert_eq(o.source_author, None)
    assert_eq(@json_ext.origin_source_media(batch.origin_metas, o).unwrap().media_id, "media-bullet")
    assert_eq(@json_ext.read_platform_id(o), None)
    assert_true(o.id != "")
    let extra = @json_ext.read_ext_object(o, "jiongciyuan.bullet.extra")
    assert_true(extra.get("time") is Some(_))
    match extra.get("item") {
      Some(@jsonlib.Json::Object(m)) => {
        if i == 3 {
          match m.get("my") {
            Some(@jsonlib.Json::True) => ()
            _ => fail("my should be true")
          }
          assert_eq(m.get("extra_key"), Some(@jsonlib.Json::string("keep")))
        }
        assert_true(m.get("content") is Some(_))
      }
      _ => fail("missing bullet extra item")
    }
  }
  // 两条同秒同内容/同颜色的记录产生不同 id 与不冲突 origin id
  assert_true(batch.records[0].id != batch.records[1].id)
  assert_true(batch.origins[0].id != batch.origins[1].id)
  assert_true(batch.origins[2].id != batch.origins[3].id)
  assert_eq(batch.preservation.unwrap().field_losses.length(), 0)
  // 记录定位 Ordinal 为展平下标
  let links = batch.origin_links
  assert_eq(links.length(), 4)
  for i in 0..<links.length() {
    match links[i].origins[0].locator {
      Some(loc) =>
        match loc.locator {
          @v3.RecordLocator_Locator::Ordinal(n) =>
            assert_eq(n, i.reinterpret_as_uint())
          _ => fail("expected ordinal locator")
        }
      None => fail("missing locator")
    }
  }
}

///|
test "新格式非法字段：跳过并记 FieldLoss" {
  let adapter : &@adapter_api.DanmakuAdapter = @json.JiongciyuanJsonAdapter::new()
  let idp : &@identity.RecordIdProvider = @identity.DeterministicRecordIdProvider::new(
    1764312000000L,
  )
  let raw = "{\"code\":200,\"message\":\"操作成功\",\"data\":[{\"time\":-1,\"list\":[{\"content\":\"neg\",\"color\":\"#ffffff\"}]},{\"time\":4294968,\"list\":[{\"content\":\"overflow\",\"color\":\"#ffffff\"}]},{\"time\":2,\"list\":[\"not-object\",{\"content\":\"\",\"color\":\"#ffffff\"},{\"content\":\"   \",\"color\":\"#ffffff\"},{\"content\":123},{\"content\":\"bad-color\",\"color\":\"#fff\"},{\"content\":\"bad-color2\",\"color\":\"#12345\"},{\"content\":\"ok\",\"color\":\"#FFFFFF\"}]},{\"time\":3,\"list\":\"bad\"},42]}"
  let batch = adapter.import_bytes(@utf8.encode(raw), idp)
  assert_eq(batch.records.length(), 3)
  assert_eq(batch.records[0].data.unwrap().time.unwrap().position_ms, 2000U)
  assert_eq(
    batch.records[0].data.unwrap().appearance.unwrap().font.unwrap().color_argb.unwrap(),
    0xFFFFFFFFU,
  )
  assert_eq(
    batch.records[1].data.unwrap().appearance.unwrap().font.unwrap().color_argb.unwrap(),
    0xFFFFFFFFU,
  )
  assert_eq(batch.preservation.unwrap().field_losses.length(), 10)
}

///|
test "新格式原生导出：分组 time 秒、my/颜色/未知键回放、Pure 省略 dan_any" {
  let adapter : &@adapter_api.DanmakuAdapter = @json.JiongciyuanJsonAdapter::with_media_id(
    "m-b",
  )
  let idp : &@identity.RecordIdProvider = @identity.DeterministicRecordIdProvider::new(
    1764312000000L,
  )
  let batch = adapter.import_bytes(
    @utf8.encode(sample_jiongciyuan_bullet()),
    idp,
  )
  let transformer : &@adapter_api.DanmakuTransformer = @json.JiongciyuanJsonTransformer::new()
  let out = @adapter_api.DanmakuTransformer::export_bytes(transformer, batch)
  let root = export_root(out)
  assert_eq(root.get("code"), Some(@jsonlib.Json::number(200.0)))
  assert_eq(root.get("message"), Some(@jsonlib.Json::string("操作成功")))
  assert_true(root.get(@dan_any.DAN_ANY_KEY) is Some(_))
  let groups : Array[@jsonlib.Json] = match root.get("data") {
    Some(@jsonlib.Json::Array(arr)) => arr
    _ => abort("expected new-format data array")
  }
  // 桶保持原分组顺序：time=12 在前、time=8 在后
  assert_eq(groups.length(), 2)
  let g12 = match groups[0] {
    @jsonlib.Json::Object(m) => m
    _ => abort("group not object")
  }
  assert_eq(g12.get("time"), Some(@jsonlib.Json::number(12.0)))
  let l12 = match g12.get("list") {
    Some(@jsonlib.Json::Array(arr)) => arr
    _ => abort("missing list")
  }
  assert_eq(l12.length(), 2)
  let it0 = match l12[0] {
    @jsonlib.Json::Object(m) => m
    _ => abort("item not object")
  }
  assert_eq(it0.get("my"), Some(@jsonlib.Json::boolean(false)))
  assert_eq(it0.get("content"), Some(@jsonlib.Json::string("半透明")))
  // 8 位 alpha 回放原文
  assert_eq(it0.get("color"), Some(@jsonlib.Json::string("#80FF0000")))
  let it1 = match l12[1] {
    @jsonlib.Json::Object(m) => m
    _ => abort("item not object")
  }
  assert_eq(it1.get("color"), Some(@jsonlib.Json::string("#ffffff")))
  assert_eq(it1.get("unknown"), Some(@jsonlib.Json::number(42.0)))
  let g8 = match groups[1] {
    @jsonlib.Json::Object(m) => m
    _ => abort("group not object")
  }
  assert_eq(g8.get("time"), Some(@jsonlib.Json::number(8.0)))
  let l8 = match g8.get("list") {
    Some(@jsonlib.Json::Array(arr)) => arr
    _ => abort("missing list")
  }
  let it2 = match l8[0] {
    @jsonlib.Json::Object(m) => m
    _ => abort("item not object")
  }
  assert_eq(it2.get("my"), Some(@jsonlib.Json::boolean(false)))
  assert_eq(it2.get("content"), Some(@jsonlib.Json::string("滚动")))
  assert_eq(it2.get("color"), Some(@jsonlib.Json::string("#ffffff")))
  let it3 = match l8[1] {
    @jsonlib.Json::Object(m) => m
    _ => abort("item not object")
  }
  assert_eq(it3.get("my"), Some(@jsonlib.Json::boolean(true)))
  assert_eq(it3.get("color"), Some(@jsonlib.Json::string("#FF0000")))
  assert_eq(it3.get("extra_key"), Some(@jsonlib.Json::string("keep")))
  // Pure 省略根级 dan_any，仍保持新格式结构
  let pureCfg = Bytes::from_array([b'\x08', b'\x02'])
  let pure = @adapter_api.DanmakuTransformer::export_bytes_with_config(
    transformer, batch, pureCfg,
  )
  let pure_root = export_root(pure)
  assert_eq(pure_root.get(@dan_any.DAN_ANY_KEY), None)
  assert_eq(
    pure_root.get("message"),
    Some(@jsonlib.Json::string("操作成功")),
  )
}

///|
test "新格式编辑后导出：时间/颜色/文本更新，未知键保留" {
  let adapter : &@adapter_api.DanmakuAdapter = @json.JiongciyuanJsonAdapter::new()
  let idp : &@identity.RecordIdProvider = @identity.DeterministicRecordIdProvider::new(
    1764312000000L,
  )
  let batch = adapter.import_bytes(
    @utf8.encode(sample_jiongciyuan_bullet()),
    idp,
  )
  // 修改第 4 条（time=8, extra_key=keep）→ time=9, 绿色, 新文本
  let records : Array[@v3.DanmakuRecord] = []
  for r in batch.records {
    records.push(r)
  }
  let target = records[3]
  let d = target.data.unwrap()
  let new_data : @v3.Danmaku = {
    ..d,
    time: Some({ position_ms: 9000U, duration_ms: None, }),
    appearance: Some({
      ..d.appearance.unwrap(),
      font: Some({
        ..d.appearance.unwrap().font.unwrap(),
        color_argb: Some(0xFF00FF00U),
        opacity: None,
      }),
    }),
    content: Some({ body: @v3.DanmakuContent_Body::Text("新文本"), }),
  }
  records[3] = {
    ..target,
    data: Some(new_data),
    content_digest: Some(@digest.semantic_digest(new_data)),
  }
  let edited : @v3.DanmakuBundle = { ..batch, records, }
  let out = @adapter_api.DanmakuTransformer::export_bytes(
    @json.JiongciyuanJsonTransformer::new(),
    edited,
  )
  let root = export_root(out)
  let groups = match root.get("data") {
    Some(@jsonlib.Json::Array(arr)) => arr
    _ => abort("expected new array")
  }
  assert_eq(groups.length(), 3)
  // time=9 的桶里应包含保留 extra_key 的编辑条目
  let mut g9 : Map[String, @jsonlib.Json] = Map([])
  for g in groups {
    match g {
      @jsonlib.Json::Object(m) =>
        if m.get("time") == Some(@jsonlib.Json::number(9.0)) {
          g9 = m
        }
      _ => ()
    }
  }
  assert_eq(g9.get("time"), Some(@jsonlib.Json::number(9.0)))
  let l9 = match g9.get("list") {
    Some(@jsonlib.Json::Array(arr)) => arr
    _ => abort("missing list")
  }
  let item = match l9[0] {
    @jsonlib.Json::Object(m) => m
    _ => abort("item not object")
  }
  assert_eq(item.get("content"), Some(@jsonlib.Json::string("新文本")))
  assert_eq(item.get("color"), Some(@jsonlib.Json::string("#00ff00")))
  assert_eq(item.get("extra_key"), Some(@jsonlib.Json::string("keep")))
  assert_eq(item.get("my"), Some(@jsonlib.Json::boolean(true)))
}

///|
test "新格式契约：native 往返、restored/lossy/pure 往返" {
  let adapter : &@adapter_api.DanmakuAdapter = @json.JiongciyuanJsonAdapter::with_media_id(
    "media-bullet",
  )
  let transformer : &@adapter_api.DanmakuTransformer = @json.JiongciyuanJsonTransformer::new()
  @contract.assert_native_roundtrip(
    adapter,
    transformer,
    @utf8.encode(sample_jiongciyuan_bullet()),
  )
  // 把新格式来源标记成 foreign，迫使导出走 dan_any 内嵌载体，验证新格式 restored 路径
  let idp : &@identity.RecordIdProvider = @identity.DeterministicRecordIdProvider::new(
    1764312000000L,
  )
  let b = adapter.import_bytes(@utf8.encode(sample_jiongciyuan_bullet()), idp)
  let foreign_metas : Array[@v3.OriginMeta] = b.origin_metas.map(m => { ..m, platform: "other", format: "other.json" })
  let foreign_bundle : @v3.DanmakuBundle = { ..b, origin_metas: foreign_metas, }
  @contract.assert_restored_roundtrip(adapter, transformer, foreign_bundle)
  let lossy : &@adapter_api.DanmakuTransformer = @json.JiongciyuanJsonTransformer::with_options(
    @adapter_api.ExportEmbedPolicy::Lossy,
  )
  let pure : &@adapter_api.DanmakuTransformer = @json.JiongciyuanJsonTransformer::with_options(
    @adapter_api.ExportEmbedPolicy::Pure,
  )
  @contract.assert_lossy_and_pure(adapter, lossy, pure, foreign_bundle)
}
