// Baha 動畫瘋弹幕 JSON 适配器测试。
// 样本形态依据：v2 源码 git show main:src/adapters/baha.ts（DM_JSON_Baha / BahaZod /
// zBahaSizeCodec）+ v2 语义参照 transMode.ts / dm.ts / dm-extra.ts。

///|
/// 基础样本（覆盖 3 种 position、3 种 size、颜色大小写、userid 空）
fn sample_main() -> String {
  "{\"data\":{\"totalCount\":4,\"danmu\":[{\"sn\":1001,\"text\":\"弹幕一\",\"time\":123,\"color\":\"#FFFFFF\",\"size\":1,\"position\":0,\"userid\":\"alice\"},{\"sn\":1002,\"text\":\"弹幕二\",\"time\":234,\"color\":\"#FF0000\",\"size\":2,\"position\":1,\"userid\":\"bob\"},{\"sn\":1003,\"text\":\"弹幕三\",\"time\":345,\"color\":\"#00ff00\",\"size\":0,\"position\":2,\"userid\":\"carol\"},{\"sn\":1004,\"text\":\"弹幕四\",\"time\":0,\"color\":\"#0000FF\",\"size\":1,\"position\":0,\"userid\":\"\"}]}}"
}

///|
/// 畸形样本：缺 text / 空文本 / 缺 time / 缺 position / 缺 size / 非法颜色 / 非对象元素
/// （totalCount 故意写成 9 ≠ 实际 8 条，用于验证不一致 note）
fn sample_bad() -> String {
  "{\"data\":{\"totalCount\":9,\"danmu\":[{\"sn\":1,\"time\":1,\"color\":\"#FFFFFF\",\"size\":1,\"position\":0,\"userid\":\"a\"},{\"sn\":2,\"text\":\"\",\"time\":2,\"color\":\"#FFFFFF\",\"size\":1,\"position\":0,\"userid\":\"a\"},{\"sn\":3,\"text\":\"无时间\",\"color\":\"#FFFFFF\",\"size\":1,\"position\":0,\"userid\":\"a\"},{\"sn\":4,\"text\":\"越界位置\",\"time\":4,\"color\":\"#FFFFFF\",\"size\":1,\"position\":9,\"userid\":\"a\"},{\"sn\":5,\"text\":\"越界字号\",\"time\":5,\"color\":\"#FFFFFF\",\"size\":7,\"position\":0,\"userid\":\"a\"},{\"sn\":6,\"text\":\"坏颜色\",\"time\":6,\"color\":\"#FFF\",\"size\":1,\"position\":0,\"userid\":\"a\"},{\"n\":true},{\"sn\":8,\"text\":\"正常尾行\",\"time\":8,\"color\":\"#FFFFFF\",\"size\":1,\"position\":0,\"userid\":\"z\"}]}}"
}

///|
test "基础导入：字段映射 / 扩展 / 来源 / 保真" {
  let adapter : &@adapter_api.DanmakuAdapter = @json.BahaJsonAdapter::with_media_id("35412")
  let idp : &@identity.RecordIdProvider = @identity.DeterministicRecordIdProvider::new(
    1764312000000L,
  )
  let bytes = @utf8.encode(sample_main())
  assert_true(adapter.detect(bytes))
  let batch = adapter.import_bytes(bytes, idp)
  assert_eq(batch.records.length(), 4)
  // 记录 0：滚动 / 中号 / 白色
  let r0 = batch.records[0]
  assert_eq(r0.id, "1001")
  let d0 = r0.data.unwrap()
  assert_eq(d0.time.unwrap().position_ms, 12300U)
  assert_eq(d0.appearance.unwrap().placement, @v3.PLACEMENT_SCROLL_RTL)
  let f0 = d0.appearance.unwrap().font.unwrap()
  // size=1 → 官方中档 24px
  assert_eq(f0.size_px.unwrap(), 24U)
  assert_eq(f0.color_argb.unwrap(), 16777215U)
  assert_eq(d0.author.unwrap().id.unwrap(), { domain: "baha", id: "alice" })
  assert_true(d0.send_time is None)
  guard! d0.content.unwrap().body is @v3.DanmakuContent_Body::Text(t0)
  assert_eq(t0, "弹幕一")
  assert_true(d0.classification.unwrap().tags.is_empty())
  // 记录 1：顶部 / 大号 / 红
  let d1 = batch.records[1].data.unwrap()
  assert_eq(batch.records[1].id, "1002")
  assert_eq(d1.time.unwrap().position_ms, 23400U)
  assert_eq(d1.appearance.unwrap().placement, @v3.PLACEMENT_TOP)
  assert_eq(d1.appearance.unwrap().font.unwrap().size_px.unwrap(), 28U)
  assert_eq(d1.appearance.unwrap().font.unwrap().color_argb.unwrap(), 16711680U)
  // 记录 2：底部 / 小号 / 绿色（小写 hex 容忍）
  let d2 = batch.records[2].data.unwrap()
  assert_eq(d2.appearance.unwrap().placement, @v3.PLACEMENT_BOTTOM)
  assert_eq(d2.appearance.unwrap().font.unwrap().size_px.unwrap(), 16U)
  assert_eq(d2.appearance.unwrap().font.unwrap().color_argb.unwrap(), 65280U)
  // 记录 3：time=0 合法；空 userid → anonymous
  let d3 = batch.records[3].data.unwrap()
  assert_eq(d3.time.unwrap().position_ms, 0U)
  assert_eq(d3.author.unwrap().id.unwrap(), { domain: "baha", id: "anonymous" })
  // 全部通过语义验证
  for r in batch.records {
    assert_eq(@validation.validate_record(r).length(), 0)
  }
  // 来源：确定性 OriginID（media_id 参与材料）
  assert_eq(batch.origins.length(), 4)
  let o0 = batch.origins[0]
  assert_eq(
    o0.id,
    @identity.origin_id_v1("baha", media_id="35412", danmaku_id="1001", author_id="alice"),
  )
  assert_eq(@json_ext.origin_platform(batch.origin_metas, o0), "baha")
  assert_eq(@json_ext.origin_format(batch.origin_metas, o0), "baha.json")
  assert_eq(@json_ext.origin_source_media(batch.origin_metas, o0).unwrap().media_id, "35412")
  assert_eq(o0.source_danmaku.unwrap(), { domain: "baha", id: "1001" })
  assert_eq(o0.source_author.unwrap(), { domain: "baha", id: "alice" })
  assert_eq(@json_ext.origin_fidelity(batch.origin_metas, o0).unwrap().byte_fidelity, @v3.FIDELITY_EXACT_BYTE)
  assert_eq(@json_ext.origin_fidelity(batch.origin_metas, o0).unwrap().semantic_fidelity, @v3.FIDELITY_EXACT_SEMANTIC)
  // 扩展三类
  let by_type = fn(o : @v3.OriginRecord, t : String) -> Array[@v3.ExtensionPayload] {
    o.extensions.iter().filter(e => e.payload_type == t).collect()
  }
  let extra = by_type(o0, "baha.extra")
  assert_eq(extra.length(), 1)
  let extra_json = @utf8.decode(extra[0].data.clamped_view())
  assert_true(extra_json.contains("\"sn\":1001"))
  assert_true(extra_json.contains("\"userid\":\"alice\""))
  assert_true(extra_json.contains("\"size\":1"))
  let pos = by_type(o0, "baha.origin_position")
  assert_eq(pos.length(), 1)
  assert_true(@utf8.decode(pos[0].data.clamped_view()).contains("\"position\":0"))
  let raw_color = by_type(o0, "baha.raw_color")
  assert_eq(raw_color.length(), 1)
  assert_true(@utf8.decode(raw_color[0].data.clamped_view()).contains("\"#FFFFFF\""))
  // 记录级 Ordinal 定位
  guard! batch.origin_links[0].origins[0].locator is Some(loc)
  guard! loc.locator is @v3.RecordLocator_Locator::Ordinal(i)
  assert_eq(i, 0U)
  // 原始字节内嵌
  assert_eq(batch.attachments.length(), 1)
  assert_eq(batch.attachments[0].data, bytes)
  // 无 weight
  assert_eq(batch.weight_signals.length(), 0)
  // 批级 note
  let note = batch.preservation.unwrap().note.unwrap()
  assert_true(note.contains("100ms"))
  assert_true(note.contains("不伪造 send_time"))
}

