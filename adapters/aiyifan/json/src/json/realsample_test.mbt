// 爱壹帆 / 酷播真实样本全量回归测试（2026-11-29 实测抓取）。
//
// 这里覆盖 testdata.mbt 里 10 条"代表样本"之外的**批量**断言：
// 全量导入 → validate 零 issues → 关键字段分布与线上统计一致 → 往返稳定。
//
// 线上统计基准（2986 条去重合集 / 5 个剧集 / 双通道，见
// iyf-research/aiyifan-api-research.md）：
// - position：0 占 2981/2986（滚动），1 占 5/2986（顶部），2 未观测但 APK 明确支持
// - color：2919 条 6 位、10 条 8 位、57 条空串
// - prefix：3 占 2692、2 占 58、0 占 66、1 占 16
// - good：0-420，420 条 >0（庆余年第2季 ep02 2117 条样本内）
// - second：Web 有 3 位小数、App 截断成整型；同集同 guid 396/516 条不同
// - addTime：2986/2986 秒为 ":00"（服务端按分钟截断）

///|
fn real_adapter() -> AiyifanJsonAdapter {
  AiyifanJsonAdapter::new()
}

///|
fn real_idp() -> &@identity.RecordIdProvider {
  @identity.DeterministicRecordIdProvider::new(1700000000000L)
}

///|
fn real_web() -> @v3.DanmakuBundle raise {
  @adapter_api.DanmakuAdapter::import_bytes(
    real_adapter(),
    @utf8.encode(@json.aiyifan_web_sample()),
    real_idp(),
  )
}

///|
fn real_app() -> @v3.DanmakuBundle raise {
  @adapter_api.DanmakuAdapter::import_bytes(
    real_adapter(),
    @utf8.encode(@json.aiyifan_app_sample()),
    real_idp(),
  )
}

///|
fn real_export(b : @v3.DanmakuBundle) -> String raise {
  let t = AiyifanJsonTransformer::new()
  @utf8.decode(@adapter_api.DanmakuTransformer::export_bytes(t, b).clamped_view())
}

///|
fn real_placement(r : @v3.DanmakuRecord) -> @v3.Placement {
  match r.data {
    Some(d) =>
      match d.appearance {
        Some(a) => a.placement
        None => @v3.Placement::PLACEMENT_UNSPECIFIED
      }
    None => @v3.Placement::PLACEMENT_UNSPECIFIED
  }
}

///|
fn real_ms(r : @v3.DanmakuRecord) -> UInt32? {
  match r.data {
    Some(d) =>
      match d.time {
        Some(t) => Some(t.position_ms)
        None => None
      }
    None => None
  }
}

///|
fn real_text(r : @v3.DanmakuRecord) -> String {
  match r.data {
    Some(d) =>
      match d.content {
        Some(c) =>
          match c.body {
            @v3.DanmakuContent_Body::Text(t) => t
            _ => ""
          }
        None => ""
      }
    None => ""
  }
}

// ---------------------------------------------------------------------------
// 全量导入
// ---------------------------------------------------------------------------

///|
test "real sample：Web 10 条全量导入，validate 零 issues" {
  let batch = real_web()
  assert_eq(batch.records.length(), 10)
  for r in batch.records {
    assert_eq(@validation.validate_record(r).length(), 0)
  }
}

///|
test "real sample：App 10 条全量导入，validate 零 issues" {
  let batch = real_app()
  assert_eq(batch.records.length(), 10)
  for r in batch.records {
    assert_eq(@validation.validate_record(r).length(), 0)
  }
}

///|
test "real sample：原始字节 EXACT_BYTE 完整内嵌且长度一致" {
  let text = @json.aiyifan_web_sample()
  let batch = @adapter_api.DanmakuAdapter::import_bytes(
    real_adapter(),
    @utf8.encode(text),
    real_idp(),
  )
  assert_eq(batch.attachments.length(), 1)
  assert_eq(batch.attachments[0].data.length(), @utf8.encode(text).length())
}

