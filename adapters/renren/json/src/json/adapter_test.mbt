// 人人视频 JSON 适配器测试。
// 样本：官方静态 CDN 的 207 条真实响应 + dango 保存的 6 条字段变体。
// 期望值来源：官方 Web（mapp 1.10.41）解析器/渲染器 + APK 资源旁证。

///|
fn det() -> &@identity.RecordIdProvider {
  @identity.DeterministicRecordIdProvider::new(1700000000000L)
}

///|
fn import_text(text : String) -> @v3.ImportBatch raise {
  let a = RenrenJsonAdapter::new()
  @adapter_api.DanmakuAdapter::import_bytes(a, @utf8.encode(text), det())
}

///|
fn import_text_media(text : String, media : String) -> @v3.ImportBatch raise {
  let a = RenrenJsonAdapter::with_media_id(media)
  @adapter_api.DanmakuAdapter::import_bytes(a, @utf8.encode(text), det())
}

///|
fn try_import(text : String) -> Result[@v3.ImportBatch, Error] {
  try {
    Ok(import_text(text))
  } catch {
    e => Err(e)
  }
}

///|
fn ext(o : @v3.OriginRecord, payload_type : String) -> Map[String, @jsonlib.Json] {
  @json_ext.read_ext_object(o, payload_type)
}

///|
fn by_id(batch : @v3.ImportBatch, id : String) -> @v3.DanmakuRecord {
  for r in batch.records {
    if r.id == id {
      return r
    }
  }
  abort("record not found: \{id}")
}

