// 韩剧TV 弹幕 JSON 适配器测试。
//
// 样本来源：2026-11-30 实测抓取（hxqapi.hiyun.tv/api/danmu/playItem/list），
// 11 集 65 371 条中挑选 10 条代表集原样内嵌，详见仓库外
// hanjutv-research/hanjutv-api-research.md。
// 期望值来源：官方 APK 字符串池（DanmakuFlameMaster = R2L/FT/FB/L2R）+ 三个第三方
// 实现（dango / danmu_api / danmu-admin）+ 线上分布统计。

///|
fn det() -> &@identity.RecordIdProvider {
  @identity.DeterministicRecordIdProvider::new(1700000000000L)
}

///|
fn import_text(text : String) -> @v3.DanmakuBundle raise {
  let a = HanjutvJsonAdapter::new()
  @adapter_api.DanmakuAdapter::import_bytes(a, @utf8.encode(text), det())
}

///|
fn import_text_media(text : String, media : String) -> @v3.DanmakuBundle raise {
  let a = HanjutvJsonAdapter::with_media_id(media)
  @adapter_api.DanmakuAdapter::import_bytes(a, @utf8.encode(text), det())
}

///|
fn try_import(text : String) -> Result[@v3.DanmakuBundle, Error] {
  try {
    Ok(import_text(text))
  } catch {
    e => Err(e)
  }
}

///|
/// 从 origin 取扩展对象
fn ext(o : @v3.OriginRecord, payload_type : String) -> Map[String, @jsonlib.Json] {
  @json_ext.read_ext_object(o, payload_type)
}

///|
/// 按 did 找记录
fn by_id(batch : @v3.DanmakuBundle, id : String) -> @v3.DanmakuRecord {
  for r in batch.records {
    if r.id == id {
      return r
    }
  }
  abort("record not found: \{id}")
}

///|
/// 按 did 找 origin
fn origin_of(batch : @v3.DanmakuBundle, danmaku_id : String) -> @v3.OriginRecord {
  for o in batch.origins {
    match o.source_danmaku {
      Some(sd) =>
        if sd.id == danmaku_id {
          return o
        }
      None => ()
    }
  }
  abort("origin not found: \{danmaku_id}")
}

// ---------------------------------------------------------------------------
// detect / envelope
// ---------------------------------------------------------------------------

///|
test "detect：Raw / Bare / Wrapped 三种 envelope 都命中" {
  let a = HanjutvJsonAdapter::new()
  assert_true(@adapter_api.DanmakuAdapter::detect(a, @utf8.encode(real_envelope)))
  assert_true(@adapter_api.DanmakuAdapter::detect(a, @utf8.encode(real_bare_array)))
  assert_true(@adapter_api.DanmakuAdapter::detect(a, @utf8.encode(real_wrapped)))
  assert_true(@adapter_api.DanmakuAdapter::detect(a, @utf8.encode(minimal_item)))
  assert_true(@adapter_api.DanmakuAdapter::detect(a, @utf8.encode(rich_item)))
}

///|
test "detect：互不误判（其它平台形态与畸形输入）" {
  let a = HanjutvJsonAdapter::new()
  // aiyifan 形态（guid + contxt）
  assert_false(
    @adapter_api.DanmakuAdapter::detect(
      a,
      @utf8.encode("{\"ret\":200,\"data\":{\"info\":[{\"guid\":\"x\",\"contxt\":\"hi\",\"second\":1,\"position\":0,\"uid\":1}]}}"),
    ),
  )
  // ddplay 形态（comments + p/m）
  assert_false(
    @adapter_api.DanmakuAdapter::detect(
      a,
      @utf8.encode("{\"count\":1,\"comments\":[{\"cid\":1,\"p\":\"1.00,1,16777215,0\",\"m\":\"hi\"}]}"),
    ),
  )
  // 韩剧TV 形态但缺 tp（裸数组走严格五键签名 → 不命中）
  assert_false(
    @adapter_api.DanmakuAdapter::detect(
      a,
      @utf8.encode("[{\"did\":1,\"t\":0,\"con\":\"hi\",\"fs\":5,\"sc\":1}]"),
    ),
  )
  // 韩剧TV 形态但缺 did
  assert_false(
    @adapter_api.DanmakuAdapter::detect(
      a,
      @utf8.encode("[{\"t\":0,\"con\":\"hi\",\"fs\":5,\"sc\":1,\"tp\":1}]"),
    ),
  )
  // 空对象 / 空数组 / 非法 JSON / 空串
  assert_false(@adapter_api.DanmakuAdapter::detect(a, @utf8.encode("{}")))
  assert_false(@adapter_api.DanmakuAdapter::detect(a, @utf8.encode("[]")))
  assert_false(@adapter_api.DanmakuAdapter::detect(a, @utf8.encode("not json")))
  assert_false(@adapter_api.DanmakuAdapter::detect(a, @utf8.encode("")))
}

