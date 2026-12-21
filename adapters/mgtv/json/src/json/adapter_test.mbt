// 芒果TV 弹幕 JSON 适配器测试。
//
// 样本来源（2026-11-29 实测，见 mgtv-research/mgtv-api-research.md §5）：
// - `sample_cdn` 取自 bullet-ali.hitv.com/bullet/tx/2026/11/29/153050/21920728/0.json
//   （342 条真实分片的 7 条代表样本，覆盖 type 0/3/18、v2_position 1/2、
//   v2_up_count、up_out、uname+avatar、typeData）
// - 其余为按官方字段语义构造的边界样本
//
// 期望值来源：v2 源码 git show main:src/adapters/mgtv.ts +
// APHONE APK 的 TypeValue/PosValue 常量 + 官方 PC 前端 al()/setHover() 判据。

///|
/// 真实样本（CDN 分片 7 条，字段与官方线上逐字节一致）
fn sample_cdn() -> String {
  "{\"status\":0,\"msg\":\"操作成功\",\"seq\":\"\",\"data\":{\"next\":60000,\"interval\":60,\"total\":7,\"items\":[{\"id\":7583001405957795100,\"ids\":\"7583001405957795100\",\"type\":0,\"uid\":1297152434,\"uuid\":\"8978609dc6f6539d808101b10e25fb1e\",\"content\":\"⛱湖北卫视直播间里再见，43\",\"time\":100},{\"id\":7430821566267610736,\"ids\":\"7430821566267610736\",\"type\":3,\"uid\":677649281,\"uuid\":\"254ee338f858544e8ffb1bdfcd66f6fd\",\"uname\":\"庄筱婷\",\"avatar\":\"https://ossimg.hitv.com/platform_oss/289B1C0180D245898FE3F2F9215A8645.png\",\"content\":\"来喽\",\"time\":916,\"v2_up_count\":6},{\"id\":7706846637664819116,\"ids\":\"7706846637664819116\",\"type\":18,\"uid\":1867106866,\"uuid\":\"7e00ecb8446b5588868e780f265972ec\",\"content\":\"嘻嘻嘻\",\"time\":24902,\"typeData\":\"{\\\"id\\\":1906,\\\"bType\\\":10}\"},{\"id\":7430804682751152148,\"ids\":\"7430804682751152148\",\"type\":3,\"uid\":3352528317,\"uuid\":\"2e90e5070e1645759a65c50a2bf8dd3d\",\"uname\":\"庄筱婷\",\"avatar\":\"https://ossimg.hitv.com/platform_oss/289B1C0180D245898FE3F2F9215A8645.png\",\"content\":\"来看庄筱婷\",\"time\":12347,\"v2_up_count\":13,\"v2_position\":1},{\"id\":7432692990893807632,\"ids\":\"7432692990893807632\",\"type\":3,\"uid\":2271874311,\"uuid\":\"9f3b494c2d7840c4b2485a71a57a35aa\",\"uname\":\"庄图南\",\"avatar\":\"https://ossimg.hitv.com/platform_oss/0D6F2D12DDD04778A10DCEE49AB5420C.png\",\"content\":\"来啦来啦范丞丞\",\"time\":6759,\"v2_up_count\":12,\"v2_position\":2},{\"id\":7437375364242742562,\"ids\":\"7437375364242742562\",\"type\":0,\"uid\":224048158,\"uuid\":\"e9b9243e15ce8dccc23af4c5f371802a\",\"content\":\"二刷来啦\",\"time\":1000,\"v2_up_count\":214,\"up_out\":\"1\"},{\"id\":7430803913952005344,\"ids\":\"7430803913952005344\",\"type\":0,\"uid\":2239215558,\"uuid\":\"cb18be10f56441e2b16cd2da958def9b\",\"content\":\"范丞丞庄图南这让人心空的外貌拥有者\",\"time\":225,\"v2_up_count\":6}]}}"
}

