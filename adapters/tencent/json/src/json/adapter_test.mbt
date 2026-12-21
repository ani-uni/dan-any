// 腾讯视频 JSON 适配器测试。
//
// 覆盖：detect 强签名（含与其它平台互不误判）、字段映射（时间/颜色/作者/定位）、
// 扩展载荷划分（不丢字段）、保真等级、导出往返、反向转换器（Embed/Lossy/拒绝）、
// 以及真实线上样本（testdata.mbt）的回归。

///|
fn idp() -> &@identity.RecordIdProvider {
  @identity.DeterministicRecordIdProvider::new(1764312000000L)
}

///|
fn import_json(s : String) -> @v3.DanmakuBundle raise {
  let a : &@adapter_api.DanmakuAdapter = TencentJsonAdapter::with_media_id("h4103c43ubu")
  a.import_bytes(@utf8.encode(s), idp())
}

///|
/// 最小可用样本（官方字段全给齐，值取自线上实测形态）
fn minimal_sample(extra_item : String) -> String {
  "{\"barrage_list\":[{\"id\":\"76561206142555017\",\"is_op\":0,\"head_url\":\"\"," +
  "\"time_offset\":\"61000\",\"up_count\":\"0\",\"bubble_head\":\"\",\"bubble_level\":\"\"," +
  "\"bubble_id\":\"\",\"rick_type\":0,\"content_style\":\"\",\"user_vip_degree\":0," +
  "\"create_time\":\"1795863293\",\"content\":\"测试弹幕\",\"hot_type\":0," +
  "\"gift_info\":null,\"share_item\":null,\"vuid\":\"\",\"nick\":\"\"," +
  "\"data_key\":\"id=76561206142555017\",\"content_score\":53.44,\"show_weight\":0," +
  "\"track_type\":0,\"show_like_type\":0,\"report_like_score\":0," +
  "\"relate_sku_info\":[],\"block_quality_subtype\":[]" + extra_item + "}]}"
}

///|
test "detect：barrage_list 强签名" {
  let a : &@adapter_api.DanmakuAdapter = TencentJsonAdapter::new()
  assert_true(a.detect(@utf8.encode(minimal_sample(""))))
  // 分片索引形态也命中
  assert_true(
    a.detect(
      @utf8.encode(
        "{\"total\":\"0\",\"segment_index\":{\"0\":{}},\"segment_span\":\"30000\"}",
      ),
    ),
  )
}

///|
test "detect：与其它平台 JSON 形态互不误判" {
  let a : &@adapter_api.DanmakuAdapter = TencentJsonAdapter::new()
  // ddplay
  assert_false(a.detect(@utf8.encode("{\"count\":1,\"comments\":[]}")))
  // baha
  assert_false(a.detect(@utf8.encode("{\"data\":{\"danmu\":[]}}")))
  // mgtv
  assert_false(a.detect(@utf8.encode("{\"status\":0,\"data\":{\"items\":[]}}")))
  // dplayer
  assert_false(a.detect(@utf8.encode("{\"code\":0,\"data\":[]}")))
  // artplayer（裸数组）
  assert_false(a.detect(@utf8.encode("[]")))
  // 非 JSON
  assert_false(a.detect(@utf8.encode("not json at all")))
  // 空
  assert_false(a.detect(@utf8.encode("")))
}

///|
test "导入：字段映射（时间毫秒、作者、发送时间、滚动定位、无 tag）" {
  let batch = import_json(minimal_sample(""))
  assert_eq(batch.records.length(), 1)
  assert_eq(batch.origins.length(), 1)
  assert_eq(batch.origin_links.length(), 1)
  let r = batch.records[0]
  assert_eq(r.id, "76561206142555017")
  let d = r.data.unwrap()
  // 时间：61000 ms 直取（不是秒）
  assert_eq(d.time.unwrap().position_ms, 61000U)
  // 发送时间：create_time 是 Unix 秒
  assert_eq(d.send_time.unwrap().seconds, 1795863293L)
  assert_eq(d.send_time.unwrap().nanos, 0)
  // 作者：vuid 空 → anonymous
  assert_eq(d.author.unwrap().id.unwrap().id, "anonymous")
  assert_eq(d.author.unwrap().id.unwrap().domain, "tencent")
  // 定位缺省滚动
  assert_eq(d.appearance.unwrap().placement, @v3.PLACEMENT_SCROLL_RTL)
  // 无 tag（腾讯没有高级弹幕池）
  assert_true(d.classification.unwrap().tags.is_empty())
  // 内容
  match d.content.unwrap().body {
    @v3.DanmakuContent_Body::Text(t) => assert_eq(t, "测试弹幕")
    _ => fail("应为纯文本")
  }
  // 不生成 WeightSignal
  assert_eq(batch.weight_signals.length(), 0)
  // 原始字节整块内嵌
  assert_eq(batch.attachments.length(), 1)
  // validate 全绿
  for rec in batch.records {
    assert_eq(@validation.validate_record(rec).length(), 0)
  }
}