///|
test "detect：非对象元素混入时仍按扫描命中" {
  let a = HanjutvJsonAdapter::new()
  assert_true(
    @adapter_api.DanmakuAdapter::detect(
      a,
      @utf8.encode("[1,\"x\",{\"did\":1,\"t\":0,\"con\":\"hi\",\"fs\":5,\"sc\":1,\"tp\":1}]"),
    ),
  )
}

///|
test "envelope 判别：Raw / Wrapped / Bare 各归其位" {
  assert_true(detect_envelope(@utf8.encode(real_envelope)) is Some(HanjutvEnvelope::Raw(_)))
  assert_true(detect_envelope(@utf8.encode(real_wrapped)) is Some(HanjutvEnvelope::Wrapped(_)))
  assert_true(detect_envelope(@utf8.encode(real_bare_array)) is Some(HanjutvEnvelope::Bare(_)))
}

///|
test "doc 四字段不互相覆盖（data 层用 data_ 前缀）" {
  let env = detect_envelope(@utf8.encode(real_wrapped)).unwrap()
  let doc = doc_of(env)
  assert_true(doc.contains("data_rescode"))
  assert_true(doc.contains("data_more"))
  // Wrapped 的 data 层 rescode 不与顶层同名键冲突
  assert_eq(doc.get("data_rescode").unwrap(), @jsonlib.Json::number(0.0))
}

// ---------------------------------------------------------------------------
// 真实样本逐字段映射
// ---------------------------------------------------------------------------

///|
test "真实样本：10 条全部导入且记录数正确" {
  let b = import_text(real_envelope)
  assert_eq(b.records.length(), 10)
  assert_eq(b.origins.length(), 10)
  assert_eq(b.origin_links.length(), 10)
}

///|
test "did → 记录 id 与 source_danmaku.id（官方稳定 ID 直用）" {
  let b = import_text(real_envelope)
  let r = by_id(b, "459634633")
  let o = origin_of(b, "459634633")
  assert_eq(r.id, "459634633")
  assert_eq(o.platform, "hanjutv")
  assert_eq(o.format, "hanjutv.json")
  match o.source_danmaku {
    Some(sd) => {
      assert_eq(sd.domain, "hanjutv")
      assert_eq(sd.id, "459634633")
    }
    None => abort("source_danmaku missing")
  }
}

///|
test "t 毫秒直取 position_ms（含 t=0 与 t=332587）" {
  let b = import_text(real_envelope)
  let r0 = by_id(b, "454190929")
  assert_eq(r0.data.unwrap().time.unwrap().position_ms, 0U)
  let r1 = by_id(b, "454230763")
  assert_eq(r1.data.unwrap().time.unwrap().position_ms, 332587U)
  let r2 = by_id(b, "459634633")
  assert_eq(r2.data.unwrap().time.unwrap().position_ms, 10559U)
}

///|
test "tp=1 → SCROLL_RTL、tp=2 → TOP（不发 BOTTOM）" {
  let b = import_text(real_envelope)
  let scroll = by_id(b, "454498282")
  assert_eq(
    scroll.data.unwrap().appearance.unwrap().placement,
    @v3.Placement::PLACEMENT_SCROLL_RTL,
  )
  let top = by_id(b, "459634633")
  assert_eq(top.data.unwrap().appearance.unwrap().placement, @v3.Placement::PLACEMENT_TOP)
  // 全量样本里没有任何 BOTTOM
  for r in b.records {
    let p = r.data.unwrap().appearance.unwrap().placement
    assert_true(
      p == @v3.Placement::PLACEMENT_SCROLL_RTL || p == @v3.Placement::PLACEMENT_TOP,
    )
  }
}

///|
test "sc 补不透明 alpha → color_argb（纯色三条）" {
  let b = import_text(real_envelope)
  // #FFFFFF
  let white = by_id(b, "454190929")
  assert_eq(white.data.unwrap().appearance.unwrap().font.unwrap().color_argb, Some(4294967295U))
  // #FFA33F（渐变的起始色，标准侧取起始色）
  let orange = by_id(b, "454498282")
  assert_eq(
    orange.data.unwrap().appearance.unwrap().font.unwrap().color_argb,
    Some(4294943551U),
  )
  // #E70012（纯红，tp=1）
  let red = by_id(b, "459634633")
  assert_eq(red.data.unwrap().appearance.unwrap().font.unwrap().color_argb, Some(4293328914U))
  // #002E72（前导零不能丢）
  let navy = by_id(b, "454608675")
  assert_eq(navy.data.unwrap().appearance.unwrap().font.unwrap().color_argb, Some(4278201970U))
}

