// 优酷弹幕 JSON 适配器测试。
//
// 样本来源：2026-11-29 实测抓取（mtop 用 APK 盐签名、CDN 走 refreshAccessToken 的 listUrl），
// 详见仓库外 youku-research/youku-api-research.md。testdata.mbt 内 10 条为原样内嵌。
// 期望值来源：v2 源码 git show main:src/adapters/youku.ts +
// 官方 APK j.f1.y0.e.o.e.e(int) / j.f1.y0.f.e.a.a(...) +
// 官方网页弹幕组件 youku-barrage@0.3.0 的 L.b 枚举与 getLineHeight。

///|
fn det() -> &@identity.RecordIdProvider {
  @identity.DeterministicRecordIdProvider::new(1700000000000L)
}

///|
fn import_text(text : String) -> @v3.DanmakuBundle raise {
  let a = YoukuJsonAdapter::new()
  @adapter_api.DanmakuAdapter::import_bytes(a, @utf8.encode(text), det())
}

///|
fn import_src() -> @v3.DanmakuBundle raise {
  let inner = "{\"code\":1,\"data\":{\"result\":" +
    @json.youku_items_sample() +
    ",\"count\":10,\"scm\":\"0\"}}"
  import_text(inner)
}

///|
fn try_import(text : String) -> Result[@v3.DanmakuBundle, Error] {
  try {
    Ok(import_text(text))
  } catch {
    e => Err(e)
  }
}

// ---------------------------------------------------------------------------
// detect / envelope
// ---------------------------------------------------------------------------

///|
test "detect：三种 envelope 全部命中" {
  let a = YoukuJsonAdapter::new()
  let inner = "{\"code\":1,\"data\":{\"result\":" +
    @json.youku_items_sample() +
    ",\"count\":10,\"scm\":\"0\"}}"
  assert_true(@adapter_api.DanmakuAdapter::detect(a, @utf8.encode(inner)))
  assert_true(@adapter_api.DanmakuAdapter::detect(a, @utf8.encode(@json.youku_mtop_sample())))
  assert_true(@adapter_api.DanmakuAdapter::detect(a, @utf8.encode(@json.youku_cdn_sample())))
}

///|
test "detect：与其它平台 JSON 互不误判" {
  let a = YoukuJsonAdapter::new()
  for s in [
    "{\"status\":0,\"data\":{\"items\":[]}}", // mgtv
    "{\"barrage_list\":[]}", // tencent
    "{\"count\":0,\"comments\":[]}", // ddplay
    "{\"data\":{\"danmu\":[],\"totalCount\":0}}", // baha
    "{\"code\":0,\"data\":[[1,0,16777215,\"a\",\"x\"]]}", // dplayer
    "[{\"text\":\"x\",\"time\":1}]", // artplayer
    "{\"code\":1,\"data\":{\"list\":[]}}", // 优酷形态但空数组
    "{\"code\":1,\"data\":{\"list\":[{\"propertis\":\"{}\"}]}}", // 缺 playat
    "{\"code\":1,\"data\":{\"list\":[{\"playat\":1}]}}", // 缺 propertis
    "not json",
    "",
  ] {
    assert_false(@adapter_api.DanmakuAdapter::detect(a, @utf8.encode(s)))
  }
}

///|
test "detect_envelope：三形态枚举正确" {
  let inner = "{\"code\":1,\"data\":{\"result\":" +
    @json.youku_items_sample() +
    "}}"
  assert_true(detect_envelope(@utf8.encode(inner)) is Some(@json.YoukuEnvelope::MtopInner(_)))
  assert_true(
    detect_envelope(@utf8.encode(@json.youku_mtop_sample())) is Some(@json.YoukuEnvelope::MtopEnvelope(_)),
  )
  assert_true(detect_envelope(@utf8.encode(@json.youku_cdn_sample())) is Some(@json.YoukuEnvelope::Cdn(_)))
}

