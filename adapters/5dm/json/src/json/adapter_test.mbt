// 5dm 弹幕 JSON 适配器 / 转换器测试。

///|
fn encode_import_options(o : @v3.AdapterImportOptions) -> Bytes {
  let buf : @buffer.Buffer = Buffer()
  ignore(
    try {
      o.write(buf)
      Ok(())
    } catch {
      e => Err(e)
    },
  )
  buf.to_bytes()
}

///|
fn encode_export_options(o : @v3.AdapterExportOptions) -> Bytes {
  let buf : @buffer.Buffer = Buffer()
  ignore(
    try {
      o.write(buf)
      Ok(())
    } catch {
      e => Err(e)
    },
  )
  buf.to_bytes()
}

///|
fn mixed_sample() -> String {
  "{\"code\":0,\"data\":[[8.04,0,16777215,\"0\",\"滚动\"],[9,1,\"#ff0000\",\"u\",\"顶部\"],{\"id\":5,\"time\":11.5,\"type\":\"bottom\",\"color\":\"rgb(0,255,0)\",\"text\":\"对象\"}]}"
}

///|
fn records_sample() -> String {
  "{\"code\":\"0\",\"records\":[{\"cid\":\"c9\",\"progress\":2.5,\"position\":\"top\",\"bcolor\":\"#80FF0000\",\"author\":\"alice\",\"content\":\"alt\"},{\"id\":\"t2\",\"time\":3,\"type\":2,\"color\":\"rgba(0,0,255,0.5)\",\"user\":\"bob\",\"text\":\"rgba\"},[\"4.25\",\"scroll\",\"#123456\",\"\",\"tuple\"]]}"
}

///|
fn foreign_batch() -> @v3.DanmakuBundle {
  let data : @v3.Danmaku = {
    time: Some({ position_ms: 5000U, duration_ms: None }),
    author: Some({ id: Some({ domain: "bili", id: "mid-x" }) }),
    classification: Some({ tags: [@v3.Tag::TAG_ADVANCED] }),
    appearance: Some({
      placement: @v3.PLACEMENT_TOP,
      font: Some({
        size_px: Some(25U),
        color_argb: Some(0xFF00FF00U),
        opacity: Some(80U),
        gradient: None,
        bold: Some(false),
      }),
    }),
    content: Some({
      body: @v3.DanmakuContent_Body::Native(@utf8.encode("<bas>x</bas>")),
    }),
    send_time: Some({ seconds: 1764400000L, nanos: 0 }),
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
  }
}

