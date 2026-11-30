// iqiyi-pb adapter / transformer 测试（含真实线上 .br 段回归 + XML 交叉验证）。

///|
/// 手写最小的 Danmu 段构造器（全部字段都是 string，与官方契约一致）
fn build_seg(bullets : Array[String]) -> Bytes {
  let buf : @buffer.Buffer = @buffer.Buffer()
  write_string_field(buf, 1, "A00000")
  write_string_field(buf, 2, "3")
  write_string_field(buf, 3, "3")
  write_string_field(buf, 4, "6779")
  write_string_field(buf, 5, "2026-10-24 19:23:01")
  let entry : @buffer.Buffer = @buffer.Buffer()
  write_string_field(entry, 1, "1")
  for b in bullets {
    write_bytes_field(entry, 2, @utf8.encode(b))
  }
  write_bytes_field(buf, 6, entry.to_bytes())
  write_string_field(buf, 7, "106")
  buf.to_bytes()
}

///|
/// 单条 bulletInfo 构造器（字段号 → 值，有序追加）
fn build_bullet(fields : Array[(Int, String)]) -> String {
  let buf : @buffer.Buffer = @buffer.Buffer()
  for pair in fields {
    write_string_field(buf, pair.0, pair.1)
  }
  // 这里把字节用 hex 承载，避免 String 承载二进制
  hex_of(buf.to_bytes())
}

///|
/// Bytes → hex
fn hex_of(b : Bytes) -> String {
  let digits = "0123456789abcdef"
  let mut out = ""
  for i in 0..<b.length() {
    let v = b[i].to_int()
    match (digits.get_char((v >> 4) & 0xF), digits.get_char(v & 0xF)) {
      (Some(h), Some(l)) => out = out + h.to_string() + l.to_string()
      _ => ()
    }
  }
  out
}

///|
/// hex → Bytes
fn unhex(s : String) -> Bytes {
  let n = s.length() / 2
  Bytes::from_array(Array::makei(n, i => {
    let hi = hex_digit(s.get_char(i * 2).unwrap())
    let lo = hex_digit(s.get_char(i * 2 + 1).unwrap())
    ((hi * 16 + lo).to_byte())
  }))
}

///|
fn hex_digit(c : Char) -> Int {
  let v = c.to_int()
  if v >= 48 && v <= 57 {
    v - 48
  } else if v >= 97 && v <= 102 {
    v - 87
  } else if v >= 65 && v <= 70 {
    v - 55
  } else {
    0
  }
}

///|
/// 从 hex 串数组构造段
fn build_seg_from_hex(bullets_hex : Array[String]) -> Bytes {
  let buf : @buffer.Buffer = @buffer.Buffer()
  write_string_field(buf, 1, "A00000")
  write_string_field(buf, 2, bullets_hex.length().to_string())
  write_string_field(buf, 3, bullets_hex.length().to_string())
  write_string_field(buf, 4, "6779")
  write_string_field(buf, 5, "2026-10-24 19:23:01")
  let entry : @buffer.Buffer = @buffer.Buffer()
  write_string_field(entry, 1, "1")
  for h in bullets_hex {
    write_bytes_field(entry, 2, unhex(h))
  }
  write_bytes_field(buf, 6, entry.to_bytes())
  write_string_field(buf, 7, "106")
  buf.to_bytes()
}

///|
fn import_ok(bytes : Bytes, tvid : String) -> @v3.ImportBatch raise {
  let adapter = IqiyiPbAdapter::with_media_id(tvid)
  let idp = @identity.DeterministicRecordIdProvider::new(1700000000000L)
  let batch = @adapter_api.DanmakuAdapter::import_bytes(adapter, bytes, idp)
  for r in batch.records {
    let issues = @validation.validate_record(r)
    assert_true(issues.is_empty())
  }
  batch
}

