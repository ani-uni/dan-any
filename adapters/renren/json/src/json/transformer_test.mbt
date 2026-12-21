// 人人视频反向转换器测试。

///|
fn tdet() -> &@identity.RecordIdProvider {
  @identity.DeterministicRecordIdProvider::new(1700000000000L)
}

///|
fn timport(text : String) -> @v3.DanmakuBundle raise {
  let a = RenrenJsonAdapter::new()
  @adapter_api.DanmakuAdapter::import_bytes(a, @utf8.encode(text), tdet())
}

///|
fn texport(batch : @v3.DanmakuBundle) -> String raise {
  let a = RenrenJsonTransformer::new()
  let bytes = @adapter_api.DanmakuTransformer::export_bytes(a, batch)
  try {
    @utf8.decode(bytes)
  } catch {
    _ => ""
  }
}

///|
fn texport_policy(batch : @v3.DanmakuBundle, p : @adapter_api.ExportEmbedPolicy) -> String raise {
  let a = RenrenJsonTransformer::new()
  let bytes = RenrenJsonTransformer::export_with_policy(a, batch, p)
  try {
    @utf8.decode(bytes)
  } catch {
    _ => ""
  }
}

///|
fn ttry_import(text : String) -> Result[@v3.DanmakuBundle, Error] {
  try {
    Ok(timport(text))
  } catch {
    e => Err(e)
  }
}

test "静态 207 条：导出与官方原文逐字节完全一致" {
  let batch = timport(real_static)
  assert_eq(texport(batch), real_static)
}

test "静态：三次导出字节幂等" {
  let batch = timport(real_static)
  let a1 = texport(batch)
  let a2 = texport(batch)
  let a3 = texport(batch)
  assert_eq(a1, a2)
  assert_eq(a2, a3)
}

test "静态：导出→重导入→再导出字节稳定" {
  let b1 = timport(real_static)
  let out1 = texport(b1)
  let b2 = timport(out1)
  let out2 = texport(b2)
  assert_eq(out1, out2)
  assert_eq(b2.records.length(), 207)
}

test "静态：导出结果可被 detect 识别" {
  let batch = timport(real_static)
  let out = @utf8.encode(texport(batch))
  let a = RenrenJsonAdapter::new()
  assert_true(@adapter_api.DanmakuAdapter::detect(a, out))
}

test "变体样本：首轮导出归一为紧凑官方形态，二次稳定" {
  let b1 = timport(real_variants)
  let out1 = texport(b1)
  let b2 = timport(out1)
  let out2 = texport(b2)
  assert_eq(out1, out2)
  assert_true(out1.has_prefix("[{\"d\":\"哇啊啊啊啊啊终于出来了\""))
  assert_eq(b2.records.length(), 6)
}

test "动态：非空列表重建 envelope 与原文一致" {
  let batch = timport(dynamic_two)
  assert_eq(texport(batch), dynamic_two)
}

test "动态：空列表无记录可承载 doc，导出空数组但原始附件保留" {
  let batch = timport(dynamic_empty)
  assert_eq(batch.records.length(), 0)
  assert_eq(batch.attachments[0].data, @utf8.encode(dynamic_empty))
  assert_eq(texport(batch), "[]")
}

test "包装形态：根级 danmuList 重建" {
  let batch = timport(wrapped_items)
  assert_eq(texport(batch), wrapped_items)
}

test "包装形态：data 数组重建为 data 数组，不改写根级 danmuList" {
  let batch = timport(wrapped_data)
  assert_eq(texport(batch), wrapped_data)
}

test "混合文件：被跳过的空文本/非对象条目按原序合并回放" {
  let text = "[{\"d\":\"ok1\",\"p\":\"1.000,1,25,16777215,0,0,1,2,0,0,0\",\"a\":\"\",\"e\":\"\"},{\"d\":\"\",\"p\":\"2.000,1,25,16777215,0,0,1,3,0,0,0\",\"a\":\"\",\"e\":\"\"},99,{\"d\":\"ok2\",\"p\":\"4.000,1,25,16777215,0,0,1,4,0,0,0\",\"a\":\"\",\"e\":\"\"}]"
  let batch = timport(text)
  assert_eq(batch.records.length(), 2)
  assert_eq(texport(batch), text)
}

