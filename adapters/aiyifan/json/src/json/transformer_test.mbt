// 爱壹帆 / 酷播弹幕 JSON 导出 Transformer 测试。
//
// 覆盖：Web 形态导出、字段回放、幂等（二次导出字节相同）、往返 digest、
// 反向载体（原生/跨格式/内嵌还原/有损）、缺失键不合成。

///|
fn tx_det() -> &@identity.RecordIdProvider {
  @identity.DeterministicRecordIdProvider::new(1700000000000L)
}

///|
fn tx_ad() -> AiyifanJsonAdapter {
  AiyifanJsonAdapter::new()
}

///|
fn tx_import_text(text : String) -> @v3.DanmakuBundle raise {
  @adapter_api.DanmakuAdapter::import_bytes(tx_ad(), @utf8.encode(text), tx_det())
}

///|
fn tx_import_web() -> @v3.DanmakuBundle raise {
  tx_import_text(@json.aiyifan_web_sample())
}

///|
fn export_batch(batch : @v3.DanmakuBundle) -> String raise {
  let t = AiyifanJsonTransformer::new()
  @utf8.decode(@adapter_api.DanmakuTransformer::export_bytes(t, batch).clamped_view())
}

///|
fn parse(s : String) -> Map[String, @jsonlib.Json] raise {
  match @jsonlib.parse(s) {
    @jsonlib.Json::Object(m) => m
    _ => raise Failure("root is not an object")
  }
}

///|
fn info_of(root : Map[String, @jsonlib.Json]) -> Array[@jsonlib.Json] raise {
  let data = match root.get("data") {
    Some(@jsonlib.Json::Object(d)) => d
    _ => raise Failure("no data")
  }
  match data.get("info") {
    Some(@jsonlib.Json::Array(a)) => a
    _ => raise Failure("no info")
  }
}

///|
fn item_obj(j : @jsonlib.Json) -> Map[String, @jsonlib.Json] raise {
  match j {
    @jsonlib.Json::Object(m) => m
    _ => raise Failure("item is not object")
  }
}

// ---------------------------------------------------------------------------
// 输出形态
// ---------------------------------------------------------------------------

///|
test "导出：Web 形态 envelope（ret / data.code / data.msg / data.info / msg）" {
  let s = export_batch(tx_import_web())
  let root = parse(s)
  assert_true(root.contains("ret"))
  assert_true(root.contains("msg"))
  assert_true(root.contains("data"))
  let data = match root.get("data") {
    Some(@jsonlib.Json::Object(d)) => d
    _ => abort("no data")
  }
  assert_true(data.contains("code"))
  assert_true(data.contains("msg"))
  assert_true(data.contains("info"))
  // ret=200、data.code=0（官方成功态）
  match root.get("ret") {
    Some(@jsonlib.Json::Number(n, ..)) => assert_eq(n.to_int(), 200)
    _ => fail("ret 应为数字")
  }
  match data.get("code") {
    Some(@jsonlib.Json::Number(n, ..)) => assert_eq(n.to_int(), 0)
    _ => fail("data.code 应为数字")
  }
}

///|
test "导出：根级 dan_any 是结构化对象（不是字符串）" {
  let s = export_batch(tx_import_web())
  let root = parse(s)
  match root.get("dan_any") {
    Some(@jsonlib.Json::Object(_)) => ()
    Some(_) => fail("根级 dan_any 应为对象")
    None => fail("根级 dan_any 应存在")
  }
}

///|
test "导出：10 条全在 info 数组里" {
  let s = export_batch(tx_import_web())
  let items = info_of(parse(s))
  assert_eq(items.length(), 10)
}

// ---------------------------------------------------------------------------
// 字段回放
// ---------------------------------------------------------------------------

///|
test "导出：second 是浮点、毫秒精度保留" {
  let items = info_of(parse(export_batch(tx_import_web())))
  let i0 = item_obj(items[0])
  match i0.get("second") {
    Some(@jsonlib.Json::Number(v, ..)) => assert_eq(v, 1099.643)
    _ => fail("second 应为数字")
  }
  let i1 = item_obj(items[1])
  match i1.get("second") {
    Some(@jsonlib.Json::Number(v, ..)) => assert_eq(v, 2618.371)
    _ => fail("second 应为数字")
  }
}