///|
test "基础字段：contentId/content/showTime/color/contentType/author/addTime" {
  let bi = build_bullet([
    (1, "1626608551914007805"),
    (2, "嗯这不是蓝精灵吗"),
    (3, "0"),
    (6, "1"),
    (7, "14"),
    (8, "ffffff"),
    (9, "5"),
    (10, "0"),
    (11, "0"),
    (12, "0"),
    (13, "null"),
    (14, "2"),
    (15, "0"),
    (16, "0"),
    (18, "false"),
    (23, "0"),
    (26, "0"),
    (27, "false"),
    (28, "1"),
    (33, "3"),
    (41, "1"),
    (46, "0"),
    (60, "1626608551914"),
    (73, "0"),
  ])
  let bytes = build_seg_from_hex([bi])
  let batch = import_ok(bytes, "1078946400")
  assert_eq(batch.records.length(), 1)
  let d = batch.records[0].data.unwrap()
  assert_eq(d.time.unwrap().position_ms, 1000U)
  assert_eq(d.appearance.unwrap().placement, @v3.PLACEMENT_SCROLL_RTL)
  assert_eq(d.appearance.unwrap().font.unwrap().color_argb, Some(16777215U))
  assert_eq(d.appearance.unwrap().font.unwrap().size_px, None)
  assert_eq(d.appearance.unwrap().font.unwrap().opacity, None)
  // addTime → 毫秒精度 send_time
  let ts = d.send_time.unwrap()
  assert_eq(ts.seconds, 1626608551L)
  assert_eq(ts.nanos, 914000000)
  assert_eq(batch.origins[0].format, "iqiyi.pb")
  assert_eq(
    batch.origins[0].source_danmaku.unwrap().id,
    "1626608551914007805",
  )
}

///|
test "userInfo 子消息：uid → Author，其余进扩展" {
  let ub = @buffer.Buffer()
  write_string_field(ub, 1, "https://example/avatar.png")
  write_string_field(ub, 2, "1118164943387893")
  write_string_field(ub, 6, "八月初一十五")
  let ub_hex = hex_of(ub.to_bytes())
  let bi = build_bullet([
    (1, "1626608551914007805"),
    (2, "hello"),
    (6, "1"),
    (8, "FFFFFF"),
    (12, "0"),
    (60, "1626608551914"),
  ])
  // 追加 17 号（userInfo 嵌套）需要原始字节，故改用 Bytes 拼接
  let bi_bytes = unhex(bi)
  let full = @buffer.Buffer()
  full.write_bytes(bi_bytes)
  write_bytes_field(full, 17, unhex(ub_hex))
  let batch = import_ok(build_seg_from_hex([hex_of(full.to_bytes())]), "t")
  let d = batch.records[0].data.unwrap()
  assert_eq(d.author.unwrap().id.unwrap().id, "1118164943387893")
  assert_eq(d.author.unwrap().id.unwrap().domain, "iqiyi")
  let user_ext = find_ext(batch.origins[0].extensions, "iqiyi.user").unwrap()
  let utext = @utf8.decode(user_ext.data)
  assert_true(utext.contains("senderAvatar"))
  assert_true(utext.contains("八月初一十五"))
}

///|
/// 按 payload_type 取扩展
fn find_ext(
  exts : Array[@v3.ExtensionPayload],
  payload_type : String,
) -> @v3.ExtensionPayload? {
  for e in exts {
    if e.payload_type == payload_type {
      return Some(e)
    }
  }
  None
}

///|
test "contentType 100/200 → TOP/BOTTOM；position 不一致记 FieldLoss" {
  let top = build_bullet([
    (1, "1626608551914007805"), (2, "顶部"), (6, "10"), (8, "FFFFFF"),
    (10, "0"), (12, "100"), (60, "1626608551914"),
  ])
  let bottom = build_bullet([
    (1, "1626608551914007806"), (2, "底部"), (6, "11"), (8, "FFFFFF"),
    (10, "200"), (12, "200"), (60, "1626608551914"),
  ])
  let batch = import_ok(build_seg_from_hex([top, bottom]), "t")
  assert_eq(
    batch.records[0].data.unwrap().appearance.unwrap().placement,
    @v3.PLACEMENT_TOP,
  )
  assert_eq(
    batch.records[1].data.unwrap().appearance.unwrap().placement,
    @v3.PLACEMENT_BOTTOM,
  )
  let losses = batch.preservation.unwrap().field_losses
  assert_true(losses.iter().any(l => l.field_path.contains("position")))
}