test "删除全部记录后导出空数组，不复活原始附件" {
  let batch = timport(real_static)
  let filtered : @v3.DanmakuBundle = {
    records: [],
    origins: batch.origins,
    origin_links: batch.origin_links,
    attachments: batch.attachments,
    header: None,
    preservation: batch.preservation,
    weight_signals: [],
    relations: [],
    merge_groups: [],
    dedupe_report: None,
    origin_metas: [],
  }
  assert_eq(texport(filtered), "[]")
}

test "原生记录不含 dan_any 载体" {
  let batch = timport(real_static)
  let out = texport(batch)
  assert_false(out.contains("dan_any"))
}

test "原生 p 未编辑时原串回放（键序与畸形形态保真）" {
  let batch = timport(minimal_item)
  let out = texport(batch)
  assert_true(out.contains("\"p\":\"0.000,1,25,16777215,0,0,1,2,0,0,0\""))
}

test "短 p 原样回放，不补成 11 段" {
  let text = "[{\"d\":\"short\",\"p\":\"1.000,1\",\"a\":\"\",\"e\":\"\"}]"
  let batch = timport(text)
  let out = texport(batch)
  assert_true(out.contains("\"p\":\"1.000,1\""))
}

test "有损策略：lossy 标记且重导入抛 LossyReimportRejected" {
  let batch = timport(real_static)
  let foreign : @v3.DanmakuBundle = {
    records: batch.records,
    origins: [],
    origin_links: [],
    attachments: batch.attachments,
    header: None,
    preservation: batch.preservation,
    weight_signals: [],
    relations: [],
    merge_groups: [],
    dedupe_report: None,
    origin_metas: [],
  }
  let out = texport_policy(foreign, @adapter_api.ExportEmbedPolicy::Lossy)
  assert_true(out.contains("\"dan_any\":\"lossy\""))
  match ttry_import(out) {
    Ok(_) => fail("lossy 产物应当拒绝")
    Err(e) =>
      match e {
        @adapter_api.AdapterError::LossyReimportRejected(_) => ()
        _ => fail("应当是 LossyReimportRejected")
      }
  }
}

test "跨格式记录：Embed 内嵌 hex 无损往返" {
  let batch = timport(real_static)
  let stripped : @v3.DanmakuBundle = {
    records: batch.records,
    origins: [],
    origin_links: [],
    attachments: batch.attachments,
    header: None,
    preservation: batch.preservation,
    weight_signals: [],
    relations: [],
    merge_groups: [],
    dedupe_report: None,
    origin_metas: [],
  }
  let out = texport(stripped)
  assert_true(out.contains("dan_any"))
  let b2 = timport(out)
  assert_eq(b2.records.length(), 207)
  assert_eq(texport(b2), out)
}

