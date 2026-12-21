///|
fn sample_dongmanguo() -> String {
  "{\"timestamp\":1797769932686,\"code\":200,\"success\":true,\"msg\":\"操作成功\",\"requestId\":\"req-1\",\"data\":{\"list\":[{\"id\":\"326765836264103946\",\"text\":\"滚动\",\"time\":325,\"color\":\"#FFFFFF\",\"author\":\"318258958771953664\",\"likes\":1,\"fontSize\":25,\"skinId\":\"0\",\"authorType\":\"user\",\"reportableTarget\":true,\"unknownRoll\":true},{\"id\":2,\"text\":\"顶部\",\"time\":\"1008\",\"type\":1,\"color\":\"#FF7204\",\"author\":0,\"likes\":0,\"fontSize\":18,\"skinId\":\"0\",\"authorType\":\"system\",\"reportableTarget\":false},{\"id\":3,\"text\":\"底部\",\"time\":1509,\"type\":2,\"color\":\"#80FF0000\",\"author\":\"42\",\"likes\":2,\"fontSize\":36,\"skinId\":\"0\",\"authorType\":\"user\",\"isSelf\":true,\"canReport\":true,\"canBlock\":true,\"liked\":true,\"reportableTarget\":true},{\"id\":4,\"text\":\"特效\",\"time\":2530,\"color\":\"#ABC\",\"author\":\"7\",\"likes\":0,\"fontSize\":25,\"skinId\":\"0\",\"effect\":\"glow\",\"authorType\":\"user\",\"reportableTarget\":true,\"unknownKey\":\"keep\"},{\"id\":5,\"text\":\"皮肤\",\"time\":2693,\"color\":\"#1234\",\"author\":\"8\",\"likes\":0,\"fontSize\":25,\"skinId\":\"skin-1\",\"authorType\":\"user\",\"reportableTarget\":true},{\"id\":6,\"text\":\"[1,2,3]\",\"time\":3000,\"type\":7,\"color\":\"#FFFFFF\",\"author\":\"9\",\"likes\":0,\"fontSize\":25,\"skinId\":\"0\",\"authorType\":\"user\",\"reportableTarget\":true},{\"text\":\"no id\",\"time\":4000,\"color\":\"#FFFFFF\",\"author\":\"\",\"likes\":0,\"fontSize\":25,\"skinId\":\"0\",\"authorType\":\"user\",\"reportableTarget\":true}],\"poolKey\":\"video:video-1\",\"total\":7}}"
}

///|
fn sample_invalid_items() -> String {
  "{\"code\":200,\"success\":true,\"msg\":\"操作成功\",\"data\":{\"list\":[{\"id\":\"bad-time\",\"text\":\"neg\",\"time\":-1,\"color\":\"#FFFFFF\"},{\"id\":\"no-time\",\"text\":\"x\",\"color\":\"#FFFFFF\"},{\"id\":\"overflow\",\"text\":\"x\",\"time\":\"4294967296\",\"color\":\"#FFFFFF\"},{\"id\":\"float-time\",\"text\":\"x\",\"time\":\"1.5\",\"color\":\"#FFFFFF\"},{\"id\":\"blank\",\"text\":\"   \",\"time\":1000,\"color\":\"#FFFFFF\"},{\"id\":\"num-text\",\"text\":123,\"time\":1000,\"color\":\"#FFFFFF\"},{\"id\":\"missing-text\",\"time\":1000,\"color\":\"#FFFFFF\"},{\"id\":\"bad-color\",\"text\":\"c1\",\"time\":1000,\"color\":\"#12\"},{\"id\":\"bad-color2\",\"text\":\"c2\",\"time\":1000,\"color\":42},{\"id\":\"bad-type\",\"text\":\"t1\",\"time\":1000,\"type\":9,\"color\":\"#FFFFFF\"},{\"id\":\"bad-type2\",\"text\":\"t2\",\"time\":1000,\"type\":\"bad\",\"color\":\"#FFFFFF\"},{\"id\":\"bad-size\",\"text\":\"s1\",\"time\":1000,\"fontSize\":20,\"color\":\"#FFFFFF\"},{\"id\":\"bad-size2\",\"text\":\"s2\",\"time\":1000,\"fontSize\":\"bad\",\"color\":\"#FFFFFF\"},{\"id\":{},\"text\":\"opt\",\"time\":1000,\"color\":\"#FFFFFF\",\"author\":{},\"skinId\":{},\"effect\":123},42]}}"
}

