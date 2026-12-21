// bili PB 分段弹幕适配器测试：导入映射 / tags / attr 三段规则 / 扩展 /
// 保真 / 原始字节恢复 / validate_record / 导出往返 / detect 区分。

///|
/// 构造 DmSegMobileReply 样本并序列化（5 条：普通/字幕池+直播attr/高级BAS/指令池/底部）
fn seg_sample_bytes() -> Bytes raise {
  let mk = fn(
      id : Int64,
      progress : Int,
      mode : Int,
      color : UInt,
      mid_hash : String,
      content : String,
      ctime : Int64,
      weight : Int,
      pool : Int,
      id_str : String,
      attr : Int,
      like_count : Int64,
      dm_from_val : UInt,
  ) -> @bilidm.DanmakuElem {
    {
      id,
      progress,
      mode,
      fontsize: 25,
      color,
      mid_hash,
      content,
      ctime,
      weight,
      action: "",
      pool,
      id_str,
      attr,
      like_count,
      animation: "",
      extra: "",
      colorful: @bilidm.DmColorfulType::from_enum(@lib.Enum(0U)),
      type_: 1,
      oid: 1176840,
      dm_from: @bilidm.DmFromType::from_enum(@lib.Enum(dm_from_val)),
      dan_any_ext: None,
      dan_any_lossy: None,
    }
  }
  let reply : @bilidm.DmSegMobileReply = {
    elems: [
      mk(
        328008371L,
        40607,
        1,
        16750950U,
        "eb2789fd",
        "普通滚动弹幕",
        1382774695L,
        9,
        0,
        "328008371",
        65, // bit0 保护 + bit6（未命名位）
        15, // like_count
        1,
      ),
      mk(
        328479214L,
        199485,
        1,
        16777215U,
        "6cc38c7a",
        "字幕池直播弹幕",
        1382847129L,
        8,
        1,
        "328479214",
        2, // bit1 直播
        0,
        3, // DmFromLive
      ),
      mk(
        3978716025L,
        322729,
        9,
        16777215U,
        "241d61da",
        "def text t1_1 {\n    content = \"BAS 脚本\"\n}",
        1511197269L,
        10,
        2,
        "3978716025",
        0,
        0,
        1,
      ),
      mk(
        42087546390839299L,
        308600,
        1,
        16777215U,
        "0099aacc",
        "互动投票选项文案",
        1607417800L,
        0, // 指令池缺省 → 回填 1
        3, // 指令池
        "42087546390839299",
        524288, // bit19 指令弹幕标记
        0,
        2, // DmFromCmd
      ),
      mk(
        328842193L,
        290544,
        4,
        16777215U,
        "ceaecc8c",
        "底部弹幕",
        1382879343L,
        6,
        0,
        "328842193",
        0,
        0,
        1,
      ),
    ],
    state: 0,
    ai_flag: None,
    segment_rules: [0L, 360000L],
    colorful_src: [],
    context_src: "",
    dan_any_client: None,
  }
  let buf : @buffer.Buffer = Buffer()
  reply.write(buf)
  buf.to_bytes()
}