///|
test "导出：position 回写（TOP→1 / SCROLL_RTL→0）" {
  let items = info_of(parse(export_batch(tx_import_web())))
  for i in 0..<5 {
    let o = item_obj(items[i])
    match o.get("position") {
      Some(@jsonlib.Json::Number(v, ..)) => assert_eq(v.to_int(), 1)
      _ => fail("position 应为数字")
    }
  }
  for i in 5..<10 {
    let o = item_obj(items[i])
    match o.get("position") {
      Some(@jsonlib.Json::Number(v, ..)) => assert_eq(v.to_int(), 0)
      _ => fail("position 应为数字")
    }
  }
}

///|
test "导出：color 优先回放原串（保留 8 位形态与大小写）" {
  let items = info_of(parse(export_batch(tx_import_web())))
  // 第 5 条源侧是 #ff00bacf（8 位、alpha=FF）—— 若只靠 color_argb 会变成 #00bacf
  let i5 = item_obj(items[5])
  assert_eq(@json_ext.jstr(i5, "color"), Some("#ff00bacf"))
  // 第 9 条 #ffffffff 同理（否则降级成 #ffffff）
  let i9 = item_obj(items[9])
  assert_eq(@json_ext.jstr(i9, "color"), Some("#ffffffff"))
  // 第 0 条 #ffffff
  let i0 = item_obj(items[0])
  assert_eq(@json_ext.jstr(i0, "color"), Some("#ffffff"))
}

///|
test "导出：源侧 color 为空串 → 原样回放空串（不合成白色、不丢键）" {
  let items = info_of(parse(export_batch(tx_import_web())))
  // 第 7、8 条源侧 color=""（实测 57/2986 条）
  let i7 = item_obj(items[7])
  assert_eq(@json_ext.jstr(i7, "color"), Some(""))
  let i8 = item_obj(items[8])
  assert_eq(@json_ext.jstr(i8, "color"), Some(""))
}

///|
test "导出：addTime 原串回放（不参与时间计算）" {
  let items = info_of(parse(export_batch(tx_import_web())))
  let i0 = item_obj(items[0])
  assert_eq(@json_ext.jstr(i0, "addTime"), Some("2023-06-25T11:34:00"))
}

///|
test "导出：font 原串回放（空串照原样）" {
  let items = info_of(parse(export_batch(tx_import_web())))
  let i0 = item_obj(items[0])
  assert_eq(@json_ext.jstr(i0, "font"), Some(""))
}

///|
test "导出：guid 取自 source_danmaku.id" {
  let items = info_of(parse(export_batch(tx_import_web())))
  let i0 = item_obj(items[0])
  assert_eq(
    @json_ext.jstr(i0, "guid"),
    Some("95b35e1f-5a4e-4af5-96a3-4be13b9e86a5"),
  )
}

///|
test "导出：contxt 回写正文" {
  let items = info_of(parse(export_batch(tx_import_web())))
  let i0 = item_obj(items[0])
  assert_eq(@json_ext.jstr(i0, "contxt"), Some("坐在车里违法吗"))
}

///|
test "导出：uid 回写为数字（原字段是 int）" {
  let items = info_of(parse(export_batch(tx_import_web())))
  let i0 = item_obj(items[0])
  match i0.get("uid") {
    Some(@jsonlib.Json::Number(v, ..)) => assert_eq(v.to_int(), 128766027)
    _ => fail("uid 应为数字")
  }
}

///|
test "导出：作者展示字段从 aiyifan.author 回放" {
  let items = info_of(parse(export_batch(tx_import_web())))
  let i0 = item_obj(items[0])
  assert_eq(@json_ext.jstr(i0, "nickName"), Some("lawrence"))
  assert_eq(@json_ext.jstr(i0, "country"), Some("美国"))
  assert_true(i0.contains("avatar"))
  assert_true(i0.contains("userKey"))
  match i0.get("prefix") {
    Some(@jsonlib.Json::Number(v, ..)) => assert_eq(v.to_int(), 0)
    _ => fail("prefix 应为数字")
  }
}

///|
test "导出：good/gid 从 aiyifan.signals 回放" {
  let items = info_of(parse(export_batch(tx_import_web())))
  let i1 = item_obj(items[1])
  match i1.get("good") {
    Some(@jsonlib.Json::Number(v, ..)) => assert_eq(v.to_int(), 2)
    _ => fail("good 应为数字")
  }
  let i2 = item_obj(items[2])
  match i2.get("gid") {
    Some(@jsonlib.Json::Number(v, ..)) => assert_eq(v.to_int(), 3)
    _ => fail("gid 应为数字")
  }
}

