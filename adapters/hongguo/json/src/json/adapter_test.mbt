// 红果短剧 JSON 适配器测试。
// Web 样本：一手线上响应（10 条 + 4 条 cursor）；App 样本：APK 模型 + 社区结构化样本合成。

///|
fn det() -> &@identity.RecordIdProvider {
  @identity.DeterministicRecordIdProvider::new(1700000000000L)
}

///|
fn import_text(text : String) -> @v3.DanmakuBundle raise {
  let a = HongguoJsonAdapter::new()
  @adapter_api.DanmakuAdapter::import_bytes(a, @utf8.encode(text), det())
}

///|
fn try_import(text : String) -> Result[@v3.DanmakuBundle, Error] {
  try {
    Ok(import_text(text))
  } catch {
    e => Err(e)
  }
}

///|
fn detect_text(text : String) -> Bool {
  let a = HongguoJsonAdapter::new()
  @adapter_api.DanmakuAdapter::detect(a, @utf8.encode(text))
}

///|
fn ext(o : @v3.OriginRecord, payload_type : String) -> Map[String, @jsonlib.Json] {
  @json_ext.read_ext_object(o, payload_type)
}

///|
fn by_id(batch : @v3.DanmakuBundle, id : String) -> @v3.DanmakuRecord {
  for r in batch.records {
    if r.id == id {
      return r
    }
  }
  abort("record not found: \{id}")
}

///|
fn by_text(batch : @v3.DanmakuBundle, text : String) -> @v3.DanmakuRecord {
  for r in batch.records {
    if text_of(r) == text {
      return r
    }
  }
  abort("record not found by text: \{text}")
}

///|
fn origin_of(batch : @v3.DanmakuBundle, danmaku_id : String) -> @v3.OriginRecord {
  for o in batch.origins {
    match o.source_danmaku {
      Some(sd) =>
        if sd.id == danmaku_id {
          return o
        }
      None => ()
    }
  }
  abort("origin not found: \{danmaku_id}")
}

///|
fn text_of(rec : @v3.DanmakuRecord) -> String {
  match rec.data {
    Some(d) =>
      match d.content {
        Some(c) =>
          match c.body {
            @v3.DanmakuContent_Body::Text(s) => s
            _ => ""
          }
        None => ""
      }
    None => ""
  }
}

///|
fn position_of_rec(rec : @v3.DanmakuRecord) -> UInt32? {
  match rec.data {
    Some(d) =>
      match d.time {
        Some(t) => Some(t.position_ms)
        None => None
      }
    None => None
  }
}

///|
fn placement_of_rec(rec : @v3.DanmakuRecord) -> @v3.Placement? {
  match rec.data {
    Some(d) =>
      match d.appearance {
        Some(a) => Some(a.placement)
        None => None
      }
    None => None
  }
}

///|
fn send_ts_of(rec : @v3.DanmakuRecord) -> @protobuf.Timestamp? {
  match rec.data {
    Some(d) => d.send_time
    None => None
  }
}

///|
fn loss_paths(batch : @v3.DanmakuBundle) -> Array[String] {
  let out : Array[String] = []
  match batch.preservation {
    Some(p) =>
      for l in p.field_losses {
        out.push(l.field_path)
      }
    None => ()
  }
  out
}

test "detect：Web 一手样本 / App 合成 / 空窗口 / 裸数组拒绝" {
  assert_true(detect_text(real_web_response))
  assert_true(detect_text(real_web_cursor))
  assert_true(detect_text(web_empty))
  assert_true(detect_text(app_sample))
  assert_true(detect_text(app_empty))
  assert_false(detect_text(not_hongguo))
  assert_false(detect_text(no_container))
}

test "import_bytes：非 hongguo 抛 UnsupportedFormat" {
  match try_import(not_hongguo) {
    Err(@adapter_api.AdapterError::UnsupportedFormat) => ()
    _ => fail("expect UnsupportedFormat")
  }
}

