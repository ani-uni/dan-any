// DPlayer 弹幕 JSON 适配器测试。
// 样本形态依据：官方 DPlayer 仓库 `src/js/api.js`（v3 API read 的五元组
// [time,type,color,author,text]）+ `src/js/utils.js`（number2Type/number2Color）+
// `src/js/danmaku.js`（draw 的 falsy color 缺省 16777215）。

///|
/// 官方 v3 API 响应形态（code=0）+ 四种 Placement
fn sample_main() -> String {
  "{\"code\":0,\"data\":[[12.34,0,16777215,\"author-a\",\"滚动弹幕\"],[23.45,1,16711680,\"author-b\",\"顶部弹幕\"],[34.56,2,65280,\"author-c\",\"底部弹幕\"],[45.67,0,255,\"author-d\",\"蓝色滚动\"]]}"
}

///|
/// 本地导出形态（无 code、无 author 形态统一为字符串、含非法 type）
fn sample_local() -> String {
  "{\"data\":[[5.5,0,16777215,\"u1\",\"ok\"],[6.25,3,16777215,\"u2\",\"非法type\"],[7,0,0,\"u3\",\"颜色0\"]]}"
}

///|
/// 畸形样本：段数不足 / 空文本 / 非数组元素 / 颜色越界
fn sample_bad() -> String {
  "{\"code\":0,\"data\":[[1.0,0,16777215,\"a\",\"valid\"],[2.0,0,16777215,\"b\"],[\"x\"],[3.0,0,16777215,\"c\",\"\"],[4.0,0,4294967296,\"d\",\"颜色越界\"]]}"
}

///|
/// 带 v2 danuni 升级标记 + v3 dan_any 产物标记
fn sample_tip() -> String {
  "{\"code\":0,\"danuni\":{\"meassage\":\"Converted by DanUni!\",\"version\":\"JS/TS dan-any (v2.4.0)\",\"data\":\"pid-1\"},\"den_any\":null,\"dan_any\":{\"client\":\"dan-any\",\"impl\":\"mbt\",\"version\":\"0.1.0\",\"transformer\":\"dan_any.transformer.dplayer-json\",\"transformer_version\":\"0.1.0\",\"data\":\"pid-1\"},\"data\":[[1.0,0,16777215,\"a\",\"弹幕\"]]}"
}

