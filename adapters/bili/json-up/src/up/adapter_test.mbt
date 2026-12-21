// bili up（创作中心弹幕管理）适配器测试。

///|
/// 构造创作中心 dm/search JSON 响应样本（字段契约：v2 up.ts + issue #1347）
fn up_sample() -> String {
  let h = "{\"code\":0,\"message\":\"0\",\"ttl\":1,\"data\":{\"page\":{\"num\":1,\"size\":50,\"total\":1},\"result\":["
  let r0 = "{\"id\":123,\"id_str\":\"123\",\"type\":1,\"aid\":810872,\"bvid\":\"BV1Qx411N7Yc\",\"oid\":1176840,\"mid\":456,\"mid_hash\":\"aabbccdd\",\"pool\":1,\"attrs\":\"1,21\",\"progress\":65000,\"mode\":1,\"msg\":\"up 看到的弹幕\",\"state\":0,\"fontsize\":25,\"color\":\"ff7204\",\"ctime\":1672574400,\"uname\":\"某UP\",\"uface\":\"http://i0.hdslb.com/face.png\",\"title\":\"视频标题\",\"self_seen\":false,\"like_count\":5,\"user_like\":1,\"p_title\":\"分P标题\",\"cover\":\"http://i0.hdslb.com/cover.jpg\",\"is_charge\":false,\"is_charge_plus\":false,\"following\":false,\"extra_cps\":null}"
  let r1 = "{\"id\":456,\"id_str\":\"456\",\"type\":1,\"aid\":810872,\"bvid\":\"BV1Qx411N7Yc\",\"oid\":1176840,\"mid\":456,\"mid_hash\":\"aabbccdd\",\"pool\":0,\"attrs\":\"11,13,21\",\"progress\":1000,\"mode\":9,\"msg\":\"[0,0,\\\"1-1\\\",3,\\\"高级\\\"]\",\"state\":0,\"fontsize\":25,\"color\":\"zzz\",\"ctime\":1672574400,\"uname\":\"某UP\",\"uface\":\"\",\"title\":\"t\",\"self_seen\":true,\"like_count\":0,\"user_like\":0,\"p_title\":\"\",\"cover\":\"\",\"is_charge\":false,\"is_charge_plus\":false,\"following\":false,\"extra_cps\":null}"
  h + r0 + "," + r1 + "]}}"
}

///|
test "up 导入：字段映射 / attrs 位号 tags / hex 颜色 / 明文 mid" {
  let adapter : &@adapter_api.DanmakuAdapter = @up.BiliJsonUpAdapter::new()
  let idp : &@identity.RecordIdProvider = @identity.DeterministicRecordIdProvider::new(
    1764312000000L,
  )
  let bytes = @utf8.encode(up_sample())
  let batch = adapter.import_bytes(bytes, idp)
  assert_eq(batch.records.length(), 2)
  // 记录 0：attrs "1,21" → 保护 + bit20（无 tag）；pool 1 → SUBTITLE
  let d0 = batch.records[0].data.unwrap()
  assert_eq(batch.records[0].id, "123")
  assert_eq(d0.time.unwrap().position_ms, 65000U)
  let tags0 = d0.classification.unwrap().tags
  assert_eq(tags0, [@v3.Tag::TAG_SUBTITLE, @v3.Tag::TAG_PROTECTED])
  // 明文 mid 作者
  assert_eq(d0.author.unwrap().id.unwrap(), { domain: "bili", id: "456" })
  // hex 颜色 "ff7204" → 16740868
  assert_eq(d0.appearance.unwrap().font.unwrap().color_argb.unwrap(), 4294930948U)
  // ctime 秒级
  assert_eq(d0.send_time.unwrap().seconds, 1672574400L)
  // attrs 原始串保留
  let attr_ext = batch.origins[0].extensions
    .iter()
    .filter(e => e.payload_type == "bili.attr")
    .collect()
  assert_eq(attr_ext.length(), 1)
  assert_true(@utf8.decode(attr_ext[0].data.clamped_view()).contains("\"1,21\""))
  // 整行 JSON 进 bili.up 扩展（like_count 等全部保留）
  let up_ext = batch.origins[0].extensions
    .iter()
    .filter(e => e.payload_type == "bili.up")
    .collect()
  assert_eq(up_ext.length(), 1)
  let row = @utf8.decode(up_ext[0].data.clamped_view())
  assert_true(row.contains("\"like_count\":5"))
  assert_true(row.contains("\"user_like\":1"))
  assert_true(row.contains("\"uname\":\"某UP\""))
  // v2 无换算公式 → 无 weight 信号
  assert_eq(batch.weight_signals.length(), 0)
  // source_media = oid
  assert_eq(@json_ext.origin_source_media(batch.origin_metas, batch.origins[0]).unwrap().media_id, "1176840")
}

