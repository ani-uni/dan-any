// DanUni v2/v1 JSON 适配器测试（映射规范 §1-§7 的可执行验证）

///|
/// 测试样例：v2 全字段
fn v2_sample_bytes() -> Bytes {
  utf8_of(
    "[{\"SOID\":\"123456@bili\",\"progress\":65000,\"mode\":0,\"fontsize\":25,\"color\":16777215,\"senderID\":\"midhash-x@bili\",\"content\":\"空降 1:05\",\"ctime\":\"2023-01-01T12:00:00.000Z\",\"weight\":8,\"pool\":1,\"attr\":[\"Protect\"],\"platform\":\"bili\",\"extra\":{\"danuni\":{\"merge\":{\"count\":2}}},\"DMID\":\"abcd1234\"}]",
  )
}

///|
/// 测试样例：v1 特征（progress 浮点秒 + extraStr）
fn v1_sample_bytes() -> Bytes {
  utf8_of(
    "[{\"progress\":65.5,\"extraStr\":\"{\\\"bili\\\":{\\\"dmid\\\":123456,\\\"mid\\\":789}}\",\"content\":\"v1 弹幕\",\"SOID\":\"777@bili\"}]",
  )
}

///|
fn utf8_of(s : String) -> Bytes {
  let buf : @buffer.Buffer = Buffer()
  buf.write_string_utf8(s)
  buf.to_bytes()
}

///|
test "v2 JSON 导入：字段映射、tags、send_time、来源与扩展" {
  let adapter : &@adapter_api.DanmakuAdapter = @v2json.DanuniV2JsonAdapter::new()
  let idp : &@identity.RecordIdProvider = @identity.DeterministicRecordIdProvider::new(
    1764312000000L,
  )
  let batch = adapter.import_bytes(v2_sample_bytes(), idp)
  // 单记录
  assert_eq(batch.records.length(), 1)
  let r = batch.records[0]
  assert_eq(r.id, "abcd1234") // 存量 DMID 保留
  let d = r.data.unwrap()
  assert_eq(d.time.unwrap().position_ms, 65000U)
  // placement: mode 0 (Normal) → SCROLL_RTL
  assert_eq(d.appearance.unwrap().placement, @v3.PLACEMENT_SCROLL_RTL)
  // tags: pool 1 (Sub) → SUBTITLE；attr Protect → PROTECTED
  let tags = d.classification.unwrap().tags
  assert_true(tags.contains(@v3.Tag::TAG_SUBTITLE))
  assert_true(tags.contains(@v3.Tag::TAG_PROTECTED))
  // send_time: ISO 解析
  let ts = d.send_time.unwrap()
  assert_eq(ts.seconds, 1672574400L) // 2023-01-01T12:00:00Z
  assert_eq(ts.nanos, 0)
  // author
  let author = d.author.unwrap().id.unwrap()
  assert_eq(author.domain, "bili")
  assert_eq(author.id, "midhash-x")
  // content
  guard! d.content.unwrap().body is @v3.DanmakuContent_Body::Text(text)
  assert_eq(text, "空降 1:05")
  // origin：确定性 OriginID + DMID 材料（SOID 只是来源空间，不能当弹幕身份）
  assert_eq(batch.origins.length(), 1)
  let o = batch.origins[0]
  assert_eq(o.id, @identity.origin_id_v1("bili", danmaku_id="abcd1234"))
  assert_eq(o.source_danmaku.unwrap().id, "123456")
  assert_eq(@json_ext.origin_fidelity(batch.origin_metas, o).unwrap().byte_fidelity, @v3.FIDELITY_EXACT_BYTE)
  assert_eq(@json_ext.origin_fidelity(batch.origin_metas, o).unwrap().semantic_fidelity, @v3.FIDELITY_EXACT_SEMANTIC)
  // 扩展：extra / attr / platform 原样保留
  assert_eq(o.extensions.length(), 4)
  let ext_types = o.extensions.map(e => e.payload_type)
  assert_true(ext_types.contains("danuni.v2.extra"))
  assert_true(ext_types.contains("danuni.v2.attr"))
  assert_true(ext_types.contains("danuni.v2.platform"))
  assert_true(ext_types.contains("danuni.v2.signals"))
  // 严格去重键必须是单条弹幕 ID（DMID），不能用 SOID：SOID 是视频级共享标识，
  // 同一视频的几百/几十万条弹幕会全部塌成一条（并触发 import_dedupe 的 O(n²) 合并）。
  // SOID 仍由 source_danmaku 保留，导出时据此还原。
  assert_eq(@json_ext.read_platform_id(o), Some("abcd1234"))
  // origin_id 也必须按弹幕区分：同 SOID 不同 DMID 的多条弹幕若共用一个 origin_id，
  // import_dedupe 的 origins_by_id 会塌成一个 origin，所有记录的 primary_origin
  // 指向同一条 → 严格去重仍会把它们全部合并。
  assert_true(o.id != @identity.origin_id_v1("bili", danmaku_id="123456"))
  // weight signal
  assert_eq(batch.weight_signals.length(), 0)
  // 原始字节内嵌（EXACT_BYTE）
  assert_eq(batch.attachments[0].data, v2_sample_bytes())
  // 导入产物通过语义验证
  assert_eq(@validation.validate_record(r).length(), 0)
}