///|
test "畸形输入：跳过 / 回退 / FieldLoss 与 PARTIAL 保真" {
  let adapter : &@adapter_api.DanmakuAdapter = @json.BahaJsonAdapter::new()
  let idp : &@identity.RecordIdProvider = @identity.DeterministicRecordIdProvider::new(
    1764312000000L,
  )
  let batch = adapter.import_bytes(@utf8.encode(sample_bad()), idp)
  // 缺 text 跳过、空文本跳过、非对象跳过 → 5 条保留
  assert_eq(batch.records.length(), 5)
  let pr = batch.preservation.unwrap()
  let losses = pr.field_losses
  let has = fn(p : String) -> Bool {
    losses.iter().any(l => l.field_path.contains(p))
  }
  assert_true(has("[0].text"))
  assert_true(has("[1].text"))
  assert_true(has("[6]"))
  assert_true(has("[2].time"))
  assert_true(has("[3].position"))
  assert_true(has("[4].size"))
  assert_true(has("[5].color"))
  // 无 time 的记录：time 置空（不伪造 0）
  let r_no_time = batch.records[0]
  assert_true(r_no_time.data.unwrap().time is None)
  // 越界 position：UNSPECIFIED（不静默折叠为滚动）
  assert_eq(
    batch.records[1].data.unwrap().appearance.unwrap().placement,
    @v3.PLACEMENT_UNSPECIFIED,
  )
  // 越界 size：回退官方中档 24px
  assert_eq(
    batch.records[2].data.unwrap().appearance.unwrap().font.unwrap().size_px.unwrap(),
    24U,
  )
  // 坏颜色：回退 0xFFFFFF
  assert_eq(
    batch.records[3].data.unwrap().appearance.unwrap().font.unwrap().color_argb.unwrap(),
    16777215U,
  )
  // 有损记录 → PARTIAL；正常尾行 → EXACT_SEMANTIC
  assert_eq(@json_ext.origin_fidelity(batch.origin_metas, batch.origins[0]).unwrap().semantic_fidelity, @v3.FIDELITY_PARTIAL)
  assert_eq(@json_ext.origin_fidelity(batch.origin_metas, batch.origins[1]).unwrap().semantic_fidelity, @v3.FIDELITY_PARTIAL)
  assert_eq(@json_ext.origin_fidelity(batch.origin_metas, batch.origins[4]).unwrap().semantic_fidelity, @v3.FIDELITY_EXACT_SEMANTIC)
  // 全部仍通过验证
  for r in batch.records {
    assert_eq(@validation.validate_record(r).length(), 0)
  }
  // totalCount=9 vs 实际 8 条 → 数值不一致 note（v2 不校验）
  assert_true(pr.note.unwrap().contains("不一致"))
}

///|
test "导入：非 Baha JSON / 缺 danmu 数组 → 结构化错误" {
  let adapter : &@adapter_api.DanmakuAdapter = @json.BahaJsonAdapter::new()
  let idp : &@identity.RecordIdProvider = @identity.DeterministicRecordIdProvider::new(
    1764312000000L,
  )
  assert_true(adapter.detect(@utf8.encode("{\"comments\":[]}")) == false)
  let raised = Ref(false)
  let r : Result[Unit, Error] = try {
    ignore(adapter.import_bytes(@utf8.encode("[]"), idp))
    Ok(())
  } catch {
    e => {
      if e is @adapter_api.AdapterError::UnsupportedFormat {
        raised.val = true
      }
      Ok(())
    }
  }
  let _ = r
  assert_true(raised.val)
  let raised2 = Ref(false)
  let r2 : Result[Unit, Error] = try {
    ignore(adapter.import_bytes(@utf8.encode("{\"data\":{}}"), idp))
    Ok(())
  } catch {
    e => {
      if e is @adapter_api.AdapterError::MalformedInput(_) {
        raised2.val = true
      }
      Ok(())
    }
  }
  let _ = r2
  assert_true(raised2.val)
}

///|
test "无 sn（缺失/≤0）：origin_id_v1 使用内容摘要回退" {
  let adapter : &@adapter_api.DanmakuAdapter = @json.BahaJsonAdapter::new()
  let idp = @identity.DeterministicRecordIdProvider::new(1764312000000L)
  let batch = adapter.import_bytes(
    @utf8.encode(
      "{\"data\":{\"danmu\":[{\"text\":\"无id\",\"time\":1,\"color\":\"#FFFFFF\",\"size\":1,\"position\":0,\"userid\":\"u\"}]}}",
    ),
    idp,
  )
  assert_eq(batch.records.length(), 1)
  let o = batch.origins[0]
  let tracker = @identity.DigestOriginTracker::new()
  let fallback = tracker.next_fallback_danmaku_id(
    batch.records[0].content_digest.unwrap(),
  )
  assert_true(@json_ext.read_platform_id(o) is None)
  assert_eq(
    o.id,
    @identity.origin_id_v1("baha", danmaku_id=fallback, author_id="u"),
  )
}

