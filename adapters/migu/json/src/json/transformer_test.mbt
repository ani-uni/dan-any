// 咪咕视频反向转换器测试（§22/§23/§24）。

///|
fn tdet() -> &@identity.RecordIdProvider {
  @identity.DeterministicRecordIdProvider::new(1700000000000L)
}

///|
fn timport_text(text : String) -> @v3.DanmakuBundle raise {
  let a = MiguJsonAdapter::new()
  @adapter_api.DanmakuAdapter::import_bytes(a, @utf8.encode(text), tdet())
}

///|
fn texport(batch : @v3.DanmakuBundle) -> String raise {
  let t : &@adapter_api.DanmakuTransformer = MiguJsonTransformer::new()
  let bytes = @adapter_api.DanmakuTransformer::export_bytes(t, batch)
  try {
    @utf8.decode(bytes)
  } catch {
    _ => ""
  }
}

///|
fn texport_policy(batch : @v3.DanmakuBundle, p : @adapter_api.ExportEmbedPolicy) -> String raise {
  let a = MiguJsonTransformer::new()
  let bytes = MiguJsonTransformer::export_with_policy(a, batch, p)
  try {
    @utf8.decode(bytes)
  } catch {
    _ => ""
  }
}

test "导出：官方响应形状（code/message/body.result）" {
  let batch = timport_text(real_envelope)
  let out = texport(batch)
  assert_true(out.contains("\"code\":200"))
  assert_true(out.contains("\"message\":null"))
  assert_true(out.contains("\"body\""))
  assert_true(out.contains("\"result\""))
  assert_true(out.contains("五条悟"))
}

test "导出：5 条全部写出且保持官方顺序" {
  let batch = timport_text(real_envelope)
  let out = texport(batch)
  // 官方 result 本身不按 playtime 排序（22→54→43→17→36），导出必须保持原序
  assert_true(out.contains("五条悟"))
  assert_true(out.contains("打卡"))
  assert_true(out.contains("？？"))
  assert_true(out.contains("二刷了"))
  assert_true(out.contains("\"msg\":\"S\""))
  let i_first = out.find("五条悟").unwrap()
  let i_last = out.find("\"msg\":\"S\"").unwrap()
  assert_true(i_first < i_last)
}

test "导出：原生记录无 dan_any 键" {
  let batch = timport_text(real_envelope)
  let out = texport(batch)
  assert_false(out.contains("dan_any"))
}

test "导出：三次幂等字节一致" {
  let batch = timport_text(real_envelope)
  assert_eq(texport(batch), texport(batch))
  assert_eq(texport(batch), texport(batch))
}

test "往返：导出→重导入→再导出字节稳定" {
  let b1 = timport_text(real_envelope)
  let out1 = texport(b1)
  let b2 = timport_text(out1)
  let out2 = texport(b2)
  assert_eq(out1, out2)
  assert_eq(b2.records.length(), 5)
}

test "往返：逐字节保真（导出→重导入→再导出）" {
  let batch = timport_text(real_envelope)
  let out = texport(batch)
  // 键序按官方响应重排（导出用确定性键序），故不等于官方原文逐字节；
  // 但同一批数据任意两次导出必须逐字节相同，且重导入后字段不丢。
  let batch2 = timport_text(out)
  assert_eq(texport(batch2), out)
  assert_eq(batch2.records.length(), 5)
  assert_eq(batch2.origins.length(), 5)
}

test "往返：官方原文的全部字段值都保留" {
  let batch = timport_text(real_envelope)
  let out = texport(batch)
  for needle in [
    "6869605871794310072083", "18564671401793853136524", "16406327351738562416826",
    "17248140271732407807336", "16406327351738562416899",
    "#FAD29A,#FFCB8A,#FEB775", "#FFBFC9,#FF9EBF,#FF72AC", "FAD29A", "FBFFFF",
    "261110192752275", "1794310072286", "896207552", "18", "\"msg\":\"S\"",
  ] {
    assert_true(out.contains(needle))
  }
}

test "往返：bare 数组导出为官方形状后可再导入" {
  let b1 = timport_text(real_bare_array)
  let out = texport(b1)
  let b2 = timport_text(out)
  assert_eq(b2.records.length(), 1)
  assert_eq(texport(b2), out)
}

test "有损策略：lossy 标记且重导入抛 LossyReimportRejected" {
  let batch = timport_text(real_envelope)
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
  let r : Result[@v3.DanmakuBundle, Error] = try {
    Ok(timport_text(out))
  } catch {
    e => Err(e)
  }
  match r {
    Err(_) => ()
    Ok(_) => assert_false(true)
  }
}

test "跨格式记录：Embed 内嵌 hex 无损往返" {
  let batch = timport_text(real_envelope)
  // 去掉来源，使 adapter 走 Embed 路由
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
  let b2 = timport_text(out)
  assert_eq(b2.records.length(), 5)
  assert_eq(texport(b2), out)
}

test "transformer info" {
  let t : &@adapter_api.DanmakuTransformer = MiguJsonTransformer::new()
  let info = @adapter_api.DanmakuTransformer::info(t)
  assert_eq(info.id, "dan_any.transformer.migu-json")
  assert_eq(info.format_string(), "migu.json")
  assert_eq(info.version, "0.1.0")
}
