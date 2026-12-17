// 逐字节保真回归：导出的官方形态与真实响应原文完全一致。
//
// 这是最强的一条保真断言 —— 它同时覆盖了
//   键序（color/memberUuid/roleImage/uuid/barrageUuid/roleUuid/content/colorList/
//         likeNum/times/isBarrageEmoji/vodUuid/unLikeNum/roleName/sactionUuid/emojiUuidList）、
//   数字形态（整数不带 `.0`）、
//   字符串大小写（`#ffffff` 与 `#FFFFFF` 各自保形）、
//   桶结构与升序、
//   以及"没有任何字段被静默丢弃或多加"。
// 样本见 testdata.mbt（23 集 16 811 条中挑选的 11 条代表集）。

///|
test "逐字节保真：导出等于官方响应原文" {
  let a = MaiduiduiJsonTransformer::new()
  let batch = import_text(real_envelope)
  let out = @utf8.decode(@adapter_api.DanmakuTransformer::export_bytes(a, batch))
  assert_eq(real_envelope, out)
}

///|
test "逐字节保真：裸数组与包装形态归一后与原文一致" {
  let a = MaiduiduiJsonTransformer::new()
  // 裸数组 / Wrapped 是宿主裁剪形态，导出统一回官方 Raw 形态
  let from_wrapped = import_text(real_wrapped)
  let out = @utf8.decode(@adapter_api.DanmakuTransformer::export_bytes(a, from_wrapped))
  assert_true(out.has_prefix("{\"msgType\":0,\"msg\":\"操作成功\",\"data\":[{\"times\":6,"))
  // 单条最小样本往返
  let from_min = import_text(minimal_item)
  let out2 = @utf8.decode(@adapter_api.DanmakuTransformer::export_bytes(a, from_min))
  assert_true(out2.contains("\"content\":\"hi\""))
  assert_true(out2.contains("\"times\":0,"))
}