///|
test "导出：v2 字段序 + color 补零 + time 最近舍入" {
  let adapter : &@adapter_api.DanmakuAdapter = @json.BahaJsonAdapter::with_media_id("35412")
  let idp : &@identity.RecordIdProvider = @identity.DeterministicRecordIdProvider::new(
    1764312000000L,
  )
  let batch = adapter.import_bytes(@utf8.encode(sample_main()), idp)
  let transformer : &@adapter_api.DanmakuTransformer = @json.BahaJsonTransformer::new()
  let out = transformer.export_bytes(batch)
  let root = @jsonlib.parse(@utf8.decode(out.clamped_view()))
  guard! root is @jsonlib.Json::Object(m)
  // 产物客户端信息（根级 dan_any，结构化）
  guard! m.get("dan_any") is Some(@jsonlib.Json::Object(tip))
  guard! tip.get("client") is Some(@jsonlib.Json::String(client))
  assert_eq(client, "dan-any")
  guard! tip.get("impl") is Some(@jsonlib.Json::String(impl_))
  assert_eq(impl_, "mbt")
  guard! tip.get("data") is Some(@jsonlib.Json::String(tip_data))
  assert_eq(tip_data, "35412")
  guard! tip.get("transformer") is Some(@jsonlib.Json::String(tr))
  assert_true(tr.contains("baha-json"))
  guard! m.get("data") is Some(@jsonlib.Json::Object(data))
  guard! data.get("danmu") is Some(@jsonlib.Json::Array(arr))
  assert_eq(arr.length(), 4)
  guard! data.get("totalCount") is Some(@jsonlib.Json::Number(tc, ..))
  assert_eq(tc, 4.0)
  // 记录 0 原样往返
  guard! arr[0] is @jsonlib.Json::Object(c0)
  guard! c0.get("sn") is Some(@jsonlib.Json::Number(sn0, ..))
  assert_eq(sn0, 1001.0)
  guard! c0.get("text") is Some(@jsonlib.Json::String(text0))
  assert_eq(text0, "弹幕一")
  guard! c0.get("time") is Some(@jsonlib.Json::Number(t0, ..))
  assert_eq(t0, 123.0)
  guard! c0.get("color") is Some(@jsonlib.Json::String(col0))
  assert_eq(col0, "#FFFFFF")
  guard! c0.get("size") is Some(@jsonlib.Json::Number(sz0, ..))
  assert_eq(sz0, 1.0)
  guard! c0.get("position") is Some(@jsonlib.Json::Number(p0, ..))
  assert_eq(p0, 0.0)
  guard! c0.get("userid") is Some(@jsonlib.Json::String(u0))
  assert_eq(u0, "alice")
  // 带来源 → 无 dan_any 字段
  assert_true(c0.get("dan_any") is None)
  // 记录 3：userid 空（导入为 anonymous）→ 导出用扩展原始空串（v2 语义）
  guard! arr[3] is @jsonlib.Json::Object(c3)
  guard! c3.get("userid") is Some(@jsonlib.Json::String(u3))
  assert_eq(u3, "")
  // 记录 1 位置/字号原始值还原（顶层 size=2 / position=1）
  guard! arr[1] is @jsonlib.Json::Object(c1)
  guard! c1.get("size") is Some(@jsonlib.Json::Number(sz1, ..))
  assert_eq(sz1, 2.0)
  guard! c1.get("position") is Some(@jsonlib.Json::Number(p1, ..))
  assert_eq(p1, 1.0)
  // 记录 2 颜色（小写 hex 导入 → 大写输出；补零逻辑）
  guard! arr[2] is @jsonlib.Json::Object(c2)
  guard! c2.get("color") is Some(@jsonlib.Json::String(col2))
  assert_eq(col2, "#00FF00")
  // 往返 digest 一致
  let batch2 = adapter.import_bytes(out, idp)
  assert_eq(batch2.records.length(), 4)
  for i in 0..<4 {
    assert_eq(batch2.records[i].content_digest.unwrap(), batch.records[i].content_digest.unwrap())
  }
  assert_eq(
    batch2.origins[0].extensions.iter().any(e => e.payload_type == "dan_any.upgrade.tip"),
    false,
  )
  // 导出产品标记（v3 自身）被识别为产品标记 note，而非 v1/v2 升级标记（§24 口径）
  let note2 = batch2.preservation.unwrap().note.unwrap()
  assert_true(note2.contains("dan_any 产物标记"))
  assert_true(note2.contains("v1/v2 版本标记") == false)
}