///|
test "detect：5dm 形态命中，纯数值 DPlayer / ddplay / XML / 非 0 code 不命中" {
  let adapter : &@adapter_api.DanmakuAdapter = @json.FiveDmJsonAdapter::new()
  // records envelope（空数组也命中）
  assert_true(adapter.detect(@utf8.encode("{\"records\":[]}")))
  // 对象条目：time/progress + text/content
  assert_true(
    adapter.detect(@utf8.encode("{\"data\":[{\"time\":1,\"text\":\"x\"}]}")),
  )
  assert_true(
    adapter.detect(
      @utf8.encode("{\"data\":[{\"progress\":1.5,\"content\":\"x\"}]}"),
    ),
  )
  // 元组条目：字符串 type 或字符串 color
  assert_true(
    adapter.detect(
      @utf8.encode("{\"data\":[[1,\"top\",16777215,\"u\",\"x\"]]}"),
    ),
  )
  assert_true(
    adapter.detect(
      @utf8.encode("{\"data\":[[1,0,\"#ff0000\",\"u\",\"x\"]]}"),
    ),
  )
  assert_true(
    adapter.detect(
      @utf8.encode("{\"data\":[[1,0,\"rgba(0,0,0,0.5)\",\"u\",\"x\"]]}"),
    ),
  )
  // code 字符串 "0" 接受
  assert_true(adapter.detect(@utf8.encode("{\"code\":\"0\",\"records\":[]}")))
  // 负样本：纯数值 DPlayer 五元组不劫持
  assert_true(
    adapter.detect(
      @utf8.encode(
        "{\"code\":0,\"data\":[[12.34,0,16777215,\"author-a\",\"滚动弹幕\"]]}",
      ),
    ) ==
    false,
  )
  assert_true(
    adapter.detect(@utf8.encode("{\"data\":[[1,0,255,\"u\",\"x\"]]}")) ==
    false,
  )
  // 空 data 不算 5dm
  assert_true(adapter.detect(@utf8.encode("{\"code\":0,\"data\":[]}")) == false)
  // ddplay comments / 5dm comments 键存在均拒绝
  assert_true(
    adapter.detect(
      @utf8.encode(
        "{\"count\":1,\"comments\":[{\"cid\":1,\"p\":\"1,1,0,u\",\"m\":\"x\"}]}",
      ),
    ) ==
    false,
  )
  assert_true(
    adapter.detect(
      @utf8.encode(
        "{\"comments\":[],\"data\":[{\"time\":1,\"text\":\"x\"}]}",
      ),
    ) ==
    false,
  )
  // XML / 非法 JSON
  assert_true(
    adapter.detect(
      @utf8.encode("<i><d p=\"1,1,25,16777215,0,0,0,0,x\">y</d></i>"),
    ) ==
    false,
  )
  assert_true(adapter.detect(@utf8.encode("not json")) == false)
  assert_true(adapter.detect(@utf8.encode("{}")) == false)
  // 非 0 code（含字符串/非法类型）不命中
  assert_true(
    adapter.detect(@utf8.encode("{\"code\":1,\"records\":[]}")) == false,
  )
  assert_true(
    adapter.detect(
      @utf8.encode("{\"code\":\"1\",\"data\":[{\"time\":1,\"text\":\"x\"}]}"),
    ) ==
    false,
  )
  assert_true(
    adapter.detect(
      @utf8.encode("{\"code\":null,\"data\":[{\"time\":1,\"text\":\"x\"}]}"),
    ) ==
    false,
  )
}

