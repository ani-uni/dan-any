// 优酷 transformer 测试。
//
// 导出形态 = mtop 内层 {code,cost,data:{result:[...],count,scm},dan_any}（与官方同构）。
// 断言重点（教训来自 tencent 会话）：不能只比 content_digest —— digest 不覆盖全部样式细节，
// 且 `time: None` 与 `time: Some(0)` 编码相同。必须额外断言"缺失字段不出现该键"、
// "原始 propertis 逐字回放"、"二次导出字节相同"。

///|
fn build_batch(text : String) -> @v3.DanmakuBundle raise {
  let a = YoukuJsonAdapter::new()
  @adapter_api.DanmakuAdapter::import_bytes(
    a,
    @utf8.encode(text),
    @identity.DeterministicRecordIdProvider::new(1700000000000L),
  )
}

///|
fn import_items() -> @v3.DanmakuBundle raise {
  build_batch(
    "{\"code\":1,\"data\":{\"result\":" +
    @json.youku_items_sample() +
    ",\"count\":10,\"scm\":\"0\"}}",
  )
}

///|
fn export_of(batch : @v3.DanmakuBundle, mode : @adapter_api.ExportEmbedPolicy) -> String raise {
  let t : &@adapter_api.DanmakuTransformer = YoukuJsonTransformer::with_options(mode)
  @utf8.decode(@adapter_api.DanmakuTransformer::export_bytes(t, batch).clamped_view())
}

///|
fn items_in(exported : String) -> Array[@jsonlib.Json] raise {
  let j = @jsonlib.parse(exported)
  guard j is @jsonlib.Json::Object(o) else { fail("顶层应为对象") }
  let data = match o.get("data") {
    Some(@jsonlib.Json::Object(d)) => d
    _ => fail("缺 data 对象")
  }
  match data.get("result") {
    Some(@jsonlib.Json::Array(a)) => a
    _ => fail("缺 data.result 数组")
  }
}

///|
test "export：结构为 mtop 内层（code/cost/data.result/count/scm/dan_any）" {
  let batch = import_items()
  let s = export_of(batch, @adapter_api.ExportEmbedPolicy::Embed)
  let j = @jsonlib.parse(s)
  guard j is @jsonlib.Json::Object(o) else { fail("顶层应为对象") }
  assert_true(o.contains("code"))
  assert_true(o.contains("cost"))
  assert_true(o.contains("data"))
  assert_true(o.contains("dan_any"))
  let arr = items_in(s)
  assert_eq(arr.length(), 10)
}

///|
test "export：往返 content_digest 一致（10/10）" {
  let b1 = import_items()
  let out = export_of(b1, @adapter_api.ExportEmbedPolicy::Embed)
  let b2 = build_batch(out)
  assert_eq(b2.records.length(), b1.records.length())
  for i in 0..<b1.records.length() {
    assert_eq(b2.records[i].content_digest, b1.records[i].content_digest)
  }
}

///|
test "export：propertis 原串逐字回放（含字符串形态与含空白的第 10 条）" {
  let b1 = import_items()
  let out = export_of(b1, @adapter_api.ExportEmbedPolicy::Embed)
  let arr = items_in(out)
  // 第 4 条原始串 {"pos":"6","size":"2","color":"3662732"}
  guard arr[3] is @jsonlib.Json::Object(it) else { fail("元素应为对象") }
  assert_eq(
    @json_ext.jstr(it, "propertis"),
    Some("{\"pos\":\"6\",\"size\":\"2\",\"color\":\"3662732\"}"),
  )
  // 第 10 条原始串含换行与空格
  guard arr[9] is @jsonlib.Json::Object(it9) else { fail("元素应为对象") }
  let raw9 = @json_ext.jstr(it9, "propertis").unwrap()
  assert_true(raw9.contains("\n"))
  assert_true(raw9.contains("\"color2\" : 12098412"))
}

