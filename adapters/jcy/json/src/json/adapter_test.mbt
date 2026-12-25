///|
fn sample_jcy() -> String {
  "{\"code\":200,\"message\":\"操作成功\",\"data\":[{\"time\":12,\"list\":[{\"my\":false,\"content\":\"半透明\",\"color\":\"#80FF0000\"},{\"content\":\" 无颜色 \",\"unknown\":42}]},{\"time\":8,\"list\":[{\"my\":false,\"content\":\"滚动\",\"color\":\"#ffffff\"},{\"my\":true,\"content\":\"红色\",\"color\":\"#FF0000\",\"extra_key\":\"keep\"}]}],\"timestamp\":1797768906605,\"costMs\":10,\"traceId\":null}"
}

///|
fn sample_legacy_items() -> String {
  "{\"code\":200,\"message\":\"success\",\"data\":{\"total\":1,\"items\":[{\"id\":1,\"uid\":1001,\"time_point\":8040,\"content\":\"{\\\"content\\\":\\\"滚动\\\",\\\"color\\\":4294967295,\\\"type\\\":0}\"}]}}"
}

///|
fn export_root(bytes : Bytes) -> Map[String, @jsonlib.Json] raise {
  match @jsonlib.parse(@utf8.decode(bytes.clamped_view())) {
    @jsonlib.Json::Object(m) => m
    _ => abort("export root is not object")
  }
}

