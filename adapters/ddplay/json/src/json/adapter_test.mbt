// DanDanPlay 注释弹幕 JSON 适配器测试。
// 样本形态依据：官方 OpenAPI 规范（api.dandanplay.net/swagger/v2/swagger.json，4 段 p）+
// danmaku-anywhere e2e fixture（真实社区样本，仓库外 ddplay-research/samples/）+
// 15+ GitHub 调用软件交叉验证（调研报告 ddplay-research/ddplay-api-research.md）。

///|
/// 官方 4 段格式样本（p=出现时间,模式,颜色,用户ID；形态对齐 danmaku-anywhere e2e fixture）
fn sample_main() -> String {
  "{\"count\":4,\"comments\":[{\"cid\":1000000001,\"p\":\"12.34,1,16777215,abcdef01\",\"m\":\"弹幕一\"},{\"cid\":1000000002,\"p\":\"23.45,4,16711680,abcdef02\",\"m\":\"弹幕二\"},{\"cid\":1000000003,\"p\":\"34.56,5,65280,abcdef03\",\"m\":\"弹幕三\"},{\"cid\":1000000004,\"p\":\"45.67,1,255,abcdef04\",\"m\":\"弹幕四\"}]}"
}

///|
/// 非官方 mode 值样本（7=高级 / 6=逆向：官方 JSON 未定义，按 v2 的 bili 风格解释）
fn sample_modes() -> String {
  "{\"comments\":[{\"cid\":3001,\"p\":\"5.00,7,16777215,deadbeef\",\"m\":\"<bas>高级数据</bas>\"},{\"cid\":3002,\"p\":\"3.2,6,65280,cafebabe\",\"m\":\"逆向\"}]}"
}

///|
/// 非官方多余段样本（p 第 5 段——野生/历史数据形态，不作语义解释）
fn sample_extra_seg() -> String {
  "{\"comments\":[{\"cid\":6001,\"p\":\"10.5,1,16777215,abcdef99,1660989286\",\"m\":\"带多余段\"}]}"
}

///|
/// 畸形样本：p 段数不足 / 空文本 / 缺 m / 缺 p 的对象元素 / count 不一致
fn sample_bad() -> String {
  "{\"count\":3,\"comments\":[{\"cid\":1,\"p\":\"1,2\",\"m\":\"x\"},{\"cid\":2,\"p\":\"2,1,16777215,42\",\"m\":\"\"},{\"cid\":3,\"p\":\"3.0,1,16777215,43\"},{\"n\":true},{\"cid\":5,\"p\":\"5.5,1,16777215,45\",\"m\":\"ok\"}]}"
}