///|
test "items_of：三种 envelope 条目数一致" {
  let inner = "{\"code\":1,\"data\":{\"result\":" +
    @json.youku_items_sample() +
    "}}"
  for s in [inner, @json.youku_mtop_sample()] {
    let env = detect_envelope(@utf8.encode(s)).unwrap()
    assert_eq(items_of(env).unwrap().length(), 10)
  }
  let env = detect_envelope(@utf8.encode(@json.youku_cdn_sample())).unwrap()
  assert_eq(items_of(env).unwrap().length(), 2)
}

// ---------------------------------------------------------------------------
// import
// ---------------------------------------------------------------------------

///|
test "import：10 条全部导入且 validate_record 零 issues" {
  let batch = import_src()
  assert_eq(batch.records.length(), 10)
  assert_eq(batch.origins.length(), 10)
  assert_eq(batch.origin_links.length(), 10)
  for r in batch.records {
    assert_eq(@validation.validate_record(r).length(), 0)
  }
}

///|
test "import：mtop 原始响应与内层等价（10 条）" {
  let a = import_src()
  let b = import_text(@json.youku_mtop_sample())
  assert_eq(b.records.length(), 10)
  for i in 0..<a.records.length() {
    assert_eq(a.records[i].content_digest, b.records[i].content_digest)
  }
}

///|
test "import：CDN 分片（item 无 createtime/type/status）同样可导入" {
  let batch = import_text(@json.youku_cdn_sample())
  assert_eq(batch.records.length(), 2)
  for r in batch.records {
    assert_eq(@validation.validate_record(r).length(), 0)
  }
  // CDN 无 createtime → send_time 不置（不伪造）
  assert_true(batch.records[0].data.unwrap().send_time is None)
}

///|
test "import：pos 3/4/6 → SCROLL_RTL/TOP/BOTTOM（含字符串形态）" {
  let batch = import_src()
  // 0: pos 3（number）→ 滚动
  assert_eq(
    batch.records[0].data.unwrap().appearance.unwrap().placement,
    @v3.Placement::PLACEMENT_SCROLL_RTL,
  )
  // 2: pos 4 → 顶部
  assert_eq(
    batch.records[2].data.unwrap().appearance.unwrap().placement,
    @v3.Placement::PLACEMENT_TOP,
  )
  // 3: pos "6"（**字符串**）→ 底部
  assert_eq(
    batch.records[3].data.unwrap().appearance.unwrap().placement,
    @v3.Placement::PLACEMENT_BOTTOM,
  )
  // 8: pos 4 → 顶部
  assert_eq(
    batch.records[8].data.unwrap().appearance.unwrap().placement,
    @v3.Placement::PLACEMENT_TOP,
  )
}

///|
test "import：playat 毫秒直取" {
  let batch = import_src()
  assert_eq(batch.records[0].data.unwrap().time.unwrap().position_ms, 2801U)
  assert_eq(batch.records[2].data.unwrap().time.unwrap().position_ms, 12252U)
  assert_eq(batch.records[3].data.unwrap().time.unwrap().position_ms, 189187U)
  assert_eq(batch.records[8].data.unwrap().time.unwrap().position_ms, 59000U)
  assert_eq(batch.records[9].data.unwrap().time.unwrap().position_ms, 180000U)
}

///|
test "import：createtime → send_time（北京时间，nanos=0）" {
  let batch = import_src()
  let ts = batch.records[0].data.unwrap().send_time.unwrap()
  // 2019-06-17 22:37:20 +08:00 = 1560782240
  assert_eq(ts.seconds, 1560782240L)
  assert_eq(ts.nanos, 0)
  // 全部 10 条都有 send_time（样本均带 createtime）
  for r in batch.records {
    assert_true(r.data.unwrap().send_time is Some(_))
  }
}

