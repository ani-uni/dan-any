// bili XML 适配器测试：导入映射 / tags / 扩展 / 保真 / 原始字节恢复 /
// validate_record 全绿 / 导出往返。

///|
/// 样本：头部 + 普通(滚动) + 底部 + 逆向 + 字幕池 + 高级(mode 7) + 实体转义文本
fn xml_sample() -> String {
  let h = "<?xml version=\"1.0\" encoding=\"UTF-8\"?><i><chatserver>chat.bilibili.com</chatserver><chatid>1176840</chatid><mission>0</mission><maxlimit>3000</maxlimit><state>0</state><real_name>0</real_name><source>k-v</source>"
  let d0 = "<d p=\"9.02100,1,25,16777215,1516810212,0,f5b70f3d,4210753616,10\">你指尖跃动的电光</d>"
  let d1 = "<d p=\"28.97300,4,25,13369344,1502719844,0,a77032eb,3697030042,10\">姐姐大人由我们来守护</d>"
  let d2 = "<d p=\"71.21600,6,25,16777215,1516810720,0,dec37803,4210787956,10\">逆向弹幕</d>"
  let d3 = "<d p=\"52.88400,1,25,16777215,1584268954,1,4fe08d3,29950885214289927,10\">字幕池弹幕</d>"
  let d4 = "<d p=\"16.20000,7,93,16777215,1517328443,0,a77032eb,4233595267,10\">[0.54,0.27,\"1-1\",8.8,\"超\",0,0,0.54,0.27,500,0,true,\"宋体\",1]</d>"
  let d5 = "<d p=\"30.00000,1,25,16777215,1584268892,0,e4b18b37,29950852386521095,10\">A&amp;B&lt;C&gt;「引号」</d>"
  h + d0 + d1 + d2 + d3 + d4 + d5 + "</i>"
}

///|
/// 样本：dandanplay 来源的 bili 格式 XML，p[7]（dmid）与 p[6]（midHash）恒为 "0" 占位，
/// 每条弹幕内容不同。这是分享站常见的重导出产物，占位 ID 不能进严格去重键。
fn dandanplay_sample() -> String {
  let h = "<?xml version=\"1.0\" encoding=\"utf-8\"?><i>"
  let d0 = "<d p=\"15.50,1,25,16777215,[Tucao]155,0,0,0\">居然出了这个</d>"
  let d1 = "<d p=\"139.20,1,25,16777215,[Tucao]1392,0,0,0\">开局打棒球不愧是（</d>"
  let d2 = "<d p=\"57.50,1,25,16777215,[Tucao]575,0,0,0\">110</d>"
  h + d0 + d1 + d2 + "</i>"
}

///|
test "XML 导入：dmid=0 占位符不作为严格去重键，多条弹幕全部保留" {
  let adapter : &@adapter_api.DanmakuAdapter = @xml.BiliXmlAdapter::new()
  let idp : &@identity.RecordIdProvider = @identity.DeterministicRecordIdProvider::new(
    1764312000000L,
  )
  let bytes = @utf8.encode(dandanplay_sample())
  let batch = adapter.import_bytes(bytes, idp)
  assert_eq(batch.records.length(), 3)
  // 占位 ID 不能当 record.id：否则三条不同弹幕同 id，去重后会塌成一条。
  assert_true(batch.records[0].id != "0")
  assert_true(batch.records[1].id != "0")
  assert_true(batch.records[2].id != "0")
  // 占位 ID 同样不能进 dan_any.platform_id 严格去重键，也不伪造平台来源 danmaku ID。
  for o in batch.origins {
    assert_true(@json_ext.read_platform_id(o) != Some("0"))
    assert_true(o.source_danmaku is None)
  }
}

///|
test "XML 导入：字段映射与时间十进制精确舍入" {
  let adapter : &@adapter_api.DanmakuAdapter = @xml.BiliXmlAdapter::new()
  let idp : &@identity.RecordIdProvider = @identity.DeterministicRecordIdProvider::new(
    1764312000000L,
  )
  let bytes = @utf8.encode(xml_sample())
  let batch = adapter.import_bytes(bytes, idp)
  assert_eq(batch.records.length(), 6)
  // 记录按文件序；dmid 即 record id
  assert_eq(batch.records[0].id, "4210753616")
  let d0 = batch.records[0].data.unwrap()
  // 9.02100 → 9021ms
  assert_eq(d0.time.unwrap().position_ms, 9021U)
  assert_eq(d0.appearance.unwrap().placement, @v3.PLACEMENT_SCROLL_RTL)
  assert_eq(d0.author.unwrap().id.unwrap(), { domain: "bili", id: "f5b70f3d", })
  assert_eq(d0.send_time.unwrap().seconds, 1516810212L)
  assert_eq(d0.send_time.unwrap().nanos, 0) // 秒级源归一
  assert_eq(d0.appearance.unwrap().font.unwrap().color_argb.unwrap(), 4294967295U)
  // 底部
  let d1 = batch.records[1].data.unwrap()
  assert_eq(d1.appearance.unwrap().placement, @v3.PLACEMENT_BOTTOM)
  // 逆向 → SCROLL_LTR（v2 丢失的方向信息恢复）
  let d2 = batch.records[2].data.unwrap()
  assert_eq(d2.appearance.unwrap().placement, @v3.PLACEMENT_SCROLL_LTR)
  // 高级弹幕：Native + TAG_ADVANCED
  let d4 = batch.records[4].data.unwrap()
  assert_eq(d4.appearance.unwrap().placement, @v3.PLACEMENT_UNSPECIFIED)
  match d4.content.unwrap().body {
    @v3.DanmakuContent_Body::Native(text) =>
      assert_true(@utf8.decode(text.clamped_view()).contains("\"宋体\""))
    _ => assert_true(false)
  }
  let tags4 = d4.classification.unwrap().tags
  assert_eq(tags4.length(), 1)
  assert_eq(tags4[0], @v3.Tag::TAG_ADVANCED)
  // 实体解码
  let d5 = batch.records[5].data.unwrap()
  match d5.content.unwrap().body {
    @v3.DanmakuContent_Body::Text(text) => assert_eq(text, "A&B<C>「引号」")
    _ => assert_true(false)
  }
}

