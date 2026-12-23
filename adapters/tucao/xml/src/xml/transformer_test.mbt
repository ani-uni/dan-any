// tucao XML 导出转换器测试：
// - 原生记录 p 原样回放 + 再次导入一致
// - 跨格式记录：Embed 内嵌（重导入无损还原）/ Lossy 拒绝重导入
// - 文本转义、默认值、空批、客户端标记

///|
fn tdet() -> &@identity.RecordIdProvider {
  @identity.DeterministicRecordIdProvider::new(1700000000000L)
}

///|
fn imp(text : String) -> @v3.DanmakuBundle raise {
  let a = TucaoXmlAdapter::with_player_id("11-4037020-1-1")
  @adapter_api.DanmakuAdapter::import_bytes(a, @utf8.encode(text), tdet())
}

///|
fn exp(batch : @v3.DanmakuBundle) -> String raise {
  let t = TucaoXmlTransformer::new()
  @utf8.decode(
    @adapter_api.DanmakuTransformer::export_bytes(t, batch).clamped_view(),
  )
}

///|
fn exp_lossy(batch : @v3.DanmakuBundle) -> String raise {
  let t = TucaoXmlTransformer::with_options(@adapter_api.ExportEmbedPolicy::Lossy)
  @utf8.decode(
    @adapter_api.DanmakuTransformer::export_bytes(t, batch).clamped_view(),
  )
}

///|
fn raw_p_of(batch : @v3.DanmakuBundle, record_id : String) -> String? {
  for l in batch.origin_links {
    if l.record_id == record_id {
      for att in l.origins {
        for o in batch.origins {
          if o.id == att.origin_id {
            let m = @json_ext.read_ext_object(o, "tucao.raw")
            let p = @json_ext.jstr(m, "p")
            if p is Some(_) {
              return p
            }
          }
        }
      }
    }
  }
  None
}

///|
fn data_of(rec : @v3.DanmakuRecord) -> @v3.Danmaku {
  match rec.data {
    Some(d) => d
    None => abort("record without data")
  }
}

///|
fn mk_record(
  id : String,
  pos : UInt32?,
  placement : @v3.Placement,
  size : UInt32?,
  color : UInt32?,
  send : Int64?,
  text : String,
) -> @v3.DanmakuRecord {
  let data : @v3.Danmaku = {
    time: match pos {
      Some(ms) => Some({ position_ms: ms, duration_ms: None, })
      None => None
    },
    author: None,
    classification: Some({ tags: [], }),
    appearance: Some({
      placement,
      font: Some({
        size_px: size,
        color_argb: color,
        opacity: None,
        gradient: None, bold: None,
      }),
    }),
    content: Some({ body: @v3.DanmakuContent_Body::Text(text), }),
    send_time: match send {
      Some(sec) => Some({ seconds: sec, nanos: 0, })
      None => None
    },
  }
  { id, data: Some(data), content_digest: Some(@digest.semantic_digest(data)), }
}

