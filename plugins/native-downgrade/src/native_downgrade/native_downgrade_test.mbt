///|
fn mk_native_record(
  id : String,
  payload : Bytes,
  placement : @v3.Placement,
  extra_tags : Array[@v3.Tag],
) -> @v3.DanmakuRecord {
  let tags : Array[@v3.Tag] = [@v3.Tag::TAG_ADVANCED]
  for t in extra_tags {
    tags.push(t)
  }
  let data : @v3.Danmaku = {
    time: Some({ position_ms: 5000U, duration_ms: None }),
    author: Some({ id: Some({ domain: "bili", id: "u1" }) }),
    classification: Some({ tags, }),
    appearance: Some({
      placement,
      font: Some({
        size_px: Some(25U),
        color_argb: Some(0xFFFFFFFFU),
        opacity: None,
        bold: None,
        gradient: None,
      }),
    }),
    content: Some({ body: @v3.DanmakuContent_Body::Native(payload) }),
    send_time: None,
  }
  { id, data: Some(data), content_digest: Some(@digest.semantic_digest(data)) }
}

///|
fn mk_text_record(id : String, text : String) -> @v3.DanmakuRecord {
  let data : @v3.Danmaku = {
    time: Some({ position_ms: 1000U, duration_ms: None }),
    author: None,
    classification: Some({ tags: [] }),
    appearance: Some({ placement: @v3.PLACEMENT_SCROLL_RTL, font: None }),
    content: Some({ body: @v3.DanmakuContent_Body::Text(text) }),
    send_time: None,
  }
  { id, data: Some(data), content_digest: Some(@digest.semantic_digest(data)) }
}

///|
fn mk_meta(platform : String) -> @v3.OriginMeta {
  {
    platform,
    format: "\{platform}.test",
    source_media: None,
    adapter_id: "",
    adapter_version: "",
    default_fidelity: None,
    extensions: [],
  }
}

///|
fn mk_origin(
  id : String,
  meta_index : UInt,
  exts : Array[@v3.ExtensionPayload],
) -> @v3.OriginRecord {
  {
    ..Default::default(),
    id,
    meta_index,
    extensions: exts,
  }
}

///|
fn mk_link(record_id : String, origin_id : String) -> @v3.OriginLink {
  {
    record_id,
    origins: [{ origin_id, locator: None, raw: None }],
  }
}

///|
fn mock_bili_downgrade(
  input : @adapter_api.NativeDowngradeInput,
) -> @adapter_api.NativeDowngradeResult? {
  let s : String = try @utf8.decode(input.payload.clamped_view()) catch {
    _ => return None
  }
  if s == "OK_MULTI" {
    Some({
      blocks: [
        {
          text: "第一行",
          size_px: Some(30U),
          color_argb: Some(0xFFFF0000U),
          opacity: Some(80U),
          bold: Some(true),
        },
        {
          text: "第二行",
          size_px: None,
          color_argb: None,
          opacity: None,
          bold: None,
        },
      ],
    })
  } else if s == "OK_SINGLE" {
    Some({
      blocks: [
        {
          text: "单行高级",
          size_px: None,
          color_argb: None,
          opacity: Some(50U),
          bold: None,
        },
      ],
    })
  } else {
    None
  }
}

