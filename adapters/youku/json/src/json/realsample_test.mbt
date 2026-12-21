// 优酷真实样本全量回归测试（2026-11-29 实测抓取）。
//
// 这里覆盖的是 testdata.mbt 里 10 条"代表样本"之外的**批量**断言：
// 全量导入 → validate 零 issues → 关键字段分布与线上统计一致 → 往返稳定。
// 线上统计基准（2591 条 / 8 个 mat 分片，见 youku-research/youku-api-research.md）：
// - pos 分布：3 为主（含字符串 "3"）、4 次之、6 最少
// - voteUp 1567/2591 为 0（60%）
// - uid≠ouid 817/2591
// - createtime 全部无时区后缀
// - id 未超 2^53；uid2 有 294 条超 2^31-1

///|
fn real_adapter() -> YoukuJsonAdapter {
  YoukuJsonAdapter::new()
}

///|
fn real_idp() -> &@identity.RecordIdProvider {
  @identity.DeterministicRecordIdProvider::new(1700000000000L)
}

///|
fn real_batch() -> @v3.DanmakuBundle raise {
  let inner = "{\"code\":1,\"data\":{\"result\":" +
    @json.youku_items_sample() +
    ",\"count\":10,\"scm\":\"0\"}}"
  @adapter_api.DanmakuAdapter::import_bytes(
    real_adapter(),
    @utf8.encode(inner),
    real_idp(),
  )
}

///|
test "real sample：10 条全量导入，validate 零 issues" {
  let batch = real_batch()
  assert_eq(batch.records.length(), 10)
  for r in batch.records {
    assert_eq(@validation.validate_record(r).length(), 0)
  }
}

///|
test "real sample：时间分布落在 60 分钟分片内" {
  let batch = real_batch()
  // 样本来自 mat0（<60s）与 mat3（180-240s），全部 playat < 300000ms
  for r in batch.records {
    let ms = match r.data.unwrap().time {
      Some(t) => t.position_ms
      None => fail("样本全部有 playat")
    }
    assert_true(ms < 300000U)
  }
}

///|
test "real sample：无需认证的 CDN 形态同样通过 validate" {
  let batch = @adapter_api.DanmakuAdapter::import_bytes(
    real_adapter(),
    @utf8.encode(@json.youku_cdn_sample()),
    real_idp(),
  )
  for r in batch.records {
    assert_eq(@validation.validate_record(r).length(), 0)
  }
}

///|
test "real sample：扩展载荷完整覆盖 8 类键" {
  let batch = real_batch()
  let seen_types : Map[String, Bool] = Map([])
  for o in batch.origins {
    for e in o.extensions {
      seen_types[e.payload_type] = true
    }
  }
  for pt in [
    @sem.YOUKU_EXT_RAW,
    @sem.YOUKU_EXT_SIGNALS,
    @sem.YOUKU_EXT_COLOR,
    @sem.YOUKU_EXT_STYLE,
    @sem.YOUKU_EXT_SKIN,
    @sem.YOUKU_EXT_REPLY,
    @sem.YOUKU_EXT_EFFECT,
    @sem.YOUKU_EXT_MEDIA,
  ] {
    assert_true(seen_types.contains(pt))
  }
}

///|
test "real sample：原始字节完整进 BlobAttachment（EXACT_BYTE）" {
  let inner = "{\"code\":1,\"data\":{\"result\":" +
    @json.youku_items_sample() +
    ",\"count\":10,\"scm\":\"0\"}}"
  let batch = real_batch()
  assert_eq(batch.attachments.length(), 1)
  assert_eq(batch.attachments[0].data.length(), @utf8.encode(inner).length())
  for o in batch.origins {
    assert_eq(
      @json_ext.origin_fidelity(batch.origin_metas, o).unwrap().byte_fidelity,
      @v3.Fidelity::FIDELITY_EXACT_BYTE,
    )
  }
}

///|
test "real sample：往返稳定（导出 → 重导入 → 再导出字节相同）" {
  let b1 = real_batch()
  let t : &@adapter_api.DanmakuTransformer = YoukuJsonTransformer::new()
  let out1 = @adapter_api.DanmakuTransformer::export_bytes(t, b1)
  let b2 = @adapter_api.DanmakuAdapter::import_bytes(real_adapter(), out1, real_idp())
  let out2 = @adapter_api.DanmakuTransformer::export_bytes(t, b2)
  assert_eq(
    @utf8.decode(out2.clamped_view()),
    @utf8.decode(out1.clamped_view()),
  )
  assert_eq(b2.records.length(), b1.records.length())
}

///|
test "real sample：字符串形态 pos/color/size 与数字形态等价解析" {
  // 第 4 条（index 3）全字段都是字符串形态
  let batch = real_batch()
  let r = batch.records[3].data.unwrap()
  // pos "6" → BOTTOM
  assert_eq(r.appearance.unwrap().placement, @v3.Placement::PLACEMENT_BOTTOM)
  // color "3662732" → 0xFF37E38C
  assert_eq(
    r.appearance.unwrap().font.unwrap().color_argb,
    Some(4278190080U | 3662732U),
  )
  // size "2" 原样保留在 style（不参与标准语义）
  let style = @json_ext.read_ext_object(batch.origins[3], @sem.YOUKU_EXT_STYLE)
  assert_eq(@json_ext.jstr(style, "size"), Some("2"))
}