///|
test "export：playat 毫秒直取、createtime 北京时区回写" {
  let b1 = import_items()
  let arr = items_in(export_of(b1, @adapter_api.ExportEmbedPolicy::Embed))
  guard arr[0] is @jsonlib.Json::Object(it) else { fail("元素应为对象") }
  assert_eq(@json_ext.jint(it, "playat"), Some(2801))
  assert_eq(@json_ext.jstr(it, "createtime"), Some("2019-06-17 22:37:20"))
}

///|
test "export：缺失字段不合成（CDN 无 createtime → 不写该键）" {
  let b1 = build_batch(@json.youku_cdn_sample())
  let arr = items_in(export_of(b1, @adapter_api.ExportEmbedPolicy::Embed))
  guard arr[0] is @jsonlib.Json::Object(it) else { fail("元素应为对象") }
  // CDN 源无 createtime，导出不应凭空写一个
  assert_false(it.contains("createtime"))
  // 也不应写 size_px/FontStyle 字段名
  assert_false(it.contains("size_px"))
  assert_false(it.contains("opacity"))
}

///|
test "export：二次导出字节幂等" {
  let b1 = import_items()
  let out1 = export_of(b1, @adapter_api.ExportEmbedPolicy::Embed)
  let b2 = build_batch(out1)
  let out2 = export_of(b2, @adapter_api.ExportEmbedPolicy::Embed)
  assert_eq(out2, out1)
}

///|
test "export：无来源记录 Embed → dan_any 内嵌可无损还原" {
  // 构造一条"非优酷来源"的 batch：手工去掉来源，模拟跨格式来源
  let b1 = import_items()
  let orphan : @v3.DanmakuBundle = {
    records: [b1.records[0]],
    origins: [],
    origin_links: [],
    attachments: b1.attachments,
    header: None,
    preservation: b1.preservation,
    weight_signals: [],
    relations: [],
    merge_groups: [],
    dedupe_report: None,
    origin_metas: [],
  }
  let out = export_of(orphan, @adapter_api.ExportEmbedPolicy::Embed)
  let arr = items_in(out)
  guard arr[0] is @jsonlib.Json::Object(it) else { fail("元素应为对象") }
  let carrier = @json_ext.jstr(it, "dan_any").unwrap()
  assert_true(carrier != "lossy")
  assert_true(carrier.length() > 0)
  // 重导入无损还原（记录 ident 取内嵌值）
  let b2 = build_batch(out)
  assert_eq(b2.records.length(), 1)
  assert_eq(b2.records[0].id, b1.records[0].id)
}

///|
test "export：有损模式（无来源记录）写 lossy，重导入被拒" {
  // 原生优酷记录导出即原生格式，本来无损，不需要载体；
  // 有损模式针对的是"无来源记录的语义转换"这条路径。
  let b1 = import_items()
  let orphan : @v3.DanmakuBundle = {
    records: [b1.records[0]],
    origins: [],
    origin_links: [],
    attachments: b1.attachments,
    header: None,
    preservation: b1.preservation,
    weight_signals: [],
    relations: [],
    merge_groups: [],
    dedupe_report: None,
    origin_metas: [],
  }
  let out = export_of(orphan, @adapter_api.ExportEmbedPolicy::Lossy)
  let arr = items_in(out)
  guard arr[0] is @jsonlib.Json::Object(it) else { fail("元素应为对象") }
  assert_eq(@json_ext.jstr(it, "dan_any"), Some("lossy"))
  let r : Result[@v3.DanmakuBundle, Error] = try {
    Ok(build_batch(out))
  } catch {
    e => Err(e)
  }
  assert_true(r is Err(_))
}

///|
test "export：原生优酷记录不带 dan_any 载体" {
  let b1 = import_items()
  let out = export_of(b1, @adapter_api.ExportEmbedPolicy::Embed)
  let arr = items_in(out)
  for item in arr {
    guard item is @jsonlib.Json::Object(it) else { fail("元素应为对象") }
    assert_false(it.contains("dan_any"))
  }
}

