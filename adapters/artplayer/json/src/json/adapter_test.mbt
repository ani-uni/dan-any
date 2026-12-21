// ArtPlayer 弹幕 JSON 适配器测试。
// 样本形态依据：官方 zhw2590582/ArtPlayer `packages/artplayer-plugin-danmuku/src/danmuku.js`
// （emit 的 scheme、默认值、mode/空文本丢弃规则、border/style 渲染）+ 官方文档
// danmuku 插件页（danmuku 条目字段）。

///|
/// 官方 danmuku 数组形态（0/1/2 三种模式 + border/style 高级渲染）
fn sample_array() -> String {
  "[{\"text\":\"滚动弹幕\",\"time\":12.34,\"mode\":0,\"color\":\"#FFFFFF\"},{\"text\":\"顶部弹幕\",\"time\":23.45,\"mode\":1,\"color\":\"#FF0000\"},{\"text\":\"底部弹幕\",\"time\":34.56,\"mode\":2,\"color\":\"#00ff00\"}]"
}

///|
/// v2 导出包装形态（含 danuni tip，无 id）
fn sample_wrapped() -> String {
  "{\"danuni\":{\"meassage\":\"Converted by DanUni!\",\"version\":\"JS/TS dan-any (v2.4.0)\",\"data\":\"pid-9\"},\"danmuku\":[{\"text\":\"包装弹幕\",\"time\":1.5,\"mode\":0,\"color\":\"#FFFFFF\",\"border\":false,\"style\":{}}]}"
}

///|
/// 官方丢弃规则样本：mode 越界（整条丢）、空文本（整条丢）、time 缺省/0
fn sample_drop_rules() -> String {
  "[{\"text\":\"合法\",\"time\":5,\"mode\":0,\"color\":\"#FFFFFF\"},{\"text\":\"mode越界\",\"time\":6,\"mode\":5,\"color\":\"#FFFFFF\"},{\"text\":\"   \",\"time\":7,\"mode\":0},{\"text\":\"无time\",\"mode\":1,\"color\":\"#FFFFFF\"},{\"text\":\"time为零\",\"time\":0,\"mode\":2,\"color\":\"#FFFFFF\"}]"
}

///|
/// 高级渲染样本（border / style → v2 modeExtCheck 的 Ext 语义）
fn sample_advanced() -> String {
  "[{\"text\":\"描边弹幕\",\"time\":2,\"mode\":0,\"color\":\"#FFFFFF\",\"border\":true},{\"text\":\"自定义样式\",\"time\":3,\"mode\":0,\"color\":\"#FFFFFF\",\"style\":{\"fontWeight\":\"bold\",\"fontSize\":\"30px\"}}]"
}

