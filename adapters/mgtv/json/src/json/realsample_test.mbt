// 芒果TV 真实线上样本回归（数据见 testdata.mbt，来源与统计在其头注释）。
//
// 覆盖：
// - 342 条完整 CDN 60 秒分片：全量导入、validate_record 全绿、位置/标签分布、
//   原始字节内嵌、不伪造 send_time、不生成 WeightSignal、导出往返零差异
// - 235 条 cdn/opbarrage 合并样本：7 种 type、17 条双色渐变全部正确识别为 FieldLoss
//   （其余记录零损失）且完整双端保留

///|
test "真实样本 342 条 CDN 分片：全量导入 + validate 全绿" {
  let a : &@adapter_api.DanmakuAdapter = MgtvJsonAdapter::with_media_id(
    "24798337-860383",
  )
  let idp : &@identity.RecordIdProvider = @identity.DeterministicRecordIdProvider::new(
    1764312000000L,
  )
  let sample = mgtv_cdn_sample()
  let bytes = @utf8.encode(sample)
  assert_true(a.detect(bytes))
  let batch = a.import_bytes(bytes, idp)
  assert_eq(batch.records.length(), 342)
  assert_eq(batch.origins.length(), 342)
  assert_eq(batch.origin_links.length(), 342)
  // 全部记录通过语义验证
  for r in batch.records {
    assert_eq(@validation.validate_record(r).length(), 0)
  }
  // 不伪造发送时间、不生成 WeightSignal（v2 的自造公式已废弃）
  for r in batch.records {
    assert_true(r.data.unwrap().send_time is None)
  }
  assert_eq(batch.weight_signals.length(), 0)
  // 原始字节整块内嵌
  assert_eq(batch.attachments.length(), 1)
  assert_eq(batch.attachments[0].data.length(), bytes.length())
  // 首条：time=100ms（毫秒单位直取）、普通弹幕、滚动
  let d0 = batch.records[0].data.unwrap()
  assert_eq(d0.time.unwrap().position_ms, 100U)
  assert_eq(d0.appearance.unwrap().placement, @v3.PLACEMENT_SCROLL_RTL)
  assert_true(d0.classification.unwrap().tags.is_empty())
}

///|
test "真实样本 342 条：位置与标签分布符合实测统计" {
  let a : &@adapter_api.DanmakuAdapter = MgtvJsonAdapter::with_media_id("m")
  let idp : &@identity.RecordIdProvider = @identity.DeterministicRecordIdProvider::new(
    1764312000000L,
  )
  let batch = a.import_bytes(@utf8.encode(mgtv_cdn_sample()), idp)
  let mut scroll = 0
  let mut top = 0
  let mut bottom = 0
  let mut advanced = 0
  let mut interactive = 0
  for r in batch.records {
    match r.data.unwrap().appearance.unwrap().placement {
      @v3.PLACEMENT_SCROLL_RTL => scroll += 1
      @v3.PLACEMENT_TOP => top += 1
      @v3.PLACEMENT_BOTTOM => bottom += 1
      _ => ()
    }
    let tags = r.data.unwrap().classification.unwrap().tags
    if tags.contains(@v3.Tag::TAG_ADVANCED) {
      advanced += 1
    }
    if tags.contains(@v3.Tag::TAG_INTERACTIVE) {
      interactive += 1
    }
  }
  // 实测：v2_position 有 4 条（2 条 =1、2 条 =2），其余 338 条滚动
  assert_eq(scroll, 338)
  assert_eq(top, 2)
  assert_eq(bottom, 2)
  // 实测 type 分布 {0:255, 3:86, 18:1} → 交互类 86 条（type=3）、高级 1 条（type=18）
  assert_eq(interactive, 86)
  assert_eq(advanced, 1)
}