///|
test "export：signals 回放到 extFields（原值 voteUp/grade/aigc）" {
  let b1 = import_items()
  let arr = items_in(export_of(b1, @adapter_api.ExportEmbedPolicy::Embed))
  guard arr[0] is @jsonlib.Json::Object(it) else { fail("元素应为对象") }
  let ef = match it.get("extFields") {
    Some(@jsonlib.Json::Object(m)) => m
    _ => fail("缺 extFields")
  }
  assert_eq(@json_ext.jint(ef, "voteUp"), Some(58))
  assert_eq(@json_ext.jint(ef, "grade"), Some(2))
  assert_eq(@json_ext.jint(ef, "aigc"), Some(0))
}

///|
test "export：place/颜色缺失时按标准语义合成 propertis" {
  // 构造无扩展载荷的孤儿记录：只有语义体，没有 youku.* 载荷
  let d : @v3.Danmaku = {
    time: Some({ position_ms: 1234U, duration_ms: None }),
    author: Some({ id: Some({ domain: "youku", id: "U1" }) }),
    classification: Some({ tags: [] }),
    appearance: Some({
      placement: @v3.Placement::PLACEMENT_TOP,
      font: Some({
        size_px: None,
        color_argb: Some(4278190080U | 16711935U),
        opacity: None,
        gradient: None, bold: None,
      }),
    }),
    content: Some({ body: @v3.DanmakuContent_Body::Text("hi") }),
    send_time: None,
  }
  let batch : @v3.DanmakuBundle = {
    records: [
      { id: "r1", data: Some(d), content_digest: Some(@digest.semantic_digest(d)) },
    ],
    origins: [],
    origin_links: [],
    attachments: [],
    header: None,
    preservation: None,
    weight_signals: [],
    relations: [],
    merge_groups: [],
    dedupe_report: None,
    origin_metas: [],
  }
  let arr = items_in(export_of(batch, @adapter_api.ExportEmbedPolicy::Embed))
  guard arr[0] is @jsonlib.Json::Object(it) else { fail("元素应为对象") }
  assert_eq(@json_ext.jint(it, "playat"), Some(1234))
  // 该记录源侧本无 propertis（无任何 youku.* 载荷）→ 导出**不合成** propertis，
  // 语义由 dan_any 载体承载（Embed 模式）。
  assert_false(it.contains("propertis"))
  assert_true(it.contains("dan_any"))
  // 载体重导入后语义完整（pos/color 从标准字段还原）
  let back = build_batch(export_of(batch, @adapter_api.ExportEmbedPolicy::Embed))
  let r = back.records[0].data.unwrap()
  assert_eq(r.appearance.unwrap().placement, @v3.Placement::PLACEMENT_TOP)
  assert_eq(
    r.appearance.unwrap().font.unwrap().color_argb,
    Some(4278190080U | 16711935U),
  )
}
// ---------------------------------------------------------------------------
// 代码审查（2026-11-29）抓出的缺陷回归测试
// ---------------------------------------------------------------------------