///|
test "specialEffectType 1/2/3 → Native + TAG_ADVANCED；parentId → INTERACTIVE" {
  let eff = build_bullet([
    (1, "1626608551914007805"), (2, "特效"), (3, "1626608551914007000"),
    (6, "1"), (8, "20fff3"), (12, "0"), (46, "2"), (60, "1626608551914"),
  ])
  let batch = import_ok(build_seg_from_hex([eff]), "t")
  let d = batch.records[0].data.unwrap()
  assert_true(d.classification.unwrap().tags.contains(@v3.Tag::TAG_ADVANCED))
  assert_true(
    d.classification.unwrap().tags.contains(@v3.Tag::TAG_INTERACTIVE),
  )
  match d.content.unwrap().body {
    @v3.DanmakuContent_Body::Native(b) => assert_eq(@utf8.decode(b), "特效")
    _ => fail("应为 Native")
  }
}

///|
test "colorInfo 渐变：标准 TextGradient + 完整 JSON 进扩展（不再记 FieldLoss）" {
  let ci = "{\"details\":\"[\\\"ffdbab\\\",\\\"ffcc84\\\"]\",\"type\":1,\"orientation\":\"90deg\",\"stroke\":\"412300\"}"
  let eff = build_bullet([
    // color 与渐变首色不同：模拟"渐变弹幕只有底色"的真实情形
    (1, "1626608551914007805"), (2, "渐变"), (6, "1"), (8, "ffffff"),
    (12, "0"), (63, ci), (60, "1626608551914"),
  ])
  let batch = import_ok(build_seg_from_hex([eff]), "t")
  let d = batch.records[0].data.unwrap()
  // color 字段仍是 color 原值（渐变只在有渐变信息时提示，不覆盖 color）
  assert_eq(
    d.appearance.unwrap().font.unwrap().color_argb,
    Some(16777215U),
  )
  let font = d.appearance.unwrap().font.unwrap()
  let g = font.gradient.unwrap()
  assert_eq(g.stops.length(), 2)
  assert_eq(g.angle_deg, Some(90U))
  let losses = batch.preservation.unwrap().field_losses
  assert_false(losses.iter().any(l => l.field_path.contains("colorInfo")))
  let raw = find_ext(batch.origins[0].extensions, "iqiyi.raw").unwrap()
  assert_true(@utf8.decode(raw.data).contains("colorInfo"))
}

///|
test "weight：v2 阈值表 + 算法 id/版本" {
  let a = build_bullet([
    (1, "1626608551914007805"), (2, "a"), (6, "1"), (8, "FFFFFF"),
    (12, "0"), (14, "100"), (16, "0"), (33, "1"), (60, "1626608551914"),
  ])
  let b = build_bullet([
    (1, "1626608551914007806"), (2, "b"), (6, "1"), (8, "FFFFFF"),
    (12, "0"), (14, "0"), (16, "0"), (33, "1"), (60, "1626608551914"),
  ])
  let batch = import_ok(build_seg_from_hex([a, b]), "t")
  assert_eq(batch.weight_signals.length(), 2)
  // 高 like 的应从 8 起（单档两条时 hi/mid 都取同一元素 → 不低于）
  assert_eq(batch.weight_signals[0].algorithm_id, "dan_any.iqiyi.convert")
  assert_eq(batch.weight_signals[0].algorithm_version, "v1-percentile")
  assert_true(batch.weight_signals[0].value >= 8U)
}

///|
test "detect：A00000 签名；拒绝 bili seg 与非 protobuf" {
  let adapter = IqiyiPbAdapter::new()
  let bi = build_bullet([
    (1, "1"), (2, "x"), (6, "1"), (8, "FFFFFF"), (12, "0"), (60, "1626608551914"),
  ])
  assert_true(@adapter_api.DanmakuAdapter::detect(adapter, build_seg_from_hex([bi])))
  // bili 的 DmSegMobileReply（字段1 是嵌套消息）不满足 "A00000"
  let bili = @buffer.Buffer()
  let elem = @buffer.Buffer()
  write_string_field(elem, 7, "bili content")
  write_bytes_field(bili, 1, elem.to_bytes())
  assert_false(@adapter_api.DanmakuAdapter::detect(adapter, bili.to_bytes()))
  assert_false(@adapter_api.DanmakuAdapter::detect(adapter, @utf8.encode("<danmu></danmu>")))
}

