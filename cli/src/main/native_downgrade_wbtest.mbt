// native-downgrade 插件端到端集成测试：覆盖多平台导入 → 降级（TEXT/RICH_TEXT、DROP/RAW_TEXT）→ 校验 → 通用格式导出。

///|
fn encode_bundle(b : @v3.DanmakuBundle) -> Bytes raise {
  let buf : @buffer.Buffer = Buffer()
  b.write(buf)
  buf.to_bytes()
}

///|
fn encode_downgrade_cfg(c : @v3.NativeDowngradeConfig) -> Bytes raise {
  let buf : @buffer.Buffer = Buffer()
  c.write(buf)
  buf.to_bytes()
}

///|
test "bili-xml 导入 mode 7/8/9 → native-downgrade(TEXT/RICH_TEXT, DROP/RAW_TEXT) → 通用格式导出" {
  let xml =
    #|<i><chatid>42</chatid>
    #|<d p="2.500,1,25,16777215,1700000000,0,u1,101">普通滚动弹幕</d>
    #|<d p="5.000,7,25,16777215,1700000001,2,u2,102">[0.05,0.1,"0.8-0",4.07,"我们从陌生到相爱",0,0,0.05,0.1,0,0,1,"宋体",0]</d>
    #|<d p="8.000,7,25,16777215,1700000002,2,u3,103">{"role":"年轻韩立","voice":"配音"}</d>
    #|<d p="10.000,8,25,16777215,1700000003,2,u4,104">trace("bye");</d>
    #|<d p="12.000,9,25,16777215,1700000004,2,u5,105">def text t1 {
    #|  content = "原文第一句"
    #|  fontSize = 20
    #|  color = 0xff6600
    #|  alpha = 0.75
    #|  bold = 1
    #|}
    #|def text t2 {
    #|  content = "译文第二句"
    #|}</d>
    #|</i>
  let reg = make_registry()
  let adapter = reg.get("dan_any.adapter.bili-xml").unwrap()
  let idp : &@identity.RecordIdProvider = @identity.DeterministicRecordIdProvider::new(
    1700000000000L,
  )
  let imported = adapter.import_bytes(@utf8.encode(xml), idp)
  assert_eq(imported.records.length(), 5)

  // 1) 默认配置：TEXT + DROP
  let resp_drop = run_plugin({
    plugin_id: @native_downgrade.NATIVE_DOWNGRADE_PLUGIN_ID,
    method_: "apply",
    payload: encode_bundle(imported),
    config: Bytes::make(0, b'\x00'),
    created_at_ms: 0UL,
    env_entries: [],
  })
  assert_eq(resp_drop.status, @v3.PluginStatus::PLUGIN_STATUS_OK)
  let b_drop = @v3.DanmakuBundle::read(
    @lib.BytesReader::from_bytes(resp_drop.output_bundle),
  )
  let r_drop = @v3.NativeDowngradeReport::read(
    @lib.BytesReader::from_bytes(resp_drop.report),
  )
  assert_eq(r_drop.native_count, 4U)
  assert_eq(r_drop.downgraded_count, 2U)
  assert_eq(r_drop.dropped_count, 2U)
  assert_eq(b_drop.records.length(), 3)
  assert_eq(
    b_drop.records[0].data.unwrap().content.unwrap().body,
    @v3.DanmakuContent_Body::Text("普通滚动弹幕"),
  )
  assert_eq(
    b_drop.records[1].data.unwrap().content.unwrap().body,
    @v3.DanmakuContent_Body::Text("我们从陌生到相爱"),
  )
  assert_eq(
    b_drop.records[2].data.unwrap().content.unwrap().body,
    @v3.DanmakuContent_Body::Text("原文第一句\n译文第二句"),
  )
  for rec in b_drop.records {
    assert_eq(@validation.validate_record(rec).length(), 0)
  }

  // 2) RICH_TEXT + RAW_TEXT
  let cfg_rich : @v3.NativeDowngradeConfig = {
    target: @v3.NativeDowngradeTarget::NATIVE_DOWNGRADE_TARGET_RICH_TEXT,
    on_unparseable: @v3.NativeDowngradeUnparseable::NATIVE_DOWNGRADE_UNPARSEABLE_RAW_TEXT,
    apply_platforms: [],
  }
  let resp_rich = run_plugin({
    plugin_id: @native_downgrade.NATIVE_DOWNGRADE_PLUGIN_ID,
    method_: "apply",
    payload: encode_bundle(imported),
    config: encode_downgrade_cfg(cfg_rich),
    created_at_ms: 0UL,
    env_entries: [],
  })
  assert_eq(resp_rich.status, @v3.PluginStatus::PLUGIN_STATUS_OK)
  let b_rich = @v3.DanmakuBundle::read(
    @lib.BytesReader::from_bytes(resp_rich.output_bundle),
  )
  let r_rich = @v3.NativeDowngradeReport::read(
    @lib.BytesReader::from_bytes(resp_rich.report),
  )
  assert_eq(r_rich.downgraded_count, 2U)
  assert_eq(r_rich.raw_text_count, 2U)
  assert_eq(r_rich.dropped_count, 0U)
  assert_eq(b_rich.records.length(), 5)
  // mode 7 alpha "0.8-0" → opacity 80
  let d_mode7 = b_rich.records[1].data.unwrap()
  assert_eq(d_mode7.appearance.unwrap().font.unwrap().opacity, Some(80U))
  // mode 9 BAS → size_px 20, color 0xFFFF6600, opacity 75, bold true
  let d_bas = b_rich.records[4].data.unwrap()
  let bas_font = d_bas.appearance.unwrap().font.unwrap()
  assert_eq(bas_font.size_px, Some(20U))
  assert_eq(bas_font.color_argb, Some(0xFFFF6600U))
  assert_eq(bas_font.opacity, Some(75U))
  assert_eq(bas_font.bold, Some(true))
  for rec in b_rich.records {
    assert_eq(@validation.validate_record(rec).length(), 0)
  }

  // 3) 降级后的 RICH_TEXT 批次导出到通用格式：ASS / danuni-v2-json / bili-xml / generic-delimited
  let ass_bytes = reg.get_transformer("dan_any.transformer.generic-ass").unwrap().export_bytes(b_rich)
  let ass_text = @utf8.decode(ass_bytes.clamped_view())
  assert_true(ass_text.contains("我们从陌生到相爱"))
  assert_true(ass_text.contains("原文第一句"))
  assert_true(!ass_text.contains("[高级弹幕]"))

  let v2_bytes = reg.get_transformer("dan_any.transformer.danuni-v2-json").unwrap().export_bytes(b_rich)
  let v2_text = @utf8.decode(v2_bytes.clamped_view())
  assert_true(v2_text.contains("我们从陌生到相爱"))
  assert_true(v2_text.contains("原文第一句"))
  assert_true(v2_text.contains("年轻韩立"))

  let xml_out = reg.get_transformer("dan_any.transformer.bili-xml").unwrap().export_bytes(b_drop)
  let xml_out_text = @utf8.decode(xml_out.clamped_view())
  assert_true(xml_out_text.contains("我们从陌生到相爱"))
  // 已降级的 mode 7 导出回 bili-xml 应为普通滚动 mode=1、pool=0，而非 mode=7/pool=2
  assert_true(xml_out_text.contains(",1,25,16777215,1700000001,0,u2,102,0\">我们从陌生到相爱</d>"))

  let delim_bytes = reg.get_transformer("dan_any.transformer.generic-delimited").unwrap().export_bytes(b_rich)
  let delim_text = @utf8.decode(delim_bytes.clamped_view())
  assert_true(delim_text.contains("我们从陌生到相爱"))
}

