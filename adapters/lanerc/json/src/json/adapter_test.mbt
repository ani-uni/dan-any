///|
fn sample_lanerc() -> String {
  "{\"old_barrages\":[{\"id\":101,\"second\":12.34,\"content\":\"old one\",\"position\":1,\"bcolor\":\"#80ff0000\"},{\"id\":102,\"second\":\"3.5\",\"content\":\"old two\",\"position\":2,\"bcolor\":\"#00ff00\"}],\"new_barrages\":[{\"id\":\"n-1\",\"second\":5,\"content\":\"new one\",\"position\":0,\"bcolor\":255},{\"id\":101,\"second\":1,\"content\":\"dup\",\"position\":0,\"bcolor\":0}]}"
}

///|
fn sample_fields() -> String {
  "{\"old_barrages\":[{\"id\":1,\"second\":1,\"content\":\"a\",\"position\":0,\"bcolor\":\"#80ff0000\"},{\"id\":2,\"second\":2,\"content\":\"b\",\"position\":1,\"bcolor\":\"#00ff00\"},{\"id\":3,\"second\":3,\"content\":\"c\",\"position\":2,\"bcolor\":255},{\"id\":4,\"second\":4,\"content\":\"d\",\"position\":9,\"bcolor\":\"bad\"}]}"
}

///|
fn sample_invalid_items() -> String {
  "{\"old_barrages\":[{\"id\":\"bad-second\",\"second\":-1,\"content\":\"x\",\"position\":0,\"bcolor\":0},{\"id\":\"empty\",\"second\":1,\"content\":\"   \",\"position\":0,\"bcolor\":0},{\"id\":\"ok\",\"second\":1.25,\"content\":\" good \",\"position\":0,\"bcolor\":0}]}"
}

///|
fn extra_of_origin(o : @v3.OriginRecord) -> Map[String, @jsonlib.Json] {
  @json_ext.read_ext_object(o, "lanerc.extra")
}