///|
test "detect：与其它适配器的 JSON 形态互不误判" {
  let a = cdn_adapter()
  // baha：{"data":{"danmu":[...],"totalCount":N}} —— data 无 items
  assert_false(
    a.detect(@utf8.encode("{\"data\":{\"danmu\":[],\"totalCount\":0}}")),
  )
  // dplayer：{"code":0,"data":[[time,type,color,author,text]]} —— data 是数组
  assert_false(a.detect(@utf8.encode("{\"code\":0,\"data\":[[1,0,16777215,\"a\",\"x\"]]}")))
  // ddplay：{"count":N,"comments":[...]} —— 无 status/data.items
  assert_false(a.detect(@utf8.encode("{\"count\":0,\"comments\":[]}")))
  // artplayer：裸数组
  assert_false(a.detect(@utf8.encode("[{\"text\":\"x\",\"time\":1}]")))
  // leshi：{"code":200,"data":{"items":[]}} —— 无 status
  assert_false(a.detect(@utf8.encode("{\"code\":200,\"data\":{\"items\":[]}}")))
  // hongguo：{"isSuccess":true,"data":{"items":[...]}} —— 无 status
  assert_false(
    a.detect(@utf8.encode("{\"isSuccess\":true,\"data\":{\"items\":[{\"content\":\"x\"}]}}")),
  )
  // getctlbarrage（芒果配置接口）：有 status 有 data，但 items 不是数组
  assert_false(
    a.detect(@utf8.encode("{\"status\":0,\"data\":{\"switcher\":true}}")),
  )
  // 本平台的三种 envelope 全部命中
  assert_true(a.detect(@utf8.encode(sample_cdn())))
  assert_true(a.detect(@utf8.encode(sample_rdbarrage())))
}

///|
/// 颜色与渐变样本：纯色（右端 -1 哨兵）+ 双色渐变（实测 117,223,255 → 196,124,255）
/// + 背景色 + v2_hovering + alpha
fn sample_color() -> String {
  "{\"status\":0,\"data\":{\"interval\":60,\"items\":[{\"ids\":\"1\",\"type\":0,\"uid\":11,\"uuid\":\"u1\",\"content\":\"纯色\",\"time\":1000,\"v2_color\":{\"color_left\":{\"r\":255,\"g\":255,\"b\":255},\"color_right\":{\"r\":-1,\"g\":-1,\"b\":-1},\"color_content\":\"白\"}},{\"ids\":\"2\",\"type\":3,\"uid\":22,\"uuid\":\"u2\",\"content\":\"渐变\",\"time\":2000,\"v2_color\":{\"color_left\":{\"r\":117,\"g\":223,\"b\":255},\"color_right\":{\"r\":196,\"g\":124,\"b\":255}},\"v2_background\":{\"r\":10,\"g\":20,\"b\":30},\"v2_hovering\":3,\"alpha\":255},{\"ids\":\"3\",\"type\":0,\"uid\":33,\"uuid\":\"u3\",\"content\":\"背景缺省\",\"time\":3000,\"v2_background\":{\"r\":-1,\"g\":-1,\"b\":-1}}]}}"
}