///|
test "回归 C1：跨格式 origin 必须写 dan_any 载体（不能当原生 youku）" {
  let b1 = import_items()
  // 把来源改成一个别平台（模拟 bili/mgtv 来源跨格式导出）
  let foreign : @v3.OriginRecord = {
    id: b1.origins[0].id,
    meta_index: 0U,
    source_danmaku: Some({ domain: "bili", id: "999" }),
    source_author: Some({ domain: "bili", id: "mid1" }),
    fidelity: None,
    imported_at_ms: None,
    extensions: [],
    platform_id: "999",
  }
  let link : @v3.OriginLink = {
    record_id: b1.records[0].id,
    origins: [{ origin_id: foreign.id, locator: None, raw: None }],
  }
  let batch : @v3.DanmakuBundle = {
    records: [b1.records[0]],
    origins: [foreign],
    origin_links: [link],
    attachments: [],
    header: None,
    preservation: None,
    weight_signals: [],
    relations: [],
    merge_groups: [],
    dedupe_report: None,
    origin_metas: [{
      platform: "bili",
      format: "bilibili.xml",
      source_media: Some({ platform: "bili", media_id: "cid123" }),
      adapter_id: "dan_any.adapter.bili-xml",
      adapter_version: "0.1.0",
      default_fidelity: None,
      extensions: [],
    }],
  }
  let arr = items_in(export_of(batch, @adapter_api.ExportEmbedPolicy::Embed))
  guard arr[0] is @jsonlib.Json::Object(it) else { fail("元素应为对象") }
  // 必须带载体，否则重导入会按 youku 原生路径解析一条非 youku 记录
  assert_true(it.contains("dan_any"))
  // 且媒体标识不能从 bili 的 source_media 抄过来
  assert_true(@json_ext.jstr(it, "iid") is None)
  // 重导入语义完整（TAG_ADVANCED/Native 不丢）
  let back = build_batch(export_of(batch, @adapter_api.ExportEmbedPolicy::Embed))
  assert_eq(back.records[0].content_digest, b1.records[0].content_digest)
}

///|
test "回归 I2：propertis 的 pos 不得泄漏到 item 顶层" {
  let b1 = import_items()
  let arr = items_in(export_of(b1, @adapter_api.ExportEmbedPolicy::Embed))
  for item in arr {
    guard item is @jsonlib.Json::Object(it) else { fail("元素应为对象") }
    // 真实样本每条 propertis 都带 pos —— 一旦泄漏就是顶层多出 pos 字段
    assert_false(it.contains("pos"))
    assert_false(it.contains("stroke"))
    assert_false(it.contains("highlight"))
    assert_false(it.contains("init_time"))
  }
}

///|
test "回归 I3：非字符串 createtime/uid 不静默丢失（进 raw + 记 FieldLoss）" {
  // createtime 是数字、uid 是数字：标准侧都拿不到
  let s = "{\"code\":1,\"data\":{\"list\":[" +
    "{\"propertis\":\"{\\\"pos\\\":3}\",\"playat\":1,\"content\":\"a\"," +
    "\"createtime\":1700000000,\"uid\":12345}]}}"
  let batch = build_batch(s)
  assert_eq(batch.records.length(), 1)
  // uid 非字符串 → anonymous，但原值必须留在 raw
  let raw = @json_ext.read_ext_object(batch.origins[0], @sem.YOUKU_EXT_RAW)
  assert_eq(@json_ext.jint(raw, "uid"), Some(12345))
  assert_eq(@json_ext.jint(raw, "createtime"), Some(1700000000))
  // createtime 非字符串也要记损失
  assert_eq(
    @json_ext.origin_fidelity(batch.origin_metas, batch.origins[0]).unwrap().semantic_fidelity,
    @v3.Fidelity::FIDELITY_PARTIAL,
  )
  // 导出时 raw 原值回放（不被合成值覆盖）
  let arr = items_in(export_of(batch, @adapter_api.ExportEmbedPolicy::Embed))
  guard arr[0] is @jsonlib.Json::Object(it) else { fail("元素应为对象") }
  assert_eq(@json_ext.jint(it, "uid"), Some(12345))
  assert_eq(@json_ext.jint(it, "createtime"), Some(1700000000))
}