///|
test "色彩渐变：color_argb 取起始色 + 标准 TextGradient，不再记 FieldLoss" {
  let b = import_text(real_envelope)
  // #FFA33F → #FBEA72
  let r = by_id(b, "454498282")
  let font = r.data.unwrap().appearance.unwrap().font.unwrap()
  assert_eq(font.color_argb, Some(@sem.rgb_to_argb(16753471U)))
  assert_eq(font.color_argb, Some(4294943551U))
  // 标准渐变（2026-12-01 D9）：两色端 + 默认水平方向
  let g = font.gradient.unwrap()
  assert_eq(g.stops.length(), 2)
  assert_eq(g.stops[0].color_argb, 4294943551U)
  assert_eq(g.stops[1].color_argb, 4294699634U)
  assert_eq(g.angle_deg, None)
  let losses = b.preservation.unwrap().field_losses
  assert_false(losses.any(l => l.field_path == "[2].ec"))
}

///|
test "渐变双原值进 hanjutv.style（可往返）" {
  let b = import_text(real_envelope)
  let o = origin_of(b, "454498282")
  let style = ext(o, "hanjutv.style")
  assert_eq(style.get("sc").unwrap(), @jsonlib.Json::number(16753471.0))
  assert_eq(style.get("ec").unwrap(), @jsonlib.Json::number(16509554.0))
}

///|
test "sc==ec 的纯色不记 FieldLoss" {
  let b = import_text(real_envelope)
  let losses = b.preservation.unwrap().field_losses
  // [9] 是 #002E72 纯色条（did 454608675）
  assert_false(losses.any(l => l.field_path == "[9].ec"))
  assert_false(losses.any(l => l.field_path == "[9].sc"))
}

///|
test "缺 ec 的条目不记渐变损失（实测 9/65371）" {
  let b = import_text(real_envelope)
  let losses = b.preservation.unwrap().field_losses
  // [7] did=427513656 无 ec
  assert_false(losses.any(l => l.field_path == "[7].ec"))
}

///|
test "fs 恒 5 不发 size_px，原值进 hanjutv.style" {
  let b = import_text(real_envelope)
  for r in b.records {
    assert_eq(r.data.unwrap().appearance.unwrap().font.unwrap().size_px, None)
  }
  let o = origin_of(b, "459634633")
  let style = ext(o, "hanjutv.style")
  assert_eq(style.get("fs").unwrap(), @jsonlib.Json::number(5.0))
}

///|
test "不发 opacity、不建 tag、不置 send_time、无 author" {
  let b = import_text(real_envelope)
  for r in b.records {
    let d = r.data.unwrap()
    assert_eq(d.appearance.unwrap().font.unwrap().opacity, None)
    assert_eq(d.classification.unwrap().tags.length(), 0)
    assert_eq(d.send_time, None)
    assert_eq(d.author, None)
  }
}

///|
test "tp 原值进 hanjutv.origin_mode" {
  let b = import_text(real_envelope)
  let top = origin_of(b, "459634633")
  assert_eq(ext(top, "hanjutv.origin_mode").get("tp").unwrap(), @jsonlib.Json::number(2.0))
  let scroll = origin_of(b, "454498282")
  assert_eq(
    ext(scroll, "hanjutv.origin_mode").get("tp").unwrap(),
    @jsonlib.Json::number(1.0),
  )
}

///|
test "lc / bc / qua 只进 hanjutv.signals，不发 WeightSignal（对齐 bili like_count）" {
  let b = import_text(real_envelope)
  let o = origin_of(b, "427641609")
  let sig = ext(o, "hanjutv.signals")
  assert_eq(sig.get("lc").unwrap(), @jsonlib.Json::number(333.0))
  assert_eq(sig.get("bc").unwrap(), @jsonlib.Json::number(31.0))
  assert_eq(sig.get("qua").unwrap(), @jsonlib.Json::number(90.0))
  // lc 是点赞计数，不是平台权重：任何输入都不应产出 WeightSignal
  assert_eq(b.weight_signals.length(), 0)
}

///|
test "任何输入都不发 WeightSignal（lc 只是计数）" {
  let b = import_text(minimal_item)
  assert_eq(b.weight_signals.length(), 0)
  let r = import_text(rich_item)
  assert_eq(r.weight_signals.length(), 0)
}

///|
test "扩展载荷无重复（同一字段不出现在两个载荷）" {
  let b = import_text(real_envelope)
  for o in b.origins {
    for e in o.extensions {
      for k in @json_ext.read_ext_object(o, e.payload_type).keys() {
        if k == "t" || k == "tp" {
          // t/tp 只可能在 raw 或 origin_mode，不可能同时出现
          if e.payload_type == "hanjutv.raw" {
            let origin_mode = @json_ext.read_ext_object(o, "hanjutv.origin_mode")
            if k == "tp" && origin_mode.contains("tp") {
              abort("tp 同时出现在 raw 与 origin_mode")
            }
          }
        }
      }
    }
  }
}

// ---------------------------------------------------------------------------
// 保真
// ---------------------------------------------------------------------------