///|
test "混合数组/对象导入：字段映射、来源、扩展、定位与校验" {
  let adapter : &@adapter_api.DanmakuAdapter = @json.FiveDmJsonAdapter::new()
  let idp : &@identity.RecordIdProvider = @identity.DeterministicRecordIdProvider::new(
    1764400000000L,
  )
  let bytes = @utf8.encode(mixed_sample())
  let batch = adapter.import_bytes(bytes, idp)
  assert_eq(batch.records.length(), 3)
  assert_eq(batch.origins.length(), 3)
  assert_eq(batch.origin_links.length(), 3)
  // 记录 0：数值 8.04 秒、数值 type/color、匿名 user "0"
  let d0 = batch.records[0].data.unwrap()
  assert_eq(d0.time.unwrap().position_ms, 8040U)
  assert_eq(d0.appearance.unwrap().placement, @v3.PLACEMENT_SCROLL_RTL)
  assert_eq(
    d0.appearance.unwrap().font.unwrap().color_argb.unwrap(),
    0xFFFFFFFFU,
  )
  assert_true(d0.appearance.unwrap().font.unwrap().opacity is None)
  assert_true(d0.appearance.unwrap().font.unwrap().size_px is None)
  assert_true(d0.author is None)
  assert_true(d0.send_time is None)
  guard! d0.content.unwrap().body is @v3.DanmakuContent_Body::Text(t0)
  assert_eq(t0, "滚动")
  // 记录 1：字符串 "#ff0000"、字符串 type "top"、作者 u
  let d1 = batch.records[1].data.unwrap()
  assert_eq(d1.time.unwrap().position_ms, 9000U)
  assert_eq(d1.appearance.unwrap().placement, @v3.PLACEMENT_TOP)
  assert_eq(
    d1.appearance.unwrap().font.unwrap().color_argb.unwrap(),
    0xFFFF0000U,
  )
  assert_eq(d1.author.unwrap().id.unwrap(), { domain: "5dm", id: "u" })
  guard! d1.content.unwrap().body is @v3.DanmakuContent_Body::Text(t1)
  assert_eq(t1, "顶部")
  // 记录 2：对象形态 id=5、rgba 颜色、bottom、无作者
  assert_eq(batch.records[2].id, "5")
  let d2 = batch.records[2].data.unwrap()
  assert_eq(d2.time.unwrap().position_ms, 11500U)
  assert_eq(d2.appearance.unwrap().placement, @v3.PLACEMENT_BOTTOM)
  assert_eq(
    d2.appearance.unwrap().font.unwrap().color_argb.unwrap(),
    0xFF00FF00U,
  )
  assert_true(d2.author is None)
  guard! d2.content.unwrap().body is @v3.DanmakuContent_Body::Text(t2)
  assert_eq(t2, "对象")
  // 全部记录通过语义验证
  for r in batch.records {
    assert_eq(@validation.validate_record(r).length(), 0)
  }
  // 来源记录与字段
  assert_true(batch.origins[0].source_media is None)
  assert_eq(batch.origins[0].platform, "5dm")
  assert_eq(batch.origins[0].format, "5dm.json")
  assert_eq(
    batch.origins[0].adapter_id,
    "dan_any.adapter.5dm-json",
  )
  assert_true(batch.origins[0].source_danmaku is None)
  assert_true(batch.origins[0].source_author is None)
  assert_eq(
    batch.origins[1].source_author.unwrap(),
    { domain: "5dm", id: "u" },
  )
  assert_eq(
    batch.origins[2].source_danmaku.unwrap(),
    { domain: "5dm", id: "5" },
  )
  assert_true(batch.origins[2].source_author is None)
  // 5dm.extra 扩展：shape / type / color / user 原始值
  let exts0 = batch.origins[0]
    .extensions
    .iter()
    .filter(e => e.payload_type == "5dm.extra")
    .collect()
  assert_eq(exts0.length(), 1)
  let extra0 = @jsonlib.parse(@utf8.decode(exts0[0].data.clamped_view()))
  guard! extra0 is @jsonlib.Json::Object(em0)
  guard! em0.get("shape") is Some(@jsonlib.Json::String(shape0))
  assert_eq(shape0, "array")
  guard! em0.get("type") is Some(@jsonlib.Json::Number(type0, ..))
  assert_eq(type0, 0.0)
  guard! em0.get("color") is Some(@jsonlib.Json::Number(color0, ..))
  assert_eq(color0, 16777215.0)
  guard! em0.get("user") is Some(@jsonlib.Json::String(user0))
  assert_eq(user0, "0")
  // 对象条目的平台弹幕 ID 扩展
  let pid_ext = batch.origins[2]
    .extensions
    .iter()
    .filter(e => e.payload_type == "dan_any.platform_id")
    .collect()
  assert_eq(pid_ext.length(), 1)
  assert_eq(@utf8.decode(pid_ext[0].data.clamped_view()), "5")
  // 原始字节附件与 Ordinal 定位
  assert_eq(batch.attachments.length(), 1)
  assert_eq(batch.attachments[0].data, bytes)
  assert_eq(
    batch.attachments[0].sha256,
    Bytes::from_array(@crypto.sha256(bytes)),
  )
  for i in 0..<3 {
    guard! batch.origin_links[i].origins[0].locator is Some(loc)
    guard! loc.locator is @v3.RecordLocator_Locator::Ordinal(o)
    assert_eq(o, i.reinterpret_as_uint())
  }
  assert_eq(batch.weight_signals.length(), 0)
  assert_eq(batch.preservation.unwrap().field_losses.length(), 0)
}