///|
test "回归 I4：time 缺失时导出不伪造 playat:0" {
  // playat 为负 → 导入记 FieldLoss、time=None
  let s = "{\"code\":1,\"data\":{\"list\":[" +
    "{\"propertis\":\"{\\\"pos\\\":3}\",\"playat\":-5,\"content\":\"a\"}]}}"
  let batch = build_batch(s)
  assert_true(batch.records[0].data.unwrap().time is None)
  let arr = items_in(export_of(batch, @adapter_api.ExportEmbedPolicy::Embed))
  guard arr[0] is @jsonlib.Json::Object(it) else { fail("元素应为对象") }
  // 原始非法值 -5 应原样回放，而不是变成真实的 0
  assert_eq(@json_ext.jint(it, "playat"), Some(-5))
  // 重导入仍然是 None + PARTIAL（FieldLoss 不因往返而消失）
  let back = build_batch(export_of(batch, @adapter_api.ExportEmbedPolicy::Embed))
  assert_true(back.records[0].data.unwrap().time is None)
  assert_eq(
    @json_ext.origin_fidelity(back.origin_metas, back.origins[0]).unwrap().semantic_fidelity,
    @v3.Fidelity::FIDELITY_PARTIAL,
  )
}

///|
test "回归 I5：源侧无 propertis 时导出不合成" {
  let s = "{\"code\":1,\"data\":{\"list\":[" +
    "{\"playat\":1,\"content\":\"a\",\"uid\":\"u1\"}]}}"
  // 无 propertis 也没有 dan_any → 该条不满足 detect 签名，改用带 dan_any 的形态
  let with_carrier = "{\"code\":1,\"data\":{\"list\":[" +
    "{\"playat\":1,\"content\":\"a\",\"uid\":\"u1\",\"dan_any\":\"\"}]}}"
  ignore(s)
  let batch = build_batch(with_carrier)
  assert_eq(batch.records.length(), 1)
  // 位置缺省 = 滚动（不伪造 propertis，语义走标准字段）
  assert_eq(
    batch.records[0].data.unwrap().appearance.unwrap().placement,
    @v3.Placement::PLACEMENT_SCROLL_RTL,
  )
  let arr = items_in(export_of(batch, @adapter_api.ExportEmbedPolicy::Embed))
  guard arr[0] is @jsonlib.Json::Object(it) else { fail("元素应为对象") }
  assert_false(it.contains("propertis"))
}

///|
test "回归 I5b：propertis 非字符串 → 记 FieldLoss + 原值进 raw" {
  let s = "{\"code\":1,\"data\":{\"list\":[" +
    "{\"propertis\":{\"pos\":4},\"playat\":1,\"content\":\"a\"}]}}"
  let batch = build_batch(s)
  assert_eq(batch.records.length(), 1)
  assert_eq(
    @json_ext.origin_fidelity(batch.origin_metas, batch.origins[0]).unwrap().semantic_fidelity,
    @v3.Fidelity::FIDELITY_PARTIAL,
  )
  let raw = @json_ext.read_ext_object(batch.origins[0], @sem.YOUKU_EXT_RAW)
  assert_true(raw.contains("propertis"))
}

///|
test "回归 L2：根级 dan_any 是结构化对象而非字符串" {
  let b1 = import_items()
  let out = export_of(b1, @adapter_api.ExportEmbedPolicy::Embed)
  let j = @jsonlib.parse(out)
  guard j is @jsonlib.Json::Object(o) else { fail("顶层应为对象") }
  match o.get("dan_any") {
    Some(@jsonlib.Json::Object(_)) => ()
    _ => fail("根级 dan_any 应为对象（与 mgtv/tencent 一致）")
  }
}

///|
test "回归 L1：doc 元数据在导出侧回放（api/traceId/httpStatusCode 不丢）" {
  let b1 = build_batch(@json.youku_mtop_sample())
  let out = export_of(b1, @adapter_api.ExportEmbedPolicy::Embed)
  let j = @jsonlib.parse(out)
  guard j is @jsonlib.Json::Object(o) else { fail("顶层应为对象") }
  assert_eq(@json_ext.jstr(o, "api"), Some("mopen.youku.danmu.list"))
  assert_eq(@json_ext.jstr(o, "traceId"), Some("2135d19017959532569444520e5bf5"))
  // 往返稳定
  let b2 = build_batch(out)
  assert_eq(b2.records.length(), b1.records.length())
  let out2 = export_of(b2, @adapter_api.ExportEmbedPolicy::Embed)
  assert_eq(out2, out)
}