///|
test "PB seg 导入：字段映射 / placement / tags / attr 三段规则" {
  let adapter : &@adapter_api.DanmakuAdapter = @pb.BiliPbAdapter::new()
  let idp : &@identity.RecordIdProvider = @identity.DeterministicRecordIdProvider::new(
    1764312000000L,
  )
  let bytes = seg_sample_bytes()
  let batch = adapter.import_bytes(bytes, idp)
  assert_eq(batch.records.length(), 5)
  // 记录 0：普通滚动 + 保护(attr bit0) + like_count 进扩展
  let d0 = batch.records[0].data.unwrap()
  assert_eq(d0.time.unwrap().position_ms, 40607U)
  assert_eq(d0.appearance.unwrap().placement, @v3.PLACEMENT_SCROLL_RTL)
  let tags0 = d0.classification.unwrap().tags
  assert_eq(tags0, [@v3.Tag::TAG_PROTECTED])
  assert_eq(d0.author.unwrap().id.unwrap(), { domain: "bili", id: "eb2789fd" })
  assert_eq(d0.send_time.unwrap().seconds, 1382774695L)
  let ext_types0 : Array[String] = batch.origins[0].extensions
    .iter()
    .map(e => e.payload_type)
    .collect()
  assert_true(ext_types0.contains("bili.elem"))
  assert_true(ext_types0.contains("bili.attr"))
  assert_true(ext_types0.contains("bili.origin_mode"))
  assert_true(@json_ext.find_origin_ext(batch.origin_metas, batch.origins[0], "bili.seg.meta") is Some(_))
  // 记录 1：字幕池 + 直播 attr → [TAG_SUBTITLE, TAG_FROM_LIVE]
  let tags1 = batch.records[1].data.unwrap().classification.unwrap().tags
  assert_eq(tags1, [@v3.Tag::TAG_SUBTITLE, @v3.Tag::TAG_FROM_LIVE])
  // 记录 2：BAS 高级弹幕 → Native + TAG_ADVANCED
  let d2 = batch.records[2].data.unwrap()
  assert_eq(d2.appearance.unwrap().placement, @v3.PLACEMENT_UNSPECIFIED)
  match d2.content.unwrap().body {
    @v3.DanmakuContent_Body::Native(text) =>
      assert_true(@utf8.decode(text.clamped_view()).contains("BAS 脚本"))
    _ => assert_true(false)
  }
  assert_true(d2.classification.unwrap().tags.contains(@v3.Tag::TAG_ADVANCED))
  // 记录 3：指令池 → TAG_INTERACTIVE（pool=3 与 attr bit19 双来源）
  let tags3 = batch.records[3].data.unwrap().classification.unwrap().tags
  assert_true(tags3.contains(@v3.Tag::TAG_INTERACTIVE))
  // 记录 4：底部
  assert_eq(
    batch.records[4].data.unwrap().appearance.unwrap().placement,
    @v3.PLACEMENT_BOTTOM,
  )
}

///|
test "PB seg 导入：原始字节恢复 / seg meta / Ordinal 定位 / validate_record" {
  let adapter : &@adapter_api.DanmakuAdapter = @pb.BiliPbAdapter::new()
  let idp : &@identity.RecordIdProvider = @identity.DeterministicRecordIdProvider::new(
    1764312000000L,
  )
  let bytes = seg_sample_bytes()
  let batch = adapter.import_bytes(bytes, idp)
  // 原始字节整块内嵌且 sha256 一致
  assert_eq(batch.attachments.length(), 1)
  assert_eq(batch.attachments[0].data, bytes)
  assert_eq(
    batch.attachments[0].sha256,
    Bytes::from_array(@crypto.sha256(bytes)),
  )
  // seg meta 扩展内容：state + segment_rules
  let meta = @json_ext.find_origin_ext(batch.origin_metas, batch.origins[0], "bili.seg.meta").unwrap()
  assert_true(@utf8.decode(meta.data.clamped_view()).contains("360000"))
  // Ordinal 定位
  match batch.origin_links[2].origins[0].locator.unwrap().locator {
    @v3.RecordLocator_Locator::Ordinal(n) => assert_eq(n, 2U)
    _ => assert_true(false)
  }
  // 全部记录 validate_record 0 issues
  for r in batch.records {
    assert_eq(@validation.validate_record(r).length(), 0)
  }
  // 高保真：字节 EXACT + 语义 EXACT_SEMANTIC
  assert_eq(
    @json_ext.origin_fidelity(batch.origin_metas, batch.origins[0]).unwrap().byte_fidelity,
    @v3.FIDELITY_EXACT_BYTE,
  )
  assert_eq(
    @json_ext.origin_fidelity(batch.origin_metas, batch.origins[0]).unwrap().semantic_fidelity,
    @v3.FIDELITY_EXACT_SEMANTIC,
  )
}