///|
test "原始字节整块内嵌（EXACT_BYTE）且记录级 Ordinal 定位" {
  let text = real_envelope
  let bytes = @utf8.encode(text)
  let b = import_text(text)
  assert_eq(b.attachments.length(), 1)
  assert_eq(@utf8.decode(b.attachments[0].data), text)
  assert_eq(
    @dan_any.hex_encode(Bytes::from_array(@crypto.sha256(bytes))),
    @dan_any.hex_encode(b.attachments[0].sha256),
  )
  for o in b.origins {
    assert_eq(o.fidelity.unwrap().byte_fidelity, @v3.Fidelity::FIDELITY_EXACT_BYTE)
  }
  for l in b.origin_links {
    match l.origins[0].locator {
      Some(_) => ()
      None => abort("locator missing")
    }
  }
}

///|
test "纯色与渐变条目均为 EXACT_SEMANTIC（渐变已进标准语义）" {
  let b = import_text(real_envelope)
  // 纯色 + 无任何损失 → EXACT_SEMANTIC
  let plain = origin_of(b, "454190929")
  assert_eq(
    plain.fidelity.unwrap().semantic_fidelity,
    @v3.Fidelity::FIDELITY_EXACT_SEMANTIC,
  )
  // 渐变 → EXACT_SEMANTIC（标准 TextGradient 完整承载双色）
  let grad = origin_of(b, "454498282")
  assert_eq(
    grad.fidelity.unwrap().semantic_fidelity,
    @v3.Fidelity::FIDELITY_EXACT_SEMANTIC,
  )
}

///|
test "全部记录通过 validate_record（0 issues）" {
  let b = import_text(real_envelope)
  for r in b.records {
    let issues = @validation.validate_record(r)
    assert_eq(issues.length(), 0)
  }
}

// ---------------------------------------------------------------------------
// 导入边界
// ---------------------------------------------------------------------------

///|
test "空文本弹幕跳过并记 FieldLoss（原始字节保留）" {
  let b = import_text(
    "{\"rescode\":0,\"more\":0,\"danmus\":[{\"did\":1,\"t\":0,\"con\":\"  \",\"fs\":5,\"sc\":1,\"tp\":1},{\"did\":2,\"t\":5,\"con\":\"ok\",\"fs\":5,\"sc\":1,\"tp\":1}]}",
  )
  assert_eq(b.records.length(), 1)
  assert_eq(b.records[0].id, "2")
  assert_true(b.preservation.unwrap().field_losses.any(l => l.field_path == "[0].con"))
}

///|
test "非对象元素跳过并记 FieldLoss" {
  let b = import_text(
    "{\"rescode\":0,\"more\":0,\"danmus\":[42,{\"did\":2,\"t\":5,\"con\":\"ok\",\"fs\":5,\"sc\":1,\"tp\":1}]}",
  )
  assert_eq(b.records.length(), 1)
  assert_true(b.preservation.unwrap().field_losses.any(l => l.field_path == "[0]"))
}

///|
test "负 t / 超 uint32 置空 + FieldLoss（不截断）" {
  let b = import_text(
    "{\"rescode\":0,\"more\":0,\"danmus\":[{\"did\":1,\"t\":-5,\"con\":\"a\",\"fs\":5,\"sc\":1,\"tp\":1},{\"did\":2,\"t\":4294967296,\"con\":\"b\",\"fs\":5,\"sc\":1,\"tp\":1}]}",
  )
  assert_eq(b.records.length(), 2)
  for r in b.records {
    assert_eq(r.data.unwrap().time, None)
  }
  let losses = b.preservation.unwrap().field_losses
  assert_true(losses.any(l => l.field_path == "[0].t"))
  assert_true(losses.any(l => l.field_path == "[1].t"))
}

///|
test "未观测的 tp 值按滚动 + FieldLoss（原始值保留在 raw）" {
  let b = import_text_media(
    "{\"rescode\":0,\"more\":0,\"danmus\":[{\"did\":1,\"t\":0,\"con\":\"a\",\"fs\":5,\"sc\":1,\"tp\":5}]}",
    "pid1",
  )
  assert_eq(
    b.records[0].data.unwrap().appearance.unwrap().placement,
    @v3.Placement::PLACEMENT_SCROLL_RTL,
  )
  assert_true(b.preservation.unwrap().field_losses.any(l => l.field_path == "[0].tp"))
  let raw = ext(b.origins[0], "hanjutv.raw")
  assert_eq(raw.get("tp").unwrap(), @jsonlib.Json::number(5.0))
}

///|
test "非法 sc（超 24 位 / 非数值）不置颜色 + 原始值保留" {
  let b = import_text(
    "{\"rescode\":0,\"more\":0,\"danmus\":[{\"did\":1,\"t\":0,\"con\":\"a\",\"fs\":5,\"sc\":4294967295,\"tp\":1},{\"did\":2,\"t\":0,\"con\":\"b\",\"fs\":5,\"sc\":\"red\",\"tp\":1}]}",
  )
  for r in b.records {
    assert_eq(r.data.unwrap().appearance.unwrap().font.unwrap().color_argb, None)
  }
  let losses = b.preservation.unwrap().field_losses
  assert_true(losses.any(l => l.field_path == "[0].sc"))
  assert_true(losses.any(l => l.field_path == "[1].sc"))
  let raw0 = ext(b.origins[0], "hanjutv.raw")
  assert_eq(raw0.get("sc").unwrap(), @jsonlib.Json::number(4294967295.0))
  let raw1 = ext(b.origins[1], "hanjutv.raw")
  assert_eq(raw1.get("sc").unwrap(), @jsonlib.Json::string("red"))
}