///|
test "官方五元组导入：字段映射 / 扩展 / 来源" {
  let adapter : &@adapter_api.DanmakuAdapter = @json.DplayerJsonAdapter::with_media_id(
    "player-1",
  )
  let idp : &@identity.RecordIdProvider = @identity.DeterministicRecordIdProvider::new(
    1764400000000L,
  )
  let bytes = @utf8.encode(sample_main())
  let batch = adapter.import_bytes(bytes, idp)
  assert_eq(batch.records.length(), 4)
  // 记录 0：滚动右→左、白色、作者
  let r0 = batch.records[0]
  let d0 = r0.data.unwrap()
  assert_eq(d0.time.unwrap().position_ms, 12340U)
  assert_eq(d0.appearance.unwrap().placement, @v3.PLACEMENT_SCROLL_RTL)
  let f0 = d0.appearance.unwrap().font.unwrap()
  // DPlayer 无字号字段 → 不伪造
  assert_true(f0.size_px is None)
  assert_eq(f0.color_argb.unwrap(), 16777215U)
  assert_eq(d0.author.unwrap().id.unwrap(), { domain: "dplayer", id: "author-a" })
  assert_true(d0.send_time is None)
  guard! d0.content.unwrap().body is @v3.DanmakuContent_Body::Text(text0)
  assert_eq(text0, "滚动弹幕")
  assert_true(d0.classification.unwrap().tags.is_empty())
  // 顶部 / 底部
  assert_eq(batch.records[1].data.unwrap().appearance.unwrap().placement, @v3.PLACEMENT_TOP)
  assert_eq(batch.records[2].data.unwrap().appearance.unwrap().placement, @v3.PLACEMENT_BOTTOM)
  assert_eq(
    batch.records[1].data.unwrap().appearance.unwrap().font.unwrap().color_argb.unwrap(),
    16711680U,
  )
  // 导入产物全部通过语义验证
  for r in batch.records {
    assert_eq(@validation.validate_record(r).length(), 0)
  }
  // 来源：确定性 OriginID（媒体编号 + 内容摘要回退 + 作者参与材料）
  assert_eq(batch.origins.length(), 4)
  let o0 = batch.origins[0]
  let tracker = @identity.DigestOriginTracker::new()
  let fallback0 = tracker.next_fallback_danmaku_id(
    batch.records[0].content_digest.unwrap(),
  )
  assert_eq(
    o0.id,
    @identity.origin_id_v1(
      "dplayer",
      media_id="player-1",
      danmaku_id=fallback0,
      author_id="author-a",
    ),
  )
  assert_eq(@json_ext.origin_platform(batch.origin_metas, o0), "dplayer")
  assert_eq(@json_ext.origin_format(batch.origin_metas, o0), "dplayer.json")
  assert_eq(@json_ext.origin_source_media(batch.origin_metas, o0).unwrap().media_id, "player-1")
  // DPlayer 数据没有平台内稳定弹幕 ID
  assert_true(o0.source_danmaku is None)
  assert_eq(o0.source_author.unwrap(), { domain: "dplayer", id: "author-a" })
  assert_eq(@json_ext.origin_fidelity(batch.origin_metas, o0).unwrap().byte_fidelity, @v3.FIDELITY_EXACT_BYTE)
  assert_eq(@json_ext.origin_fidelity(batch.origin_metas, o0).unwrap().semantic_fidelity, @v3.FIDELITY_EXACT_SEMANTIC)
  // 扩展：type/author 原始值
  let ext_extra = o0.extensions
    .iter()
    .filter(e => e.payload_type == "dplayer.extra")
    .collect()
  assert_eq(ext_extra.length(), 1)
  let extra_json = @utf8.decode(ext_extra[0].data.clamped_view())
  assert_true(extra_json.contains("\"type\":0"))
  assert_true(extra_json.contains("\"author\":\"author-a\""))
  // 记录级 Ordinal 定位 + 原始字节内嵌
  guard! batch.origin_links[0].origins[0].locator is Some(loc)
  guard! loc.locator is @v3.RecordLocator_Locator::Ordinal(i)
  assert_eq(i, 0U)
  assert_eq(batch.attachments.length(), 1)
  assert_eq(batch.attachments[0].data, bytes)
  // 无 weight 字段 → 不发信号
  assert_eq(batch.weight_signals.length(), 0)
  // 批级 note
  let note = batch.preservation.unwrap().note.unwrap()
  assert_true(note.contains("无发送时间字段"))
  assert_true(note.contains("无字号字段"))
}

///|
test "非官方 type（3）：折叠为滚动 + FieldLoss + PARTIAL（原始值保留）" {
  let adapter : &@adapter_api.DanmakuAdapter = @json.DplayerJsonAdapter::new()
  let idp : &@identity.RecordIdProvider = @identity.DeterministicRecordIdProvider::new(
    1764400000000L,
  )
  let batch = adapter.import_bytes(@utf8.encode(sample_local()), idp)
  assert_eq(batch.records.length(), 3)
  // type=3 → 滚动（官方 number2Type 折叠）
  let d1 = batch.records[1].data.unwrap()
  assert_eq(d1.appearance.unwrap().placement, @v3.PLACEMENT_SCROLL_RTL)
  let paths = batch.preservation.unwrap().field_losses.map(l => l.field_path)
  assert_true(paths.contains("[1][1]"))
  // 该记录语义保真度降为 PARTIAL
  assert_eq(
    @json_ext.origin_fidelity(batch.origin_metas, batch.origins[1]).unwrap().semantic_fidelity,
    @v3.FIDELITY_PARTIAL,
  )
  // 原始 type 值仍在扩展
  let ext = batch.origins[1]
    .extensions
    .iter()
    .filter(e => e.payload_type == "dplayer.extra")
    .collect()
  assert_true(@utf8.decode(ext[0].data.clamped_view()).contains("\"type\":3"))
  // 颜色 0 → 官方 draw 缺省 0xFFFFFF
  let f2 = batch.records[2].data.unwrap().appearance.unwrap().font.unwrap()
  assert_eq(f2.color_argb.unwrap(), 16777215U)
  for r in batch.records {
    assert_eq(@validation.validate_record(r).length(), 0)
  }
}