///|
/// `track_type=1` 的真实语义是**顶部弹幕**（APK 发送端把"顶部"选项发送为
/// TRACK_TYPE_VERTICAL；`GetRichData.barrage_positions` 给出 `{position_type:1,name:"顶部"}`）。
/// 第一轮误判为"竖排 → 无法表达"，第二轮 IAB 调研已纠正。
test "导入：track_type=1（顶部弹幕）→ PLACEMENT_TOP，无 FieldLoss" {
  let batch = import_json(minimal_sample(",\"track_type\":1"))
  let d = batch.records[0].data.unwrap()
  assert_eq(d.appearance.unwrap().placement, @v3.PLACEMENT_TOP)
  // 能完整表达 → 不记损失、保真 EXACT
  let losses = batch.preservation.unwrap().field_losses
  assert_false(losses.iter().any(l => l.field_path.has_prefix("[0].track_type")))
  assert_eq(
    @json_ext.origin_fidelity(batch.origin_metas, batch.origins[0]).unwrap().semantic_fidelity,
    @v3.FIDELITY_EXACT_SEMANTIC,
  )
}

///|
test "导入：未知 track_type（如 2）→ UNSPECIFIED + FieldLoss" {
  let batch = import_json(minimal_sample(",\"track_type\":2"))
  let d = batch.records[0].data.unwrap()
  assert_eq(d.appearance.unwrap().placement, @v3.PLACEMENT_UNSPECIFIED)
  let losses = batch.preservation.unwrap().field_losses
  assert_true(losses.iter().any(l => l.field_path.has_prefix("[0].track_type")))
}

///|
test "导入：颜色取 gradient_colors[0]（不是 color:ffffff）" {
  let style = "\"content_style\":\"{\\\"color\\\":\\\"ffffff\\\",\\\"gradient_colors\\\":[\\\"ff53fd\\\",\\\"fbf076\\\"],\\\"position\\\":1}\","
  let sample = "{\"barrage_list\":[{\"id\":\"1\",\"content\":\"x\",\"time_offset\":\"1000\",\"create_time\":\"1795863293\"," + style + "\"track_type\":0}]}"
  let batch = import_json(sample)
  let font = batch.records[0].data.unwrap().appearance.unwrap().font.unwrap()
  // ff53fd（gradient 左端），不是 ffffff
  assert_eq(font.color_argb, Some(0xFFFF53FDU))
  // 双色渐变 → 标准 TextGradient（2026-12-01 D9），不再记 FieldLoss
  assert_true(font.gradient is Some(_))
  assert_false(
    batch
    .preservation
    .unwrap()
    .field_losses
    .iter()
    .any(l => l.field_path.has_prefix("[0].content_style.gradient_colors")),
  )
}

///|
test "导入：单色 gradient（两端相同）不记渐变损失" {
  let style = "\"content_style\":\"{\\\"color\\\":\\\"ffffff\\\",\\\"gradient_colors\\\":[\\\"CD87FF\\\",\\\"CD87FF\\\"]}\","
  let sample = "{\"barrage_list\":[{\"id\":\"1\",\"content\":\"x\",\"time_offset\":\"1000\",\"create_time\":\"1795863293\"," + style + "\"track_type\":0}]}"
  let batch = import_json(sample)
  let font = batch.records[0].data.unwrap().appearance.unwrap().font.unwrap()
  assert_eq(font.color_argb, Some(0xFFCD87FFU))
  assert_false(
    batch
    .preservation
    .unwrap()
    .field_losses
    .iter()
    .any(l => l.field_path.has_prefix("[0].content_style.gradient_colors")),
  )
}