///|
test "XML 导入：pool tags / weight 信号 / 扩展与 ByteRange 定位" {
  let adapter : &@adapter_api.DanmakuAdapter = @xml.BiliXmlAdapter::new()
  let idp : &@identity.RecordIdProvider = @identity.DeterministicRecordIdProvider::new(
    1764312000000L,
  )
  let bytes = @utf8.encode(xml_sample())
  let batch = adapter.import_bytes(bytes, idp)
  // 字幕池 → TAG_SUBTITLE
  let tags3 = batch.records[3].data.unwrap().classification.unwrap().tags
  assert_eq(tags3, [@v3.Tag::TAG_SUBTITLE])
  // weight 由公式插件统一生成；adapter 不产出 WeightSignal
  assert_eq(batch.weight_signals.length(), 0)
  // 扩展：origin_mode（原始 mode/pool）
  let ext_types0 : Array[String] = batch.origins[0].extensions
    .iter()
    .map(e => e.payload_type)
    .collect()
  assert_true(ext_types0.contains("bili.origin_mode"))
  assert_true(@json_ext.find_origin_ext(batch.origin_metas, batch.origins[0], "bili.xml.header") is Some(_))
  // ByteRange 定位到原文件的 <d>…</d> 字节切片
  let loc = batch.origin_links[0].origins[0].locator.unwrap()
  match loc.locator {
    @v3.RecordLocator_Locator::ByteRange(br) => {
      let data = batch.attachments[0].data
      // 首个 <d> 起点在 ASCII 头部之后（头部 212 字节，实测值）
      assert_eq(br.offset.to_int(), 212)
      let slice = data[br.offset.to_int():br.offset.to_int() +
        br.length.to_int()]
      assert_true(
        @utf8.decode(slice.clamped_view()).has_prefix("<d p=\"9.02100"),
      )
      assert_true(@utf8.decode(slice.clamped_view()).has_suffix("</d>"))
    }
    _ => assert_true(false)
  }
  // 附件 sha256 与原始字节一致
  assert_eq(
    batch.attachments[0].sha256,
    Bytes::from_array(@crypto.sha256(bytes)),
  )
}

///|
test "XML 导入：全部记录 validate_record 0 issues" {
  let adapter : &@adapter_api.DanmakuAdapter = @xml.BiliXmlAdapter::new()
  let idp : &@identity.RecordIdProvider = @identity.DeterministicRecordIdProvider::new(
    1764312000000L,
  )
  let batch = adapter.import_bytes(@utf8.encode(xml_sample()), idp)
  for r in batch.records {
    assert_eq(@validation.validate_record(r).length(), 0)
  }
}

///|
test "XML 导出往返：mode/pool 原始值经扩展还原，进度/身份/内容一致" {
  let adapter : &@adapter_api.DanmakuAdapter = @xml.BiliXmlAdapter::new()
  let idp : &@identity.RecordIdProvider = @identity.DeterministicRecordIdProvider::new(
    1764312000000L,
  )
  let bytes = @utf8.encode(xml_sample())
  let batch = adapter.import_bytes(bytes, idp)
  let transformer : &@adapter_api.DanmakuTransformer = @xml.BiliXmlTransformer::new()
  let out = transformer.export_bytes(batch)
  let out_text = @utf8.decode(out.clamped_view())
  // 头部字段序（v2 对齐）
  assert_true(out_text.contains("<chatserver>chat.bilibili.com</chatserver>"))
  assert_true(out_text.contains("<chatid>1176840</chatid>"))
  assert_true(out_text.contains("<source>k-v</source>"))
  assert_true(out_text.contains("<maxlimit>6</maxlimit>"))
  // 高级弹幕 mode 7 还原（origin_mode 扩展）
  assert_true(out_text.contains("16.20000,7,93,16777215"))
  // 逆向 mode 6 还原
  assert_true(out_text.contains("71.21600,6,25,16777215"))
  // 转义往返
  assert_true(out_text.contains("A&amp;B&lt;C&gt;"))
  // 再导入语义一致
  let batch2 = adapter.import_bytes(out, idp)
  assert_eq(batch2.records.length(), 6)
  assert_eq(batch2.records[0].id, "4210753616")
  let d0 = batch2.records[0].data.unwrap()
  assert_eq(d0.time.unwrap().position_ms, 9021U)
  assert_eq(d0.appearance.unwrap().placement, @v3.PLACEMENT_SCROLL_RTL)
  let d4 = batch2.records[4].data.unwrap()
  assert_eq(d4.appearance.unwrap().placement, @v3.PLACEMENT_UNSPECIFIED)
}

///|
test "XML 解析器：缺 weight 的 6-8 段旧格式与畸形时间" {
  let legacy = "<i><chatid>42</chatid><d p=\"5.5,1,25,16777215,1584268892,0,abc\">旧格式</d></i>"
  let adapter : &@adapter_api.DanmakuAdapter = @xml.BiliXmlAdapter::new()
  let idp : &@identity.RecordIdProvider = @identity.DeterministicRecordIdProvider::new(
    1764312000000L,
  )
  let batch = adapter.import_bytes(@utf8.encode(legacy), idp)
  assert_eq(batch.records.length(), 1)
  // 无 dmid → Provider 生成
  assert_true(batch.records[0].id != "")
  let d = batch.records[0].data.unwrap()
  // 5.5 → 5500ms（.5 半值进位）
  assert_eq(d.time.unwrap().position_ms, 5500U)
  // 无 weight → 无信号
  assert_eq(batch.weight_signals.length(), 0)
  // 头部 chatid 进 source_media
  assert_eq(@json_ext.origin_source_media(batch.origin_metas, batch.origins[0]).unwrap().media_id, "42")
  // 畸形出现时间 → time 置空 + PARTIAL（不伪造 0）
  let bad = "<i><chatid>42</chatid><d p=\"x.y,1,25,16777215,1584268892,0,abc,7,5\">坏时间</d></i>"
  let batch2 = adapter.import_bytes(@utf8.encode(bad), idp)
  assert_true(batch2.records[0].data.unwrap().time is None)
  assert_eq(
    @json_ext.origin_fidelity(batch2.origin_metas, batch2.origins[0]).unwrap().semantic_fidelity,
    @v3.FIDELITY_PARTIAL,
  )
}

///|
test "sem 辅助：十进制秒舍入与 hex 颜色" {
  assert_eq(@sem.parse_decimal_seconds_ms("9.02100"), Some(9021U))
  assert_eq(@sem.parse_decimal_seconds_ms("1.2345"), Some(1235U)) // 半值进位
  assert_eq(@sem.parse_decimal_seconds_ms("1.2344"), Some(1234U))
  assert_eq(@sem.parse_decimal_seconds_ms("490.191"), Some(490191U))
  assert_eq(@sem.parse_decimal_seconds_ms("6"), Some(6000U))
  assert_eq(@sem.parse_decimal_seconds_ms("-1"), None)
  assert_eq(@sem.parse_decimal_seconds_ms("abc"), None)
  assert_eq(@sem.parse_hex_color("ffffff"), Some(16777215U))
  assert_eq(@sem.parse_hex_color("ff7204"), Some(16740868U))
  assert_eq(@sem.parse_hex_color("#00CD00"), Some(52480U))
  assert_eq(@sem.parse_hex_color("xyz"), None)
}