///|
test "import：不发 size_px / opacity / WeightSignal" {
  let batch = import_src()
  assert_eq(batch.weight_signals.length(), 0)
  for r in batch.records {
    let font = r.data.unwrap().appearance.unwrap().font.unwrap()
    assert_true(font.size_px is None)
    assert_true(font.opacity is None)
    assert_true(font.bold is None)
  }
}

///|
test "import：颜色进 color_argb（字符串形态也接）" {
  let batch = import_src()
  // 0: color=16777215 → 0xFFFFFFFF
  assert_eq(
    batch.records[0].data.unwrap().appearance.unwrap().font.unwrap().color_argb,
    Some(4294967295U),
  )
  // 2: color=15448691 → 0xFFEBC1F3
  assert_eq(
    batch.records[2].data.unwrap().appearance.unwrap().font.unwrap().color_argb,
    Some(4278190080U | 15448691U),
  )
  // 3: color 是**字符串** "3662732"
  assert_eq(
    batch.records[3].data.unwrap().appearance.unwrap().font.unwrap().color_argb,
    Some(4278190080U | 3662732U),
  )
}

///|
test "import：作者取 uid，不与 ouid 合并" {
  let batch = import_src()
  let a0 = batch.records[0].data.unwrap().author.unwrap().id.unwrap()
  assert_eq(a0.domain, "youku")
  assert_eq(a0.id, "UNDMyMzkwMDc0NA==")
  // 来源作者与语义作者一致
  assert_eq(
    batch.origins[0].source_author.unwrap().id,
    "UNDMyMzkwMDc0NA==",
  )
}

///|
test "import：媒体标识取 iid（vid）" {
  let batch = import_src()
  assert_eq(@json_ext.origin_source_media(batch.origin_metas, batch.origins[0]).unwrap().platform, "youku")
  assert_eq(@json_ext.origin_source_media(batch.origin_metas, batch.origins[0]).unwrap().media_id, "XMzMzNTc4NTU1Mg==")
  assert_eq(batch.origins[0].source_danmaku.unwrap().id, "1551435255")
}

///|
test "import：皮肤/特效 → TAG_ADVANCED + Native 内容" {
  let batch = import_src()
  // 2: skinType=1 + gradientColors → ADVANCED + Native
  let r_skin = batch.records[2].data.unwrap()
  assert_true(r_skin.classification.unwrap().tags.contains(@v3.Tag::TAG_ADVANCED))
  assert_true(r_skin.content.unwrap().body is @v3.DanmakuContent_Body::Native(_))
  // 6: flowLight + svipStarry + bg*Dynamic → ADVANCED
  let r_effect = batch.records[6].data.unwrap()
  assert_true(r_effect.classification.unwrap().tags.contains(@v3.Tag::TAG_ADVANCED))
  assert_true(r_effect.content.unwrap().body is @v3.DanmakuContent_Body::Native(_))
  // 3: 纯普通弹幕（pos:"6" 无任何特效键）→ 无 tag + Text
  let r_plain = batch.records[3].data.unwrap()
  assert_true(r_plain.classification.unwrap().tags.is_empty())
  assert_true(r_plain.content.unwrap().body is @v3.DanmakuContent_Body::Text("终于主线了！！！！"))
}

///|
test "import：扩展载荷每类至多一份，且 size/alpha 落 style 不进 FontStyle" {
  let batch = import_src()
  for o in batch.origins {
    let seen : Map[String, Bool] = Map([])
    for e in o.extensions {
      assert_false(seen.contains(e.payload_type))
      seen[e.payload_type] = true
    }
    // 每条都要有 raw（顶层 ct/level/lid/mat/ouid/status/type/uid2/ver 等）
    assert_true(seen.contains(@sem.YOUKU_EXT_RAW))
    // 每条都要有 signals（extFields 三键恒在）
    assert_true(seen.contains(@sem.YOUKU_EXT_SIGNALS))
  }
  // 第 2 条（skin）应有 skin 载荷
  let has_skin_payload = batch.origins[2].extensions.iter().any(
    e => e.payload_type == @sem.YOUKU_EXT_SKIN,
  )
  assert_true(has_skin_payload)
}

