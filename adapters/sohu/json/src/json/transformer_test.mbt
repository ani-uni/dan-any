// 搜狐视频导出 / 反向转换器测试。

///|
fn texport(batch : @v3.DanmakuBundle) -> String raise {
  let t : &@adapter_api.DanmakuTransformer = SohuJsonTransformer::new()
  let bytes = @adapter_api.DanmakuTransformer::export_bytes(t, batch)
  @utf8.decode(bytes)
}

///|
fn texport_policy(batch : @v3.DanmakuBundle, p : @adapter_api.ExportEmbedPolicy) -> String raise {
  let a = SohuJsonTransformer::new()
  let bytes = SohuJsonTransformer::export_with_policy(a, batch, p)
  @utf8.decode(bytes)
}

test "完整响应：导出与官方原文逐字节一致" {
  let batch = import_text(real_response)
  assert_eq(texport(batch), real_response)
}

test "完整响应：三次导出字节幂等" {
  let batch = import_text(real_response)
  let a1 = texport(batch)
  let a2 = texport(batch)
  let a3 = texport(batch)
  assert_eq(a1, a2)
  assert_eq(a2, a3)
}

test "完整响应：导出→重导入→再导出字节稳定" {
  let b1 = import_text(real_response)
  let out1 = texport(b1)
  let b2 = import_text(out1)
  assert_eq(b2.records.length(), 5)
  let out2 = texport(b2)
  assert_eq(out1, out2)
  assert_eq(text_of(by_id(b2, "1205176780117331968")), "弹幕取消")
}

test "真实 22 条变体 / 20 条 t 对象：导出逐字节一致" {
  assert_eq(texport(import_text(real_curated)), real_curated)
  assert_eq(texport(import_text(real_object_t)), real_object_t)
}

test "info-only：导出仍是 info-only" {
  let batch = import_text(real_info_only)
  let out = texport(batch)
  assert_eq(out, real_info_only)
  assert_false(out.has_prefix("{\"msg\""))
}

test "原生记录：不写 dan_any 载体" {
  let out = texport(import_text(real_response))
  assert_false(out.contains("\"dan_any\""))
}

test "跨格式：无来源记录 Embed 内嵌 hex，重导入无损还原" {
  let b0 = import_text(real_response)
  let rec = b0.records[0]
  let naked : @v3.DanmakuBundle = {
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
  let out = texport(naked)
  assert_true(out.contains("\"dan_any\":\""))
  let b2 = import_text(out)
  assert_eq(b2.records.length(), 1)
  let r2 = by_id(b2, rec.id)
  assert_eq(text_of(r2), text_of(rec))
  assert_eq(position_of(r2), position_of(rec))
  assert_eq(color_of(r2), color_of(rec))
  assert_eq(send_ts_of(r2), send_ts_of(rec))
  assert_eq(
    r2.content_digest.unwrap().value,
    rec.content_digest.unwrap().value,
  )
}

test "有损策略：写 lossy 标记，重导入抛 LossyReimportRejected" {
  let batch = import_text(real_response)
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
  match try_import(out) {
    Ok(_) => fail("lossy 产物应当拒绝")
    Err(e) =>
      match e {
        @adapter_api.AdapterError::LossyReimportRejected(_) => ()
        _ => fail("应当是 LossyReimportRejected")
      }
  }
}

test "空记录：导出为默认空响应（原始字节在附件）" {
  let batch = import_text(real_empty)
  let out = texport(batch)
  assert_true(out.contains("\"comments\":[]"))
  assert_true(out.contains("\"status\":1"))
  assert_true(out.contains("\"dfopt\""))
}

test "边界样本：导出保留未知键与 recommend_comments" {
  let batch = import_text(real_variants)
  let out = texport(batch)
  assert_true(out.contains("\"extTag\":\"machine\""))
  assert_true(out.contains("\"templateId\":77"))
  assert_true(out.contains("\"extra_unknown\""))
  assert_true(out.contains("\"recommend_comments\""))
  assert_true(out.contains("推荐弹幕"))
}

test "边界样本：导出后重导入 13 条，文本集合不丢" {
  let b1 = import_text(real_variants)
  let out1 = texport(b1)
  let b2 = import_text(out1)
  assert_eq(b2.records.length(), 13)
  assert_eq(text_of(by_text(b2, "字符串选项")), "字符串选项")
  assert_eq(text_of(by_text(b2, "未知键")), "未知键")
  // 第二次导出稳定
  assert_eq(texport(b2), out1)
}

test "跨格式：重建 item 使用官方 15 键与默认 dfopt" {
  let b0 = import_text(real_response)
  let rec = b0.records[0]
  let naked : @v3.DanmakuBundle = {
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
  let out = texport(naked)
  for key in [
    "\"dd\"", "\"uid\"", "\"c\"", "\"star\"", "\"t\"", "\"v\"", "\"created\"",
    "\"name\"", "\"i\"", "\"photo\"", "\"fcount\"", "\"roleType\"", "\"roleId\"",
    "\"userVip\"", "\"type\"",
  ] {
    assert_true(out.contains(key))
  }
  assert_true(out.contains("\"dfopt\""))
}