///|
fn groups_of_export(
  root : Map[String, @jsonlib.Json],
) -> Array[@jsonlib.Json] raise {
  match root.get("data") {
    Some(@jsonlib.Json::Array(arr)) => arr
    _ => abort("missing data groups")
  }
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
test "detect：官方信封 / 空分组数组 / 多层 data / 裸分组数组命中；旧格式与其它格式不命中" {
  let adapter : &@adapter_api.DanmakuAdapter = @json.JcyJsonAdapter::new()
  assert_true(adapter.detect(@utf8.encode(sample_jcy())))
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
  // 反例：旧版 /app/danmu、其它平台 JSON、无信封空分页 / 空数组 / XML / 非 JSON
  assert_true(adapter.detect(@utf8.encode(sample_legacy_items())) == false)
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
  assert_true(
    adapter.detect(@utf8.encode("<i><d p=\"1,1,1,1\">x</d></i>")) == false,
  )
  assert_true(adapter.detect(@utf8.encode("not json")) == false)
  assert_true(adapter.detect(@utf8.encode("{}")) == false)
  assert_true(adapter.detect(@utf8.encode("[1,2]")) == false)
}

///|
test "meta：AdapterInfo 与流式入口" {
  let adapter = @json.JcyJsonAdapter::with_media_id("m1")
  let info = @adapter_api.DanmakuAdapter::info(adapter)
  assert_eq(info.id, @json.JCY_JSON_ID)
  assert_eq(info.id, "dan_any.adapter.jcy-json")
  assert_eq(info.version, "0.1.0")
  assert_eq(info.platform, "jcy")
  assert_eq(info.platform, @json.JCY_PLATFORM)
  assert_eq(info.carrier, "json")
  assert_eq(info.format_version, None)
  assert_eq(info.source, None)
  assert_eq(info.format_string(), "jcy.json")
  let stream = @adapter_api.parse_stream(adapter)
  assert_eq(stream.info().id, @json.JCY_JSON_ID)
  stream.push(@utf8.encode(sample_jcy()))
  let idp : &@identity.RecordIdProvider = @identity.DeterministicRecordIdProvider::new(
    1764312000000L,
  )
  let batch = stream.finish(idp)
  assert_eq(batch.records.length(), 4)
}

///|
test "字段映射：秒→毫秒、hex 颜色、my 扩展、无作者/平台 ID" {
  let adapter : &@adapter_api.DanmakuAdapter = @json.JcyJsonAdapter::with_media_id(
    "media-bullet",
  )
  let idp : &@identity.RecordIdProvider = @identity.DeterministicRecordIdProvider::new(
    1764312000000L,
  )
  let bytes = @utf8.encode(sample_jcy())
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
  assert_eq(f0.size_px, None)
  assert_eq(d0.author, None)
  assert_true(d0.send_time is None)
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
    assert_eq(@json_ext.origin_platform(batch.origin_metas, o), "jcy")
    assert_eq(@json_ext.origin_format(batch.origin_metas, o), "jcy.json")
    assert_eq(o.source_danmaku, None)
    assert_eq(o.source_author, None)
    assert_eq(
      @json_ext.origin_source_media(batch.origin_metas, o).unwrap().media_id,
      "media-bullet",
    )
    assert_eq(@json_ext.read_platform_id(o), None)
    assert_true(o.id != "")
    let extra = @json_ext.read_ext_object(o, "jcy.bullet.extra")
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
  assert_eq(batch.attachments.length(), 1)
  assert_eq(batch.attachments[0].data, bytes)
  assert_eq(
    batch.attachments[0].sha256,
    Bytes::from_array(@crypto.sha256(bytes)),
  )
  assert_eq(batch.weight_signals.length(), 0)
  let note = batch.preservation.unwrap().note.unwrap()
  assert_true(note.contains("position_ms"))
  for r in batch.records {
    assert_eq(@validation.validate_record(r).length(), 0)
  }
  @contract.assert_bundle_contract(batch)
}

///|
test "非法字段：跳过并记 FieldLoss；非法输入含旧格式均报 MalformedInput" {
  let adapter : &@adapter_api.DanmakuAdapter = @json.JcyJsonAdapter::new()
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
  for
    bad in [
      "not json",
      "{}",
      "{\"data\":{\"items\":{}}}",
      "{\"data\":[]}",
      sample_legacy_items(),
      "[42]",
    ] {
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
}

///|
test "import_bytes_with_config 注入 media_id" {
  let adapter : &@adapter_api.DanmakuAdapter = @json.JcyJsonAdapter::new()
  let idp : &@identity.RecordIdProvider = @identity.DeterministicRecordIdProvider::new(
    1764312000000L,
  )
  // AdapterImportOptions.media_id = 1 (string) -> tag 1, len 3, "vid-9"
  let cfg = Bytes::from_array([b'\x0a', b'\x05', b'v', b'i', b'd', b'-', b'9'])
  let batch = adapter.import_bytes_with_config(
    @utf8.encode(sample_jcy()),
    idp,
    cfg,
  )
  assert_eq(
    @json_ext.origin_source_media(batch.origin_metas, batch.origins[0]).unwrap().media_id,
    "vid-9",
  )
}

///|
test "原生导出：分组 time 秒、my/颜色/未知键回放、Pure 省略 dan_any、重导入稳定" {
  let adapter : &@adapter_api.DanmakuAdapter = @json.JcyJsonAdapter::with_media_id(
    "m-b",
  )
  let idp : &@identity.RecordIdProvider = @identity.DeterministicRecordIdProvider::new(
    1764312000000L,
  )
  let batch = adapter.import_bytes(@utf8.encode(sample_jcy()), idp)
  let transformer : &@adapter_api.DanmakuTransformer = @json.JcyJsonTransformer::new()
  let out = @adapter_api.DanmakuTransformer::export_bytes(transformer, batch)
  let root = export_root(out)
  assert_eq(root.get("code"), Some(@jsonlib.Json::number(200.0)))
  assert_eq(root.get("message"), Some(@jsonlib.Json::string("操作成功")))
  assert_true(root.get(@dan_any.DAN_ANY_KEY) is Some(_))
  guard! root.get("dan_any") is Some(@jsonlib.Json::Object(info))
  assert_eq(info.get("client"), Some(@jsonlib.Json::string("dan-any")))
  assert_eq(info.get("impl"), Some(@jsonlib.Json::string("mbt")))
  assert_eq(
    info.get("transformer"),
    Some(@jsonlib.Json::string(@json.JCY_JSON_TRANSFORMER_ID)),
  )
  assert_eq(info.get("data"), Some(@jsonlib.Json::string("m-b")))
  // 桶保持原分组顺序：time=12 在前、time=8 在后
  let groups = groups_of_export(root)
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
  assert_true(it0.get(@dan_any.DAN_ANY_KEY) is None)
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
  // 重导入一致
  let batch2 = adapter.import_bytes(out, idp)
  assert_eq(batch2.records.length(), 4)
  for i in 0..<4 {
    assert_eq(batch2.records[i].data.unwrap(), batch.records[i].data.unwrap())
    assert_eq(
      batch2.records[i].content_digest.unwrap(),
      batch.records[i].content_digest.unwrap(),
    )
  }
  // Pure 省略根级 dan_any，仍保持分组结构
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
  assert_eq(groups_of_export(pure_root).length(), 2)
}

///|
test "编辑后导出：时间/颜色/文本更新，未知键保留" {
  let adapter : &@adapter_api.DanmakuAdapter = @json.JcyJsonAdapter::new()
  let idp : &@identity.RecordIdProvider = @identity.DeterministicRecordIdProvider::new(
    1764312000000L,
  )
  let batch = adapter.import_bytes(@utf8.encode(sample_jcy()), idp)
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
    @json.JcyJsonTransformer::new(),
    edited,
  )
  let groups = groups_of_export(export_root(out))
  assert_eq(groups.length(), 3)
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
test "跨格式 Embed：写内嵌载体并还原；恢复记录忽略外层不可信字段" {
  let foreign = @contract.sample_foreign_bundle()
  let transformer : &@adapter_api.DanmakuTransformer = @json.JcyJsonTransformer::new()
  let out = transformer.export_bytes(foreign)
  let root = export_root(out)
  guard! root.get("dan_any") is Some(@jsonlib.Json::Object(info))
  assert_eq(info.get("data"), Some(@jsonlib.Json::string("foreign-media")))
  let groups = groups_of_export(root)
  assert_eq(groups.length(), 1)
  let g = match groups[0] {
    @jsonlib.Json::Object(m) => m
    _ => abort("group not object")
  }
  assert_eq(g.get("time"), Some(@jsonlib.Json::number(12.0)))
  let list = match g.get("list") {
    Some(@jsonlib.Json::Array(arr)) => arr
    _ => abort("missing list")
  }
  guard! list[0] is @jsonlib.Json::Object(item)
  assert_eq(
    item.get("content"),
    Some(@jsonlib.Json::string("跨格式测试弹幕")),
  )
  assert_eq(item.get("color"), Some(@jsonlib.Json::string("#cc66ccff")))
  assert_eq(item.get("my"), Some(@jsonlib.Json::boolean(false)))
  guard! item.get("dan_any") is Some(@jsonlib.Json::String(embedded))
  assert_true(embedded != "lossy")
  assert_true(embedded.length() > 20)
  let adapter : &@adapter_api.DanmakuAdapter = @json.JcyJsonAdapter::new()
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
    .any(e => e.payload_type == "jcy.bullet.extra"),
  )
  @contract.assert_bundle_contract(batch2)
  let out2 = transformer.export_bytes(batch2)
  let list2 = match groups_of_export(export_root(out2))[0] {
    @jsonlib.Json::Object(m) =>
      match m.get("list") {
        Some(@jsonlib.Json::Array(arr)) => arr
        _ => abort("missing list")
      }
    _ => abort("group not object")
  }
  guard! list2[0] is @jsonlib.Json::Object(item2)
  assert_true(item2.get("dan_any") is Some(@jsonlib.Json::String(_)))
  // 恢复载体忽略外层不可信字段
  let restored_input = "{\"code\":200,\"message\":\"操作成功\",\"data\":[{\"time\":1,\"list\":[{\"my\":true,\"content\":\"fake\",\"color\":\"#000000\",\"dan_any\":\"" +
    embedded +
    "\"}]}]}"
  let restored = adapter.import_bytes(@utf8.encode(restored_input), idp)
  @contract.assert_bundle_contract(restored)
  assert_eq(restored.records[0].id, "foreign-rec-1")
  assert_eq(
    restored.records[0].content_digest.unwrap(),
    foreign.records[0].content_digest.unwrap(),
  )
  assert_true(restored.origins[0].source_danmaku is None)
  assert_true(restored.origins[0].source_author is None)
}

///|
test "跨格式 Lossy / Pure 与篡改载体回归" {
  let transformer : &@adapter_api.DanmakuTransformer = @json.JcyJsonTransformer::with_options(
    @adapter_api.ExportEmbedPolicy::Lossy,
  )
  let foreign = @contract.sample_foreign_bundle()
  let out = transformer.export_bytes(foreign)
  let root = export_root(out)
  guard! root.get("dan_any") is Some(@jsonlib.Json::Object(_))
  for g in groups_of_export(root) {
    guard! g is @jsonlib.Json::Object(gm)
    guard! gm.get("list") is Some(@jsonlib.Json::Array(list))
    for item in list {
      guard! item is @jsonlib.Json::Object(obj)
      assert_eq(obj.get("dan_any"), Some(@jsonlib.Json::string("lossy")))
    }
  }
  let adapter : &@adapter_api.DanmakuAdapter = @json.JcyJsonAdapter::new()
  let idp = @identity.DeterministicRecordIdProvider::new(1764312000000L)
  let raised_lossy = Ref(false)
  let r : Result[Unit, Error] = try {
    ignore(adapter.import_bytes(out, idp))
    Ok(())
  } catch {
    e => {
      if e is @adapter_api.AdapterError::LossyReimportRejected(_) {
        raised_lossy.val = true
      }
      Ok(())
    }
  }
  ignore(r)
  assert_true(raised_lossy.val)
  // Pure：根与逐条均无 dan_any
  let pure_cfg = Bytes::from_array([b'\x08', b'\x02'])
  let plain_tf : &@adapter_api.DanmakuTransformer = @json.JcyJsonTransformer::new()
  let pure_out = plain_tf.export_bytes_with_config(foreign, pure_cfg)
  let pure_root = export_root(pure_out)
  assert_true(pure_root.get("dan_any") is None)
  for g in groups_of_export(pure_root) {
    guard! g is @jsonlib.Json::Object(gm)
    guard! gm.get("list") is Some(@jsonlib.Json::Array(list))
    for item in list {
      guard! item is @jsonlib.Json::Object(obj)
      assert_true(obj.get("dan_any") is None)
    }
  }
  // 篡改内嵌 dan_any → MalformedInput
  let embed_out = plain_tf.export_bytes(foreign)
  let text = @utf8.decode(embed_out.clamped_view())
  let needle = "\"dan_any\":\""
  let start = match find_sub(text, needle) {
    Some(i) => i + needle.length()
    None => abort("missing dan_any")
  }
  let tampered = text[:start].to_owned() + "b" + text[start + 1:].to_owned()
  let raised_bad = Ref(false)
  let r2 : Result[Unit, Error] = try {
    ignore(adapter.import_bytes(@utf8.encode(tampered), idp))
    Ok(())
  } catch {
    e => {
      if e is @adapter_api.AdapterError::MalformedInput(_) {
        raised_bad.val = true
      }
      Ok(())
    }
  }
  ignore(r2)
  assert_true(raised_bad.val)
}

///|
test "分片导出会话：budget 1/7/1000 与单次导出逐字节一致" {
  let batch = parity_batch()
  let one_shot = @adapter_api.DanmakuTransformer::export_bytes(
    @json.JcyJsonTransformer::new(),
    batch,
  )
  for budget in [1, 7, 1000] {
    let session = @json.JcyJsonExportSession::new(
      @json.JcyJsonTransformer::new(),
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
    @json.JcyJsonTransformer::new(),
    batch,
    cfg,
  )
  let session2 = @json.JcyJsonExportSession::new_with_config(
    @json.JcyJsonTransformer::new(),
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
test "多 origin 归因：native/restored/foreign 顺序无关" {
  let adapter : &@adapter_api.DanmakuAdapter = @json.JcyJsonAdapter::new()
  let idp : &@identity.RecordIdProvider = @identity.DeterministicRecordIdProvider::new(
    1764312000000L,
  )
  let base = adapter.import_bytes(@utf8.encode(sample_jcy()), idp)
  let record = base.records[0]
  let native = base.origins[0]
  let restored : @v3.OriginRecord = {
    ..native,
    id: "restored-origin",
    extensions: [@dan_any.make_restored_carrier_ext("jcy", "dan_any")],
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
      platform: "jcy",
      format: "jcy.json",
      source_media: None,
      adapter_id: @json.JCY_JSON_ID,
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
    @json.JcyJsonTransformer::new(),
    record,
    native,
    restored,
    foreign,
    origin_metas=order_metas,
  )
}

///|
test "统一契约：native 往返、restored/lossy/pure 往返" {
  let adapter : &@adapter_api.DanmakuAdapter = @json.JcyJsonAdapter::with_media_id(
    "media-bullet",
  )
  let transformer : &@adapter_api.DanmakuTransformer = @json.JcyJsonTransformer::new()
  @contract.assert_native_roundtrip(
    adapter,
    transformer,
    @utf8.encode(sample_jcy()),
  )
  let idp : &@identity.RecordIdProvider = @identity.DeterministicRecordIdProvider::new(
    1764312000000L,
  )
  let b = adapter.import_bytes(@utf8.encode(sample_jcy()), idp)
  let foreign_metas : Array[@v3.OriginMeta] = b.origin_metas.map(m => {
    ..m,
    platform: "other",
    format: "other.json",
  })
  let foreign_bundle : @v3.DanmakuBundle = { ..b, origin_metas: foreign_metas, }
  @contract.assert_restored_roundtrip(adapter, transformer, foreign_bundle)
  let lossy : &@adapter_api.DanmakuTransformer = @json.JcyJsonTransformer::with_options(
    @adapter_api.ExportEmbedPolicy::Lossy,
  )
  let pure : &@adapter_api.DanmakuTransformer = @json.JcyJsonTransformer::with_options(
    @adapter_api.ExportEmbedPolicy::Pure,
  )
  @contract.assert_lossy_and_pure(adapter, lossy, pure, foreign_bundle)
}

///|
test "多层 data 空信封与分组；跨格式导出保留 opacity 为 8 位 hex" {
  let adapter : &@adapter_api.DanmakuAdapter = @json.JcyJsonAdapter::new()
  let idp : &@identity.RecordIdProvider = @identity.DeterministicRecordIdProvider::new(
    1764312000000L,
  )
  let empty = "{\"code\":200,\"message\":\"操作成功\",\"data\":{\"data\":[]}}"
  assert_true(adapter.detect(@utf8.encode(empty)))
  let empty_batch = adapter.import_bytes(@utf8.encode(empty), idp)
  assert_eq(empty_batch.records.length(), 0)
  let nested = "{\"code\":200,\"message\":\"操作成功\",\"data\":{\"data\":[{\"time\":8,\"list\":[{\"my\":false,\"content\":\"嵌套\",\"color\":\"#ffffff\"}]}]}}"
  assert_true(adapter.detect(@utf8.encode(nested)))
  let nested_batch = adapter.import_bytes(@utf8.encode(nested), idp)
  assert_eq(nested_batch.records.length(), 1)
  assert_eq(
    nested_batch.records[0].data.unwrap().time.unwrap().position_ms,
    8000U,
  )
  let b = adapter.import_bytes(@utf8.encode(sample_jcy()), idp)
  let foreign_metas : Array[@v3.OriginMeta] = b.origin_metas.map(m => {
    ..m,
    platform: "other",
    format: "other.json",
  })
  let foreign_bundle : @v3.DanmakuBundle = { ..b, origin_metas: foreign_metas, }
  let out = @adapter_api.DanmakuTransformer::export_bytes(
    @json.JcyJsonTransformer::new(),
    foreign_bundle,
  )
  let groups = groups_of_export(export_root(out))
  let g12 = match groups[0] {
    @jsonlib.Json::Object(m) => m
    _ => abort("group not object")
  }
  let l12 = match g12.get("list") {
    Some(@jsonlib.Json::Array(arr)) => arr
    _ => abort("missing list")
  }
  guard! l12[0] is @jsonlib.Json::Object(item)
  assert_eq(item.get("color"), Some(@jsonlib.Json::string("#80ff0000")))
}