///|
test "畸形输入：跳过/回退 + FieldLoss" {
  let adapter : &@adapter_api.DanmakuAdapter = @json.DplayerJsonAdapter::new()
  let idp : &@identity.RecordIdProvider = @identity.DeterministicRecordIdProvider::new(
    1764400000000L,
  )
  let bytes = @utf8.encode(sample_bad())
  let batch = adapter.import_bytes(bytes, idp)
  // 合法：valid + 颜色越界（回退 0xFFFFFF 但记录保留）
  assert_eq(batch.records.length(), 2)
  guard! batch.records[0].data.unwrap().content.unwrap().body is @v3.DanmakuContent_Body::Text(
    t0,
  )
  assert_eq(t0, "valid")
  guard! batch.records[1].data.unwrap().content.unwrap().body is @v3.DanmakuContent_Body::Text(
    t1,
  )
  assert_eq(t1, "颜色越界")
  let paths = batch.preservation.unwrap().field_losses.map(l => l.field_path)
  assert_true(paths.contains("[1]")) // 段数不足
  assert_true(paths.contains("[2]")) // 非数组
  assert_true(paths.contains("[3][4]")) // 空文本
  assert_true(paths.contains("[4][2]")) // 颜色越界
  // 越界颜色回退默认色
  assert_eq(
    batch.records[1].data.unwrap().appearance.unwrap().font.unwrap().color_argb.unwrap(),
    16777215U,
  )
  assert_eq(batch.attachments[0].data, bytes)
}

///|
test "code≠0：按官方 api.js 视为失败" {
  let adapter : &@adapter_api.DanmakuAdapter = @json.DplayerJsonAdapter::new()
  let idp : &@identity.RecordIdProvider = @identity.DeterministicRecordIdProvider::new(
    1764400000000L,
  )
  let bytes = @utf8.encode(
    "{\"code\":1,\"msg\":\"invalid token\",\"data\":[]}",
  )
  let result : Result[@v3.DanmakuBundle, Error] = try Ok(
    adapter.import_bytes(bytes, idp),
  ) catch {
    e => Err(e)
  }
  match result {
    Ok(_) => fail("code≠0 应当拒绝导入")
    Err(e) =>
      match e {
        @adapter_api.AdapterError::MalformedInput(msg) =>
          assert_true(msg.contains("code=1"))
        _ => fail("错误类型应为 MalformedInput")
      }
  }
}

///|
test "detect：DPlayer 形态命中，其它格式不命中" {
  let adapter : &@adapter_api.DanmakuAdapter = @json.DplayerJsonAdapter::new()
  assert_true(adapter.detect(@utf8.encode(sample_main())))
  assert_true(adapter.detect(@utf8.encode(sample_local())))
  // ddplay（comments）/ artplayer（danmuku 对象数组）不命中
  assert_true(
    adapter.detect(@utf8.encode("{\"count\":1,\"comments\":[{\"cid\":1,\"p\":\"1,1,0,u\",\"m\":\"x\"}]}")) ==
    false,
  )
  assert_true(adapter.detect(@utf8.encode("{\"danmuku\":[{\"text\":\"x\",\"time\":1}]}")) == false)
  assert_true(adapter.detect(@utf8.encode("not json")) == false)
  assert_true(adapter.detect(@utf8.encode("{}")) == false)
}