///|
test "PB seg 导出往返：mode/attr/like_count 经扩展还原" {
  let adapter : &@adapter_api.DanmakuAdapter = @pb.BiliPbAdapter::new()
  let idp : &@identity.RecordIdProvider = @identity.DeterministicRecordIdProvider::new(
    1764312000000L,
  )
  let bytes = seg_sample_bytes()
  let batch = adapter.import_bytes(bytes, idp)
  let transformer : &@adapter_api.DanmakuTransformer = @pb.BiliPbTransformer::new()
  let out = transformer.export_bytes(batch)
  // 导出产物再导入，关键语义保留
  let batch2 = adapter.import_bytes(out, idp)
  assert_eq(batch2.records.length(), 5)
  let d0 = batch2.records[0].data.unwrap()
  assert_eq(d0.time.unwrap().position_ms, 40607U)
  assert_eq(d0.classification.unwrap().tags, [@v3.Tag::TAG_PROTECTED])
  assert_eq(d0.author.unwrap().id.unwrap().id, "eb2789fd")
  // BAS mode 9 经 origin_mode 还原
  let d2 = batch2.records[2].data.unwrap()
  assert_eq(d2.appearance.unwrap().placement, @v3.PLACEMENT_UNSPECIFIED)
  match d2.content.unwrap().body {
    @v3.DanmakuContent_Body::Native(_) => assert_true(true)
    _ => assert_true(false)
  }
  // attr 位图往返一致（65）
  let attr_ext = batch2.origins[0].extensions
    .iter()
    .filter(e => e.payload_type == "bili.attr")
    .collect()
  assert_eq(attr_ext.length(), 1)
  assert_true(@utf8.decode(attr_ext[0].data.clamped_view()).contains("65"))
}