///|
test "导入：缺 create_time 不伪造 send_time" {
  let sample = "{\"barrage_list\":[{\"id\":\"1\",\"content\":\"x\",\"time_offset\":\"1000\"}]}"
  let batch = import_json(sample)
  assert_true(batch.records[0].data.unwrap().send_time is None)
  assert_true(
    batch
    .preservation
    .unwrap()
    .field_losses
    .iter()
    .any(l => l.field_path.has_prefix("[0].create_time")),
  )
}

///|
test "导入：缺 time_offset 置空而非静默当 0（v2 的 bug）" {
  let sample = "{\"barrage_list\":[{\"id\":\"1\",\"content\":\"x\"}]}"
  let batch = import_json(sample)
  assert_true(batch.records[0].data.unwrap().time is None)
  assert_true(
    batch
    .preservation
    .unwrap()
    .field_losses
    .iter()
    .any(l => l.field_path.has_prefix("[0].time_offset")),
  )
}

///|
test "导入：非法 time_offset 字符串不会被静默变成 0 秒" {
  let sample = "{\"barrage_list\":[{\"id\":\"1\",\"content\":\"x\",\"time_offset\":\"abc\"}]}"
  let batch = import_json(sample)
  assert_true(batch.records[0].data.unwrap().time is None)
}

///|
test "导入：空文本弹幕跳过并记损失" {
  let sample = "{\"barrage_list\":[{\"id\":\"1\",\"content\":\"\",\"time_offset\":\"1000\"},{\"id\":\"2\",\"content\":\"ok\",\"time_offset\":\"2000\"}]}"
  let batch = import_json(sample)
  assert_eq(batch.records.length(), 1)
  assert_eq(batch.records[0].id, "2")
  assert_true(
    batch
    .preservation
    .unwrap()
    .field_losses
    .iter()
    .any(l => l.field_path == "[0].content"),
  )
}

///|
test "导入：vuid 非空 → Author.id 用 vuid" {
  let sample = "{\"barrage_list\":[{\"id\":\"1\",\"content\":\"x\",\"time_offset\":\"1000\",\"vuid\":\"1018133458\"}]}"
  let batch = import_json(sample)
  assert_eq(
    batch.records[0].data.unwrap().author.unwrap().id.unwrap().id,
    "1018133458",
  )
}

///|
test "导入：扩展载荷覆盖所有原始字段（不静默丢弃）" {
  let sample = "{\"barrage_list\":[{\"id\":\"1\",\"content\":\"x\",\"time_offset\":\"1000\"," +
    "\"is_op\":1,\"bubble_id\":\"24929\",\"bubble_level\":\"https://a/b.png\"," +
    "\"bubble_head\":\"https://a/h.png\",\"rick_type\":2,\"hot_type\":3," +
    "\"user_vip_degree\":4,\"data_key\":\"id=1\",\"show_weight\":10,\"up_count\":\"7\"," +
    "\"content_score\":53.5,\"report_like_score\":0.25,\"show_like_type\":1," +
    "\"nick\":\"昵称\",\"head_url\":\"https://a/head\",\"track_type\":0," +
    "\"gift_info\":null,\"share_item\":null,\"relate_sku_info\":[{\"sku_type\":\"1\"}]," +
    "\"block_quality_subtype\":[1,2]}]}"
  let batch = import_json(sample)
  let o = batch.origins[0]
  let types : Array[String] = []
  for e in o.extensions {
    types.push(e.payload_type)
  }
  assert_true(types.contains("tencent.raw"))
  assert_true(types.contains("tencent.author"))
  assert_true(types.contains("tencent.bubble"))
  assert_true(types.contains("tencent.signals"))
  assert_true(types.contains("tencent.sku"))
  // 具体值抽查
  let raw = @json_ext.read_ext_object(o, "tencent.raw")
  assert_eq(@json_ext.jint(raw, "is_op"), Some(1))
  assert_eq(@json_ext.jint(raw, "hot_type"), Some(3))
  assert_eq(@json_ext.jstr(raw, "data_key"), Some("id=1"))
  let author = @json_ext.read_ext_object(o, "tencent.author")
  assert_eq(@json_ext.jstr(author, "nick"), Some("昵称"))
  let bubble = @json_ext.read_ext_object(o, "tencent.bubble")
  assert_eq(@json_ext.jstr(bubble, "id"), Some("24929"))
  let signals = @json_ext.read_ext_object(o, "tencent.signals")
  assert_eq(@json_ext.jint(signals, "show_weight"), Some(10))
  assert_eq(@json_ext.jint(signals, "up_count"), Some(7))
}