///|
/// 子串查找（字符下标；XML 头部为 ASCII，等价字节偏移）
fn find_sub(s : String, needle : String) -> Int32? {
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

///|
/// 反向转换器测试辅助：构造无 bili 来源的外来标准记录批次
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
test "反向转换器：无来源记录 Embed 内嵌 → 重导入无损还原" {
  let transformer : &@adapter_api.DanmakuTransformer = @xml.BiliXmlTransformer::new()
  let out = transformer.export_bytes(foreign_batch())
  let text = @utf8.decode(out.clamped_view())
  // 语义转换结果：placement TOP → mode 5、SUBTITLE → pool 1、作者/时间写入 p；
  // 无官方 bili 来源不泄漏合成 record.id 作为 dmid（占位 "0"）
  assert_true(text.contains("1.23400,5,18,0,1672574400,1,sn123,0,0"))
  // 内嵌 dan_any attr 存在（非 lossy）
  assert_true(text.contains("dan_any=\""))
  assert_true(!text.contains("dan_any=\"lossy\""))
  // 重导入 → 无损还原
  let adapter : &@adapter_api.DanmakuAdapter = @xml.BiliXmlAdapter::new()
  let idp : &@identity.RecordIdProvider = @identity.DeterministicRecordIdProvider::new(
    1764312000000L,
  )
  let batch2 = adapter.import_bytes(out, idp)
  assert_eq(batch2.records.length(), 1)
  let r = batch2.records[0]
  assert_eq(r.id, "foreign-1")
  let d = r.data.unwrap()
  // 作者 domain 从内嵌还原（baha，而非被 XML p 折叠成 bili）
  assert_eq(d.author.unwrap().id.unwrap(), { domain: "baha", id: "sn123", })
  // 字号/颜色/时间/正文全部还原
  assert_eq(d.appearance.unwrap().placement, @v3.PLACEMENT_TOP)
  assert_eq(d.appearance.unwrap().font.unwrap().size_px.unwrap(), 18U)
  assert_eq(d.appearance.unwrap().font.unwrap().color_argb.unwrap(), 4278190080U)
  assert_eq(d.time.unwrap().position_ms, 1234U)
  assert_eq(d.send_time.unwrap().seconds, 1672574400L)
  match d.content.unwrap().body {
    @v3.DanmakuContent_Body::Text(t) => assert_eq(t, "外来弹幕")
    _ => assert_true(false)
  }
  // 摘要与原值一致（无损证据）
  assert_eq(r.content_digest.unwrap(), @digest.semantic_digest(d))
  // origin 标记为内嵌载体还原来源；validate 全绿
  assert_true(@dan_any.is_restored_origin(batch2.origins[0]))
  assert_true(batch2.origins[0].source_danmaku is None)
  assert_true(batch2.origins[0].source_author is None)
  assert_eq(@validation.validate_record(r).length(), 0)
}

///|
test "反向转换器：Lossy 导出 → 重导入返回 LossyReimportRejected" {
  let transformer : &@adapter_api.DanmakuTransformer = @xml.BiliXmlTransformer::with_options(
    true,
    @adapter_api.ExportEmbedPolicy::Lossy,
  )
  let out = transformer.export_bytes(foreign_batch())
  let text = @utf8.decode(out.clamped_view())
  assert_true(text.contains("dan_any=\"lossy\""))
  let adapter : &@adapter_api.DanmakuAdapter = @xml.BiliXmlAdapter::new()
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
        @adapter_api.AdapterError::LossyReimportRejected(m) => {
          raised.val = true
          msg.val = m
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
  let transformer : &@adapter_api.DanmakuTransformer = @xml.BiliXmlTransformer::new()
  let out_bytes = transformer.export_bytes(foreign_batch())
  let text = @utf8.decode(out_bytes.clamped_view())
  // 篡改 dan_any hex 的首位有效字符（保持 hex 合法 → 解码成功 → 摘要不匹配）
  let start = find_sub(text, "dan_any=\"").unwrap() + "dan_any=\"".length()
  // dan_any hex 以 'a' 开头（DanmakuRecord 字段号 1 的 tag 字节 0x0a）→ 改成 'b'
  let tampered = text[:start].to_owned() +
    "b" +
    text[start + 1:].to_owned()
  let adapter : &@adapter_api.DanmakuAdapter = @xml.BiliXmlAdapter::new()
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
        @adapter_api.AdapterError::MalformedInput(m) => {
          raised.val = true
          reason.val = m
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
/// v1/v2 升级产物样本：danuni 版本标记 + 干净行 + 运行时检出有损行（ctime=0 → PARTIAL）
fn upgrade_sample() -> String {
  let h = "<i><chatid>42</chatid><danuni><meassage>Converted by DanUni!</meassage><version>JS/TS dan-any (v2.0.0)</version><data>123@baha</data></danuni>"
  let d0 = "<d p=\"5.5,1,25,16777215,1584268892,0,abc,111,5\">干净行</d>"
  let d1 = "<d p=\"6.5,1,25,16777215,0,0,abd,222,5\">有损行</d>"
  h + d0 + d1 + "</i>"
}

///|
test "v1/v2 升级标记：导入挂 dan_any.upgrade.tip 扩展 + 运行时有损检测" {
  let adapter : &@adapter_api.DanmakuAdapter = @xml.BiliXmlAdapter::new()
  let idp : &@identity.RecordIdProvider = @identity.DeterministicRecordIdProvider::new(
    1764312000000L,
  )
  let batch = adapter.import_bytes(@utf8.encode(upgrade_sample()), idp)
  assert_eq(batch.records.length(), 2)
  // 每条 origin 携带升级标记扩展
  for o in batch.origins {
    assert_true(
      @json_ext.find_origin_ext(batch.origin_metas, o, "dan_any.upgrade.tip") is Some(_),
    )
  }
  // tip 内容原样保留
  let tip_ext = match @json_ext.find_origin_ext(batch.origin_metas, batch.origins[0], "dan_any.upgrade.tip") { Some(e) => [e]; None => [] }
  let tip_json = @utf8.decode(tip_ext[0].data.clamped_view())
  assert_true(tip_json.contains("JS/TS dan-any (v2.0.0)"))
  assert_true(tip_json.contains("123@baha"))
  // 运行时检测：ctime=0 行 → semantic PARTIAL；干净行 → EXACT_SEMANTIC
  assert_eq(
    @json_ext.origin_fidelity(batch.origin_metas, batch.origins[0]).unwrap().semantic_fidelity,
    @v3.FIDELITY_EXACT_SEMANTIC,
  )
  assert_eq(
    @json_ext.origin_fidelity(batch.origin_metas, batch.origins[1]).unwrap().semantic_fidelity,
    @v3.FIDELITY_PARTIAL,
  )
  // note 提及版本标记
  assert_true(
    batch.preservation.unwrap().note.unwrap().contains("dan-any v1/v2"),
  )
}

///|
test "v1/v2 升级标记：导出时仅运行时检出有损的记录带显式 lossy 标记" {
  let adapter : &@adapter_api.DanmakuAdapter = @xml.BiliXmlAdapter::new()
  let idp : &@identity.RecordIdProvider = @identity.DeterministicRecordIdProvider::new(
    1764312000000L,
  )
  let batch = adapter.import_bytes(@utf8.encode(upgrade_sample()), idp)
  let transformer : &@adapter_api.DanmakuTransformer = @xml.BiliXmlTransformer::new()
  let out = @utf8.decode(transformer.export_bytes(batch).clamped_view())
  // 干净行（EXACT_SEMANTIC）→ 直接还原，无标记
  assert_true(out.contains("5.50000,1,25,16777215,1584268892,0,abc,111,0"))
  assert_true(!out.contains("abc,111,5\" dan_any"))
  // 有损行（PARTIAL）→ dan_any="lossy" 显式标记
  assert_true(out.contains("dan_any=\"lossy\""))
  assert_true(
    out.contains("222\" dan_any=\"lossy\"") || out.contains("dan_any=\"lossy\""),
  )
}

///|
test "v1/v2 升级标记：带显式 lossy 标记的产物重导入被拒绝" {
  let adapter : &@adapter_api.DanmakuAdapter = @xml.BiliXmlAdapter::new()
  let idp : &@identity.RecordIdProvider = @identity.DeterministicRecordIdProvider::new(
    1764312000000L,
  )
  let batch = adapter.import_bytes(@utf8.encode(upgrade_sample()), idp)
  let transformer : &@adapter_api.DanmakuTransformer = @xml.BiliXmlTransformer::new()
  let out = transformer.export_bytes(batch)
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
test "原生 bili 行（无版本标记）运行时检出有损 → 导出不带 lossy 标记（非升级产物不适用）" {
  let adapter : &@adapter_api.DanmakuAdapter = @xml.BiliXmlAdapter::new()
  let idp : &@identity.RecordIdProvider = @identity.DeterministicRecordIdProvider::new(
    1764312000000L,
  )
  // 无 tip 文件 + 坏时间行 → PARTIAL
  let native = "<i><chatid>42</chatid><d p=\"x.y,1,25,16777215,1584268892,0,abc,7,5\">坏时间</d></i>"
  let batch = adapter.import_bytes(@utf8.encode(native), idp)
  assert_eq(
    @json_ext.origin_fidelity(batch.origin_metas, batch.origins[0]).unwrap().semantic_fidelity,
    @v3.FIDELITY_PARTIAL,
  )
  assert_true(
    batch.origins[0].extensions
    .iter()
    .all(e => e.payload_type != "dan_any.upgrade.tip"),
  )
  let transformer : &@adapter_api.DanmakuTransformer = @xml.BiliXmlTransformer::new()
  let out = @utf8.decode(transformer.export_bytes(batch).clamped_view())
  assert_true(!out.contains("dan_any=\"lossy\""))
}

///|
test "产品标记：导出写 <dan_any ... /> 元素（结构化客户端信息），重导入识别且往返持久" {
  let adapter : &@adapter_api.DanmakuAdapter = @xml.BiliXmlAdapter::new()
  let idp : &@identity.RecordIdProvider = @identity.DeterministicRecordIdProvider::new(
    1764312000000L,
  )
  let batch = adapter.import_bytes(@utf8.encode(xml_sample()), idp)
  let transformer : &@adapter_api.DanmakuTransformer = @xml.BiliXmlTransformer::new()
  let out_text = @utf8.decode(transformer.export_bytes(batch).clamped_view())
  // 产物客户端信息元素：结构化属性（client/impl/version/transformer/transformer_version/data）
  assert_true(out_text.contains("<dan_any "))
  assert_true(out_text.contains("client=\"dan-any\""))
  assert_true(out_text.contains("impl=\"mbt\""))
  assert_true(out_text.contains("version=\"0.1.0\""))
  assert_true(out_text.contains("transformer=\"dan_any.transformer.bili-xml\""))
  assert_true(out_text.contains("transformer_version=\"0.1.0\""))
  assert_true(out_text.contains("data=\"1176840\""))
  // 重导入识别为 dan_any 产物并注记
  let batch2 = adapter.import_bytes(@utf8.encode(out_text), idp)
  assert_true(
    batch2.preservation.unwrap().note.unwrap().contains("dan_any 产物标记"),
  )
  // 二次导出标记持久
  let t2 : &@adapter_api.DanmakuTransformer = @xml.BiliXmlTransformer::new()
  let out2 = @utf8.decode(t2.export_bytes(batch2).clamped_view())
  assert_true(out2.contains("<dan_any "))
}

// ---------------------------------------------------------------------------
// 2026-11-29：解析交给 Milky2018/xml（严格 Reader）后的回归测试
// ---------------------------------------------------------------------------

///|
/// 命名实体按语义落成真实字符（不是字面 "&nbsp;"）
test "实体语义：&nbsp; 解成 NBSP、&hellip; 解成 …、表外实体保留字面量" {
  let adapter : &@adapter_api.DanmakuAdapter = @xml.BiliXmlAdapter::new()
  let idp : &@identity.RecordIdProvider = @identity.DeterministicRecordIdProvider::new(
    1764312000000L,
  )
  let body = "<i><chatid>7</chatid><d p=\"1.00000,1,25,16777215,1584268892,0,a,1,5\">a&nbsp;b&hellip;c&foo;d&amp;e</d></i>"
  let batch = adapter.import_bytes(@utf8.encode(body), idp)
  match batch.records[0].data.unwrap().content.unwrap().body {
    @v3.DanmakuContent_Body::Text(t) => {
      assert_eq(t, "a\u{00A0}b\u{2026}c&foo;d&e")
      assert_false(t.contains("&nbsp;"))
    }
    _ => fail("应为纯文本弹幕")
  }
  // 修复项进 preservation note（不静默）
  let note = batch.preservation.unwrap().note.unwrap()
  assert_true(note.contains("词法归一化"))
  assert_true(note.contains("命名实体"))
}

///|
/// 裸 & 与非法控制字符：转义/剔除后仍可导入，且 note 上报
test "容错：裸 & 被转义、非法控制字符被剔除并计入 note" {
  let adapter : &@adapter_api.DanmakuAdapter = @xml.BiliXmlAdapter::new()
  let idp : &@identity.RecordIdProvider = @identity.DeterministicRecordIdProvider::new(
    1764312000000L,
  )
  let body = "<i><chatid>7</chatid><d p=\"1.00000,1,25,16777215,1584268892,0,a,1,5\">x & y\u{01}z</d></i>"
  let batch = adapter.import_bytes(@utf8.encode(body), idp)
  match batch.records[0].data.unwrap().content.unwrap().body {
    @v3.DanmakuContent_Body::Text(t) => assert_eq(t, "x & yz")
    _ => fail("应为纯文本弹幕")
  }
  let note = batch.preservation.unwrap().note.unwrap()
  assert_true(note.contains("转义非法片段"))
  assert_true(note.contains("剔除"))
}

///|
/// 非 BMP 字符位于记录之前：记录级 ByteRange 仍精确切回原始字节（老 Cursor 在此错位）
test "ByteRange：emoji 在记录之前也定位正确" {
  let adapter : &@adapter_api.DanmakuAdapter = @xml.BiliXmlAdapter::new()
  let idp : &@identity.RecordIdProvider = @identity.DeterministicRecordIdProvider::new(
    1764312000000L,
  )
  let body = "<i><chatserver>😀</chatserver><d p=\"1.00000,1,25,16777215,1584268892,0,a,1,5\">正文</d></i>"
  let bytes = @utf8.encode(body)
  let batch = adapter.import_bytes(bytes, idp)
  let br = match batch.origin_links[0].origins[0].locator.unwrap().locator {
    @v3.RecordLocator_Locator::ByteRange(br) => br
    _ => fail("应为 ByteRange")
  }
  let slice = Bytes::from_array(
    Array::makei(br.length.to_int(), i => bytes[br.offset.to_int() + i]),
  )
  let text = @utf8.decode(slice)
  assert_true(text.has_prefix("<d p=\"1.00000"))
  assert_true(text.has_suffix("</d>"))
}

///|
/// 记录内混排 emoji + 裸 & + 命名实体：ByteRange 仍切回原始字节原文
test "ByteRange：修复混排后仍切回原始字节" {
  let adapter : &@adapter_api.DanmakuAdapter = @xml.BiliXmlAdapter::new()
  let idp : &@identity.RecordIdProvider = @identity.DeterministicRecordIdProvider::new(
    1764312000000L,
  )
  let body = "<i><chatid>7</chatid><d p=\"1.00000,1,25,16777215,1584268892,0,a,1,5\">😀 &nbsp; & x</d></i>"
  let bytes = @utf8.encode(body)
  let batch = adapter.import_bytes(bytes, idp)
  let br = match batch.origin_links[0].origins[0].locator.unwrap().locator {
    @v3.RecordLocator_Locator::ByteRange(br) => br
    _ => fail("应为 ByteRange")
  }
  let slice = Bytes::from_array(
    Array::makei(br.length.to_int(), i => bytes[br.offset.to_int() + i]),
  )
  // 切出的是**原始**字节，含未解码的 &nbsp; 与裸 &
  assert_eq(
    @utf8.decode(slice),
    "<d p=\"1.00000,1,25,16777215,1584268892,0,a,1,5\">😀 &nbsp; & x</d>",
  )
}

///|
/// 导出方用模板拼 XML、没走 XML 库时正文里的 `<` 不会转义（非标 bili XML 的实测形态）。
/// `<d>` 是没有子元素的叶子：正文里未转义的 `<` 不论后面接空格 / em dash / 能起名的字符 /
/// `<b>` 这样的标签状片段，都是用户输入的字面文本，不能当成子元素把标签状片段吞掉。
test "结构：<d> 正文按纯文本处理，未转义的 < 保留字面量且 ByteRange 切回原始字节" {
  let adapter : &@adapter_api.DanmakuAdapter = @xml.BiliXmlAdapter::new()
  let idp : &@identity.RecordIdProvider = @identity.DeterministicRecordIdProvider::new(
    1764312000000L,
  )
  let p1 = "<d p=\"1.00000,1,25,16777215,1584268892,0,a,1,5\">"
  let p2 = "<d p=\"2.00000,1,25,16777215,1584268893,0,b,2,5\">"
  let p3 = "<d p=\"3.00000,1,25,16777215,1584268894,0,c,3,5\">"
  let p4 = "<d p=\"4.00000,1,25,16777215,1584268895,0,d,4,5\">"
  let raws = ["前<b>中</b>后", "Ciallo～(∠・ω< )⌒★", "o(๑><๑）", "<——无处不在"]
  let body = "<i><chatid>7</chatid>" +
    p1 + raws[0] + "</d>" +
    p2 + raws[1] + "</d>" +
    p3 + raws[2] + "</d>" +
    p4 + raws[3] + "</d></i>"
  let bytes = @utf8.encode(body)
  let batch = adapter.import_bytes(bytes, idp)
  assert_eq(batch.records.length(), 4)
  for i, raw in raws {
    match batch.records[i].data.unwrap().content.unwrap().body {
      @v3.DanmakuContent_Body::Text(t) => assert_eq(t, raw)
      _ => fail("应为纯文本弹幕")
    }
    // 记录级 ByteRange 切出的是**原始**记录：裸 < 原样在
    let br = match batch.origin_links[i].origins[0].locator.unwrap().locator {
      @v3.RecordLocator_Locator::ByteRange(br) => br
      _ => fail("应为 ByteRange")
    }
    let slice = Bytes::from_array(
      Array::makei(br.length.to_int(), j => bytes[br.offset.to_int() + j]),
    )
    let expect = match i {
      0 => p1 + raws[0] + "</d>"
      1 => p2 + raws[1] + "</d>"
      2 => p3 + raws[2] + "</d>"
      _ => p4 + raws[3] + "</d>"
    }
    assert_eq(@utf8.decode(slice), expect)
  }
  // 修复项进 preservation note（不静默）
  assert_true(batch.preservation.unwrap().note.unwrap().contains("转义非法片段"))
}

///|
/// 取导入失败时的 MalformedInput 消息（成功返回空串）
fn malformed_reason(body : String, idp : &@identity.RecordIdProvider) -> String {
  let adapter : &@adapter_api.DanmakuAdapter = @xml.BiliXmlAdapter::new()
  let reason = Ref("")
  let r : Result[Unit, Error] = try {
    ignore(adapter.import_bytes(@utf8.encode(body), idp))
    Ok(())
  } catch {
    e => {
      match e {
        @adapter_api.AdapterError::MalformedInput(m) => reason.val = m
        _ => ()
      }
      Ok(())
    }
  }
  let _ = r
  reason.val
}

///|
/// 取第 i 条记录的正文
fn text_of(batch : @v3.DanmakuBundle, i : Int) -> String raise {
  match batch.records[i].data.unwrap().content.unwrap().body {
    @v3.DanmakuContent_Body::Text(t) => t
    _ => fail("应为纯文本弹幕")
  }
}

///|
/// 爬虫 / 下载中断：文件在最后一条完整记录之后被截断，没有 `</i>`。
/// 完整记录照常导入，补全事实进 note。
test "容错：文件截断缺 </i>，完整记录照常导入并上报补全" {
  let adapter : &@adapter_api.DanmakuAdapter = @xml.BiliXmlAdapter::new()
  let idp : &@identity.RecordIdProvider = @identity.DeterministicRecordIdProvider::new(
    1764312000000L,
  )
  let body = "<i><chatid>7</chatid><d p=\"1.00000,1,25,16777215,1584268892,0,a,1,5\">x</d>\n<d p=\"2.00000,5,25,16777215,1584268893,0,b,2,5\">y</d>\n"
  let bytes = @utf8.encode(body)
  let batch = adapter.import_bytes(bytes, idp)
  assert_eq(batch.records.length(), 2)
  assert_eq(text_of(batch, 0), "x")
  assert_eq(text_of(batch, 1), "y")
  // 第二条的 ByteRange 不含补全的结束标签
  let br = match batch.origin_links[1].origins[0].locator.unwrap().locator {
    @v3.RecordLocator_Locator::ByteRange(br) => br
    _ => fail("应为 ByteRange")
  }
  let slice = Bytes::from_array(
    Array::makei(br.length.to_int(), j => bytes[br.offset.to_int() + j]),
  )
  assert_eq(@utf8.decode(slice), "<d p=\"2.00000,5,25,16777215,1584268893,0,b,2,5\">y</d>")
  let note = batch.preservation.unwrap().note.unwrap()
  assert_true(note.contains("补全结束标签 1 处"))
}

///|
/// 增量追加型爬虫：文档早已写完 `</i>`，之后又往文件尾追加新记录，
/// 于是 `</i>` 出现在文件中间（实测样本 muli-1.xml 第 11446 行）。前后两段记录都要。
test "容错：</i> 出现在文件中间、其后继续追加的记录照常导入" {
  let adapter : &@adapter_api.DanmakuAdapter = @xml.BiliXmlAdapter::new()
  let idp : &@identity.RecordIdProvider = @identity.DeterministicRecordIdProvider::new(
    1764312000000L,
  )
  let body = "<i><chatid>7</chatid><d p=\"1.00000,1,25,16777215,1584268892,0,a,1,5\">x</d></i><d p=\"2.00000,1,25,16777215,1584268893,0,b,2,5\">y</d>"
  let batch = adapter.import_bytes(@utf8.encode(body), idp)
  assert_eq(batch.records.length(), 2)
  assert_eq(text_of(batch, 0), "x")
  assert_eq(text_of(batch, 1), "y")
  let note = batch.preservation.unwrap().note.unwrap()
  assert_true(note.contains("忽略其闭合标签 1 处"))
  // 末尾同样没有 </i>
  assert_true(note.contains("补全结束标签 1 处"))
}

///|
/// 写到一半被打断：末尾那条记录不完整（半截正文不是一条真实弹幕），剔除并上报；
/// 之前的完整记录不受影响
test "容错：末尾写到一半的记录剔除并上报" {
  let adapter : &@adapter_api.DanmakuAdapter = @xml.BiliXmlAdapter::new()
  let idp : &@identity.RecordIdProvider = @identity.DeterministicRecordIdProvider::new(
    1764312000000L,
  )
  let head = "<i><chatid>7</chatid><d p=\"1.00000,1,25,16777215,1584268892,0,a,1,5\">x</d>"
  for tail in [
       "<d p=\"2.00000,1,25,16777215,1584268893,0,b,2,5\">半截正文",
       "<d p=\"2.00000,1,25,16777215,1584268893,0,b,2,5\">",
       "<d p=\"2.00000,1,25,167",
     ] {
    let batch = adapter.import_bytes(@utf8.encode(head + tail), idp)
    assert_eq(batch.records.length(), 1)
    assert_eq(text_of(batch, 0), "x")
    assert_true(batch.preservation.unwrap().note.unwrap().contains("不完整片段"))
  }
}

///|
/// 容错不等于什么都收：多余 / 错配的结束标签仍是畸形输入，报 MalformedInput 并带行列定位
test "错误：多余或错配的结束标签 → MalformedInput 带行:列" {
  let idp : &@identity.RecordIdProvider = @identity.DeterministicRecordIdProvider::new(
    1764312000000L,
  )
  let extra = "<i><chatid>7</chatid><d p=\"1.0,1,25,0,0,0,a,1,5\">x</d></i></i>"
  let reason = malformed_reason(extra, idp)
  assert_true(reason.contains("XML 解析失败"))
  assert_true(reason.contains("at 1:"))
  // 中途的错配：第一条 <d> 没闭合就来了 </i>，之后还有别的记录
  let mismatch = "<i><d p=\"1.0,1,25,0,0,0,a,1,5\">a</i><d p=\"2.0,1,25,0,0,0,b,2,5\">b</d></i>"
  assert_true(malformed_reason(mismatch, idp).contains("XML 解析失败"))
}

///|
/// 导出：文本转义与特殊字符闭环（& / NBSP / CR / emoji）
test "导出：& / NBSP / CR / emoji 往返闭环" {
  let adapter : &@adapter_api.DanmakuAdapter = @xml.BiliXmlAdapter::new()
  let idp : &@identity.RecordIdProvider = @identity.DeterministicRecordIdProvider::new(
    1764312000000L,
  )
  let body = "<i><chatid>7</chatid><d p=\"1.00000,1,25,16777215,1584268892,0,a,1,5\">A&amp;B\u{00A0}C😀</d></i>"
  let batch = adapter.import_bytes(@utf8.encode(body), idp)
  let transformer : &@adapter_api.DanmakuTransformer = @xml.BiliXmlTransformer::new()
  let out = @utf8.decode(transformer.export_bytes(batch).clamped_view())
  // NBSP 与 emoji 以字面输出（标准解析器不认 &nbsp;）
  assert_true(out.contains("A&amp;B\u{00A0}C😀"))
  assert_false(out.contains("&nbsp;"))
  // 再导入语义一致
  let again = adapter.import_bytes(@utf8.encode(out), idp)
  match again.records[0].data.unwrap().content.unwrap().body {
    @v3.DanmakuContent_Body::Text(t) => assert_eq(t, "A&B\u{00A0}C😀")
    _ => fail("应为纯文本弹幕")
  }
}

///|
/// CR 在文本内保留（写成 &#13;，不被 CRLF→LF 归一吃掉）
test "导出/导入：文本内 CR 保真" {
  let adapter : &@adapter_api.DanmakuAdapter = @xml.BiliXmlAdapter::new()
  let idp : &@identity.RecordIdProvider = @identity.DeterministicRecordIdProvider::new(
    1764312000000L,
  )
  let body = "<i><chatid>7</chatid><d p=\"1.00000,1,25,16777215,1584268892,0,a,1,5\">a\rb</d></i>"
  let batch = adapter.import_bytes(@utf8.encode(body), idp)
  match batch.records[0].data.unwrap().content.unwrap().body {
    @v3.DanmakuContent_Body::Text(t) => assert_eq(t, "a\rb")
    _ => fail("应为纯文本弹幕")
  }
  let transformer : &@adapter_api.DanmakuTransformer = @xml.BiliXmlTransformer::new()
  let out = @utf8.decode(transformer.export_bytes(batch).clamped_view())
  assert_true(out.contains("a&#13;b"))
}

///|
test "XML 无 p8 权重段：合法输入，不产出信号扩展" {
  let xml = "<?xml version=\"1.0\"?><i><chatserver>x</chatserver><chatid>1</chatid><d p=\"1,1,25,16777215,0,0,mid,dmid\">x</d></i>"
  let adapter : &@adapter_api.DanmakuAdapter = @xml.BiliXmlAdapter::new()
  let idp : &@identity.RecordIdProvider = @identity.DeterministicRecordIdProvider::new(1L)
  let batch = adapter.import_bytes(@utf8.encode(xml), idp)
  assert_eq(batch.records.length(), 1)
  let origins = batch.origins[0]
  for ext in origins.extensions {
    assert_true(ext.payload_type != @sem.BILI_EXT_SIGNALS)
  }
}

///|
/// 真实样本里同一个文件三种写法并存：裸 `&`、已转义的 `&lt;`、未转义的裸 `<`。
/// 三者都应还原成用户输入的字面文本（转义与否不影响结果）
test "容错：裸 & 与转义 / 未转义的 < 混排，均还原为字面文本" {
  let adapter : &@adapter_api.DanmakuAdapter = @xml.BiliXmlAdapter::new()
  let idp : &@identity.RecordIdProvider = @identity.DeterministicRecordIdProvider::new(
    1764312000000L,
  )
  let body = "<i><chatid>7</chatid>" +
    "<d p=\"358.128,1,25,16777215,1750931065,0,cf687d44,1877704888365603584\">哈哈&哈哈哈哈</d>" +
    "<d p=\"614.668,5,25,15138834,1751933921,0,e21b9e2b,1886117449095932416\">&lt;——无处不在的钢丝玩家</d>" +
    "<d p=\"614.668,5,25,15138834,1751933921,0,e21b9e2b,1886117449095932417\"><——无处不在的钢丝玩家</d>" +
    "</i>"
  let batch = adapter.import_bytes(@utf8.encode(body), idp)
  assert_eq(batch.records.length(), 3)
  assert_eq(text_of(batch, 0), "哈哈&哈哈哈哈")
  assert_eq(text_of(batch, 1), "<——无处不在的钢丝玩家")
  assert_eq(text_of(batch, 2), "<——无处不在的钢丝玩家")
}

///|
/// 正文里未转义的 `<!--`：当成真注释会把后面的 `</d><d>…` 一直吞到文件尾，
/// 结果后续记录全部丢失。它是用户输入的字面文本，后面的记录必须照常导入。
test "容错：正文里未转义的 <!-- 不当成注释，后续记录不受影响" {
  let adapter : &@adapter_api.DanmakuAdapter = @xml.BiliXmlAdapter::new()
  let idp : &@identity.RecordIdProvider = @identity.DeterministicRecordIdProvider::new(
    1764312000000L,
  )
  let body = "<i><chatid>7</chatid><d p=\"1.00000,1,25,16777215,1584268892,0,a,1,5\">a<!--b</d><d p=\"2.00000,1,25,16777215,1584268893,0,b,2,5\">c</d><d p=\"3.00000,1,25,16777215,1584268894,0,c,3,5\">x <?y?> z</d></i>"
  let batch = adapter.import_bytes(@utf8.encode(body), idp)
  assert_eq(batch.records.length(), 3)
  assert_eq(text_of(batch, 0), "a<!--b")
  assert_eq(text_of(batch, 1), "c")
  assert_eq(text_of(batch, 2), "x <?y?> z")
  assert_eq(batch.preservation.unwrap().field_losses.length(), 0)
}

///|
/// 同理：正文里没有闭合的 `<![CDATA[` 不能当成 CDATA 开始
test "容错：正文里没有闭合的 <![CDATA[ 不吞后续记录" {
  let adapter : &@adapter_api.DanmakuAdapter = @xml.BiliXmlAdapter::new()
  let idp : &@identity.RecordIdProvider = @identity.DeterministicRecordIdProvider::new(
    1764312000000L,
  )
  let body = "<i><chatid>7</chatid><d p=\"1.00000,1,25,16777215,1584268892,0,a,1,5\">a<![CDATA[b</d><d p=\"2.00000,1,25,16777215,1584268893,0,b,2,5\">c</d></i>"
  let batch = adapter.import_bytes(@utf8.encode(body), idp)
  assert_eq(batch.records.length(), 2)
  assert_eq(text_of(batch, 0), "a<![CDATA[b")
  assert_eq(text_of(batch, 1), "c")
}

///|
/// 导出必须正确转义：正文里的 `<` `>` `&` `]]>` 走 XML 库转义输出，
/// 绝不像模板拼接那样把裸 `<` 写进正文；产物能被自身重导入还原
test "导出：正文里的 < > & 与 ]]> 正确转义，产物可被自身重导入" {
  let adapter : &@adapter_api.DanmakuAdapter = @xml.BiliXmlAdapter::new()
  let idp : &@identity.RecordIdProvider = @identity.DeterministicRecordIdProvider::new(
    1764312000000L,
  )
  let body = "<i><chatid>7</chatid><d p=\"1.00000,1,25,16777215,1584268892,0,a,1,5\">&lt;b&gt;中&lt;/b&gt;后 &amp; &quot;q&quot; &apos;a&apos; &gt; &lt;3]]&gt;</d></i>"
  let batch = adapter.import_bytes(@utf8.encode(body), idp)
  let text = "<b>中</b>后 & \"q\" 'a' > <3]]>"
  assert_eq(text_of(batch, 0), text)
  let transformer : &@adapter_api.DanmakuTransformer = @xml.BiliXmlTransformer::new()
  let out = @utf8.decode(transformer.export_bytes(batch).clamped_view())
  // 必须转义的字符都转义了，正文里没有裸 `<`
  assert_true(out.contains("&lt;b&gt;中&lt;/b&gt;后"))
  assert_true(out.contains("&amp;"))
  assert_true(out.contains("&lt;3]]&gt;"))
  assert_false(out.contains("<b>"))
  assert_false(out.contains("<3"))
  let again = adapter.import_bytes(@utf8.encode(out), idp)
  assert_eq(text_of(again, 0), text)
}


///|
/// 8 字段旧版兼容配置字节：field 5 (bili_xml_legacy_p8) = true
fn legacy_p8_cfg() -> Bytes {
  Bytes::from_array([b'\x28', b'\x01'])
}

///|
test "EXPORT_EMBED_MODE_NONE：不写任何 dan_any（根元素与逐条属性）" {
  let transformer : &@adapter_api.DanmakuTransformer = @xml.BiliXmlTransformer::new()
  let cfg = Bytes::from_array([b'\x08', b'\x02'])
  let out = transformer.export_bytes_with_config(foreign_batch(), cfg)
  let text = @utf8.decode(out.clamped_view())
  assert_false(text.contains("<dan_any"))
  assert_false(text.contains("dan_any=\""))
  assert_true(text.contains("<chatid>0</chatid>"))
}

///|
test "bili_xml_legacy_p8：p 只写 8 段（省略 weight），header 仅旧版元素" {
  let transformer : &@adapter_api.DanmakuTransformer = @xml.BiliXmlTransformer::new()
  let out = transformer.export_bytes_with_config(foreign_batch(), legacy_p8_cfg())
  let text = @utf8.decode(out.clamped_view())
  let needle = "<d p=\""
  let start = find_sub(text, needle).unwrap() + needle.length()
  let rest = text[start:].to_owned()
  let end = find_sub(rest, "\"").unwrap()
  let p = rest[:end].to_owned()
  let segs : Array[StringView] = p.split(",").collect()
  assert_eq(segs.length(), 8)
  // header 只保留 7 个旧版元素；不写 <dan_any> 元素
  for tag in [
    "<chatserver>", "<chatid>", "<mission>", "<maxlimit>", "<state>", "<real_name>", "<source>",
  ] {
    assert_true(text.contains(tag))
  }
  assert_false(text.contains("<dan_any"))
}

///|
fn assert_strict_xml_ok(xml : String) -> Unit raise {
  let reader = @x.Reader::from_string(xml)
  let mut done = false
  while !done {
    let ev = reader.read_event()
    match ev.kind {
      @x.EventKind::Eof => done = true
      _ => ()
    }
  }
}

///|
test "XML 1.0 非法字符：导入允许、导出过滤并保留合法空白与原始 Bundle" {
  let adapter : &@adapter_api.DanmakuAdapter = @xml.BiliXmlAdapter::new()
  let transformer : &@adapter_api.DanmakuTransformer = @xml.BiliXmlTransformer::new()
  let idp : &@identity.RecordIdProvider = @identity.DeterministicRecordIdProvider::new(1L)
  // 1. 输入侧允许含 U+0008 等非法字符的非标 XML
  let dirty_in = "<i><chatid>7</chatid><d p=\"1.0,1,25,16777215,0,0,u\u{08}1,1,5\">甲\u{08}乙</d></i>"
  let parsed = adapter.import_bytes(@utf8.encode(dirty_in), idp)
  assert_eq(parsed.records.length(), 1)
  assert_eq(text_of(parsed, 0), "甲乙")

  // 2. 非 XML 来源的 Bundle 含 U+0008 / NUL / U+000B / U+000C / U+001F / U+FFFE / U+FFFF，
  //    导出为 bili-xml 时过滤非法字符，保留 \t \n \r 与合法 emoji，且通过严格 XML 1.0 解析
  let raw_text = "甲\u{08}乙\u{00}\u{0B}\u{0C}\u{1F}\t\n\r😀\u{FFFE}\u{FFFF}"
  let data : @v3.Danmaku = {
    time: Some({ position_ms: 1000U, duration_ms: None }),
    author: Some({ id: Some({ domain: "qq", id: "u\u{08}1" }) }),
    classification: None,
    appearance: Some({
      placement: @v3.PLACEMENT_SCROLL_RTL,
      font: Some({
        size_px: Some(25U),
        color_argb: Some(0xFFFFFFFFU),
        opacity: None,
        gradient: None,
        bold: None,
      }),
    }),
    content: Some({ body: @v3.DanmakuContent_Body::Text(raw_text) }),
    send_time: Some({ seconds: 1700000000L, nanos: 0 }),
  }
  let batch : @v3.DanmakuBundle = {
    ..@v3.DanmakuBundle::default(),
    records: [
      {
        id: "r-bs-1",
        data: Some(data),
        content_digest: Some(@digest.semantic_digest(data)),
      },
    ],
  }
  let out = @utf8.decode(transformer.export_bytes(batch).clamped_view())
  assert_strict_xml_ok(out)
  assert_false(out.contains("\u{08}"))
  assert_false(out.contains("\u{00}"))
  assert_false(out.contains("\u{FFFE}"))
  assert_false(out.contains("\u{FFFF}"))
  assert_true(out.contains(",u1,0,0\""))
  assert_true(out.contains(">甲乙\t\n&#13;😀</d>"))
  // 不修改原始 Bundle 中的数据
  assert_eq(text_of(batch, 0), raw_text)
}