///|
test "导出往返：五元组还原 + 产品标记 + 重导入 digest 一致" {
  let adapter : &@adapter_api.DanmakuAdapter = @json.DplayerJsonAdapter::with_media_id(
    "player-1",
  )
  let idp : &@identity.RecordIdProvider = @identity.DeterministicRecordIdProvider::new(
    1764400000000L,
  )
  let batch1 = adapter.import_bytes(@utf8.encode(sample_main()), idp)
  let transformer : &@adapter_api.DanmakuTransformer = @json.DplayerJsonTransformer::new()
  let out = transformer.export_bytes(batch1)
  let root = @jsonlib.parse(@utf8.decode(out.clamped_view()), preserve_number_repr=true)
  guard! root is @jsonlib.Json::Object(m)
  guard! m.get("dan_any") is Some(@jsonlib.Json::Object(tip))
  guard! tip.get("client") is Some(@jsonlib.Json::String(client))
  assert_eq(client, "dan-any")
  guard! tip.get("transformer") is Some(@jsonlib.Json::String(tr))
  assert_true(tr.contains("dplayer-json"))
  guard! tip.get("data") is Some(@jsonlib.Json::String(data))
  assert_eq(data, "player-1")
  // code 恒 0（官方 api.js 判 code!==0 即失败）
  guard! m.get("code") is Some(@jsonlib.Json::Number(code, ..))
  assert_eq(code, 0.0)
  guard! m.get("data") is Some(@jsonlib.Json::Array(arr))
  assert_eq(arr.length(), 4)
  // 五元组 + 无内嵌段（原生来源直转）
  guard! arr[0] is @jsonlib.Json::Array(row0)
  assert_eq(row0.length(), 5)
  guard! row0[0] is @jsonlib.Json::Number(t0, repr~)
  assert_true(repr is Some("12.34"))
  assert_eq(t0, 12.34)
  guard! row0[1] is @jsonlib.Json::Number(type0, ..)
  assert_eq(type0, 0.0)
  guard! row0[2] is @jsonlib.Json::Number(color0, ..)
  assert_eq(color0, 16777215.0)
  guard! row0[3] is @jsonlib.Json::String(author0)
  assert_eq(author0, "author-a")
  guard! row0[4] is @jsonlib.Json::String(text0)
  assert_eq(text0, "滚动弹幕")
  // 重导入：记录语义 digest 一致（记录 id 由 Provider 生成，不保证跨批次相同）
  let batch2 = adapter.import_bytes(out, idp)
  assert_eq(batch2.records.length(), 4)
  for i in 0..<4 {
    assert_eq(
      batch2.records[i].content_digest.unwrap(),
      batch1.records[i].content_digest.unwrap(),
    )
  }
}