test "跨格式：位置/字号/透明度语义由 dan_any 保留，p 重建为官方 11 段" {
  let semantic : @v3.Danmaku = {
    time: Some({ position_ms: 5000U, duration_ms: None }),
    author: Some({ id: Some({ domain: "other", id: "u1" }) }),
    classification: Some({ tags: [] }),
    appearance: Some({
      placement: @v3.Placement::PLACEMENT_TOP,
      font: Some({
        size_px: Some(25U),
        color_argb: Some(4278190335U),
        opacity: Some(80U),
        gradient: None, bold: Some(true),
      }),
    }),
    content: Some({ body: @v3.DanmakuContent_Body::Text("跨格式") }),
    send_time: None,
  }
  let rec : @v3.DanmakuRecord = {
    id: "foreign-1",
    data: Some(semantic),
    content_digest: Some(@digest.semantic_digest(semantic)),
  }
  let batch : @v3.DanmakuBundle = {
    records: [rec],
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
  let out = texport(batch)
  assert_true(out.contains("\"p\":\"5.000,1,25,255,0,0,u1,,0,0,0\""))
  assert_true(out.contains("dan_any"))
  let back = timport(out)
  assert_eq(back.records.length(), 1)
  assert_eq(back.records[0].id, "foreign-1")
  match back.records[0].data {
    Some(d) => {
      assert_eq(d.appearance.unwrap().placement, @v3.Placement::PLACEMENT_TOP)
      assert_eq(d.appearance.unwrap().font.unwrap().size_px, Some(25U))
      assert_eq(d.appearance.unwrap().font.unwrap().opacity, Some(80U))
      assert_eq(d.time.unwrap().position_ms, 5000U)
    }
    None => fail("data 应当存在")
  }
}

test "缺 ID 的两条记录：两次导出字节一致（origin 不坍缩）" {
  let text = "[{\"d\":\"a\",\"p\":\"1.000,1,25,16777215,0,0,1,,0,0,0\",\"a\":\"\",\"e\":\"\"},{\"d\":\"b\",\"p\":\"2.000,1,25,16777215,0,0,1,,0,0,0\",\"a\":\"\",\"e\":\"\"}]"
  let a = RenrenJsonAdapter::new()
  let t = RenrenJsonTransformer::new()
  let b1 = @adapter_api.DanmakuAdapter::import_bytes(
    a,
    @utf8.encode(text),
    @identity.DeterministicRecordIdProvider::new(1L),
  )
  for o in b1.origins {
    assert_true(o.source_danmaku is None)
    assert_true(@json_ext.read_platform_id(o) is None)
  }
  let o1 = @utf8.decode(@adapter_api.DanmakuTransformer::export_bytes(t, b1))
  let b2 = @adapter_api.DanmakuAdapter::import_bytes(
    a,
    @utf8.encode(o1),
    @identity.DeterministicRecordIdProvider::new(1L),
  )
  let o2 = @utf8.decode(@adapter_api.DanmakuTransformer::export_bytes(t, b2))
  assert_eq(o1, o2)
  assert_true(o1.contains("\"d\":\"a\""))
  assert_true(o1.contains("\"d\":\"b\""))
}

test "doc 未知根级 p 不遮蔽条目自身的 p" {
  let text = "{\"requestId\":\"r\",\"code\":\"0000\",\"msg\":\"Success\",\"recordsTotal\":1,\"p\":\"evil\",\"data\":{\"danmuList\":[{\"d\":\"x\",\"p\":\"1.000,1,25,16777215,0,0,1,2,0,0,0\",\"a\":\"\",\"e\":\"\"}],\"guide\":\"g\"}}"
  let batch = timport(text)
  assert_eq(texport(batch), text)
}

test "未知顶层 avatar 不被伪装成 a 字段" {
  let text = "[{\"d\":\"x\",\"p\":\"1.000,1,25,16777215,0,0,1,2,0,0,0\",\"avatar\":\"evil\"}]"
  let batch = timport(text)
  assert_eq(texport(batch), text)
}

test "transformer info" {
  let t : &@adapter_api.DanmakuTransformer = RenrenJsonTransformer::new()
  let info = @adapter_api.DanmakuTransformer::info(t)
  assert_eq(info.id, "dan_any.transformer.renren-json")
  assert_eq(info.format_string(), "renren.json")
  assert_eq(info.version, "0.1.0")
}


test "原生 p 在标准语义被编辑后重生成（不覆盖编辑）" {
  let batch = timport(minimal_item)
  // 编辑正文与时间
  let rec0 = batch.records[0]
  let d0 = rec0.data.unwrap()
  let edited : @v3.Danmaku = {
    ..d0,
    content: Some({ body: @v3.DanmakuContent_Body::Text("edited") }),
    time: Some({ position_ms: 5000U, duration_ms: None }),
  }
  let edited_batch : @v3.DanmakuBundle = {
    ..batch,
    records: [{ ..rec0, data: Some(edited) }],
  }
  let out = texport(edited_batch)
  assert_true(out.contains("\"d\":\"edited\""))
  // p[0] 从 0.000 改为 5.000
  assert_true(out.contains("\"p\":\"5.000,"))
  assert_false(out.contains("\"p\":\"0.000,"))
}
