// 真实样本回归：完整 23 集抓取中的 11 条代表集已在 testdata.mbt，
// 这里补充"真实响应的桶重叠去重"与"跨集不串味"两条线上行为回归。

///|
/// 真实抓取里 times=0 请求返回 -4..55 共 60 桶、times=60 请求返回 56..115，
/// 中间 56..59 四个桶重叠 → 同一 uuid 出现两次，必须去重。
test "真实分片：60 秒步进的重叠桶按 uuid 去重" {
  let bucket = fn(t : Int, uid : Int, tm : Int) {
    "{\"times\":" +
    t.to_string() +
    ",\"barrageList\":[{\"uuid\":" +
    uid.to_string() +
    ",\"content\":\"x\",\"times\":" +
    tm.to_string() +
    ",\"colorList\":[\"#ffffff\"],\"barrageUuid\":1}]}"
  }
  // 请求 times=0 的窗口尾部（56..59）与请求 times=60 的窗口头部（56..59）重叠
  let text = "{\"msgType\":0,\"data\":[" +
    bucket(56, 101, 56) + "," + bucket(57, 102, 57) + "," +
    bucket(58, 103, 58) + "," + bucket(59, 104, 59) + "," +
    // 第二个请求重复返回这四个桶
    bucket(56, 101, 56) + "," + bucket(57, 102, 57) + "," +
    bucket(58, 103, 58) + "," + bucket(59, 104, 59) + "," +
    bucket(60, 105, 60) + "]}"
  let a = MaiduiduiJsonAdapter::new()
  let batch = @adapter_api.DanmakuAdapter::import_bytes(a, @utf8.encode(text), @identity.DeterministicRecordIdProvider::new(1700000000000L))
  assert_eq(5, batch.records.length())
}

///|
/// 不同分集（sactionUuid）的弹幕在导出时各自独立：注入的 media_id 决定 origin 身份，
/// 同 uuid 在不同集不会合并（官方 uuid 全局唯一，但跨集导入时 media 不同）。
test "跨集：media_id 不同则 origin id 不同" {
  let a1 = MaiduiduiJsonAdapter::with_media_id("ep1")
  let a2 = MaiduiduiJsonAdapter::with_media_id("ep2")
  let text = "{\"msgType\":0,\"data\":[{\"times\":1,\"barrageList\":[{\"uuid\":1,\"content\":\"x\",\"times\":1,\"colorList\":[\"#ffffff\"],\"barrageUuid\":1}]}]}"
  let p = @identity.DeterministicRecordIdProvider::new(1700000000000L)
  let b1 = @adapter_api.DanmakuAdapter::import_bytes(a1, @utf8.encode(text), p)
  let b2 = @adapter_api.DanmakuAdapter::import_bytes(a2, @utf8.encode(text), p)
  assert_true(b1.origins[0].id != b2.origins[0].id)
}