///|
test "records 回退与对象别名字段：progress/position/bcolor/author/content、ARGB opacity" {
  let adapter : &@adapter_api.DanmakuAdapter = @json.FiveDmJsonAdapter::new()
  let idp : &@identity.RecordIdProvider = @identity.DeterministicRecordIdProvider::new(
    1764400000000L,
  )
  let batch = adapter.import_bytes(@utf8.encode(records_sample()), idp)
  assert_eq(batch.records.length(), 3)
  assert_eq(batch.records[0].id, "c9")
  let d0 = batch.records[0].data.unwrap()
  assert_eq(d0.time.unwrap().position_ms, 2500U)
  assert_eq(d0.appearance.unwrap().placement, @v3.PLACEMENT_TOP)
  let f0 = d0.appearance.unwrap().font.unwrap()
  assert_eq(f0.color_argb.unwrap(), 0x80FF0000U)
  assert_eq(f0.opacity, Some(50U))
  assert_eq(d0.author.unwrap().id.unwrap(), { domain: "5dm", id: "alice" })
  guard! d0.content.unwrap().body is @v3.DanmakuContent_Body::Text(s0)
  assert_eq(s0, "alt")
  // rgba 忽略 alpha，按不透明 ARGB 映射
  let d1 = batch.records[1].data.unwrap()
  assert_eq(d1.time.unwrap().position_ms, 3000U)
  assert_eq(d1.appearance.unwrap().placement, @v3.PLACEMENT_BOTTOM)
  assert_eq(
    d1.appearance.unwrap().font.unwrap().color_argb.unwrap(),
    0xFF0000FFU,
  )
  assert_true(d1.appearance.unwrap().font.unwrap().opacity is None)
  assert_eq(d1.author.unwrap().id.unwrap(), { domain: "5dm", id: "bob" })
  // 元组里的字符串时间/type/color，空 user
  let d2 = batch.records[2].data.unwrap()
  assert_eq(d2.time.unwrap().position_ms, 4250U)
  assert_eq(d2.appearance.unwrap().placement, @v3.PLACEMENT_SCROLL_RTL)
  assert_eq(
    d2.appearance.unwrap().font.unwrap().color_argb.unwrap(),
    0xFF123456U,
  )
  assert_true(d2.author is None)
  for r in batch.records {
    assert_eq(@validation.validate_record(r).length(), 0)
  }
}

///|
test "import_bytes_with_config：media_id 注入 source_media" {
  let adapter : &@adapter_api.DanmakuAdapter = @json.FiveDmJsonAdapter::new()
  let idp : &@identity.RecordIdProvider = @identity.DeterministicRecordIdProvider::new(
    1764400000000L,
  )
  let cfg = encode_import_options({
    ..@v3.AdapterImportOptions::default(),
    media_id: Some("media-42"),
  })
  let batch = adapter.import_bytes_with_config(
    @utf8.encode(mixed_sample()),
    idp,
    cfg,
  )
  assert_eq(batch.origins.length(), 3)
  assert_eq(
    batch.origins[0].source_media.unwrap(),
    { platform: "5dm", media_id: "media-42" },
  )
  assert_eq(
    batch.origins[2].source_media.unwrap(),
    { platform: "5dm", media_id: "media-42" },
  )
  // 空配置保持无 media_id
  let clean = adapter.import_bytes_with_config(
    @utf8.encode(mixed_sample()),
    idp,
    Bytes::make(0, b'\x00'),
  )
  assert_true(clean.origins[0].source_media is None)
}