///|
test "artplayer-json style 高级弹幕 → RICH_TEXT 提取样式字段并导出 ASS" {
  let json =
    #|{"danmuku":[{"text":"样式弹幕","time":3.5,"mode":0,"color":"#FFFFFF","style":{"fontSize":"32px","color":"#00CCFF","fontWeight":"bold","opacity":0.6}}]}
  let reg = make_registry()
  let adapter = reg.get("dan_any.adapter.artplayer-json").unwrap()
  let idp : &@identity.RecordIdProvider = @identity.DeterministicRecordIdProvider::new(
    1700000000000L,
  )
  let imported = adapter.import_bytes(@utf8.encode(json), idp)
  let cfg : @v3.NativeDowngradeConfig = {
    target: @v3.NativeDowngradeTarget::NATIVE_DOWNGRADE_TARGET_RICH_TEXT,
    on_unparseable: @v3.NativeDowngradeUnparseable::NATIVE_DOWNGRADE_UNPARSEABLE_DROP,
    apply_platforms: [],
  }
  let out = @native_downgrade.downgrade_batch_with_registry(imported, cfg, reg)
  assert_eq(out.report.downgraded_count, 1U)
  let d = out.batch.records[0].data.unwrap()
  let font = d.appearance.unwrap().font.unwrap()
  assert_eq(font.size_px, Some(32U))
  assert_eq(font.color_argb, Some(0xFF00CCFFU))
  assert_eq(font.bold, Some(true))
  assert_eq(font.opacity, Some(60U))
  assert_eq(@validation.validate_record(out.batch.records[0]).length(), 0)

  // 降级后导出回 artplayer-json 再重导入：不再回放 style/border 变回 Native
  let reexported = reg.get_transformer("dan_any.transformer.artplayer-json").unwrap().export_bytes(out.batch)
  let reimported = adapter.import_bytes(reexported, idp)
  assert_eq(reimported.records.length(), 1)
  assert_eq(
    reimported.records[0].data.unwrap().content.unwrap().body,
    @v3.DanmakuContent_Body::Text("样式弹幕"),
  )
  assert_eq(@validation.validate_record(reimported.records[0]).length(), 0)
}