///|
test "up 导入：mode 9 高级弹幕 / 非法颜色回退 / UP 弹幕位无 tag" {
  let adapter : &@adapter_api.DanmakuAdapter = @up.BiliJsonUpAdapter::new()
  let idp : &@identity.RecordIdProvider = @identity.DeterministicRecordIdProvider::new(
    1764312000000L,
  )
  let batch = adapter.import_bytes(@utf8.encode(up_sample()), idp)
  // 记录 1：mode 9 → Native + TAG_ADVANCED
  let d1 = batch.records[1].data.unwrap()
  match d1.content.unwrap().body {
    @v3.DanmakuContent_Body::Native(text) =>
      assert_true(@utf8.decode(text.clamped_view()).contains("高级"))
    _ => assert_true(false)
  }
  assert_true(d1.classification.unwrap().tags.contains(@v3.Tag::TAG_ADVANCED))
  // attrs "11,13,21" → UP 弹幕位（bit10/12）不产 tag；仅 bit20（无 tag）
  let tags1 = d1.classification.unwrap().tags
  assert_eq(tags1, [@v3.Tag::TAG_ADVANCED]) // 仅 mode9 的 ADVANCED
  // 非法颜色 "zzz" → 回退白 + PARTIAL
  assert_eq(d1.appearance.unwrap().font.unwrap().color_argb.unwrap(), 4294967295U)
  assert_eq(
    @json_ext.origin_fidelity(batch.origin_metas, batch.origins[1]).unwrap().semantic_fidelity,
    @v3.FIDELITY_PARTIAL,
  )
  // 全部记录 validate_record 0 issues
  for r in batch.records {
    assert_eq(@validation.validate_record(r).length(), 0)
  }
}

///|
test "up 导入：API code 非 0 显式报错" {
  let adapter : &@adapter_api.DanmakuAdapter = @up.BiliJsonUpAdapter::new()
  let idp : &@identity.RecordIdProvider = @identity.DeterministicRecordIdProvider::new(
    1764312000000L,
  )
  let bad = @utf8.encode("{\"code\":-101,\"message\":\"账号未登录\",\"ttl\":1}")
  let msg = Ref("")
  let raised = Ref(false)
  let r : Result[Unit, Error] = try {
    ignore(adapter.import_bytes(bad, idp))
    Ok(())
  } catch {
    e => {
      raised.val = true
      match e {
        @adapter_api.AdapterError::MalformedInput(m) => msg.val = m
        _ => ()
      }
      Ok(())
    }
  }
  let _ = r
  assert_true(raised.val)
  assert_true(msg.val.contains("-101"))
}

///|
test "up detect：JSON data 对象识别" {
  let adapter : &@adapter_api.DanmakuAdapter = @up.BiliJsonUpAdapter::new()
  assert_true(adapter.detect(@utf8.encode(up_sample())))
  assert_true(!adapter.detect(@utf8.encode("[1,2,3]")))
  assert_true(!adapter.detect(@utf8.encode("not json")))
}