///|
test "TEXT 目标 + 默认 DROP：正常降级、保留 TAG_ADVANCED + TAG_DOWNGRADED、丢弃无法解析并清理引用" {
  let r_plain = mk_text_record("r0", "普通弹幕")
  let r_ok = mk_native_record(
    "r1",
    @utf8.encode("OK_MULTI"),
    @v3.PLACEMENT_UNSPECIFIED,
    [@v3.Tag::TAG_PROTECTED],
  )
  let r_bad = mk_native_record(
    "r2",
    @utf8.encode("{\"role\":\"韩立\"}"),
    @v3.PLACEMENT_UNSPECIFIED,
    [],
  )
  let batch : @v3.DanmakuBundle = {
    ..Default::default(),
    records: [r_plain, r_ok, r_bad],
    origin_metas: [mk_meta("bili")],
    origins: [
      mk_origin("o0", 0U, []),
      mk_origin("o1", 0U, []),
      mk_origin("o2", 0U, []),
    ],
    origin_links: [
      mk_link("r0", "o0"),
      mk_link("r1", "o1"),
      mk_link("r2", "o2"),
    ],
    weight_signals: [
      {
        target_record_id: "r1",
        value: 0.8,
        algorithm_id: "test",
        algorithm_version: "1",
        computed_at_ms: None,
      },
      {
        target_record_id: "r2",
        value: 0.9,
        algorithm_id: "test",
        algorithm_version: "1",
        computed_at_ms: None,
      },
    ],
    relations: [
      {
        ..Default::default(),
        source_id: "r1",
        target_id: "r2",
        kind: @v3.RelationKind::RELATION_INTERACTIVE,
      },
    ],
  }
  let reg = @adapter_api.Registry::new()
  reg.register_native_downgrade("bili", mock_bili_downgrade)

  let out = downgrade_batch_with_registry(batch, Default::default(), reg)
  assert_eq(out.report.native_count, 2U)
  assert_eq(out.report.downgraded_count, 1U)
  assert_eq(out.report.dropped_count, 1U)
  assert_eq(out.report.raw_text_count, 0U)
  assert_eq(out.batch.records.length(), 2)
  assert_eq(out.batch.origins.length(), 2)
  assert_eq(out.batch.origin_links.length(), 2)
  assert_eq(out.batch.weight_signals.length(), 1)
  assert_eq(out.batch.weight_signals[0].target_record_id, "r1")
  assert_eq(out.batch.relations.length(), 0)

  let d1 = out.batch.records[1].data.unwrap()
  assert_eq(d1.appearance.unwrap().placement, @v3.PLACEMENT_SCROLL_RTL)
  // TEXT 目标不覆盖原有 font
  assert_eq(d1.appearance.unwrap().font.unwrap().size_px, Some(25U))
  assert_eq(
    d1.content.unwrap().body,
    @v3.DanmakuContent_Body::Text("第一行\n第二行"),
  )
  let tags = d1.classification.unwrap().tags
  assert_true(tags.contains(@v3.Tag::TAG_ADVANCED))
  assert_true(tags.contains(@v3.Tag::TAG_DOWNGRADED))
  assert_true(tags.contains(@v3.Tag::TAG_PROTECTED))
  assert_eq(
    out.batch.records[1].content_digest,
    Some(@digest.semantic_digest(d1)),
  )
  for r in out.batch.records {
    assert_eq(@validation.validate_record(r).length(), 0)
  }
}

///|
test "RICH_TEXT 目标：生成 RichText 块序列并合并提取出的字号/颜色/透明度/粗体" {
  let r_ok = mk_native_record(
    "r1",
    @utf8.encode("OK_MULTI"),
    @v3.PLACEMENT_UNSPECIFIED,
    [],
  )
  let batch : @v3.DanmakuBundle = {
    ..Default::default(),
    records: [r_ok],
    origins: [mk_origin("o1", 0U, [])],
    origin_metas: [mk_meta("bili")],
    origin_links: [mk_link("r1", "o1")],
  }
  let cfg : @v3.NativeDowngradeConfig = {
    target: @v3.NativeDowngradeTarget::NATIVE_DOWNGRADE_TARGET_RICH_TEXT,
    on_unparseable: @v3.NativeDowngradeUnparseable::NATIVE_DOWNGRADE_UNPARSEABLE_DROP,
    apply_platforms: [],
  }
  let out = downgrade_batch(batch, cfg, fn(p) {
    if p == "bili" { Some(mock_bili_downgrade) } else { None }
  })
  let rec = out.batch.records[0]
  assert_eq(@validation.validate_record(rec).length(), 0)
  let d = rec.data.unwrap()
  assert_eq(d.appearance.unwrap().placement, @v3.PLACEMENT_SCROLL_RTL)
  let font = d.appearance.unwrap().font.unwrap()
  assert_eq(font.size_px, Some(30U))
  assert_eq(font.color_argb, Some(0xFFFF0000U))
  assert_eq(font.opacity, Some(80U))
  assert_eq(font.bold, Some(true))
  match d.content.unwrap().body {
    @v3.DanmakuContent_Body::RichText(rt) => {
      assert_eq(rt.blocks.length(), 3)
      assert_eq(rt.blocks[0].block, @v3.RichTextBlock_Block::Text("第一行"))
      assert_eq(rt.blocks[1].block, @v3.RichTextBlock_Block::Text("\n"))
      assert_eq(rt.blocks[2].block, @v3.RichTextBlock_Block::Text("第二行"))
    }
    _ => assert_true(false)
  }
}