///|
test "导出：lid/vid/cid/id 从 aiyifan.media 回放" {
  let items = info_of(parse(export_batch(tx_import_web())))
  let i0 = item_obj(items[0])
  match i0.get("lid") {
    Some(@jsonlib.Json::Number(v, ..)) => assert_eq(v.to_int(), 35448)
    _ => fail("lid 应为数字")
  }
  match i0.get("vid") {
    Some(@jsonlib.Json::Number(v, ..)) => assert_eq(v.to_int(), 877903)
    _ => fail("vid 应为数字")
  }
  match i0.get("cid") {
    Some(@jsonlib.Json::Number(v, ..)) => assert_eq(v.to_int(), 1)
    _ => fail("cid 应为数字")
  }
}

///|
test "导出：raw 未建模字段回放（isLike/isDeleted/reportCount/processContext/isOfficalUP）" {
  let items = info_of(parse(export_batch(tx_import_web())))
  let i0 = item_obj(items[0])
  assert_true(i0.contains("isLike"))
  assert_true(i0.contains("isDeleted"))
  assert_true(i0.contains("reportCount"))
  assert_true(i0.contains("processContext"))
  assert_true(i0.contains("isOfficalUP"))
}

// ---------------------------------------------------------------------------
// 幂等与往返
// ---------------------------------------------------------------------------

///|
test "幂等：二次导出字节完全相同" {
  let b1 = tx_import_web()
  let s1 = export_batch(b1)
  let b2 = tx_import_text(s1)
  let s2 = export_batch(b2)
  assert_eq(s1, s2)
}

///|
test "幂等：三次导出仍然稳定" {
  let s1 = export_batch(tx_import_web())
  let s2 = export_batch(tx_import_text(s1))
  let s3 = export_batch(tx_import_text(s2))
  assert_eq(s1, s2)
  assert_eq(s2, s3)
}

///|
test "往返：content_digest 10/10 一致" {
  let b1 = tx_import_web()
  let s1 = export_batch(b1)
  let b2 = tx_import_text(s1)
  assert_eq(b1.records.length(), b2.records.length())
  for i in 0..<b1.records.length() {
    let d1 = match b1.records[i].content_digest {
      Some(d) => d
      None => abort("digest missing")
    }
    let d2 = match b2.records[i].content_digest {
      Some(d) => d
      None => abort("digest missing")
    }
    assert_eq(d1.value, d2.value)
  }
}

///|
test "往返：position_ms 逐条一致（毫秒精度不丢）" {
  let b1 = tx_import_web()
  let b2 = tx_import_text(export_batch(b1))
  for i in 0..<b1.records.length() {
    let t1 = match b1.records[i].data {
      Some(d) =>
        match d.time {
          Some(t) => t.position_ms
          None => 0xFFFFFFFFU
        }
      None => 0xFFFFFFFFU
    }
    let t2 = match b2.records[i].data {
      Some(d) =>
        match d.time {
          Some(t) => t.position_ms
          None => 0xFFFFFFFFU
        }
      None => 0xFFFFFFFFU
    }
    assert_eq(t1, t2)
  }
}

///|
test "往返：color_argb 逐条一致（含空串不置）" {
  let b1 = tx_import_web()
  let b2 = tx_import_text(export_batch(b1))
  for i in 0..<b1.records.length() {
    let c1 = match b1.records[i].data {
      Some(d) =>
        match d.appearance {
          Some(a) =>
            match a.font {
              Some(f) => f.color_argb
              None => None
            }
          None => None
        }
      None => None
    }
    let c2 = match b2.records[i].data {
      Some(d) =>
        match d.appearance {
          Some(a) =>
            match a.font {
              Some(f) => f.color_argb
              None => None
            }
          None => None
        }
      None => None
    }
    assert_eq(c1, c2)
  }
}

///|
test "往返：placement 逐条一致" {
  let b1 = tx_import_web()
  let b2 = tx_import_text(export_batch(b1))
  for i in 0..<b1.records.length() {
    let p1 = match b1.records[i].data {
      Some(d) =>
        match d.appearance {
          Some(a) => a.placement
          None => @v3.Placement::PLACEMENT_UNSPECIFIED
        }
      None => @v3.Placement::PLACEMENT_UNSPECIFIED
    }
    let p2 = match b2.records[i].data {
      Some(d) =>
        match d.appearance {
          Some(a) => a.placement
          None => @v3.Placement::PLACEMENT_UNSPECIFIED
        }
      None => @v3.Placement::PLACEMENT_UNSPECIFIED
    }
    assert_eq(p1, p2)
  }
}