///|
test "detect：seg 与 command/view 响应区分" {
  let seg : &@adapter_api.DanmakuAdapter = @pb.BiliPbAdapter::new()
  assert_true(seg.detect(seg_sample_bytes()))
  // 空输入/垃圾字节
  assert_true(!seg.detect(@utf8.encode("not a protobuf")))
  // DmWebViewReply（command 响应）对 seg 的 elems 为空 → seg detect false
  let view : @bilidm.DmWebViewReply = {
    state: 0,
    text: "",
    text_side: "",
    dm_sge: None,
    flag: None,
    special_dms: [],
    check_box: false,
    count: 0L,
    command_dms: [],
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
  let view_bytes = buf.to_bytes()
  assert_true(!seg.detect(view_bytes))
  // 全部注册到 Registry 后 detect 命中 seg（样本为 seg 格式）
  let registry : @adapter_api.Registry = @adapter_api.Registry::new()
  registry.register(@pb.BiliPbAdapter::new())
  let hit = registry.detect(seg_sample_bytes())
  assert_true(hit is Some(_))
  assert_eq(hit.unwrap().info().id, "dan_any.adapter.bili-pb")
}

///|
/// 反向转换器测试辅助：构造无 bili 来源的外来标准记录批次（作者 domain=baha）
fn foreign_batch() -> @v3.DanmakuBundle {
  let data : @v3.Danmaku = {
    time: Some({ position_ms: 1234U, duration_ms: None, }),
    author: Some({ id: Some({ domain: "baha", id: "sn123", }), }),
    classification: Some({ tags: [@v3.Tag::TAG_SUBTITLE], }),
    appearance: Some({
      placement: @v3.PLACEMENT_TOP,
      font: Some({
        size_px: Some(18U),
        color_argb: Some(4278190080U),
        opacity: None,
        gradient: None, bold: None,
      }),
    }),
    content: Some({ body: @v3.DanmakuContent_Body::Text("外来弹幕"), }),
    send_time: Some({ seconds: 1672574400L, nanos: 0, }),
  }
  {
    records: [
      {
        id: "foreign-1",
        data: Some(data),
        content_digest: Some(@digest.semantic_digest(data)),
      },
    ],
    origins: [],
    origin_links: [],
    attachments: [],
    preservation: None,
    weight_signals: [],
    relations: [],
    merge_groups: [],
    header: None,
    dedupe_report: None,
    origin_metas: [],
  }
}

///|
test "反向转换器：无来源记录 dan_any_ext 内嵌 → 重导入无损还原" {
  let transformer : &@adapter_api.DanmakuTransformer = @pb.BiliPbTransformer::new()
  let out = transformer.export_bytes(foreign_batch())
  // 语义转换：TOP → mode 5、SUBTITLE → pool 1
  let adapter : &@adapter_api.DanmakuAdapter = @pb.BiliPbAdapter::new()
  let idp : &@identity.RecordIdProvider = @identity.DeterministicRecordIdProvider::new(
    1764312000000L,
  )
  let batch2 = adapter.import_bytes(out, idp)
  assert_eq(batch2.records.length(), 1)
  let r = batch2.records[0]
  assert_eq(r.id, "foreign-1")
  let d = r.data.unwrap()
  // 作者 domain 从内嵌还原（baha，而非 p/midHash 的 bili 折叠）
  assert_eq(d.author.unwrap().id.unwrap(), { domain: "baha", id: "sn123" })
  assert_eq(d.appearance.unwrap().placement, @v3.PLACEMENT_TOP)
  assert_eq(d.time.unwrap().position_ms, 1234U)
  assert_eq(d.send_time.unwrap().seconds, 1672574400L)
  match d.content.unwrap().body {
    @v3.DanmakuContent_Body::Text(t) => assert_eq(t, "外来弹幕")
    _ => assert_true(false)
  }
  assert_eq(r.content_digest.unwrap(), @digest.semantic_digest(d))
  // origin 标记为内嵌载体还原来源；validate 全绿
  assert_true(@dan_any.is_restored_origin(batch2.origins[0]))
  assert_true(batch2.origins[0].source_danmaku is None)
  assert_true(batch2.origins[0].source_author is None)
  assert_eq(@validation.validate_record(r).length(), 0)
}

///|
test "反向转换器：Lossy 导出 → 重导入返回 LossyReimportRejected" {
  let transformer : &@adapter_api.DanmakuTransformer = @pb.BiliPbTransformer::with_options(
    true,
    @adapter_api.ExportEmbedPolicy::Lossy,
  )
  let out = transformer.export_bytes(foreign_batch())
  let adapter : &@adapter_api.DanmakuAdapter = @pb.BiliPbAdapter::new()
  let idp : &@identity.RecordIdProvider = @identity.DeterministicRecordIdProvider::new(
    1764312000000L,
  )
  let raised = Ref(false)
  let r : Result[Unit, Error] = try {
    ignore(adapter.import_bytes(out, idp))
    Ok(())
  } catch {
    e => {
      if e is @adapter_api.AdapterError::LossyReimportRejected(_) {
        raised.val = true
      }
      Ok(())
    }
  }
  let _ = r
  assert_true(raised.val)
}

///|
test "反向转换器：command 来源记录导出默认跳过" {
  // 构造带 bili 来源（format=bili.command）的记录批次
  let data : @v3.Danmaku = {
    time: Some({ position_ms: 100U, duration_ms: None, }),
    author: Some({ id: Some({ domain: "bili", id: "888465", }), }),
    classification: Some({ tags: [@v3.Tag::TAG_ADVANCED], }),
    appearance: None,
    content: Some({ body: @v3.DanmakuContent_Body::Native(@utf8.encode("关注弹幕")), }),
    send_time: None,
  }
  let origin : @v3.OriginRecord = {
    id: "cmd-origin-1",
    meta_index: 0U,
    source_danmaku: Some({ domain: "bili", id: "42087546390839299", }),
    source_author: None,
    fidelity: None,
    imported_at_ms: None,
    extensions: [
      { payload_type: "bili.command",
        data: @utf8.encode("{}"),
      },
    ],
    platform_id: "",
  }
  let batch : @v3.DanmakuBundle = {
    records: [
      {
        id: "42087546390839299",
        data: Some(data),
        content_digest: Some(@digest.semantic_digest(data)),
      },
    ],
    origins: [origin],
    origin_links: [
      {
        record_id: "42087546390839299",
        origins: [
          {
            origin_id: "cmd-origin-1",
            locator: None,
            raw: None,
          },
        ],
      },
    ],
    attachments: [],
    preservation: None,
    weight_signals: [],
    relations: [],
    merge_groups: [],
    header: None,
    dedupe_report: None,
    origin_metas: [
      {
        platform: "bili",
        format: "bili.command",
        source_media: None,
        adapter_id: "dan_any.adapter.bili-pb-command",
        adapter_version: "0.1.0",
        default_fidelity: None,
        extensions: [],
      },
    ],
  }
  // 默认（skip_command=true）→ elems 为空
  let t1 : &@adapter_api.DanmakuTransformer = @pb.BiliPbTransformer::new()
  let out1 = t1.export_bytes(batch)
  let reply1 = @bilidm.DmSegMobileReply::read(@lib.BytesReader::from_bytes(out1))
  assert_eq(reply1.elems.length(), 0)
  // 关闭跳过 → command 记录按无 bili seg 语义走语义转换（内嵌）
  let t2 : &@adapter_api.DanmakuTransformer = @pb.BiliPbTransformer::with_options(
    false,
    @adapter_api.ExportEmbedPolicy::Embed,
  )
  let out2 = t2.export_bytes(batch)
  let reply2 = @bilidm.DmSegMobileReply::read(@lib.BytesReader::from_bytes(out2))
  assert_eq(reply2.elems.length(), 1)
  assert_true(reply2.elems[0].dan_any_ext is Some(_))
}

///|
test "v1/v2 升级标记：PB 导出对升级+运行时有损记录打 dan_any_lossy=true 并拒绝重导入" {
  // 手工构造升级有损 origin（XML 侧导入产物的等价形态；模块间不互依赖）
  let data : @v3.Danmaku = {
    time: Some({ position_ms: 100U, duration_ms: None, }),
    author: Some({ id: Some({ domain: "bili", id: "abc", }), }),
    classification: Some({ tags: [], }),
    appearance: None,
    content: Some({ body: @v3.DanmakuContent_Body::Text("升级有损行"), }),
    send_time: None,
  }
  let origin : @v3.OriginRecord = {
    id: "upgrade-1",
    meta_index: 0U,
    source_danmaku: Some({ domain: "bili", id: "222", }),
    source_author: None,
    fidelity: Some({
      byte_fidelity: @v3.FIDELITY_EXACT_BYTE,
      semantic_fidelity: @v3.FIDELITY_PARTIAL,
      note: None,
    }),
    imported_at_ms: None,
    extensions: [
      { payload_type: "dan_any.upgrade.tip",
        data: @utf8.encode("{\"version\":\"JS/TS dan-any (v2.0.0)\"}"),
      },
    ],
    platform_id: "",
  }
  let batch : @v3.DanmakuBundle = {
    records: [
      {
        id: "222",
        data: Some(data),
        content_digest: Some(@digest.semantic_digest(data)),
      },
    ],
    origins: [origin],
    origin_links: [
      {
        record_id: "222",
        origins: [ { origin_id: "upgrade-1", locator: None, raw: None, } ],
      },
    ],
    attachments: [],
    preservation: None,
    weight_signals: [],
    relations: [],
    merge_groups: [],
    header: None,
    dedupe_report: None,
    origin_metas: [
      {
        platform: "bili",
        format: "bili.xml",
        source_media: None,
        adapter_id: "dan_any.adapter.bili-xml",
        adapter_version: "0.1.0",
        default_fidelity: None,
        extensions: [],
      },
    ],
  }
  // 导出：升级+有损 → dan_any_lossy=true
  let transformer : &@adapter_api.DanmakuTransformer = @pb.BiliPbTransformer::new()
  let out = transformer.export_bytes(batch)
  let reply = @bilidm.DmSegMobileReply::read(@lib.BytesReader::from_bytes(out))
  assert_eq(reply.elems.length(), 1)
  assert_eq(reply.elems[0].dan_any_lossy, Some(true))
  assert_true(reply.elems[0].dan_any_ext is None)
  // 重导入被拒绝
  let adapter : &@adapter_api.DanmakuAdapter = @pb.BiliPbAdapter::new()
  let idp : &@identity.RecordIdProvider = @identity.DeterministicRecordIdProvider::new(
    1764312000000L,
  )
  let raised = Ref(false)
  let r : Result[Unit, Error] = try {
    ignore(adapter.import_bytes(out, idp))
    Ok(())
  } catch {
    e => {
      if e is @adapter_api.AdapterError::LossyReimportRejected(_) {
        raised.val = true
      }
      Ok(())
    }
  }
  let _ = r
  assert_true(raised.val)
}

///|
test "v1/v2 升级标记：升级但无运行时损失的记录导出不带标记（直接还原）" {
  let data : @v3.Danmaku = {
    time: Some({ position_ms: 100U, duration_ms: None, }),
    author: Some({ id: Some({ domain: "bili", id: "abc", }), }),
    classification: Some({ tags: [], }),
    appearance: None,
    content: Some({ body: @v3.DanmakuContent_Body::Text("升级干净行"), }),
    send_time: None,
  }
  let origin : @v3.OriginRecord = {
    id: "upgrade-clean",
    meta_index: 0U,
    source_danmaku: Some({ domain: "bili", id: "333", }),
    source_author: None,
    fidelity: Some({
      byte_fidelity: @v3.FIDELITY_EXACT_BYTE,
      semantic_fidelity: @v3.FIDELITY_EXACT_SEMANTIC,
      note: None,
    }),
    imported_at_ms: None,
    extensions: [
      { payload_type: "dan_any.upgrade.tip",
        data: @utf8.encode("{}"),
      },
    ],
    platform_id: "",
  }
  let batch : @v3.DanmakuBundle = {
    records: [
      {
        id: "333",
        data: Some(data),
        content_digest: Some(@digest.semantic_digest(data)),
      },
    ],
    origins: [origin],
    origin_links: [
      {
        record_id: "333",
        origins: [ { origin_id: "upgrade-clean", locator: None, raw: None, } ],
      },
    ],
    attachments: [],
    preservation: None,
    weight_signals: [],
    relations: [],
    merge_groups: [],
    header: None,
    dedupe_report: None,
    origin_metas: [{
      platform: "bili",
      format: "bili.xml",
      source_media: None,
      adapter_id: "dan_any.adapter.bili-xml",
      adapter_version: "0.1.0",
      default_fidelity: None,
      extensions: [],
    }],
  }
  let transformer : &@adapter_api.DanmakuTransformer = @pb.BiliPbTransformer::new()
  let out = transformer.export_bytes(batch)
  let reply = @bilidm.DmSegMobileReply::read(@lib.BytesReader::from_bytes(out))
  assert_eq(reply.elems[0].dan_any_lossy, None)
  assert_true(reply.elems[0].dan_any_ext is None)
}

///|
test "产品标记：PB 导出写 dan_any_client（结构化 JSON），重导入识别" {
  let adapter : &@adapter_api.DanmakuAdapter = @pb.BiliPbAdapter::new()
  let idp : &@identity.RecordIdProvider = @identity.DeterministicRecordIdProvider::new(
    1764312000000L,
  )
  let batch = adapter.import_bytes(seg_sample_bytes(), idp)
  let transformer : &@adapter_api.DanmakuTransformer = @pb.BiliPbTransformer::new()
  let out = transformer.export_bytes(batch)
  let reply = @bilidm.DmSegMobileReply::read(@lib.BytesReader::from_bytes(out))
  // 产物客户端信息字段存在且为结构化 JSON（与 XML <dan_any> 同一口径）
  match reply.dan_any_client {
    Some(v) => {
      guard! @json.parse(v) is @json.Json::Object(m)
      guard! m.get("client") is Some(@json.Json::String(client))
      assert_eq(client, "dan-any")
      guard! m.get("impl") is Some(@json.Json::String(impl_))
      assert_eq(impl_, "mbt")
      guard! m.get("transformer") is Some(@json.Json::String(tr))
      assert_true(tr.contains("bili-pb"))
    }
    None => assert_true(false)
  }
  // 重导入识别注记
  let batch2 = adapter.import_bytes(out, idp)
  assert_true(
    batch2.preservation
      .unwrap()
      .note
      .unwrap()
      .contains("dan_any 产物标记"),
  )
}