///|
test "danuni-v2-json 与 v2-pb 降级 → 导出 → 重导入：剥离高级 extra 不再回退为 mode 4 Native" {
  let v2_json =
    #|[{"SOID":"1@danuni","DMID":"d1","progress":3000,"mode":4,"fontsize":25,"color":16777215,"senderID":"u1@danuni","content":"高级文案","ctime":"2026-01-01T00:00:00.000Z","weight":0,"pool":2,"attr":[],"platform":"danuni","extra":{"artplayer":{"border":true},"bili":{"adv":{"x":1},"dmid":"99"},"custom":1}}]
  let reg = make_registry()
  let idp : &@identity.RecordIdProvider = @identity.DeterministicRecordIdProvider::new(
    1700000000000L,
  )
  let v2_json_adapter = reg.get("dan_any.adapter.danuni-v2-json").unwrap()
  let v2_json_tr = reg.get_transformer("dan_any.transformer.danuni-v2-json").unwrap()
  let v2_pb_adapter = reg.get("dan_any.adapter.danuni-v2-pb").unwrap()
  let v2_pb_tr = reg.get_transformer("dan_any.transformer.danuni-v2-pb").unwrap()

  let imported = v2_json_adapter.import_bytes(@utf8.encode(v2_json), idp)
  let out = @native_downgrade.downgrade_batch_with_registry(
    imported,
    Default::default(),
    reg,
  )
  assert_eq(out.report.downgraded_count, 1U)

  // v2-json 导出 → 重导入
  let json_bytes = v2_json_tr.export_bytes(out.batch)
  let json_text = @utf8.decode(json_bytes.clamped_view())
  assert_true(!json_text.contains("\"artplayer\""))
  assert_true(!json_text.contains("\"adv\""))
  assert_true(json_text.contains("\"custom\""))
  let reimported_json = v2_json_adapter.import_bytes(json_bytes, idp)
  assert_eq(
    reimported_json.records[0].data.unwrap().content.unwrap().body,
    @v3.DanmakuContent_Body::Text("高级文案"),
  )
  assert_eq(@validation.validate_record(reimported_json.records[0]).length(), 0)

  // v2-pb 导出 → 重导入
  let pb_bytes = v2_pb_tr.export_bytes(out.batch)
  let reimported_pb = v2_pb_adapter.import_bytes(pb_bytes, idp)
  assert_eq(
    reimported_pb.records[0].data.unwrap().content.unwrap().body,
    @v3.DanmakuContent_Body::Text("高级文案"),
  )
  assert_eq(@validation.validate_record(reimported_pb.records[0]).length(), 0)
}

///|
test "依赖注入按需选择子集：只注册 bili 时不处理 artplayer" {
  let json =
    #|{"danmuku":[{"text":"样式弹幕","time":3.5,"mode":0,"border":true}]}
  let full_reg = make_registry()
  let imported = full_reg
    .get("dan_any.adapter.artplayer-json")
    .unwrap()
    .import_bytes(
      @utf8.encode(json),
      @identity.DeterministicRecordIdProvider::new(1700000000000L),
    )
  let partial_reg = @adapter_api.Registry::new()
  partial_reg.register_native_downgrade(
    "bili",
    @all.native_downgrade_lookup("bili").unwrap(),
  )
  let out = @native_downgrade.downgrade_batch_with_registry(
    imported,
    Default::default(),
    partial_reg,
  )
  assert_eq(out.report.unsupported_count, 1U)
  assert_eq(out.report.downgraded_count, 0U)
  match out.batch.records[0].data.unwrap().content.unwrap().body {
    @v3.DanmakuContent_Body::Native(_) => assert_true(true)
    _ => fail("expected native record to remain untouched when platform not injected")
  }
}