///|
/// 畸形样本：非对象元素 / 缺 content / 空 content / 缺 time / 负 time /
/// 越界 v2_position / 左端色非法 / 缺 ids（rdbarrage 形态）/ 缺 uid
fn sample_bad() -> String {
  "{\"status\":0,\"data\":{\"total\":99,\"interval\":60,\"items\":[42,{\"ids\":\"1\",\"type\":0,\"uid\":1,\"uuid\":\"u\",\"time\":1},{\"ids\":\"2\",\"type\":0,\"uid\":1,\"uuid\":\"u\",\"content\":\"\",\"time\":2},{\"ids\":\"3\",\"type\":0,\"uid\":1,\"uuid\":\"u\",\"content\":\"无时间\"},{\"ids\":\"4\",\"type\":0,\"uid\":1,\"uuid\":\"u\",\"content\":\"负时间\",\"time\":-5},{\"ids\":\"5\",\"type\":0,\"uid\":1,\"uuid\":\"u\",\"content\":\"越界位置\",\"time\":5,\"v2_position\":9},{\"ids\":\"6\",\"type\":0,\"uid\":1,\"uuid\":\"u\",\"content\":\"坏左端色\",\"time\":6,\"v2_color\":{\"color_left\":{\"r\":-1,\"g\":-1,\"b\":-1},\"color_right\":{\"r\":-1,\"g\":-1,\"b\":-1}}},{\"type\":0,\"uid\":1,\"uuid\":\"u\",\"content\":\"无ids\",\"time\":7},{\"ids\":\"9\",\"type\":0,\"content\":\"无uid\",\"time\":8}]}}"
}

///|
/// rdbarrage 形态（item 无 id/uuid/v2_up_count，用 up 代替）
fn sample_rdbarrage() -> String {
  "{\"status\":0,\"msg\":\"操作成功\",\"seq\":\"\",\"data\":{\"next\":60000,\"interval\":60,\"items\":[{\"ids\":\"7713458224426405852\",\"type\":0,\"uid\":4060680614,\"content\":\"怀珠\",\"time\":500,\"up\":7}]}}"
}

///|
fn cdn_adapter() -> &@adapter_api.DanmakuAdapter {
  MgtvJsonAdapter::with_media_id("24798337-860383")
}

///|
fn det_idp() -> &@identity.RecordIdProvider {
  @identity.DeterministicRecordIdProvider::new(1764312000000L)
}

///|
test "detect：三种官方 envelope 都命中，配置接口不误判" {
  let a = cdn_adapter()
  assert_true(a.detect(@utf8.encode(sample_cdn())))
  assert_true(a.detect(@utf8.encode(sample_rdbarrage())))
  // getctlbarrage：有 status 有 data，但 data 无 items → 不命中
  assert_false(
    a.detect(
      @utf8.encode("{\"status\":0,\"data\":{\"switcher\":true,\"interval\":60}}"),
    ),
  )
  // 非 JSON
  assert_false(a.detect(@utf8.encode("not json")))
  // 根是数组
  assert_false(a.detect(@utf8.encode("[]")))
}

///|
test "真实样本导入：记录数/ID/时间/类型/位置全对" {
  let batch = cdn_adapter().import_bytes(@utf8.encode(sample_cdn()), det_idp())
  assert_eq(batch.records.length(), 7)
  // 记录 0：普通弹幕，无颜色无位置
  let r0 = batch.records[0]
  assert_eq(r0.id, "7583001405957795100")
  let d0 = r0.data.unwrap()
  assert_eq(d0.time.unwrap().position_ms, 100U)
  assert_eq(d0.appearance.unwrap().placement, @v3.PLACEMENT_SCROLL_RTL)
  assert_true(d0.appearance.unwrap().font.unwrap().color_argb is None)
  assert_true(d0.appearance.unwrap().font.unwrap().size_px is None)
  assert_true(d0.classification.unwrap().tags.is_empty())
  assert_eq(d0.author.unwrap().id.unwrap().domain, "mgtv")
  assert_true(d0.send_time is None) // 格式无发送时间，不伪造
  // 记录 1：角色弹幕 → TAG_INTERACTIVE，但纯文本内容（不是 Native）
  let d1 = batch.records[1].data.unwrap()
  assert_eq(d1.classification.unwrap().tags, [@v3.Tag::TAG_INTERACTIVE])
  guard! d1.content.unwrap().body is @v3.DanmakuContent_Body::Text(t1)
  assert_eq(t1, "来喽")
  // 记录 2：AI创建弹幕(18) → TAG_ADVANCED + Native 内容
  let d2 = batch.records[2].data.unwrap()
  assert_eq(d2.classification.unwrap().tags, [@v3.Tag::TAG_ADVANCED])
  guard! d2.content.unwrap().body is @v3.DanmakuContent_Body::Native(n2)
  assert_eq(@utf8.decode(n2.clamped_view()), "嘻嘻嘻")
  // 记录 3：v2_position=1 → TOP
  let d3 = batch.records[3].data.unwrap()
  assert_eq(d3.appearance.unwrap().placement, @v3.PLACEMENT_TOP)
  assert_eq(d3.time.unwrap().position_ms, 12347U)
  // 记录 4：v2_position=2 → BOTTOM
  assert_eq(
    batch.records[4].data.unwrap().appearance.unwrap().placement,
    @v3.PLACEMENT_BOTTOM,
  )
  // 记录 5：普通弹幕 + up_out（不加 tag）
  let d5 = batch.records[5].data.unwrap()
  assert_true(d5.classification.unwrap().tags.is_empty())
  // 全部通过语义验证
  for r in batch.records {
    assert_eq(@validation.validate_record(r).length(), 0)
  }
}