///|
test "导出：无字号/倒序/时间形态 + SCROLL_LTR 折叠为 0" {
  let transformer : &@adapter_api.DanmakuTransformer = @json.DplayerJsonTransformer::new()
  let data : @v3.Danmaku = {
    time: Some({ position_ms: 65012U, duration_ms: None, }),
    author: Some({ id: Some({ domain: "other", id: "u1", }), }),
    classification: Some({ tags: [], }),
    appearance: Some({
      placement: @v3.PLACEMENT_SCROLL_LTR,
      font: Some({
        size_px: Some(30U),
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
        id: "rec-1",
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
  let root = @jsonlib.parse(@utf8.decode(out.clamped_view()), preserve_number_repr=true)
  guard! root is @jsonlib.Json::Object(m)
  guard! m.get("data") is Some(@jsonlib.Json::Array(arr))
  guard! arr[0] is @jsonlib.Json::Array(row)
  // 6 段：五元组 + 内嵌（无来源 → Embed）
  assert_eq(row.length(), 6)
  guard! row[0] is @jsonlib.Json::Number(_, repr~)
  assert_true(repr is Some("65.012"))
  // SCROLL_LTR 无 DPlayer 表示 → 折叠为 0（格式边界）
  guard! row[1] is @jsonlib.Json::Number(mode, ..)
  assert_eq(mode, 0.0)
  guard! row[2] is @jsonlib.Json::Number(color, ..)
  assert_eq(color, 255.0)
  guard! row[3] is @jsonlib.Json::String(author)
  assert_eq(author, "u1")
  // 内嵌载体为 hex 字符串（Embed 默认）
  guard! row[5] is @jsonlib.Json::String(embedded)
  assert_true(embedded.length() > 0)
  assert_true(embedded != "lossy")
  // 重导入经内嵌无损还原：记录 id 与 digest 全还原
  let adapter : &@adapter_api.DanmakuAdapter = @json.DplayerJsonAdapter::new()
  let idp : &@identity.RecordIdProvider = @identity.DeterministicRecordIdProvider::new(
    1764400000000L,
  )
  let back = adapter.import_bytes(out, idp)
  assert_eq(back.records.length(), 1)
  assert_eq(back.records[0].id, "rec-1")
  assert_eq(
    back.records[0].content_digest.unwrap(),
    @digest.semantic_digest(data),
  )
}

///|
test "升级标记 + 产物标记：分别识别（danuni → 扩展，dan_any → note）" {
  let adapter : &@adapter_api.DanmakuAdapter = @json.DplayerJsonAdapter::new()
  let idp : &@identity.RecordIdProvider = @identity.DeterministicRecordIdProvider::new(
    1764400000000L,
  )
  let batch = adapter.import_bytes(@utf8.encode(sample_tip()), idp)
  assert_eq(batch.records.length(), 1)
  // v1/v2 升级标记 → 扩展 dan_any.upgrade.tip
  let tip_ext = batch.origins[0]
    .extensions
    .iter()
    .filter(e => e.payload_type == "dan_any.upgrade.tip")
    .collect()
  assert_eq(tip_ext.length(), 1)
  let tip_json = @utf8.decode(tip_ext[0].data.clamped_view())
  assert_true(tip_json.contains("meassage"))
  assert_true(tip_json.contains("JS/TS dan-any"))
  let note = batch.preservation.unwrap().note.unwrap()
  assert_true(note.contains("dan_any 产物标记"))
  assert_true(note.contains("v1/v2 版本标记"))
}

///|
test "反向转换器：无来源 Embed 内嵌还原 / Lossy 标记被拒" {
  let transformer : &@adapter_api.DanmakuTransformer = @json.DplayerJsonTransformer::new()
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
  let adapter : &@adapter_api.DanmakuAdapter = @json.DplayerJsonAdapter::new()
  let idp : &@identity.RecordIdProvider = @identity.DeterministicRecordIdProvider::new(
    1764400000000L,
  )
  // Embed：内嵌无损还原（作者 domain / send_time / Native 全还原）
  let out = transformer.export_bytes(foreign)
  let back = adapter.import_bytes(out, idp)
  assert_eq(back.records.length(), 1)
  assert_eq(back.records[0].id, "foreign-1")
  let d_back = back.records[0].data.unwrap()
  assert_eq(d_back.author.unwrap().id.unwrap(), { domain: "bili", id: "midhash-x" })
  assert_eq(d_back.send_time.unwrap(), { seconds: 1672574400L, nanos: 0 })
  assert_true(d_back.classification.unwrap().tags.contains(@v3.Tag::TAG_ADVANCED))
  assert_eq(
    back.records[0].content_digest.unwrap(),
    @digest.semantic_digest(data),
  )
  let o_back = back.origins[0]
  assert_true(@dan_any.is_restored_origin(o_back))
  assert_true(o_back.source_danmaku is None)
  assert_true(o_back.source_author is None)
  assert_true(@json_ext.read_platform_id(o_back) is None)
  assert_eq(
    o_back.id,
    @identity.origin_id_v1(
      "dplayer",
      danmaku_id="restored:foreign-1",
      author_id="anonymous",
    ),
  )
  // Lossy：显式标记 + 重导入被 LossyReimportRejected 拒绝
  let lossy : &@adapter_api.DanmakuTransformer =
    @json.DplayerJsonTransformer::with_options(
      @adapter_api.ExportEmbedPolicy::Lossy,
    )
  let out2 = lossy.export_bytes(foreign)
  let root = @jsonlib.parse(@utf8.decode(out2.clamped_view()))
  guard! root is @jsonlib.Json::Object(m)
  guard! m.get("data") is Some(@jsonlib.Json::Array(arr))
  guard! arr[0] is @jsonlib.Json::Array(row)
  guard! row[5] is @jsonlib.Json::String(flag)
  assert_eq(flag, "lossy")
  let result : Result[@v3.DanmakuBundle, Error] = try Ok(
    adapter.import_bytes(out2, idp),
  ) catch {
    e => Err(e)
  }
  match result {
    Ok(_) => fail("有损产物重导入必须被拒绝")
    Err(e) =>
      match e {
        @adapter_api.AdapterError::LossyReimportRejected(msg) =>
          assert_true(msg.contains("dplayer"))
        _ => fail("错误类型应为 LossyReimportRejected")
      }
  }
}

///|
test "反向转换器：篡改内嵌摘要被拒" {
  let adapter : &@adapter_api.DanmakuAdapter = @json.DplayerJsonAdapter::new()
  let idp : &@identity.RecordIdProvider = @identity.DeterministicRecordIdProvider::new(
    1764400000000L,
  )
  // 内嵌串是合法 hex 但不是合法 DanmakuRecord protobuf → Invalid → MalformedInput
  let bytes = @utf8.encode(
    "{\"data\":[[1.0,0,16777215,\"a\",\"x\",\"deadbeef\"]]}",
  )
  let result : Result[@v3.DanmakuBundle, Error] = try Ok(
    adapter.import_bytes(bytes, idp),
  ) catch {
    e => Err(e)
  }
  match result {
    Ok(_) => fail("损坏的内嵌载体必须拒绝导入")
    Err(e) =>
      match e {
        @adapter_api.AdapterError::MalformedInput(msg) =>
          assert_true(msg.contains("dplayer"))
        _ => fail("错误类型应为 MalformedInput")
      }
  }
}

///|
test "反向转换器：dan_any 字段类型非法被拒" {
  let adapter : &@adapter_api.DanmakuAdapter = @json.DplayerJsonAdapter::new()
  let idp : &@identity.RecordIdProvider = @identity.DeterministicRecordIdProvider::new(
    1764400000000L,
  )
  let bytes = @utf8.encode("{\"data\":[[1.0,0,16777215,\"a\",\"x\",5]]}")
  let result : Result[@v3.DanmakuBundle, Error] = try Ok(
    adapter.import_bytes(bytes, idp),
  ) catch {
    e => Err(e)
  }
  match result {
    Ok(_) => fail("内嵌载体非字符串必须拒绝")
    Err(e) =>
      match e {
        @adapter_api.AdapterError::MalformedInput(msg) =>
          assert_true(msg.contains("内嵌载体非字符串"))
        _ => fail("错误类型应为 MalformedInput")
      }
  }
}

///|
test "原生行（升级产物 + 运行时有损）→ 强制 lossy 标记；原生无损行不带标记" {
  let adapter : &@adapter_api.DanmakuAdapter = @json.DplayerJsonAdapter::new()
  let idp : &@identity.RecordIdProvider = @identity.DeterministicRecordIdProvider::new(
    1764400000000L,
  )
  // 含 danuni tip + 一条非法 type 记录（运行时检出 PARTIAL）
  let src = @utf8.encode(
    "{\"danuni\":{\"meassage\":\"Converted by DanUni!\",\"version\":\"JS/TS dan-any (v2.4.0)\"},\"data\":[[1.0,9,16777215,\"a\",\"x\"]]}",
  )
  let batch = adapter.import_bytes(src, idp)
  assert_eq(
    @json_ext.origin_fidelity(batch.origin_metas, batch.origins[0]).unwrap().semantic_fidelity,
    @v3.FIDELITY_PARTIAL,
  )
  let transformer : &@adapter_api.DanmakuTransformer = @json.DplayerJsonTransformer::new()
  let out = transformer.export_bytes(batch)
  let root = @jsonlib.parse(@utf8.decode(out.clamped_view()))
  guard! root is @jsonlib.Json::Object(m)
  guard! m.get("data") is Some(@jsonlib.Json::Array(arr))
  guard! arr[0] is @jsonlib.Json::Array(row)
  // 升级 + 有损 → 第 6 段为 "lossy"，不作原生行直转
  guard! row[5] is @jsonlib.Json::String(flag)
  assert_eq(flag, "lossy")
  // 原生无损行（无 tip）不带标记
  let clean = adapter.import_bytes(@utf8.encode("{\"data\":[[1.0,0,16777215,\"a\",\"x\"]]}"), idp)
  let out2 = transformer.export_bytes(clean)
  let root2 = @jsonlib.parse(@utf8.decode(out2.clamped_view()))
  guard! root2 is @jsonlib.Json::Object(m2)
  guard! m2.get("data") is Some(@jsonlib.Json::Array(arr2))
  guard! arr2[0] is @jsonlib.Json::Array(row2)
  assert_eq(row2.length(), 5)
}

///|
test "统一契约：原生/恢复/Lossy/Pure/来源顺序无关/无 ID 往返" {
  let adapter : &@adapter_api.DanmakuAdapter =
    @json.DplayerJsonAdapter::with_media_id("player-1")
  let transformer : &@adapter_api.DanmakuTransformer =
    @json.DplayerJsonTransformer::new()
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
    @json.DplayerJsonTransformer::with_options(
      @adapter_api.ExportEmbedPolicy::Lossy,
    )
  let pure : &@adapter_api.DanmakuTransformer =
    @json.DplayerJsonTransformer::with_options(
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
    platform=@common.DPLAYER_PLATFORM,
    format="dplayer.json",
    adapter_id=@json.DPLAYER_JSON_ID,
    adapter_version="0.1.0",
    restored=record,
    media_id="player-1",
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