test "Web 10 条：record id / 正文 / 毫秒时间 / 附件" {
  let batch = import_text(real_web_response)
  assert_eq(batch.records.length(), 10)
  assert_eq(batch.origins.length(), 10)
  assert_eq(batch.origin_links.length(), 10)
  // 一手样本第 1 条
  let r = by_id(batch, "7710481261032604478")
  assert_eq(text_of(r), "这个发型真好看")
  assert_eq(position_of_rec(r), Some(945U))
  assert_eq(placement_of_rec(r), Some(@v3.Placement::PLACEMENT_SCROLL_RTL))
  assert_true(send_ts_of(r) is None)
  // 第 4 条：表情码原文保留
  assert_eq(text_of(by_id(batch, "7712133371184579353")), "集数挺感人啊[尬笑]")
  // 最后一条 27809ms
  assert_eq(position_of_rec(by_id(batch, "7712628085104952088")), Some(27809U))
  // 附件原始字节
  assert_eq(batch.attachments.length(), 1)
  let expected = @crypto.sha256(@utf8.encode(real_web_response))
  assert_eq(batch.attachments[0].sha256, Bytes::from_array(expected))
  assert_eq(@utf8.decode(batch.attachments[0].data), real_web_response)
}

test "Web 第二页：4 条 + cursor doc" {
  let batch = import_text(real_web_cursor)
  assert_eq(batch.records.length(), 4)
  assert_eq(position_of_rec(by_id(batch, "7711671163860337470")), Some(30687U))
  assert_eq(text_of(by_text(batch, "这个重生设定好爽[爱慕][爱慕][爱慕]")), "这个重生设定好爽[爱慕][爱慕][爱慕]")
  // doc 元数据只挂第一条 origin
  let doc = ext(batch.origins[0], @sem.HONGGUO_EXT_DOC)
  assert_eq(doc.get("envelope"), Some(@jsonlib.Json::string("web")))
  let data_extra = object_of(doc.get("data_extra"))
  match data_extra.get("has_more") {
    Some(@jsonlib.Json::False) => ()
    _ => fail("expect has_more=false")
  }
  assert_eq(data_extra.get("next_query_time_ms"), Some(@jsonlib.Json::string("60000")))
}

test "Web 空窗口：无记录、无崩溃" {
  let batch = import_text(web_empty)
  assert_eq(batch.records.length(), 0)
  assert_eq(batch.origins.length(), 0)
}

test "Web 原始 item 进 hongguo.raw（四键 + 未知键）" {
  let batch = import_text(web_variants)
  // 5 条里：坏 id 仍导入（源 id 为 "0" 非空）、空文本跳过、超界/负毫秒记录存在但无时间
  assert_eq(batch.records.length(), 4)
  let o = origin_of(batch, "0")
  let raw = ext(o, @sem.HONGGUO_EXT_RAW)
  assert_eq(raw.get("content"), Some(@jsonlib.Json::string("坏 id")))
  assert_eq(raw.get("id"), Some(@jsonlib.Json::string("0")))
  let o2 = origin_of(batch, "7710000000000000003")
  let raw2 = ext(o2, @sem.HONGGUO_EXT_RAW)
  assert_true(raw2.contains("unknown_key"))
  let paths = loss_paths(batch)
  assert_true(paths.contains("[1]"))
  assert_true(paths.contains("[2].offset_time_ms"))
  assert_true(paths.contains("[4].offset_time_ms"))
}