///|
test "官方 4 段格式导入：字段映射 / 扩展 / 来源" {
  let adapter : &@adapter_api.DanmakuAdapter = @json.DdplayJsonAdapter::with_episode_id(
    "183980001",
  )
  let idp : &@identity.RecordIdProvider = @identity.DeterministicRecordIdProvider::new(
    1764312000000L,
  )
  let bytes = @utf8.encode(sample_main())
  let batch = adapter.import_bytes(bytes, idp)
  assert_eq(batch.records.length(), 4)
  // 记录 0：cid → 记录 id；时间/模式/颜色/字号/作者
  let r0 = batch.records[0]
  assert_eq(r0.id, "1000000001")
  let d0 = r0.data.unwrap()
  assert_eq(d0.time.unwrap().position_ms, 12340U)
  assert_eq(d0.appearance.unwrap().placement, @v3.PLACEMENT_SCROLL_RTL)
  let f0 = d0.appearance.unwrap().font.unwrap()
  assert_eq(f0.size_px.unwrap(), 25U)
  assert_eq(f0.color_argb.unwrap(), 16777215U)
  // p[3] 用户 ID（字符串，不假定纯数字）
  assert_eq(d0.author.unwrap().id.unwrap(), { domain: "ddplay", id: "abcdef01" })
  // 官方 JSON 无发送时间字段——不伪造
  assert_true(d0.send_time is None)
  guard! d0.content.unwrap().body is @v3.DanmakuContent_Body::Text(text0)
  assert_eq(text0, "弹幕一")
  assert_true(d0.classification.unwrap().tags.is_empty())
  // 记录 1：底部
  let d1 = batch.records[1].data.unwrap()
  assert_eq(batch.records[1].id, "1000000002")
  assert_eq(d1.time.unwrap().position_ms, 23450U)
  assert_eq(d1.appearance.unwrap().placement, @v3.PLACEMENT_BOTTOM)
  assert_eq(d1.appearance.unwrap().font.unwrap().color_argb.unwrap(), 16711680U)
  assert_eq(d1.author.unwrap().id.unwrap(), { domain: "ddplay", id: "abcdef02" })
  // 记录 2：顶部；记录 3：蓝色滚动
  assert_eq(batch.records[2].data.unwrap().appearance.unwrap().placement, @v3.PLACEMENT_TOP)
  assert_eq(
    batch.records[2].data.unwrap().appearance.unwrap().font.unwrap().color_argb.unwrap(),
    65280U,
  )
  assert_eq(batch.records[3].data.unwrap().appearance.unwrap().placement, @v3.PLACEMENT_SCROLL_RTL)
  assert_eq(
    batch.records[3].data.unwrap().appearance.unwrap().font.unwrap().color_argb.unwrap(),
    255U,
  )
  // 导入产物全部通过语义验证
  for r in batch.records {
    assert_eq(@validation.validate_record(r).length(), 0)
  }
  // 来源：确定性 OriginID + SOID 材料（episodeId 参与材料）
  assert_eq(batch.origins.length(), 4)
  let o0 = batch.origins[0]
  assert_eq(
    o0.id,
    @identity.origin_id_v1(
      "ddplay",
      media_id="183980001",
      danmaku_id="1000000001",
      author_id="abcdef01",
    ),
  )
  assert_eq(@json_ext.origin_platform(batch.origin_metas, o0), "ddplay")
  assert_eq(@json_ext.origin_format(batch.origin_metas, o0), "ddplay.json")
  assert_eq(@json_ext.origin_source_media(batch.origin_metas, o0).unwrap().media_id, "183980001")
  assert_eq(o0.source_danmaku.unwrap(), { domain: "ddplay", id: "1000000001" })
  assert_eq(o0.source_author.unwrap(), { domain: "ddplay", id: "abcdef01" })
  assert_eq(@json_ext.origin_fidelity(batch.origin_metas, o0).unwrap().byte_fidelity, @v3.FIDELITY_EXACT_BYTE)
  assert_eq(@json_ext.origin_fidelity(batch.origin_metas, o0).unwrap().semantic_fidelity, @v3.FIDELITY_EXACT_SEMANTIC)
  // 扩展：origin_mode 原始模式 + extra（v2 ExtraDdPlay 对齐）
  let ext_mode = o0.extensions
    .iter()
    .filter(e => e.payload_type == "ddplay.origin_mode")
    .collect()
  assert_eq(ext_mode.length(), 1)
  assert_true(@utf8.decode(ext_mode[0].data.clamped_view()).contains("\"mode\":1"))
  let ext_extra = o0.extensions
    .iter()
    .filter(e => e.payload_type == "ddplay.extra")
    .collect()
  assert_eq(ext_extra.length(), 1)
  let extra_json = @utf8.decode(ext_extra[0].data.clamped_view())
  assert_true(extra_json.contains("\"cid\":1000000001"))
  assert_true(extra_json.contains("\"uid\":\"abcdef01\""))
  // 记录级 Ordinal 定位
  guard! batch.origin_links[0].origins[0].locator is Some(loc)
  guard! loc.locator is @v3.RecordLocator_Locator::Ordinal(i)
  assert_eq(i, 0U)
  // 原始字节内嵌（EXACT_BYTE）
  assert_eq(batch.attachments.length(), 1)
  assert_eq(batch.attachments[0].data, bytes)
  // 格式无 weight 字段 → 不发信号（v2 填默认 0）
  assert_eq(batch.weight_signals.length(), 0)
  // 批级 note：4 段官方格式无发送时间
  let note = batch.preservation.unwrap().note.unwrap()
  assert_true(note.contains("无发送时间字段"))
}

///|
test "非官方 mode（7 高级 / 6 逆向）：v2 的 bili 风格解释" {
  let adapter : &@adapter_api.DanmakuAdapter = @json.DdplayJsonAdapter::new()
  let idp : &@identity.RecordIdProvider = @identity.DeterministicRecordIdProvider::new(
    1764312000000L,
  )
  let batch = adapter.import_bytes(@utf8.encode(sample_modes()), idp)
  assert_eq(batch.records.length(), 2)
  // mode 7 → Native + TAG_ADVANCED，不进 Placement（v2 Ext 语义）
  let d0 = batch.records[0].data.unwrap()
  guard! d0.content.unwrap().body is @v3.DanmakuContent_Body::Native(n0)
  assert_eq(@utf8.decode(n0.clamped_view()), "<bas>高级数据</bas>")
  assert_true(d0.classification.unwrap().tags.contains(@v3.Tag::TAG_ADVANCED))
  assert_eq(d0.appearance.unwrap().placement, @v3.PLACEMENT_UNSPECIFIED)
  assert_eq(@validation.validate_record(batch.records[0]).length(), 0)
  // mode 6 → SCROLL_LTR（v3 方向显式化，恢复 v2 丢失的方向信息）
  let d1 = batch.records[1].data.unwrap()
  assert_eq(d1.appearance.unwrap().placement, @v3.PLACEMENT_SCROLL_LTR)
  assert_eq(@validation.validate_record(batch.records[1]).length(), 0)
  // 非官方 mode 记批级 note（原始值进 ddplay.origin_mode）
  let note = batch.preservation.unwrap().note.unwrap()
  assert_true(note.contains("官方 JSON 未定义"))
}

///|
test "非官方多余段（p 第 5 段）：不作语义解释，uid 钉在 p[3]" {
  let adapter : &@adapter_api.DanmakuAdapter = @json.DdplayJsonAdapter::new()
  let idp : &@identity.RecordIdProvider = @identity.DeterministicRecordIdProvider::new(
    1764312000000L,
  )
  let batch = adapter.import_bytes(@utf8.encode(sample_extra_seg()), idp)
  assert_eq(batch.records.length(), 1)
  let d0 = batch.records[0].data.unwrap()
  // uid 按官方位次取 p[3]（不把第 5 段当时间戳/uid）
  assert_eq(d0.author.unwrap().id.unwrap(), { domain: "ddplay", id: "abcdef99" })
  // 多余段不产生 send_time（格式无发送时间字段）
  assert_true(d0.send_time is None)
  assert_eq(d0.time.unwrap().position_ms, 10500U)
  let note = batch.preservation.unwrap().note.unwrap()
  assert_true(note.contains("非官方多余段"))
  assert_eq(@validation.validate_record(batch.records[0]).length(), 0)
}