///|
test "RAW_TEXT 处置：可打印 UTF-8 原始载荷视为文本，二进制与控制字符仍丢弃" {
  let r_json = mk_native_record(
    "r1",
    @utf8.encode("{\"role\":\"年轻韩立\",\"voice\":\"配音\"}"),
    @v3.PLACEMENT_UNSPECIFIED,
    [],
  )
  let r_bin = mk_native_record(
    "r2",
    Bytes::from_array([0x00, 0x01, 0xFF, 0xFE]),
    @v3.PLACEMENT_UNSPECIFIED,
    [],
  )
  let r_ctrl = mk_native_record(
    "r3",
    @utf8.encode("abc\u{0007}def"),
    @v3.PLACEMENT_UNSPECIFIED,
    [],
  )
  let r_c1 = mk_native_record(
    "r4",
    @utf8.encode("abc\u{0085}def"),
    @v3.PLACEMENT_UNSPECIFIED,
    [],
  )
  let batch : @v3.DanmakuBundle = {
    ..Default::default(),
    records: [r_json, r_bin, r_ctrl, r_c1],
    origin_metas: [mk_meta("bili")],
    origins: [
      mk_origin("o1", 0U, []),
      mk_origin("o2", 0U, []),
      mk_origin("o3", 0U, []),
      mk_origin("o4", 0U, []),
    ],
    origin_links: [
      mk_link("r1", "o1"),
      mk_link("r2", "o2"),
      mk_link("r3", "o3"),
      mk_link("r4", "o4"),
    ],
  }
  let cfg : @v3.NativeDowngradeConfig = {
    target: @v3.NativeDowngradeTarget::NATIVE_DOWNGRADE_TARGET_TEXT,
    on_unparseable: @v3.NativeDowngradeUnparseable::NATIVE_DOWNGRADE_UNPARSEABLE_RAW_TEXT,
    apply_platforms: [],
  }
  let out = downgrade_batch(batch, cfg, fn(p) {
    if p == "bili" { Some(mock_bili_downgrade) } else { None }
  })
  assert_eq(out.report.raw_text_count, 1U)
  assert_eq(out.report.dropped_count, 3U)
  assert_eq(out.batch.records.length(), 1)
  assert_eq(out.batch.origins.length(), 1)
  assert_eq(
    out.batch.records[0].data.unwrap().content.unwrap().body,
    @v3.DanmakuContent_Body::Text("{\"role\":\"年轻韩立\",\"voice\":\"配音\"}"),
  )
  assert_eq(@validation.validate_record(out.batch.records[0]).length(), 0)
}

///|
test "apply_platforms 过滤与 UNSUPPORTED 保留" {
  let r_bili = mk_native_record(
    "r1",
    @utf8.encode("OK_SINGLE"),
    @v3.PLACEMENT_UNSPECIFIED,
    [],
  )
  let r_other = mk_native_record(
    "r2",
    @utf8.encode("hello"),
    @v3.PLACEMENT_TOP,
    [],
  )
  let batch : @v3.DanmakuBundle = {
    ..Default::default(),
    records: [r_bili, r_other],
    origins: [mk_origin("o1", 0U, []), mk_origin("o2", 1U, [])],
    origin_metas: [mk_meta("bili"), mk_meta("iqiyi")],
    origin_links: [mk_link("r1", "o1"), mk_link("r2", "o2")],
  }
  let cfg : @v3.NativeDowngradeConfig = {
    target: @v3.NativeDowngradeTarget::NATIVE_DOWNGRADE_TARGET_TEXT,
    on_unparseable: @v3.NativeDowngradeUnparseable::NATIVE_DOWNGRADE_UNPARSEABLE_DROP,
    apply_platforms: ["iqiyi"],
  }
  // iqiyi 未注入降级函数 → UNSUPPORTED；bili 不在 apply_platforms → KEPT
  let out = downgrade_batch(batch, cfg, fn(p) {
    if p == "bili" { Some(mock_bili_downgrade) } else { None }
  })
  assert_eq(out.report.kept_count, 1U)
  assert_eq(out.report.unsupported_count, 1U)
  assert_eq(out.report.downgraded_count, 0U)
  assert_eq(out.batch.records.length(), 2)
}