///|
test "v1 JSON 导入：progress 秒迁移、extraStr 转换、DMID 重新生成" {
  let adapter : &@adapter_api.DanmakuAdapter = @v2json.DanuniV2JsonAdapter::new()
  let idp : &@identity.RecordIdProvider = @identity.DeterministicRecordIdProvider::new(
    1764312000000L,
  )
  let batch = adapter.import_bytes(v1_sample_bytes(), idp)
  assert_eq(batch.records.length(), 1)
  let r = batch.records[0]
  // v1 progress 65.5 秒 → 65500 毫秒（截断）
  assert_eq(r.data.unwrap().time.unwrap().position_ms, 65500U)
  // DMID 重新生成（UUIDv7，36 字符）
  assert_eq(r.id.length(), 36)
  // extraStr → extra 对象，bili.dmid 数字 → 字符串
  let o = batch.origins[0]
  let mut extra_ext : @v3.ExtensionPayload? = None
  for e in o.extensions {
    if e.payload_type == "danuni.v2.extra" {
      extra_ext = Some(e)
    }
  }
  let parsed = @json.parse(bytes_to_string2(extra_ext.unwrap().data))
  guard! parsed is @json.Json::Object(m)
  guard! m.get("bili") is Some(@json.Json::Object(bili))
  guard! bili.get("dmid") is Some(@json.Json::String(dmid_str))
  assert_eq(dmid_str, "123456")
  // 语义保真：v1 迁移有精度截断 → PARTIAL
  assert_eq(@json_ext.origin_fidelity(batch.origin_metas, o).unwrap().semantic_fidelity, @v3.FIDELITY_PARTIAL)
  assert_true(
    batch.preservation.unwrap().field_losses
    .iter()
    .any(l => l.field_path.contains("[0]")),
  )
}

///|
test "modeExtCheck：extra.bili.adv 存在但 mode=Normal → 强制 Ext" {
  let bytes = utf8_of(
    "[{\"SOID\":\"1@bili\",\"progress\":1000,\"mode\":0,\"content\":\"code text\",\"extra\":{\"bili\":{\"adv\":\"draw()\"}}}]",
  )
  let adapter : &@adapter_api.DanmakuAdapter = @v2json.DanuniV2JsonAdapter::new()
  let idp : &@identity.RecordIdProvider = @identity.DeterministicRecordIdProvider::new(
    1764312000000L,
  )
  let batch = adapter.import_bytes(bytes, idp)
  let d = batch.records[0].data.unwrap()
  // 强制 Ext：content → Native，TAG_ADVANCED
  guard! d.content.unwrap().body is @v3.DanmakuContent_Body::Native(data)
  assert_eq(data, utf8_of("code text"))
  assert_true(d.classification.unwrap().tags.contains(@v3.Tag::TAG_ADVANCED))
  assert_eq(d.appearance.unwrap().placement, @v3.PLACEMENT_UNSPECIFIED)
}