///|
fn origin_of(batch : @v3.ImportBatch, danmaku_id : String) -> @v3.OriginRecord {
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
fn color_of(rec : @v3.DanmakuRecord) -> UInt32? {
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
fn position_of(rec : @v3.DanmakuRecord) -> UInt32? {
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
fn send_sec_of(rec : @v3.DanmakuRecord) -> Int64? {
  match rec.data {
    Some(d) =>
      match d.send_time {
        Some(ts) => Some(ts.seconds)
        None => None
      }
    None => None
  }
}

///|
fn author_of(rec : @v3.DanmakuRecord) -> String {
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

// ---------------------------------------------------------------------------
// detect / envelope
// ---------------------------------------------------------------------------

test "detect：官方静态裸数组" {
  let a = RenrenJsonAdapter::new()
  assert_true(@adapter_api.DanmakuAdapter::detect(a, @utf8.encode(real_static)))
  match detect_envelope(@utf8.encode(real_static)) {
    Some(RenrenEnvelope::Static(_)) => ()
    _ => assert_false(true)
  }
}

test "detect：动态 danmuList 与空列表" {
  let a = RenrenJsonAdapter::new()
  assert_true(@adapter_api.DanmakuAdapter::detect(a, @utf8.encode(dynamic_empty)))
  match detect_envelope(@utf8.encode(dynamic_empty)) {
    Some(RenrenEnvelope::Dynamic(_)) => ()
    _ => assert_false(true)
  }
  assert_true(@adapter_api.DanmakuAdapter::detect(a, @utf8.encode(dynamic_two)))
}

test "detect：根级 danmuList 包装" {
  let a = RenrenJsonAdapter::new()
  assert_true(@adapter_api.DanmakuAdapter::detect(a, @utf8.encode(wrapped_items)))
  match detect_envelope(@utf8.encode(wrapped_items)) {
    Some(RenrenEnvelope::Wrapped(_)) => ()
    _ => assert_false(true)
  }
}

test "detect：data 数组包装" {
  let a = RenrenJsonAdapter::new()
  assert_true(@adapter_api.DanmakuAdapter::detect(a, @utf8.encode(wrapped_data)))
  match detect_envelope(@utf8.encode(wrapped_data)) {
    Some(RenrenEnvelope::Wrapped(_)) => ()
    _ => assert_false(true)
  }
}

test "detect：无伴随键的空 danmuList 不认" {
  let a = RenrenJsonAdapter::new()
  assert_false(@adapter_api.DanmakuAdapter::detect(a, @utf8.encode("{\"danmuList\":[]}")))
  assert_false(@adapter_api.DanmakuAdapter::detect(a, @utf8.encode("{\"data\":{\"danmuList\":[]}}")))
}

test "detect：跨平台反例不误判" {
  let a = RenrenJsonAdapter::new()
  assert_false(@adapter_api.DanmakuAdapter::detect(a, @utf8.encode(non_renren)))
  assert_false(@adapter_api.DanmakuAdapter::detect(a, @utf8.encode("{}")))
  assert_false(@adapter_api.DanmakuAdapter::detect(a, @utf8.encode("[]")))
  assert_false(@adapter_api.DanmakuAdapter::detect(a, @utf8.encode("not json")))
  assert_false(@adapter_api.DanmakuAdapter::detect(a, @utf8.encode("[{\"d\":\"x\"}]")))
}

test "detect：非 UTF-8 字节返回 false" {
  let a = RenrenJsonAdapter::new()
  let bad : Bytes = Bytes::from_array([b'\xFF', b'\xFE', b'\xFD'])
  assert_false(@adapter_api.DanmakuAdapter::detect(a, bad))
}

test "items_of：静态 / 动态 / 包装" {
  let st = detect_envelope(@utf8.encode(real_static)).unwrap()
  assert_eq(items_of(st).unwrap().length(), 207)
  let dyn_ = detect_envelope(@utf8.encode(dynamic_two)).unwrap()
  assert_eq(items_of(dyn_).unwrap().length(), 2)
  let wr = detect_envelope(@utf8.encode(wrapped_items)).unwrap()
  assert_eq(items_of(wr).unwrap().length(), 1)
}

// ---------------------------------------------------------------------------
// 真实静态样本
// ---------------------------------------------------------------------------

test "真实静态样本：207 条全部导入且顺序不变" {
  let batch = import_text(real_static)
  assert_eq(batch.records.length(), 207)
  assert_eq(batch.origins.length(), 207)
  assert_eq(batch.origin_links.length(), 207)
  assert_eq(batch.attachments.length(), 1)
  assert_eq(text_of(batch.records[0]), "怎么不更新")
  assert_eq(batch.records[0].id, "21865522")
  assert_eq(batch.records[206].id, "29897603")
}

test "真实静态样本：首条时间/颜色/发送时间/作者" {
  let batch = import_text(real_static)
  let rec = by_id(batch, "21865522")
  assert_eq(position_of(rec), Some(1000U))
  assert_eq(color_of(rec), Some(4294967295U))
  assert_eq(send_sec_of(rec), Some(1526895543L))
  assert_eq(author_of(rec), "7461967")
  assert_eq(placement_of_rec(rec), Some(@v3.Placement::PLACEMENT_SCROLL_RTL))
}

test "真实静态样本：p[7] 16 位 ID 不经 Double" {
  let batch = import_text(real_variants)
  assert_eq(batch.records[0].id, "2682123272238336")
  assert_true(batch.records[0].id != "2682123272238300")
}

test "变体样本：p[1]=0 仍是滚动，不猜位置" {
  let batch = import_text(real_variants)
  assert_eq(placement_of_rec(by_id(batch, "2682123272238336")), Some(@v3.Placement::PLACEMENT_SCROLL_RTL))
  assert_eq(placement_of_rec(by_id(batch, "2682563781150080")), Some(@v3.Placement::PLACEMENT_SCROLL_RTL))
}

test "变体样本：p[4]/p[8]/p[10] 保留" {
  let batch = import_text(real_variants)
  let o = origin_of(batch, "2682123272238336")
  let layout = ext(o, "renren.layout")
  assert_true(layout.contains("type"))
  let signals = ext(o, "renren.signals")
  assert_true(signals.contains("level"))
  assert_true(signals.contains("like_count"))
  let raw = ext(o, "renren.raw")
  assert_true(raw.contains("p"))
}

test "变体样本：p[6] 作者与 a 头像" {
  let batch = import_text(real_variants)
  let rec = by_id(batch, "2685719224026496")
  assert_eq(author_of(rec), "114234609")
  let author = ext(origin_of(batch, "2685719224026496"), "renren.author")
  match author.get("avatar") {
    Some(@jsonlib.Json::String(s)) =>
      assert_eq(s, "http://img.rr.tv/head/20211005/o_e5d1d0c3f5344121b67f0c0c09d18ced.jpeg")
    _ => fail("avatar 应当存在")
  }
}

test "变体样本：空 a 与空 e 原样保留" {
  let batch = import_text(real_variants)
  let o = origin_of(batch, "2682123272238336")
  let author = ext(o, "renren.author")
  match author.get("avatar") {
    Some(@jsonlib.Json::String(s)) => assert_eq(s, "")
    _ => fail("空 avatar 应当在 author 载荷")
  }
  let raw = ext(o, "renren.raw")
  assert_true(raw.contains("e"))
}

test "不映射 p[2] 字号、不发 opacity / Tag / WeightSignal" {
  let batch = import_text(real_variants)
  assert_eq(batch.weight_signals.length(), 0)
  for rec in batch.records {
    match rec.data {
      Some(d) => {
        match d.appearance {
          Some(a) =>
            match a.font {
              Some(f) => {
                assert_true(f.size_px is None)
                assert_true(f.opacity is None)
                assert_true(f.bold is None)
              }
              None => fail("font 应当存在")
            }
          None => fail("appearance 应当存在")
        }
        match d.classification {
          Some(c) => assert_eq(c.tags.length(), 0)
          None => fail("classification 应当存在")
        }
      }
      None => fail("data 应当存在")
    }
  }
}

test "p 原串逐字保留在 renren.raw" {
  let batch = import_text(real_static)
  let o = origin_of(batch, "21865522")
  let raw = ext(o, "renren.raw")
  match raw.get("p") {
    Some(@jsonlib.Json::String(s)) =>
      assert_eq(s, "1.000,1,25,16777215,1526895543000,0,7461967,21865522,1,0,0")
    _ => fail("p 应当在 raw")
  }
}

test "p 命名镜像进 layout/style/signals" {
  let batch = import_text(real_variants)
  let o = origin_of(batch, "2682123272238336")
  let layout = ext(o, "renren.layout")
  let style = ext(o, "renren.style")
  let signals = ext(o, "renren.signals")
  match layout.get("type") {
    Some(@jsonlib.Json::String(s)) => assert_eq(s, "0")
    _ => fail("type")
  }
  match layout.get("fixed_type") {
    Some(@jsonlib.Json::String(s)) => assert_eq(s, "0")
    _ => fail("fixed_type")
  }
  match style.get("font_size") {
    Some(@jsonlib.Json::String(s)) => assert_eq(s, "25")
    _ => fail("font_size")
  }
  match signals.get("level") {
    Some(@jsonlib.Json::String(s)) => assert_eq(s, "4")
    _ => fail("level")
  }
  match signals.get("like_count") {
    Some(@jsonlib.Json::String(s)) => assert_eq(s, "0")
    _ => fail("like_count")
  }
}

test "动态 envelope 的 doc 只挂第一条记录" {
  let batch = import_text(dynamic_two)
  assert_eq(batch.records.length(), 2)
  let d0 = ext(batch.origins[0], "renren.doc")
  assert_eq(doc_envelope(d0), "dynamic")
  match d0.get("requestId") {
    Some(@jsonlib.Json::String(s)) => assert_eq(s, "req-1")
    _ => fail("requestId")
  }
  let d1 = ext(batch.origins[1], "renren.doc")
  assert_eq(d1.size(), 0)
}

test "动态样本：p[4]=0 不置 send_time，p[8]/p[9]/p[10] 原值保留" {
  let batch = import_text(dynamic_two)
  let rec = by_id(batch, "9002")
  assert_eq(send_sec_of(rec), None)
  let o = origin_of(batch, "9002")
  let style = ext(o, "renren.style")
  match style.get("font_size") {
    Some(@jsonlib.Json::String(s)) => assert_eq(s, "18")
    _ => fail("font_size")
  }
  let raw = ext(o, "renren.raw")
  assert_true(raw.contains("e"))
}

test "动态样本：VIP 金色十进制转 ARGB" {
  let batch = import_text(dynamic_two)
  assert_eq(color_of(by_id(batch, "9001")), Some(4292653904U))
}

test "media_id 注入进 source_media" {
  let batch = import_text_media(real_static, "297185")
  let o = origin_of(batch, "21865522")
  match o.source_media {
    Some(m) => {
      assert_eq(m.platform, "renren")
      assert_eq(m.media_id, "297185")
    }
    None => fail("source_media 应当存在")
  }
}

test "原始字节整块附件" {
  let batch = import_text(real_static)
  assert_eq(@utf8.encode(real_static), batch.attachments[0].data)
}

test "未知顶层键进 raw" {
  let text = "[{\"d\":\"x\",\"p\":\"1.000,1,25,16777215,0,0,1,2,0,0,0\",\"a\":\"\",\"e\":\"\",\"future\":{\"a\":1}}]"
  let batch = import_text(text)
  let raw = ext(batch.origins[0], "renren.raw")
  assert_true(raw.contains("future"))
}