///|
test "缺 did 时由 Provider 生成记录 id 并记 FieldLoss" {
  let text = "{\"rescode\":0,\"more\":0,\"danmus\":[{\"t\":0,\"con\":\"a\",\"fs\":5,\"sc\":1,\"tp\":1}]}"
  let b = import_text(text)
  assert_eq(b.records.length(), 1)
  assert_true(b.records[0].id != "")
  assert_true(b.preservation.unwrap().field_losses.any(l => l.field_path == "[0].did"))
  assert_true(b.origins[0].source_danmaku is None)
  assert_true(@json_ext.read_platform_id(b.origins[0]) is None)
  let adapter : &@adapter_api.DanmakuAdapter = HanjutvJsonAdapter::new()
  let transformer : &@adapter_api.DanmakuTransformer = HanjutvJsonTransformer::new()
  @contract.assert_no_id_roundtrip_stable(adapter, transformer, @utf8.encode(text))
}

///|
test "空 danmus 数组：合法导入但零记录" {
  let b = import_text("{\"rescode\":0,\"more\":0,\"danmus\":[]}")
  assert_eq(b.records.length(), 0)
  assert_eq(b.attachments.length(), 1)
}

///|
test "import 非韩剧TV 形态抛 UnsupportedFormat" {
  let r = try_import("{\"hello\":1}")
  assert_true(r is Err(@adapter_api.AdapterError::UnsupportedFormat))
}

// ---------------------------------------------------------------------------
// 导出
// ---------------------------------------------------------------------------

///|
fn export_text(b : @v3.DanmakuBundle) -> String raise {
  let a = HanjutvJsonTransformer::new()
  @utf8.decode(@adapter_api.DanmakuTransformer::export_bytes(a, b))
}

///|
test "导出为官方 Raw 形态（rescode + danmus）" {
  let b = import_text(real_envelope)
  let out = export_text(b)
  let j = @jsonlib.parse(out)
  guard! j is @jsonlib.Json::Object(m)
  assert_true(m.contains("rescode"))
  assert_true(m.contains("danmus"))
  match m.get("danmus") {
    Some(@jsonlib.Json::Array(items)) => assert_eq(items.length(), 10)
    _ => abort("danmus missing")
  }
}

///|
test "导出幂等：二次导出字节完全相同" {
  let b = import_text(real_envelope)
  let once = export_text(b)
  let b2 = import_text(once)
  let twice = export_text(b2)
  assert_eq(once, twice)
}

///|
test "导出保留渐变双色与 tp 原值" {
  let b = import_text(real_envelope)
  let out = export_text(b)
  assert_true(out.contains("\"sc\":16753471"))
  assert_true(out.contains("\"ec\":16509554"))
  assert_true(out.contains("\"tp\":2"))
}

///|
test "跨格式记录内嵌 dan_any（无损往返）" {
  // 造一条非 hanjutv 来源的记录（内嵌载体要求 content_digest 可复核）
  let foreign_data : @v3.Danmaku = {
      time: Some({ position_ms: 1000U, duration_ms: None }),
      author: None,
      classification: Some({ tags: [] }),
      appearance: Some({
        placement: @v3.Placement::PLACEMENT_BOTTOM,
        font: Some({ size_px: Some(24U), color_argb: Some(0xFF00FF00U), opacity: None, gradient: None, bold: None }),
      }),
      content: Some({ body: @v3.DanmakuContent_Body::Text("外来弹幕") }),
      send_time: None,
  }
  let foreign = @v3.DanmakuRecord::{
    id: "foreign-1",
    data: Some(foreign_data),
    content_digest: Some(@digest.semantic_digest(foreign_data)),
  }
  let batch : @v3.DanmakuBundle = {
    records: [foreign],
    origins: [],
    origin_links: [],
    attachments: [],
    preservation: None,
    weight_signals: [],
    relations: [],
    merge_groups: [],
    header: None,
    dedupe_report: None
  }
  let out = export_text(batch)
  assert_true(out.contains("\"dan_any\":"))
  // 重导入应无损还原
  let back = import_text(out)
  assert_eq(back.records.length(), 1)
  assert_eq(back.records[0].id, "foreign-1")
  match back.records[0].data.unwrap().content.unwrap().body {
    @v3.DanmakuContent_Body::Text(s) => assert_eq(s, "外来弹幕")
    _ => abort("content not restored")
  }
}

///|
test "有损标记重导入被拒绝（LossyReimportRejected）" {
  let out = "{\"rescode\":0,\"more\":0,\"danmus\":[{\"did\":1,\"t\":0,\"con\":\"a\",\"fs\":5,\"sc\":1,\"tp\":1,\"dan_any\":\"lossy\"}]}"
  let r = try_import(out)
  assert_true(r is Err(@adapter_api.AdapterError::LossyReimportRejected(_)))
}