///|
test "官方 danmuku 数组导入：字段映射 / 无字号 / 无发送时间" {
  let adapter : &@adapter_api.DanmakuAdapter = @json.ArtplayerJsonAdapter::with_media_id(
    "pid-1",
  )
  let idp : &@identity.RecordIdProvider = @identity.DeterministicRecordIdProvider::new(
    1764400000000L,
  )
  let bytes = @utf8.encode(sample_array())
  let batch = adapter.import_bytes(bytes, idp)
  assert_eq(batch.records.length(), 3)
  let d0 = batch.records[0].data.unwrap()
  assert_eq(d0.time.unwrap().position_ms, 12340U)
  assert_eq(d0.appearance.unwrap().placement, @v3.PLACEMENT_SCROLL_RTL)
  let f0 = d0.appearance.unwrap().font.unwrap()
  // 条目无字号字段（插件 fontSize 是播放器级）→ 不伪造
  assert_true(f0.size_px is None)
  assert_eq(f0.color_argb.unwrap(), 16777215U)
  // ArtPlayer 条目无作者字段 → anonymous@artplayer
  assert_eq(d0.author.unwrap().id.unwrap(), { domain: "artplayer", id: "anonymous" })
  assert_true(d0.send_time is None)
  guard! d0.content.unwrap().body is @v3.DanmakuContent_Body::Text(t0)
  assert_eq(t0, "滚动弹幕")
  assert_true(d0.classification.unwrap().tags.is_empty())
  // 顶部 / 底部；颜色解析（#FF0000 / #00ff00）
  assert_eq(batch.records[1].data.unwrap().appearance.unwrap().placement, @v3.PLACEMENT_TOP)
  assert_eq(batch.records[1].data.unwrap().appearance.unwrap().font.unwrap().color_argb.unwrap(), 16711680U)
  assert_eq(batch.records[2].data.unwrap().appearance.unwrap().placement, @v3.PLACEMENT_BOTTOM)
  assert_eq(batch.records[2].data.unwrap().appearance.unwrap().font.unwrap().color_argb.unwrap(), 65280U)
  for r in batch.records {
    assert_eq(@validation.validate_record(r).length(), 0)
  }
  // 来源：无平台稳定 ID → 摘要回退；author 缺失
  let o0 = batch.origins[0]
  assert_eq(@json_ext.origin_platform(batch.origin_metas, o0), "artplayer")
  assert_eq(@json_ext.origin_format(batch.origin_metas, o0), "artplayer.json")
  assert_eq(@json_ext.origin_source_media(batch.origin_metas, o0).unwrap().media_id, "pid-1")
  assert_true(o0.source_danmaku is None)
  assert_true(o0.source_author is None)
  let tracker = @identity.DigestOriginTracker::new()
  let fallback0 = tracker.next_fallback_danmaku_id(
    batch.records[0].content_digest.unwrap(),
  )
  assert_eq(
    o0.id,
    @identity.origin_id_v1(
      "artplayer",
      media_id="pid-1",
      danmaku_id=fallback0,
      author_id="anonymous",
    ),
  )
  assert_eq(@json_ext.origin_fidelity(batch.origin_metas, o0).unwrap().byte_fidelity, @v3.FIDELITY_EXACT_BYTE)
  assert_eq(@json_ext.origin_fidelity(batch.origin_metas, o0).unwrap().semantic_fidelity, @v3.FIDELITY_EXACT_SEMANTIC)
  // 原始字节内嵌 + Ordinal 定位
  assert_eq(batch.attachments[0].data, bytes)
  guard! batch.origin_links[0].origins[0].locator is Some(loc)
  guard! loc.locator is @v3.RecordLocator_Locator::Ordinal(i)
  assert_eq(i, 0U)
  assert_eq(batch.weight_signals.length(), 0)
  let note = batch.preservation.unwrap().note.unwrap()
  assert_true(note.contains("无发送时间字段"))
  assert_true(note.contains("无字号字段"))
}

///|
test "官方 id 字段（scheme ?string）：用作记录 ID 与来源弹幕 ID" {
  let adapter : &@adapter_api.DanmakuAdapter = @json.ArtplayerJsonAdapter::new()
  let idp : &@identity.RecordIdProvider = @identity.DeterministicRecordIdProvider::new(
    1764400000000L,
  )
  let batch = adapter.import_bytes(
    @utf8.encode("[{\"id\":\"dm-9001\",\"text\":\"有id\",\"time\":1,\"mode\":0}]"),
    idp,
  )
  assert_eq(batch.records.length(), 1)
  assert_eq(batch.records[0].id, "dm-9001")
  assert_eq(batch.origins[0].source_danmaku.unwrap(), { domain: "artplayer", id: "dm-9001" })
  assert_eq(
    batch.origins[0].id,
    @identity.origin_id_v1("artplayer", danmaku_id="dm-9001", author_id="anonymous"),
  )
}