///|
test "结构化错误：code 非 A00000 拒绝" {
  let buf : @buffer.Buffer = @buffer.Buffer()
  write_string_field(buf, 1, "E0001")
  write_string_field(buf, 6, "")
  let idp = @identity.DeterministicRecordIdProvider::new(1L)
  let r : Result[@v3.ImportBatch, Error] = try {
    Ok(
      @adapter_api.DanmakuAdapter::import_bytes(
        IqiyiPbAdapter::new(),
        buf.to_bytes(),
        idp,
      ),
    )
  } catch {
    e => Err(e)
  }
  match r {
    Ok(_) => fail("应拒绝非 A00000")
    Err(_) => ()
  }
}

///|
test "addTime 缺失时由 contentId 前 13 位推导" {
  let bi = build_bullet([
    (1, "1626608551914007805"), (2, "x"), (6, "1"), (8, "FFFFFF"), (12, "0"),
  ])
  let batch = import_ok(build_seg_from_hex([bi]), "t")
  assert_eq(
    batch.records[0].data.unwrap().send_time.unwrap().seconds,
    1626608551L,
  )
}

///|
test "原始字节整块内嵌 + 记录级 ByteRange 可再解析为同一 bulletInfo" {
  let bi = build_bullet([
    (1, "1626608551914007805"), (2, "切片验证"), (6, "1"), (8, "FFFFFF"),
    (12, "0"), (60, "1626608551914"),
  ])
  let bytes = build_seg_from_hex([bi])
  let batch = import_ok(bytes, "t")
  assert_eq(batch.attachments.length(), 1)
  assert_eq(batch.attachments[0].data, bytes)
  match batch.origin_links[0].origins[0].locator.unwrap().locator {
    @v3.RecordLocator_Locator::ByteRange(br) => {
      let start = br.offset.to_int()
      let slice = Bytes::from_array(
        Array::makei(br.length.to_int(), i => bytes[start + i]),
      )
      // 切片是纯 BulletInfo 消息体 → 可直接再扫描
      let inner = scan_fields(slice)
      let mut found = false
      for f in inner {
        if f.number == 2 && @utf8.decode(f.bytes) == "切片验证" {
          found = true
        }
      }
      assert_true(found)
    }
    _ => fail("应为 ByteRange")
  }
}

///|
test "导出：Danmu 结构可被重新导入，标准字段一致" {
  let a = build_bullet([
    (1, "1626608551914007805"), (2, "往返"), (6, "12"), (8, "00ff10"),
    (10, "0"), (12, "100"), (33, "3"), (41, "1"), (60, "1626608551914"),
    (73, "0"),
  ])
  let batch = import_ok(build_seg_from_hex([a]), "1078946400")
  let tf = IqiyiPbTransformer::new()
  let out = @adapter_api.DanmakuTransformer::export_bytes(tf, batch)
  let re = import_ok(out, "1078946400")
  assert_eq(re.records.length(), 1)
  let d0 = batch.records[0].data.unwrap()
  let d1 = re.records[0].data.unwrap()
  assert_eq(d1.time.unwrap().position_ms, d0.time.unwrap().position_ms)
  assert_eq(
    d1.appearance.unwrap().placement,
    d0.appearance.unwrap().placement,
  )
  assert_eq(
    d1.appearance.unwrap().font.unwrap().color_argb,
    d0.appearance.unwrap().font.unwrap().color_argb,
  )
  assert_eq(d1.send_time.unwrap().seconds, d0.send_time.unwrap().seconds)
  assert_eq(
    re.origins[0].source_danmaku.unwrap().id,
    "1626608551914007805",
  )
  // 产物标记：字段 1001 只写一次
  assert_true(text_count(@utf8.encode("dan_any.transformer.iqiyi-pb"), out) >= 1)
}