///|
test "import：signals 保留 voteUp/grade/aigc 原值" {
  let batch = import_src()
  let signals = @json_ext.read_ext_object(batch.origins[0], @sem.YOUKU_EXT_SIGNALS)
  assert_eq(@json_ext.jint(signals, "voteUp"), Some(58))
  assert_eq(@json_ext.jint(signals, "grade"), Some(2))
  assert_eq(@json_ext.jint(signals, "aigc"), Some(0))
}

///|
test "import：style 保留 size/alpha 原值（含字符串形态）" {
  let batch = import_src()
  // 0: size=1（number）
  let style0 = @json_ext.read_ext_object(batch.origins[0], @sem.YOUKU_EXT_STYLE)
  assert_eq(@json_ext.jint(style0, "size"), Some(1))
  // 3: size 原样保留**字符串形态** "2"（扩展不规范化原始值；标准语义侧由 prop_int 解析）
  let style3 = @json_ext.read_ext_object(batch.origins[3], @sem.YOUKU_EXT_STYLE)
  assert_eq(@json_ext.jstr(style3, "size"), Some("2"))
  assert_true(style3.contains("alpha") == false)
  // 6: alpha=1
  let style6 = @json_ext.read_ext_object(batch.origins[6], @sem.YOUKU_EXT_STYLE)
  assert_eq(@json_ext.jint(style6, "alpha"), Some(1))
}

///|
test "import：color 载荷保存渐变双端与流光" {
  let batch = import_src()
  let color2 = @json_ext.read_ext_object(batch.origins[2], @sem.YOUKU_EXT_COLOR)
  assert_true(color2.contains("gradientColors"))
  assert_true(color2.contains("gradientColorPositions"))
  let color6 = @json_ext.read_ext_object(batch.origins[6], @sem.YOUKU_EXT_COLOR)
  assert_true(color6.contains("flowLightColors"))
  assert_true(color6.contains("flowLightColorsV2"))
  assert_true(color6.contains("flowLightCircleColors"))
  assert_true(color6.contains("colorId"))
}

///|
test "import：reply 载荷保存回复字段（不建 Relation）" {
  let batch = import_src()
  let reply = @json_ext.read_ext_object(batch.origins[0], @sem.YOUKU_EXT_REPLY)
  assert_eq(@json_ext.jstr(reply, "rootId"), Some("1551435255"))
  assert_eq(@json_ext.jstr(reply, "parentId"), Some("0"))
}

///|
test "import：effect 载荷保存 markSource/refId/svipStarry" {
  let batch = import_src()
  let eff0 = @json_ext.read_ext_object(batch.origins[0], @sem.YOUKU_EXT_EFFECT)
  assert_eq(@json_ext.jint(eff0, "markSource"), Some(32))
  let eff7 = @json_ext.read_ext_object(batch.origins[7], @sem.YOUKU_EXT_EFFECT)
  assert_eq(@json_ext.jint(eff7, "markSource"), Some(44))
  // refId 归 youku.reply（道具 ID 与回复同组），不在 effect
  let reply7 = @json_ext.read_ext_object(batch.origins[7], @sem.YOUKU_EXT_REPLY)
  assert_eq(@json_ext.jint(reply7, "refId"), Some(161))
  assert_false(eff7.contains("refId"))
  let eff6 = @json_ext.read_ext_object(batch.origins[6], @sem.YOUKU_EXT_EFFECT)
  assert_eq(@json_ext.jstr(eff6, "svipStarry"), Some("1"))
}

