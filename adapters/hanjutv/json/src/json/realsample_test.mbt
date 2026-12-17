// 真实样本回归（19 条，覆盖全部 4 组官方渐变与 3 档 qua）。
//
// 目的：把"线上实测分布"固化成回归断言，防止后续改动悄悄破坏
// 渐变双色、tp 原值、qua/bc/lc 的分层与导出幂等。

///|
fn det_r() -> &@identity.RecordIdProvider {
  @identity.DeterministicRecordIdProvider::new(1700000000000L)
}

///|
fn import_r() -> @v3.DanmakuBundle raise {
  let a = HanjutvJsonAdapter::new()
  @adapter_api.DanmakuAdapter::import_bytes(a, @utf8.encode(regression_envelope), det_r())
}

///|
fn export_r(b : @v3.DanmakuBundle) -> String raise {
  let a = HanjutvJsonTransformer::new()
  @utf8.decode(@adapter_api.DanmakuTransformer::export_bytes(a, b))
}

///|
test "回归：19 条全部导入，记录数一致" {
  let b = import_r()
  assert_eq(b.records.length(), 19)
  assert_eq(b.origins.length(), 19)
}

///|
test "回归：全部记录通过 validate_record" {
  let b = import_r()
  for r in b.records {
    assert_eq(@validation.validate_record(r).length(), 0)
  }
}

///|
test "回归：4 组官方渐变全部进标准 TextGradient（6 条）" {
  let b = import_r()
  let mut grad_count = 0
  for r in b.records {
    match r.data {
      Some(d) =>
        match d.appearance {
          Some(app) =>
            match app.font {
              Some(f) =>
                match f.gradient {
                  Some(_) => grad_count += 1
                  None => ()
                }
              None => ()
            }
          None => ()
        }
      None => ()
    }
  }
  assert_eq(grad_count, 6)
}

///|
test "回归：3 档 qua 全部保留，且不发 WeightSignal" {
  let b = import_r()
  assert_eq(b.weight_signals.length(), 0)
  let mut q30 = 0
  let mut q70 = 0
  let mut q90 = 0
  for o in b.origins {
    let s = @json_ext.read_ext_object(o, "hanjutv.signals")
    match s.get("qua") {
      Some(@jsonlib.Json::Number(n, ..)) =>
        match n.to_int() {
          30 => q30 += 1
          70 => q70 += 1
          90 => q90 += 1
          _ => ()
        }
      _ => ()
    }
  }
  assert_eq(q30, 1)
  assert_eq(q70, 1)
  assert_eq(q90, 2)
}

///|
test "回归：tp=2 只有 2 条，其余 17 条为滚动" {
  let b = import_r()
  let mut top = 0
  for r in b.records {
    if r.data.unwrap().appearance.unwrap().placement == @v3.Placement::PLACEMENT_TOP {
      top += 1
    }
  }
  assert_eq(top, 2)
}

///|
test "回归：t 边界（0 与 3002268）正确落位" {
  let b = import_r()
  let zero = b.records.filter(r => r.data.unwrap().time.unwrap().position_ms == 0U)
  assert_eq(zero.length(), 1)
  let big = b.records.filter(r => r.data.unwrap().time.unwrap().position_ms == 3002268U)
  assert_eq(big.length(), 1)
}

///|
test "回归：导出幂等（字节完全相同）" {
  let b = import_r()
  let once = export_r(b)
  let b2 = import_r()
  let _ = b2
  let a = HanjutvJsonAdapter::new()
  let rebatch = @adapter_api.DanmakuAdapter::import_bytes(
    a,
    @utf8.encode(once),
    det_r(),
  )
  let twice = export_r(rebatch)
  assert_eq(once, twice)
}

///|
test "回归：往返 content_digest 19/19 一致" {
  let b = import_r()
  let once = export_r(b)
  let a = HanjutvJsonAdapter::new()
  let b2 = @adapter_api.DanmakuAdapter::import_bytes(a, @utf8.encode(once), det_r())
  assert_eq(b2.records.length(), 19)
  for r in b.records {
    let found = b2.records.filter(x => x.id == r.id)
    assert_eq(found.length(), 1)
    assert_eq(
      found[0].content_digest.unwrap().value,
      r.content_digest.unwrap().value,
    )
  }
}

///|
test "回归：原始字节 5.5 KB 级样本整块内嵌可逐字节还原" {
  let b = import_r()
  assert_eq(b.attachments.length(), 1)
  assert_eq(@utf8.decode(b.attachments[0].data), regression_envelope)
}

///|
test "回归：doc 只挂在首条记录（避免 N 份重复游标）" {
  let b = import_r()
  let mut doc_count = 0
  for o in b.origins {
    if o.extensions.any(e => e.payload_type == "hanjutv.doc") {
      doc_count += 1
    }
  }
  assert_eq(doc_count, 1)
}

///|
test "回归：导出后 doc 根级字段仍可复原（rescode/more）" {
  let b = import_r()
  let out = export_r(b)
  assert_true(out.contains("\"rescode\":0"))
  assert_true(out.contains("\"more\":0"))
}