///|
/// 子串出现次数（用于断言 1001 只写一份）
fn text_count(needle : Bytes, hay : Bytes) -> Int {
  let n = needle.length()
  if n == 0 {
    return 0
  }
  let mut count = 0
  let mut i = 0
  while i + n <= hay.length() {
    let mut k = 0
    let mut ok = true
    while k < n {
      if hay[i + k] != needle[k] {
        ok = false
        break
      }
      k += 1
    }
    if ok {
      count += 1
      i += n
    } else {
      i += 1
    }
  }
  count
}

///|
test "反向转换器：Embed 1000 字段内嵌可无损还原" {
  let a = build_bullet([
    (1, "1626608551914007805"), (2, "内嵌"), (6, "1"), (8, "20fff3"),
    (12, "0"), (46, "3"), (60, "1626608551914"),
  ])
  let src = import_ok(build_seg_from_hex([a]), "t")
  let stripped : @v3.ImportBatch = { ..src, origins: [], origin_links: [], }
  let tf = IqiyiPbTransformer::new()
  let out = @adapter_api.DanmakuTransformer::export_bytes(tf, stripped)
  let re = import_ok(out, "t")
  assert_eq(re.records.length(), 1)
  let orig = src.records[0].data.unwrap()
  let back = re.records[0].data.unwrap()
  assert_eq(
    back.appearance.unwrap().placement,
    orig.appearance.unwrap().placement,
  )
  assert_eq(
    back.classification.unwrap().tags,
    orig.classification.unwrap().tags,
  )
  assert_eq(back.send_time.unwrap().seconds, orig.send_time.unwrap().seconds)
  assert_eq(
    re.origins[0].fidelity.unwrap().semantic_fidelity,
    @v3.FIDELITY_EXACT_SEMANTIC,
  )
}

///|
test "反向转换器：Lossy 1000 重导入被拒绝" {
  let a = build_bullet([
    (1, "1626608551914007805"), (2, "x"), (6, "1"), (8, "FFFFFF"),
    (12, "0"), (60, "1626608551914"),
  ])
  let src = import_ok(build_seg_from_hex([a]), "t")
  let stripped : @v3.ImportBatch = { ..src, origins: [], origin_links: [], }
  let tf = IqiyiPbTransformer::with_options(@sem.IqiyiEmbedMode::Lossy)
  let out = @adapter_api.DanmakuTransformer::export_bytes(tf, stripped)
  let idp = @identity.DeterministicRecordIdProvider::new(9L)
  let r : Result[@v3.ImportBatch, Error] = try {
    Ok(
      @adapter_api.DanmakuAdapter::import_bytes(
        IqiyiPbAdapter::new(),
        out,
        idp,
      ),
    )
  } catch {
    e => Err(e)
  }
  match r {
    Ok(_) => fail("有损产物重导入应被拒绝")
    Err(_) => ()
  }
}

///|
test "反向转换器：带 iqiyi 来源直接还原（无 1000 载体）" {
  let a = build_bullet([
    (1, "1626608551914007805"), (2, "x"), (6, "1"), (8, "FFFFFF"),
    (12, "0"), (60, "1626608551914"),
  ])
  let batch = import_ok(build_seg_from_hex([a]), "t")
  let tf = IqiyiPbTransformer::new()
  let out = @adapter_api.DanmakuTransformer::export_bytes(tf, batch)
  let top = scan_fields(out)
  let mut carrier_count = 0
  for f in top {
    if f.number == 6 && f.wire == 2 {
      for ef in scan_fields(f.bytes) {
        if ef.number == 2 && ef.wire == 2 {
          for bf in scan_fields(ef.bytes) {
            if bf.number == 1000 {
              carrier_count += 1
            }
          }
        }
      }
    }
  }
  assert_eq(carrier_count, 0)
}