///|
test "v2 JSON 导出往返：语义字段与扩展还原" {
  let adapter : &@adapter_api.DanmakuAdapter = @v2json.DanuniV2JsonAdapter::new()
  let idp : &@identity.RecordIdProvider = @identity.DeterministicRecordIdProvider::new(
    1764312000000L,
  )
  let batch = adapter.import_bytes(v2_sample_bytes(), idp)
  let t : &@adapter_api.DanmakuTransformer = @v2json.DanuniV2JsonTransformer::new()
  let out_bytes = t.export_bytes(batch)
  let out = @json.parse(bytes_to_string2(out_bytes))
  guard! out is @json.Json::Array(arr)
  assert_eq(arr.length(), 1)
  guard! arr[0] is @json.Json::Object(obj)
  // SOID 还原
  guard! obj.get("SOID") is Some(@json.Json::String(soid))
  assert_eq(soid, "123456@bili")
  // mode 反推：SCROLL_RTL → 0
  guard! obj.get("mode") is Some(@json.Json::Number(mode, ..))
  assert_eq(mode, 0.0)
  // pool/attr 反推：SUBTITLE → 1；PROTECTED → Protect
  guard! obj.get("pool") is Some(@json.Json::Number(pool, ..))
  assert_eq(pool, 1.0)
  guard! obj.get("attr") is Some(@json.Json::Array(attr))
  let attr_names = attr.iter().filter_map(j => if j is @json.Json::String(s) { Some(s) } else { None }).collect()
  assert_true(attr_names.contains("Protect"))
  // ctime 还原为 ISO
  guard! obj.get("ctime") is Some(@json.Json::String(ctime))
  assert_eq(ctime, "2023-01-01T12:00:00.000Z")
  // extra 原样还原
  guard! obj.get("extra") is Some(extra)
  guard! extra is @json.Json::Object(m)
  guard! m.get("danuni") is Some(@json.Json::Object(du))
  assert_true(du.contains("merge"))
  // platform 还原
  guard! obj.get("platform") is Some(@json.Json::String(platform))
  assert_eq(platform, "bili")
  // DMID = record id
  guard! obj.get("DMID") is Some(@json.Json::String(dmid))
  assert_eq(dmid, "abcd1234")
  // weight 还原
  guard! obj.get("weight") is Some(@json.Json::Number(weight, ..))
  assert_eq(weight, 0.0)
}

///|
test "导出 v1 迁移记录：Compatible 属性推导" {
  let adapter : &@adapter_api.DanmakuAdapter = @v2json.DanuniV2JsonAdapter::new()
  let idp : &@identity.RecordIdProvider = @identity.DeterministicRecordIdProvider::new(
    1764312000000L,
  )
  let batch = adapter.import_bytes(v1_sample_bytes(), idp)
  let t : &@adapter_api.DanmakuTransformer = @v2json.DanuniV2JsonTransformer::new()
  let out_bytes = t.export_bytes(batch)
  let out = @json.parse(bytes_to_string2(out_bytes))
  guard! out is @json.Json::Array(arr)
  guard! arr[0] is @json.Json::Object(obj)
  // 语义损失（v1 迁移）→ attr 含 Compatible（映射规范 D8）
  guard! obj.get("attr") is Some(@json.Json::Array(attr))
  let names = attr.iter().filter_map(j => if j is @json.Json::String(s) { Some(s) } else { None }).collect()
  assert_true(names.contains("Compatible"))
}

///|
fn bytes_to_string2(b : Bytes) -> String raise {
  @utf8.decode(b.clamped_view())
}