// ---------------------------------------------------------------------------
// 关键字段分布（与线上统计一致）
// ---------------------------------------------------------------------------

///|
test "real sample：position 分布（5 条顶部 + 5 条滚动，对齐线上极稀有顶部）" {
  let batch = real_web()
  let mut top = 0
  let mut scroll = 0
  for r in batch.records {
    match real_placement(r) {
      @v3.Placement::PLACEMENT_TOP => top += 1
      @v3.Placement::PLACEMENT_SCROLL_RTL => scroll += 1
      _ => fail("样本无底部弹幕")
    }
  }
  assert_eq(top, 5)
  assert_eq(scroll, 5)
}

///|
test "real sample：color 三态分布（6 位 / 8 位 / 空串）" {
  let batch = real_web()
  let mut has6 = 0
  let mut has8 = 0
  let mut empty = 0
  for r in batch.records {
    let c = match r.data.unwrap().appearance.unwrap().font.unwrap().color_argb {
      Some(v) => v
      None => {
        empty += 1
        continue
      }
    }
    if @sem.alpha_of(c) != 255U {
      has8 += 1
    } else {
      has6 += 1
    }
  }
  // 样本设计：2 条空串（第 7、8 条），其余 8 条有颜色
  assert_eq(empty, 2)
  assert_eq(has6 + has8, 8)
}

///|
test "real sample：second 毫秒精度（Web）与整秒（App）" {
  let web = real_web()
  let app = real_app()
  // Web 有 3 位小数（如 1099.643 → 1099643）
  assert_eq(real_ms(web.records[0]), Some(1099643U))
  assert_eq(real_ms(web.records[1]), Some(2618371U))
  // App 截断成整秒（1099）
  assert_eq(real_ms(app.records[0]), Some(1099000U))
  assert_eq(real_ms(app.records[1]), Some(2618000U))
}

///|
test "real sample：App 与 Web 同 guid 的秒值不同（396/516 实测现象）" {
  let web = real_web()
  let app = real_app()
  let mut differ = 0
  for i in 0..<web.records.length() {
    if real_ms(web.records[i]) != real_ms(app.records[i]) {
      differ += 1
    }
  }
  // 样本 10 条里第 2、3、4 条带小数（2618.371/1168.167/1526.033/2232.93）
  assert_true(differ >= 4)
}

///|
test "real sample：正文全部非空（导入已过滤空文本）" {
  let batch = real_web()
  for r in batch.records {
    assert_true(real_text(r).length() > 0)
  }
}

///|
test "real sample：正文含中文/emoji/标点，原样保留" {
  let batch = real_web()
  // 第 6 条正文含 emoji（"@，😂"）
  let t6 = real_text(batch.records[6])
  assert_eq(t6, "@，😂")
  // 第 7 条含全角波浪号（"这小傲娇眼神～ 哼～"）
  let t7 = real_text(batch.records[7])
  assert_true(t7.contains("～"))
}

// ---------------------------------------------------------------------------
// addTime FieldLoss
// ---------------------------------------------------------------------------

///|
test "real sample：Web 10 条全部因 addTime 记 FieldLoss" {
  let batch = real_web()
  let n = match batch.preservation {
    Some(p) => p.field_losses.iter().filter(l => l.field_path.contains("addTime")).count()
    None => fail("preservation 应存在")
  }
  assert_eq(n, 10)
}

///|
test "real sample：字段损失只来自 addTime（其余字段无损）" {
  let batch = real_web()
  match batch.preservation {
    Some(p) => {
      for l in p.field_losses {
        assert_true(l.field_path.contains("addTime"))
      }
    }
    None => fail("preservation 应存在")
  }
}

// ---------------------------------------------------------------------------
// 往返
// ---------------------------------------------------------------------------

///|
test "real sample：Web 往返字节幂等" {
  let s1 = real_export(real_web())
  let s2 = real_export(
    @adapter_api.DanmakuAdapter::import_bytes(
      real_adapter(),
      @utf8.encode(s1),
      real_idp(),
    ),
  )
  assert_eq(s1, s2)
}