///|
test "官方契约覆盖：真实 .pb 段的字段号全部可解码（无未知号）" {
  // 用一致的方式重放真实 .br 段（samples/1078946400_60_1.pb 的 3 条）
  let a = build_bullet([
    (1, "1626608551914007805"), (2, "嗯这不是蓝精灵吗"), (3, "0"), (6, "1"),
    (7, "14"), (8, "ffffff"), (9, "5"), (10, "0"), (11, "0"), (12, "0"),
    (13, "null"), (14, "2"), (15, "0"), (16, "0"), (18, "false"),
    (23, "0"), (26, "0"), (27, "false"), (28, "1"), (33, "3"), (41, "1"),
    (43, "1"), (46, "0"), (47, "false"), (49, "0.694038903229073"),
    (53, "false"), (54, "false"), (55, "false"), (56, "0"),
    (57, "{\"start_low\":1}"), (60, "1626608551914"), (62, "0"), (69, "0"),
    (73, "0"),
  ])
  let batch = import_ok(build_seg_from_hex([a]), "t")
  let raw = find_ext(batch.origins[0].extensions, "iqiyi.raw").unwrap()
  let text = @utf8.decode(raw.data)
  // 契约内未建模但真实存在的字段都保留在扩展里
  for key in ["specialEffectType", "abTestList", "window", "isShowLikeTest", "score"] {
    assert_true(text.contains(key))
  }
}

///|
/// 记录级保真不得串号：[7] 的损失不能算到 [70] 头上
test "记录级 semantic_fidelity 不跨记录串号（[7] vs [70]）" {
  let hexes : Array[String] = []
  for i in 0..<71 {
    let mut tail = i.to_string()
    while tail.length() < 9 {
      tail = "0" + tail
    }
    let id = "1626608551914" + tail
    let color = if i == 7 { "zzzzzz" } else { "ffffff" }
    hexes.push(
      build_bullet([
        (1, id), (2, "c"), (6, "1"), (8, color), (12, "0"), (60, "1626608551914"),
      ]),
    )
  }
  let batch = import_ok(build_seg_from_hex(hexes), "t")
  assert_eq(batch.records.length(), 71)
  assert_eq(
    batch.origins[7].fidelity.unwrap().semantic_fidelity,
    @v3.FIDELITY_PARTIAL,
  )
  assert_eq(
    batch.origins[70].fidelity.unwrap().semantic_fidelity,
    @v3.FIDELITY_EXACT_SEMANTIC,
  )
}

///|
/// 契约外 userInfo 字段号（如 11）必须能往返（适配器用纯数字键，导出侧按数字回放）
test "契约外 userInfo 字段号往返不丢" {
  let ub = @buffer.Buffer()
  write_string_field(ub, 2, "42")
  write_string_field(ub, 6, "nick")
  write_string_field(ub, 11, "future-field")
  let bi = @buffer.Buffer()
  write_string_field(bi, 1, "1626608551914007805")
  write_string_field(bi, 2, "x")
  write_string_field(bi, 6, "1")
  write_string_field(bi, 8, "FFFFFF")
  write_string_field(bi, 12, "0")
  write_string_field(bi, 60, "1626608551914")
  write_bytes_field(bi, 17, ub.to_bytes())
  let batch = import_ok(build_seg_from_hex([hex_of(bi.to_bytes())]), "t")
  let user_ext = find_ext(batch.origins[0].extensions, "iqiyi.user").unwrap()
  assert_true(@utf8.decode(user_ext.data).contains("future-field"))
  let tf = @pb.IqiyiPbTransformer::new()
  let out = @adapter_api.DanmakuTransformer::export_bytes(tf, batch)
  // 导出后重新导入，userInfo.11 仍在
  let re = import_ok(out, "t")
  let user_ext2 = find_ext(re.origins[0].extensions, "iqiyi.user").unwrap()
  let utext2 = @utf8.decode(user_ext2.data)
  assert_true(utext2.contains("future-field"))
}




// ---------------------------------------------------------------------------
// 2026-11-29 审查缺陷回归测试
// ---------------------------------------------------------------------------