///|
test "跨模块批量二进制回调注入 + run_plugin envelope" {
  clear_downgrades()
  register_downgrade_bytes("bili", fn(req_bytes) {
    @adapter_api.call_downgrade_batch_bytes(mock_bili_downgrade, req_bytes)
  })
  assert_true(registered_platforms().contains("bili"))
  let batch : @v3.DanmakuBundle = {
    ..Default::default(),
    records: [
      mk_native_record(
        "r1",
        @utf8.encode("OK_SINGLE"),
        @v3.PLACEMENT_UNSPECIFIED,
        [],
      ),
    ],
    origins: [mk_origin("o1", 0U, [])],
    origin_metas: [mk_meta("bili")],
    origin_links: [mk_link("r1", "o1")],
  }
  let buf : @buffer.Buffer = Buffer()
  batch.write(buf)
  let resp = run_plugin({
    plugin_id: NATIVE_DOWNGRADE_PLUGIN_ID,
    method_: "apply",
    payload: buf.to_bytes(),
    config: Bytes::make(0, b'\x00'),
    created_at_ms: 0UL,
    env_entries: [],
  })
  assert_eq(resp.status, @v3.PluginStatus::PLUGIN_STATUS_OK)
  let out_batch = @v3.DanmakuBundle::read(
    @lib.BytesReader::from_bytes(resp.output_bundle),
  )
  let report = @v3.NativeDowngradeReport::read(
    @lib.BytesReader::from_bytes(resp.report),
  )
  assert_eq(report.downgraded_count, 1U)
  assert_eq(
    out_batch.records[0].data.unwrap().content.unwrap().body,
    @v3.DanmakuContent_Body::Text("单行高级"),
  )
  clear_downgrades()
}

///|
fn nd_to_bytes(b : @v3.DanmakuBundle) -> Bytes {
  let buf : @buffer.Buffer = Buffer()
  ignore(try { b.write(buf); Ok(()) } catch { e => Err(e) })
  buf.to_bytes()
}