///|
test "畸形输入：跳过 + FieldLoss + count 不一致 note" {
  let adapter : &@adapter_api.DanmakuAdapter = @json.DdplayJsonAdapter::new()
  let idp : &@identity.RecordIdProvider = @identity.DeterministicRecordIdProvider::new(
    1764312000000L,
  )
  let bytes = @utf8.encode(sample_bad())
  let batch = adapter.import_bytes(bytes, idp)
  // 只有第 5 条合法
  assert_eq(batch.records.length(), 1)
  assert_eq(batch.records[0].id, "5")
  let paths = batch.preservation.unwrap().field_losses.map(l => l.field_path)
  assert_true(paths.contains("[0].p"))
  assert_true(paths.contains("[1].m"))
  assert_true(paths.contains("[2].m"))
  assert_true(paths.contains("[3].p"))
  let note = batch.preservation.unwrap().note.unwrap()
  assert_true(note.contains("count=3 与 comments 数 5 不一致"))
  // 跳过不影响原始字节保真
  assert_eq(batch.attachments[0].data, bytes)
}

///|
test "p[2] 旧版 hex 颜色修复：biliFF0000 / FF0000 / 十进制" {
  let sample = "{\"comments\":[{\"cid\":7001,\"p\":\"12.5,1,biliFF0000,[bili]\",\"m\":\"带前缀\"},{\"cid\":7002,\"p\":\"12.5,1,FF0000,user\",\"m\":\"纯hex\"},{\"cid\":7003,\"p\":\"12.5,1,16777215,user\",\"m\":\"十进制\"}]}"
  let adapter : &@adapter_api.DanmakuAdapter = @json.DdplayJsonAdapter::new()
  let idp : &@identity.RecordIdProvider = @identity.DeterministicRecordIdProvider::new(
    1764312000000L,
  )
  let batch = adapter.import_bytes(@utf8.encode(sample), idp)
  assert_eq(batch.records.length(), 3)
  let color_of = fn(i : Int) -> UInt32 {
    batch.records[i].data.unwrap().appearance.unwrap().font.unwrap().color_argb.unwrap()
  }
  assert_eq(color_of(0), 16711680U)
  assert_eq(color_of(1), 16711680U)
  assert_eq(color_of(2), 16777215U)
  assert_false(
    batch.preservation.unwrap().field_losses.any(l => l.field_path.contains("p[2]")),
  )
}

///|
test "无 cid（0/缺失）：origin_id_v1 使用内容摘要回退" {
  let adapter : &@adapter_api.DanmakuAdapter = @json.DdplayJsonAdapter::new()
  let idp = @identity.DeterministicRecordIdProvider::new(1764312000000L)
  let batch = adapter.import_bytes(
    @utf8.encode("{\"comments\":[{\"cid\":0,\"p\":\"1,1,16777215,42\",\"m\":\"无id\"}]}"),
    idp,
  )
  assert_eq(batch.records.length(), 1)
  let o = batch.origins[0]
  let tracker = @identity.DigestOriginTracker::new()
  let fallback = tracker.next_fallback_danmaku_id(
    batch.records[0].content_digest.unwrap(),
  )
  assert_true(@json_ext.read_platform_id(o) is None)
  assert_eq(
    o.id,
    @identity.origin_id_v1(
      "ddplay",
      media_id="0",
      danmaku_id=fallback,
      author_id="42",
    ),
  )
}

///|
test "detect：ddplay JSON 命中，其它格式不命中" {
  let adapter : &@adapter_api.DanmakuAdapter = @json.DdplayJsonAdapter::new()
  assert_true(adapter.detect(@utf8.encode(sample_main())))
  assert_true(adapter.detect(@utf8.encode(sample_modes())))
  // danuni v2 JSON（数组）不命中
  assert_true(adapter.detect(@utf8.encode("[{\"SOID\":\"1@bili\"}]")) == false)
  assert_true(adapter.detect(@utf8.encode("not json")) == false)
  assert_true(adapter.detect(@utf8.encode("{}")) == false)
}

