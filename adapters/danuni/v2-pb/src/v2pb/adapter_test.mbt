// DanUni v2 PB 适配器测试

///|
/// 构造 ListDanResponse（v2 语义：一条字幕弹幕 + 一条高级弹幕）
fn pb_sample_bytes() -> Bytes raise {
  let resp : @danuniv1.ListDanResponse = {
    danmakus: [
      {
        soid: "123456@bili",
        dmid: "pb-dmid-1",
        progress: 65000,
        mode: @danuniv1.MODE_NORMAL_UNSPECIFIED,
        fontsize: 25,
        color: 16777215,
        sender_id: "midhash-x@bili",
        content: "PB 弹幕",
        ctime: Some(@protobuf.Timestamp::{ seconds: 1672574400L, nanos: 0, }),
        weight: 8,
        pool: @danuniv1.POOL_SUB,
        attr: ["Protect"],
        platform: Some("bili"),
        extra_v1: None,
        extra: Some("{\"danuni\":{\"merge\":{\"count\":2}}}"),
      },
      {
        soid: "777@bili",
        dmid: "pb-dmid-2",
        progress: 1000,
        mode: @danuniv1.MODE_NORMAL_UNSPECIFIED,
        fontsize: 25,
        color: 16777215,
        sender_id: "anonymous@danuni",
        content: "code text",
        ctime: None,
        weight: 0,
        pool: @danuniv1.POOL_DEF_UNSPECIFIED,
        attr: [],
        platform: None,
        extra_v1: None,
        extra: Some("{\"bili\":{\"adv\":\"draw()\"}}"),
      },
    ],
  }
  let buf : @buffer.Buffer = Buffer()
  resp.write(buf)
  buf.to_bytes()
}

///|
test "v2 PB 导入：字段映射、ctime、扩展与 tags" {
  let adapter : &@adapter_api.DanmakuAdapter = @v2pb.DanuniV2PbAdapter::new()
  let idp : &@identity.RecordIdProvider = @identity.DeterministicRecordIdProvider::new(
    1764312000000L,
  )
  let bytes = pb_sample_bytes()
  let batch = adapter.import_bytes(bytes, idp)
  assert_eq(batch.records.length(), 2)
  let r0 = batch.records[0]
  assert_eq(r0.id, "pb-dmid-1")
  // 严格去重键必须是单条弹幕 ID（DMID），不能用 SOID：SOID 是视频级共享标识，
  // 同一视频的几千条弹幕会全部塌成一条；SOID 仍由 source_danmaku 保留供导出还原。
  assert_eq(@json_ext.read_platform_id(batch.origins[0]), Some("pb-dmid-1"))
  // origin_id 也必须按弹幕区分：SOID 是视频级共享标识，若它做 origin_id，
  // 同视频全部弹幕共用一个 OriginRecord → import_dedupe 仍会把它们合并。
  assert_true(batch.origins[0].id != @identity.origin_id_v1("bili", danmaku_id="123456"))
  let d0 = r0.data.unwrap()
  assert_eq(d0.time.unwrap().position_ms, 65000U)
  // pool Sub → TAG_SUBTITLE；attr Protect → TAG_PROTECTED
  let tags0 = d0.classification.unwrap().tags
  assert_true(tags0.contains(@v3.Tag::TAG_SUBTITLE))
  assert_true(tags0.contains(@v3.Tag::TAG_PROTECTED))
  // ctime 直接携带 Timestamp
  assert_eq(d0.send_time.unwrap().seconds, 1672574400L)
  // 第二条：extra.bili.adv → modeExtCheck 强制 Ext
  let d1 = batch.records[1].data.unwrap()
  guard! d1.content.unwrap().body is @v3.DanmakuContent_Body::Native(_)
  assert_true(d1.classification.unwrap().tags.contains(@v3.Tag::TAG_ADVANCED))
  // weight signal
  assert_eq(batch.weight_signals.length(), 0)
  // 原始 binpb 内嵌
  assert_eq(batch.attachments[0].data, bytes)
  // 全部记录通过验证
  for r in batch.records {
    assert_eq(@validation.validate_record(r).length(), 0)
  }
}

///|
test "v2 PB 导出往返：decode 回读语义一致" {
  let adapter : &@adapter_api.DanmakuAdapter = @v2pb.DanuniV2PbAdapter::new()
  let idp : &@identity.RecordIdProvider = @identity.DeterministicRecordIdProvider::new(
    1764312000000L,
  )
  let bytes = pb_sample_bytes()
  let batch = adapter.import_bytes(bytes, idp)
  let t : &@adapter_api.DanmakuTransformer = @v2pb.DanuniV2PbTransformer::new()
  let out = t.export_bytes(batch)
  let resp = @danuniv1.ListDanResponse::read(@lib.BytesReader::from_bytes(out))
  assert_eq(resp.danmakus.length(), 2)
  let d0 = resp.danmakus[0]
  assert_eq(d0.soid, "123456@bili")
  assert_eq(d0.dmid, "pb-dmid-1")
  assert_eq(d0.progress, 65000)
  assert_eq(d0.mode, @danuniv1.MODE_NORMAL_UNSPECIFIED)
  assert_eq(d0.pool, @danuniv1.POOL_SUB)
  assert_eq(d0.weight, 0)
  assert_eq(d0.platform, Some("bili"))
  // extra 原样还原
  guard! d0.extra is Some(extra)
  let parsed = @json.parse(extra)
  guard! parsed is @json.Json::Object(m)
  assert_true(m.contains("danuni"))
  // 第二条强制 Ext 后导出 mode=4
  assert_eq(resp.danmakus[1].mode, @danuniv1.MODE_EXT)
  // attr：Protect 还原
  assert_true(resp.danmakus[0].attr.contains("Protect"))
}

///|
test "v1 PB 特征：extra_v1 存在 → DMID 重新生成 + 迁移" {
  let resp : @danuniv1.ListDanResponse = {
    danmakus: [
      {
        soid: "555@bili",
        dmid: "old-v1-dmid",
        progress: 65500,
        mode: @danuniv1.MODE_NORMAL_UNSPECIFIED,
        fontsize: 25,
        color: 16777215,
        sender_id: "anonymous@danuni",
        content: "v1",
        ctime: None,
        weight: 0,
        pool: @danuniv1.POOL_DEF_UNSPECIFIED,
        attr: [],
        platform: None,
        extra_v1: Some("{\"bili\":{\"dmid\":123}}"),
        extra: None,
      },
    ],
  }
  let buf : @buffer.Buffer = Buffer()
  resp.write(buf)
  let bytes = buf.to_bytes()
  let adapter : &@adapter_api.DanmakuAdapter = @v2pb.DanuniV2PbAdapter::new()
  let idp : &@identity.RecordIdProvider = @identity.DeterministicRecordIdProvider::new(
    1764312000000L,
  )
  let batch = adapter.import_bytes(bytes, idp)
  let r = batch.records[0]
  // v1：DMID 不信任 → UUIDv7
  assert_eq(r.id.length(), 36)
  // extra_v1 → 迁移后 dmid 数字 → 字符串
  let ext = batch.origins[0].extensions[0]
  let parsed = @json.parse(bytes_to_string3(ext.data))
  guard! parsed is @json.Json::Object(m)
  guard! m.get("bili") is Some(@json.Json::Object(bili))
  guard! bili.get("dmid") is Some(@json.Json::String(s))
  assert_eq(s, "123")
}

///|
fn bytes_to_string3(b : Bytes) -> String raise {
  @utf8.decode(b.clamped_view())
}