///|
test "导入：分片索引形态不产出记录，只记 doc 扩展" {
  let sample = "{\"total\":\"0\",\"count_to_display\":\"0\",\"segment_span\":\"30000\"," +
    "\"segment_start\":\"0\",\"check_up_time\":\"0\"," +
    "\"segment_index\":{\"0\":{\"segment_start\":\"0\",\"segment_name\":\"t/v1/0/30000\"}}}"
  let batch = import_json(sample)
  assert_eq(batch.records.length(), 0)
  assert_eq(batch.origins.length(), 1)
  assert_true(@json_ext.find_origin_ext(batch.origin_metas, batch.origins[0], "tencent.doc") is Some(_))
}

///|
test "导出往返：真实字段零差异" {
  let batch = import_json(minimal_sample(""))
  let t : &@adapter_api.DanmakuTransformer = TencentJsonTransformer::new()
  let out = t.export_bytes(batch)
  let text = @utf8.decode(out.clamped_view())
  let re = import_json(text)
  assert_eq(re.records.length(), 1)
  let d0 = batch.records[0].data.unwrap()
  let d1 = re.records[0].data.unwrap()
  assert_eq(d0.time.unwrap().position_ms, d1.time.unwrap().position_ms)
  assert_eq(d0.send_time.unwrap().seconds, d1.send_time.unwrap().seconds)
  assert_eq(d0.content.unwrap().body, d1.content.unwrap().body)
  assert_eq(d0.appearance.unwrap().placement, d1.appearance.unwrap().placement)
  // 记录 id 与来源身份稳定
  assert_eq(batch.records[0].id, re.records[0].id)
  assert_eq(batch.origins[0].source_danmaku, re.origins[0].source_danmaku)
}

///|
test "导出：官方 JSON 类型约定（id/time_offset/create_time/up_count 是字符串）" {
  let batch = import_json(minimal_sample(""))
  let t : &@adapter_api.DanmakuTransformer = TencentJsonTransformer::new()
  let out = @utf8.decode(t.export_bytes(batch).clamped_view())
  let root = @jsonlib.parse(out)
  let items = match root {
    @jsonlib.Json::Object(m) =>
      match m.get("barrage_list") {
        Some(@jsonlib.Json::Array(a)) => a
        _ => fail("缺 barrage_list")
      }
    _ => fail("根不是对象")
  }
  let item = match items[0] {
    @jsonlib.Json::Object(m) => m
    _ => fail("item 不是对象")
  }
  assert_true(item.get("id") is Some(@jsonlib.Json::String(_)))
  assert_true(item.get("time_offset") is Some(@jsonlib.Json::String(_)))
  assert_true(item.get("create_time") is Some(@jsonlib.Json::String(_)))
  assert_true(item.get("up_count") is Some(@jsonlib.Json::String(_)))
  assert_true(item.get("track_type") is Some(@jsonlib.Json::Number(_)))
  assert_true(item.get("content_score") is Some(@jsonlib.Json::Number(_)))
}

///|
test "反向转换器：无来源记录 Embed 内嵌，重导入无损还原" {
  // 构造一条没有 tencent 来源的记录（模拟来自别的格式）
  let src = import_json(minimal_sample(""))
  let batch : @v3.DanmakuBundle = {
    records: src.records,
    origins: [],
    origin_links: [],
    attachments: src.attachments,
    header: None,
    preservation: src.preservation,
    weight_signals: [],
    relations: [],
    merge_groups: [],
    dedupe_report: None,
    origin_metas: [],
  }
  let t : &@adapter_api.DanmakuTransformer = TencentJsonTransformer::new()
  let out = t.export_bytes(batch)
  let text = @utf8.decode(out.clamped_view())
  assert_true(text.contains("\"dan_any\":\""))
  let re = import_json(text)
  assert_eq(re.records.length(), 1)
  assert_eq(re.records[0].id, batch.records[0].id)
  assert_eq(
    re.records[0].content_digest,
    batch.records[0].content_digest,
  )
}