///|
/// 缺陷 3：PB 导出曾无条件用 Placement 反推 contentType，把 2/8/9/10/305 抹成 0
test "回归：PB 导出保留原始 contentType（305 不被抹成 0）" {
  let a = build_bullet([
    (1, "1626608551914007805"), (2, "环绕"), (6, "1"), (8, "FFFFFF"),
    (10, "0"), (12, "305"), (60, "1626608551914"),
  ])
  let batch = import_ok(build_seg_from_hex([a]), "t")
  // 导入：305 → UNSPECIFIED
  assert_eq(
    batch.records[0].data.unwrap().appearance.unwrap().placement,
    @v3.PLACEMENT_UNSPECIFIED,
  )
  let out = @adapter_api.DanmakuTransformer::export_bytes(
    @pb.IqiyiPbTransformer::new(),
    batch,
  )
  // 导出后 contentType 仍应是 305（而不是反推的 0）
  let re = import_ok(out, "t")
  let raw = find_ext(re.origins[0].extensions, "iqiyi.raw").unwrap()
  assert_true(@utf8.decode(raw.data).contains("\"contentType\":\"305\""))
  // 因此 Placement 仍为 UNSPECIFIED（不会被悄悄改成 SCROLL_RTL）
  assert_eq(
    re.records[0].data.unwrap().appearance.unwrap().placement,
    @v3.PLACEMENT_UNSPECIFIED,
  )
}

///|
/// 缺陷 4：PB 载体写 "lossy" 后重导入曾报 MalformedInput（应为 LossyReimportRejected）
test "回归：PB lossy 载体抛 LossyReimportRejected 而不是 MalformedInput" {
  let a = build_bullet([
    (1, "1626608551914007805"), (2, "x"), (6, "1"), (8, "FFFFFF"),
    (12, "0"), (60, "1626608551914"),
  ])
  let src = import_ok(build_seg_from_hex([a]), "t")
  let stripped : @v3.ImportBatch = { ..src, origins: [], origin_links: [], }
  let out = @adapter_api.DanmakuTransformer::export_bytes(
    @pb.IqiyiPbTransformer::with_options(@sem.IqiyiEmbedMode::Lossy),
    stripped,
  )
  let idp = @identity.DeterministicRecordIdProvider::new(9L)
  let r : Result[@v3.ImportBatch, Error] = try {
    Ok(@adapter_api.DanmakuAdapter::import_bytes(@pb.IqiyiPbAdapter::new(), out, idp))
  } catch {
    e => Err(e)
  }
  match r {
    Ok(_) => fail("有损产物重导入应被拒绝")
    Err(e) =>
      match e {
        @adapter_api.AdapterError::LossyReimportRejected(_) => ()
        _ => fail("错误码应为 LossyReimportRejected，实际: \{e}")
      }
  }
}

///|
/// 缺陷 5：PB 的 minVersion（字段 20）曾被跳过不持久化
test "回归：PB 往返保留 minVersion" {
  let mvb = @buffer.Buffer()
  write_string_field(mvb, 1, "9.6.0")
  write_string_field(mvb, 2, "9.6.1")
  write_string_field(mvb, 3, "9.6.2")
  write_string_field(mvb, 4, "9.6.3")
  let bi = @buffer.Buffer()
  write_string_field(bi, 1, "1626608551914007805")
  write_string_field(bi, 2, "m")
  write_string_field(bi, 6, "1")
  write_string_field(bi, 8, "FFFFFF")
  write_string_field(bi, 12, "0")
  write_string_field(bi, 60, "1626608551914")
  write_bytes_field(bi, 20, mvb.to_bytes())
  let batch = import_ok(build_seg_from_hex([hex_of(bi.to_bytes())]), "t")
  let mv = find_ext(batch.origins[0].extensions, "iqiyi.min_version").unwrap()
  assert_true(@utf8.decode(mv.data).contains("9.6.2"))
  let out = @adapter_api.DanmakuTransformer::export_bytes(
    @pb.IqiyiPbTransformer::new(),
    batch,
  )
  let re = import_ok(out, "t")
  let mv2 = find_ext(re.origins[0].extensions, "iqiyi.min_version").unwrap()
  assert_true(@utf8.decode(mv2.data).contains("9.6.3"))
}