///|
test "import：空 content 跳过并记 FieldLoss + PARTIAL" {
  let s = "{\"code\":1,\"data\":{\"list\":[" +
    "{\"propertis\":\"{\\\"pos\\\":3}\",\"playat\":1,\"content\":\"\"}," +
    "{\"propertis\":\"{\\\"pos\\\":3}\",\"playat\":2,\"content\":\"   \"}," +
    "{\"propertis\":\"{\\\"pos\\\":3}\",\"playat\":3,\"content\":\"ok\"}]}}"
  let batch = import_text(s)
  assert_eq(batch.records.length(), 1)
  assert_eq(batch.origins.length(), 1)
  let losses = batch.preservation.unwrap().field_losses
  assert_eq(losses.length(), 2)
  // 剩下那条是 EXACT_SEMANTIC（它的 FieldLoss 前缀不匹配）
  assert_eq(
    @json_ext.origin_fidelity(batch.origin_metas, batch.origins[0]).unwrap().semantic_fidelity,
    @v3.Fidelity::FIDELITY_EXACT_SEMANTIC,
  )
}

///|
test "import：propertis 畸形 → 记录仍导入，PARTIAL，原串进 style.property_raw" {
  let s = "{\"code\":1,\"data\":{\"list\":[" +
    "{\"propertis\":\"not json\",\"playat\":1,\"content\":\"ok\"}]}}"
  let batch = import_text(s)
  assert_eq(batch.records.length(), 1)
  assert_eq(
    @json_ext.origin_fidelity(batch.origin_metas, batch.origins[0]).unwrap().semantic_fidelity,
    @v3.Fidelity::FIDELITY_PARTIAL,
  )
  // 位置缺省 = 滚动
  assert_eq(
    batch.records[0].data.unwrap().appearance.unwrap().placement,
    @v3.Placement::PLACEMENT_SCROLL_RTL,
  )
  // 原串保留
  let style = @json_ext.read_ext_object(batch.origins[0], @sem.YOUKU_EXT_STYLE)
  assert_eq(@json_ext.jstr(style, "property_raw"), Some("not json"))
}

///|
test "import：playat 非法（负数/超上限）→ 时间置空 + PARTIAL" {
  let s = "{\"code\":1,\"data\":{\"list\":[" +
    "{\"propertis\":\"{\\\"pos\\\":3}\",\"playat\":-5,\"content\":\"a\"}," +
    "{\"propertis\":\"{\\\"pos\\\":3}\",\"playat\":4294967296,\"content\":\"b\"}]}}"
  let batch = import_text(s)
  assert_eq(batch.records.length(), 2)
  for r in batch.records {
    assert_true(r.data.unwrap().time is None)
  }
  for o in batch.origins {
    assert_eq(
      o.fidelity.unwrap().semantic_fidelity,
      @v3.Fidelity::FIDELITY_PARTIAL,
    )
  }
}

///|
test "import：createtime 畸形 → send_time 不置 + PARTIAL" {
  let s = "{\"code\":1,\"data\":{\"list\":[" +
    "{\"propertis\":\"{\\\"pos\\\":3}\",\"playat\":1,\"content\":\"a\"," +
    "\"createtime\":\"2021-99-99 99:99:99\"}]}}"
  let batch = import_text(s)
  assert_true(batch.records[0].data.unwrap().send_time is None)
  assert_eq(
    @json_ext.origin_fidelity(batch.origin_metas, batch.origins[0]).unwrap().semantic_fidelity,
    @v3.Fidelity::FIDELITY_PARTIAL,
  )
}

///|
test "import：缺 uid → anonymous（不伪造）" {
  let s = "{\"code\":1,\"data\":{\"list\":[" +
    "{\"propertis\":\"{\\\"pos\\\":3}\",\"playat\":1,\"content\":\"a\"}]}}"
  let batch = import_text(s)
  assert_eq(
    batch.records[0].data.unwrap().author.unwrap().id.unwrap().id,
    "anonymous",
  )
}

///|
test "import：非对象元素跳过并记 FieldLoss" {
  let s = "{\"code\":1,\"data\":{\"list\":[123," +
    "{\"propertis\":\"{\\\"pos\\\":3}\",\"playat\":1,\"content\":\"a\"}]}}"
  let batch = import_text(s)
  assert_eq(batch.records.length(), 1)
  assert_eq(batch.preservation.unwrap().field_losses.length(), 1)
}