///|
test "真实样本 342 条：导出往返零差异" {
  let a : &@adapter_api.DanmakuAdapter = MgtvJsonAdapter::with_media_id("m")
  let idp : &@identity.RecordIdProvider = @identity.DeterministicRecordIdProvider::new(
    1764312000000L,
  )
  let batch = a.import_bytes(@utf8.encode(mgtv_cdn_sample()), idp)
  let out = @adapter_api.DanmakuTransformer::export_bytes(
    MgtvJsonTransformer::new(), batch,
  )
  let again = a.import_bytes(out, idp)
  assert_eq(again.records.length(), 342)
  let mut i = 0
  for r in again.records {
    let before = batch.records[i].data.unwrap()
    let after = r.data.unwrap()
    assert_eq(before.time.unwrap().position_ms, after.time.unwrap().position_ms)
    assert_eq(
      before.appearance.unwrap().placement,
      after.appearance.unwrap().placement,
    )
    assert_eq(
      before.classification.unwrap().tags,
      after.classification.unwrap().tags,
    )
    assert_eq(
      before.appearance.unwrap().font.unwrap().color_argb,
      after.appearance.unwrap().font.unwrap().color_argb,
    )
    assert_eq(@validation.validate_record(r).length(), 0)
    i += 1
  }
}

///|
test "真实样本 342 条：无 FieldLoss（该分片无渐变/无越界值）" {
  let a : &@adapter_api.DanmakuAdapter = MgtvJsonAdapter::with_media_id("m")
  let idp : &@identity.RecordIdProvider = @identity.DeterministicRecordIdProvider::new(
    1764312000000L,
  )
  let batch = a.import_bytes(@utf8.encode(mgtv_cdn_sample()), idp)
  let losses = batch.preservation.unwrap().field_losses
  assert_eq(losses.length(), 0)
  for o in batch.origins {
    let f = @json_ext.origin_fidelity(batch.origin_metas, o).unwrap()
    assert_eq(f.byte_fidelity, @v3.FIDELITY_EXACT_BYTE)
    assert_eq(f.semantic_fidelity, @v3.FIDELITY_EXACT_SEMANTIC)
  }
}

///|
test "真实样本 235 条网关合并：7 种 type 与 17 条渐变精确核对" {
  let a : &@adapter_api.DanmakuAdapter = MgtvJsonAdapter::with_media_id("m")
  let idp : &@identity.RecordIdProvider = @identity.DeterministicRecordIdProvider::new(
    1764312000000L,
  )
  let bytes = @utf8.encode(mgtv_gateway_sample())
  assert_true(a.detect(bytes))
  let batch = a.import_bytes(bytes, idp)
  assert_eq(batch.records.length(), 235)
  for r in batch.records {
    assert_eq(@validation.validate_record(r).length(), 0)
  }
  // 17 条双色渐变现在进标准 TextGradient，不再产生 FieldLoss
  let losses = batch.preservation.unwrap().field_losses
  assert_eq(losses.length(), 0)
  let mut gradient_count = 0
  for r in batch.records {
    match r.data.unwrap().appearance.unwrap().font.unwrap().gradient {
      Some(_) => gradient_count += 1
      None => ()
    }
  }
  assert_eq(gradient_count, 17)
  // 位置分布：14 条非滚动（实测 v2_position 出现 14 次）
  let mut non_scroll = 0
  for r in batch.records {
    if r.data.unwrap().appearance.unwrap().placement != @v3.PLACEMENT_SCROLL_RTL {
      non_scroll += 1
    }
  }
  assert_eq(non_scroll, 14)
}

///|
test "真实样本 235 条：交互 53 + 高级 15、渐变记录降为 PARTIAL" {
  let a : &@adapter_api.DanmakuAdapter = MgtvJsonAdapter::with_media_id("m")
  let idp : &@identity.RecordIdProvider = @identity.DeterministicRecordIdProvider::new(
    1764312000000L,
  )
  let batch = a.import_bytes(@utf8.encode(mgtv_gateway_sample()), idp)
  let mut advanced = 0
  let mut interactive = 0
  for r in batch.records {
    let tags = r.data.unwrap().classification.unwrap().tags
    if tags.contains(@v3.Tag::TAG_ADVANCED) {
      advanced += 1
    }
    if tags.contains(@v3.Tag::TAG_INTERACTIVE) {
      interactive += 1
    }
  }
  // type 分布 {0:167, 3:53, 9:1, 12:9, 14:2, 16:1, 18:2}：
  // 交互 = type 3 → 53；高级 = 9+12+14+16+18 = 1+9+2+1+2 = 15
  assert_eq(interactive, 53)
  assert_eq(advanced, 15)
  // 渐变进标准语义后全部 EXACT_SEMANTIC
  let mut partial = 0
  for o in batch.origins {
    if @json_ext.origin_fidelity(batch.origin_metas, o).unwrap().semantic_fidelity == @v3.FIDELITY_PARTIAL {
      partial += 1
    }
  }
  assert_eq(partial, 0)
}