///|
test "导出产物可被自己的 detect 识别" {
  let b = import_text(real_envelope)
  let out = export_text(b)
  let a = HanjutvJsonAdapter::new()
  assert_true(@adapter_api.DanmakuAdapter::detect(a, @utf8.encode(out)))
}

///|
test "导出往返 content_digest 一致" {
  let b = import_text(real_envelope)
  let out = export_text(b)
  let b2 = import_text(out)
  for r in b.records {
    let r2 = by_id(b2, r.id)
    assert_eq(
      r.content_digest.unwrap().value,
      r2.content_digest.unwrap().value,
    )
  }
}

///|
test "Lossy 策略：非原生来源写 lossy 标记" {
  let b = import_text(real_envelope)
  let rec = b.records[0]
  let other_origin : @v3.OriginRecord = {
    id: "foreign-origin",
    platform: "foreign",
    format: "foreign.json",
    source_media: None,
    source_danmaku: None,
    source_author: None,
    adapter_id: "foreign",
    adapter_version: "0.1.0",
    fidelity: None,
    imported_at_ms: None,
    extensions: [],
  }
  let foreign : @v3.DanmakuBundle = {
    records: [rec],
    origins: [other_origin],
    origin_links: [
      { record_id: rec.id, origins: [{ origin_id: "foreign-origin", locator: None, raw: None }] },
    ],
    attachments: [],
    preservation: None,
    weight_signals: [],
    relations: [],
    merge_groups: [],
    header: None,
    dedupe_report: None,
  }
  let t = HanjutvJsonTransformer::with_options(@adapter_api.ExportEmbedPolicy::Lossy)
  let out = @utf8.decode(@adapter_api.DanmakuTransformer::export_bytes(t, foreign))
  assert_true(out.contains("\"dan_any\":\"lossy\""))
  assert_true(try_import(out) is Err(@adapter_api.AdapterError::LossyReimportRejected(_)))
}

///|
test "Lossy 策略：原生来源仍直接还原（不写载体）" {
  let b = import_text(real_envelope)
  let t = HanjutvJsonTransformer::with_options(@adapter_api.ExportEmbedPolicy::Lossy)
  let out = @utf8.decode(@adapter_api.DanmakuTransformer::export_bytes(t, b))
  assert_false(out.contains("\"dan_any\""))
}

///|
test "导出：did 字符串形态不被强转成数字（往返保形）" {
  let b = import_text(
    "{\"rescode\":0,\"more\":0,\"danmus\":[{\"did\":\"abc-1\",\"t\":0,\"con\":\"a\",\"fs\":5,\"sc\":1,\"tp\":1}]}",
  )
  assert_eq(b.records[0].id, "abc-1")
  let a = HanjutvJsonTransformer::new()
  let out = @utf8.decode(@adapter_api.DanmakuTransformer::export_bytes(a, b))
  assert_true(out.contains("\"did\":\"abc-1\""))
}

///|
test "导出：非数值 sc（落 raw）能原样回放" {
  let b = import_text(
    "{\"rescode\":0,\"more\":0,\"danmus\":[{\"did\":7,\"t\":0,\"con\":\"a\",\"fs\":5,\"sc\":\"red\",\"tp\":1}]}",
  )
  let a = HanjutvJsonTransformer::new()
  let out = @utf8.decode(@adapter_api.DanmakuTransformer::export_bytes(a, b))
  assert_true(out.contains("\"sc\":\"red\""))
}

///|
test "导出：未知键（平台未来字段）不丢失" {
  let b = import_text(
    "{\"rescode\":0,\"more\":0,\"danmus\":[{\"did\":9,\"t\":0,\"con\":\"a\",\"fs\":5,\"sc\":1,\"tp\":1,\"futureField\":\"x\",\"another\":42}]}",
  )
  let a = HanjutvJsonTransformer::new()
  let out = @utf8.decode(@adapter_api.DanmakuTransformer::export_bytes(a, b))
  assert_true(out.contains("\"futureField\":\"x\""))
  assert_true(out.contains("\"another\":42"))
}

///|
test "导出：多次导出字节完全一致（Map 迭代序无关）" {
  let b = import_text(regression_envelope)
  let a = HanjutvJsonTransformer::new()
  let o1 = @utf8.decode(@adapter_api.DanmakuTransformer::export_bytes(a, b))
  let o2 = @utf8.decode(@adapter_api.DanmakuTransformer::export_bytes(a, b))
  let o3 = @utf8.decode(@adapter_api.DanmakuTransformer::export_bytes(a, b))
  assert_eq(o1, o2)
  assert_eq(o2, o3)
}

///|
test "时间置空的记录仍通过 validate_record" {
  let b = import_text(
    "{\"rescode\":0,\"more\":0,\"danmus\":[{\"did\":1,\"t\":-5,\"con\":\"a\",\"fs\":5,\"sc\":1,\"tp\":1}]}",
  )
  assert_eq(b.records[0].data.unwrap().time, None)
  assert_eq(@validation.validate_record(b.records[0]).length(), 0)
}