///|
test "官方丢弃规则：mode 越界整条丢 / 空文本整条丢 / time 0 与缺省不伪造" {
  let adapter : &@adapter_api.DanmakuAdapter = @json.ArtplayerJsonAdapter::new()
  let idp : &@identity.RecordIdProvider = @identity.DeterministicRecordIdProvider::new(
    1764400000000L,
  )
  let bytes = @utf8.encode(sample_drop_rules())
  let batch = adapter.import_bytes(bytes, idp)
  // 保留：合法（time=5）+ 无time + time为零
  assert_eq(batch.records.length(), 3)
  let paths = batch.preservation.unwrap().field_losses.map(l => l.field_path)
  assert_true(paths.contains("[1].mode"))
  assert_true(paths.contains("[2].text"))
  // time 缺省 / 0 → 不伪造（None）
  for idx in [1, 2] {
    assert_true(batch.records[idx].data.unwrap().time is None)
  }
  let note = batch.preservation.unwrap().note.unwrap()
  assert_true(note.contains("time=0"))
  for r in batch.records {
    assert_eq(@validation.validate_record(r).length(), 0)
  }
}

///|
test "border / style → TAG_ADVANCED + Native（v2 modeExtCheck 语义）" {
  let adapter : &@adapter_api.DanmakuAdapter = @json.ArtplayerJsonAdapter::new()
  let idp : &@identity.RecordIdProvider = @identity.DeterministicRecordIdProvider::new(
    1764400000000L,
  )
  let batch = adapter.import_bytes(@utf8.encode(sample_advanced()), idp)
  assert_eq(batch.records.length(), 2)
  for i in 0..<2 {
    let d = batch.records[i].data.unwrap()
    assert_true(d.classification.unwrap().tags.contains(@v3.Tag::TAG_ADVANCED))
    guard! d.content.unwrap().body is @v3.DanmakuContent_Body::Native(_)
    assert_eq(@validation.validate_record(batch.records[i]).length(), 0)
  }
  // artplayer.style 扩展原样保留
  let ext0 = batch.origins[0]
    .extensions
    .iter()
    .filter(e => e.payload_type == "artplayer.style")
    .collect()
  assert_eq(ext0.length(), 1)
  assert_true(@utf8.decode(ext0[0].data.clamped_view()).contains("\"border\":true"))
  let ext1 = batch.origins[1]
    .extensions
    .iter()
    .filter(e => e.payload_type == "artplayer.style")
    .collect()
  let style_json = @utf8.decode(ext1[0].data.clamped_view())
  assert_true(style_json.contains("fontWeight"))
  assert_true(style_json.contains("bold"))
}

///|
test "不可映射的 CSS 颜色：不静默折叠（FieldLoss + 原串扩展 + PARTIAL）" {
  let adapter : &@adapter_api.DanmakuAdapter = @json.ArtplayerJsonAdapter::new()
  let idp : &@identity.RecordIdProvider = @identity.DeterministicRecordIdProvider::new(
    1764400000000L,
  )
  let batch = adapter.import_bytes(
    @utf8.encode("[{\"text\":\"命名色\",\"time\":1,\"mode\":0,\"color\":\"red\"}]"),
    idp,
  )
  assert_eq(batch.records.length(), 1)
  // 标准语义回退默认白
  assert_eq(
    batch.records[0].data.unwrap().appearance.unwrap().font.unwrap().color_argb.unwrap(),
    16777215U,
  )
  assert_eq(@json_ext.origin_fidelity(batch.origin_metas, batch.origins[0]).unwrap().semantic_fidelity, @v3.FIDELITY_PARTIAL)
  let ext = batch.origins[0]
    .extensions
    .iter()
    .filter(e => e.payload_type == "artplayer.color")
    .collect()
  assert_eq(ext.length(), 1)
  assert_true(@utf8.decode(ext[0].data.clamped_view()).contains("\"color\":\"red\""))
}