///|
test "畸形字段：非法时间/类型/空文本跳过或 FieldLoss，颜色回退默认值" {
  let adapter : &@adapter_api.DanmakuAdapter = @json.FiveDmJsonAdapter::new()
  let idp : &@identity.RecordIdProvider = @identity.DeterministicRecordIdProvider::new(
    1764400000000L,
  )
  let text = "{\"data\":[[-1,0,16777215,\"u\",\"负时间\"],[1,9,16777215,\"u\",\"非法type\"],[2,0,16777215,\"u\",\"   \"],[3,0,\"bad\",\"0\",\"白\"],[4,0,16777215,\"u\",\"ok\"]]}"
  let batch = adapter.import_bytes(@utf8.encode(text), idp)
  // 记录 0（负时间）与记录 2（空文本）被跳过
  assert_eq(batch.records.length(), 3)
  assert_eq(batch.origins.length(), 3)
  assert_eq(batch.records[0].data.unwrap().time.unwrap().position_ms, 1000U)
  assert_eq(
    batch.records[0].data.unwrap().appearance.unwrap().placement,
    @v3.PLACEMENT_SCROLL_RTL,
  )
  // type 非法 → 记录级 PARTIAL
  assert_eq(
    batch.origins[0].fidelity.unwrap().semantic_fidelity,
    @v3.FIDELITY_PARTIAL,
  )
  let paths = batch.preservation.unwrap().field_losses.map(l => l.field_path)
  assert_true(paths.contains("[0][0]"))
  assert_true(paths.contains("[1][1]"))
  assert_true(paths.contains("[2][4]"))
  // 颜色非法回退 0xFFFFFFFF；user "0" 视为匿名
  let d_bad_color = batch.records[1].data.unwrap()
  assert_eq(
    d_bad_color.appearance.unwrap().font.unwrap().color_argb.unwrap(),
    0xFFFFFFFFU,
  )
  assert_true(d_bad_color.author is None)
  assert_eq(
    batch.origins[1].fidelity.unwrap().semantic_fidelity,
    @v3.FIDELITY_EXACT_SEMANTIC,
  )
  assert_eq(
    batch.origins[2].fidelity.unwrap().semantic_fidelity,
    @v3.FIDELITY_EXACT_SEMANTIC,
  )
  for r in batch.records {
    assert_eq(@validation.validate_record(r).length(), 0)
  }
}

///|
test "逆向导入：lossy 标记与损坏/非字符串载体被拒绝" {
  let adapter : &@adapter_api.DanmakuAdapter = @json.FiveDmJsonAdapter::new()
  let idp : &@identity.RecordIdProvider = @identity.DeterministicRecordIdProvider::new(
    1764400000000L,
  )
  // 数组形态 lossy
  let lossy_arr = @utf8.encode(
    "{\"data\":[[1,0,16777215,\"u\",\"x\",\"lossy\"]]}",
  )
  let r1 : Result[@v3.DanmakuBundle, Error] = try Ok(
    adapter.import_bytes(lossy_arr, idp),
  ) catch {
    e => Err(e)
  }
  match r1 {
    Ok(_) => fail("有损产物重导入必须被拒绝")
    Err(e) =>
      match e {
        @adapter_api.AdapterError::LossyReimportRejected(msg) =>
          assert_true(msg.contains("5dm"))
        _ => fail("错误类型应为 LossyReimportRejected")
      }
  }
  // 对象形态 lossy
  let lossy_obj = @utf8.encode(
    "{\"data\":[{\"time\":1,\"type\":0,\"color\":255,\"text\":\"x\",\"dan_any\":\"lossy\"}]}",
  )
  let r2 : Result[@v3.DanmakuBundle, Error] = try Ok(
    adapter.import_bytes(lossy_obj, idp),
  ) catch {
    e => Err(e)
  }
  match r2 {
    Ok(_) => fail("对象形态 lossy 必须被拒绝")
    Err(e) =>
      match e {
        @adapter_api.AdapterError::LossyReimportRejected(_) => ()
        _ => fail("错误类型应为 LossyReimportRejected")
      }
  }
  // 损坏的内嵌载体（非法 hex）
  let bad = @utf8.encode(
    "{\"data\":[[1,0,16777215,\"u\",\"x\",\"zz\"]]}",
  )
  let r3 : Result[@v3.DanmakuBundle, Error] = try Ok(
    adapter.import_bytes(bad, idp),
  ) catch {
    e => Err(e)
  }
  match r3 {
    Ok(_) => fail("损坏的内嵌载体必须拒绝")
    Err(e) =>
      match e {
        @adapter_api.AdapterError::MalformedInput(msg) =>
          assert_true(msg.contains("5dm"))
        _ => fail("错误类型应为 MalformedInput")
      }
  }
  // 非字符串 dan_any 字段
  let bad_type = @utf8.encode(
    "{\"data\":[[1,0,16777215,\"u\",\"x\",123]]}",
  )
  let r4 : Result[@v3.DanmakuBundle, Error] = try Ok(
    adapter.import_bytes(bad_type, idp),
  ) catch {
    e => Err(e)
  }
  match r4 {
    Ok(_) => fail("非字符串内嵌载体必须拒绝")
    Err(e) =>
      match e {
        @adapter_api.AdapterError::MalformedInput(msg) =>
          assert_true(msg.contains("内嵌载体非字符串"))
        _ => fail("错误类型应为 MalformedInput")
      }
  }
}

