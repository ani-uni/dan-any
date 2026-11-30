// 搜狐视频 JSON 边界测试：颜色 0 / 非字符串 c / uid 数字 / 非数组 comments / 掩码字段。

///|
fn edge_import(text : String) -> @v3.ImportBatch raise {
  let a = SohuJsonAdapter::new()
  @adapter_api.DanmakuAdapter::import_bytes(a, @utf8.encode(text), det())
}

///|
fn edge_export(batch : @v3.ImportBatch) -> String raise {
  let a = SohuJsonAdapter::new()
  let t : &@adapter_api.DanmakuTransformer = a
  @utf8.decode(@adapter_api.DanmakuTransformer::export_bytes(t, batch))
}

///|
fn edge_json(comments : String) -> String {
  "{\"msg\":\"ok\",\"ver\":\"201707\",\"status\":1,\"info\":{" +
  "\"vid\":1,\"pct\":2,\"tt\":1,\"dfopt\":{\"c\":\"16777215\",\"s\":\"m\",\"m\":\"l\",\"p\":\"t\",\"l\":\"n\"}," +
  "\"comments\":[" +
  comments +
  "]}}"
}

test "颜色 0 视为未设置，不是黑色" {
  let text = edge_json(
    "{\"dd\":1700000000,\"uid\":\"1\",\"c\":\"零色\",\"star\":0,\"t\":{\"c\":\"0\",\"s\":\"m\",\"m\":\"l\",\"p\":\"t\",\"l\":\"n\"},\"v\":1,\"created\":\"1700000000.000\",\"name\":\"\",\"i\":\"1\",\"photo\":\"\",\"fcount\":0,\"roleType\":0,\"roleId\":0,\"userVip\":0,\"type\":0}",
  )
  let batch = edge_import(text)
  assert_eq(color_of(batch.records[0]), None)
  // 原生导出的 `t` 原样保留 0
  assert_true(edge_export(batch).contains("\"c\":\"0\""))
}

test "t.c 是数字：回退 dfopt.c 并记 FieldLoss" {
  let text = edge_json(
    "{\"dd\":1700000000,\"uid\":\"1\",\"c\":\"数字色\",\"star\":0,\"t\":{\"c\":16711680,\"s\":\"m\",\"m\":\"l\",\"p\":\"t\",\"l\":\"n\"},\"v\":1,\"created\":\"1700000000.000\",\"name\":\"\",\"i\":\"1\",\"photo\":\"\",\"fcount\":0,\"roleType\":0,\"roleId\":0,\"userVip\":0,\"type\":0}",
  )
  let batch = edge_import(text)
  assert_eq(color_of(batch.records[0]), Some(4294967295U))
  assert_true(loss_paths(batch).any(p => p.has_suffix(".t.c")))
}

test "uid 是数字：保留为不透明 ID" {
  let text = edge_json(
    "{\"dd\":1700000000,\"uid\":12345,\"c\":\"数字 uid\",\"star\":0,\"t\":\"df\",\"v\":1,\"created\":\"1700000000.000\",\"name\":\"\",\"i\":\"1\",\"photo\":\"\",\"fcount\":0,\"roleType\":0,\"roleId\":0,\"userVip\":0,\"type\":0}",
  )
  let batch = edge_import(text)
  assert_eq(author_of(batch.records[0]), Some("12345"))
  // 原生导出保留数字形态
  assert_true(edge_export(batch).contains("\"uid\":12345"))
}

test "comments 不是数组：detect 通过但导入报 MalformedInput" {
  let text = "{\"status\":1,\"info\":{\"dfopt\":{\"c\":\"16777215\"},\"comments\":\"oops\"}}"
  assert_true(detect_text(text))
  match try_import(text) {
    Ok(_) => fail("非数组 comments 应当拒绝")
    Err(e) =>
      match e {
        @adapter_api.AdapterError::MalformedInput(_) => ()
        _ => fail("应当是 MalformedInput")
      }
  }
}

test "t.p/t.m/t.s/t.l 只进 style，不进位置/字号" {
  let text = edge_json(
    "{\"dd\":1700000000,\"uid\":\"1\",\"c\":\"位置掩码\",\"star\":0,\"t\":{\"c\":\"16711680\",\"s\":\"l\",\"m\":\"f\",\"p\":\"b\",\"l\":\"n\"},\"v\":1,\"created\":\"1700000000.000\",\"name\":\"\",\"i\":\"1\",\"photo\":\"\",\"fcount\":12,\"roleType\":0,\"roleId\":0,\"userVip\":0,\"type\":0}",
  )
  let batch = edge_import(text)
  let r = batch.records[0]
  assert_eq(placement_of_rec(r), Some(@v3.Placement::PLACEMENT_SCROLL_RTL))
  assert_eq(size_of(r), None)
  assert_eq(tags_of(r).length(), 0)
  assert_eq(batch.weight_signals.length(), 0)
  // style 镜像保留原始 p/m/s/l 与 vip
  let style = ext(batch.origins[0], @sem.SOHU_EXT_STYLE)
  assert_eq(style.get("p").unwrap().stringify(), "\"b\"")
  assert_eq(style.get("m").unwrap().stringify(), "\"f\"")
  assert_eq(style.get("s").unwrap().stringify(), "\"l\"")
  assert_eq(style.get("l").unwrap().stringify(), "\"n\"")
  // fcount 原值进 signals，不折算权重
  let signals = ext(batch.origins[0], @sem.SOHU_EXT_SIGNALS)
  assert_eq(signals.get("fcount").unwrap().stringify(), "12")
}

test "v 为 float 时保留 raw 原值（导出不改写成 0）" {
  let text = edge_json(
    "{\"dd\":1700000000,\"uid\":\"1\",\"c\":\"小数\",\"star\":0,\"t\":\"df\",\"v\":3.5,\"created\":\"1700000000.000\",\"name\":\"\",\"i\":\"1\",\"photo\":\"\",\"fcount\":0,\"roleType\":0,\"roleId\":0,\"userVip\":0,\"type\":0}",
  )
  let batch = edge_import(text)
  assert_eq(position_of(batch.records[0]), None)
  let out = edge_export(batch)
  assert_true(out.contains("\"v\":3.5"))
}

test "info-only 无 comments：0 记录，detect 通过" {
  let text = "{\"vid\":9,\"pct\":2,\"tt\":0,\"dfopt\":{\"c\":\"16777215\",\"s\":\"m\",\"m\":\"l\",\"p\":\"t\",\"l\":\"n\"}}"
  assert_true(detect_text(text))
  let batch = edge_import(text)
  assert_eq(batch.records.length(), 0)
}