///|
test "真实样本：全部字段进扩展且可读回" {
  let batch = cdn_adapter().import_bytes(@utf8.encode(sample_cdn()), det_idp())
  // 记录 1（type=3）：uname/avatar 进 mgtv.raw，v2_up_count 进 mgtv.signals
  let o1 = batch.origins[1]
  assert_eq(@json_ext.origin_platform(batch.origin_metas, o1), "mgtv")
  assert_eq(@json_ext.origin_format(batch.origin_metas, o1), "mgtv.json")
  let raw1 = @json_ext.read_ext_object(o1, @sem.MGTV_EXT_RAW)
  // ids 已建模为 source_danmaku（不重复进 raw）
  assert_eq(o1.source_danmaku.unwrap().id, "7430821566267610736")
  assert_eq(@json_ext.jstr(raw1, "uname"), Some("庄筱婷"))
  assert_eq(
    @json_ext.jstr(raw1, "avatar"),
    Some("https://ossimg.hitv.com/platform_oss/289B1C0180D245898FE3F2F9215A8645.png"),
  )
  let sig1 = @json_ext.read_ext_object(o1, @sem.MGTV_EXT_SIGNALS)
  assert_eq(@json_ext.jint(sig1, "v2_up_count"), Some(6))
  // 记录 5（up_out="1"）
  let sig5 = @json_ext.read_ext_object(batch.origins[5], @sem.MGTV_EXT_SIGNALS)
  assert_eq(@json_ext.jstr(sig5, "up_out"), Some("1"))
  assert_eq(@json_ext.jint(sig5, "v2_up_count"), Some(214))
  // 记录 2（typeData）
  let decor2 = @json_ext.read_ext_object(batch.origins[2], @sem.MGTV_EXT_DECOR)
  assert_eq(@json_ext.jstr(decor2, "type_data"), Some("{\"id\":1906,\"bType\":10}"))
  // 段级文档元数据
  let doc = @json_ext.read_origin_ext_object(batch.origin_metas, batch.origins[0], @sem.MGTV_EXT_DOC)
  assert_eq(@json_ext.jint(doc, "status"), Some(0))
  assert_eq(@json_ext.jint(doc, "interval"), Some(60))
  assert_eq(@json_ext.jint(doc, "next"), Some(60000))
}

///|
test "真实样本：不生成 WeightSignal（v2_up_count 只作原始信号）" {
  let batch = cdn_adapter().import_bytes(@utf8.encode(sample_cdn()), det_idp())
  assert_eq(batch.weight_signals.length(), 0)
}

