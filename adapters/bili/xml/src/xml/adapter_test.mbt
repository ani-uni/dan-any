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
  // 占位 ID 同样不能进 dan_any.platform_id 严格去重键。
  for o in batch.origins {
    assert_true(@json_ext.read_platform_id(o) != Some("0"))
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
  assert_true(ext_types0.contains("bili.xml.header"))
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
  assert_eq(batch.origins[0].source_media.unwrap().media_id, "42")
  // 畸形出现时间 → time 置空 + PARTIAL（不伪造 0）
  let bad = "<i><chatid>42</chatid><d p=\"x.y,1,25,16777215,1584268892,0,abc,7,5\">坏时间</d></i>"
  let batch2 = adapter.import_bytes(@utf8.encode(bad), idp)
  assert_true(batch2.records[0].data.unwrap().time is None)
  assert_eq(
    batch2.origins[0].fidelity.unwrap().semantic_fidelity,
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
fn foreign_batch() -> @v3.ImportBatch {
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
    dedupe_report: None
  }
}

///|
test "反向转换器：无来源记录 Embed 内嵌 → 重导入无损还原" {
  let transformer : &@adapter_api.DanmakuTransformer = @xml.BiliXmlTransformer::new()
  let out = transformer.export_bytes(foreign_batch())
  let text = @utf8.decode(out.clamped_view())
  // 语义转换结果：placement TOP → mode 5、SUBTITLE → pool 1、作者/时间写入 p
  assert_true(text.contains("1.23400,5,18,0,1672574400,1,sn123,foreign-1,0"))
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
  // origin 注明还原路径；validate 全绿
  let note = batch2.origins[0].fidelity.unwrap().note.unwrap()
  assert_true(note.contains("内嵌无损还原"))
  assert_eq(@validation.validate_record(r).length(), 0)
}

///|
test "反向转换器：Lossy 导出 → 重导入返回 LossyReimportRejected" {
  let transformer : &@adapter_api.DanmakuTransformer = @xml.BiliXmlTransformer::with_options(
    true,
    @sem.BiliEmbedMode::Lossy,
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
      o.extensions.iter().any(e => e.payload_type == "dan_any.upgrade.tip"),
    )
  }
  // tip 内容原样保留
  let tip_ext = batch.origins[0].extensions
    .iter()
    .filter(e => e.payload_type == "dan_any.upgrade.tip")
    .collect()
  let tip_json = @utf8.decode(tip_ext[0].data.clamped_view())
  assert_true(tip_json.contains("JS/TS dan-any (v2.0.0)"))
  assert_true(tip_json.contains("123@baha"))
  // 运行时检测：ctime=0 行 → semantic PARTIAL；干净行 → EXACT_SEMANTIC
  assert_eq(
    batch.origins[0].fidelity.unwrap().semantic_fidelity,
    @v3.FIDELITY_EXACT_SEMANTIC,
  )
  assert_eq(
    batch.origins[1].fidelity.unwrap().semantic_fidelity,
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
    batch.origins[0].fidelity.unwrap().semantic_fidelity,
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
/// <d> 内嵌子元素：文本按子文本拼接（严格解析器给出更完整的语义）
test "结构：<d> 内嵌子元素时文本按子文本拼接" {
  let adapter : &@adapter_api.DanmakuAdapter = @xml.BiliXmlAdapter::new()
  let idp : &@identity.RecordIdProvider = @identity.DeterministicRecordIdProvider::new(
    1764312000000L,
  )
  let body = "<i><chatid>7</chatid><d p=\"1.00000,1,25,16777215,1584268892,0,a,1,5\">前<b>中</b>后</d></i>"
  let batch = adapter.import_bytes(@utf8.encode(body), idp)
  match batch.records[0].data.unwrap().content.unwrap().body {
    @v3.DanmakuContent_Body::Text(t) => assert_eq(t, "前中后")
    _ => fail("应为纯文本弹幕")
  }
}

///|
/// 未闭合根元素：抛 MalformedInput 且消息含行列定位
test "错误：未闭合根元素 → MalformedInput 带行:列" {
  let adapter : &@adapter_api.DanmakuAdapter = @xml.BiliXmlAdapter::new()
  let idp : &@identity.RecordIdProvider = @identity.DeterministicRecordIdProvider::new(
    1764312000000L,
  )
  let body = "<i><chatid>7</chatid><d p=\"1.0,1,25,0,0,0,a,1,5\">x</d>"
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
  assert_true(reason.val.contains("<i>") || reason.val.contains("unclosed"))
  assert_true(reason.val.contains(":"))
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