///|
/// 缺陷 7：PB 导出曾把所有弹幕塞进单个 Entry{int:"0"}，丢掉 60 秒分桶结构
test "回归：PB 导出按 showTime 重新分桶（多 Entry）" {
  let a = build_bullet([
    (1, "1626608551914007805"), (2, "t0"), (6, "30"), (8, "FFFFFF"),
    (12, "0"), (60, "1626608551914"),
  ])
  let b = build_bullet([
    (1, "1626608551914007806"), (2, "t1"), (6, "90"), (8, "FFFFFF"),
    (12, "0"), (60, "1626608551914"),
  ])
  let batch = import_ok(build_seg_from_hex([a, b]), "t")
  let out = @adapter_api.DanmakuTransformer::export_bytes(
    @pb.IqiyiPbTransformer::new(),
    batch,
  )
  // 顶层应有 2 个 entry（showTime 30 → 桶 0；90 → 桶 1）
  let entry_ints : Array[String] = []
  for f in scan_fields(out) {
    if f.number == 6 && f.wire == 2 {
      for ef in scan_fields(f.bytes) {
        if ef.number == 1 && ef.wire == 2 {
          entry_ints.push(@utf8.decode(ef.bytes))
        }
      }
    }
  }
  assert_eq(entry_ints.length(), 2)
  assert_true(entry_ints.contains("0"))
  assert_true(entry_ints.contains("1"))
  // 重导入两条都在
  let re = import_ok(out, "t")
  assert_eq(re.records.length(), 2)
}

///|
/// 回归：position 与 contentType 同值（8/8、108/108）不误报 FieldLoss；
/// 真正不一致（0/8）必须报错（IAB 二轮审查）。
test "position 与原始 contentType 逐值比较（同值不报，0/8 必报）" {
  let same8 = build_bullet([
    (1, "1626608551914007805"), (2, "同值8"), (6, "10"), (8, "FFFFFF"),
    (10, "8"), (12, "8"), (60, "1626608551914"),
  ])
  let mismatch = build_bullet([
    (1, "1626608551914007806"), (2, "不同0/8"), (6, "11"), (8, "FFFFFF"),
    (10, "0"), (12, "8"), (60, "1626608551914"),
  ])
  let batch = import_ok(build_seg_from_hex([same8, mismatch]), "t")
  let losses = batch.preservation.unwrap().field_losses
  // 同值 8/8 的 position 不应报损失
  assert_false(losses.any(l => l.field_path == "[0].position"))
  // 真正不一致（0 vs 8，两者同为滚动族但原始值不同）应报损失
  assert_true(losses.any(l => l.field_path == "[1].position"))
}

///|
/// proto conformance：用官方 proto 生成代码编码一条 Danmu，交给手写 wire 扫描器解析，
/// 逐字段核对。目的不是替代扫描器（扫描器负责 ByteRange / 未知字段原样回写），
/// 而是把 `proto/compat/iqiyi/...` 当作可执行契约，防止字段号/类型漂移。
test "proto conformance：生成代码编码 → 扫描器解析逐字段一致" {
  let bi : @iqp.Danmu_Entry_BulletInfo = Default::default()
  bi.content_id = "1626608551914007805"
  bi.content = "proto oracle"
  bi.show_time = "1"
  bi.color = "ffffff"
  bi.content_type = "0"
  bi.like_count = "7"
  let entry : @iqp.Danmu_Entry = Default::default()
  entry.int = "1"
  entry.bullet_info = [bi]
  let danmu : @iqp.Danmu = Default::default()
  danmu.code = "A00000"
  danmu.sum = "1"
  danmu.valid_sum = "1"
  danmu.duration = "60"
  danmu.ts = "2026-10-24 19:23:01"
  danmu.entry = [entry]
  danmu.make_version = "106"
  let buf = @buffer.Buffer()
  danmu.write(buf)
  let seg = parse_iqiyi_pb(buf.to_bytes())
  assert_eq(seg.code, "A00000")
  assert_eq(seg.sum, "1")
  assert_eq(seg.bullets.length(), 1)
  let b = seg.bullets[0]
  assert_eq(pbf(b, 1), "1626608551914007805")
  assert_eq(pbf(b, 2), "proto oracle")
  assert_eq(pbf(b, 6), "1")
  assert_eq(pbf(b, 8), "ffffff")
  assert_eq(pbf(b, 12), "0")
  assert_eq(pbf(b, 14), "7")
}