///|
test "真实样本：保真等级（无损失记录为 EXACT_SEMANTIC，字节 EXACT_BYTE）" {
  let batch = cdn_adapter().import_bytes(@utf8.encode(sample_cdn()), det_idp())
  for o in batch.origins {
    let f = @json_ext.origin_fidelity(batch.origin_metas, o).unwrap()
    assert_eq(f.byte_fidelity, @v3.FIDELITY_EXACT_BYTE)
    assert_eq(f.semantic_fidelity, @v3.FIDELITY_EXACT_SEMANTIC)
  }
  // 原始字节整块内嵌
  assert_eq(batch.attachments.length(), 1)
  let src = @utf8.encode(sample_cdn())
  assert_eq(batch.attachments[0].data.length(), src.length())
}

///|
test "颜色：纯色（右端 -1）→ color_argb，无 FieldLoss" {
  let batch = cdn_adapter().import_bytes(@utf8.encode(sample_color()), det_idp())
  let d0 = batch.records[0].data.unwrap()
  assert_eq(d0.appearance.unwrap().font.unwrap().color_argb, Some(4294967295U))
  // 纯色不算渐变损失
  assert_true(
    !batch
    .preservation
    .unwrap()
    .field_losses
    .iter()
    .any(l => l.field_path.has_prefix("[0].v2_color")),
  )
  // color_content 保留
  let c0 = @json_ext.read_ext_object(batch.origins[0], @sem.MGTV_EXT_COLOR)
  assert_eq(@json_ext.jstr(c0, "color_content"), Some("白"))
}

///|
test "颜色：双色渐变 → color_argb 取左端 + 标准 TextGradient + 双端完整保留" {
  let batch = cdn_adapter().import_bytes(@utf8.encode(sample_color()), det_idp())
  let d1 = batch.records[1].data.unwrap()
  // 左端 117,223,255 → 0x75DFFF
  assert_eq(d1.appearance.unwrap().font.unwrap().color_argb, Some(4285915135U))
  let font = d1.appearance.unwrap().font.unwrap()
  assert_eq(font.gradient.unwrap().stops.length(), 2)
  let losses = batch.preservation.unwrap().field_losses
  assert_false(losses.iter().any(l => l.field_path == "[1].v2_color"))
  // 双端原样保留
  let c1 = @json_ext.read_ext_object(batch.origins[1], @sem.MGTV_EXT_COLOR)
  let left = match c1.get("color_left") {
    Some(@jsonlib.Json::Object(m)) => m
    _ => abort("missing color_left")
  }
  assert_eq(@json_ext.jint(left, "r"), Some(117))
  let right = match c1.get("color_right") {
    Some(@jsonlib.Json::Object(m)) => m
    _ => abort("missing color_right")
  }
  assert_eq(@json_ext.jint(right, "r"), Some(196))
  // 渐变进标准语义，语义保真保持 EXACT_SEMANTIC
  assert_eq(
    @json_ext.origin_fidelity(batch.origin_metas, batch.origins[1]).unwrap().semantic_fidelity,
    @v3.FIDELITY_EXACT_SEMANTIC,
  )
}

///|
test "背景色与渲染时序：v2_background / v2_hovering / alpha 全部保留" {
  let batch = cdn_adapter().import_bytes(@utf8.encode(sample_color()), det_idp())
  let bg1 = @json_ext.read_ext_object(batch.origins[1], @sem.MGTV_EXT_BACKGROUND)
  let bg = match bg1.get("v2_background") {
    Some(@jsonlib.Json::Object(m)) => m
    _ => abort("missing v2_background")
  }
  assert_eq(@json_ext.jint(bg, "r"), Some(10))
  assert_eq(@json_ext.jint(bg, "g"), Some(20))
  assert_eq(@json_ext.jint(bg, "b"), Some(30))
  let render1 = @json_ext.read_ext_object(batch.origins[1], @sem.MGTV_EXT_RENDER)
  assert_eq(@json_ext.jint(render1, "hovering_seconds"), Some(3))
  assert_eq(@json_ext.jint(render1, "alpha"), Some(255))
  // 背景全 -1（不画背景）也原样保留
  let bg2 = @json_ext.read_ext_object(batch.origins[2], @sem.MGTV_EXT_BACKGROUND)
  let bg2m = match bg2.get("v2_background") {
    Some(@jsonlib.Json::Object(m)) => m
    _ => abort("missing v2_background")
  }
  assert_eq(@json_ext.jint(bg2m, "r"), Some(-1))
}

