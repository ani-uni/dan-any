// 缺 uuid 的记录：两次导出必须字节一致，且两条记录不能坍缩成同一个 origin。
//
// 这是 hanjutv 会话抓出过的 Critical 缺陷的同构检查：`origin_id_v1` 的 danmaku_id
// 若为空串，同文件里多条无 id 记录会算出**同一个** origin id，导出时
// `origin_by_id` 相互覆盖 → 二次导出把 A 记录的字段写成 B 的。
// 修法是 danmaku_id 为空时用 DigestOriginTracker 按内容摘要 + 出现次序回退。

///|
test "缺 uuid 的两条记录：两次导出字节一致（origin 不坍缩）" {
  let a = MaiduiduiJsonAdapter::new()
  let t = MaiduiduiJsonTransformer::new()
  let text = "{\"msgType\":0,\"data\":[{\"times\":1,\"barrageList\":[{\"content\":\"a\",\"times\":1,\"colorList\":[\"#ffffff\"],\"barrageUuid\":1},{\"content\":\"b\",\"times\":1,\"colorList\":[\"#ffffff\"],\"barrageUuid\":1}]}]}"
  let b1 = @adapter_api.DanmakuAdapter::import_bytes(
    a,
    @utf8.encode(text),
    @identity.DeterministicRecordIdProvider::new(1L),
  )
  @contract.assert_bundle_contract(b1)
  assert_true(b1.origins[0].source_danmaku is None)
  assert_true(b1.origins[1].source_danmaku is None)
  assert_true(@json_ext.read_platform_id(b1.origins[0]) is None)
  assert_true(@json_ext.read_platform_id(b1.origins[1]) is None)
  assert_true(b1.origins[0].id != b1.origins[1].id)
  @contract.assert_no_id_roundtrip_stable(a, t, @utf8.encode(text))
  let o1 = @utf8.decode(@adapter_api.DanmakuTransformer::export_bytes(t, b1))
  let b2 = @adapter_api.DanmakuAdapter::import_bytes(
    a,
    @utf8.encode(o1),
    @identity.DeterministicRecordIdProvider::new(1L),
  )
  @contract.assert_bundle_contract(b2)
  let o2 = @utf8.decode(@adapter_api.DanmakuTransformer::export_bytes(t, b2))
  assert_eq(o1, o2)
  // 两条记录的内容都必须还在（没有互相覆盖）
  assert_true(o1.contains("\"content\":\"a\""))
  assert_true(o1.contains("\"content\":\"b\""))
}