///|
test "原生导出 round-trip：五元组还原、原值回放、根 dan_any 与摘要一致" {
  let adapter : &@adapter_api.DanmakuAdapter = @json.FiveDmJsonAdapter::with_media_id(
    "m-1",
  )
  let idp : &@identity.RecordIdProvider = @identity.DeterministicRecordIdProvider::new(
    1764400000000L,
  )
  let batch = adapter.import_bytes(@utf8.encode(mixed_sample()), idp)
  let transformer : &@adapter_api.DanmakuTransformer = @json.FiveDmJsonTransformer::new()
  let out = transformer.export_bytes(batch)
  let root = @jsonlib.parse(
    @utf8.decode(out.clamped_view()),
    preserve_number_repr=true,
  )
  guard! root is @jsonlib.Json::Object(m)
  guard! m.get("dan_any") is Some(@jsonlib.Json::Object(info))
  guard! info.get("client") is Some(@jsonlib.Json::String(client))
  assert_eq(client, "dan-any")
  guard! info.get("transformer") is Some(@jsonlib.Json::String(tr))
  assert_eq(tr, "dan_any.transformer.5dm-json")
  guard! info.get("data") is Some(@jsonlib.Json::String(data))
  assert_eq(data, "m-1")
  guard! m.get("code") is Some(@jsonlib.Json::Number(code, ..))
  assert_eq(code, 0.0)
  guard! m.get("data") is Some(@jsonlib.Json::Array(rows))
  assert_eq(rows.length(), 3)
  // 原生 5dm 来源：无第 6 段
  guard! rows[0] is @jsonlib.Json::Array(r0)
  assert_eq(r0.length(), 5)
  guard! r0[0] is @jsonlib.Json::Number(_, repr~)
  assert_eq(repr, Some("8.04"))
  guard! r0[1] is @jsonlib.Json::Number(type0, ..)
  assert_eq(type0, 0.0)
  guard! r0[2] is @jsonlib.Json::Number(color0, ..)
  assert_eq(color0, 16777215.0)
  guard! r0[3] is @jsonlib.Json::String(user0)
  assert_eq(user0, "0")
  guard! r0[4] is @jsonlib.Json::String(text0)
  assert_eq(text0, "滚动")
  // 第 2 条保留原始数值 type 与 #RRGGBB 颜色串
  guard! rows[1] is @jsonlib.Json::Array(r1)
  guard! r1[1] is @jsonlib.Json::Number(type1, ..)
  assert_eq(type1, 1.0)
  guard! r1[2] is @jsonlib.Json::String(color1)
  assert_eq(color1, "#ff0000")
  guard! r1[3] is @jsonlib.Json::String(user1)
  assert_eq(user1, "u")
  // 第 3 条保留原始字符串 type 与 rgb() 颜色串
  guard! rows[2] is @jsonlib.Json::Array(r2)
  guard! r2[1] is @jsonlib.Json::String(type2)
  assert_eq(type2, "bottom")
  guard! r2[2] is @jsonlib.Json::String(color2)
  assert_eq(color2, "rgb(0,255,0)")
  guard! r2[3] is @jsonlib.Json::String(user2)
  assert_eq(user2, "")
  // 重导入语义摘要一致
  let back = adapter.import_bytes(out, idp)
  assert_eq(back.records.length(), 3)
  for i in 0..<3 {
    assert_eq(
      back.records[i].content_digest.unwrap(),
      batch.records[i].content_digest.unwrap(),
    )
    assert_eq(back.records[i].data.unwrap(), batch.records[i].data.unwrap())
  }
}