///|
test "畸形样本：逐条跳过但不整批失败，损失全部上报" {
  let batch = cdn_adapter().import_bytes(@utf8.encode(sample_bad()), det_idp())
  // 9 条输入：非对象 1 条、缺 content 1 条、空 content 1 条，其余 6 条入库
  assert_eq(batch.records.length(), 6)
  let losses = batch.preservation.unwrap().field_losses
  // 非对象元素
  assert_true(losses.iter().any(l => l.field_path == "[0]"))
  // 缺 content（索引 1）
  assert_true(losses.iter().any(l => l.field_path == "[1].content"))
  // 空 content（索引 2）
  assert_true(losses.iter().any(l => l.field_path == "[2].content"))
  // 缺 time（索引 3）
  assert_true(losses.iter().any(l => l.field_path == "[3].time"))
  // 负 time（索引 4）
  assert_true(losses.iter().any(l => l.field_path == "[4].time"))
  // 越界 v2_position（索引 5）
  assert_true(losses.iter().any(l => l.field_path == "[5].v2_position"))
  // 坏左端色（索引 6）
  assert_true(losses.iter().any(l => l.field_path == "[6].v2_color.color_left"))
  for r in batch.records {
    assert_eq(@validation.validate_record(r).length(), 0)
  }
}

///|
test "畸形样本：越界 v2_position 置 UNSPECIFIED 而非静默折叠" {
  let batch = cdn_adapter().import_bytes(@utf8.encode(sample_bad()), det_idp())
  // 输入 9 条：[0] 非对象、[1] 缺 content、[2] 空 content 被跳过，
  // 故 [5] 越界位置那条落在记录序 2
  let r5 = batch.records[2]
  assert_eq(
    r5.data.unwrap().appearance.unwrap().placement,
    @v3.PLACEMENT_UNSPECIFIED,
  )
}

///|
test "缺 ids 的记录用 RecordIdProvider 生成 id，仍保留原始字段" {
  let batch = cdn_adapter().import_bytes(@utf8.encode(sample_bad()), det_idp())
  // 输入 [7] 是 "无ids"，记录序 4
  let r = batch.records[4]
  // 不是来源 ID（UUIDv7 形态）
  assert_true(r.id.contains("-"))
  let o = batch.origins[4]
  assert_true(o.source_danmaku is None)
  assert_eq(o.source_author.unwrap().id, "1")
}

///|
test "缺 uid → anonymous" {
  let batch = cdn_adapter().import_bytes(@utf8.encode(sample_bad()), det_idp())
  // 输入 [8] 是 "无uid"，记录序 5
  let r = batch.records[5]
  assert_eq(
    r.data.unwrap().author.unwrap().id.unwrap(),
    { domain: "mgtv", id: "anonymous" },
  )
}

///|
test "rdbarrage 形态：up 字段进 mgtv.signals，不被当成 v2_up_count" {
  let batch = cdn_adapter().import_bytes(@utf8.encode(sample_rdbarrage()), det_idp())
  assert_eq(batch.records.length(), 1)
  let sig = @json_ext.read_ext_object(batch.origins[0], @sem.MGTV_EXT_SIGNALS)
  assert_eq(@json_ext.jint(sig, "up"), Some(7))
  assert_eq(@json_ext.jint(sig, "v2_up_count"), None)
}

///|
test "id 数字超 2^53 不解析，只用 ids 串" {
  let batch = cdn_adapter().import_bytes(@utf8.encode(sample_cdn()), det_idp())
  // 7583001405957795100 > 2^53，若按 JSON number 解析会变成 7583001405957795000
  assert_eq(batch.records[0].id, "7583001405957795100")
}

