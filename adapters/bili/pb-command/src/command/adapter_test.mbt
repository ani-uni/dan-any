// bili command 弹幕适配器测试。

///|
/// 构造 DmWebViewReply 样本（#ATTENTION# + #UP#，含 BAS 专包 URL）
fn command_sample_bytes() -> Bytes raise {
  let cmd = fn(
      id : Int64,
      command : String,
      content : String,
      progress : Int,
      ctime : String,
      extra : String,
      id_str : String,
      attr : Int,
  ) -> @bilidm.CommandDm {
    {
      id,
      oid: 1176840,
      mid: 888465,
      command,
      content,
      progress,
      ctime,
      mtime: ctime,
      extra,
      id_str,
      type_: 0,
      auto_create: false,
      count_down: 0,
      attr,
    }
  }
  let view : @bilidm.DmWebViewReply = {
    state: 0,
    text: "",
    text_side: "",
    dm_sge: None,
    flag: None,
    special_dms: ["http://i0.hdslb.com/bfs/dm/09cdc8240413e26f174d9342bf6e41480c326873.bin"],
    check_box: false,
    count: 6000L,
    command_dms: [
      cmd(
        42087546390839299L,
        "#ATTENTION#",
        "关注弹幕",
        308600,
        "2026-11-28 09:54:15",
        "{\"duration\":5000,\"posX\":333.5,\"posY\":243.75,\"icon\":\"http://i0.hdslb.com/bfs/app/abc.png\",\"type\":2}",
        "42087546390839299",
        1, // 保护
      ),
      cmd(
        38469676112019463L,
        "#UP#",
        "这个视频没有恰饭！别紧张！",
        157818,
        "", // ctime 缺失 → 不伪造
        "{\"icon\":\"http://i1.hdslb.com/bfs/face/abc.jpg\"}",
        "38469676112019463",
        0,
      ),
    ],
    player_config: None,
    report_filter_content: [],
    expressions: [],
    post_panel: [],
    activity_meta: [],
    post_panel2: [],
    sub_views: [],
    qoe: None,
    mask_walls: [],
    dm_restrict: None,
    subtitle: None,
  }
  let buf : @buffer.Buffer = Buffer()
  view.write(buf)
  buf.to_bytes()
}

///|
test "command 导入：Native 内容 / ADVANCED+PROTECTED tags / 东八区 ctime" {
  let adapter : &@adapter_api.DanmakuAdapter = @command.BiliPbCommandAdapter::new()
  let idp : &@identity.RecordIdProvider = @identity.DeterministicRecordIdProvider::new(
    1764312000000L,
  )
  let bytes = command_sample_bytes()
  let batch = adapter.import_bytes(bytes, idp)
  assert_eq(batch.records.length(), 2)
  let d0 = batch.records[0].data.unwrap()
  // record id = idStr
  assert_eq(batch.records[0].id, "42087546390839299")
  // 时间与位置
  assert_eq(d0.time.unwrap().position_ms, 308600U)
  // ctime 东八区 → UTC（2026-11-28 09:54:15 +08:00 = 01:54:15 UTC）
  assert_eq(d0.send_time.unwrap().seconds, 1795830855L)
  assert_eq(d0.send_time.unwrap().nanos, 0)
  // author = 明文 mid
  assert_eq(d0.author.unwrap().id.unwrap(), { domain: "bili", id: "888465" })
  // tags：attr bit1(保护→PROTECTED) + ADVANCED
  let tags = d0.classification.unwrap().tags
  assert_true(tags.contains(@v3.Tag::TAG_ADVANCED))
  assert_true(tags.contains(@v3.Tag::TAG_PROTECTED))
  // Native 内容
  match d0.content.unwrap().body {
    @v3.DanmakuContent_Body::Native(text) =>
      assert_eq(@utf8.decode(text.clamped_view()), "关注弹幕")
    _ => assert_true(false)
  }
  // weight = 11（v2 command 投影）
  assert_eq(batch.weight_signals[0].value, 11U)
  // #UP# 无 ctime → send_time 缺失 + PARTIAL
  assert_true(batch.records[1].data.unwrap().send_time is None)
  assert_eq(
    batch.origins[1].fidelity.unwrap().semantic_fidelity,
    @v3.FIDELITY_PARTIAL,
  )
}

///|
test "command 导入：command 扩展（extra JSON 内嵌）/ view.meta / validate_record" {
  let adapter : &@adapter_api.DanmakuAdapter = @command.BiliPbCommandAdapter::new()
  let idp : &@identity.RecordIdProvider = @identity.DeterministicRecordIdProvider::new(
    1764312000000L,
  )
  let bytes = command_sample_bytes()
  let batch = adapter.import_bytes(bytes, idp)
  // bili.command 扩展：整条数据 JSON（extra 解析为对象内嵌）
  let cmd_ext = batch.origins[0].extensions
    .iter()
    .filter(e => e.payload_type == "bili.command")
    .collect()
  assert_eq(cmd_ext.length(), 1)
  let cmd_json = @utf8.decode(cmd_ext[0].data.clamped_view())
  assert_true(cmd_json.contains("\"command\":\"#ATTENTION#\""))
  assert_true(cmd_json.contains("\"duration\":5000"))
  // bili.view.meta：special_dms URL 保留
  let meta_ext = batch.origins[0].extensions
    .iter()
    .filter(e => e.payload_type == "bili.view.meta")
    .collect()
  assert_eq(meta_ext.length(), 1)
  let meta_json = @utf8.decode(meta_ext[0].data.clamped_view())
  assert_true(meta_json.contains("09cdc8240413e26f174d9342bf6e41480c326873.bin"))
  // 原始字节兜底
  assert_eq(batch.attachments[0].data, bytes)
  // validate_record 全绿
  for r in batch.records {
    assert_eq(@validation.validate_record(r).length(), 0)
  }
}

///|
test "command detect：识别 view 响应" {
  let adapter : &@adapter_api.DanmakuAdapter = @command.BiliPbCommandAdapter::new()
  assert_true(adapter.detect(command_sample_bytes()))
  assert_true(!adapter.detect(@utf8.encode("junk")))
}
