// 红果短剧 JSON 适配器边界测试：畸形输入、载体、跨载体拒绝。

///|
fn import_str(text : String) -> @v3.ImportBatch raise {
  let a = HongguoJsonAdapter::new()
  @adapter_api.DanmakuAdapter::import_bytes(a, @utf8.encode(text), det())
}

///|
fn try_import_str(text : String) -> Result[@v3.ImportBatch, Error] {
  try {
    Ok(import_str(text))
  } catch {
    e => Err(e)
  }
}

test "detect：缺 data 容器 / 非 JSON / 空字节 → false" {
  let a = HongguoJsonAdapter::new()
  assert_false(@adapter_api.DanmakuAdapter::detect(a, @utf8.encode("{}")))
  assert_false(@adapter_api.DanmakuAdapter::detect(a, @utf8.encode("not json")))
  assert_false(@adapter_api.DanmakuAdapter::detect(a, Bytes::from_array([])))
  // Web 有 isSuccess 但 data.items 不是数组
  assert_false(@adapter_api.DanmakuAdapter::detect(a, @utf8.encode("{\"isSuccess\":true,\"data\":{\"items\":42}}")))
  // App 有 code 但不是 0
  assert_false(@adapter_api.DanmakuAdapter::detect(a, @utf8.encode("{\"code\":1,\"data\":{\"data_list\":[]}}")))
}

test "Web items 非数组 → MalformedInput" {
  match try_import_str("{\"isSuccess\":true,\"data\":{\"items\":{\"x\":1}}}") {
    Err(@adapter_api.AdapterError::UnsupportedFormat) => ()
    Err(@adapter_api.AdapterError::MalformedInput(_)) => ()
    other => fail("expect reject")
  }
}

test "Web 空文本弹幕跳过且记 skipped" {
  let batch = import_str("{\"isSuccess\":true,\"data\":{\"items\":[{\"offset_time\":\"1\",\"offset_time_ms\":\"1000\",\"id\":\"7710000000000000001\",\"content\":\"\"}],\"has_more\":false}}")
  assert_eq(batch.records.length(), 0)
  // 空窗口没有可承载 skipped 的 origin，原始字节仍在附件
  assert_eq(batch.attachments.length(), 1)
}

test "Web 时间不能用 Double 精度：19 位 id 与毫秒原文" {
  let batch = import_str("{\"isSuccess\":true,\"data\":{\"items\":[{\"offset_time_ms\":\"16777215\",\"id\":\"7710481261032604478\",\"content\":\"x\"}],\"has_more\":false}}")
  assert_eq(batch.records[0].id, "7710481261032604478")
  assert_eq(position_of_rec(batch.records[0]), Some(16777215U))
}

test "Web 秒兜底：无 offset_time_ms 时 offset_time×1000" {
  let batch = import_str("{\"isSuccess\":true,\"data\":{\"items\":[{\"offset_time\":\"2\",\"id\":\"7710000000000000001\",\"content\":\"秒兜底\"}],\"has_more\":false}}")
  assert_eq(position_of_rec(batch.records[0]), Some(2000U))
}

test "Web 超界秒不回绕" {
  let batch = import_str("{\"isSuccess\":true,\"data\":{\"items\":[{\"offset_time\":\"4294968\",\"id\":\"7710000000000000001\",\"content\":\"超界\"}],\"has_more\":false}}")
  assert_eq(position_of_rec(batch.records[0]), None)
}

test "App 非法 create_timestamp 记 FieldLoss，send_time 置空" {
  let batch = import_str("{\"code\":0,\"data\":{\"data_list\":[{\"comment\":{\"comment_id\":\"1\",\"common\":{\"content\":{\"text\":\"x\"}},\"expand\":{\"offset_time\":1000},\"create_timestamp\":1}}],\"common_list_info\":{\"has_more\":false}}}")
  assert_eq(batch.records.length(), 1)
  assert_true(send_ts_of(batch.records[0]) is None)
  assert_true(loss_paths(batch).contains("[0].create_timestamp"))
}

test "App 无位置字段：默认滚动且不记 FieldLoss" {
  let batch = import_str("{\"code\":0,\"data\":{\"data_list\":[{\"comment\":{\"comment_id\":\"1\",\"common\":{\"content\":{\"text\":\"x\"}},\"expand\":{\"offset_time\":1000}}}],\"common_list_info\":{\"has_more\":false}}}")
  assert_eq(placement_of_rec(batch.records[0]), Some(@v3.Placement::PLACEMENT_SCROLL_RTL))
  let paths = loss_paths(batch)
  for p in paths {
    assert_false(p.contains("danmaku_position_type"))
  }
}

test "App 非对象 data_list 元素：跳过并记 FieldLoss" {
  let batch = import_str("{\"code\":0,\"data\":{\"data_list\":[\"bad\",{\"comment\":{\"comment_id\":\"1\",\"common\":{\"content\":{\"text\":\"x\"}},\"expand\":{\"offset_time\":1000}}}],\"common_list_info\":{\"has_more\":false}}}")
  assert_eq(batch.records.length(), 1)
  assert_true(loss_paths(batch).contains("[0]"))
}

test "dan_any 非字符串 → MalformedInput" {
  match try_import_str("{\"isSuccess\":true,\"data\":{\"items\":[{\"offset_time_ms\":\"1000\",\"id\":\"1\",\"content\":\"x\",\"dan_any\":123}],\"has_more\":false}}") {
    Err(@adapter_api.AdapterError::MalformedInput(_)) => ()
    other => fail("expect MalformedInput")
  }
}

test "dan_any=lossy → LossyReimportRejected" {
  match try_import_str("{\"isSuccess\":true,\"data\":{\"items\":[{\"offset_time_ms\":\"1000\",\"id\":\"1\",\"content\":\"x\",\"dan_any\":\"lossy\"}],\"has_more\":false}}") {
    Err(@adapter_api.AdapterError::LossyReimportRejected(_)) => ()
    other => fail("expect LossyReimportRejected")
  }
}

test "doc 元数据只挂第一条 origin（不重复 N 份）" {
  let batch = import_str(real_web_response)
  var with_doc = 0
  for o in batch.origins {
    for e in o.extensions {
      if e.payload_type == @sem.HONGGUO_EXT_DOC {
        with_doc += 1
      }
    }
  }
  assert_eq(with_doc, 1)
}
