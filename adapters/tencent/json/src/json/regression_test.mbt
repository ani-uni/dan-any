///|
fn rt_json(s : String) -> (String, @v3.DanmakuBundle, @v3.DanmakuBundle) raise {
  let a : &@adapter_api.DanmakuAdapter = TencentJsonAdapter::with_media_id("m")
  let idp : &@identity.RecordIdProvider = @identity.DeterministicRecordIdProvider::new(
    1764312000000L,
  )
  let b1 = a.import_bytes(@utf8.encode(s), idp)
  let t : &@adapter_api.DanmakuTransformer = TencentJsonTransformer::new()
  let out = @utf8.decode(t.export_bytes(b1).clamped_view())
  let b2 = a.import_bytes(@utf8.encode(out), idp)
  (out, b1, b2)
}

///|
/// 回归（代码审查 C1）：`block_quality_subtype` 曾因"子树循环跳过 + raw 静态表排除"
/// 两处都不收而永久丢失，导出恒写 `[]`。
test "回归 C1：block_quality_subtype 完整往返" {
  let (out, _, b2) = rt_json(
    "{\"barrage_list\":[{\"id\":\"1\",\"content\":\"x\",\"time_offset\":\"1000\",\"block_quality_subtype\":[1,2]}]}",
  )
  assert_true(out.contains("[1,2]"))
  // 扩展里也必须真的存下了
  let raw = @json_ext.read_ext_object(b2.origins[0], "tencent.raw")
  assert_true(raw.contains("block_quality_subtype"))
}

///|
/// 回归（代码审查 C2）：`content_style` 解析成功时曾**不存原始串**，导出只能由单色
/// 合成，丢掉渐变右端、position 与 extras（animationElementUrl/colorConfigId/...）。
test "回归 C2：content_style 的渐变右端/position/extras 完整往返" {
  let (out, _, _) = rt_json(
    "{\"barrage_list\":[{\"id\":\"1\",\"content\":\"x\",\"time_offset\":\"1000\",\"create_time\":\"100\"," +
    "\"content_style\":\"{\\\"color\\\":\\\"ffffff\\\",\\\"gradient_colors\\\":[\\\"ff53fd\\\",\\\"fbf076\\\"],\\\"position\\\":2,\\\"colorConfigId\\\":\\\"abc\\\"}\"}]}",
  )
  assert_true(out.contains("fbf076"))
  assert_true(out.contains("colorConfigId"))
  // position 也要保留（不是被重置成 1）
  assert_true(out.contains("\\\"position\\\":2"))
}

///|
/// 回归（代码审查 I1）：缺 time 曾导出成 `time_offset:"0"`，重导入变成真实的
/// `position_ms=0` —— 伪造时间。digest 不区分 None 与 Some(0)，故只能靠本测试发现。
test "回归 I1：缺 time 不伪造 0" {
  let (out, b1, b2) = rt_json(
    "{\"barrage_list\":[{\"id\":\"1\",\"content\":\"x\"}]}",
  )
  assert_true(b1.records[0].data.unwrap().time is None)
  assert_true(b2.records[0].data.unwrap().time is None)
  // 导出里不应出现 time_offset 键（而不是写成 0）
  assert_false(out.contains("\"time_offset\""))
}

///|
/// 回归（代码审查 I2）：这些键由专用载荷收下、被 `is_modeled_key` 排除出 raw 兜底，
/// 但导出侧曾完全不回放 → 静默丢失。
test "回归 I2：专用载荷里的键全部回放" {
  let (out, _, _) = rt_json(
    "{\"barrage_list\":[{\"id\":\"1\",\"content\":\"x\",\"time_offset\":\"1000\",\"uin\":777," +
    "\"nick\":\"n\",\"danmu_back_pic\":\"bp\",\"danmu_back_color\":\"bc\"," +
    "\"highlight_color\":\"hc\",\"priority\":5,\"hold_time\":9,\"content_type\":3,\"first_tag\":1}]}",
  )
  for k in [
    "uin", "danmu_back_pic", "danmu_back_color", "highlight_color", "priority",
    "hold_time", "content_type", "first_tag",
  ] {
    assert_true(out.contains("\"\{k}\"".to_string()))
  }
}

///|
/// 回归（代码审查 I3）：`content_style` 不是字符串、`nick` 不是字符串时，
/// 专用分支拿不到，必须回落到 raw（而不是按字段名静态跳过 → 永久丢失）。
test "回归 I3：形态不符的值回落到 raw" {
  let a : &@adapter_api.DanmakuAdapter = TencentJsonAdapter::with_media_id("m")
  let idp : &@identity.RecordIdProvider = @identity.DeterministicRecordIdProvider::new(
    1764312000000L,
  )
  let b = a.import_bytes(
    @utf8.encode(
      "{\"barrage_list\":[{\"id\":\"1\",\"content\":\"x\",\"time_offset\":\"1000\",\"content_style\":{\"color\":\"ff0000\"},\"nick\":123}]}",
    ),
    idp,
  )
  let raw = @json_ext.read_ext_object(b.origins[0], "tencent.raw")
  assert_true(raw.contains("content_style"))
  assert_true(raw.contains("nick"))
}