///|
fn batch_of(records : Array[@v3.DanmakuRecord]) -> @v3.DanmakuBundle {
  {
    records,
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
}

///|
fn ext_of(
  o : @v3.OriginRecord,
  payload_type : String,
) -> Map[String, @json.Json] {
  @json_ext.read_ext_object(o, payload_type)
}

///|
test "原生往返：17 条 p 原样回放，再导入语义不变" {
  let b1 = imp(real_small)
  let out = exp(b1)
  // 站点字节布局 + 产物标记
  assert_true(
    out.has_prefix("<?xml version=\"1.0\" encoding=\"utf-8\"?><i><dan_any "),
  )
  assert_true(out.contains("<dan_any client=\"dan-any\" impl=\"mbt\""))
  assert_true(out.contains("transformer=\"dan_any.transformer.tucao-xml\""))
  assert_true(out.has_suffix("\n</i>"))
  // 每条 p 原样
  assert_true(out.contains("<d p='329.9,1,25,16777215,1409441773'>sf</d>"))
  assert_true(
    out.contains(
      "<d p='3424.8,1,25,16777215,1412743541'>57分钟福利  我是老司机</d>",
    ),
  )
  // 再导入
  let b2 = imp(out)
  assert_eq(b2.records.length(), 17)
  for i in 0..<17 {
    let r1 = b1.records[i]
    let r2 = b2.records[i]
    assert_eq(raw_p_of(b2, r2.id), raw_p_of(b1, r1.id))
    assert_eq(data_of(r1).time, data_of(r2).time)
    assert_eq(
      data_of(r1).appearance.unwrap().placement,
      data_of(r2).appearance.unwrap().placement,
    )
    assert_eq(
      data_of(r1).appearance.unwrap().font,
      data_of(r2).appearance.unwrap().font,
    )
    assert_eq(data_of(r1).send_time, data_of(r2).send_time)
  }
  // 第二次导入识别到产物标记
  match b2.preservation {
    Some(p) =>
      match p.note {
        Some(n) => assert_true(n.contains("检测到 dan_any 产物标记"))
        None => abort("missing note")
      }
    None => abort("missing preservation")
  }
}

///|
test "原生往返：文本实体重新转义" {
  let b1 = imp(mixed)
  let out = exp(b1)
  assert_true(out.contains("普通 &lt;tag&gt; &amp; amp"))
  assert_true(out.contains("cdata &lt;text&gt;"))
  let b2 = imp(out)
  // 文本逐条一致（空正文那条在第一次导入已跳过）
  assert_eq(b2.records.length(), 13)
  for i in 0..<13 {
    let t1 = match data_of(b1.records[i]).content.unwrap().body {
      @v3.DanmakuContent_Body::Text(s) => s
      @v3.DanmakuContent_Body::Native(b) => @utf8.decode(b.clamped_view())
      _ => ""
    }
    let t2 = match data_of(b2.records[i]).content.unwrap().body {
      @v3.DanmakuContent_Body::Text(s) => s
      @v3.DanmakuContent_Body::Native(b) => @utf8.decode(b.clamped_view())
      _ => ""
    }
    assert_eq(t1, t2)
  }
}

///|
test "跨格式语义导出：TOP→2 / BOTTOM→3 / 默认字号颜色 / 时间 3 位小数" {
  let b = batch_of([
    mk_record(
      "r-scroll",
      Some(1500U),
      @v3.Placement::PLACEMENT_SCROLL_RTL,
      Some(30U),
      Some(0xFF112233U),
      Some(1700000000L),
      "hello",
    ),
    mk_record(
      "r-top",
      Some(2500U),
      @v3.Placement::PLACEMENT_TOP,
      None,
      None,
      None,
      "top",
    ),
    mk_record(
      "r-bottom",
      Some(3500U),
      @v3.Placement::PLACEMENT_BOTTOM,
      None,
      None,
      None,
      "bottom",
    ),
    mk_record(
      "r-ltr",
      Some(4500U),
      @v3.Placement::PLACEMENT_SCROLL_LTR,
      None,
      None,
      None,
      "ltr",
    ),
  ])
  let out = exp(b)
  assert_true(out.contains("<d p='1.5,1,30,1122867,1700000000' dan_any='"))
  assert_true(out.contains("'>hello</d>"))
  assert_true(out.contains("2.5,2,25,16777215,0"))
  assert_true(out.contains("3.5,3,25,16777215,0"))
  assert_true(out.contains("4.5,6,25,16777215,0"))
}

///|
test "Embed 内嵌：重导入无损还原（id / 语义 / 作者全取内嵌）" {
  let b1 = batch_of([
    mk_record(
      "r-1",
      Some(1234U),
      @v3.Placement::PLACEMENT_TOP,
      Some(27U),
      Some(0xFFFF0000U),
      Some(1700000001L),
      "弹幕 A",
    ),
    mk_record(
      "r-2",
      None,
      @v3.Placement::PLACEMENT_BOTTOM,
      None,
      None,
      None,
      "弹幕 B",
    ),
  ])
  let out = exp(b1)
  assert_true(out.contains("dan_any='"))
  let b2 = imp(out)
  assert_eq(b2.records.length(), 2)
  assert_eq(b2.records[0].id, "r-1")
  assert_eq(b2.records[1].id, "r-2")
  assert_eq(data_of(b2.records[0]).time, data_of(b1.records[0]).time)
  assert_eq(
    data_of(b2.records[0]).appearance,
    data_of(b1.records[0]).appearance,
  )
  assert_eq(data_of(b2.records[0]).send_time, data_of(b1.records[0]).send_time)
  assert_eq(data_of(b2.records[1]).time, None)
  // 记号：还原来源带 restored 标记，导出仍走 Embed 而不是原生回放
  let o = b2.origins[0]
  assert_true(
    o.extensions.iter().any(e => e.payload_type == @dan_any.RESTORED_CARRIER_EXT_TYPE),
  )
  match o.fidelity {
    Some(f) => assert_eq(f.semantic_fidelity, @v3.FIDELITY_EXACT_SEMANTIC)
    None => abort("missing fidelity")
  }
  let out2 = exp(b2)
  assert_true(out2.contains("dan_any='"))
  let b3 = imp(out2)
  assert_eq(b3.records[0].id, "r-1")
}

///|
test "Lossy 策略：写 lossy 哨兵，重导入被拒绝" {
  let b = batch_of([
    mk_record(
      "r-1",
      Some(1000U),
      @v3.Placement::PLACEMENT_SCROLL_RTL,
      None,
      None,
      None,
      "x",
    ),
  ])
  let out = exp_lossy(b)
  assert_true(out.contains("dan_any='lossy'"))
  let r : Result[@v3.DanmakuBundle, Error] = Ok(imp(out)) catch { e => Err(e) }
  match r {
    Ok(_) => abort("expected LossyReimportRejected")
    Err(e) =>
      match e {
        @adapter_api.AdapterError::LossyReimportRejected(_) => ()
        _ => abort("unexpected error: \{e}")
      }
  }
}

///|
test "转义：正文含 < & > 引号，回读一致" {
  let text = "A<B & C>D 'E' \"F\" 中文"
  let b = batch_of([
    mk_record(
      "r-1",
      Some(0U),
      @v3.Placement::PLACEMENT_SCROLL_RTL,
      Some(25U),
      Some(0xFFFFFFFFU),
      Some(1L),
      text,
    ),
  ])
  let out = exp(b)
  assert_true(out.contains("A&lt;B &amp; C&gt;D 'E' \"F\""))
  let b2 = imp(out)
  match data_of(b2.records[0]).content.unwrap().body {
    @v3.DanmakuContent_Body::Text(s) => assert_eq(s, text)
    _ => abort("expected Text")
  }
}

///|
test "空批：仍写声明 + 标记，回读为 0 条" {
  let b = batch_of([])
  let out = exp(b)
  assert_true(
    out.has_prefix("<?xml version=\"1.0\" encoding=\"utf-8\"?><i><dan_any "),
  )
  assert_true(out.has_suffix("/></i>"))
  let b2 = imp(out)
  assert_eq(b2.records.length(), 0)
  assert_eq(b2.attachments.length(), 1)
}

///|
test "原生记录的 raw p 与 mode 4/5/6/7 在导出时优先回放" {
  let src = "<?xml version=\"1.0\" encoding=\"utf-8\"?><i><d p='1,4,25,255,1700000001'>a</d>\n<d p='2,5,25,255,1700000002'>b</d>\n<d p='3,6,25,255,1700000003'>c</d>\n<d p='4,7,25,255,1700000004'>d</d>\n</i>"
  let b = imp(src)
  let out = exp(b)
  assert_true(out.contains("<d p='1,4,25,255,1700000001'>a</d>"))
  assert_true(out.contains("<d p='2,5,25,255,1700000002'>b</d>"))
  assert_true(out.contains("<d p='3,6,25,255,1700000003'>c</d>"))
  assert_true(out.contains("<d p='4,7,25,255,1700000004'>d</d>"))
}

///|
test "来源扩展：原生记录无 dan_any 属性；跨格式记录必有" {
  let native = exp(imp(real_small))
  let nl = match native.find("\n") {
    Some(i) => i
    None => 0
  }
  let first_line = native[nl + 1:].to_owned()
  assert_true(first_line.has_prefix("<d p='329.9,1,25,16777215,1409441773'>"))
  assert_false(first_line.contains("dan_any='"))
  // 跨格式（无来源）必有内嵌
  let b = batch_of([
    mk_record(
      "r-1",
      Some(1000U),
      @v3.Placement::PLACEMENT_SCROLL_RTL,
      None,
      None,
      None,
      "x",
    ),
  ])
  let out = exp(b)
  assert_true(out.contains("dan_any='"))
}

///|
test "内嵌还原记录的 tucao.raw 保留 p，但导出不复用为原生" {
  let b1 = batch_of([
    mk_record(
      "r-1",
      Some(1000U),
      @v3.Placement::PLACEMENT_TOP,
      None,
      None,
      None,
      "x",
    ),
  ])
  let b2 = imp(exp(b1))
  let o = b2.origins[0]
  assert_eq(
    @json_ext.jstr(ext_of(o, "tucao.raw"), "p"),
    Some("1,2,25,16777215,0"),
  )
  // restored 标记存在 → 非原生
  assert_true(
    o.extensions.iter().any(e => e.payload_type == @dan_any.RESTORED_CARRIER_EXT_TYPE),
  )
}

///|
test "原生记录被下游改过 placement → 重新生成 p 而不是回放原串" {
  let b1 = imp(real_small)
  let r0 = b1.records[0]
  let d0 = data_of(r0)
  let font = d0.appearance.unwrap().font
  let data2 : @v3.Danmaku = {
    ..d0,
    appearance: Some({ placement: @v3.Placement::PLACEMENT_TOP, font, }),
  }
  let r2 : @v3.DanmakuRecord = {
    id: r0.id,
    data: Some(data2),
    content_digest: Some(@digest.semantic_digest(data2)),
  }
  let b2 : @v3.DanmakuBundle = { ..b1, records: [r2], }
  let out = exp(b2)
  // mode 1→2（官网顶部口径），其余字段保持
  assert_true(out.contains("<d p='329.9,2,25,16777215,1409441773'>sf</d>"))
  assert_false(out.contains("<d p='329.9,1,25,16777215,1409441773'>sf</d>"))
}

///|
fn assert_tucao_strict_xml_ok(xml : String) -> Unit raise {
  let reader = @x.Reader::from_string(xml)
  let mut done = false
  while !done {
    let ev = reader.read_event()
    match ev.kind {
      @x.EventKind::Eof => done = true
      _ => ()
    }
  }
}

///|
test "XML 1.0 非法字符：导入允许、导出过滤并严格合法" {
  let dirty_in = "<?xml version=\"1.0\" encoding=\"utf-8\"?><i><d p='1.0,1,25,16777215,1700000000'>甲\u{08}乙</d></i>"
  let parsed = imp(dirty_in)
  assert_eq(parsed.records.length(), 1)
  match data_of(parsed.records[0]).content.unwrap().body {
    @v3.DanmakuContent_Body::Text(t) => assert_eq(t, "甲乙")
    _ => abort("expected text")
  }

  let b = batch_of([
    mk_record(
      "r-bs",
      Some(1000U),
      @v3.Placement::PLACEMENT_SCROLL_RTL,
      Some(25U),
      Some(0xFFFFFFFFU),
      Some(1700000000L),
      "甲\u{08}乙\u{00}\u{0B}\t\n\r😀\u{FFFE}\u{FFFF}",
    ),
  ])
  let out = exp(b)
  assert_tucao_strict_xml_ok(out)
  assert_false(out.contains("\u{08}"))
  assert_false(out.contains("\u{00}"))
  assert_false(out.contains("\u{FFFE}"))
  assert_false(out.contains("\u{FFFF}"))
  assert_true(out.contains(">甲乙\t\n\r😀</d>"))
}