///|
test "反向转换器：Lossy 模式产物带标记，重导入被拒绝" {
  let src = import_json(minimal_sample(""))
  let batch : @v3.DanmakuBundle = {
    records: src.records,
    origins: [],
    origin_links: [],
    attachments: src.attachments,
    header: None,
    preservation: src.preservation,
    weight_signals: [],
    relations: [],
    merge_groups: [],
    dedupe_report: None,
    origin_metas: [],
  }
  let t : &@adapter_api.DanmakuTransformer = TencentJsonTransformer::with_options(
    @adapter_api.ExportEmbedPolicy::Lossy,
  )
  let out = t.export_bytes(batch)
  let text = @utf8.decode(out.clamped_view())
  assert_true(text.contains("\"dan_any\":\"lossy\""))
  let r : Result[@v3.DanmakuBundle, Error] = try {
    Ok(import_json(text))
  } catch {
    e => Err(e)
  }
  match r {
    Ok(_) => fail("有损产物重导入必须被拒绝")
    Err(e) =>
      match e {
        @adapter_api.AdapterError::LossyReimportRejected(_) => ()
        _ => fail("应是 LossyReimportRejected")
      }
  }
}

///|
test "反向转换器：原生 tencent 来源不写 dan_any 载体" {
  let batch = import_json(minimal_sample(""))
  let t : &@adapter_api.DanmakuTransformer = TencentJsonTransformer::new()
  let out = @utf8.decode(t.export_bytes(batch).clamped_view())
  // 根级有产物标记 dan_any（客户端信息），但 item 内不应有 dan_any 键
  let root = @jsonlib.parse(out)
  let items = match root {
    @jsonlib.Json::Object(m) =>
      match m.get("barrage_list") {
        Some(@jsonlib.Json::Array(a)) => a
        _ => fail("缺 barrage_list")
      }
    _ => fail("根不是对象")
  }
  match items[0] {
    @jsonlib.Json::Object(m) => assert_false(m.contains("dan_any"))
    _ => fail("item 不是对象")
  }
}

///|
test "真实样本 12 条：全量导入 + validate 全绿 + 往返零差异" {
  let batch = import_json(sample_12())
  assert_eq(batch.records.length(), 12)
  assert_eq(batch.origins.length(), 12)
  for r in batch.records {
    assert_eq(@validation.validate_record(r).length(), 0)
  }
  // 时间都在 60000–90000 之间（官方 30 秒分片）
  for r in batch.records {
    let ms = r.data.unwrap().time.unwrap().position_ms
    assert_true(ms >= 60000U && ms < 90000U)
  }
  // 不生成 weight、send_time 全部存在（create_time 在样本里 100% 出现）
  assert_eq(batch.weight_signals.length(), 0)
  for r in batch.records {
    assert_true(r.data.unwrap().send_time is Some(_))
  }
  // 导出往返：条数与内容一致
  let t : &@adapter_api.DanmakuTransformer = TencentJsonTransformer::new()
  let out = t.export_bytes(batch)
  let re = import_json(@utf8.decode(out.clamped_view()))
  assert_eq(re.records.length(), 12)
  for i = 0; i < 12; i = i + 1 {
    assert_eq(
      re.records[i].content_digest,
      batch.records[i].content_digest,
    )
    assert_eq(re.records[i].id, batch.records[i].id)
  }
  // 仅比 digest 不足以证明往返无损（digest 不覆盖 color_argb 之外的样式细节，
  // 也不区分 None 与 Some(0)）—— 故逐个比对会被丢弃的样式/身份字段。
  // 2026-11-29 代码审查 C2/I1 正是这样漏掉的。
  for i = 0; i < 12; i = i + 1 {
    let o0 = batch.origins[i]
    let o1 = re.origins[i]
    // 原始 content_style 串必须逐字相同（含渐变右端与 extras）
    let c0 = @json_ext.read_ext_object(o0, "tencent.color")
    let c1 = @json_ext.read_ext_object(o1, "tencent.color")
    assert_eq(
      @json_ext.jstr(c0, "content_style_raw"),
      @json_ext.jstr(c1, "content_style_raw"),
    )
    // signals 全量一致（show_weight/up_count/content_score/...）
    let s0 = @json_ext.read_ext_object(o0, "tencent.signals")
    let s1 = @json_ext.read_ext_object(o1, "tencent.signals")
    assert_eq(@json_ext.jint(s0, "show_weight"), @json_ext.jint(s1, "show_weight"))
    assert_eq(@json_ext.jint(s0, "up_count"), @json_ext.jint(s1, "up_count"))
    // sku 子树一致
    let k0 = @json_ext.read_ext_object(o0, "tencent.sku")
    let k1 = @json_ext.read_ext_object(o1, "tencent.sku")
    assert_eq(k0.contains("relate_sku_info"), k1.contains("relate_sku_info"))
  }
}