// ---------------------------------------------------------------------------
// 反向载体
// ---------------------------------------------------------------------------

///|
test "载体：原生 aiyifan 来源不写 dan_any（直接还原）" {
  let items = info_of(parse(export_batch(tx_import_web())))
  for it in items {
    let o = item_obj(it)
    assert_true(o.get("dan_any") is None)
  }
}

///|
test "载体：跨格式来源（bili）写内嵌 dan_any" {
  // 构造一条 bili 来源的记录：平台不是 aiyifan
  let b = tx_import_web()
  let rec = b.records[0]
  let other_origin : @v3.OriginRecord = {
    id: "other-origin",
    meta_index: 0U,
    source_danmaku: Some({ domain: "bili", id: "d1" }),
    source_author: Some({ domain: "bili", id: "a1" }),
    fidelity: None,
    imported_at_ms: None,
    extensions: [],
    platform_id: "d1",
  }
  let cross : @v3.DanmakuBundle = {
    records: [rec],
    origins: [other_origin],
    origin_links: [
      {
        record_id: rec.id,
        origins: [
          { origin_id: "other-origin", locator: None, raw: None },
        ],
      },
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
      format: "bilibili.xml",
      source_media: None,
      adapter_id: "bili",
      adapter_version: "0.1.0",
      default_fidelity: None,
      extensions: [],
    }],
  }
  let items = info_of(parse(export_batch(cross)))
  let o = item_obj(items[0])
  match o.get("dan_any") {
    Some(@jsonlib.Json::String(s)) =>
      // 必须是 hex（内嵌 DanmakuRecord），不能是 "lossy"
      assert_true(s != "lossy")
    _ => fail("跨格式来源应写 dan_any 载体")
  }
}

///|
test "载体：跨格式来源重导入后语义完整还原" {
  let b = tx_import_web()
  let rec = b.records[0]
  let other_origin : @v3.OriginRecord = {
    id: "other-origin",
    meta_index: 0U,
    source_danmaku: None,
    source_author: None,
    fidelity: None,
    imported_at_ms: None,
    extensions: [],
    platform_id: "",
  }
  let cross : @v3.DanmakuBundle = {
    records: [rec],
    origins: [other_origin],
    origin_links: [
      { record_id: rec.id, origins: [{ origin_id: "other-origin", locator: None, raw: None }] },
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
      format: "bilibili.xml",
      source_media: None,
      adapter_id: "bili",
      adapter_version: "0.1.0",
      default_fidelity: None,
      extensions: [],
    }],
  }
  let s = export_batch(cross)
  let back = tx_import_text(s)
  assert_eq(back.records.length(), 1)
  // 内嵌记录是权威：digest 必须一致
  let d1 = match rec.content_digest {
    Some(d) => d
    None => abort("digest missing")
  }
  let d2 = match back.records[0].content_digest {
    Some(d) => d
    None => abort("digest missing")
  }
  assert_eq(d1.value, d2.value)
}

///|
test "载体：Lossy 模式写 lossy 标记" {
  let b = tx_import_web()
  // 把来源改成非 aiyifan，迫使走载体
  let other_origin : @v3.OriginRecord = {
    id: "other-origin",
    meta_index: 0U,
    source_danmaku: None,
    source_author: None,
    fidelity: None,
    imported_at_ms: None,
    extensions: [],
    platform_id: "",
  }
  let cross : @v3.DanmakuBundle = {
    records: [b.records[0]],
    origins: [other_origin],
    origin_links: [
      { record_id: b.records[0].id, origins: [{ origin_id: "other-origin", locator: None, raw: None }] },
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
      format: "bilibili.xml",
      source_media: None,
      adapter_id: "bili",
      adapter_version: "0.1.0",
      default_fidelity: None,
      extensions: [],
    }],
  }
  let t = AiyifanJsonTransformer::with_options(@adapter_api.ExportEmbedPolicy::Lossy)
  let s = @utf8.decode(
    @adapter_api.DanmakuTransformer::export_bytes(t, cross).clamped_view(),
  )
  let items = info_of(parse(s))
  let o = item_obj(items[0])
  assert_eq(@json_ext.jstr(o, "dan_any"), Some("lossy"))
}