///|
fn foreign_batch() -> @v3.DanmakuBundle {
  let d1 : @v3.Danmaku = {
    time: Some({ position_ms: 65000U, duration_ms: None }),
    author: Some({ id: Some({ domain: "bili", id: "u1" }) }),
    classification: Some({ tags: [] }),
    appearance: Some({
      placement: @v3.PLACEMENT_TOP,
      font: Some({
        size_px: Some(25U),
        color_argb: Some(0xFFFF0000U),
        opacity: None,
        gradient: None,
        bold: None,
      }),
    }),
    content: Some({ body: @v3.DanmakuContent_Body::Text("跨格式一") }),
    send_time: None,
  }
  let d2 : @v3.Danmaku = {
    time: Some({ position_ms: 12340U, duration_ms: None }),
    author: Some({ id: Some({ domain: "bili", id: "u2" }) }),
    classification: Some({ tags: [] }),
    appearance: Some({
      placement: @v3.PLACEMENT_BOTTOM,
      font: Some({
        size_px: Some(18U),
        color_argb: Some(0x80FF0000U),
        opacity: Some(50U),
        gradient: None,
        bold: None,
      }),
    }),
    content: Some({ body: @v3.DanmakuContent_Body::Text("跨格式二") }),
    send_time: None,
  }
  {
    records: [
      {
        id: "foreign-1",
        data: Some(d1),
        content_digest: Some(@digest.semantic_digest(d1)),
      },
      {
        id: "foreign-2",
        data: Some(d2),
        content_digest: Some(@digest.semantic_digest(d2)),
      },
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
fn parity_batch() -> @v3.DanmakuBundle {
  let records : Array[@v3.DanmakuRecord] = []
  for i in 0..<5 {
    let danmaku : @v3.Danmaku = {
      time: Some({ position_ms: (i * 1200).reinterpret_as_uint(), duration_ms: None }),
      author: Some({ id: Some({ domain: "d", id: "u\{i}" }) }),
      classification: Some({ tags: [] }),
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
      content: Some({ body: @v3.DanmakuContent_Body::Text("文本\{i}") }),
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
test "detect：plain 与多层 data 命中；其它格式不命中" {
  let adapter : &@adapter_api.DanmakuAdapter = @json.LanercJsonAdapter::new()
  assert_true(adapter.detect(@utf8.encode(sample_lanerc())))
  assert_true(adapter.detect(@utf8.encode("{\"code\":200,\"data\":{\"old_barrages\":[]}}")))
  assert_true(
    adapter.detect(
      @utf8.encode("{\"data\":{\"data\":{\"data\":{\"data\":{\"new_barrages\":[]}}}}}"),
    ),
  )
  assert_true(
    adapter.detect(
      @utf8.encode("{\"data\":{\"data\":{\"data\":{\"data\":{\"data\":{\"new_barrages\":[]}}}}}}"),
    ) == false,
  )
  // ddplay / dplayer / XML / invalid / 非对象
  assert_true(
    adapter.detect(
      @utf8.encode("{\"count\":1,\"comments\":[{\"cid\":1,\"p\":\"1,1,1,1\",\"m\":\"x\"}]}"),
    ) == false,
  )
  assert_true(
    adapter.detect(@utf8.encode("{\"code\":0,\"data\":[[1,0,1,\"a\",\"x\"]]}")) == false,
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
  let adapter = @json.LanercJsonAdapter::with_media_id("m1")
  let info = @adapter_api.DanmakuAdapter::info(adapter)
  assert_eq(info.id, @json.LANERC_JSON_ID)
  assert_eq(info.id, "dan_any.adapter.lanerc-json")
  assert_eq(info.version, "0.1.0")
  assert_eq(info.platform, "lanerc")
  assert_eq(info.platform, @json.LANERC_PLATFORM)
  assert_eq(info.carrier, "json")
  assert_eq(info.format_version, None)
  assert_eq(info.source, None)
  assert_eq(info.format_string(), "lanerc.json")
  let stream = @adapter_api.parse_stream(adapter)
  assert_eq(stream.info().id, @json.LANERC_JSON_ID)
  stream.push(@utf8.encode(sample_lanerc()))
  let idp : &@identity.RecordIdProvider = @identity.DeterministicRecordIdProvider::new(
    1764312000000L,
  )
  let batch = stream.finish(idp)
  assert_eq(batch.records.length(), 4)
}

///|
test "old/new 独立 ID 空间：跨桶同 id 不去重；字段映射与扩展" {
  let adapter : &@adapter_api.DanmakuAdapter = @json.LanercJsonAdapter::with_media_id(
    "media-42",
  )
  let idp : &@identity.RecordIdProvider = @identity.DeterministicRecordIdProvider::new(
    1764312000000L,
  )
  let bytes = @utf8.encode(sample_lanerc())
  let batch = adapter.import_bytes(bytes, idp)
  assert_eq(batch.records.length(), 4)
  assert_eq(batch.records[0].id, "old:101")
  assert_eq(batch.records[1].id, "old:102")
  assert_eq(batch.records[2].id, "new:n-1")
  assert_eq(batch.records[3].id, "new:101")
  let d0 = batch.records[0].data.unwrap()
  assert_eq(d0.time.unwrap().position_ms, 12340U)
  assert_eq(d0.appearance.unwrap().placement, @v3.PLACEMENT_TOP)
  let f0 = d0.appearance.unwrap().font.unwrap()
  assert_eq(f0.color_argb.unwrap(), 0x80FF0000U)
  assert_eq(f0.opacity.unwrap(), 50U)
  assert_eq(f0.size_px, None)
  guard! d0.content.unwrap().body is @v3.DanmakuContent_Body::Text(t0)
  assert_eq(t0, "old one")
  assert_true(d0.send_time is None)
  // new 数组字段：字符串秒、底部、6 位 hex、数字颜色
  let d1 = batch.records[1].data.unwrap()
  assert_eq(d1.time.unwrap().position_ms, 3500U)
  assert_eq(d1.appearance.unwrap().placement, @v3.PLACEMENT_BOTTOM)
  let f1 = d1.appearance.unwrap().font.unwrap()
  assert_eq(f1.color_argb.unwrap(), 0xFF00FF00U)
  assert_eq(f1.opacity, None)
  let d2 = batch.records[2].data.unwrap()
  assert_eq(d2.time.unwrap().position_ms, 5000U)
  assert_eq(d2.appearance.unwrap().placement, @v3.PLACEMENT_SCROLL_RTL)
  let f2 = d2.appearance.unwrap().font.unwrap()
  assert_eq(f2.color_argb.unwrap(), 0xFF0000FFU)
  assert_eq(f2.opacity, None)
  guard! batch.records[3].data.unwrap().content.unwrap().body is @v3.DanmakuContent_Body::Text(t3)
  assert_eq(t3, "dup")
  // 所有记录通过验证
  for r in batch.records {
    assert_eq(@validation.validate_record(r).length(), 0)
  }
  // 来源与扩展
  assert_eq(batch.origins.length(), 4)
  let o0 = batch.origins[0]
  assert_eq(@json_ext.origin_platform(batch.origin_metas, o0), "lanerc")
  assert_eq(@json_ext.origin_format(batch.origin_metas, o0), "lanerc.json")
  assert_eq(
    o0.id,
    @identity.origin_id_v1(
      "lanerc",
      media_id="media-42",
      danmaku_id="old:101",
      author_id="anonymous",
    ),
  )
  assert_eq(@json_ext.origin_source_media(batch.origin_metas, o0).unwrap(), { platform: "lanerc", media_id: "media-42" })
  assert_eq(o0.source_danmaku.unwrap(), { domain: "lanerc", id: "old:101" })
  assert_eq(o0.source_author.unwrap(), { domain: "lanerc", id: "anonymous" })
  let extra0 = extra_of_origin(o0)
  assert_eq(extra0.get("bucket"), Some(@jsonlib.Json::string("old")))
  assert_eq(extra0.get("position"), Some(@jsonlib.Json::number(1.0)))
  assert_eq(extra0.get("bcolor"), Some(@jsonlib.Json::string("#80ff0000")))
  assert_eq(extra0.get("id"), Some(@jsonlib.Json::number(101.0)))
  assert_eq(@json_ext.read_platform_id(o0), Some("old:101"))
  // 跨桶同 id 的 new 条目是独立身份
  let o3 = batch.origins[3]
  assert_eq(o3.source_danmaku.unwrap(), { domain: "lanerc", id: "new:101" })
  assert_eq(
    o3.id,
    @identity.origin_id_v1(
      "lanerc",
      media_id="media-42",
      danmaku_id="new:101",
      author_id="anonymous",
    ),
  )
  // Ordinal 定位
  guard! batch.origin_links[2].origins[0].locator is Some(loc)
  guard! loc.locator is @v3.RecordLocator_Locator::Ordinal(ord)
  assert_eq(ord, 2U)
  // 原始字节附件与 sha256
  assert_eq(batch.attachments.length(), 1)
  assert_eq(batch.attachments[0].data, bytes)
  assert_eq(
    batch.attachments[0].sha256,
    Bytes::from_array(@crypto.sha256(bytes)),
  )
  assert_eq(batch.weight_signals.length(), 0)
  let note = batch.preservation.unwrap().note.unwrap()
  assert_true(note.contains("send_time"))
}

///|
test "position 0/1/2 映射；未知 position 与非法 bcolor 记 FieldLoss 并回退" {
  let adapter : &@adapter_api.DanmakuAdapter = @json.LanercJsonAdapter::new()
  let idp : &@identity.RecordIdProvider = @identity.DeterministicRecordIdProvider::new(
    1764312000000L,
  )
  let batch = adapter.import_bytes(@utf8.encode(sample_fields()), idp)
  assert_eq(batch.records.length(), 4)
  assert_eq(
    batch.records[0].data.unwrap().appearance.unwrap().placement,
    @v3.PLACEMENT_SCROLL_RTL,
  )
  assert_eq(
    batch.records[1].data.unwrap().appearance.unwrap().placement,
    @v3.PLACEMENT_TOP,
  )
  assert_eq(
    batch.records[2].data.unwrap().appearance.unwrap().placement,
    @v3.PLACEMENT_BOTTOM,
  )
  let d3 = batch.records[3].data.unwrap()
  assert_eq(d3.appearance.unwrap().placement, @v3.PLACEMENT_SCROLL_RTL)
  let f3 = d3.appearance.unwrap().font.unwrap()
  assert_eq(f3.color_argb.unwrap(), 0xFFFFFFFFU)
  assert_eq(f3.opacity, None)
  let paths = batch.preservation.unwrap().field_losses.map(l => l.field_path)
  assert_true(paths.contains("old_barrages[3].position"))
  assert_true(paths.contains("old_barrages[3].bcolor"))
  assert_eq(
    @json_ext.origin_fidelity(batch.origin_metas, batch.origins[2]).unwrap().semantic_fidelity,
    @v3.FIDELITY_EXACT_SEMANTIC,
  )
  assert_eq(
    @json_ext.origin_fidelity(batch.origin_metas, batch.origins[3]).unwrap().semantic_fidelity,
    @v3.FIDELITY_PARTIAL,
  )
  for r in batch.records {
    assert_eq(@validation.validate_record(r).length(), 0)
  }
}

///|
test "second 非法/负跳过、空 content 跳过、content 去除首尾空白" {
  let adapter : &@adapter_api.DanmakuAdapter = @json.LanercJsonAdapter::new()
  let idp : &@identity.RecordIdProvider = @identity.DeterministicRecordIdProvider::new(
    1764312000000L,
  )
  let batch = adapter.import_bytes(@utf8.encode(sample_invalid_items()), idp)
  assert_eq(batch.records.length(), 1)
  assert_eq(batch.records[0].id, "old:ok")
  let d = batch.records[0].data.unwrap()
  assert_eq(d.time.unwrap().position_ms, 1250U)
  guard! d.content.unwrap().body is @v3.DanmakuContent_Body::Text(t)
  assert_eq(t, "good")
  let paths = batch.preservation.unwrap().field_losses.map(l => l.field_path)
  assert_true(paths.contains("old_barrages[0].second"))
  assert_true(paths.contains("old_barrages[1].content"))
  assert_eq(
    @json_ext.origin_fidelity(batch.origin_metas, batch.origins[0]).unwrap().semantic_fidelity,
    @v3.FIDELITY_EXACT_SEMANTIC,
  )
  assert_eq(@validation.validate_record(batch.records[0]).length(), 0)
}

///|
test "code >= 400 与缺失数组报 MalformedInput" {
  let adapter : &@adapter_api.DanmakuAdapter = @json.LanercJsonAdapter::new()
  let idp : &@identity.RecordIdProvider = @identity.DeterministicRecordIdProvider::new(
    1764312000000L,
  )
  let bad_code = "{\"code\":500,\"data\":{\"old_barrages\":[]}}"
  let raised_code = Ref(false)
  let r1 : Result[Unit, Error] = try {
    ignore(adapter.import_bytes(@utf8.encode(bad_code), idp))
    Ok(())
  } catch {
    e => {
      if e is @adapter_api.AdapterError::MalformedInput(_) {
        raised_code.val = true
      }
      Ok(())
    }
  }
  let _ = r1
  assert_true(raised_code.val)
  let bad_shape = "{\"code\":200,\"data\":{\"foo\":[]}}"
  let raised_shape = Ref(false)
  let r2 : Result[Unit, Error] = try {
    ignore(adapter.import_bytes(@utf8.encode(bad_shape), idp))
    Ok(())
  } catch {
    e => {
      if e is @adapter_api.AdapterError::MalformedInput(_) {
        raised_shape.val = true
      }
      Ok(())
    }
  }
  let _ = r2
  assert_true(raised_shape.val)
}

///|
test "import_bytes_with_config 注入 media_id" {
  let adapter : &@adapter_api.DanmakuAdapter = @json.LanercJsonAdapter::new()
  let idp : &@identity.RecordIdProvider = @identity.DeterministicRecordIdProvider::new(
    1764312000000L,
  )
  // AdapterImportOptions { media_id: "m-42" } = field 1 (wire 2) len 4
  let cfg = Bytes::from_array([
    b'\x0A', b'\x04', b'm', b'-', b'4', b'2',
  ])
  let batch = adapter.import_bytes_with_config(
    @utf8.encode(sample_lanerc()),
    idp,
    cfg,
  )
  assert_eq(@json_ext.origin_source_media(batch.origin_metas, batch.origins[0]).unwrap().media_id, "m-42")
  assert_eq(
    batch.origins[0].id,
    @identity.origin_id_v1(
      "lanerc",
      media_id="m-42",
      danmaku_id="old:101",
      author_id="anonymous",
    ),
  )
}

///|
test "同桶重复 id 导入保留；跨桶同 id 保留；import_dedupe 折叠重复" {
  let adapter : &@adapter_api.DanmakuAdapter = @json.LanercJsonAdapter::new()
  let idp : &@identity.RecordIdProvider = @identity.DeterministicRecordIdProvider::new(
    1764312000000L,
  )
  let text = "{\"old_barrages\":[{\"id\":1,\"second\":1,\"content\":\"first\",\"position\":0,\"bcolor\":\"#ffffffff\"},{\"id\":1,\"second\":2,\"content\":\"dup\",\"position\":0,\"bcolor\":\"#ffffffff\"}],\"new_barrages\":[{\"id\":1,\"second\":3,\"content\":\"new\",\"position\":0,\"bcolor\":\"#ffffffff\"}]}"
  let batch = adapter.import_bytes(@utf8.encode(text), idp)
  assert_eq(batch.records.length(), 3)
  assert_eq(batch.records[0].id, "old:1")
  assert_eq(batch.records[1].id, "old:1")
  assert_eq(batch.records[2].id, "new:1")
  @contract.assert_bundle_contract(batch)
  let losses = batch.preservation.unwrap().field_losses
  assert_true(
    losses.iter().all(l => l.field_path != "old_barrages[1].id"),
  )
  let (deduped, _) = @processing.import_dedupe(batch)
  assert_eq(deduped.records.length(), 2)
  assert_eq(deduped.records[0].id, "old:1")
  assert_eq(deduped.records[1].id, "new:1")
  guard! deduped.records[0].data.unwrap().content.unwrap().body is @v3.DanmakuContent_Body::Text(t0)
  assert_eq(t0, "dup")
  guard! deduped.records[1].data.unwrap().content.unwrap().body is @v3.DanmakuContent_Body::Text(t1)
  assert_eq(t1, "new")
  assert_true(deduped.dedupe_report is Some(_))
  for r in batch.records {
    assert_eq(@validation.validate_record(r).length(), 0)
  }
  // 首条同 id 校验失败不占位，后续同 id 仍可导入
  let idp2 = @identity.DeterministicRecordIdProvider::new(1764312000000L)
  let invalid_first = adapter.import_bytes(
    @utf8.encode(
      "{\"old_barrages\":[{\"id\":1,\"second\":-1,\"content\":\"bad\"},{\"id\":1,\"second\":2,\"content\":\"good\"}]}",
    ),
    idp2,
  )
  assert_eq(invalid_first.records.length(), 1)
  assert_eq(invalid_first.records[0].id, "old:1")
  guard! invalid_first.records[0].data.unwrap().content.unwrap().body is @v3.DanmakuContent_Body::Text(good)
  assert_eq(good, "good")
}

///|
test "非规范数字 id（101.0/1e2）导出重导入身份稳定" {
  let adapter : &@adapter_api.DanmakuAdapter = @json.LanercJsonAdapter::new()
  let idp = @identity.DeterministicRecordIdProvider::new(1764312000000L)
  let input = "{\"old_barrages\":[{\"id\":101.0,\"second\":1,\"content\":\"x\"},{\"id\":1e2,\"second\":2,\"content\":\"y\"}]}"
  let batch1 = adapter.import_bytes(@utf8.encode(input), idp)
  assert_eq(batch1.records[0].id, "old:101.0")
  assert_eq(batch1.records[1].id, "old:1e2")
  let transformer : &@adapter_api.DanmakuTransformer = @json.LanercJsonTransformer::new()
  let out = transformer.export_bytes(batch1)
  let idp2 = @identity.DeterministicRecordIdProvider::new(1764312000000L)
  let batch2 = adapter.import_bytes(out, idp2)
  assert_eq(batch2.records.length(), 2)
  assert_eq(batch2.records[0].id, "old:101.0")
  assert_eq(batch2.records[1].id, "old:1e2")
  assert_eq(batch2.origins[0].id, batch1.origins[0].id)
  assert_eq(batch2.origins[1].id, batch1.origins[1].id)
}

///|
test "缺失 id：前置跳过不影响 origin 回退、导出写 null、重导入不伪造平台身份" {
  let adapter : &@adapter_api.DanmakuAdapter = @json.LanercJsonAdapter::new()
  let idp = @identity.DeterministicRecordIdProvider::new(1764312000000L)
  let input = "{\"old_barrages\":[{\"id\":1,\"second\":-1,\"content\":\"bad\"},{\"second\":1,\"content\":\"x\"}]}"
  let batch1 = adapter.import_bytes(@utf8.encode(input), idp)
  assert_eq(batch1.records.length(), 1)
  let rid = batch1.records[0].id
  let transformer : &@adapter_api.DanmakuTransformer = @json.LanercJsonTransformer::new()
  let out = transformer.export_bytes(batch1)
  let root = @jsonlib.parse(@utf8.decode(out.clamped_view()))
  guard! root is @jsonlib.Json::Object(m)
  guard! m.get("old_barrages") is Some(@jsonlib.Json::Array(old_arr))
  assert_eq(old_arr.length(), 1)
  guard! old_arr[0] is @jsonlib.Json::Object(old0)
  assert_true(old0.get("id") is Some(@jsonlib.Json::Null))
  guard! old0.get("second") is Some(@jsonlib.Json::Number(sec, ..))
  assert_eq(sec, 1.0)
  let idp2 = @identity.DeterministicRecordIdProvider::new(1764312000000L)
  let batch2 = adapter.import_bytes(out, idp2)
  assert_eq(batch2.records.length(), 1)
  assert_eq(batch2.records[0].id, rid)
  assert_eq(batch2.origins[0].id, batch1.origins[0].id)
  assert_true(batch2.origins[0].source_danmaku is None)
  assert_true(
    batch2.origins[0].extensions.iter().all(e => e.payload_type != "dan_any.platform_id"),
  )
  // 空字符串 id 也归一化为 null
  let idp3 = @identity.DeterministicRecordIdProvider::new(1764312000000L)
  let empty_id = adapter.import_bytes(
    @utf8.encode("{\"old_barrages\":[{\"id\":\"\",\"second\":1,\"content\":\"y\"}]}"),
    idp3,
  )
  let out_empty = transformer.export_bytes(empty_id)
  let root_e = @jsonlib.parse(@utf8.decode(out_empty.clamped_view()))
  guard! root_e is @jsonlib.Json::Object(me)
  guard! me.get("old_barrages") is Some(@jsonlib.Json::Array(arr_e))
  guard! arr_e[0] is @jsonlib.Json::Object(obj_e)
  assert_true(obj_e.get("id") is Some(@jsonlib.Json::Null))
  // 非法类型 id（bool/object 等）同样归一化为 null
  let idp4 = @identity.DeterministicRecordIdProvider::new(1764312000000L)
  let bad_id = adapter.import_bytes(
    @utf8.encode("{\"old_barrages\":[{\"id\":true,\"second\":1,\"content\":\"z\"}]}"),
    idp4,
  )
  let out_bad = transformer.export_bytes(bad_id)
  let root_b = @jsonlib.parse(@utf8.decode(out_bad.clamped_view()))
  guard! root_b is @jsonlib.Json::Object(mb)
  guard! mb.get("old_barrages") is Some(@jsonlib.Json::Array(arr_b))
  guard! arr_b[0] is @jsonlib.Json::Object(obj_b)
  assert_true(obj_b.get("id") is Some(@jsonlib.Json::Null))
}

///|
test "原生往返：bucket/bcolor/position/id 还原，记录与 digest 一致" {
  let adapter_plain = @json.LanercJsonAdapter::with_media_id("media-42")
  let adapter : &@adapter_api.DanmakuAdapter = adapter_plain
  let idp : &@identity.RecordIdProvider = @identity.DeterministicRecordIdProvider::new(
    1764312000000L,
  )
  let batch1 = adapter.import_bytes(@utf8.encode(sample_lanerc()), idp)
  let transformer : &@adapter_api.DanmakuTransformer = @json.LanercJsonTransformer::new()
  let out = transformer.export_bytes(batch1)
  let root = @jsonlib.parse(@utf8.decode(out.clamped_view()))
  guard! root is @jsonlib.Json::Object(m)
  guard! m.get("dan_any") is Some(@jsonlib.Json::Object(info))
  assert_eq(info.get("client"), Some(@jsonlib.Json::string("dan-any")))
  assert_eq(info.get("impl"), Some(@jsonlib.Json::string("mbt")))
  assert_eq(
    info.get("transformer"),
    Some(@jsonlib.Json::string(@json.LANERC_JSON_TRANSFORMER_ID)),
  )
  assert_eq(info.get("data"), Some(@jsonlib.Json::string("media-42")))
  guard! m.get("old_barrages") is Some(@jsonlib.Json::Array(old_arr))
  guard! m.get("new_barrages") is Some(@jsonlib.Json::Array(new_arr))
  assert_eq(old_arr.length(), 2)
  assert_eq(new_arr.length(), 2)
  guard! old_arr[0] is @jsonlib.Json::Object(old0)
  assert_true(old0.get("dan_any") is None)
  assert_eq(old0.get("id"), Some(@jsonlib.Json::number(101.0)))
  assert_eq(old0.get("bcolor"), Some(@jsonlib.Json::string("#80ff0000")))
  assert_eq(old0.get("position"), Some(@jsonlib.Json::number(1.0)))
  guard! old0.get("second") is Some(@jsonlib.Json::Number(sec0, ..))
  assert_eq(sec0, 12.34)
  assert_eq(old0.get("content"), Some(@jsonlib.Json::string("old one")))
  guard! new_arr[0] is @jsonlib.Json::Object(new0)
  assert_eq(new0.get("id"), Some(@jsonlib.Json::string("n-1")))
  assert_eq(new0.get("bcolor"), Some(@jsonlib.Json::number(255.0)))
  assert_eq(new0.get("position"), Some(@jsonlib.Json::number(0.0)))
  guard! new_arr[1] is @jsonlib.Json::Object(new1)
  assert_eq(new1.get("id"), Some(@jsonlib.Json::number(101.0)))
  // 重导入
  let batch2 = adapter.import_bytes(out, idp)
  assert_eq(batch2.records.length(), 4)
  for i in 0..<4 {
    assert_eq(batch2.records[i].id, batch1.records[i].id)
    assert_eq(batch2.records[i].data.unwrap(), batch1.records[i].data.unwrap())
    assert_eq(
      batch2.records[i].content_digest.unwrap(),
      batch1.records[i].content_digest.unwrap(),
    )
  }
}

///|
test "跨格式 Embed：进入 new_barrages 并内嵌无损还原；bcolor 支持 alpha" {
  let batch = foreign_batch()
  let transformer : &@adapter_api.DanmakuTransformer = @json.LanercJsonTransformer::new()
  let out = transformer.export_bytes(batch)
  let root = @jsonlib.parse(@utf8.decode(out.clamped_view()))
  guard! root is @jsonlib.Json::Object(m)
  guard! m.get("dan_any") is Some(@jsonlib.Json::Object(info))
  assert_eq(info.get("data"), Some(@jsonlib.Json::string("0")))
  guard! m.get("old_barrages") is Some(@jsonlib.Json::Array(old_arr))
  assert_true(old_arr.is_empty())
  guard! m.get("new_barrages") is Some(@jsonlib.Json::Array(new_arr))
  assert_eq(new_arr.length(), 2)
  guard! new_arr[0] is @jsonlib.Json::Object(item0)
  assert_true(item0.get("id") is Some(@jsonlib.Json::Null))
  assert_eq(item0.get("position"), Some(@jsonlib.Json::number(1.0)))
  assert_eq(item0.get("bcolor"), Some(@jsonlib.Json::string("#FF0000")))
  guard! item0.get("second") is Some(@jsonlib.Json::Number(sec0, ..))
  assert_eq(sec0, 65.0)
  guard! item0.get("dan_any") is Some(@jsonlib.Json::String(embedded0))
  assert_true(embedded0 != "lossy")
  assert_true(embedded0.length() > 20)
  guard! new_arr[1] is @jsonlib.Json::Object(item1)
  assert_eq(item1.get("position"), Some(@jsonlib.Json::number(2.0)))
  assert_eq(item1.get("bcolor"), Some(@jsonlib.Json::string("#80FF0000")))
  // 重导入：原记录 id/digest/非 lanerc 作者语义还原
  let adapter : &@adapter_api.DanmakuAdapter = @json.LanercJsonAdapter::new()
  let idp : &@identity.RecordIdProvider = @identity.DeterministicRecordIdProvider::new(
    1764312000000L,
  )
  let batch2 = adapter.import_bytes(out, idp)
  assert_eq(batch2.records.length(), 2)
  for i in 0..<2 {
    assert_eq(batch2.records[i].id, batch.records[i].id)
    assert_eq(
      batch2.records[i].content_digest.unwrap(),
      batch.records[i].content_digest.unwrap(),
    )
    assert_eq(
      @validation.validate_record(batch2.records[i]).length(),
      0,
    )
  }
  assert_eq(
    batch2.records[0].data.unwrap().author.unwrap().id.unwrap(),
    { domain: "bili", id: "u1" },
  )
  assert_true(
    @json_ext.origin_fidelity(batch2.origin_metas, batch2.origins[0]).unwrap().note.unwrap().contains("内嵌无损还原"),
  )
  // 恢复记录二次导出仍携带 dan_any 载体，不退化为原生 lanerc 记录
  let out2 = transformer.export_bytes(batch2)
  let root2 = @jsonlib.parse(@utf8.decode(out2.clamped_view()))
  guard! root2 is @jsonlib.Json::Object(m2)
  guard! m2.get("new_barrages") is Some(@jsonlib.Json::Array(arr2))
  guard! arr2[0] is @jsonlib.Json::Object(item2)
  assert_true(item2.get("id") is Some(@jsonlib.Json::Null))
  guard! item2.get("dan_any") is Some(@jsonlib.Json::String(embedded2))
  assert_true(embedded2 != "lossy")
  let batch3 = adapter.import_bytes(out2, idp)
  assert_eq(batch3.records.length(), batch2.records.length())
  for i in 0..<batch2.records.length() {
    assert_eq(batch3.records[i].id, batch2.records[i].id)
    assert_eq(
      batch3.records[i].content_digest.unwrap(),
      batch2.records[i].content_digest.unwrap(),
    )
  }
}

///|
test "恢复记录导出忽略外层不可信 id/字段；无载体标记的来源不按恢复来源处理" {
  let transformer : &@adapter_api.DanmakuTransformer = @json.LanercJsonTransformer::new()
  let base_out = transformer.export_bytes(foreign_batch())
  let base_root = @jsonlib.parse(@utf8.decode(base_out.clamped_view()))
  guard! base_root is @jsonlib.Json::Object(bm)
  guard! bm.get("new_barrages") is Some(@jsonlib.Json::Array(barr))
  guard! barr[0] is @jsonlib.Json::Object(bitem)
  guard! bitem.get("dan_any") is Some(@jsonlib.Json::String(embedded))
  let legacy = "{\"new_barrages\":[{\"id\":\"foreign-1\",\"second\":65,\"content\":\"跨格式一\",\"position\":0,\"bcolor\":\"#00FF00\",\"dan_any\":\"" + embedded + "\"}]}"
  let adapter : &@adapter_api.DanmakuAdapter = @json.LanercJsonAdapter::new()
  let idp = @identity.DeterministicRecordIdProvider::new(1764312000000L)
  let legacy_batch = adapter.import_bytes(@utf8.encode(legacy), idp)
  assert_eq(legacy_batch.records.length(), 1)
  assert_eq(legacy_batch.records[0].id, "foreign-1")
  @contract.assert_bundle_contract(legacy_batch)
  assert_true(legacy_batch.origins[0].source_danmaku is None)
  assert_true(legacy_batch.origins[0].source_author is None)
  assert_true(
    legacy_batch.origins[0].extensions.iter().all(e => e.payload_type != "dan_any.platform_id"),
  )
  let out = transformer.export_bytes(legacy_batch)
  let root = @jsonlib.parse(@utf8.decode(out.clamped_view()))
  guard! root is @jsonlib.Json::Object(m)
  guard! m.get("new_barrages") is Some(@jsonlib.Json::Array(arr))
  guard! arr[0] is @jsonlib.Json::Object(item)
  assert_true(item.get("id") is Some(@jsonlib.Json::Null))
  assert_eq(item.get("position"), Some(@jsonlib.Json::number(1.0)))
  assert_eq(item.get("bcolor"), Some(@jsonlib.Json::string("#FF0000")))
  assert_true(item.get("dan_any") is Some(@jsonlib.Json::String(_)))
  let idp2 = @identity.DeterministicRecordIdProvider::new(1764312000000L)
  let back = adapter.import_bytes(out, idp2)
  assert_eq(back.records.length(), 1)
  assert_eq(back.records[0].id, "foreign-1")
  assert_eq(back.origins[0].id, legacy_batch.origins[0].id)
  assert_true(back.origins[0].source_danmaku is None)
  assert_true(
    back.origins[0].extensions.iter().all(e => e.payload_type != "dan_any.platform_id"),
  )
  // 无 dan_any.restored_carrier 标记的来源不凭 fidelity note 识别为恢复来源
  let stripped_exts = legacy_batch.origins[0]
    .extensions
    .iter()
    .filter(e => e.payload_type != @dan_any.RESTORED_CARRIER_EXT_TYPE)
    .collect()
  let stripped_bundle : @v3.DanmakuBundle = {
    ..legacy_batch,
    origins: [{ ..legacy_batch.origins[0], extensions: stripped_exts }],
  }
  let stripped_out = transformer.export_bytes(stripped_bundle)
  let stripped_root = @jsonlib.parse(@utf8.decode(stripped_out.clamped_view()))
  guard! stripped_root is @jsonlib.Json::Object(ms)
  guard! ms.get("old_barrages") is Some(@jsonlib.Json::Array(old_s))
  guard! ms.get("new_barrages") is Some(@jsonlib.Json::Array(new_s))
  assert_true(old_s.is_empty())
  assert_eq(new_s.length(), 1)
  guard! new_s[0] is @jsonlib.Json::Object(ditem)
  assert_true(ditem.get("dan_any") is None)
  // 位于 old_barrages 的恢复记录默认导出到 new_barrages
  let legacy_old = "{\"old_barrages\":[{\"id\":\"foreign-1\",\"second\":65,\"content\":\"跨格式一\",\"position\":0,\"bcolor\":\"#00FF00\",\"dan_any\":\"" + embedded + "\"}]}"
  let idp3 = @identity.DeterministicRecordIdProvider::new(1764312000000L)
  let old_batch = adapter.import_bytes(@utf8.encode(legacy_old), idp3)
  let out_old = transformer.export_bytes(old_batch)
  let root_ol = @jsonlib.parse(@utf8.decode(out_old.clamped_view()))
  guard! root_ol is @jsonlib.Json::Object(mol)
  guard! mol.get("old_barrages") is Some(@jsonlib.Json::Array(old_arr_ol))
  guard! mol.get("new_barrages") is Some(@jsonlib.Json::Array(new_arr_ol))
  assert_true(old_arr_ol.is_empty())
  assert_eq(new_arr_ol.length(), 1)
}

///|
test "内嵌恢复记录 id 重复时导入保留并由 import_dedupe 折叠" {
  let transformer : &@adapter_api.DanmakuTransformer = @json.LanercJsonTransformer::new()
  let out = transformer.export_bytes(foreign_batch())
  let root = @jsonlib.parse(@utf8.decode(out.clamped_view()))
  guard! root is @jsonlib.Json::Object(m)
  guard! m.get("new_barrages") is Some(@jsonlib.Json::Array(arr))
  assert_eq(arr.length(), 2)
  let item_str = arr[0].stringify()
  let dup = "{\"new_barrages\":[" + item_str + "," + item_str + "]}"
  let adapter : &@adapter_api.DanmakuAdapter = @json.LanercJsonAdapter::new()
  let idp = @identity.DeterministicRecordIdProvider::new(1764312000000L)
  let batch = adapter.import_bytes(@utf8.encode(dup), idp)
  assert_eq(batch.records.length(), 2)
  assert_eq(batch.records[0].id, "foreign-1")
  assert_eq(batch.records[1].id, "foreign-1")
  @contract.assert_bundle_contract(batch)
  assert_true(
    batch.preservation
      .unwrap()
      .field_losses
      .iter()
      .all(l => l.field_path != "new_barrages[1].dan_any"),
  )
  let (deduped, _) = @processing.import_dedupe(batch)
  assert_eq(deduped.records.length(), 1)
  assert_eq(deduped.records[0].id, "foreign-1")
  @contract.assert_bundle_contract(deduped)
}

///|
test "多 origin 归因：原生 lanerc 优先于 restored 与非 lanerc（与顺序无关）" {
  let adapter : &@adapter_api.DanmakuAdapter = @json.LanercJsonAdapter::new()
  let idp = @identity.DeterministicRecordIdProvider::new(1764312000000L)
  let base = adapter.import_bytes(
    @utf8.encode(
      "{\"old_barrages\":[{\"id\":101,\"second\":1,\"content\":\"A\",\"position\":0,\"bcolor\":\"#ffffffff\"}]}",
    ),
    idp,
  )
  let native = base.origins[0]
  let restored : @v3.OriginRecord = {
    ..native,
    id: "restored-origin",
    extensions: [
      { payload_type: "lanerc.extra",
        data: @utf8.encode("{\"bucket\":\"new\",\"position\":0,\"bcolor\":\"#ffffffff\",\"id\":\"x\"}"),
      },
      @dan_any.make_restored_carrier_ext("lanerc", "dan_any"),
    ],
  }
  let att_restored : @v3.OriginAttachment = {
    origin_id: restored.id,
    locator: None,
    raw: None,
  }
  let att_native : @v3.OriginAttachment = {
    origin_id: native.id,
    locator: None,
    raw: None,
  }
  let records = base.records
  let foreign_meta : @v3.OriginMeta = {
    platform: "bili",
    format: "bili.json",
    source_media: None,
    adapter_id: "dan_any.adapter.bili",
    adapter_version: "0.1.0",
    default_fidelity: None,
    extensions: [],
  }
  let foreign_meta_idx = base.origin_metas.length().reinterpret_as_uint()
  let merged_metas = base.origin_metas.copy()
  merged_metas.push(foreign_meta)
  let foreign_origin : @v3.OriginRecord = {
    ..native,
    id: "other-origin",
    meta_index: foreign_meta_idx,
    source_danmaku: None,
    extensions: [],
  }
  let att_other : @v3.OriginAttachment = {
    origin_id: foreign_origin.id,
    locator: None,
    raw: None,
  }
  let rid = records[0].id
  let batch_rf : @v3.DanmakuBundle = {
    ..base,
    origin_metas: merged_metas,
    origins: [foreign_origin, restored, native],
    origin_links: [
      { record_id: rid, origins: [att_other, att_restored, att_native] },
    ],
  }
  let batch_nf : @v3.DanmakuBundle = {
    ..base,
    origins: [native, restored, foreign_origin],
    origin_links: [
      { record_id: rid, origins: [att_native, att_restored, att_other] },
    ],
  }
  let transformer : &@adapter_api.DanmakuTransformer = @json.LanercJsonTransformer::new()
  let out_rf = transformer.export_bytes(batch_rf)
  let out_nf = transformer.export_bytes(batch_nf)
  assert_eq(out_rf, out_nf)
  let root = @jsonlib.parse(@utf8.decode(out_rf.clamped_view()))
  guard! root is @jsonlib.Json::Object(m)
  guard! m.get("old_barrages") is Some(@jsonlib.Json::Array(old_arr))
  guard! m.get("new_barrages") is Some(@jsonlib.Json::Array(new_arr))
  assert_eq(old_arr.length(), 1)
  assert_true(new_arr.is_empty())
  guard! old_arr[0] is @jsonlib.Json::Object(item)
  assert_true(item.get("dan_any") is None)
}

///|
test "跨格式 Lossy 导出带 lossy；重导入抛 LossyReimportRejected" {
  let transformer : &@adapter_api.DanmakuTransformer = @json.LanercJsonTransformer::with_options(
    @adapter_api.ExportEmbedPolicy::Lossy,
  )
  let out = transformer.export_bytes(foreign_batch())
  let root = @jsonlib.parse(@utf8.decode(out.clamped_view()))
  guard! root is @jsonlib.Json::Object(m)
  guard! m.get("dan_any") is Some(@jsonlib.Json::Object(_))
  guard! m.get("new_barrages") is Some(@jsonlib.Json::Array(arr))
  assert_eq(arr.length(), 2)
  for item in arr {
    guard! item is @jsonlib.Json::Object(obj)
    assert_eq(obj.get("dan_any"), Some(@jsonlib.Json::string("lossy")))
  }
  let adapter : &@adapter_api.DanmakuAdapter = @json.LanercJsonAdapter::new()
  let idp : &@identity.RecordIdProvider = @identity.DeterministicRecordIdProvider::new(
    1764312000000L,
  )
  let raised = Ref(false)
  let msg = Ref("")
  let r : Result[Unit, Error] = try {
    ignore(adapter.import_bytes(out, idp))
    Ok(())
  } catch {
    e => {
      match e {
        @adapter_api.AdapterError::LossyReimportRejected(mm) => {
          raised.val = true
          msg.val = mm
        }
        _ => ()
      }
      Ok(())
    }
  }
  let _ = r
  assert_true(raised.val)
  assert_true(msg.val.contains("有损转换产物不允许反向还原"))
}

///|
test "Pure：根与逐条均无 dan_any（原生与跨格式）" {
  let transformer : &@adapter_api.DanmakuTransformer = @json.LanercJsonTransformer::new()
  let pure_cfg = Bytes::from_array([b'\x08', b'\x02'])
  // 跨格式
  let out_foreign = transformer.export_bytes_with_config(foreign_batch(), pure_cfg)
  let root_f = @jsonlib.parse(@utf8.decode(out_foreign.clamped_view()))
  guard! root_f is @jsonlib.Json::Object(mf)
  assert_true(mf.get("dan_any") is None)
  guard! mf.get("new_barrages") is Some(@jsonlib.Json::Array(arrf))
  for item in arrf {
    guard! item is @jsonlib.Json::Object(obj)
    assert_true(obj.get("dan_any") is None)
  }
  // 原生
  let adapter : &@adapter_api.DanmakuAdapter = @json.LanercJsonAdapter::new()
  let idp : &@identity.RecordIdProvider = @identity.DeterministicRecordIdProvider::new(
    1764312000000L,
  )
  let native = adapter.import_bytes(@utf8.encode(sample_lanerc()), idp)
  let out_native = transformer.export_bytes_with_config(native, pure_cfg)
  let root_n = @jsonlib.parse(@utf8.decode(out_native.clamped_view()))
  guard! root_n is @jsonlib.Json::Object(mn)
  assert_true(mn.get("dan_any") is None)
  guard! mn.get("old_barrages") is Some(@jsonlib.Json::Array(oldn))
  guard! mn.get("new_barrages") is Some(@jsonlib.Json::Array(newn))
  for item in oldn {
    guard! item is @jsonlib.Json::Object(obj)
    assert_true(obj.get("dan_any") is None)
  }
  for item in newn {
    guard! item is @jsonlib.Json::Object(obj)
    assert_true(obj.get("dan_any") is None)
  }
  // 配置 Embed/Lossy 覆盖默认
  let embed_cfg = Bytes::from_array([b'\x08', b'\x00'])
  let lossy_cfg = Bytes::from_array([b'\x08', b'\x01'])
  let out_lossy = transformer.export_bytes_with_config(foreign_batch(), lossy_cfg)
  let root_l = @jsonlib.parse(@utf8.decode(out_lossy.clamped_view()))
  guard! root_l is @jsonlib.Json::Object(ml)
  guard! ml.get("new_barrages") is Some(@jsonlib.Json::Array(arrl))
  guard! arrl[0] is @jsonlib.Json::Object(iteml)
  assert_eq(iteml.get("dan_any"), Some(@jsonlib.Json::string("lossy")))
  let out_embed = transformer.export_bytes_with_config(foreign_batch(), embed_cfg)
  let root_e = @jsonlib.parse(@utf8.decode(out_embed.clamped_view()))
  guard! root_e is @jsonlib.Json::Object(me)
  guard! me.get("new_barrages") is Some(@jsonlib.Json::Array(arre))
  guard! arre[0] is @jsonlib.Json::Object(iteme)
  guard! iteme.get("dan_any") is Some(@jsonlib.Json::String(embedded))
  assert_true(embedded != "lossy")
}

///|
test "内嵌 dan_any 被篡改 → MalformedInput" {
  let transformer : &@adapter_api.DanmakuTransformer = @json.LanercJsonTransformer::new()
  let out_bytes = transformer.export_bytes(foreign_batch())
  let out = @utf8.decode(out_bytes.clamped_view())
  let needle = "\"dan_any\":\""
  let start = match find_sub(out, needle) {
    Some(i) => i + needle.length()
    None => abort("missing dan_any")
  }
  let tampered = out[:start].to_owned() + "b" + out[start + 1:].to_owned()
  let adapter : &@adapter_api.DanmakuAdapter = @json.LanercJsonAdapter::new()
  let idp : &@identity.RecordIdProvider = @identity.DeterministicRecordIdProvider::new(
    1764312000000L,
  )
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
  let _ = r
  assert_true(raised.val)
}

///|
fn find_sub(s : String, needle : String) -> Int? {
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
test "分片导出会话：budget 1/7/1000 与单次导出逐字节一致" {
  let batch = parity_batch()
  let one_shot = @adapter_api.DanmakuTransformer::export_bytes(
    @json.LanercJsonTransformer::new(),
    batch,
  )
  for budget in [1, 7, 1000] {
    let session = @json.LanercJsonExportSession::new(
      @json.LanercJsonTransformer::new(),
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
  // 带配置的分片会话同样一致
  let cfg = Bytes::from_array([b'\x08', b'\x01'])
  let one_shot_cfg = @adapter_api.DanmakuTransformer::export_bytes_with_config(
    @json.LanercJsonTransformer::new(),
    batch,
    cfg,
  )
  let session2 = @json.LanercJsonExportSession::new_with_config(
    @json.LanercJsonTransformer::new(),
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
test "恢复记录位于无 ID 原生记录之前时 origin 往返稳定" {
  let transformer : &@adapter_api.DanmakuTransformer = @json.LanercJsonTransformer::new()
  let out = transformer.export_bytes(@contract.sample_foreign_bundle())
  let root = @jsonlib.parse(@utf8.decode(out.clamped_view()))
  guard! root is @jsonlib.Json::Object(m)
  guard! m.get("new_barrages") is Some(@jsonlib.Json::Array(arr))
  assert_eq(arr.length(), 1)
  let restored_item = arr[0].stringify()
  let input = "{\"old_barrages\":[" + restored_item + ",{\"second\":2,\"content\":\"无 id 原生\",\"position\":0,\"bcolor\":\"#ffffff\"}]}"
  let adapter : &@adapter_api.DanmakuAdapter = @json.LanercJsonAdapter::new()
  let batch1 = adapter.import_bytes(
    @utf8.encode(input),
    @identity.DeterministicRecordIdProvider::new(1764312000000L),
  )
  assert_eq(batch1.records.length(), 2)
  assert_eq(batch1.records[0].id, "foreign-rec-1")
  let native_id = batch1.records[1].id
  assert_true(batch1.origins[1].source_danmaku is None)
  @contract.assert_bundle_contract(batch1)
  let out2 = transformer.export_bytes(batch1)
  let batch2 = adapter.import_bytes(
    out2,
    @identity.DeterministicRecordIdProvider::new(1764312000000L),
  )
  assert_eq(batch2.records.length(), 2)
  @contract.assert_bundle_contract(batch2)
  let origin_of = fn(b : @v3.DanmakuBundle, rid : String) -> String {
    match @contract.first_origin_of(b, rid) {
      Some(o) => o.id
      None => abort("missing origin for \{rid}")
    }
  }
  assert_eq(
    origin_of(batch2, "foreign-rec-1"),
    origin_of(batch1, "foreign-rec-1"),
  )
  assert_eq(origin_of(batch2, native_id), origin_of(batch1, native_id))
}

///|
test "统一契约：native/restored/lossy/pure/order/no-id 往返" {
  let adapter : &@adapter_api.DanmakuAdapter = @json.LanercJsonAdapter::with_media_id(
    "media-42",
  )
  let native_transformer : &@adapter_api.DanmakuTransformer = @json.LanercJsonTransformer::new()
  @contract.assert_native_roundtrip(
    adapter,
    native_transformer,
    @utf8.encode(sample_lanerc()),
  )
  @contract.assert_restored_roundtrip(
    adapter,
    native_transformer,
    @contract.sample_foreign_bundle(),
  )
  let lossy : &@adapter_api.DanmakuTransformer = @json.LanercJsonTransformer::with_options(
    @adapter_api.ExportEmbedPolicy::Lossy,
  )
  let pure : &@adapter_api.DanmakuTransformer = @json.LanercJsonTransformer::with_options(
    @adapter_api.ExportEmbedPolicy::Pure,
  )
  @contract.assert_lossy_and_pure(
    adapter,
    lossy,
    pure,
    @contract.sample_foreign_bundle(),
  )
  let base = adapter.import_bytes(
    @utf8.encode(
      "{\"old_barrages\":[{\"id\":101,\"second\":1,\"content\":\"A\",\"position\":0,\"bcolor\":\"#ffffffff\"}]}",
    ),
    @identity.DeterministicRecordIdProvider::new(1764312000000L),
  )
  let native_origin : @v3.OriginRecord = {
    ..base.origins[0],
    meta_index: 0U,
  }
  let (restored_origin, _) = @dan_any.build_restored_origin(
    platform="lanerc",
    format="lanerc.json",
    adapter_id=@json.LANERC_JSON_ID,
    adapter_version="0.1.0",
    restored=base.records[0],
    media_id="media-42",
    ordinal=0,
  )
  let foreign_origin : @v3.OriginRecord = {
    ..native_origin,
    id: "foreign-origin",
    meta_index: 1U,
    source_danmaku: None,
    source_author: None,
    extensions: [],
  }
  @contract.assert_origin_order_invariant(
    native_transformer,
    base.records[0],
    native_origin,
    restored_origin,
    foreign_origin,
    origin_metas=[
      {
        platform: "lanerc",
        format: "lanerc.json",
        source_media: Some({ platform: "lanerc", media_id: "native-media-1" }),
        adapter_id: @json.LANERC_JSON_ID,
        adapter_version: "0.1.0",
        default_fidelity: None,
        extensions: [],
      },
      {
        platform: "bili",
        format: "bili.json",
        source_media: Some({ platform: "foreign", media_id: "foreign-media-999" }),
        adapter_id: "dan_any.adapter.bili",
        adapter_version: "0.1.0",
        default_fidelity: None,
        extensions: [],
      },
    ],
  )
  @contract.assert_no_id_roundtrip_stable(
    adapter,
    native_transformer,
    @utf8.encode(
      "{\"old_barrages\":[{\"second\":1,\"content\":\"无 id 甲\"},{\"second\":2,\"content\":\"无 id 乙\"}]}",
    ),
  )
}
