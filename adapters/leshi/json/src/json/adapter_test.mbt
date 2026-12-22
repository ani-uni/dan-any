// 乐视视频 JSON 适配器测试（一手线上响应 + 合成边界样本）。

///|
fn det() -> &@identity.RecordIdProvider {
  @identity.DeterministicRecordIdProvider::new(1700000000000L)
}

///|
fn import_text(text : String) -> @v3.DanmakuBundle raise {
  let a = LeshiJsonAdapter::new()
  @adapter_api.DanmakuAdapter::import_bytes(a, @utf8.encode(text), det())
}

///|
fn import_text_media(text : String, media : String) -> @v3.DanmakuBundle raise {
  let a = LeshiJsonAdapter::with_media_id(media)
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
  let a = LeshiJsonAdapter::new()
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
fn ms_of(rec : @v3.DanmakuRecord) -> UInt32? {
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
fn color_of_rec(rec : @v3.DanmakuRecord) -> UInt32? {
  match rec.data {
    Some(d) =>
      match d.appearance {
        Some(a) =>
          match a.font {
            Some(f) => f.color_argb
            None => None
          }
        None => None
      }
    None => None
  }
}

///|
fn font_of_rec(rec : @v3.DanmakuRecord) -> UInt32? {
  match rec.data {
    Some(d) =>
      match d.appearance {
        Some(a) =>
          match a.font {
            Some(f) => f.size_px
            None => None
          }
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
fn author_id_of_rec(rec : @v3.DanmakuRecord) -> String {
  match rec.data {
    Some(d) =>
      match d.author {
        Some(a) =>
          match a.id {
            Some(id) => id.id
            None => ""
          }
        None => ""
      }
    None => ""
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

test "detect：一手样本（纯 JSON + JSONP）/ 空窗口 / 裸数组与缺 list 拒绝" {
  assert_true(detect_text(real_segment))
  assert_true(detect_text(real_segment_jsonp))
  assert_true(detect_text(empty_segment))
  assert_false(detect_text(not_leshi))
  assert_false(detect_text(no_list))
}

test "import_bytes：非 leshi 抛 UnsupportedFormat" {
  match try_import(no_list) {
    Err(@adapter_api.AdapterError::UnsupportedFormat) => ()
    _ => fail("expect UnsupportedFormat")
  }
  match try_import("not json") {
    Err(@adapter_api.AdapterError::UnsupportedFormat) => ()
    _ => fail("expect UnsupportedFormat")
  }
}

test "一手 6 条：record id / 正文 / 毫秒时间 / 位置 / 颜色 / 字号 / 发送时间" {
  let batch = import_text(real_segment)
  assert_eq(batch.records.length(), 6)
  assert_eq(batch.origins.length(), 6)
  assert_eq(batch.origin_links.length(), 6)
  // position=1（顶）/ font=l / color=FFFFFF / start=1.415
  let r1 = by_id(batch, "7486966148112101061")
  assert_eq(text_of(r1), "第一次看—SmallGreen")
  assert_eq(ms_of(r1), Some(1415U))
  assert_eq(placement_of_rec(r1), Some(@v3.Placement::PLACEMENT_TOP))
  assert_eq(color_of_rec(r1), Some(4294967295U))
  assert_eq(font_of_rec(r1), Some(24U))
  match send_ts_of(r1) {
    Some(ts) => assert_eq(ts.seconds, 1748696614L)
    None => fail("send_time missing")
  }
  // position=3（底）/ color=FF9EE4
  let r2 = by_id(batch, "7761688960110101061")
  assert_eq(placement_of_rec(r2), Some(@v3.Placement::PLACEMENT_BOTTOM))
  assert_eq(color_of_rec(r2), Some(4294942436U))
  // position=4 / 2（官方 else 都是滚动）/ 小写颜色
  let r3 = by_id(batch, "7948166831900101061")
  assert_eq(placement_of_rec(r3), Some(@v3.Placement::PLACEMENT_SCROLL_RTL))
  assert_eq(color_of_rec(r3), Some(4294967295U))
  assert_eq(font_of_rec(r3), Some(18U))
  let r5 = by_id(batch, "7959600093607101061")
  assert_eq(placement_of_rec(r5), Some(@v3.Placement::PLACEMENT_SCROLL_RTL))
  assert_eq(author_id_of_rec(r5), "265389302")
}

test "颜文字字面保留（官方 innerText 不解析）" {
  let batch = import_text(real_segment)
  let r = by_id(batch, "7895772228621101061")
  assert_true(text_of(r).contains("(✪ω✪)"))
}

test "一手样本：附件 sha256 / 原文一致 / raw 16 键 / signals" {
  let batch = import_text(real_segment)
  assert_eq(batch.attachments.length(), 1)
  assert_eq(batch.attachments[0].data, @utf8.encode(real_segment))
  let origin = origin_of(batch, "7959600093607101061")
  let raw = ext(origin, @sem.LESHI_EXT_RAW)
  assert_eq(raw.length(), 16)
  assert_eq(@json_ext.jstr(raw, "_id"), Some("7959600093607101061"))
  assert_eq(@json_ext.jstr(raw, "color"), Some("FFFFFF"))
  let signals = ext(origin, @sem.LESHI_EXT_SIGNALS)
  assert_eq(signals.length(), 8)
  assert_eq(@json_ext.jstr(signals, "version"), Some("10.10.0"))
}

test "JSONP 形态：附件含外壳 / 记录与纯 JSON 相同" {
  let batch = import_text(real_segment_jsonp)
  assert_eq(batch.records.length(), 6)
  assert_true(batch.attachments[0].data.to_string().contains("vjs_175455606698871("))
  let plain = import_text(real_segment)
  assert_eq(batch.records[0].id, plain.records[0].id)
}

test "media_id 注入：origin.source_media" {
  let batch = import_text_media(real_segment, "1578861")
  let origin = origin_of(batch, "7959600093607101061")
  match @json_ext.origin_source_media(batch.origin_metas, origin) {
    Some(sm) => assert_eq(sm.media_id, "1578861")
    None => fail("source_media missing")
  }
}

test "空窗口：无记录但保留附件" {
  let batch = import_text(empty_segment)
  assert_eq(batch.records.length(), 0)
  assert_eq(batch.attachments.length(), 1)
}

test "所有正常记录通过 validate_record" {
  let batch = import_text(real_segment)
  for r in batch.records {
    assert_eq(@validation.validate_record(r).length(), 0)
  }
}

test "一手合法样本不发 FieldLoss（font 档位映射除外）" {
  let batch = import_text(real_segment)
  let paths = loss_paths(batch)
  // font 档位→像素是官方 CSS 值，按 spec 每条记 1 个 FieldLoss
  assert_eq(paths.length(), 6)
  for p in paths {
    assert_true(p.has_suffix(".font"))
  }
}

///|
test "无 _id：origin_id 使用内容摘要退化材料" {
  let b = import_text("{\"code\":200,\"data\":{\"list\":[{\"uid\":1,\"start\":1,\"txt\":\"无 ID\",\"color\":\"FFFFFF\",\"font\":\"m\",\"type\":\"txt\",\"position\":4,\"addtime\":1795960009,\"from\":1,\"vip\":0,\"version\":\"0\",\"region\":\"CN\",\"appid\":0,\"sappid\":0,\"platid\":0}],\"user\":[]}}")
  let d = b.records[0].content_digest.unwrap()
  let hex = @crypto.bytes_to_hex_string(d.value)
  assert_eq(
    b.origins[0].id,
    @identity.origin_id_v1(
      "leshi",
      media_id="",
      danmaku_id="digest:\{hex}:0",
      author_id="",
    ),
  )
  assert_true(b.origins[0].source_danmaku is None)
  assert_true(@json_ext.read_platform_id(b.origins[0]) is None)
}

///|
test "start 兼容数字串（含小数）：按毫秒精确映射" {
  let text = "{\"code\":200,\"data\":{\"list\":[{\"uid\":1,\"start\":\"12.5\",\"txt\":\"字符串时间\",\"color\":\"FFFFFF\",\"font\":\"m\",\"type\":\"txt\",\"position\":4,\"addtime\":1795960009,\"from\":1,\"vip\":0,\"version\":\"0\",\"region\":\"CN\",\"appid\":0,\"sappid\":0,\"platid\":0,\"_id\":\"1234567890123456789\"}],\"user\":[]}}"
  assert_true(detect_text(text))
  let b = import_text(text)
  assert_eq(b.records.length(), 1)
  assert_eq(ms_of(b.records[0]), Some(12500U))
  assert_false(loss_paths(b).iter().any(p => p.has_suffix(".start")))
}

///|
test "裸数组输入：显式 import 接受，detect 保持保守" {
  let bare = "[{\"uid\":1,\"start\":\"12.5\",\"txt\":\"裸数组\",\"color\":\"FFFFFF\",\"font\":\"m\",\"type\":\"txt\",\"position\":4,\"addtime\":1795960009,\"from\":1,\"vip\":0,\"version\":\"0\",\"region\":\"CN\",\"appid\":0,\"sappid\":0,\"platid\":0,\"_id\":\"1234567890123456789\"},{\"uid\":2,\"start\":7,\"txt\":\"数字时间\",\"color\":\"FF00AA\",\"font\":\"l\",\"type\":\"txt\",\"position\":1,\"addtime\":1795960009,\"from\":1,\"vip\":0,\"version\":\"0\",\"region\":\"CN\",\"appid\":0,\"sappid\":0,\"platid\":0,\"_id\":\"9876543210987654321\"}]"
  assert_false(detect_text(bare))
  let b = import_text(bare)
  assert_eq(b.records.length(), 2)
  assert_eq(text_of(b.records[0]), "裸数组")
  assert_eq(ms_of(b.records[0]), Some(12500U))
  assert_eq(ms_of(b.records[1]), Some(7000U))
  assert_eq(placement_of_rec(b.records[1]), Some(@v3.Placement::PLACEMENT_TOP))
}