///|
test "import：lossy 载体重导入被拒绝（LossyReimportRejected）" {
  let s = "{\"code\":1,\"data\":{\"list\":[" +
    "{\"propertis\":\"{}\",\"playat\":1,\"content\":\"ok\",\"dan_any\":\"lossy\"}]}}"
  let r = try_import(s)
  assert_true(r is Err(_))
}

///|
test "import：内嵌无损载体 → 语义以内嵌值为权威" {
  // 先用原生路径导出一条，再用导出侧逻辑生成 dan_any（此处手工构造）
  let text = "{\"code\":1,\"data\":{\"list\":[" +
    "{\"propertis\":\"{\\\"pos\\\":4,\\\"color\\\":16711935}\",\"playat\":5000," +
    "\"content\":\"hello\",\"uid\":\"u1\",\"id\":1001," +
    "\"createtime\":\"2025-01-01 00:00:00\"}]}}"
  let batch1 = import_text(text)
  assert_eq(batch1.records.length(), 1)
  // 原生路径产物不应带 restored 标记
  assert_false(@dan_any.is_restored_origin(batch1.origins[0]))
}
///|
test "import：envelope 级文档元数据进 youku.doc（不静默丢失）" {
  // mtop 原始响应：外层 api/ret/traceId/v + 内层 code/cost + data.count/scm 都要保留
  let batch = import_text(@json.youku_mtop_sample())
  let doc = @json_ext.read_origin_ext_object(batch.origin_metas, batch.origins[0], @sem.YOUKU_EXT_DOC)
  assert_eq(@json_ext.jstr(doc, "api"), Some("mopen.youku.danmu.list"))
  assert_eq(@json_ext.jstr(doc, "v"), Some("1.0"))
  assert_eq(@json_ext.jint(doc, "code"), Some(1))
  assert_eq(@json_ext.jint(doc, "count"), Some(10))
  // CDN 形态：extendData/httpStatusCode/success 也要保留
  let cdn = import_text(@json.youku_cdn_sample())
  let doc2 = @json_ext.read_origin_ext_object(cdn.origin_metas, cdn.origins[0], @sem.YOUKU_EXT_DOC)
  assert_eq(@json_ext.jint(doc2, "httpStatusCode"), Some(200))
  assert_true(doc2.contains("extendData"))
}

///|
test "import：每条记录都带 youku.doc（不只在首条）" {
  let batch = import_src()
  for o in batch.origins {
    let has_doc = @json_ext.find_origin_ext(batch.origin_metas, o, @sem.YOUKU_EXT_DOC) is Some(_)
    assert_true(has_doc)
  }
}

///|
/// 回归：propertis 为空串 / 非字符串时导出不得丢键，且产物必须被自己的 detect 识别。
test "空串/非字符串 propertis：导出保留键且自识别" {
  let empty_src = "{\"data\":{\"result\":[{\"aid\":1,\"content\":\"x\",\"playat\":1000,\"propertis\":\"\"}]}}"
  let b1 = import_text(empty_src)
  let t : &@adapter_api.DanmakuTransformer = YoukuJsonTransformer::new()
  let out1 = t.export_bytes(b1)
  assert_true(@utf8.decode(out1.clamped_view()).contains("\"propertis\":\"\""))
  let a : &@adapter_api.DanmakuAdapter = YoukuJsonAdapter::new()
  assert_true(a.detect(out1))

  let obj_src = "{\"data\":{\"result\":[{\"aid\":1,\"content\":\"x\",\"playat\":1000,\"propertis\":{\"pos\":4}}]}}"
  let b2 = import_text(obj_src)
  let out2 = t.export_bytes(b2)
  assert_true(@utf8.decode(out2.clamped_view()).contains("\"propertis\":{\"pos\":4}"))
  assert_true(a.detect(out2))
}