///|
test "批量回调每平台仅调用一次、保序、多来源回退与短响应/空白块降级边界" {
  let r_plain = mk_text_record("r_plain", "keep")
  let r_none : @v3.DanmakuRecord = { id: "r_none", data: None, content_digest: None }
  let r_b1 = mk_native_record("r_b1", @utf8.encode("B1"), @v3.PLACEMENT_TOP, [])
  let r_multi = mk_native_record("r_multi", @utf8.encode("M1"), @v3.PLACEMENT_BOTTOM, [])
  let r_b2 = mk_native_record("r_b2", @utf8.encode("B2"), @v3.PLACEMENT_TOP, [])
  let r_ws = mk_native_record("r_ws", @utf8.encode("WS"), @v3.PLACEMENT_TOP, [])
  let ext_iqiyi : @v3.ExtensionPayload = { payload_type: "iqiyi.extra", data: @utf8.encode("ok") }
  let ext_other : @v3.ExtensionPayload = { payload_type: "other.extra", data: @utf8.encode("no") }
  let batch : @v3.DanmakuBundle = {
    ..Default::default(),
    records: [r_plain, r_b1, r_none, r_multi, r_b2, r_ws],
    origin_metas: [mk_meta("bili"), mk_meta("unknown"), mk_meta("iqiyi")],
    origins: [
      mk_origin("ob1", 0U, []),
      mk_origin("ou", 1U, [ext_other]),
      mk_origin("oi", 2U, [ext_iqiyi]),
      mk_origin("ob2", 0U, []),
      mk_origin("ows", 0U, []),
    ],
    origin_links: [
      mk_link("r_b1", "ob1"),
      {
        record_id: "r_multi",
        origins: [
          { origin_id: "ou", locator: None, raw: None },
          { origin_id: "oi", locator: None, raw: None },
        ],
      },
      mk_link("r_b2", "ob2"),
      mk_link("r_ws", "ows"),
    ],
  }
  let snapshot = nd_to_bytes(batch)
  let bili_calls = Ref(0)
  let bili_batch_len = Ref(0)
  let iqiyi_calls = Ref(0)
  let iqiyi_batch_len = Ref(0)
  let iqiyi_ext_types : Array[String] = []
  let out = downgrade_batch_grouped(batch, Default::default(), fn(p) {
    if p == "bili" {
      Some(fn(inputs) {
        bili_calls.val += 1
        bili_batch_len.val = inputs.length()
        [
          Some({ blocks: [{ text: "b1_ok", size_px: None, color_argb: None, opacity: None, bold: None }] }),
          Some({ blocks: [{ text: "   \t\n ", size_px: None, color_argb: None, opacity: None, bold: None }] }),
        ]
      })
    } else if p == "iqiyi" {
      Some(fn(inputs) {
        iqiyi_calls.val += 1
        iqiyi_batch_len.val = inputs.length()
        for e in inputs[0].extensions { iqiyi_ext_types.push(e.payload_type) }
        [
          Some({ blocks: [{ text: "iq_ok", size_px: None, color_argb: Some(0x00112233U), opacity: None, bold: None }] }),
        ]
      })
    } else {
      None
    }
  })
  assert_eq(nd_to_bytes(batch), snapshot)
  assert_eq(bili_calls.val, 1)
  assert_eq(bili_batch_len.val, 3)
  assert_eq(iqiyi_calls.val, 1)
  assert_eq(iqiyi_batch_len.val, 1)
  assert_eq(iqiyi_ext_types, ["iqiyi.extra"])
  assert_eq(out.report.native_count, 4U)
  assert_eq(out.report.downgraded_count, 2U)
  assert_eq(out.report.dropped_count, 2U)
  assert_eq(
    out.report.native_count,
    out.report.downgraded_count + out.report.dropped_count +
      out.report.raw_text_count + out.report.unsupported_count + out.report.kept_count,
  )
  let ids : Array[String] = []
  for r in out.batch.records { ids.push(r.id) }
  assert_eq(ids, ["r_plain", "r_b1", "r_none", "r_multi"])
  assert_eq(out.batch.records[0], r_plain)
  assert_eq(out.batch.records[2], r_none)
}