///|
test "记录级保真：无损失记录的 note/等级，损失记录的 PARTIAL 可达" {
  let batch = cdn_adapter().import_bytes(@utf8.encode(sample_bad()), det_idp())
  // 有一条记录的 time 缺失 → 该记录 PARTIAL
  let mut partial = 0
  for o in batch.origins {
    if @json_ext.origin_fidelity(batch.origin_metas, o).unwrap().semantic_fidelity == @v3.FIDELITY_PARTIAL {
      partial += 1
    }
  }
  assert_true(partial >= 3) // 缺 time / 负 time / 越界位置 / 坏颜色
}

///|
test "content 为空串的记录被跳过（标准模型拒绝 EMPTY_TEXT）" {
  let batch = cdn_adapter().import_bytes(@utf8.encode(sample_bad()), det_idp())
  for r in batch.records {
    let c = r.data.unwrap().content.unwrap()
    match c.body {
      @v3.DanmakuContent_Body::Text(t) => assert_true(t != "")
      @v3.DanmakuContent_Body::Native(b) =>
        assert_true(@utf8.decode(b.clamped_view()) != "")
      _ => ()
    }
  }
}


///|
test "颜色：color_argb 与渐变 stops 均为不透明 ARGB（alpha=FF）" {
  let batch = cdn_adapter().import_bytes(@utf8.encode(sample_color()), det_idp())
  let f0 = batch.records[0].data.unwrap().appearance.unwrap().font.unwrap()
  assert_eq(f0.color_argb, Some(0xFFFFFFFFU))
  let f1 = batch.records[1].data.unwrap().appearance.unwrap().font.unwrap()
  assert_eq(f1.color_argb, Some(0xFF75DFFFU))
  let g = f1.gradient.unwrap()
  assert_eq(g.stops[0].color_argb, 0xFF75DFFFU)
  assert_eq(g.stops[1].color_argb, 0xFFC47CFFU)
}

///|
test "time 缺失/非法：导出不伪造 0（重导入仍是 None + FieldLoss）" {
  let src = "{\"status\":0,\"data\":{\"items\":[{\"ids\":\"1\",\"type\":0,\"uid\":1,\"uuid\":\"u\",\"content\":\"无时间\"}]}}"
  let batch = cdn_adapter().import_bytes(@utf8.encode(src), det_idp())
  assert_eq(batch.records[0].data.unwrap().time, None)
  let out = @adapter_api.DanmakuTransformer::export_bytes(MgtvJsonTransformer::new(), batch)
  let text = @utf8.decode(out.clamped_view())
  assert_false(text.contains("\"time\":0"))
  // 重导入仍无时间，且保留 FieldLoss
  let again = cdn_adapter().import_bytes(out, det_idp())
  assert_eq(again.records[0].data.unwrap().time, None)
  assert_true(again.preservation.unwrap().field_losses.any(l => l.field_path == "[0].time"))
}

///|
test "v2_position 越界：导出回放原值（不写成 0 变回滚动）" {
  let src = "{\"status\":0,\"data\":{\"items\":[{\"ids\":\"1\",\"type\":0,\"uid\":1,\"uuid\":\"u\",\"content\":\"x\",\"time\":1,\"v2_position\":9}]}}"
  let batch = cdn_adapter().import_bytes(@utf8.encode(src), det_idp())
  assert_eq(
    batch.records[0].data.unwrap().appearance.unwrap().placement,
    @v3.PLACEMENT_UNSPECIFIED,
  )
  let out = @adapter_api.DanmakuTransformer::export_bytes(MgtvJsonTransformer::new(), batch)
  let text = @utf8.decode(out.clamped_view())
  assert_true(text.contains("\"v2_position\":9"))
  assert_false(text.contains("\"v2_position\":0"))
}