///|
test "跨格式 Embed / Lossy / Pure 与配置导出" {
  let adapter : &@adapter_api.DanmakuAdapter = @json.FiveDmJsonAdapter::new()
  let idp : &@identity.RecordIdProvider = @identity.DeterministicRecordIdProvider::new(
    1764400000000L,
  )
  let batch = foreign_batch()
  // Embed 默认：第 6 段 hex(DanmakuRecord)，重导入无损还原
  let transformer : &@adapter_api.DanmakuTransformer = @json.FiveDmJsonTransformer::new()
  let out = transformer.export_bytes(batch)
  let root = @jsonlib.parse(@utf8.decode(out.clamped_view()))
  guard! root is @jsonlib.Json::Object(m)
  assert_true(m.get("dan_any") is Some(@jsonlib.Json::Object(_)))
  guard! m.get("data") is Some(@jsonlib.Json::Array(rows))
  guard! rows[0] is @jsonlib.Json::Array(row)
  assert_eq(row.length(), 6)
  guard! row[1] is @jsonlib.Json::Number(type_val, ..)
  assert_eq(type_val, 1.0)
  guard! row[2] is @jsonlib.Json::Number(color_val, ..)
  assert_eq(color_val, 65280.0)
  guard! row[3] is @jsonlib.Json::String(author)
  assert_eq(author, "mid-x")
  guard! row[4] is @jsonlib.Json::String(content)
  assert_eq(content, "<bas>x</bas>")
  guard! row[5] is @jsonlib.Json::String(embedded)
  assert_true(embedded.length() > 0)
  assert_true(embedded != "lossy")
  let back = adapter.import_bytes(out, idp)
  assert_eq(back.records.length(), 1)
  assert_eq(back.records[0].id, "foreign-1")
  assert_eq(
    back.records[0].content_digest.unwrap(),
    batch.records[0].content_digest.unwrap(),
  )
  let d_back = back.records[0].data.unwrap()
  assert_eq(d_back.author.unwrap().id.unwrap(), { domain: "bili", id: "mid-x" })
  assert_eq(d_back.send_time.unwrap(), { seconds: 1764400000L, nanos: 0 })
  assert_eq(d_back.appearance.unwrap().font.unwrap().opacity, Some(80U))
  assert_true(d_back.classification.unwrap().tags.contains(@v3.Tag::TAG_ADVANCED))
  assert_eq(@validation.validate_record(back.records[0]).length(), 0)
  // Lossy：第 6 段 "lossy"，重导入被拒绝
  let lossy : &@adapter_api.DanmakuTransformer = @json.FiveDmJsonTransformer::with_options(
    @json.FiveDmEmbedMode::Lossy,
  )
  let out_lossy = lossy.export_bytes(batch)
  let root_l = @jsonlib.parse(@utf8.decode(out_lossy.clamped_view()))
  guard! root_l is @jsonlib.Json::Object(ml)
  guard! ml.get("data") is Some(@jsonlib.Json::Array(rows_l))
  guard! rows_l[0] is @jsonlib.Json::Array(row_l)
  assert_eq(row_l.length(), 6)
  guard! row_l[5] is @jsonlib.Json::String(flag)
  assert_eq(flag, "lossy")
  let r_lossy : Result[@v3.DanmakuBundle, Error] = try Ok(
    adapter.import_bytes(out_lossy, idp),
  ) catch {
    e => Err(e)
  }
  match r_lossy {
    Ok(_) => fail("Lossy 产物重导入必须被拒绝")
    Err(e) =>
      match e {
        @adapter_api.AdapterError::LossyReimportRejected(_) => ()
        _ => fail("错误类型应为 LossyReimportRejected")
      }
  }
  // Pure：根 dan_any 与第 6 段均省略
  let pure : &@adapter_api.DanmakuTransformer = @json.FiveDmJsonTransformer::with_options(
    @json.FiveDmEmbedMode::Pure,
  )
  let out_pure = pure.export_bytes(batch)
  let root_p = @jsonlib.parse(@utf8.decode(out_pure.clamped_view()))
  guard! root_p is @jsonlib.Json::Object(mp)
  assert_true(mp.get("dan_any") is None)
  guard! mp.get("data") is Some(@jsonlib.Json::Array(rows_p))
  guard! rows_p[0] is @jsonlib.Json::Array(row_p)
  assert_eq(row_p.length(), 5)
  // 配置导出：EXPORT_EMBED_MODE_NONE → 同 Pure
  let none_cfg = encode_export_options({
    ..@v3.AdapterExportOptions::default(),
    embed_mode: Some(@v3.ExportEmbedMode::EXPORT_EMBED_MODE_NONE),
  })
  let out_cfg = transformer.export_bytes_with_config(batch, none_cfg)
  let root_c = @jsonlib.parse(@utf8.decode(out_cfg.clamped_view()))
  guard! root_c is @jsonlib.Json::Object(mc)
  assert_true(mc.get("dan_any") is None)
  guard! mc.get("data") is Some(@jsonlib.Json::Array(rows_c))
  guard! rows_c[0] is @jsonlib.Json::Array(row_c)
  assert_eq(row_c.length(), 5)
  // 配置：LOSSY → 第 6 段 lossy
  let lossy_cfg = encode_export_options({
    ..@v3.AdapterExportOptions::default(),
    embed_mode: Some(@v3.ExportEmbedMode::EXPORT_EMBED_MODE_LOSSY),
  })
  let out_lcfg = transformer.export_bytes_with_config(batch, lossy_cfg)
  let root_lc = @jsonlib.parse(@utf8.decode(out_lcfg.clamped_view()))
  guard! root_lc is @jsonlib.Json::Object(mlc)
  guard! mlc.get("data") is Some(@jsonlib.Json::Array(rows_lc))
  guard! rows_lc[0] is @jsonlib.Json::Array(row_lc)
  guard! row_lc[5] is @jsonlib.Json::String(flag_c)
  assert_eq(flag_c, "lossy")
}