///|
/// 无来源外来记录（bili 语义作者/发送时间；验证 Embed 内嵌还原保真）
fn foreign_batch() -> @v3.DanmakuBundle {
  let data : @v3.Danmaku = {
    time: Some({ position_ms: 5000U, duration_ms: None }),
    author: Some({ id: Some({ domain: "bili", id: "midhash-x" }) }),
    classification: Some({ tags: [] }),
    appearance: Some({
      placement: @v3.PLACEMENT_TOP,
      font: Some({ size_px: Some(28U), color_argb: Some(255U), opacity: None, gradient: None, bold: None }),
    }),
    content: Some({ body: @v3.DanmakuContent_Body::Text("外来弹幕") }),
    send_time: Some({ seconds: 1672574400L, nanos: 0 }),
  }
  {
    records: [
      { id: "foreign-1", data: Some(data), content_digest: Some(@digest.semantic_digest(data)) },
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
test "反向转换器：无来源记录 Embed 内嵌 → 重导入无损还原" {
  let transformer : &@adapter_api.DanmakuTransformer = @json.BahaJsonTransformer::new()
  let out = transformer.export_bytes(foreign_batch())
  let root = @jsonlib.parse(@utf8.decode(out.clamped_view()))
  guard! root is @jsonlib.Json::Object(m)
  guard! m.get("data") is Some(@jsonlib.Json::Object(data))
  guard! data.get("danmu") is Some(@jsonlib.Json::Array(arr))
  guard! arr[0] is @jsonlib.Json::Object(c0)
  guard! c0.get("dan_any") is Some(@jsonlib.Json::String(embedded))
  assert_true(embedded != "lossy")
  assert_true(embedded.length() > 20)
  // 颜色补零验证
  guard! c0.get("color") is Some(@jsonlib.Json::String(col))
  assert_eq(col, "#0000FF")
  // 重导入：无损还原
  let adapter : &@adapter_api.DanmakuAdapter = @json.BahaJsonAdapter::new()
  let idp : &@identity.RecordIdProvider = @identity.DeterministicRecordIdProvider::new(
    1764312000000L,
  )
  let batch2 = adapter.import_bytes(out, idp)
  assert_eq(batch2.records.length(), 1)
  let r = batch2.records[0]
  assert_eq(r.id, "foreign-1")
  assert_eq(r.content_digest.unwrap(), foreign_batch().records[0].content_digest.unwrap())
  let d = r.data.unwrap()
  assert_eq(d.author.unwrap().id.unwrap(), { domain: "bili", id: "midhash-x" })
  assert_eq(d.send_time.unwrap().seconds, 1672574400L)
  let o = batch2.origins[0]
  assert_eq(o.fidelity.unwrap().semantic_fidelity, @v3.FIDELITY_EXACT_SEMANTIC)
  assert_true(o.fidelity.unwrap().note.unwrap().contains("内嵌无损还原"))
  assert_true(@dan_any.is_restored_origin(o))
  assert_true(o.source_danmaku is None)
  assert_true(o.source_author is None)
  assert_true(@json_ext.read_platform_id(o) is None)
  assert_eq(
    o.id,
    @identity.origin_id_v1(
      "baha",
      danmaku_id="restored:foreign-1",
      author_id="anonymous",
    ),
  )
  assert_eq(batch2.attachments[0].data, out)
  assert_eq(@validation.validate_record(r).length(), 0)
}

///|
test "反向转换器：Lossy 导出 → 重导入返回 LossyReimportRejected" {
  let transformer : &@adapter_api.DanmakuTransformer = @json.BahaJsonTransformer::with_options(
    @adapter_api.ExportEmbedPolicy::Lossy,
  )
  let out = transformer.export_bytes(foreign_batch())
  let root = @jsonlib.parse(@utf8.decode(out.clamped_view()))
  guard! root is @jsonlib.Json::Object(m)
  guard! m.get("data") is Some(@jsonlib.Json::Object(data))
  guard! data.get("danmu") is Some(@jsonlib.Json::Array(arr))
  guard! arr[0] is @jsonlib.Json::Object(c0)
  guard! c0.get("dan_any") is Some(@jsonlib.Json::String(dv))
  assert_eq(dv, "lossy")
  let adapter : &@adapter_api.DanmakuAdapter = @json.BahaJsonAdapter::new()
  let idp : &@identity.RecordIdProvider = @identity.DeterministicRecordIdProvider::new(
    1764312000000L,
  )
  let msg = Ref("")
  let raised = Ref(false)
  let r : Result[Unit, Error] = try {
    ignore(adapter.import_bytes(out, idp))
    Ok(())
  } catch {
    e => {
      match e {
        @adapter_api.AdapterError::LossyReimportRejected(mm) => {
          raised.val = true
          msg.val = mm
        }
        _ => ()
      }
      Ok(())
    }
  }
  let _ = r
  assert_true(raised.val)
  assert_true(msg.val.contains("有损转换产物不允许反向还原"))
}

///|
test "反向转换器：内嵌数据被篡改 → 摘要校验拒绝" {
  let transformer : &@adapter_api.DanmakuTransformer = @json.BahaJsonTransformer::new()
  let out = @utf8.decode(transformer.export_bytes(foreign_batch()).clamped_view())
  let needle = "\"dan_any\":\""
  let start = find_sub(out, needle).unwrap() + needle.length()
  let tampered = out[:start].to_owned() + "b" + out[start + 1:].to_owned()
  let adapter : &@adapter_api.DanmakuAdapter = @json.BahaJsonAdapter::new()
  let idp : &@identity.RecordIdProvider = @identity.DeterministicRecordIdProvider::new(
    1764312000000L,
  )
  let reason = Ref("")
  let raised = Ref(false)
  let r : Result[Unit, Error] = try {
    ignore(adapter.import_bytes(@utf8.encode(tampered), idp))
    Ok(())
  } catch {
    e => {
      match e {
        @adapter_api.AdapterError::MalformedInput(mm) => {
          raised.val = true
          reason.val = mm
        }
        _ => ()
      }
      Ok(())
    }
  }
  let _ = r
  assert_true(raised.val)
  assert_true(reason.val.contains("dan_any"))
}

///|
test "反向转换器：dan_any 字段非字符串 → MalformedInput" {
  let sample = "{\"data\":{\"danmu\":[{\"sn\":8001,\"text\":\"文本\",\"time\":55,\"color\":\"#FFFFFF\",\"size\":1,\"position\":0,\"userid\":\"abc\",\"dan_any\":123}]}}"
  let adapter : &@adapter_api.DanmakuAdapter = @json.BahaJsonAdapter::new()
  let idp : &@identity.RecordIdProvider = @identity.DeterministicRecordIdProvider::new(
    1764312000000L,
  )
  let raised = Ref(false)
  let r : Result[Unit, Error] = try {
    ignore(adapter.import_bytes(@utf8.encode(sample), idp))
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
/// v1/v2 升级产物样本：根级 danuni tip + 干净行 + 运行时检出有损行（坏时间）
fn upgrade_sample() -> String {
  "{\"danuni\":{\"meassage\":\"Converted by DanUni!\",\"version\":\"JS/TS dan-any (v2.0.0)\",\"data\":\"35412\"},\"data\":{\"danmu\":[{\"sn\":111,\"text\":\"干净行\",\"time\":55,\"color\":\"#FFFFFF\",\"size\":1,\"position\":0,\"userid\":\"a\"},{\"sn\":222,\"text\":\"坏时间行\",\"time\":\"x\",\"color\":\"#FFFFFF\",\"size\":1,\"position\":0,\"userid\":\"b\"}]}}"
}

///|
test "v1/v2 升级标记：仅运行时检出有损的记录带显式 lossy 标记 + 重导入拒绝" {
  let adapter : &@adapter_api.DanmakuAdapter = @json.BahaJsonAdapter::new()
  let idp : &@identity.RecordIdProvider = @identity.DeterministicRecordIdProvider::new(
    1764312000000L,
  )
  let batch = adapter.import_bytes(@utf8.encode(upgrade_sample()), idp)
  assert_eq(batch.records.length(), 2)
  for o in batch.origins {
    assert_true(o.extensions.iter().any(e => e.payload_type == "dan_any.upgrade.tip"))
  }
  assert_eq(@json_ext.origin_fidelity(batch.origin_metas, batch.origins[0]).unwrap().semantic_fidelity, @v3.FIDELITY_EXACT_SEMANTIC)
  assert_eq(@json_ext.origin_fidelity(batch.origin_metas, batch.origins[1]).unwrap().semantic_fidelity, @v3.FIDELITY_PARTIAL)
  let transformer : &@adapter_api.DanmakuTransformer = @json.BahaJsonTransformer::new()
  let out = transformer.export_bytes(batch)
  let root = @jsonlib.parse(@utf8.decode(out.clamped_view()))
  guard! root is @jsonlib.Json::Object(m)
  guard! m.get("data") is Some(@jsonlib.Json::Object(data))
  guard! data.get("danmu") is Some(@jsonlib.Json::Array(arr))
  guard! arr[0] is @jsonlib.Json::Object(c0)
  assert_true(c0.get("dan_any") is None)
  guard! arr[1] is @jsonlib.Json::Object(c1)
  guard! c1.get("dan_any") is Some(@jsonlib.Json::String(dv))
  assert_eq(dv, "lossy")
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
test "原生 baha 行（无版本标记）运行时检出有损 → 导出不带 lossy 标记" {
  let adapter : &@adapter_api.DanmakuAdapter = @json.BahaJsonAdapter::new()
  let idp : &@identity.RecordIdProvider = @identity.DeterministicRecordIdProvider::new(
    1764312000000L,
  )
  let native = "{\"data\":{\"danmu\":[{\"sn\":7,\"text\":\"坏时间\",\"time\":\"x\",\"color\":\"#FFFFFF\",\"size\":1,\"position\":0,\"userid\":\"a\"}]}}"
  let batch = adapter.import_bytes(@utf8.encode(native), idp)
  assert_eq(@json_ext.origin_fidelity(batch.origin_metas, batch.origins[0]).unwrap().semantic_fidelity, @v3.FIDELITY_PARTIAL)
  assert_true(
    batch.origins[0].extensions.iter().all(e => e.payload_type != "dan_any.upgrade.tip"),
  )
  let transformer : &@adapter_api.DanmakuTransformer = @json.BahaJsonTransformer::new()
  let out = transformer.export_bytes(batch)
  let root = @jsonlib.parse(@utf8.decode(out.clamped_view()))
  guard! root is @jsonlib.Json::Object(m)
  guard! m.get("data") is Some(@jsonlib.Json::Object(data))
  guard! data.get("danmu") is Some(@jsonlib.Json::Array(arr))
  guard! arr[0] is @jsonlib.Json::Object(c0)
  assert_true(c0.get("dan_any") is None)
}

///|
test "原始字节可从 bundle 附件逐字节恢复" {
  let adapter : &@adapter_api.DanmakuAdapter = @json.BahaJsonAdapter::new()
  let idp : &@identity.RecordIdProvider = @identity.DeterministicRecordIdProvider::new(
    1764312000000L,
  )
  let original = sample_main()
  let bytes = @utf8.encode(original)
  let batch = adapter.import_bytes(bytes, idp)
  // 与 sha256 校验 + 字节还原（EXACT_BYTE 的实证）
  let att = batch.attachments[0]
  assert_eq(att.data, bytes)
  let digest = @crypto.sha256(bytes)
  assert_eq(att.sha256, Bytes::from_array(digest))
  assert_eq(@utf8.decode(att.data.clamped_view()), original)
}

///|
/// 编辑过时间/位置/字号的记录（来源扩展原始值与标准语义不一致）导出校验
fn edited_batch() -> @v3.DanmakuBundle {
  let data : @v3.Danmaku = {
    // 12349ms：最近 100ms 舍入 = 123（v2 截断同为 123）；12350ms 才是半值分界
    time: Some({ position_ms: 12350U, duration_ms: None }),
    author: Some({ id: Some({ domain: "baha", id: "editor" }) }),
    classification: Some({ tags: [] }),
    appearance: Some({
      placement: @v3.PLACEMENT_BOTTOM,
      font: Some({ size_px: Some(28U), color_argb: Some(16711680U), opacity: None, gradient: None, bold: None }),
    }),
    content: Some({ body: @v3.DanmakuContent_Body::Text("编辑过") }),
    send_time: None,
  }
  {
    records: [
      { id: "9", data: Some(data), content_digest: Some(@digest.semantic_digest(data)) },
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
test "导出 time 半值远离零舍入（v2 截断的修复点）" {
  let transformer : &@adapter_api.DanmakuTransformer = @json.BahaJsonTransformer::new()
  let out = transformer.export_bytes(edited_batch())
  let root = @jsonlib.parse(@utf8.decode(out.clamped_view()))
  guard! root is @jsonlib.Json::Object(m)
  guard! m.get("data") is Some(@jsonlib.Json::Object(data))
  guard! data.get("danmu") is Some(@jsonlib.Json::Array(arr))
  guard! arr[0] is @jsonlib.Json::Object(c0)
  // 12350ms → 124（v2 ~~(12350/100)=123，会截断丢 50ms）
  guard! c0.get("time") is Some(@jsonlib.Json::Number(t, ..))
  assert_eq(t, 124.0)
  // 无来源记录：size/position 由标准语义推导（28px→2、BOTTOM→2）
  guard! c0.get("size") is Some(@jsonlib.Json::Number(sz, ..))
  assert_eq(sz, 2.0)
  guard! c0.get("position") is Some(@jsonlib.Json::Number(p, ..))
  assert_eq(p, 2.0)
  guard! c0.get("userid") is Some(@jsonlib.Json::String(u))
  assert_eq(u, "editor")
  // 记录 id 为纯数字 → sn 回退该值
  guard! c0.get("sn") is Some(@jsonlib.Json::Number(sn, ..))
  assert_eq(sn, 9.0)
  // 无来源 → Embed 内嵌
  guard! c0.get("dan_any") is Some(@jsonlib.Json::String(_))
}

///|
test "导出：来源扩展原始值与标准语义冲突时以标准语义为准" {
  // 原生导入后改写标准语义（模拟编辑器改动），扩展仍是旧值
  let adapter : &@adapter_api.DanmakuAdapter = @json.BahaJsonAdapter::new()
  let idp : &@identity.RecordIdProvider = @identity.DeterministicRecordIdProvider::new(
    1764312000000L,
  )
  let batch = adapter.import_bytes(@utf8.encode(sample_main()), idp)
  // 改写记录 0：position 0→2（底部）、size 24→28
  let r0 = batch.records[0]
  let d0 = r0.data.unwrap()
  d0.appearance.unwrap().placement = @v3.PLACEMENT_BOTTOM
  d0.appearance.unwrap().font.unwrap().size_px = Some(28U)
  let transformer : &@adapter_api.DanmakuTransformer = @json.BahaJsonTransformer::new()
  let out = transformer.export_bytes(batch)
  let root = @jsonlib.parse(@utf8.decode(out.clamped_view()))
  guard! root is @jsonlib.Json::Object(m)
  guard! m.get("data") is Some(@jsonlib.Json::Object(data))
  guard! data.get("danmu") is Some(@jsonlib.Json::Array(arr))
  guard! arr[0] is @jsonlib.Json::Object(c0)
  guard! c0.get("position") is Some(@jsonlib.Json::Number(p0, ..))
  assert_eq(p0, 2.0)
  guard! c0.get("size") is Some(@jsonlib.Json::Number(sz0, ..))
  assert_eq(sz0, 2.0)
}

// ---------------------------------------------------------------------------
// 真实样本回归（2026-11-28 实测 v1 端点 GET api.gamer.com.tw/anime/v1/danmu.php
// ?videoSn=16125&geo=TW,HK，3001 条样本存档于仓库外 baha-research/samples/）。
// 本 fixture 取**官方 12 色调色板每种颜色各一条**的真实数据（其中 3 色以 "00" 开头，
// 正是 v2 未补零 bug 的雷区），覆盖三档 size、三种 position、time=0 与非 100ms 整数倍。
// userid 按原字符集/长度分布替换为等长合成名，其余字段为实测原值。
// ---------------------------------------------------------------------------

///|
fn real_sample_12colors() -> String {
  "{\"data\": {\"danmu\": [{\"text\": \"Link Start!\", \"color\": \"#0036FA\", \"size\": 1, \"position\": 0, \"time\": 1585, \"sn\": 19751606, \"userid\": \"uvzd9vntr\"}, {\"text\": \"簽6.3\", \"color\": \"#00C3FC\", \"size\": 2, \"position\": 1, \"time\": 12, \"sn\": 39778549, \"userid\": \"u_cje3ocsd\"}, {\"text\": \"檔案下載中\", \"color\": \"#00FF91\", \"size\": 2, \"position\": 2, \"time\": 1537, \"sn\": 18835742, \"userid\": \"u4j3wv\"}, {\"text\": \"5刷\", \"color\": \"#A7FE39\", \"size\": 1, \"position\": 0, \"time\": 110, \"sn\": 34305898, \"userid\": \"u3jfvkhni\"}, {\"text\": \"刷刷刷\", \"color\": \"#B538FA\", \"size\": 1, \"position\": 0, \"time\": 48, \"sn\": 18567094, \"userid\": \"u6ka\"}, {\"text\": \"三十八刷路過（耶\", \"color\": \"#BEBEBE\", \"size\": 1, \"position\": 0, \"time\": 6, \"sn\": 23127992, \"userid\": \"umagzua37\"}, {\"text\": \"2021/6/1\", \"color\": \"#FDE53D\", \"size\": 1, \"position\": 0, \"time\": 51, \"sn\": 20037310, \"userid\": \"ubzbvuiklo\"}, {\"text\": \"8刷簽到\", \"color\": \"#FF0026\", \"size\": 1, \"position\": 0, \"time\": 0, \"sn\": 29700121, \"userid\": \"ulzj5r2yp\"}, {\"text\": \"七十三刷路過（太閒）\", \"color\": \"#FF02D3\", \"size\": 1, \"position\": 0, \"time\": 8, \"sn\": 23127758, \"userid\": \"umagzua37\"}, {\"text\": \"感謝巴哈上了♡\", \"color\": \"#FF9496\", \"size\": 1, \"position\": 1, \"time\": 35, \"sn\": 15369921, \"userid\": \"ud0v7ldrmgzr\"}, {\"text\": \"四刷\", \"color\": \"#FF9625\", \"size\": 1, \"position\": 0, \"time\": 80, \"sn\": 22429512, \"userid\": \"un2siq\"}, {\"text\": \"五刷....\", \"color\": \"#FFFFFF\", \"size\": 1, \"position\": 0, \"time\": 0, \"sn\": 15714693, \"userid\": \"ubzczaauxz\"}], \"totalCount\": 12}}"
}

///|
test "真实样本回归：官方 12 色全部补零往返 + 三档 size + 三种 position" {
  let adapter : &@adapter_api.DanmakuAdapter = @json.BahaJsonAdapter::with_media_id("16125")
  let idp : &@identity.RecordIdProvider = @identity.DeterministicRecordIdProvider::new(
    1764312000000L,
  )
  let batch = adapter.import_bytes(@utf8.encode(real_sample_12colors()), idp)
  assert_eq(batch.records.length(), 12)
  for r in batch.records {
    assert_eq(@validation.validate_record(r).length(), 0)
  }
  // 三种 position 均映射正确
  let placements = batch.records.map(r => r.data.unwrap().appearance.unwrap().placement)
  assert_true(placements.contains(@v3.PLACEMENT_SCROLL_RTL))
  assert_true(placements.contains(@v3.PLACEMENT_TOP))
  assert_true(placements.contains(@v3.PLACEMENT_BOTTOM))
  // 本 fixture 按颜色挑选，实测这 12 条只含 size 1/2（size 0 → 16px 由 sample_main 覆盖）
  let sizes = batch.records.map(r => r.data.unwrap().appearance.unwrap().font.unwrap().size_px.unwrap())
  assert_true(sizes.contains(24U))
  assert_true(sizes.contains(28U))
  // 导出：全部颜色必须补零回 6 位（v2 会把 #0036FA 输出成 #36FA）
  let transformer : &@adapter_api.DanmakuTransformer = @json.BahaJsonTransformer::new()
  let out = transformer.export_bytes(batch)
  let root = @jsonlib.parse(@utf8.decode(out.clamped_view()))
  guard! root is @jsonlib.Json::Object(m)
  guard! m.get("data") is Some(@jsonlib.Json::Object(data))
  guard! data.get("danmu") is Some(@jsonlib.Json::Array(arr))
  assert_eq(arr.length(), 12)
  let expected_colors = [
    "#0036FA", "#00C3FC", "#00FF91", "#A7FE39", "#B538FA", "#BEBEBE", "#FDE53D", "#FF0026",
    "#FF02D3", "#FF9496", "#FF9625", "#FFFFFF",
  ]
  for i in 0..<12 {
    guard! arr[i] is @jsonlib.Json::Object(ci)
    guard! ci.get("color") is Some(@jsonlib.Json::String(coli))
    assert_eq(coli, expected_colors[i])
    // 长度恒 7（"#" + 6 位）——这是 v2 bug 的直接防线
    assert_eq(coli.length(), 7)
  }
  // 往返 digest 全部一致
  let batch2 = adapter.import_bytes(out, idp)
  assert_eq(batch2.records.length(), 12)
  for i in 0..<12 {
    assert_eq(batch2.records[i].content_digest.unwrap(), batch.records[i].content_digest.unwrap())
  }
  // 普通集数（12 条 << 3001）不应报截断 note
  assert_true(batch.preservation.unwrap().note.unwrap().contains("硬上限") == false)
}

///|
test "真实样本回归：含换行符的文本原样保留（不 trim / 不规范化）" {
  // 实测该集存在含换行的弹幕（纵向排列的「卡 塔 麗 娜」式），换行是内容语义的一部分
  let sample = "{\"data\":{\"danmu\":[{\"text\":\"卡\\n塔\\n麗\\n娜\",\"color\":\"#B538FA\",\"size\":2,\"position\":2,\"time\":0,\"sn\":17337143,\"userid\":\"Yahiro\"}],\"totalCount\":1}}"
  let adapter : &@adapter_api.DanmakuAdapter = @json.BahaJsonAdapter::new()
  let idp : &@identity.RecordIdProvider = @identity.DeterministicRecordIdProvider::new(
    1764312000000L,
  )
  let batch = adapter.import_bytes(@utf8.encode(sample), idp)
  assert_eq(batch.records.length(), 1)
  guard! batch.records[0].data.unwrap().content.unwrap().body is @v3.DanmakuContent_Body::Text(t)
  assert_true(t.contains("\u{0a}"))
  assert_eq(t.length(), 7) // 4 个汉字 + 3 个换行符
  // 导出原样带回
  let transformer : &@adapter_api.DanmakuTransformer = @json.BahaJsonTransformer::new()
  let out = transformer.export_bytes(batch)
  let root = @jsonlib.parse(@utf8.decode(out.clamped_view()))
  guard! root is @jsonlib.Json::Object(m)
  guard! m.get("data") is Some(@jsonlib.Json::Object(data))
  guard! data.get("danmu") is Some(@jsonlib.Json::Array(arr))
  guard! arr[0] is @jsonlib.Json::Object(c0)
  guard! c0.get("text") is Some(@jsonlib.Json::String(t0))
  assert_eq(t0, t)
}

///|
test "3001 硬上限：仅官方源导入时提示，不波及 dan-any 产物" {
  let adapter : &@adapter_api.DanmakuAdapter = @json.BahaJsonAdapter::new()
  let idp : &@identity.RecordIdProvider = @identity.DeterministicRecordIdProvider::new(
    1764312000000L,
  )
  let row = "{\"text\":\"x\",\"color\":\"#FFFFFF\",\"size\":1,\"position\":0,\"time\":0,\"sn\":1,\"userid\":\"a\"}"
  // (1) 官方源原始数据（无 danuni 标记）+ totalCount=3001 → 记截断 note
  let capped = "{\"data\":{\"danmu\":[" + row + "],\"totalCount\":3001}}"
  let batch = adapter.import_bytes(@utf8.encode(capped), idp)
  let note = batch.preservation.unwrap().note.unwrap()
  assert_true(note.contains("硬上限"))
  assert_true(note.contains("可能被截断"))
  assert_true(note.contains("3001"))
  // (2) 官方源普通集数（未达上限）→ 不报该 note
  let normal = "{\"data\":{\"danmu\":[" + row + "],\"totalCount\":1}}"
  let batch2 = adapter.import_bytes(@utf8.encode(normal), idp)
  assert_true(batch2.preservation.unwrap().note.unwrap().contains("硬上限") == false)
  // (3) dan-any v3 自身产物：即使 totalCount 恰好 3001，也不受官方源限制
  let v3_tip = "\"dan_any\":{\"client\":\"dan-any\",\"impl\":\"mbt\",\"version\":\"0.1.0\",\"transformer\":\"dan_any.transformer.baha-json\",\"transformer_version\":\"0.1.0\",\"data\":\"16125\"},"
  let own = "{" + v3_tip + "\"data\":{\"danmu\":[" + row + "],\"totalCount\":3001}}"
  let batch3 = adapter.import_bytes(@utf8.encode(own), idp)
  let note3 = batch3.preservation.unwrap().note.unwrap()
  assert_true(note3.contains("硬上限") == false)
  assert_true(note3.contains("可能被截断") == false)
  // (4) v2 升级产物（danuni 标记）同样不受限
  let v2_tip = "\"danuni\":{\"meassage\":\"Converted by DanUni!\",\"version\":\"JS/TS dan-any (v2.0.0)\",\"data\":\"16125\"},"
  let upgraded = "{" + v2_tip + "\"data\":{\"danmu\":[" + row + "],\"totalCount\":3001}}"
  let batch4 = adapter.import_bytes(@utf8.encode(upgraded), idp)
  assert_true(batch4.preservation.unwrap().note.unwrap().contains("硬上限") == false)
}

///|
test "导出 totalCount 恒为真实条数（不受 3001 影响）" {
  // 构造 3002 条无来源记录：dan-any 产物应如实报 3002，不做任何上限裁剪
  let data_base : @v3.Danmaku = {
    time: Some({ position_ms: 1000U, duration_ms: None }),
    author: Some({ id: Some({ domain: "baha", id: "u" }) }),
    classification: Some({ tags: [] }),
    appearance: Some({
      placement: @v3.PLACEMENT_SCROLL_RTL,
      font: Some({ size_px: Some(24U), color_argb: Some(16777215U), opacity: None, gradient: None, bold: None }),
    }),
    content: Some({ body: @v3.DanmakuContent_Body::Text("t") }),
    send_time: None,
  }
  let records : Array[@v3.DanmakuRecord] = []
  for i in 0..<3002 {
    records.push({
      id: "r\{i}",
      data: Some(data_base),
      content_digest: Some(@digest.semantic_digest(data_base)),
    })
  }
  let batch : @v3.DanmakuBundle = {
    records,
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
  let transformer : &@adapter_api.DanmakuTransformer = @json.BahaJsonTransformer::new()
  let out = transformer.export_bytes(batch)
  let root = @jsonlib.parse(@utf8.decode(out.clamped_view()))
  guard! root is @jsonlib.Json::Object(m)
  guard! m.get("data") is Some(@jsonlib.Json::Object(d))
  guard! d.get("danmu") is Some(@jsonlib.Json::Array(arr))
  guard! d.get("totalCount") is Some(@jsonlib.Json::Number(tc, ..))
  assert_eq(arr.length(), 3002)
  assert_eq(tc, 3002.0)
}

///|
test "统一契约：原生/恢复/Lossy/Pure/来源顺序无关" {
  let adapter : &@adapter_api.DanmakuAdapter =
    @json.BahaJsonAdapter::with_media_id("35412")
  let transformer : &@adapter_api.DanmakuTransformer =
    @json.BahaJsonTransformer::new()
  let bytes = @utf8.encode(sample_main())
  let idp = @identity.DeterministicRecordIdProvider::new(1700000000000L)
  let bundle = adapter.import_bytes(bytes, idp)
  @contract.assert_bundle_contract(bundle)
  @contract.assert_native_roundtrip(adapter, transformer, bytes)
  @contract.assert_restored_roundtrip(
    adapter,
    transformer,
    @contract.sample_foreign_bundle(),
  )
  let lossy : &@adapter_api.DanmakuTransformer =
    @json.BahaJsonTransformer::with_options(
      @adapter_api.ExportEmbedPolicy::Lossy,
    )
  let pure : &@adapter_api.DanmakuTransformer =
    @json.BahaJsonTransformer::with_options(
      @adapter_api.ExportEmbedPolicy::Pure,
    )
  @contract.assert_lossy_and_pure(
    adapter,
    lossy,
    pure,
    @contract.sample_foreign_bundle(),
  )
  let record = bundle.records[0]
  let native_origin = bundle.origins[0]
  let (restored_origin, _) = @dan_any.build_restored_origin(
    platform=@common.BAHA_PLATFORM,
    format="baha.json",
    adapter_id=@json.BAHA_JSON_ID,
    adapter_version="0.1.0",
    restored=record,
    media_id="35412",
  )
  let foreign_origin = @contract.sample_foreign_bundle().origins[0]
  @contract.assert_origin_order_invariant(
    transformer,
    record,
    native_origin,
    restored_origin,
    foreign_origin,
  )
}

// ---------------------------------------------------------------------------
// 官方源限制 = 纯提示（不要影响超出最小作用域）
// 3001 条取数上限与 60 字节文本上限都是**官方服务端**的限制；弹幕播放器等消费者
// 一律不检查。因此 dan-any 不得据此截断/拆分/拒绝，也不得让提示波及转换行为。
// ---------------------------------------------------------------------------

///|
test "超长文本：仅记提示，内容完整保留不截断不拆分" {
  // 200 个中文字 = 600 字节，远超官方发送端 60 字节上限
  let long_text = "彈" + "幕" + "長" + "度" + "測" + "試"
  let mut text = ""
  for _ in 0..<40 {
    text = text + long_text
  }
  // 40 × 6 = 240 字 = 720 字节
  assert_true(@common.utf8_byte_len(text) > 60)
  let sample = "{\"data\":{\"danmu\":[{\"text\":\"" + text + "\",\"color\":\"#FFFFFF\",\"size\":1,\"position\":0,\"time\":100,\"sn\":12345,\"userid\":\"abc\"}],\"totalCount\":1}}"
  let adapter : &@adapter_api.DanmakuAdapter = @json.BahaJsonAdapter::new()
  let idp : &@identity.RecordIdProvider = @identity.DeterministicRecordIdProvider::new(
    1764312000000L,
  )
  let batch = adapter.import_bytes(@utf8.encode(sample), idp)
  // 未被丢弃、未被拆分：仍是 1 条完整记录
  assert_eq(batch.records.length(), 1)
  guard! batch.records[0].data.unwrap().content.unwrap().body is @v3.DanmakuContent_Body::Text(t)
  assert_eq(t, text)
  assert_eq(@common.utf8_byte_len(t), @common.utf8_byte_len(text))
  // 不是损失：内容语义完整 → EXACT_SEMANTIC，且无 text 相关 FieldLoss
  assert_eq(@json_ext.origin_fidelity(batch.origin_metas, batch.origins[0]).unwrap().semantic_fidelity, @v3.FIDELITY_EXACT_SEMANTIC)
  assert_true(
    batch.preservation.unwrap().field_losses.iter().all(l => !l.field_path.contains("text")),
  )
  // 只有提示，且措辞明确不影响转换
  let note = batch.preservation.unwrap().note.unwrap()
  assert_true(note.contains("超过官方发送端"))
  assert_true(note.contains("未截断"))
  // 通过语义验证（长文本不违反 core 校验）
  assert_eq(@validation.validate_record(batch.records[0]).length(), 0)
  // 导出：全文原样写出，不被截断
  let transformer : &@adapter_api.DanmakuTransformer = @json.BahaJsonTransformer::new()
  let out = transformer.export_bytes(batch)
  let root = @jsonlib.parse(@utf8.decode(out.clamped_view()))
  guard! root is @jsonlib.Json::Object(m)
  guard! m.get("data") is Some(@jsonlib.Json::Object(d))
  guard! d.get("danmu") is Some(@jsonlib.Json::Array(arr))
  guard! arr[0] is @jsonlib.Json::Object(c0)
  guard! c0.get("text") is Some(@jsonlib.Json::String(t0))
  assert_eq(t0, text)
}

///|
test "超长文本提示的适用范围：dan-any 产物同样不改变行为" {
  // v3 自身产物 + 超长文本（模拟跨格式迁入的长弹幕）：照常完整保留
  let mut text = ""
  for _ in 0..<30 {
    text = text + "長い弾幕"
  }
  assert_true(@common.utf8_byte_len(text) > 60)
  let tip = "\"dan_any\":{\"client\":\"dan-any\",\"impl\":\"mbt\",\"version\":\"0.1.0\",\"transformer\":\"dan_any.transformer.baha-json\",\"transformer_version\":\"0.1.0\",\"data\":\"1\"},"
  let sample = "{" + tip + "\"data\":{\"danmu\":[{\"text\":\"" + text + "\",\"color\":\"#FFFFFF\",\"size\":1,\"position\":0,\"time\":100,\"sn\":999,\"userid\":\"abc\"}],\"totalCount\":1}}"
  let adapter : &@adapter_api.DanmakuAdapter = @json.BahaJsonAdapter::new()
  let idp : &@identity.RecordIdProvider = @identity.DeterministicRecordIdProvider::new(
    1764312000000L,
  )
  let batch = adapter.import_bytes(@utf8.encode(sample), idp)
  assert_eq(batch.records.length(), 1)
  guard! batch.records[0].data.unwrap().content.unwrap().body is @v3.DanmakuContent_Body::Text(t)
  assert_eq(t, text)
  assert_eq(@json_ext.origin_fidelity(batch.origin_metas, batch.origins[0]).unwrap().semantic_fidelity, @v3.FIDELITY_EXACT_SEMANTIC)
}

///|
test "真实入口边界：超大时间不回绕 + UInt32 上限导出舍入与字号阈值" {
  let adapter : &@adapter_api.DanmakuAdapter = @json.BahaJsonAdapter::new()
  let idp : &@identity.RecordIdProvider = @identity.DeterministicRecordIdProvider::new(
    1764312000000L,
  )
  let sample = "{\"data\":{\"danmu\":[{\"sn\":1,\"text\":\"最大合法\",\"time\":42949672,\"color\":\"#FFFFFF\",\"size\":0,\"position\":0,\"userid\":\"a\"},{\"sn\":2,\"text\":\"超uint32\",\"time\":42949673,\"color\":\"#FFFFFF\",\"size\":1,\"position\":1,\"userid\":\"b\"},{\"sn\":3,\"text\":\"int64上限\",\"time\":\"9223372036854775807\",\"color\":\"#FFFFFF\",\"size\":2,\"position\":2,\"userid\":\"c\"}],\"totalCount\":3}}"
  let batch = adapter.import_bytes(@utf8.encode(sample), idp)
  assert_eq(batch.records.length(), 3)
  assert_eq(batch.records[0].data.unwrap().time.unwrap().position_ms, 4294967200U)
  assert_true(batch.records[1].data.unwrap().time is None)
  assert_true(batch.records[2].data.unwrap().time is None)
  let losses = batch.preservation.unwrap().field_losses
  assert_true(losses.iter().any(l => l.field_path == "[1].time" && l.reason.contains("42949673")))
  assert_true(losses.iter().any(l => l.field_path == "[2].time" && l.reason.contains("9223372036854775807")))
  // 导出端：UInt32 上限 position_ms 最近 100ms 舍入到 42949673 + 字号阈值分界
  let make_rec = fn(id : String, pos_ms : UInt32, size_px : UInt32) -> @v3.DanmakuRecord {
    let data : @v3.Danmaku = {
      time: Some({ position_ms: pos_ms, duration_ms: None }),
      author: Some({ id: Some({ domain: "baha", id: "u" }) }),
      classification: Some({ tags: [] }),
      appearance: Some({
        placement: @v3.PLACEMENT_SCROLL_RTL,
        font: Some({ size_px: Some(size_px), color_argb: Some(0xFFFFFFFFU), opacity: None, gradient: None, bold: None }),
      }),
      content: Some({ body: @v3.DanmakuContent_Body::Text(id) }),
      send_time: None,
    }
    { id, data: Some(data), content_digest: Some(@digest.semantic_digest(data)) }
  }
  let export_batch : @v3.DanmakuBundle = {
    records: [
      make_rec("10", 4294967295U, 20U),
      make_rec("11", 4294967249U, 21U),
      make_rec("12", 4294967250U, 26U),
      make_rec("13", 0U, 27U),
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
  let transformer : &@adapter_api.DanmakuTransformer = @json.BahaJsonTransformer::new()
  let out = transformer.export_bytes(export_batch)
  let root = @jsonlib.parse(@utf8.decode(out.clamped_view()))
  guard! root is @jsonlib.Json::Object(m)
  guard! m.get("data") is Some(@jsonlib.Json::Object(d))
  guard! d.get("danmu") is Some(@jsonlib.Json::Array(arr))
  assert_eq(arr.length(), 4)
  let expect : Array[(Double, Double)] = [
    (42949673.0, 0.0),
    (42949672.0, 1.0),
    (42949673.0, 1.0),
    (0.0, 2.0),
  ]
  for i in 0..<4 {
    guard! arr[i] is @jsonlib.Json::Object(ci)
    guard! ci.get("time") is Some(@jsonlib.Json::Number(ti, ..))
    guard! ci.get("size") is Some(@jsonlib.Json::Number(si, ..))
    assert_eq(ti, expect[i].0)
    assert_eq(si, expect[i].1)
  }
}

///|
fn find_sub(s : String, needle : String) -> Int? {
  let n = needle.length()
  let limit = s.length() - n
  let mut i = 0
  while i <= limit {
    let mut ok = true
    let mut k = 0
    while k < n {
      if s.get_char(i + k) != needle.get_char(k) {
        ok = false
        break
      }
      k += 1
    }
    if ok {
      return Some(i)
    }
    i += 1
  }
  None
}
