// 空串字段保真：官方确实会发空串，导出必须原样回放。
//
// 教训：标准语义对空值的处理是"省略"（不伪造人造身份 / 不建空 tag），
// 但"省略"会破坏逐字节保真 —— 官方发过的 `"memberUuid":""` 不能被吞掉。
// 故所有可能为空的字符串字段都必须在 raw 里有原值兜底。

///|
fn edge_import(text : String) -> @v3.ImportBatch raise {
  let a = MaiduiduiJsonAdapter::new()
  @adapter_api.DanmakuAdapter::import_bytes(
    a,
    @utf8.encode(text),
    @identity.DeterministicRecordIdProvider::new(1700000000000L),
  )
}

///|
fn edge_export(batch : @v3.ImportBatch) -> String raise {
  let a = MaiduiduiJsonAdapter::new()
  @utf8.decode(@adapter_api.DanmakuTransformer::export_bytes(a, batch))
}

///|
test "空串 memberUuid 不被丢弃（官方会发空串）" {
  let text = "{\"msgType\":0,\"data\":[{\"times\":1,\"barrageList\":[{\"color\":\"#ffffff\",\"memberUuid\":\"\",\"roleImage\":\"\",\"uuid\":1,\"barrageUuid\":1,\"roleUuid\":\"\",\"content\":\"x\",\"colorList\":[\"#ffffff\"],\"likeNum\":0,\"times\":1,\"isBarrageEmoji\":0,\"vodUuid\":\"v\",\"unLikeNum\":0,\"roleName\":\"\",\"sactionUuid\":\"s\"}]}]}"
  let batch = edge_import(text)
  let out = edge_export(batch)
  assert_true(out.contains("\"memberUuid\":\"\""))
  // 条目级逐字节：导出把根级补成官方标准形态（msgType/msg/data），
  // 输入省略了 msg，故只比对 data 之后的条目部分。
  let item_start = text.find("[{\"times\":1,\"barrageList\":").unwrap_or(-1)
  assert_true(item_start > 0)
  assert_true(out.contains(text.substring(start=item_start)))
}

///|
test "空串 role* 三个字段都原样回放" {
  let text = "{\"msgType\":0,\"data\":[{\"times\":1,\"barrageList\":[{\"color\":\"#ffffff\",\"memberUuid\":\"m\",\"roleImage\":\"\",\"uuid\":1,\"barrageUuid\":1,\"roleUuid\":\"\",\"content\":\"x\",\"colorList\":[\"#ffffff\"],\"likeNum\":0,\"times\":1,\"isBarrageEmoji\":0,\"vodUuid\":\"v\",\"unLikeNum\":0,\"roleName\":\"\",\"sactionUuid\":\"s\"}]}]}"
  let out = edge_export(edge_import(text))
  assert_true(out.contains("\"roleImage\":\"\""))
  assert_true(out.contains("\"roleUuid\":\"\""))
  assert_true(out.contains("\"roleName\":\"\""))
  let item_start = text.find("[{\"times\":1,\"barrageList\":").unwrap_or(-1)
  assert_true(item_start > 0)
  assert_true(out.contains(text.substring(start=item_start)))
}

///|
test "非空 roleName 进 role 载荷且回放" {
  let text = "{\"msgType\":0,\"data\":[{\"times\":1,\"barrageList\":[{\"uuid\":1,\"content\":\"x\",\"times\":1,\"colorList\":[\"#ffffff\"],\"barrageUuid\":1,\"roleUuid\":\"r1\",\"roleName\":\"角色A\",\"roleImage\":\"http://i\"}]}]}"
  let batch = edge_import(text)
  let o = origin_of(batch, "1")
  let role = ext(o, "maiduidui.role")
  assert_true(role.contains("roleName"))
  assert_true(role.contains("roleUuid"))
  assert_true(role.contains("roleImage"))
  let out = edge_export(batch)
  assert_true(out.contains("\"roleName\":\"角色A\""))
}

///|
test "空 content 被跳过但原始字节完整保留" {
  let text = "{\"msgType\":0,\"data\":[{\"times\":1,\"barrageList\":[{\"uuid\":1,\"content\":\"\",\"times\":1,\"colorList\":[\"#ffffff\"],\"barrageUuid\":1}]}]}"
  let batch = edge_import(text)
  assert_eq(0, batch.records.length())
  assert_eq(1, batch.attachments.length())
  assert_eq(@utf8.encode(text), batch.attachments[0].data)
}

///|
/// times 原值一律镜像进 raw：合法值保证字节级往返，非法值（负数/超范围/非数值）
/// 只有 FieldLoss 没有标准位，若不进 raw 就永久丢失（审查 agent 抓出）。
test "非法 times 原值保留在 raw 且导出逐字节回放" {
  let cases = [
    // JSON 形态、期望回放的子串
    ("\"times\":-5", "\"times\":-5"),
    ("\"times\":1.5", "\"times\":1.5"),
    ("\"times\":\"oops\"", "\"times\":\"oops\""),
  ]
  for (times_json, expected) in cases {
    let clean = "{\"msgType\":0,\"data\":[{\"times\":1,\"barrageList\":[{\"uuid\":1,\"content\":\"x\",\"colorList\":[\"#ffffff\"],\"barrageUuid\":1," +
      times_json + "}]}]}"
    let batch = edge_import(clean)
    let o = origin_of(batch, "1")
    let raw = ext(o, "maiduidui.raw")
    assert_true(raw.contains("times"))
    let out = edge_export(batch)
    assert_true(out.contains(expected))
  }
}

///|
/// 合法 times 进 raw 后，导出仍取原值（字节级往返不被 position_ms 反推破坏）。
test "合法 times 原值在 raw 且导出取原值" {
  let text = "{\"msgType\":0,\"msg\":\"操作成功\",\"data\":[{\"times\":2649,\"barrageList\":[{\"uuid\":1,\"content\":\"x\",\"times\":2649,\"colorList\":[\"#ffffff\"],\"barrageUuid\":1}]}]}"
  let batch = edge_import(text)
  let o = origin_of(batch, "1")
  let raw = ext(o, "maiduidui.raw")
  match raw.get("times") {
    Some(@jsonlib.Json::Number(n, ..)) => assert_eq(2649.0, n)
    _ => fail("合法 times 原值也应当在 raw")
  }
  let out = edge_export(batch)
  assert_true(out.contains("\"times\":2649"))
}