///|
test "FiveDmJsonExportSession：分片预算与单次导出逐字节一致" {
  let adapter : &@adapter_api.DanmakuAdapter = @json.FiveDmJsonAdapter::with_media_id(
    "m-1",
  )
  let idp : &@identity.RecordIdProvider = @identity.DeterministicRecordIdProvider::new(
    1764400000000L,
  )
  let batch = adapter.import_bytes(@utf8.encode(mixed_sample()), idp)
  let transformer = @json.FiveDmJsonTransformer::new()
  let one_shot = @adapter_api.DanmakuTransformer::export_bytes(transformer, batch)
  for budget in [1, 7, 1000] {
    let session = @json.FiveDmJsonExportSession::new(transformer, batch)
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
  // new_with_config 会话与 export_bytes_with_config 一致
  let none_cfg = encode_export_options({
    ..@v3.AdapterExportOptions::default(),
    embed_mode: Some(@v3.ExportEmbedMode::EXPORT_EMBED_MODE_NONE),
  })
  let session_cfg = @json.FiveDmJsonExportSession::new_with_config(
    transformer,
    batch,
    none_cfg,
  )
  let mut out_cfg : Bytes = Bytes::make(0, b'\x00')
  let mut n = 0
  while n < 1000 {
    n += 1
    match session_cfg.step(2) {
      @adapter_api.ExportStep::Running(_, _) => ()
      @adapter_api.ExportStep::Done(bytes) => {
        out_cfg = bytes
        break
      }
    }
  }
  assert_eq(
    out_cfg,
    @adapter_api.DanmakuTransformer::export_bytes_with_config(
      transformer,
      batch,
      none_cfg,
    ),
  )
}