///|
test "导出往返（官方 4 段）：无损还原 + 产品标记" {
  let adapter : &@adapter_api.DanmakuAdapter = @json.DdplayJsonAdapter::with_episode_id(
    "183980001",
  )
  let idp : &@identity.RecordIdProvider = @identity.DeterministicRecordIdProvider::new(
    1764312000000L,
  )
  let batch1 = adapter.import_bytes(@utf8.encode(sample_main()), idp)
  let transformer : &@adapter_api.DanmakuTransformer = @json.DdplayJsonTransformer::new()
  let out = transformer.export_bytes(batch1)
  // 结构：根级 dan_any 客户端信息 + count + 4 段 p
  let root = @jsonlib.parse(@utf8.decode(out.clamped_view()))
  guard! root is @jsonlib.Json::Object(m)
  guard! m.get("dan_any") is Some(@jsonlib.Json::Object(tip))
  guard! tip.get("client") is Some(@jsonlib.Json::String(client))
  assert_eq(client, "dan-any")
  guard! tip.get("impl") is Some(@jsonlib.Json::String(impl_))
  assert_eq(impl_, "mbt")
  guard! tip.get("transformer") is Some(@jsonlib.Json::String(tr))
  assert_true(tr.contains("ddplay-json"))
  guard! tip.get("data") is Some(@jsonlib.Json::String(data))
  assert_eq(data, "183980001")
  guard! m.get("comments") is Some(@jsonlib.Json::Array(arr))
  assert_eq(arr.length(), 4)
  guard! arr[0] is @jsonlib.Json::Object(c0)
  guard! c0.get("p") is Some(@jsonlib.Json::String(p0))
  let segs = @common.split_p(p0)
  assert_eq(segs.length(), 4)
  assert_eq(segs[0], "12.34")
  assert_eq(segs[1], "1")
  assert_eq(segs[2], "16777215")
  assert_eq(segs[3], "abcdef01")
  // cid 还原为原始 number 形态
  guard! c0.get("cid") is Some(@jsonlib.Json::Number(cid0, ..))
  assert_eq(cid0, 1000000001.0)
  // 直接还原路径：原生行形态，无 dan_any 内嵌字段
  assert_true(c0.get("dan_any") is None)
  // 重导入：记录 id 与语义 digest 完全一致（无损往返）
  let batch2 = adapter.import_bytes(out, idp)
  assert_eq(batch2.records.length(), 4)
  for i in 0..<4 {
    assert_eq(batch2.records[i].id, batch1.records[i].id)
    assert_eq(
      batch2.records[i].content_digest.unwrap(),
      batch1.records[i].content_digest.unwrap(),
    )
  }
}