///|
test "真实样本 235 条：导出往返零差异（含 17 条渐变完整双端）" {
  let a : &@adapter_api.DanmakuAdapter = MgtvJsonAdapter::with_media_id("m")
  let idp : &@identity.RecordIdProvider = @identity.DeterministicRecordIdProvider::new(
    1764312000000L,
  )
  let batch = a.import_bytes(@utf8.encode(mgtv_gateway_sample()), idp)
  let out = @adapter_api.DanmakuTransformer::export_bytes(
    MgtvJsonTransformer::new(), batch,
  )
  let again = a.import_bytes(out, idp)
  assert_eq(again.records.length(), 235)
  let mut i = 0
  for r in again.records {
    let before = batch.records[i].data.unwrap()
    let after = r.data.unwrap()
    assert_eq(before.time.unwrap().position_ms, after.time.unwrap().position_ms)
    assert_eq(
      before.appearance.unwrap().placement,
      after.appearance.unwrap().placement,
    )
    assert_eq(
      before.appearance.unwrap().font.unwrap().color_argb,
      after.appearance.unwrap().font.unwrap().color_argb,
    )
    i += 1
  }
  // 渐变再导入仍是 17 条标准 TextGradient（无 FieldLoss）
  let mut gradient_count = 0
  for r in again.records {
    match r.data.unwrap().appearance.unwrap().font.unwrap().gradient {
      Some(_) => gradient_count += 1
      None => ()
    }
  }
  assert_eq(gradient_count, 17)
  assert_eq(again.preservation.unwrap().field_losses.length(), 0)
}

///|
test "真实样本 342 条：uid 全部精确往返（含 183 条超 2^31-1）" {
  let a : &@adapter_api.DanmakuAdapter = MgtvJsonAdapter::with_media_id("m")
  let idp : &@identity.RecordIdProvider = @identity.DeterministicRecordIdProvider::new(
    1764312000000L,
  )
  let batch = a.import_bytes(@utf8.encode(mgtv_cdn_sample()), idp)
  let out = @adapter_api.DanmakuTransformer::export_bytes(
    MgtvJsonTransformer::new(), batch,
  )
  let again = a.import_bytes(out, idp)
  let mut mismatch = 0
  let mut i = 0
  for r in again.records {
    let before = batch.records[i].data.unwrap().author.unwrap().id.unwrap().id
    let after = r.data.unwrap().author.unwrap().id.unwrap().id
    if before != after {
      mismatch += 1
    }
    i += 1
  }
  // 代码审查（2026-11-29）发现的 uid 截断：修复前这里会有 183 条不一致，
  // 且导出文本里出现 `"uid":-834105639` 之类的回绕值。
  assert_eq(mismatch, 0)
  let text = @utf8.decode(out.clamped_view())
  assert_false(text.contains("\"uid\":-"))
}

///|
test "真实样本 342 条：id 字段全部省略（342/342 超 2^53）" {
  let a : &@adapter_api.DanmakuAdapter = MgtvJsonAdapter::with_media_id("m")
  let idp : &@identity.RecordIdProvider = @identity.DeterministicRecordIdProvider::new(
    1764312000000L,
  )
  let batch = a.import_bytes(@utf8.encode(mgtv_cdn_sample()), idp)
  let out = @adapter_api.DanmakuTransformer::export_bytes(
    MgtvJsonTransformer::new(), batch,
  )
  let text = @utf8.decode(out.clamped_view())
  // 代码审查（2026-11-29）发现的 raw 覆盖问题：修复前 id 会被 mgtv.raw 原样写出，
  // 反过来推翻"超 2^53 省略 id"的契约。
  assert_false(text.contains("\"id\":"))
  // ids 字符串形态全部保留
  assert_true(text.contains("\"ids\":\"7583001405957795100\""))
}
