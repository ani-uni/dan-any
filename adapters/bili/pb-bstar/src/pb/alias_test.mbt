// bili-pb-bstar 变体测试：身份翻译 + 真实样本 + 三路由（委托 bili-pb）。

///|
test "变体身份：adapter/transformer id 与 format" {
  let a = BiliPbBstarAdapter::new()
  let ai = @adapter_api.DanmakuAdapter::info(a)
  assert_eq(ai.id, "dan_any.adapter.bili-pb-bstar")
  assert_eq(ai.format_string(), "bili.pb.bstar")
  let t = BiliPbBstarTransformer::new()
  let ti = @adapter_api.DanmakuTransformer::info(t)
  assert_eq(ti.id, "dan_any.transformer.bili-pb-bstar")
  assert_eq(ti.format_string(), "bili.pb.bstar")
}

///|
test "detect 委托 bili-pb：真实样本 true，空/JSON false" {
  let a = BiliPbBstarAdapter::new()
  assert_true(@adapter_api.DanmakuAdapter::detect(a, real_sample()))
  assert_true(!@adapter_api.DanmakuAdapter::detect(a, Bytes::from_array([])))
  assert_true(!@adapter_api.DanmakuAdapter::detect(a, @utf8.encode("{\"code\":10009001}")))
}

///|
test "真实样本导入：字段沿用 bili 口径，来源身份全部翻译为 bstar" {
  let batch = import_pb(real_sample())
  assert_eq(batch.records.length(), 2)
  let r0 = batch.records[0]
  assert_eq(r0.id, "34745627021149184")
  let d0 = r0.data.unwrap()
  assert_eq(d0.time.unwrap().position_ms, 241199U)
  assert_eq(d0.appearance.unwrap().placement, @v3.PLACEMENT_SCROLL_RTL)
  assert_eq(d0.appearance.unwrap().font.unwrap().size_px, Some(25U))
  assert_eq(d0.appearance.unwrap().font.unwrap().color_argb, Some(4294967295U))
  assert_eq(d0.content.unwrap().body, @v3.DanmakuContent_Body::Text("2333"))
  assert_eq(d0.author.unwrap().id.unwrap().domain, "bstar")
  assert_eq(d0.author.unwrap().id.unwrap().id, "fd193570")
  assert_eq(d0.send_time.unwrap().seconds, 1675702424L)
  assert_eq(batch.weight_signals.length(), 0)
  let o0 = batch.origins[0]
  assert_eq(@json_ext.origin_platform(batch.origin_metas, o0), "bstar")
  assert_eq(@json_ext.origin_format(batch.origin_metas, o0), "bili.pb.bstar")
  assert_eq(@json_ext.origin_adapter_id(batch.origin_metas, o0), "dan_any.adapter.bili-pb-bstar")
  assert_eq(o0.source_danmaku.unwrap().domain, "bstar")
  // OriginID 必须按 bstar 重算，且与 bili 版本不同（防两套体系 ID 冲突）
  let bstar_origin = @identity.origin_id_v1(
    "bstar",
    media_id="34745627021149184",
    author_id="fd193570",
  )
  let bili_origin = @identity.origin_id_v1(
    "bili",
    media_id="34745627021149184",
    author_id="fd193570",
  )
  assert_eq(o0.id, bstar_origin)
  assert_true(o0.id != bili_origin)
  assert_eq(batch.origin_links[0].origins[0].origin_id, o0.id)
  assert_true(o0.extensions.length() > 0)
  for e in o0.extensions {
    // 标准扩展 dan_any.* 是跨变体的命名空间，不参与 bili/bstar 前缀互换
    assert_true(e.payload_type.has_prefix("bstar.") || e.payload_type.has_prefix("dan_any."))
  }
}

///|
test "原生导入 → 导出 → 重导入：身份与字段保持" {
  let batch = import_pb(real_sample())
  let t = BiliPbBstarTransformer::new()
  let out = @adapter_api.DanmakuTransformer::export_bytes(t, batch)
  let batch2 = import_pb(out)
  assert_eq(batch2.records.length(), 2)
  assert_eq(batch2.records[0].id, "34745627021149184")
  assert_eq(
    batch2.records[0].data.unwrap().content.unwrap().body,
    @v3.DanmakuContent_Body::Text("2333"),
  )
  assert_eq(@json_ext.origin_platform(batch2.origin_metas, batch2.origins[0]), "bstar")
  assert_eq(@json_ext.origin_format(batch2.origin_metas, batch2.origins[0]), "bili.pb.bstar")
}