///|
test "detect：ArtPlayer 形态命中（数组与包装都接受），其它不命中" {
  let adapter : &@adapter_api.DanmakuAdapter = @json.ArtplayerJsonAdapter::new()
  assert_true(adapter.detect(@utf8.encode(sample_array())))
  assert_true(adapter.detect(@utf8.encode(sample_wrapped())))
  // ddplay / dplayer 形态不命中
  assert_true(
    adapter.detect(@utf8.encode("{\"count\":1,\"comments\":[{\"cid\":1,\"p\":\"1,1,0,u\",\"m\":\"x\"}]}")) ==
    false,
  )
  assert_true(adapter.detect(@utf8.encode("{\"code\":0,\"data\":[[1,0,0,\"a\",\"x\"]]}")) == false)
  // 含 m 的对象（ddplay 风格）不命中
  assert_true(adapter.detect(@utf8.encode("[{\"text\":\"x\",\"m\":\"y\"}]")) == false)
  assert_true(adapter.detect(@utf8.encode("not json")) == false)
}

///|
test "v2 包装形态 + danuni tip：导入与升级标记" {
  let adapter : &@adapter_api.DanmakuAdapter = @json.ArtplayerJsonAdapter::new()
  let idp : &@identity.RecordIdProvider = @identity.DeterministicRecordIdProvider::new(
    1764400000000L,
  )
  let batch = adapter.import_bytes(@utf8.encode(sample_wrapped()), idp)
  assert_eq(batch.records.length(), 1)
  let d0 = batch.records[0].data.unwrap()
  assert_eq(d0.time.unwrap().position_ms, 1500U)
  guard! d0.content.unwrap().body is @v3.DanmakuContent_Body::Text(t0)
  assert_eq(t0, "包装弹幕")
  // border:false + style:{} → 非高级（v2 modeExtCheck 只在 extra 存在时改 Ext；
  // 空 style 不构成高级渲染）
  assert_true(d0.classification.unwrap().tags.is_empty())
  // 升级标记
  let tip = batch.origins[0]
    .extensions
    .iter()
    .filter(e => e.payload_type == "dan_any.upgrade.tip")
    .collect()
  assert_eq(tip.length(), 1)
  assert_true(@utf8.decode(tip[0].data.clamped_view()).contains("meassage"))
}

///|
test "导出往返：字段序 + 恒 6 位颜色 + 产品标记 + 重导入 digest 一致" {
  let adapter : &@adapter_api.DanmakuAdapter = @json.ArtplayerJsonAdapter::with_media_id(
    "pid-1",
  )
  let idp : &@identity.RecordIdProvider = @identity.DeterministicRecordIdProvider::new(
    1764400000000L,
  )
  let batch1 = adapter.import_bytes(@utf8.encode(sample_array()), idp)
  let transformer : &@adapter_api.DanmakuTransformer =
    @json.ArtplayerJsonTransformer::new()
  let out = transformer.export_bytes(batch1)
  let root = @jsonlib.parse(@utf8.decode(out.clamped_view()), preserve_number_repr=true)
  guard! root is @jsonlib.Json::Object(m)
  guard! m.get("dan_any") is Some(@jsonlib.Json::Object(tip))
  guard! tip.get("client") is Some(@jsonlib.Json::String(client))
  assert_eq(client, "dan-any")
  guard! tip.get("transformer") is Some(@jsonlib.Json::String(tr))
  assert_true(tr.contains("artplayer-json"))
  guard! tip.get("data") is Some(@jsonlib.Json::String(data))
  assert_eq(data, "pid-1")
  guard! m.get("danmuku") is Some(@jsonlib.Json::Array(arr))
  assert_eq(arr.length(), 3)
  guard! arr[0] is @jsonlib.Json::Object(c0)
  // 字段齐全：text/time/mode/color/border/style/id
  guard! c0.get("text") is Some(@jsonlib.Json::String(text0))
  assert_eq(text0, "滚动弹幕")
  guard! c0.get("time") is Some(@jsonlib.Json::Number(t0, repr~))
  assert_true(repr is Some("12.34"))
  assert_eq(t0, 12.34)
  guard! c0.get("mode") is Some(@jsonlib.Json::Number(mode0, ..))
  assert_eq(mode0, 0.0)
  guard! c0.get("color") is Some(@jsonlib.Json::String(color0))
  assert_eq(color0, "#FFFFFF")
  guard! c0.get("border") is Some(@jsonlib.Json::False)
  guard! c0.get("style") is Some(@jsonlib.Json::Object(style0))
  assert_eq(style0.length(), 0)
  // 原生来源无官方 id → 不回写合成 id
  assert_true(c0.get("id") is None)
  // 原生来源 → 无 dan_any 字段
  assert_true(c0.get("dan_any") is None)
  // 重导入 digest 一致（官方 id 缺省 → id 由 Provider 生成，按位置对齐比较语义）
  let batch2 = adapter.import_bytes(out, idp)
  assert_eq(batch2.records.length(), 3)
  for i in 0..<3 {
    assert_eq(
      batch2.records[i].content_digest.unwrap(),
      batch1.records[i].content_digest.unwrap(),
    )
  }
}