test "App 合成 4 条：官方位置枚举 0/1/2 + 非法回退" {
  let batch = import_text(app_sample)
  assert_eq(batch.records.length(), 4)
  let scroll = by_id(batch, "8800000000000000001")
  assert_eq(placement_of_rec(scroll), Some(@v3.Placement::PLACEMENT_SCROLL_RTL))
  assert_eq(position_of_rec(scroll), Some(12340U))
  assert_eq(text_of(scroll), "滚动弹幕")
  let top = by_id(batch, "8800000000000000002")
  assert_eq(placement_of_rec(top), Some(@v3.Placement::PLACEMENT_TOP))
  let bottom = by_id(batch, "8800000000000000003")
  assert_eq(placement_of_rec(bottom), Some(@v3.Placement::PLACEMENT_BOTTOM))
  let invalid = by_id(batch, "8800000000000000004")
  assert_eq(placement_of_rec(invalid), Some(@v3.Placement::PLACEMENT_SCROLL_RTL))
  assert_true(loss_paths(batch).contains("[3].expand.danmaku_position_type"))
}

test "App create_timestamp → send_time（Unix 秒）" {
  let batch = import_text(app_sample)
  let r = by_id(batch, "8800000000000000001")
  match send_ts_of(r) {
    Some(ts) => {
      assert_eq(ts.seconds, 1794998625L)
      assert_eq(ts.nanos, 0)
    }
    None => fail("expect send_time")
  }
}

test "App digg_count 进 hongguo.signals，不进 WeightSignal" {
  let batch = import_text(app_sample)
  assert_eq(batch.weight_signals.length(), 0)
  let o = origin_of(batch, "8800000000000000001")
  let signals = ext(o, @sem.HONGGUO_EXT_SIGNALS)
  assert_eq(signals.get("digg_count"), Some(@jsonlib.Json::number(12.0)))
}

test "App 作者 ID 进 author" {
  let batch = import_text(app_sample)
  let r = by_id(batch, "8800000000000000001")
  match r.data {
    Some(d) =>
      match d.author {
        Some(a) =>
          match a.id {
            Some(id) => assert_eq(id.id, "u-1")
            None => fail("expect author id")
          }
        None => fail("expect author")
      }
    None => fail("expect data")
  }
}

test "App 空窗口" {
  let batch = import_text(app_empty)
  assert_eq(batch.records.length(), 0)
}

test "App 边界：坏时间/坏时间戳/空文本跳过 + Lossy 拒绝" {
  match try_import(app_variants) {
    Err(@adapter_api.AdapterError::LossyReimportRejected(_)) => ()
    _ => fail("expect LossyReimportRejected")
  }
}

test "所有正常记录通过 validate_record" {
  for text in [real_web_response, real_web_cursor, app_sample] {
    let batch = import_text(text)
    for r in batch.records {
      assert_eq(@validation.validate_record(r).length(), 0)
    }
  }
}

test "import_bytes：原始数据整块附件 + sha256" {
  for text in [real_web_response, app_sample] {
    let batch = import_text(text)
    assert_eq(batch.attachments.length(), 1)
    assert_eq(@utf8.decode(batch.attachments[0].data), text)
    let hash = Bytes::from_array(@crypto.sha256(@utf8.encode(text)))
    assert_eq(batch.attachments[0].sha256, hash)
  }
}

test "AdapterInfo：id/version/format" {
  let a = HongguoJsonAdapter::new()
  let info = @adapter_api.DanmakuAdapter::info(a)
  assert_eq(info.id, "dan_any.adapter.hongguo-json")
  assert_eq(info.version, "0.1.0")
  assert_eq(info.format_string(), "hongguo.json")
}

///|
test "无 id：origin_id 使用内容摘要退化材料" {
  let b = import_text("{\"isSuccess\":true,\"data\":{\"items\":[{\"id\":\"\",\"content\":\"无 ID\",\"offset_time_ms\":\"1000\"}],\"has_more\":false}}")
  let d = b.records[0].content_digest.unwrap()
  let hex = @crypto.bytes_to_hex_string(d.value)
  assert_eq(
    b.origins[0].id,
    @identity.origin_id_v1(
      "hongguo",
      media_id="",
      danmaku_id="digest:\{hex}:0",
      author_id="",
    ),
  )
  assert_true(b.origins[0].source_danmaku is None)
  assert_true(@json_ext.read_platform_id(b.origins[0]) is None)
}