///|
test "跨格式：无来源记录 → dan_any_ext 内嵌 → 无损还原" {
  let rec = synth_record()
  let batch : @v3.DanmakuBundle = {
    records: [rec],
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
  let t = BiliPbBstarTransformer::new()
  let out = @adapter_api.DanmakuTransformer::export_bytes(t, batch)
  let reply = read_reply(out)
  assert_true(reply.elems[0].dan_any_ext is Some(_))
  // 内嵌记录必须保持 bstar 身份（作者的 domain 不能是 bili）
  match reply.elems[0].dan_any_ext {
    Some(b) => {
      let rec = @v3.DanmakuRecord::read(@lib.BytesReader::from_bytes(b))
      assert_eq(rec.data.unwrap().author.unwrap().id.unwrap().domain, "bstar")
    }
    None => abort("缺少 dan_any_ext")
  }
  // 产物客户端信息必须是 bstar transformer
  match reply.dan_any_client {
    Some(s) => assert_true(s.contains("dan_any.transformer.bili-pb-bstar"))
    None => abort("缺少 dan_any_client")
  }
  let batch2 = import_pb(out)
  assert_eq(batch2.records.length(), 1)
  assert_eq(batch2.records[0].id, "bstar-synth-1")
  assert_eq(
    batch2.records[0].data.unwrap().content.unwrap().body,
    @v3.DanmakuContent_Body::Text("跨格式弹幕"),
  )
}

///|
test "Lossy 策略：重导入被拒绝" {
  let rec = synth_record()
  let batch : @v3.DanmakuBundle = {
    records: [rec],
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
  let t = BiliPbBstarTransformer::with_options(
    true,
    @adapter_api.ExportEmbedPolicy::Lossy,
  )
  let out = @adapter_api.DanmakuTransformer::export_bytes(t, batch)
  let raised = Ref(false)
  let r : Result[Unit, Error] = try {
    let _ = import_pb(out)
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
test "导出 → 重导入 → 导出 幂等" {
  let batch = import_pb(real_sample())
  let t = BiliPbBstarTransformer::new()
  let out1 = @adapter_api.DanmakuTransformer::export_bytes(t, batch)
  let out2 = @adapter_api.DanmakuTransformer::export_bytes(t, import_pb(out1))
  assert_eq(out1, out2)
}

///|
test "跨格式两跳：第二次导出仍保留 dan_any_ext，富语义不丢" {
  let rec = synth_rich_record()
  let batch : @v3.DanmakuBundle = {
    records: [rec],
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
  let t = BiliPbBstarTransformer::new()
  let out1 = @adapter_api.DanmakuTransformer::export_bytes(t, batch)
  let b1 = import_pb(out1)
  // 第一跳导入后 origin 应带标准 dan_any.restored_carrier 标记
  assert_true(
    b1.origins[0].extensions.any(e => e.payload_type == "dan_any.restored_carrier"),
  )
  assert_true(@dan_any.is_restored_origin(b1.origins[0]))
  let out2 = @adapter_api.DanmakuTransformer::export_bytes(t, b1)
  let reply2 = read_reply(out2)
  assert_true(reply2.elems[0].dan_any_ext is Some(_))
  let b2 = import_pb(out2)
  let d = b2.records[0].data.unwrap()
  assert_eq(d.time.unwrap().duration_ms, Some(500U))
  assert_eq(d.author.unwrap().id.unwrap().domain, "baha")
  assert_eq(d.send_time.unwrap().nanos, 123000000)
  assert_true(d.classification.unwrap().tags.contains(@v3.Tag::TAG_PROTECTED))
  assert_eq(d.appearance.unwrap().font.unwrap().opacity, Some(80U))
}

///|
test "media_id 注入：source_media 绑定 bstar 媒体并参与 OriginID" {
  let a = BiliPbBstarAdapter::with_media_id("355173")
  let batch = @adapter_api.DanmakuAdapter::import_bytes(
    a,
    real_sample(),
    @identity.DeterministicRecordIdProvider::new(1L),
  )
  let o = batch.origins[0]
  assert_eq(@json_ext.origin_source_media(batch.origin_metas, o).unwrap().platform, "bstar")
  assert_eq(@json_ext.origin_source_media(batch.origin_metas, o).unwrap().media_id, "355173")
  let expected = @identity.origin_id_v1(
    "bstar",
    media_id="355173",
    danmaku_id="34745627021149184",
    author_id="fd193570",
  )
  assert_eq(o.id, expected)
  assert_eq(batch.origin_links[0].origins[0].origin_id, o.id)
}

///|
test "0 字节输入 → MalformedInput" {
  let raised = Ref(false)
  let r : Result[Unit, Error] = try {
    let _ = import_pb(Bytes::from_array([]))
    Ok(())
  } catch {
    e => {
      if e is @adapter_api.AdapterError::MalformedInput(_) {
        raised.val = true
      }
      Ok(())
    }
  }
  let _ = r
  assert_true(raised.val)
}

///|
test "id=0 且 id_str 为空 → 记录 id 由 Provider 生成，不是 \"0\"" {
  let batch = import_pb(reply_bytes([synth_no_id_elem()]))
  assert_eq(batch.records.length(), 1)
  assert_true(batch.records[0].id != "0")
  assert_true(batch.records[0].id != "")
  // origin 材料用 Provider 记录 id 作 dmid 回退
  assert_eq(
    batch.origins[0].id,
    @identity.origin_id_v1("bstar", media_id=batch.records[0].id, author_id=""),
  )
  assert_eq(batch.origin_links[0].origins[0].origin_id, batch.origins[0].id)
}