///|
test "无来源记录（语义转换）：TOP→5 / 纯数字 id → cid / Author.id → uid" {
  let transformer : &@adapter_api.DanmakuTransformer = @json.DdplayJsonTransformer::new()
  let data : @v3.Danmaku = {
    time: Some({ position_ms: 65000U, duration_ms: None, }),
    author: Some({ id: Some({ domain: "other", id: "u1", }), }),
    classification: Some({ tags: [], }),
    appearance: Some({
      placement: @v3.PLACEMENT_TOP,
      font: Some({
        size_px: Some(25U),
        color_argb: Some(255U),
        opacity: None,
        gradient: None, bold: None,
      }),
    }),
    content: Some({ body: @v3.DanmakuContent_Body::Text("hello"), }),
    send_time: None,
  }
  let manual : @v3.DanmakuBundle = {
    records: [
      {
        id: "12345",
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
  let out = transformer.export_bytes(manual)
  let root = @jsonlib.parse(@utf8.decode(out.clamped_view()))
  guard! root is @jsonlib.Json::Object(m)
  guard! m.get("comments") is Some(@jsonlib.Json::Array(arr))
  guard! arr[0] is @jsonlib.Json::Object(c)
  guard! c.get("p") is Some(@jsonlib.Json::String(p))
  assert_eq(@common.split_p(p), ["65", "5", "255", "u1"])
  guard! c.get("cid") is Some(@jsonlib.Json::Number(cid2, ..))
  assert_eq(cid2, 12345.0)
  guard! m.get("count") is Some(@jsonlib.Json::Number(cnt, ..))
  assert_eq(cnt, 1.0)
  // 客户端信息 data：无来源媒体 → 缺省 "0"
  guard! m.get("dan_any") is Some(@jsonlib.Json::Object(tip2))
  guard! tip2.get("data") is Some(@jsonlib.Json::String(data2))
  assert_eq(data2, "0")
}

///|
test "导出还原 origin_mode：逆向 6 / 高级 7（恢复 v2 折叠）+ 往返" {
  let adapter : &@adapter_api.DanmakuAdapter = @json.DdplayJsonAdapter::new()
  let idp : &@identity.RecordIdProvider = @identity.DeterministicRecordIdProvider::new(
    1764312000000L,
  )
  let batch1 = adapter.import_bytes(@utf8.encode(sample_modes()), idp)
  let transformer : &@adapter_api.DanmakuTransformer = @json.DdplayJsonTransformer::new()
  let out = transformer.export_bytes(batch1)
  let root = @jsonlib.parse(@utf8.decode(out.clamped_view()))
  guard! root is @jsonlib.Json::Object(m)
  guard! m.get("comments") is Some(@jsonlib.Json::Array(arr))
  // v2 会把 Reverse 折叠为 1；v3 经 origin_mode 扩展还原 6
  guard! arr[1] is @jsonlib.Json::Object(c1)
  guard! c1.get("p") is Some(@jsonlib.Json::String(p1))
  assert_eq(@common.split_p(p1)[1], "6")
  // 高级弹幕还原 7
  guard! arr[0] is @jsonlib.Json::Object(c0)
  guard! c0.get("p") is Some(@jsonlib.Json::String(p0))
  assert_eq(@common.split_p(p0)[1], "7")
  // 往返 digest 一致（Native/ADVANCED 与 SCROLL_LTR 均还原）
  let batch2 = adapter.import_bytes(out, idp)
  assert_eq(batch2.records.length(), 2)
  for i in 0..<2 {
    assert_eq(batch2.records[i].id, batch1.records[i].id)
    assert_eq(
      batch2.records[i].content_digest.unwrap(),
      batch1.records[i].content_digest.unwrap(),
    )
  }
}

// ---------------------------------------------------------------------------
// 反向转换器（2026-11-28 定案，语义对齐 §22/§23）
// ---------------------------------------------------------------------------

///|
/// 无来源外来记录（作者/发送时间为非 ddplay 语义，验证 Embed 内嵌还原保真）
fn foreign_batch() -> @v3.DanmakuBundle {
  let data : @v3.Danmaku = {
    time: Some({ position_ms: 5000U, duration_ms: None, }),
    author: Some({ id: Some({ domain: "bili", id: "midhash-x", }), }),
    classification: Some({ tags: [], }),
    appearance: Some({
      placement: @v3.PLACEMENT_TOP,
      font: Some({
        size_px: Some(25U),
        color_argb: Some(65280U),
        opacity: None,
        gradient: None, bold: None,
      }),
    }),
    content: Some({ body: @v3.DanmakuContent_Body::Text("外来弹幕"), }),
    send_time: Some({ seconds: 1672574400L, nanos: 0, }),
  }
  {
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
}

///|
test "反向转换器：无来源记录 Embed 内嵌 → 重导入无损还原" {
  let transformer : &@adapter_api.DanmakuTransformer = @json.DdplayJsonTransformer::new()
  let out = transformer.export_bytes(foreign_batch())
  let root = @jsonlib.parse(@utf8.decode(out.clamped_view()))
  guard! root is @jsonlib.Json::Object(m)
  guard! m.get("comments") is Some(@jsonlib.Json::Array(arr))
  guard! arr[0] is @jsonlib.Json::Object(c0)
  // 内嵌 dan_any 字段存在（hex，非 lossy）
  guard! c0.get("dan_any") is Some(@jsonlib.Json::String(embedded))
  assert_true(embedded != "lossy")
  assert_true(embedded.length() > 20)
  // 重导入：无损还原（记录 id/作者 domain/发送时间/语义全取内嵌值）
  let adapter : &@adapter_api.DanmakuAdapter = @json.DdplayJsonAdapter::new()
  let idp : &@identity.RecordIdProvider = @identity.DeterministicRecordIdProvider::new(
    1764312000000L,
  )
  let batch2 = adapter.import_bytes(out, idp)
  assert_eq(batch2.records.length(), 1)
  let r = batch2.records[0]
  assert_eq(r.id, "foreign-1")
  assert_eq(r.content_digest.unwrap(), foreign_batch().records[0].content_digest.unwrap())
  let d = r.data.unwrap()
  // 作者 domain 非当前格式命名空间——取内嵌值
  assert_eq(d.author.unwrap().id.unwrap(), { domain: "bili", id: "midhash-x" })
  assert_eq(d.send_time.unwrap().seconds, 1672574400L)
  // 还原路径 origin：EXACT_SEMANTIC + note；p 供来源定位（扩展照常）
  let o = batch2.origins[0]
  assert_eq(o.fidelity.unwrap().semantic_fidelity, @v3.FIDELITY_EXACT_SEMANTIC)
  assert_true(o.fidelity.unwrap().note.unwrap().contains("内嵌无损还原"))
  assert_true(@dan_any.is_restored_origin(o))
  assert_true(o.source_danmaku is None)
  assert_true(o.source_author is None)
  assert_true(@json_ext.read_platform_id(o) is None)
  assert_eq(
    o.id,
    @identity.origin_id_v1(
      "ddplay",
      media_id="0",
      danmaku_id="restored:foreign-1",
      author_id="anonymous",
    ),
  )
  assert_eq(batch2.attachments[0].data, out)
  assert_eq(@validation.validate_record(r).length(), 0)
}

///|
test "反向转换器：Lossy 导出 → 重导入返回 LossyReimportRejected" {
  let transformer : &@adapter_api.DanmakuTransformer = @json.DdplayJsonTransformer::with_options(
    @adapter_api.ExportEmbedPolicy::Lossy,
  )
  let out = transformer.export_bytes(foreign_batch())
  let root = @jsonlib.parse(@utf8.decode(out.clamped_view()))
  guard! root is @jsonlib.Json::Object(m)
  guard! m.get("comments") is Some(@jsonlib.Json::Array(arr))
  guard! arr[0] is @jsonlib.Json::Object(c0)
  guard! c0.get("dan_any") is Some(@jsonlib.Json::String(dv))
  assert_eq(dv, "lossy")
  let adapter : &@adapter_api.DanmakuAdapter = @json.DdplayJsonAdapter::new()
  let idp : &@identity.RecordIdProvider = @identity.DeterministicRecordIdProvider::new(
    1764312000000L,
  )
  let msg = Ref("")
  let raised = Ref(false)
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
test "反向转换器：内嵌数据被篡改 → 摘要校验拒绝" {
  let transformer : &@adapter_api.DanmakuTransformer = @json.DdplayJsonTransformer::new()
  let out = @utf8.decode(transformer.export_bytes(foreign_batch()).clamped_view())
  // 篡改 dan_any hex 的首字符（保持 hex 合法 → 解码/摘要必然失败）
  let needle = "\"dan_any\":\""
  let start = find_sub(out, needle).unwrap() + needle.length()
  let tampered = out[:start].to_owned() + "b" + out[start + 1:].to_owned()
  let adapter : &@adapter_api.DanmakuAdapter = @json.DdplayJsonAdapter::new()
  let idp : &@identity.RecordIdProvider = @identity.DeterministicRecordIdProvider::new(
    1764312000000L,
  )
  let reason = Ref("")
  let raised = Ref(false)
  let r : Result[Unit, Error] = try {
    ignore(adapter.import_bytes(@utf8.encode(tampered), idp))
    Ok(())
  } catch {
    e => {
      match e {
        @adapter_api.AdapterError::MalformedInput(mm) => {
          raised.val = true
          reason.val = mm
        }
        _ => ()
      }
      Ok(())
    }
  }
  let _ = r
  assert_true(raised.val)
  assert_true(reason.val.contains("dan_any"))
}

///|
test "反向转换器：dan_any 字段非字符串 → MalformedInput" {
  let sample = "{\"comments\":[{\"cid\":8001,\"p\":\"5.5,1,16777215,abc\",\"m\":\"文本\",\"dan_any\":123}]}"
  let adapter : &@adapter_api.DanmakuAdapter = @json.DdplayJsonAdapter::new()
  let idp : &@identity.RecordIdProvider = @identity.DeterministicRecordIdProvider::new(
    1764312000000L,
  )
  let raised = Ref(false)
  let r : Result[Unit, Error] = try {
    ignore(adapter.import_bytes(@utf8.encode(sample), idp))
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
/// v1/v2 升级产物样本：danuni 版本标记 + 干净行 + 运行时检出有损行（坏时间 → PARTIAL）
fn upgrade_sample() -> String {
  "{\"danuni\":{\"meassage\":\"Converted by DanUni!\",\"version\":\"JS/TS dan-any (v2.0.0)\",\"data\":\"12345\"},\"comments\":[{\"cid\":111,\"p\":\"5.5,1,16777215,abc111\",\"m\":\"干净行\"},{\"cid\":222,\"p\":\"x,1,16777215,abc222\",\"m\":\"坏时间行\"}]}"
}

///|
test "v1/v2 升级标记：导出仅运行时检出有损的记录带显式 lossy 标记 + 重导入拒绝" {
  let adapter : &@adapter_api.DanmakuAdapter = @json.DdplayJsonAdapter::new()
  let idp : &@identity.RecordIdProvider = @identity.DeterministicRecordIdProvider::new(
    1764312000000L,
  )
  let batch = adapter.import_bytes(@utf8.encode(upgrade_sample()), idp)
  assert_eq(batch.records.length(), 2)
  // 每条 origin 携带升级标记扩展
  for o in batch.origins {
    assert_true(o.extensions.iter().any(e => e.payload_type == "dan_any.upgrade.tip"))
  }
  assert_eq(
    @json_ext.origin_fidelity(batch.origin_metas, batch.origins[0]).unwrap().semantic_fidelity,
    @v3.FIDELITY_EXACT_SEMANTIC,
  )
  assert_eq(@json_ext.origin_fidelity(batch.origin_metas, batch.origins[1]).unwrap().semantic_fidelity, @v3.FIDELITY_PARTIAL)
  let transformer : &@adapter_api.DanmakuTransformer = @json.DdplayJsonTransformer::new()
  let out = transformer.export_bytes(batch)
  let root = @jsonlib.parse(@utf8.decode(out.clamped_view()))
  guard! root is @jsonlib.Json::Object(m)
  guard! m.get("comments") is Some(@jsonlib.Json::Array(arr))
  // 干净行（EXACT_SEMANTIC）→ 直接还原，无标记
  guard! arr[0] is @jsonlib.Json::Object(c0)
  assert_true(c0.get("dan_any") is None)
  // 有损行（PARTIAL）→ dan_any="lossy" 显式标记（不作为原生行直转）
  guard! arr[1] is @jsonlib.Json::Object(c1)
  guard! c1.get("dan_any") is Some(@jsonlib.Json::String(dv))
  assert_eq(dv, "lossy")
  // 带显式标记的产物重导入被拒绝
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
  let _ = r
  assert_true(raised.val)
}

///|
test "原生 ddplay 行（无版本标记）运行时检出有损 → 导出不带 lossy 标记（非升级产物不适用）" {
  let adapter : &@adapter_api.DanmakuAdapter = @json.DdplayJsonAdapter::new()
  let idp : &@identity.RecordIdProvider = @identity.DeterministicRecordIdProvider::new(
    1764312000000L,
  )
  // 无 tip 文件 + 坏时间行 → PARTIAL
  let native = "{\"comments\":[{\"cid\":7,\"p\":\"x,1,16777215,abc7\",\"m\":\"坏时间\"}]}"
  let batch = adapter.import_bytes(@utf8.encode(native), idp)
  assert_eq(@json_ext.origin_fidelity(batch.origin_metas, batch.origins[0]).unwrap().semantic_fidelity, @v3.FIDELITY_PARTIAL)
  assert_true(
    batch.origins[0].extensions.iter().all(e => e.payload_type != "dan_any.upgrade.tip"),
  )
  let transformer : &@adapter_api.DanmakuTransformer = @json.DdplayJsonTransformer::new()
  let out = transformer.export_bytes(batch)
  let root = @jsonlib.parse(@utf8.decode(out.clamped_view()))
  guard! root is @jsonlib.Json::Object(m)
  guard! m.get("comments") is Some(@jsonlib.Json::Array(arr))
  guard! arr[0] is @jsonlib.Json::Object(c0)
  // 行本身是原始证据（EXACT_BYTE 兜底）→ 不带标记
  assert_true(c0.get("dan_any") is None)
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
/// color_v2 样本：十进制 RGB（danmu_api 形态）/ #RRGGBB 与 0xRRGGBB / 单色（不构成渐变）
fn sample_color_v2() -> String {
  "{\"comments\":[{\"cid\":9001,\"p\":\"10.5,1,16777215,user1\",\"m\":\"渐变弹幕\",\"color_v2\":\"16478873,3389695\"},{\"cid\":9002,\"p\":\"11.5,1,16777215,user2\",\"m\":\"十六进制\",\"color_v2\":\"#FF0000, 0x00FF00\"},{\"cid\":9003,\"p\":\"12.5,1,16777215,user3\",\"m\":\"单色\",\"color_v2\":\"16711680\"}]}"
}

///|
fn extra_of(origin : @v3.OriginRecord) -> Map[String, @jsonlib.Json] {
  @json_ext.read_ext_object(origin, @common.DDPLAY_EXT_EXTRA)
}

///|
fn gradient_batch() -> @v3.DanmakuBundle {
  let data : @v3.Danmaku = {
    time: Some({ position_ms: 1000U, duration_ms: None, }),
    author: Some({ id: Some({ domain: "bili", id: "u1", }), }),
    classification: Some({ tags: [], }),
    appearance: Some({
      placement: @v3.PLACEMENT_SCROLL_RTL,
      font: Some({
        size_px: Some(25U),
        color_argb: Some(0xFFFF0000U),
        opacity: None,
        gradient: Some(@v3.TextGradient::{
          stops: [
            @v3.ColorStop::{ color_argb: 0xFFFF0000U, position_permille: None },
            @v3.ColorStop::{ color_argb: 0xFF00FF00U, position_permille: None },
          ],
          angle_deg: None,
        }),
        bold: None,
      }),
    }),
    content: Some({ body: @v3.DanmakuContent_Body::Text("渐变外来弹幕"), }),
    send_time: None,
  }
  {
    records: [
      {
        id: "foreign-grad",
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
}

///|
test "color_v2 导入：十进制/hex 解析为 font.gradient 并存入 ddplay.extra" {
  let adapter : &@adapter_api.DanmakuAdapter = @json.DdplayJsonAdapter::new()
  let idp : &@identity.RecordIdProvider = @identity.DeterministicRecordIdProvider::new(
    1764312000000L,
  )
  let batch = adapter.import_bytes(@utf8.encode(sample_color_v2()), idp)
  assert_eq(batch.records.length(), 3)
  let f0 = batch.records[0].data.unwrap().appearance.unwrap().font.unwrap()
  let g0 = f0.gradient.unwrap()
  assert_eq(g0.stops.length(), 2)
  assert_eq(g0.stops[0].color_argb, 0xFF000000U | 16478873U)
  assert_eq(g0.stops[1].color_argb, 0xFF000000U | 3389695U)
  assert_eq(g0.stops[0].position_permille, None)
  assert_eq(g0.angle_deg, None)
  let f1 = batch.records[1].data.unwrap().appearance.unwrap().font.unwrap()
  let g1 = f1.gradient.unwrap()
  assert_eq(g1.stops.length(), 2)
  assert_eq(g1.stops[0].color_argb, 0xFFFF0000U)
  assert_eq(g1.stops[1].color_argb, 0xFF00FF00U)
  let f2 = batch.records[2].data.unwrap().appearance.unwrap().font.unwrap()
  assert_true(f2.gradient is None)
  // ddplay.extra 仅在输入带 color_v2 时写入
  let e0 = extra_of(batch.origins[0]).get("color_v2")
  guard! e0 is Some(@jsonlib.Json::String(s0))
  assert_eq(s0, "16478873,3389695")
  let e1 = extra_of(batch.origins[1]).get("color_v2")
  guard! e1 is Some(@jsonlib.Json::String(s1))
  assert_eq(s1, "#FF0000, 0x00FF00")
  let e2 = extra_of(batch.origins[2]).get("color_v2")
  guard! e2 is Some(@jsonlib.Json::String(s2))
  assert_eq(s2, "16711680")
  for r in batch.records {
    assert_eq(@validation.validate_record(r).length(), 0)
  }
}

///|
test "color_v2 导出：默认不写；开启后回放原串 / 缺失渐变不写" {
  let adapter : &@adapter_api.DanmakuAdapter = @json.DdplayJsonAdapter::new()
  let idp : &@identity.RecordIdProvider = @identity.DeterministicRecordIdProvider::new(
    1764312000000L,
  )
  let batch = adapter.import_bytes(@utf8.encode(sample_color_v2()), idp)
  let transformer : &@adapter_api.DanmakuTransformer = @json.DdplayJsonTransformer::new()
  // 默认关闭：绝不写 color_v2
  let out0 = transformer.export_bytes(batch)
  let root0 = @jsonlib.parse(@utf8.decode(out0.clamped_view()))
  guard! root0 is @jsonlib.Json::Object(m0)
  guard! m0.get("comments") is Some(@jsonlib.Json::Array(arr0))
  guard! arr0[0] is @jsonlib.Json::Object(c0)
  assert_true(c0.get("color_v2") is None)
  // 开启（field 6）：回放原串；单色记录无 gradient → 不写
  let cfg = Bytes::from_array([b'\x30', b'\x01'])
  let out1 = transformer.export_bytes_with_config(batch, cfg)
  let root1 = @jsonlib.parse(@utf8.decode(out1.clamped_view()))
  guard! root1 is @jsonlib.Json::Object(m1)
  guard! m1.get("comments") is Some(@jsonlib.Json::Array(arr1))
  guard! arr1[0] is @jsonlib.Json::Object(c1)
  guard! c1.get("color_v2") is Some(@jsonlib.Json::String(v1))
  assert_eq(v1, "16478873,3389695")
  guard! arr1[1] is @jsonlib.Json::Object(c2)
  guard! c2.get("color_v2") is Some(@jsonlib.Json::String(v2))
  assert_eq(v2, "#FF0000, 0x00FF00")
  guard! arr1[2] is @jsonlib.Json::Object(c3)
  assert_true(c3.get("color_v2") is None)
}

///|
test "EXPORT_EMBED_MODE_NONE：根与逐条均不写 dan_any；跨格式渐变导出为 color_v2" {
  let adapter : &@adapter_api.DanmakuAdapter = @json.DdplayJsonAdapter::new()
  let idp : &@identity.RecordIdProvider = @identity.DeterministicRecordIdProvider::new(
    1764312000000L,
  )
  let transformer : &@adapter_api.DanmakuTransformer = @json.DdplayJsonTransformer::new()
  let pure_cfg = Bytes::from_array([b'\x08', b'\x02'])
  // 原生 ddplay 输入：根级 dan_any 省略
  let native = adapter.import_bytes(@utf8.encode(sample_main()), idp)
  let out_native = transformer.export_bytes_with_config(native, pure_cfg)
  let root_n = @jsonlib.parse(@utf8.decode(out_native.clamped_view()))
  guard! root_n is @jsonlib.Json::Object(mn)
  assert_true(mn.get("dan_any") is None)
  guard! mn.get("comments") is Some(@jsonlib.Json::Array(arrn))
  guard! arrn[0] is @jsonlib.Json::Object(cn)
  assert_true(cn.get("dan_any") is None)
  // 无来源外来记录：根级与逐条 dan_any 均省略
  let out_foreign = transformer.export_bytes_with_config(foreign_batch(), pure_cfg)
  let root_f = @jsonlib.parse(@utf8.decode(out_foreign.clamped_view()))
  guard! root_f is @jsonlib.Json::Object(mf)
  assert_true(mf.get("dan_any") is None)
  guard! mf.get("comments") is Some(@jsonlib.Json::Array(arrf))
  guard! arrf[0] is @jsonlib.Json::Object(cf)
  assert_true(cf.get("dan_any") is None)
  // 跨格式渐变 + emit_color_v2：按 stops 序列化为十进制 RGB 串
  let cfg = Bytes::from_array([b'\x08', b'\x02', b'\x30', b'\x01'])
  let out_grad = transformer.export_bytes_with_config(gradient_batch(), cfg)
  let root_g = @jsonlib.parse(@utf8.decode(out_grad.clamped_view()))
  guard! root_g is @jsonlib.Json::Object(mg)
  assert_true(mg.get("dan_any") is None)
  guard! mg.get("comments") is Some(@jsonlib.Json::Array(arrg))
  guard! arrg[0] is @jsonlib.Json::Object(cg)
  assert_true(cg.get("dan_any") is None)
  guard! cg.get("color_v2") is Some(@jsonlib.Json::String(vg))
  assert_eq(vg, "16711680,65280")
}

///|
test "统一契约：原生/恢复/Lossy/Pure/来源顺序无关" {
  let adapter : &@adapter_api.DanmakuAdapter =
    @json.DdplayJsonAdapter::with_episode_id("183980001")
  let transformer : &@adapter_api.DanmakuTransformer =
    @json.DdplayJsonTransformer::new()
  let bytes = @utf8.encode(sample_main())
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
    @json.DdplayJsonTransformer::with_options(
      @adapter_api.ExportEmbedPolicy::Lossy,
    )
  let pure : &@adapter_api.DanmakuTransformer =
    @json.DdplayJsonTransformer::with_options(
      @adapter_api.ExportEmbedPolicy::Pure,
    )
  @contract.assert_lossy_and_pure(
    adapter,
    lossy,
    pure,
    @contract.sample_foreign_bundle(),
  )
  let record = bundle.records[0]
  let native_origin = bundle.origins[0]
  let (restored_origin, _) = @dan_any.build_restored_origin(
    platform=@common.DDPLAY_PLATFORM,
    format="ddplay.json",
    adapter_id=@json.DDPLAY_JSON_ID,
    adapter_version="0.1.0",
    restored=record,
    media_id="183980001",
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