///|
fn loss_paths(batch : @v3.DanmakuBundle) -> Array[String] {
  match batch.preservation {
    Some(p) => p.field_losses.map(l => l.field_path)
    None => []
  }
}

///|
fn extra_of_origin(o : @v3.OriginRecord) -> Map[String, @jsonlib.Json] {
  @json_ext.read_ext_object(o, "dongmanguo.extra")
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
      match d.get("list") {
        Some(@jsonlib.Json::Array(arr)) => arr
        _ => abort("missing data.list")
      }
    _ => abort("missing data")
  }
}

///|
test "detect：官方信封 / 裸 list / 多层 data / 裸数组；其它格式不命中" {
  let adapter : &@adapter_api.DanmakuAdapter = @json.DongmanguoJsonAdapter::new()
  assert_true(adapter.detect(@utf8.encode(sample_dongmanguo())))
  assert_true(
    adapter.detect(
      @utf8.encode(
        "{\"code\":200,\"success\":true,\"msg\":\"操作成功\",\"data\":{\"list\":[]}}",
      ),
    ),
  )
  assert_true(
    adapter.detect(
      @utf8.encode("{\"data\":{\"list\":[],\"poolKey\":\"video:1\",\"total\":0}}"),
    ),
  )
  assert_true(
    adapter.detect(
      @utf8.encode(
        "{\"list\":[{\"id\":\"1\",\"text\":\"a\",\"time\":1,\"color\":\"#FFFFFF\"}]}",
      ),
    ),
  )
  assert_true(
    adapter.detect(
      @utf8.encode(
        "{\"data\":{\"data\":{\"data\":{\"list\":[{\"text\":\"a\",\"time\":1,\"fontSize\":25}]}}}}",
      ),
    ),
  )
  assert_true(
    adapter.detect(
      @utf8.encode(
        "{\"data\":{\"data\":{\"data\":{\"data\":{\"data\":{\"list\":[{\"text\":\"a\",\"time\":1,\"color\":\"#FFFFFF\"}]}}}}}",
      ),
    ) ==
    false,
  )
  assert_true(
    adapter.detect(
      @utf8.encode(
        "[{\"id\":1,\"text\":\"a\",\"time\":1,\"color\":\"#FFFFFF\"}]",
      ),
    ),
  )
  // 反例：囧次元 / 西瓜 / 无信封空 list / XML / 非 JSON / 空对象
  assert_true(
    adapter.detect(
      @utf8.encode(
        "{\"code\":200,\"message\":\"操作成功\",\"data\":[{\"time\":8,\"list\":[{\"content\":\"a\",\"color\":\"#ffffff\"}]}]}",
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
  assert_true(adapter.detect(@utf8.encode("{\"list\":[]}")) == false)
  assert_true(adapter.detect(@utf8.encode("{\"data\":{\"list\":[]}}")) == false)
  assert_true(
    adapter.detect(
      @utf8.encode("{\"list\":[{\"text\":\"x\",\"time\":\"bad\",\"color\":\"#FFFFFF\"}]}"),
    ) ==
    false,
  )
  assert_true(adapter.detect(@utf8.encode("<i><d p=\"1,1,1,1\">x</d></i>")) == false)
  assert_true(adapter.detect(@utf8.encode("not json")) == false)
  assert_true(adapter.detect(@utf8.encode("{}")) == false)
}

///|
test "meta：AdapterInfo 与流式入口" {
  let adapter = @json.DongmanguoJsonAdapter::with_media_id("video-1")
  let info = @adapter_api.DanmakuAdapter::info(adapter)
  assert_eq(info.id, @json.DONGMANGUO_JSON_ID)
  assert_eq(info.id, "dan_any.adapter.dongmanguo-json")
  assert_eq(info.version, "0.1.0")
  assert_eq(info.platform, "dongmanguo")
  assert_eq(info.carrier, "json")
  assert_eq(info.format_version, None)
  assert_eq(info.source, None)
  assert_eq(info.format_string(), "dongmanguo.json")
  let stream = @adapter_api.parse_stream(adapter)
  assert_eq(stream.info().id, @json.DONGMANGUO_JSON_ID)
  stream.push(@utf8.encode(sample_dongmanguo()))
  let idp : &@identity.RecordIdProvider = @identity.DeterministicRecordIdProvider::new(
    1764312000000L,
  )
  let batch = stream.finish(idp)
  assert_eq(batch.records.length(), 7)
}

///|
test "字段映射：毫秒时间、位置、颜色、字号、作者、特效/皮肤/高级、扩展" {
  let adapter : &@adapter_api.DanmakuAdapter = @json.DongmanguoJsonAdapter::with_media_id(
    "video-1",
  )
  let idp : &@identity.RecordIdProvider = @identity.DeterministicRecordIdProvider::new(
    1764312000000L,
  )
  let bytes = @utf8.encode(sample_dongmanguo())
  let batch = adapter.import_bytes(bytes, idp)
  @contract.assert_bundle_contract(batch)
  assert_eq(batch.records.length(), 7)
  assert_eq(batch.records[0].id, "326765836264103946")
  assert_eq(batch.records[1].id, "2")
  assert_eq(batch.records[2].id, "3")
  assert_eq(batch.records[3].id, "4")
  assert_eq(batch.records[4].id, "5")
  assert_eq(batch.records[5].id, "6")
  assert_true(batch.records[6].id != "")
  // 0：滚动 + 白 + 25 + 作者
  let d0 = batch.records[0].data.unwrap()
  assert_eq(d0.time.unwrap().position_ms, 325U)
  assert_eq(d0.appearance.unwrap().placement, @v3.PLACEMENT_SCROLL_RTL)
  let f0 = d0.appearance.unwrap().font.unwrap()
  assert_eq(f0.color_argb.unwrap(), 0xFFFFFFFFU)
  assert_eq(f0.opacity, None)
  assert_eq(f0.size_px, Some(25U))
  guard! d0.content.unwrap().body is @v3.DanmakuContent_Body::Text(t0)
  assert_eq(t0, "滚动")
  assert_eq(d0.author.unwrap().id.unwrap(), {
    domain: "dongmanguo",
    id: "318258958771953664",
  })
  assert_eq(d0.classification.unwrap().tags.length(), 0)
  assert_true(d0.send_time is None)
  // 1：顶部 + 字符串时间 + 18 档 + author=0 匿名
  let d1 = batch.records[1].data.unwrap()
  assert_eq(d1.time.unwrap().position_ms, 1008U)
  assert_eq(d1.appearance.unwrap().placement, @v3.PLACEMENT_TOP)
  let f1 = d1.appearance.unwrap().font.unwrap()
  assert_eq(f1.color_argb.unwrap(), 0xFFFF7204U)
  assert_eq(f1.size_px, Some(18U))
  assert_eq(d1.author, None)
  // 2：底部 + 半透明 + 36 档 + 权限/点赞字段保留在 extra
  let d2 = batch.records[2].data.unwrap()
  assert_eq(d2.time.unwrap().position_ms, 1509U)
  assert_eq(d2.appearance.unwrap().placement, @v3.PLACEMENT_BOTTOM)
  let f2 = d2.appearance.unwrap().font.unwrap()
  assert_eq(f2.color_argb.unwrap(), 0x80FF0000U)
  assert_eq(f2.opacity, Some(50U))
  assert_eq(f2.size_px, Some(36U))
  assert_eq(d2.author.unwrap().id.unwrap().id, "42")
  let e2 = extra_of_origin(batch.origins[2])
  assert_eq(e2.get("likes"), Some(@jsonlib.Json::number(2.0)))
  assert_eq(e2.get("isSelf"), Some(@jsonlib.Json::boolean(true)))
  assert_eq(e2.get("canReport"), Some(@jsonlib.Json::boolean(true)))
  assert_eq(e2.get("canBlock"), Some(@jsonlib.Json::boolean(true)))
  assert_eq(e2.get("liked"), Some(@jsonlib.Json::boolean(true)))
  // 3：effect=glow → Native + TAG_ADVANCED；3 位 hex 颜色；未知键保留
  let d3 = batch.records[3].data.unwrap()
  let tags3 = d3.classification.unwrap().tags
  assert_eq(tags3.length(), 1)
  assert_eq(tags3[0], @v3.Tag::TAG_ADVANCED)
  guard! d3.content.unwrap().body is @v3.DanmakuContent_Body::Native(b3)
  assert_eq(@utf8.decode(b3.clamped_view()), "特效")
  assert_eq(
    d3.appearance.unwrap().font.unwrap().color_argb.unwrap(),
    0xFFAABBCCU,
  )
  let e3 = extra_of_origin(batch.origins[3])
  assert_eq(e3.get("effect"), Some(@jsonlib.Json::string("glow")))
  assert_eq(e3.get("unknownKey"), Some(@jsonlib.Json::string("keep")))
  // 4：skinId 非 0 → Native + TAG_ADVANCED；4 位 ARGB 颜色
  let d4 = batch.records[4].data.unwrap()
  assert_eq(d4.classification.unwrap().tags[0], @v3.Tag::TAG_ADVANCED)
  guard! d4.content.unwrap().body is @v3.DanmakuContent_Body::Native(b4)
  assert_eq(@utf8.decode(b4.clamped_view()), "皮肤")
  let f4 = d4.appearance.unwrap().font.unwrap()
  assert_eq(f4.color_argb.unwrap(), 0x11223344U)
  assert_eq(f4.opacity, Some(7U))
  // 5：type=7 且文本为 [] 包裹 → Native + TAG_ADVANCED，位置滚动
  let d5 = batch.records[5].data.unwrap()
  assert_eq(d5.appearance.unwrap().placement, @v3.PLACEMENT_SCROLL_RTL)
  assert_eq(d5.classification.unwrap().tags[0], @v3.Tag::TAG_ADVANCED)
  guard! d5.content.unwrap().body is @v3.DanmakuContent_Body::Native(b5)
  assert_eq(@utf8.decode(b5.clamped_view()), "[1,2,3]")
  // 6：无 id → 生成记录 id，无平台 ID/作者
  let o6 = batch.origins[6]
  assert_eq(o6.source_danmaku, None)
  assert_eq(o6.source_author, None)
  assert_eq(@json_ext.read_platform_id(o6), None)
  // origins / media / ordinal / extra
  for i in 0..<batch.origins.length() {
    let o = batch.origins[i]
    assert_eq(@json_ext.origin_platform(batch.origin_metas, o), "dongmanguo")
    assert_eq(@json_ext.origin_format(batch.origin_metas, o), "dongmanguo.json")
    assert_eq(@json_ext.origin_source_media(batch.origin_metas, o).unwrap().media_id, "video-1")
    assert_true(extra_of_origin(o).get("text") is Some(_))
    match batch.origin_links[i].origins[0].locator {
      Some(loc) =>
        match loc.locator {
          @v3.RecordLocator_Locator::Ordinal(n) =>
            assert_eq(n, i.reinterpret_as_uint())
          _ => fail("expected ordinal locator")
        }
      None => fail("missing locator")
    }
  }
  assert_eq(@json_ext.read_platform_id(batch.origins[0]), Some("326765836264103946"))
  assert_eq(@json_ext.read_platform_id(batch.origins[1]), Some("2"))
  assert_eq(batch.origins[1].source_author, None)
  assert_eq(batch.preservation.unwrap().field_losses.length(), 0)
}

///|
test "非法字段：跳过/回退并记 FieldLoss" {
  let adapter : &@adapter_api.DanmakuAdapter = @json.DongmanguoJsonAdapter::new()
  let idp : &@identity.RecordIdProvider = @identity.DeterministicRecordIdProvider::new(
    1764312000000L,
  )
  let batch = adapter.import_bytes(@utf8.encode(sample_invalid_items()), idp)
  @contract.assert_bundle_contract(batch)
  assert_eq(batch.records.length(), 7)
  let paths = loss_paths(batch)
  assert_eq(paths.length(), 18)
  assert_true(paths.contains("data.list[0].time"))
  assert_true(paths.contains("data.list[1].time"))
  assert_true(paths.contains("data.list[2].time"))
  assert_true(paths.contains("data.list[3].time"))
  assert_true(paths.contains("data.list[4].text"))
  assert_true(paths.contains("data.list[5].text"))
  assert_true(paths.contains("data.list[6].text"))
  assert_true(paths.contains("data.list[7].color"))
  assert_true(paths.contains("data.list[8].color"))
  assert_true(paths.contains("data.list[9].type"))
  assert_true(paths.contains("data.list[10].type"))
  assert_true(paths.contains("data.list[11].fontSize"))
  assert_true(paths.contains("data.list[12].fontSize"))
  assert_true(paths.contains("data.list[13].id"))
  assert_true(paths.contains("data.list[13].author"))
  assert_true(paths.contains("data.list[13].skinId"))
  assert_true(paths.contains("data.list[13].effect"))
  assert_true(paths.contains("data.list[14]"))
  // 颜色非法回退白；位置非法回退滚动；字号非法回退 25
  let d0 = batch.records[0].data.unwrap()
  assert_eq(
    d0.appearance.unwrap().font.unwrap().color_argb.unwrap(),
    0xFFFFFFFFU,
  )
  assert_eq(
    batch.records[2].data.unwrap().appearance.unwrap().placement,
    @v3.PLACEMENT_SCROLL_RTL,
  )
  assert_eq(
    batch.records[4].data.unwrap().appearance.unwrap().font.unwrap().size_px,
    Some(25U),
  )
  // 非法 id/author/skin/effect 的条目回退默认值且不触发 advanced
  let d6 = batch.records[6].data.unwrap()
  assert_eq(d6.author, None)
  assert_eq(d6.classification.unwrap().tags.length(), 0)
  assert_eq(batch.origins[6].source_danmaku, None)
}

///|
test "原生导出：未知键/原始颜色/编号形态回放，Pure 省略 dan_any" {
  let adapter : &@adapter_api.DanmakuAdapter = @json.DongmanguoJsonAdapter::with_media_id(
    "video-1",
  )
  let idp : &@identity.RecordIdProvider = @identity.DeterministicRecordIdProvider::new(
    1764312000000L,
  )
  let batch = adapter.import_bytes(@utf8.encode(sample_dongmanguo()), idp)
  let transformer : &@adapter_api.DanmakuTransformer = @json.DongmanguoJsonTransformer::new()
  let out = @adapter_api.DanmakuTransformer::export_bytes(transformer, batch)
  let root = export_root(out)
  assert_eq(root.get("code"), Some(@jsonlib.Json::number(200.0)))
  assert_eq(root.get("success"), Some(@jsonlib.Json::boolean(true)))
  assert_eq(root.get("msg"), Some(@jsonlib.Json::string("操作成功")))
  assert_true(root.get(@dan_any.DAN_ANY_KEY) is Some(_))
  match root.get("data") {
    Some(@jsonlib.Json::Object(d)) => {
      assert_eq(d.get("poolKey"), Some(@jsonlib.Json::string("video:video-1")))
      assert_eq(d.get("total"), Some(@jsonlib.Json::number(7.0)))
    }
    _ => abort("missing data")
  }
  let items = items_of_export(root)
  assert_eq(items.length(), 7)
  let it0 = match items[0] {
    @jsonlib.Json::Object(m) => m
    _ => abort("item0 not object")
  }
  assert_eq(it0.get("id"), Some(@jsonlib.Json::string("326765836264103946")))
  assert_eq(it0.get("text"), Some(@jsonlib.Json::string("滚动")))
  assert_eq(it0.get("time"), Some(@jsonlib.Json::number(325.0)))
  assert_eq(it0.get("color"), Some(@jsonlib.Json::string("#FFFFFF")))
  assert_eq(it0.get("fontSize"), Some(@jsonlib.Json::number(25.0)))
  assert_eq(it0.get("unknownRoll"), Some(@jsonlib.Json::boolean(true)))
  assert_eq(it0.get(@dan_any.DAN_ANY_KEY), None)
  let it1 = match items[1] {
    @jsonlib.Json::Object(m) => m
    _ => abort("item1 not object")
  }
  assert_eq(it1.get("id"), Some(@jsonlib.Json::number(2.0)))
  assert_eq(it1.get("time"), Some(@jsonlib.Json::string("1008")))
  assert_eq(it1.get("author"), Some(@jsonlib.Json::number(0.0)))
  assert_eq(it1.get("type"), Some(@jsonlib.Json::number(1.0)))
  assert_eq(it1.get("fontSize"), Some(@jsonlib.Json::number(18.0)))
  let it2 = match items[2] {
    @jsonlib.Json::Object(m) => m
    _ => abort("item2 not object")
  }
  assert_eq(it2.get("type"), Some(@jsonlib.Json::number(2.0)))
  assert_eq(it2.get("color"), Some(@jsonlib.Json::string("#80FF0000")))
  assert_eq(it2.get("isSelf"), Some(@jsonlib.Json::boolean(true)))
  let it3 = match items[3] {
    @jsonlib.Json::Object(m) => m
    _ => abort("item3 not object")
  }
  assert_eq(it3.get("effect"), Some(@jsonlib.Json::string("glow")))
  assert_eq(it3.get("color"), Some(@jsonlib.Json::string("#ABC")))
  assert_eq(it3.get("unknownKey"), Some(@jsonlib.Json::string("keep")))
  let it4 = match items[4] {
    @jsonlib.Json::Object(m) => m
    _ => abort("item4 not object")
  }
  assert_eq(it4.get("skinId"), Some(@jsonlib.Json::string("skin-1")))
  assert_eq(it4.get("color"), Some(@jsonlib.Json::string("#1234")))
  let it5 = match items[5] {
    @jsonlib.Json::Object(m) => m
    _ => abort("item5 not object")
  }
  assert_eq(it5.get("type"), Some(@jsonlib.Json::number(7.0)))
  let it6 = match items[6] {
    @jsonlib.Json::Object(m) => m
    _ => abort("item6 not object")
  }
  assert_eq(it6.get("id"), Some(@jsonlib.Json::string("")))
  // Pure：根与逐条均无 dan_any
  let pure_cfg = Bytes::from_array([b'\x08', b'\x02'])
  let pure = @adapter_api.DanmakuTransformer::export_bytes_with_config(
    transformer, batch, pure_cfg,
  )
  let pure_root = export_root(pure)
  assert_eq(pure_root.get(@dan_any.DAN_ANY_KEY), None)
  for item in items_of_export(pure_root) {
    guard! item is @jsonlib.Json::Object(obj)
    assert_eq(obj.get(@dan_any.DAN_ANY_KEY), None)
  }
}

///|
test "编辑后导出：时间/颜色/文本/位置/字号更新，未知键保留" {
  let adapter : &@adapter_api.DanmakuAdapter = @json.DongmanguoJsonAdapter::new()
  let idp : &@identity.RecordIdProvider = @identity.DeterministicRecordIdProvider::new(
    1764312000000L,
  )
  let batch = adapter.import_bytes(@utf8.encode(sample_dongmanguo()), idp)
  let records : Array[@v3.DanmakuRecord] = []
  for r in batch.records {
    records.push(r)
  }
  let target = records[0]
  let d = target.data.unwrap()
  let new_font : @v3.FontStyle = {
    ..d.appearance.unwrap().font.unwrap(),
    color_argb: Some(0xFF00FF00U),
    opacity: None,
    size_px: Some(36U),
  }
  let new_app : @v3.Appearance = {
    placement: @v3.PLACEMENT_TOP,
    font: Some(new_font),
  }
  let new_data : @v3.Danmaku = {
    ..d,
    time: Some({ position_ms: 999U, duration_ms: None, }),
    appearance: Some(new_app),
    content: Some({ body: @v3.DanmakuContent_Body::Text("新文本"), }),
  }
  records[0] = {
    ..target,
    data: Some(new_data),
    content_digest: Some(@digest.semantic_digest(new_data)),
  }
  let edited : @v3.DanmakuBundle = { ..batch, records, }
  let out = @adapter_api.DanmakuTransformer::export_bytes(
    @json.DongmanguoJsonTransformer::new(),
    edited,
  )
  let root = export_root(out)
  let items = items_of_export(root)
  let it0 = match items[0] {
    @jsonlib.Json::Object(m) => m
    _ => abort("item0 not object")
  }
  assert_eq(it0.get("text"), Some(@jsonlib.Json::string("新文本")))
  assert_eq(it0.get("time"), Some(@jsonlib.Json::number(999.0)))
  assert_eq(it0.get("type"), Some(@jsonlib.Json::number(1.0)))
  assert_eq(it0.get("color"), Some(@jsonlib.Json::string("#00FF00")))
  assert_eq(it0.get("fontSize"), Some(@jsonlib.Json::number(36.0)))
  assert_eq(it0.get("unknownRoll"), Some(@jsonlib.Json::boolean(true)))
}

///|
test "type=7 非高级文本原生导出保留值 7" {
  let adapter : &@adapter_api.DanmakuAdapter = @json.DongmanguoJsonAdapter::new()
  let idp : &@identity.RecordIdProvider = @identity.DeterministicRecordIdProvider::new(
    1764312000000L,
  )
  let raw = "{\"data\":{\"list\":[{\"id\":\"a\",\"text\":\"普通\",\"time\":1,\"type\":7,\"color\":\"#FFFFFF\"}]}}"
  let batch = adapter.import_bytes(@utf8.encode(raw), idp)
  assert_eq(batch.records.length(), 1)
  assert_eq(
    batch.records[0].data.unwrap().classification.unwrap().tags.length(),
    0,
  )
  let out = @adapter_api.DanmakuTransformer::export_bytes(
    @json.DongmanguoJsonTransformer::new(),
    batch,
  )
  let items = items_of_export(export_root(out))
  let it = match items[0] {
    @jsonlib.Json::Object(m) => m
    _ => abort("item not object")
  }
  assert_eq(it.get("type"), Some(@jsonlib.Json::number(7.0)))
}

///|
test "导入配置注入 media_id；重复 id 保留并由 import_dedupe 折叠" {
  let adapter : &@adapter_api.DanmakuAdapter = @json.DongmanguoJsonAdapter::new()
  let idp : &@identity.RecordIdProvider = @identity.DeterministicRecordIdProvider::new(
    1764312000000L,
  )
  // AdapterImportOptions.media_id = 1 (string) -> tag 1, len 7, "vid-9|x"
  let cfg = Bytes::from_array([
    b'\x0a', b'\x07', b'v', b'i', b'd', b'-', b'9', b'|', b'x',
  ])
  let batch = adapter.import_bytes_with_config(
    @utf8.encode(sample_dongmanguo()), idp, cfg,
  )
  assert_eq(@json_ext.origin_source_media(batch.origin_metas, batch.origins[0]).unwrap().media_id, "vid-9|x")
  let dup = "{\"data\":{\"list\":[{\"id\":1,\"text\":\"a\",\"time\":1,\"color\":\"#FFFFFF\"},{\"id\":1,\"text\":\"a\",\"time\":2,\"color\":\"#FFFFFF\"}]}}"
  let b = adapter.import_bytes(@utf8.encode(dup), idp)
  assert_eq(b.records.length(), 2)
  assert_eq(b.records[0].id, "1")
  assert_eq(b.records[1].id, "1")
  let (deduped, _) = @processing.import_dedupe(b)
  assert_eq(deduped.records.length(), 1)
}

///|
test "契约：native 往返、restored/lossy/pure 往返、篡改载体拒绝" {
  let adapter : &@adapter_api.DanmakuAdapter = @json.DongmanguoJsonAdapter::with_media_id(
    "video-1",
  )
  let transformer : &@adapter_api.DanmakuTransformer = @json.DongmanguoJsonTransformer::new()
  let bytes = @utf8.encode(sample_dongmanguo())
  @contract.assert_native_roundtrip(adapter, transformer, bytes)
  let idp : &@identity.RecordIdProvider = @identity.DeterministicRecordIdProvider::new(
    1764312000000L,
  )
  let b = adapter.import_bytes(bytes, idp)
  let foreign_metas : Array[@v3.OriginMeta] = b.origin_metas.map(m => { ..m, platform: "other", format: "other.json" })
  let foreign_bundle : @v3.DanmakuBundle = { ..b, origin_metas: foreign_metas, }
  @contract.assert_restored_roundtrip(adapter, transformer, foreign_bundle)
  let foreign_out = @adapter_api.DanmakuTransformer::export_bytes(
    transformer, foreign_bundle,
  )
  for item in items_of_export(export_root(foreign_out)) {
    guard! item is @jsonlib.Json::Object(m)
    assert_eq(m.get("id"), Some(@jsonlib.Json::string("")))
    assert_eq(m.get("author"), Some(@jsonlib.Json::string("")))
  }
  let restored_origins : Array[@v3.OriginRecord] = []
  for o in b.origins {
    let exts : Array[@v3.ExtensionPayload] = []
    for e in o.extensions {
      exts.push(e)
    }
    exts.push(@dan_any.make_restored_carrier_ext("dongmanguo", "json"))
    restored_origins.push({ ..o, extensions: exts, })
  }
  let restored_bundle : @v3.DanmakuBundle = { ..b, origins: restored_origins, }
  let restored_out = @adapter_api.DanmakuTransformer::export_bytes(
    transformer, restored_bundle,
  )
  for item in items_of_export(export_root(restored_out)) {
    guard! item is @jsonlib.Json::Object(m)
    assert_eq(m.get("id"), Some(@jsonlib.Json::string("")))
    assert_eq(m.get("author"), Some(@jsonlib.Json::string("")))
  }
  let lossy : &@adapter_api.DanmakuTransformer = @json.DongmanguoJsonTransformer::with_options(
    @adapter_api.ExportEmbedPolicy::Lossy,
  )
  let pure : &@adapter_api.DanmakuTransformer = @json.DongmanguoJsonTransformer::with_options(
    @adapter_api.ExportEmbedPolicy::Pure,
  )
  @contract.assert_lossy_and_pure(adapter, lossy, pure, foreign_bundle)
  // 篡改 dan_any 载体 → MalformedInput
  let text = @utf8.decode(foreign_out.clamped_view())
  let needle = "\"dan_any\":\""
  let start = match find_sub(text, needle) {
    Some(i) => i + needle.length()
    None => abort("missing dan_any")
  }
  let tampered = text[:start].to_owned() + "b" + text[start + 1:].to_owned()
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
}

///|
fn find_sub(s : String, needle : String) -> Int? {
  let n = s.length()
  let m = needle.length()
  if m == 0 {
    return Some(0)
  }
  let mut i = 0
  while i + m <= n {
    if s[i:i + m] == needle[:] {
      return Some(i)
    }
    i += 1
  }
  None
}