///|
test "载体：lossy 产物重导入抛 LossyReimportRejected" {
  let s = "{\"data\":{\"info\":[{\"guid\":\"g\",\"contxt\":\"x\",\"second\":1,\"position\":0,\"uid\":1,\"dan_any\":\"lossy\"}]}}"
  let r = try {
    Ok(tx_import_text(s))
  } catch {
    e => Err(e)
  }
  match r {
    Ok(_) => fail("应拒绝 lossy 产物")
    Err(_) => ()
  }
}

///|
test "载体：畸形 dan_any（非字符串）抛 MalformedInput" {
  let s = "{\"data\":{\"info\":[{\"guid\":\"g\",\"contxt\":\"x\",\"second\":1,\"position\":0,\"uid\":1,\"dan_any\":123}]}}"
  let r = try {
    Ok(tx_import_text(s))
  } catch {
    e => Err(e)
  }
  match r {
    Ok(_) => fail("应拒绝畸形载体")
    Err(_) => ()
  }
}

// ---------------------------------------------------------------------------
// 格式边界
// ---------------------------------------------------------------------------

///|
test "边界：SCROLL_LTR 折叠为 position=0（爱壹帆无逆向滚动）" {
  let b = tx_import_web()
  // 手工把第 0 条改成 LTR
  let rec_id = b.records[0].id
  let new_records : Array[@v3.DanmakuRecord] = []
  for r in b.records {
    if r.id == rec_id {
      let d = match r.data {
        Some(d) => d
        None => abort("no data")
      }
      let app = match d.appearance {
        Some(a) => a
        None => abort("no appearance")
      }
      let d2 : @v3.Danmaku = {
        time: d.time,
        author: d.author,
        classification: d.classification,
        appearance: Some({ placement: @v3.Placement::PLACEMENT_SCROLL_LTR, font: app.font }),
        content: d.content,
        send_time: d.send_time,
      }
      new_records.push({
        id: r.id,
        data: Some(d2),
        content_digest: Some(@digest.semantic_digest(d2)),
      })
    } else {
      new_records.push(r)
    }
  }
  let batch : @v3.DanmakuBundle = {
    records: new_records,
    origins: b.origins,
    origin_links: b.origin_links,
    attachments: b.attachments,
    preservation: b.preservation,
    weight_signals: b.weight_signals,
    relations: [],
    merge_groups: [],
    header: None,
    dedupe_report: None,
    origin_metas: [],
  }
  let items = info_of(parse(export_batch(batch)))
  let o = item_obj(items[0])
  match o.get("position") {
    Some(@jsonlib.Json::Number(v, ..)) => assert_eq(v.to_int(), 0)
    _ => fail("position 应为数字")
  }
}

///|
test "边界：time 缺失时不写 second（不伪造 0）" {
  let b = tx_import_web()
  let rec_id = b.records[0].id
  let new_records : Array[@v3.DanmakuRecord] = []
  for r in b.records {
    if r.id == rec_id {
      let d = match r.data {
        Some(d) => d
        None => abort("no data")
      }
      let d2 : @v3.Danmaku = {
        time: None,
        author: d.author,
        classification: d.classification,
        appearance: d.appearance,
        content: d.content,
        send_time: d.send_time,
      }
      new_records.push({
        id: r.id,
        data: Some(d2),
        content_digest: Some(@digest.semantic_digest(d2)),
      })
    } else {
      new_records.push(r)
    }
  }
  let batch : @v3.DanmakuBundle = {
    records: new_records,
    origins: b.origins,
    origin_links: b.origin_links,
    attachments: b.attachments,
    preservation: b.preservation,
    weight_signals: b.weight_signals,
    relations: [],
    merge_groups: [],
    header: None,
    dedupe_report: None,
    origin_metas: [],
  }
  let items = info_of(parse(export_batch(batch)))
  let o = item_obj(items[0])
  // time 缺失 → 不写 second（写成 0 会把"非法值"变成"真实的 0 秒"）
  assert_true(o.get("second") is None)
}

///|
test "边界：transformer info" {
  let t = AiyifanJsonTransformer::new()
  let i = @adapter_api.DanmakuTransformer::info(t)
  assert_eq(i.id, "dan_any.transformer.aiyifan-json")
  assert_eq(i.format_string(), "aiyifan.json")
  assert_eq(i.version, "0.1.0")
}

// ---------------------------------------------------------------------------
// App 通道
// ---------------------------------------------------------------------------