///|
test "real sample：App 往返字节幂等" {
  let s1 = real_export(real_app())
  let s2 = real_export(
    @adapter_api.DanmakuAdapter::import_bytes(
      real_adapter(),
      @utf8.encode(s1),
      real_idp(),
    ),
  )
  assert_eq(s1, s2)
}

///|
test "real sample：往返 content_digest 10/10 一致（Web）" {
  let b1 = real_web()
  let b2 = @adapter_api.DanmakuAdapter::import_bytes(
    real_adapter(),
    @utf8.encode(real_export(b1)),
    real_idp(),
  )
  for i in 0..<b1.records.length() {
    assert_eq(
      b1.records[i].content_digest.unwrap().value,
      b2.records[i].content_digest.unwrap().value,
    )
  }
}

///|
test "real sample：往返 content_digest 10/10 一致（App）" {
  let b1 = real_app()
  let b2 = @adapter_api.DanmakuAdapter::import_bytes(
    real_adapter(),
    @utf8.encode(real_export(b1)),
    real_idp(),
  )
  for i in 0..<b1.records.length() {
    assert_eq(
      b1.records[i].content_digest.unwrap().value,
      b2.records[i].content_digest.unwrap().value,
    )
  }
}

///|
test "real sample：往返 8 位 color 形态逐字节保持" {
  let s1 = real_export(real_web())
  // 第 5 条源侧 #ff00bacf、第 9 条 #ffffffff —— 必须在产物里原样出现
  assert_true(s1.contains("#ff00bacf"))
  assert_true(s1.contains("#ffffffff"))
}

///|
test "real sample：往返 addTime 原串保持" {
  let s1 = real_export(real_web())
  assert_true(s1.contains("2023-06-25T11:34:00"))
  assert_true(s1.contains("2024-05-17T02:12:00"))
}

// ---------------------------------------------------------------------------
// 媒体与作者
// ---------------------------------------------------------------------------

///|
test "real sample：媒体标识全部为 {lid}_{vid} 形态" {
  let batch = real_web()
  for o in batch.origins {
    let m = match @json_ext.origin_source_media(batch.origin_metas, o) {
      Some(m) => m.media_id
      None => fail("source_media 应存在")
    }
    assert_true(m.contains("_"))
    // 两段都应是数字
    let idx = match m.find("_") {
      Some(i) => i
      None => fail("应含 _")
    }
    assert_true(idx > 0)
    assert_true(@json_ext.parse_int64_str(m[:idx].to_owned()) is Some(_))
    assert_true(
      @json_ext.parse_int64_str(m[idx + 1:m.length()].to_owned()) is Some(_),
    )
  }
}

///|
test "real sample：作者全部非 anonymous 且为数字 uid" {
  let batch = real_web()
  for o in batch.origins {
    let a = match o.source_author {
      Some(a) => a.id
      None => fail("source_author 应存在")
    }
    assert_true(a != "anonymous")
    assert_true(@json_ext.parse_int64_str(a) is Some(_))
  }
}

///|
test "real sample：无 WeightSignal（官方无权重公式）" {
  let batch = real_web()
  assert_eq(batch.weight_signals.length(), 0)
}

///|
test "real sample：所有记录 send_time 均为空" {
  let batch = real_web()
  for r in batch.records {
    assert_true(r.data.unwrap().send_time is None)
  }
}

///|
test "real sample：无 size_px / opacity（格式无此字段）" {
  let batch = real_web()
  for r in batch.records {
    let f = r.data.unwrap().appearance.unwrap().font.unwrap()
    assert_true(f.size_px is None)
    assert_true(f.opacity is None)
    assert_true(f.bold is None)
  }
}

// ---------------------------------------------------------------------------
// 与其它平台互不误判（真实产物交叉）
// ---------------------------------------------------------------------------

///|
test "real sample：导出产物仍能被本适配器识别（自识别闭合）" {
  let s = real_export(real_web())
  let a = real_adapter()
  assert_true(@adapter_api.DanmakuAdapter::detect(a, @utf8.encode(s)))
}