///|
test "导出：无来源 → Embed 内嵌还原（含 send_time / 作者 domain / Native）" {
  let data : @v3.Danmaku = {
    time: Some({ position_ms: 5000U, duration_ms: None, }),
    author: Some({ id: Some({ domain: "bili", id: "midhash-x", }), }),
    classification: Some({ tags: [@v3.Tag::TAG_ADVANCED], }),
    appearance: Some({
      placement: @v3.PLACEMENT_TOP,
      font: Some({
        size_px: Some(25U),
        color_argb: Some(65280U),
        opacity: None,
        gradient: None, bold: None,
      }),
    }),
    content: Some({ body: @v3.DanmakuContent_Body::Native(@utf8.encode("<bas>x</bas>")), }),
    send_time: Some({ seconds: 1672574400L, nanos: 0, }),
  }
  let foreign : @v3.DanmakuBundle = {
    records: [
      {
        id: "foreign-1",
        data: Some(data),
        content_digest: Some(@digest.semantic_digest(data)),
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
  let transformer : &@adapter_api.DanmakuTransformer =
    @json.ArtplayerJsonTransformer::new()
  let out = transformer.export_bytes(foreign)
  let root = @jsonlib.parse(@utf8.decode(out.clamped_view()))
  guard! root is @jsonlib.Json::Object(m)
  guard! m.get("danmuku") is Some(@jsonlib.Json::Array(arr))
  guard! arr[0] is @jsonlib.Json::Object(c)
  guard! c.get("dan_any") is Some(@jsonlib.Json::String(embedded))
  assert_true(embedded.length() > 0)
  assert_true(embedded != "lossy")
  // 重导入无损还原
  let adapter : &@adapter_api.DanmakuAdapter = @json.ArtplayerJsonAdapter::new()
  let idp : &@identity.RecordIdProvider = @identity.DeterministicRecordIdProvider::new(
    1764400000000L,
  )
  let back = adapter.import_bytes(out, idp)
  assert_eq(back.records.length(), 1)
  assert_eq(back.records[0].id, "foreign-1")
  let d_back = back.records[0].data.unwrap()
  assert_eq(d_back.author.unwrap().id.unwrap(), { domain: "bili", id: "midhash-x" })
  assert_eq(d_back.send_time.unwrap(), { seconds: 1672574400L, nanos: 0 })
  assert_true(d_back.classification.unwrap().tags.contains(@v3.Tag::TAG_ADVANCED))
  assert_eq(back.records[0].content_digest.unwrap(), @digest.semantic_digest(data))
  let o_back = back.origins[0]
  assert_true(@dan_any.is_restored_origin(o_back))
  assert_true(o_back.source_danmaku is None)
  assert_true(o_back.source_author is None)
  assert_true(@json_ext.read_platform_id(o_back) is None)
  assert_eq(
    o_back.id,
    @identity.origin_id_v1(
      "artplayer",
      danmaku_id="restored:foreign-1",
      author_id="anonymous",
    ),
  )
}

///|
test "反向转换器：Lossy 标记产物重导入被拒" {
  let data : @v3.Danmaku = {
    time: Some({ position_ms: 5000U, duration_ms: None, }),
    author: Some({ id: Some({ domain: "other", id: "u", }), }),
    classification: Some({ tags: [], }),
    appearance: Some({
      placement: @v3.PLACEMENT_SCROLL_RTL,
      font: Some({
        size_px: None,
        color_argb: Some(16777215U),
        opacity: None,
        gradient: None, bold: None,
      }),
    }),
    content: Some({ body: @v3.DanmakuContent_Body::Text("x"), }),
    send_time: None,
  }
  let foreign : @v3.DanmakuBundle = {
    records: [
      {
        id: "r1",
        data: Some(data),
        content_digest: Some(@digest.semantic_digest(data)),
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
  let lossy : &@adapter_api.DanmakuTransformer =
    @json.ArtplayerJsonTransformer::with_options(
      @adapter_api.ExportEmbedPolicy::Lossy,
    )
  let out = lossy.export_bytes(foreign)
  let root = @jsonlib.parse(@utf8.decode(out.clamped_view()))
  guard! root is @jsonlib.Json::Object(m)
  guard! m.get("danmuku") is Some(@jsonlib.Json::Array(arr))
  guard! arr[0] is @jsonlib.Json::Object(c)
  guard! c.get("dan_any") is Some(@jsonlib.Json::String(flag))
  assert_eq(flag, "lossy")
  let adapter : &@adapter_api.DanmakuAdapter = @json.ArtplayerJsonAdapter::new()
  let idp : &@identity.RecordIdProvider = @identity.DeterministicRecordIdProvider::new(
    1764400000000L,
  )
  let result : Result[@v3.DanmakuBundle, Error] = try Ok(
    adapter.import_bytes(out, idp),
  ) catch {
    e => Err(e)
  }
  match result {
    Ok(_) => fail("有损产物重导入必须被拒绝")
    Err(e) =>
      match e {
        @adapter_api.AdapterError::LossyReimportRejected(msg) =>
          assert_true(msg.contains("artplayer"))
        _ => fail("错误类型应为 LossyReimportRejected")
      }
  }
}

///|
test "原生行（升级产物 + 运行时有损）→ 强制 lossy；原生无损行不带标记" {
  let adapter : &@adapter_api.DanmakuAdapter = @json.ArtplayerJsonAdapter::new()
  let idp : &@identity.RecordIdProvider = @identity.DeterministicRecordIdProvider::new(
    1764400000000L,
  )
  // danuni tip + 不可映射颜色（运行时有损）
  let src = @utf8.encode(
    "{\"danuni\":{\"meassage\":\"Converted by DanUni!\",\"version\":\"JS/TS dan-any (v2.4.0)\"},\"danmuku\":[{\"text\":\"x\",\"time\":1,\"mode\":0,\"color\":\"red\"}]}",
  )
  let batch = adapter.import_bytes(src, idp)
  assert_eq(@json_ext.origin_fidelity(batch.origin_metas, batch.origins[0]).unwrap().semantic_fidelity, @v3.FIDELITY_PARTIAL)
  let transformer : &@adapter_api.DanmakuTransformer =
    @json.ArtplayerJsonTransformer::new()
  let out = transformer.export_bytes(batch)
  let root = @jsonlib.parse(@utf8.decode(out.clamped_view()))
  guard! root is @jsonlib.Json::Object(m)
  guard! m.get("danmuku") is Some(@jsonlib.Json::Array(arr))
  guard! arr[0] is @jsonlib.Json::Object(c)
  guard! c.get("dan_any") is Some(@jsonlib.Json::String(flag))
  assert_eq(flag, "lossy")
  // 原生无损行不带标记
  let clean = adapter.import_bytes(
    @utf8.encode("[{\"text\":\"y\",\"time\":2,\"mode\":0,\"color\":\"#FFFFFF\"}]"),
    idp,
  )
  let out2 = transformer.export_bytes(clean)
  let root2 = @jsonlib.parse(@utf8.decode(out2.clamped_view()))
  guard! root2 is @jsonlib.Json::Object(m2)
  guard! m2.get("danmuku") is Some(@jsonlib.Json::Array(arr2))
  guard! arr2[0] is @jsonlib.Json::Object(c2)
  assert_true(c2.get("dan_any") is None)
}

///|
test "输出颜色保留原始简写形态；与当前语义不一致时重新格式化" {
  let adapter : &@adapter_api.DanmakuAdapter = @json.ArtplayerJsonAdapter::new()
  let idp : &@identity.RecordIdProvider = @identity.DeterministicRecordIdProvider::new(
    1764400000000L,
  )
  let batch = adapter.import_bytes(
    @utf8.encode("[{\"text\":\"简写\",\"time\":1,\"mode\":0,\"color\":\"#f00\"}]"),
    idp,
  )
  let transformer : &@adapter_api.DanmakuTransformer =
    @json.ArtplayerJsonTransformer::new()
  let out = transformer.export_bytes(batch)
  let root = @jsonlib.parse(@utf8.decode(out.clamped_view()))
  guard! root is @jsonlib.Json::Object(m)
  guard! m.get("danmuku") is Some(@jsonlib.Json::Array(arr))
  guard! arr[0] is @jsonlib.Json::Object(c)
  // 原串可解析且与 color_argb 一致 → 原样保留 "#f00"
  guard! c.get("color") is Some(@jsonlib.Json::String(color))
  assert_eq(color, "#f00")
}

///|
test "统一契约：原生/恢复/Lossy/Pure/来源顺序无关/无 ID 往返" {
  let adapter : &@adapter_api.DanmakuAdapter =
    @json.ArtplayerJsonAdapter::with_media_id("pid-1")
  let transformer : &@adapter_api.DanmakuTransformer =
    @json.ArtplayerJsonTransformer::new()
  let bytes = @utf8.encode(sample_array())
  let idp = @identity.DeterministicRecordIdProvider::new(1700000000000L)
  let bundle = adapter.import_bytes(bytes, idp)
  @contract.assert_bundle_contract(bundle)
  @contract.assert_native_roundtrip(adapter, transformer, bytes)
  @contract.assert_restored_roundtrip(
    adapter,
    transformer,
    @contract.sample_foreign_bundle(),
  )
  let lossy : &@adapter_api.DanmakuTransformer =
    @json.ArtplayerJsonTransformer::with_options(
      @adapter_api.ExportEmbedPolicy::Lossy,
    )
  let pure : &@adapter_api.DanmakuTransformer =
    @json.ArtplayerJsonTransformer::with_options(
      @adapter_api.ExportEmbedPolicy::Pure,
    )
  @contract.assert_lossy_and_pure(
    adapter,
    lossy,
    pure,
    @contract.sample_foreign_bundle(),
  )
  @contract.assert_no_id_roundtrip_stable(adapter, transformer, bytes)
  let record = bundle.records[0]
  let native_origin = bundle.origins[0]
  let (restored_origin, _) = @dan_any.build_restored_origin(
    platform=@common.ARTPLAYER_PLATFORM,
    format="artplayer.json",
    adapter_id=@json.ARTPLAYER_JSON_ID,
    adapter_version="0.1.0",
    restored=record,
    media_id="pid-1",
  )
  let foreign_origin = @contract.sample_foreign_bundle().origins[0]
  @contract.assert_origin_order_invariant(
    transformer,
    record,
    native_origin,
    restored_origin,
    foreign_origin,
  )
}