///|
test "非整数 t（如 1.5）不静默截断丢失（原值保留在 raw 可回放）" {
  let b = import_text(
    "{\"rescode\":0,\"more\":0,\"danmus\":[{\"did\":1,\"t\":1.5,\"con\":\"a\",\"fs\":5,\"sc\":1,\"tp\":1}]}",
  )
  assert_eq(b.records.length(), 1)
  // 标准语义取整数毫秒（1.5 → 1，这是 position_ms 的 uint32 语义）
  assert_eq(b.records[0].data.unwrap().time.unwrap().position_ms, 1U)
  // 原始 1.5 必须在 raw 里（导出靠原值回放）
  let raw = @json_ext.read_ext_object(b.origins[0], "hanjutv.raw")
  assert_eq(raw.get("t").unwrap(), @jsonlib.Json::number(1.5))
  // 导出后仍是 1.5
  let a = HanjutvJsonTransformer::new()
  let out = @utf8.decode(@adapter_api.DanmakuTransformer::export_bytes(a, b))
  assert_true(out.contains("\"t\":1.5"))
}

///|
test "未观测 tp 导出时原值优先（不被折叠成 1）" {
  let b = import_text(
    "{\"rescode\":0,\"more\":0,\"danmus\":[{\"did\":1,\"t\":0,\"con\":\"a\",\"fs\":5,\"sc\":1,\"tp\":5}]}",
  )
  let a = HanjutvJsonTransformer::new()
  let out = @utf8.decode(@adapter_api.DanmakuTransformer::export_bytes(a, b))
  // raw 里保留 tp=5 → 导出必须回放 5，不能写 1
  assert_true(out.contains("\"tp\":5"))
}

///|
test "Wrapped envelope 的 data 层游标不覆盖顶层（doc 键隔离）" {
  let b = import_text(
    "{\"data\":{\"rescode\":9,\"more\":1,\"danmus\":[{\"did\":1,\"t\":0,\"con\":\"a\",\"fs\":5,\"sc\":1,\"tp\":1}]}}",
  )
  let doc = @json_ext.read_ext_object(b.origins[0], "hanjutv.doc")
  // 顶层没有 rescode/more → data 层用 data_ 前缀
  assert_true(doc.contains("data_rescode"))
  assert_true(doc.contains("data_more"))
  assert_false(doc.contains("rescode"))
  assert_eq(doc.get("data_rescode").unwrap(), @jsonlib.Json::number(9.0))
}

///|
test "非数值 ec（形态异常）仍可往返" {
  let b = import_text(
    "{\"rescode\":0,\"more\":0,\"danmus\":[{\"did\":1,\"t\":0,\"con\":\"a\",\"fs\":5,\"sc\":1,\"ec\":\"blue\",\"tp\":1}]}",
  )
  let a = HanjutvJsonTransformer::new()
  let out = @utf8.decode(@adapter_api.DanmakuTransformer::export_bytes(a, b))
  assert_true(out.contains("\"ec\":\"blue\""))
}

// ---------------------------------------------------------------------------
// 独立代码审查抓出的两条 Critical 的回归
// ---------------------------------------------------------------------------

///|
test "Critical1：无来源记录连续两次导出字节一致（did 不被伪造成空串）" {
  let foreign_data : @v3.Danmaku = {
    time: Some({ position_ms: 500U, duration_ms: None }),
    author: None,
    classification: Some({ tags: [] }),
    appearance: Some({
      placement: @v3.Placement::PLACEMENT_TOP,
      font: Some({ size_px: None, color_argb: Some(0xFF00FF00U), opacity: None, gradient: None, bold: None }),
    }),
    content: Some({ body: @v3.DanmakuContent_Body::Text("无来源一") }),
    send_time: None,
  }
  let foreign2 : @v3.Danmaku = {
    time: Some({ position_ms: 900U, duration_ms: None }),
    author: None,
    classification: Some({ tags: [] }),
    appearance: Some({
      placement: @v3.Placement::PLACEMENT_SCROLL_RTL,
      font: Some({ size_px: None, color_argb: Some(0xFFFF0000U), opacity: None, gradient: None, bold: None }),
    }),
    content: Some({ body: @v3.DanmakuContent_Body::Text("无来源二") }),
    send_time: None,
  }
  let batch : @v3.DanmakuBundle = {
    records: [
      { id: "f1", data: Some(foreign_data), content_digest: Some(@digest.semantic_digest(foreign_data)) },
      { id: "f2", data: Some(foreign2), content_digest: Some(@digest.semantic_digest(foreign2)) },
    ],
    origins: [],
    origin_links: [],
    attachments: [],
    preservation: None,
    weight_signals: [],
    relations: [],
    merge_groups: [],
    header: None,
    dedupe_report: None
  }
  let once = export_text(batch)
  let back = import_text(once)
  let twice = export_text(back)
  assert_eq(once, twice)
  // 不应出现伪造的空 did
  assert_false(once.contains("\"did\":\"\"") || twice.contains("\"did\":\"\""))
  // 两条记录的语义不能串（origin id 坍缩会让它们共享扩展）
  assert_true(twice.contains("无来源一"))
  assert_true(twice.contains("无来源二"))
}