///|
test "App 通道：导出为 Web 形态，源侧缺失字段不合成" {
  let b = tx_import_text(@json.aiyifan_app_sample())
  let items = info_of(parse(export_batch(b)))
  assert_eq(items.length(), 10)
  let i0 = item_obj(items[0])
  // App 源没有 addTime → 导出不写（不合成）
  assert_true(i0.get("addTime") is None)
  // App 源没有 lid/vid/cid/id 且适配器未配置 media_id → 不写（不伪造）
  assert_true(i0.get("lid") is None)
  assert_true(i0.get("vid") is None)
  // App 源 second 是整型 → 导出为 x.0
  match i0.get("second") {
    Some(@jsonlib.Json::Number(v, ..)) => assert_eq(v, 1099.0)
    _ => fail("second 应为数字")
  }
}

///|
test "App 通道：配置 media_id 后按 {lid}_{vid} 拆分回填" {
  let s = "{\"data\":{\"list\":[{\"guid\":\"g\",\"contxt\":\"x\",\"second\":1,\"position\":0,\"uid\":5}]}}"
  let a = AiyifanJsonAdapter::with_media_id("35448_877903")
  let b = @adapter_api.DanmakuAdapter::import_bytes(a, @utf8.encode(s), tx_det())
  let items = info_of(parse(export_batch(b)))
  let i0 = item_obj(items[0])
  match i0.get("lid") {
    Some(@jsonlib.Json::Number(v, ..)) => assert_eq(v.to_int(), 35448)
    _ => fail("lid 应从 source_media 拆分回填")
  }
  match i0.get("vid") {
    Some(@jsonlib.Json::Number(v, ..)) => assert_eq(v.to_int(), 877903)
    _ => fail("vid 应从 source_media 拆分回填")
  }
}

///|
test "App 通道：往返 digest 一致" {
  let b1 = tx_import_text(@json.aiyifan_app_sample())
  let b2 = tx_import_text(export_batch(b1))
  for i in 0..<b1.records.length() {
    let d1 = b1.records[i].content_digest.unwrap()
    let d2 = b2.records[i].content_digest.unwrap()
    assert_eq(d1.value, d2.value)
  }
}

// ---------------------------------------------------------------------------
// 回归：导出产物必须能被自己的 detect 认出来（2026-11-29，review 抓到）
// ---------------------------------------------------------------------------

///|
test "回归：跨格式记录缺 time/appearance 时导出产物仍可被识别并导入" {
  // bili 高级弹幕这类记录没有 time/appearance；transformer 按"不伪造"不写
  // second/position。若 detect 把这两个键纳入签名，适配器就无法识别自己的产物。
  let b = tx_import_web()
  let rec = b.records[0]
  let d = rec.data.unwrap()
  let d2 : @v3.Danmaku = {
    time: None,
    author: d.author,
    classification: d.classification,
    appearance: None,
    content: d.content,
    send_time: d.send_time,
  }
  let r2 : @v3.DanmakuRecord = {
    id: rec.id,
    data: Some(d2),
    content_digest: Some(@digest.semantic_digest(d2)),
  }
  let other : @v3.OriginRecord = {
    id: "o",
    meta_index: 0U,
    source_danmaku: None,
    source_author: None,
    fidelity: None,
    imported_at_ms: None,
    extensions: [],
    platform_id: "",
  }
  let batch : @v3.DanmakuBundle = {
    records: [r2],
    origins: [other],
    origin_links: [
      { record_id: rec.id, origins: [{ origin_id: "o", locator: None, raw: None }] },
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
      format: "bilibili.xml",
      source_media: None,
      adapter_id: "bili",
      adapter_version: "0.1.0",
      default_fidelity: None,
      extensions: [],
    }],
  }
  let out = export_batch(batch)
  let a = AiyifanJsonAdapter::new()
  assert_true(@adapter_api.DanmakuAdapter::detect(a, @utf8.encode(out)))
  // 而且真的能导回来（走 dan_any 载体无损还原）
  let back = @adapter_api.DanmakuAdapter::import_bytes(
    a,
    @utf8.encode(out),
    tx_det(),
  )
  assert_eq(back.records.length(), 1)
  assert_eq(
    back.records[0].content_digest.unwrap().value,
    r2.content_digest.unwrap().value,
  )
}

///|
test "回归：全 anonymous（uid=0）的导出产物可被识别" {
  let s = "{\"data\":{\"info\":[{\"guid\":\"g\",\"contxt\":\"x\",\"second\":1,\"position\":0,\"uid\":0}]}}"
  let b = tx_import_text(s)
  let out = export_batch(b)
  let a = AiyifanJsonAdapter::new()
  assert_true(@adapter_api.DanmakuAdapter::detect(a, @utf8.encode(out)))
}