///|
test "RICH_TEXT 保留 gradient 与显式 alpha、附件与 merge_groups 清理及错误 envelope" {
  let grad : @v3.TextGradient = {
    stops: [
      { color_argb: 0xFFFF0000U, position_permille: Some(0U) },
      { color_argb: 0xFF0000FFU, position_permille: Some(1000U) },
    ],
    angle_deg: None,
  }
  let r_keep_data : @v3.Danmaku = {
    time: Some({ position_ms: 4000U, duration_ms: Some(1500U) }),
    author: Some({ id: Some({ domain: "bili", id: "u9" }) }),
    classification: Some({ tags: [@v3.Tag::TAG_ADVANCED] }),
    appearance: Some({
      placement: @v3.PLACEMENT_TOP,
      font: Some({
        size_px: Some(22U),
        color_argb: Some(0xFF00FF00U),
        opacity: Some(70U),
        bold: Some(false),
        gradient: Some(grad),
      }),
    }),
    content: Some({ body: @v3.DanmakuContent_Body::Native(@utf8.encode("OK")) }),
    send_time: Some({ seconds: 42L, nanos: 0 }),
  }
  let r_keep : @v3.DanmakuRecord = { id: "rk", data: Some(r_keep_data), content_digest: None }
  let r_drop = mk_native_record("rd", Bytes::from_array([0x00, 0xFF]), @v3.PLACEMENT_TOP, [])
  let h_keep = Bytes::from_array([1, 2, 3])
  let h_drop = Bytes::from_array([4, 5, 6])
  let batch : @v3.DanmakuBundle = {
    ..Default::default(),
    records: [r_keep, r_drop],
    origin_metas: [mk_meta("bili")],
    origins: [mk_origin("ok", 0U, []), mk_origin("od", 0U, [])],
    origin_links: [
      { record_id: "rk", origins: [{ origin_id: "ok", locator: None, raw: Some({ sha256: h_keep }) }] },
      { record_id: "rd", origins: [{ origin_id: "od", locator: None, raw: Some({ sha256: h_drop }) }] },
    ],
    attachments: [
      { sha256: h_keep, data: @utf8.encode("a") },
      { sha256: h_drop, data: @utf8.encode("b") },
    ],
    merge_groups: [
      { merged_record_id: "rk", member_ids: ["rk", "rd"], senders: [], member_count: 2U, duration_ms: 0U, algorithm_id: "x", algorithm_version: "1" },
      { merged_record_id: "rd", member_ids: ["rd"], senders: [], member_count: 1U, duration_ms: 0U, algorithm_id: "x", algorithm_version: "1" },
    ],
  }
  let cfg : @v3.NativeDowngradeConfig = {
    target: @v3.NativeDowngradeTarget::NATIVE_DOWNGRADE_TARGET_RICH_TEXT,
    on_unparseable: @v3.NativeDowngradeUnparseable::NATIVE_DOWNGRADE_UNPARSEABLE_DROP,
    apply_platforms: [],
  }
  let out = downgrade_batch(batch, cfg, fn(p) {
    if p == "bili" {
      Some(fn(inp) {
        if inp.payload == @utf8.encode("OK") {
          Some({ blocks: [{ text: "hi", size_px: None, color_argb: Some(0x80112233U), opacity: None, bold: None }] })
        } else {
          None
        }
      })
    } else {
      None
    }
  })
  assert_eq(out.batch.records.length(), 1)
  let dk = out.batch.records[0].data.unwrap()
  assert_eq(dk.time, r_keep_data.time)
  assert_eq(dk.author, r_keep_data.author)
  assert_eq(dk.send_time, r_keep_data.send_time)
  let fk = dk.appearance.unwrap().font.unwrap()
  assert_eq(fk.size_px, Some(22U))
  assert_eq(fk.color_argb, Some(0x80112233U))
  assert_eq(fk.opacity, Some(70U))
  assert_eq(fk.bold, Some(false))
  assert_eq(fk.gradient, Some(grad))
  assert_eq(out.batch.attachments.length(), 1)
  assert_eq(out.batch.attachments[0].sha256, h_keep)
  assert_eq(out.batch.merge_groups.length(), 1)
  assert_eq(out.batch.merge_groups[0].member_ids, ["rk"])

  let m = plugin_manifest()
  assert_eq(m.plugin_id, NATIVE_DOWNGRADE_PLUGIN_ID)
  assert_eq(m.methods.length(), 1)
  assert_eq(
    run_plugin({ ..Default::default(), plugin_id: "x", method_: "apply" }).status,
    @v3.PluginStatus::PLUGIN_STATUS_UNKNOWN_PLUGIN,
  )
  assert_eq(
    run_plugin({ ..Default::default(), plugin_id: NATIVE_DOWNGRADE_PLUGIN_ID, method_: "x" }).status,
    @v3.PluginStatus::PLUGIN_STATUS_UNKNOWN_METHOD,
  )
  assert_eq(
    run_plugin({ ..Default::default(), plugin_id: NATIVE_DOWNGRADE_PLUGIN_ID, method_: "apply", payload: Bytes::from_array([0x0F]) }).status,
    @v3.PluginStatus::PLUGIN_STATUS_BAD_INPUT,
  )
  assert_eq(
    run_plugin({ ..Default::default(), plugin_id: NATIVE_DOWNGRADE_PLUGIN_ID, method_: "apply", payload: nd_to_bytes(batch), config: Bytes::from_array([0x0F]) }).status,
    @v3.PluginStatus::PLUGIN_STATUS_BAD_INPUT,
  )
}