///|
test "Critical2：首元素被跳过时文件级 doc 仍被保留" {
  // 元素 0 是非对象 → 被跳过；doc 必须挂在随后第一条存活记录上
  let b = import_text(
    "{\"rescode\":0,\"ts\":123,\"lastId\":77,\"nextAxis\":999,\"more\":1,\"danmus\":[42,{\"did\":2,\"t\":5,\"con\":\"ok\",\"fs\":5,\"sc\":1,\"tp\":1}]}",
  )
  assert_eq(b.records.length(), 1)
  assert_eq(
    @json_ext.read_ext_object(b.origins[0], "hanjutv.doc").get("more").unwrap(),
    @jsonlib.Json::number(1.0),
  )
  let out = export_text(b)
  assert_true(out.contains("\"more\":1"))
  assert_true(out.contains("\"lastId\":77"))
  assert_true(out.contains("\"nextAxis\":999"))
}

///|
test "Critical2：末位才有存活记录时 doc 也不丢" {
  let b = import_text(
    "{\"rescode\":0,\"more\":1,\"danmus\":[{\"did\":1,\"t\":0,\"con\":\"   \",\"fs\":5,\"sc\":1,\"tp\":1},{\"did\":2,\"t\":5,\"con\":\"ok\",\"fs\":5,\"sc\":1,\"tp\":1}]}",
  )
  assert_eq(b.records.length(), 1)
  assert_eq(
    @json_ext.read_ext_object(b.origins[0], "hanjutv.doc").get("more").unwrap(),
    @jsonlib.Json::number(1.0),
  )
}

///|
test "畸形 lc 不同时出现在 signals 与 raw（载荷键集互斥）" {
  for bad in ["\"10\"", "-3", "4294967296"] {
    let b = import_text(
      "{\"rescode\":0,\"more\":0,\"danmus\":[{\"did\":1,\"t\":0,\"con\":\"a\",\"fs\":5,\"sc\":1,\"tp\":1,\"lc\":" + bad + "}]}",
    )
    let sig = @json_ext.read_ext_object(b.origins[0], "hanjutv.signals")
    let raw = @json_ext.read_ext_object(b.origins[0], "hanjutv.raw")
    assert_false(sig.contains("lc") && raw.contains("lc"))
  }
}

///|
test "原生记录判定要求 hanjutv.json 格式（不误收同平台其它格式）" {
  let b = import_text(minimal_item)
  // 把唯一 origin 的 format 改成别的，导出应转为内嵌而不是直转
  let o = b.origins[0]
  let tampered = @v3.OriginRecord::{
    id: o.id,
    platform: o.platform,
    format: "hanjutv.xml",
    source_media: o.source_media,
    source_danmaku: o.source_danmaku,
    source_author: o.source_author,
    adapter_id: o.adapter_id,
    adapter_version: o.adapter_version,
    fidelity: o.fidelity,
    imported_at_ms: o.imported_at_ms,
    extensions: o.extensions,
  }
  let batch : @v3.DanmakuBundle = {
    records: b.records,
    origins: [tampered],
    origin_links: b.origin_links,
    attachments: b.attachments,
    preservation: b.preservation,
    weight_signals: b.weight_signals,
    relations: [],
    merge_groups: [],
    header: None,
    dedupe_report: None
  }
  let out = export_text(batch)
  assert_true(out.contains("\"dan_any\":"))
}

///|
test "Wrapped envelope 的 data.* 游标在导出时回填根级（不静默丢失）" {
  let b = import_text(
    "{\"data\":{\"rescode\":9,\"more\":1,\"danmus\":[{\"did\":1,\"t\":0,\"con\":\"a\",\"fs\":5,\"sc\":1,\"tp\":1}]}}",
  )
  let out = export_text(b)
  let root = @jsonlib.parse(out)
  guard! root is @jsonlib.Json::Object(m)
  assert_eq(m.get("rescode"), Some(@jsonlib.Json::number(9.0)))
  assert_eq(m.get("more"), Some(@jsonlib.Json::number(1.0)))
}

///|
test "无 did：origin_id 使用内容摘要退化材料" {
  let b = import_text("{\"rescode\":0,\"more\":0,\"danmus\":[{\"t\":1000,\"con\":\"无 ID\",\"fs\":5,\"sc\":16777215,\"tp\":1}]}")
  let d = b.records[0].content_digest.unwrap()
  let hex = @crypto.bytes_to_hex_string(d.value)
  assert_eq(
    b.origins[0].id,
    @identity.origin_id_v1(
      "hanjutv",
      media_id="",
      danmaku_id="digest:\{hex}:0",
      author_id="",
    ),
  )
}