///|
test "导入：形态异常的 vuid/uin（数字）不静默丢弃" {
  // 官方 JSON 里 vuid 是字符串、uin 不出现；代理层/畸形数据可能给成数字。
  // 修复前：数字 vuid 既没进 Author.id 也没进任何扩展载荷 —— 永久丢失。
  let sample = "{\"barrage_list\":[{\"id\":\"1\",\"content\":\"x\",\"time_offset\":\"1000\",\"vuid\":123456,\"uin\":999}]}"
  let batch = import_json(sample)
  // 数字 vuid 被采纳为作者身份
  assert_eq(
    batch.records[0].data.unwrap().author.unwrap().id.unwrap().id,
    "123456",
  )
  // vuid 已承载 → 不进 raw；但 uin 未被承载 → 必须回落到 raw（两键独立判断）
  let raw = @json_ext.read_ext_object(batch.origins[0], "tencent.raw")
  assert_false(raw.contains("vuid"))
  assert_eq(@json_ext.jint(raw, "uin"), Some(999))
}

///|
test "导入：vuid 与 uin 同时存在时 uin 保留在扩展里" {
  let sample = "{\"barrage_list\":[{\"id\":\"1\",\"content\":\"x\",\"time_offset\":\"1000\",\"vuid\":\"abc\",\"uin\":777}]}"
  let batch = import_json(sample)
  assert_eq(
    batch.records[0].data.unwrap().author.unwrap().id.unwrap().id,
    "abc",
  )
  let raw = @json_ext.read_ext_object(batch.origins[0], "tencent.raw")
  assert_eq(@json_ext.jint(raw, "uin"), Some(777))
}

///|
test "导入：导出时缺 send_time 不写伪造的 create_time" {
  // 修复验证：create_time 缺失 → 导出写 "0"（显式"未知"）而不是导入时刻；
  // 重导入时 0 会被判为非正 → 仍不置 send_time，往返稳定。
  let sample = "{\"barrage_list\":[{\"id\":\"1\",\"content\":\"x\",\"time_offset\":\"1000\"}]}"
  let batch = import_json(sample)
  assert_true(batch.records[0].data.unwrap().send_time is None)
  let t : &@adapter_api.DanmakuTransformer = TencentJsonTransformer::new()
  let out = @utf8.decode(t.export_bytes(batch).clamped_view())
  let re = import_json(out)
  assert_true(re.records[0].data.unwrap().send_time is None)
  assert_eq(
    re.records[0].content_digest,
    batch.records[0].content_digest,
  )
}

///|
/// 回归：畸形 time_offset / create_time / track_type 必须回落 tencent.raw，
/// 不能因为「键名已进标准语义」被永久丢弃。
test "畸形 time_offset/create_time/track_type 回落 raw（可往返）" {
  let src = "{\"barrage_list\":[{\"id\":\"1\",\"content\":\"x\",\"time_offset\":\"-5\",\"create_time\":\"-9\",\"track_type\":\"x\",\"data_key\":\"id=1\"}]}"
  let batch = import_json(src)
  let raw = @json_ext.read_ext_object(batch.origins[0], "tencent.raw")
  assert_true(raw.contains("time_offset"))
  assert_true(raw.contains("create_time"))
  assert_true(raw.contains("track_type"))
  let t : &@adapter_api.DanmakuTransformer = TencentJsonTransformer::new()
  let out = @utf8.decode(t.export_bytes(batch).clamped_view())
  assert_true(out.contains("\"time_offset\":\"-5\""))
  assert_true(out.contains("\"create_time\":\"-9\""))
  assert_true(out.contains("\"track_type\":\"x\""))
}

///|
/// 回归：数字形态 vuid 被 Author.id 采纳后，导出必须写回（不能变成空串）
test "数字 vuid：Author.id 与导出都保留原值" {
  let src = "{\"barrage_list\":[{\"id\":\"1\",\"content\":\"x\",\"time_offset\":\"0\",\"vuid\":123456,\"data_key\":\"id=1\"}]}"
  let batch = import_json(src)
  assert_eq(
    batch.records[0].data.unwrap().author.unwrap().id.unwrap().id,
    "123456",
  )
  let t : &@adapter_api.DanmakuTransformer = TencentJsonTransformer::new()
  let out = @utf8.decode(t.export_bytes(batch).clamped_view())
  assert_true(out.contains("\"vuid\":\"123456\""))
  assert_false(out.contains("\"vuid\":\"\""))
}
