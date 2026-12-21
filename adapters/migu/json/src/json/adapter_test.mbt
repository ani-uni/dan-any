// 咪咕视频弹幕 JSON 适配器测试。
// 样本来源：dango 项目保存的《咒术回战》真实解密响应（100 条），
// 仓库外 migu-research/migu-api-research.md。
// 期望值来源：官方 APK com.cmcc.cmvideo 6.8.10 反编译 + 官网 WWWBulletView.js。

///|
fn det() -> &@identity.RecordIdProvider {
  @identity.DeterministicRecordIdProvider::new(1700000000000L)
}

///|
fn import_text(text : String) -> @v3.DanmakuBundle raise {
  let a = MiguJsonAdapter::new()
  @adapter_api.DanmakuAdapter::import_bytes(a, @utf8.encode(text), det())
}

///|
fn import_text_media(text : String, media : String) -> @v3.DanmakuBundle raise {
  let a = MiguJsonAdapter::with_media_id(media)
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

// ---------------------------------------------------------------------------
// detect / envelope
// ---------------------------------------------------------------------------

test "detect：官方 body.result envelope" {
  let a = MiguJsonAdapter::new()
  assert_true(@adapter_api.DanmakuAdapter::detect(a, @utf8.encode(real_envelope)))
  match detect_envelope(@utf8.encode(real_envelope)) {
    Some(MiguEnvelope::Raw(_)) => ()
    _ => assert_false(true)
  }
}

test "detect：根级 result envelope" {
  let a = MiguJsonAdapter::new()
  assert_true(@adapter_api.DanmakuAdapter::detect(a, @utf8.encode(real_wrapped)))
  match detect_envelope(@utf8.encode(real_wrapped)) {
    Some(MiguEnvelope::Wrapped(_)) => ()
    _ => assert_false(true)
  }
}

test "detect：裸数组 envelope" {
  let a = MiguJsonAdapter::new()
  assert_true(@adapter_api.DanmakuAdapter::detect(a, @utf8.encode(real_bare_array)))
  match detect_envelope(@utf8.encode(real_bare_array)) {
    Some(MiguEnvelope::Bare(_)) => ()
    _ => assert_false(true)
  }
}

test "detect：空 result 数组仍识别" {
  let a = MiguJsonAdapter::new()
  assert_true(@adapter_api.DanmakuAdapter::detect(a, @utf8.encode(empty_result)))
}

test "detect：跨平台反例不误判" {
  let a = MiguJsonAdapter::new()
  assert_false(@adapter_api.DanmakuAdapter::detect(a, @utf8.encode(non_migu_object)))
  assert_false(@adapter_api.DanmakuAdapter::detect(a, @utf8.encode("{}")))
  assert_false(@adapter_api.DanmakuAdapter::detect(a, @utf8.encode("[]")))
  assert_false(@adapter_api.DanmakuAdapter::detect(a, @utf8.encode("not json")))
}

test "detect：非 UTF-8 字节返回 false" {
  let a = MiguJsonAdapter::new()
  let bad : Bytes = Bytes::from_array([b'\xFF', b'\xFE', b'\xFD'])
  assert_false(@adapter_api.DanmakuAdapter::detect(a, bad))
}

test "items_of：Raw / Wrapped / Bare 都提取到条目" {
  let raw = detect_envelope(@utf8.encode(real_envelope)).unwrap()
  assert_eq(items_of(raw).unwrap().length(), 5)
  let wrapped = detect_envelope(@utf8.encode(real_wrapped)).unwrap()
  assert_eq(items_of(wrapped).unwrap().length(), 1)
  let bare = detect_envelope(@utf8.encode(real_bare_array)).unwrap()
  assert_eq(items_of(bare).unwrap().length(), 1)
}

// ---------------------------------------------------------------------------
// 真实样本逐字段
// ---------------------------------------------------------------------------

test "真实样本：导入 5 条并保留顺序" {
  let batch = import_text(real_envelope)
  assert_eq(batch.records.length(), 5)
  assert_eq(batch.origins.length(), 5)
  assert_eq(batch.origin_links.length(), 5)
  assert_eq(batch.attachments.length(), 1)
  assert_eq(text_of(batch.records[0]), "为什么五条悟不立个束缚以今后都不吃荞麦面为代价让以后吃下的所有咒灵都是荞麦面味的")
  assert_eq(batch.records[0].id, "6869605871794310072083")
  assert_eq(position_of(batch.records[0]), Some(22000U))
  assert_eq(placement_of_rec(batch.records[0]), Some(@v3.Placement::PLACEMENT_SCROLL_RTL))
}

test "真实样本：type=5 顶部、type=4 底部" {
  let batch = import_text(real_envelope)
  let top = by_id(batch, "17248140271732407807336")
  assert_eq(placement_of_rec(top), Some(@v3.Placement::PLACEMENT_TOP))
  let bottom = by_id(batch, "16406327351738562416899")
  assert_eq(placement_of_rec(bottom), Some(@v3.Placement::PLACEMENT_BOTTOM))
}

test "真实样本：textcolor FBFFFF 去 # 解析为 ARGB" {
  let batch = import_text(real_envelope)
  assert_eq(color_of(batch.records[0]), Some(4294705151U))
}

test "空 textcolor 用官方默认 FBFFFF" {
  let text = "{\"result\":[{\"msg\":\"x\",\"playtime\":1,\"type\":\"6\",\"textcolor\":\"\",\"uid\":\"1\",\"commentId\":\"1\"}]}"
  let batch = import_text(text)
  assert_eq(color_of(batch.records[0]), Some(4294705151U))
}

test "textcolor FFFFFF 官方归一化为 FBFFFF（仅不带 # 的形态）" {
  let text = "{\"result\":[{\"msg\":\"a\",\"playtime\":1,\"type\":\"6\",\"textcolor\":\"FFFFFF\",\"uid\":\"1\",\"commentId\":\"1\"},{\"msg\":\"b\",\"playtime\":2,\"type\":\"6\",\"textcolor\":\"#FFFFFF\",\"uid\":\"1\",\"commentId\":\"2\"}]}"
  let batch = import_text(text)
  assert_eq(color_of(batch.records[0]), Some(4294705151U))
  // 带 # 的 "#FFFFFF" 官方走正常解析，保持纯白
  assert_eq(color_of(batch.records[1]), Some(4294967295U))
}

test "真实样本 real_bare_array 的 FFFFFF 归一化为 FBFFFF" {
  let batch = import_text(real_bare_array)
  assert_eq(color_of(batch.records[0]), Some(4294705151U))
}

test "真实样本：无 # 颜色 FDA5D9 解析" {
  let batch = import_text(real_envelope)
  let rec = by_id(batch, "17248140271732407807336")
  assert_eq(color_of(rec), Some(4294813145U))
}

test "真实样本：渐变取首色 + 标准 TextGradient（不再记 FieldLoss）" {
  let batch = import_text(real_envelope)
  let rec = by_id(batch, "16406327351738562416826")
  assert_eq(color_of(rec), Some(4294627994U))
  let font = rec.data.unwrap().appearance.unwrap().font.unwrap()
  assert_true(font.gradient is Some(_))
  let losses = batch.preservation.unwrap().field_losses
  assert_false(losses.any(l => l.field_path.contains("colorList")))
}

test "真实样本：tsl → send_time" {
  let batch = import_text(real_envelope)
  assert_eq(send_sec_of(batch.records[0]), Some(1794310072L))
}

test "真实样本：uid → author.id" {
  let batch = import_text(real_envelope)
  let rec = by_id(batch, "6869605871794310072083")
  match rec.data {
    Some(d) =>
      match d.author {
        Some(au) =>
          match au.id {
            Some(id) => {
              assert_eq(id.domain, "migu")
              assert_eq(id.id, "686960587")
            }
            None => assert_false(true)
          }
        None => assert_false(true)
      }
    None => assert_false(true)
  }
}

test "真实样本：media_id 注入" {
  let batch = import_text_media(real_envelope, "896207552")
  for o in batch.origins {
    match @json_ext.origin_source_media(batch.origin_metas, o) {
      Some(sm) => assert_eq(sm.media_id, "896207552")
      None => assert_false(true)
    }
  }
}

// ---------------------------------------------------------------------------
// 扩展载荷
// ---------------------------------------------------------------------------

test "扩展：raw 含 playtime/type/uid/tsl 原值" {
  let batch = import_text(real_envelope)
  let o = origin_of(batch, "6869605871794310072083")
  let raw = ext(o, @sem.MIGU_EXT_RAW)
  assert_true(raw.contains("playtime"))
  assert_true(raw.contains("type"))
  assert_true(raw.contains("uid"))
  assert_true(raw.contains("tsl"))
  assert_true(raw.contains("textsize"))
}

test "扩展：style 含合法 textcolor 与 colorList" {
  let batch = import_text(real_envelope)
  let o = origin_of(batch, "6869605871794310072083")
  let style = ext(o, @sem.MIGU_EXT_STYLE)
  assert_eq(@json_ext.jstr(style, "textcolor"), Some("FBFFFF"))
  let o2 = origin_of(batch, "16406327351738562416826")
  let style2 = ext(o2, @sem.MIGU_EXT_STYLE)
  assert_eq(@json_ext.jstr(style2, "colorList"), Some("#FAD29A,#FFCB8A,#FEB775"))
  assert_eq(@json_ext.jstr(style2, "cStart"), Some("#FAD29A"))
}

test "扩展：合法小写渐变键只在 style、不在 raw（载荷互斥）" {
  let batch = import_text(real_envelope)
  // cStart 小写（第 3 条）
  let o2 = origin_of(batch, "16406327351738562416826")
  assert_true(ext(o2, @sem.MIGU_EXT_STYLE).contains("cStart"))
  assert_false(ext(o2, @sem.MIGU_EXT_RAW).contains("cStart"))
  // cEnd 小写（第 5 条）
  let o5 = origin_of(batch, "16406327351738562416899")
  assert_true(ext(o5, @sem.MIGU_EXT_STYLE).contains("cEnd"))
  assert_false(ext(o5, @sem.MIGU_EXT_RAW).contains("cEnd"))
  // sPointX/sPointY 小写（real_bare_array）
  let b2 = import_text(real_bare_array)
  let ob = b2.origins[0]
  assert_true(ext(ob, @sem.MIGU_EXT_STYLE).contains("sPointX"))
  assert_false(ext(ob, @sem.MIGU_EXT_RAW).contains("sPointX"))
}

test "扩展：非法小写渐变键回退 raw 不进 style" {
  let text = "{\"result\":[{\"msg\":\"x\",\"playtime\":1,\"type\":\"6\",\"textcolor\":\"FBFFFF\",\"cStart\":\"not-a-color\",\"sPointX\":9,\"uid\":\"1\",\"commentId\":\"1\"}]}"
  let batch = import_text(text)
  let o = batch.origins[0]
  assert_false(ext(o, @sem.MIGU_EXT_STYLE).contains("cStart"))
  assert_true(ext(o, @sem.MIGU_EXT_RAW).contains("cStart"))
  assert_false(ext(o, @sem.MIGU_EXT_STYLE).contains("sPointX"))
  assert_true(ext(o, @sem.MIGU_EXT_RAW).contains("sPointX"))
}

test "扩展：meta 含 numid/ts/vipLevel/pic" {
  let batch = import_text(real_envelope)
  let o = origin_of(batch, "6869605871794310072083")
  let meta = ext(o, @sem.MIGU_EXT_META)
  assert_eq(@json_ext.jstr(meta, "numid"), Some("896207552"))
  assert_eq(@json_ext.jstr(meta, "ts"), Some("261110192752275"))
  assert_eq(@json_ext.jstr(meta, "pic"), Some(""))
}

test "扩展：signals 含 praiseCount/hp/priority" {
  let batch = import_text(real_envelope)
  let o = origin_of(batch, "6869605871794310072083")
  let signals = ext(o, @sem.MIGU_EXT_SIGNALS)
  assert_true(signals.contains("praiseCount"))
  assert_true(signals.contains("hp"))
  assert_true(signals.contains("priority"))
}

test "扩展：空 textcolor/非法颜色进 raw 不进 style" {
  let batch = import_text(real_envelope)
  let o = origin_of(batch, "16406327351738562416826")
  let style = ext(o, @sem.MIGU_EXT_STYLE)
  assert_false(style.contains("textcolor"))
  let raw = ext(o, @sem.MIGU_EXT_RAW)
  assert_eq(@json_ext.jstr(raw, "textcolor"), Some(""))
}

test "rich_item：全字段进入正确载荷" {
  let batch = import_text(rich_item)
  let o = batch.origins[0]
  let style = ext(o, @sem.MIGU_EXT_STYLE)
  assert_eq(@json_ext.jstr(style, "CStart"), Some("DCEEFF"))
  assert_eq(@json_ext.jstr(style, "CEnd"), Some("A0A1FF"))
  assert_eq(@json_ext.jint(style, "SPointX"), Some(0))
  let signals = ext(o, @sem.MIGU_EXT_SIGNALS)
  assert_true(signals.contains("praiseCount"))
  let meta = ext(o, @sem.MIGU_EXT_META)
  assert_eq(@json_ext.jstr(meta, "vipLevel"), Some("4"))
  assert_eq(@json_ext.jint(meta, "aiScore"), Some(3))
}

// ---------------------------------------------------------------------------
// 边界与非法输入
// ---------------------------------------------------------------------------

test "minimal_item：缺省字段不伪造" {
  let batch = import_text(minimal_item)
  assert_eq(batch.records.length(), 1)
  assert_eq(position_of(batch.records[0]), Some(0U))
  assert_eq(text_of(batch.records[0]), "hi")
  let o = batch.origins[0]
  assert_false(ext(o, @sem.MIGU_EXT_META).contains("numid"))
}

test "invalid_item：空白文本被跳过 + FieldLoss" {
  let batch = import_text(invalid_item)
  assert_eq(batch.records.length(), 0)
  assert_true(batch.preservation.unwrap().field_losses.length() > 0)
}

test "负 playtime 置空 + FieldLoss" {
  let text = "{\"result\":[{\"msg\":\"x\",\"playtime\":-1,\"type\":\"6\",\"textcolor\":\"FBFFFF\",\"uid\":\"1\",\"commentId\":\"1\"}]}"
  let batch = import_text(text)
  assert_eq(position_of(batch.records[0]), None)
  assert_true(batch.preservation.unwrap().field_losses.any(l => l.field_path.contains("playtime")))
}

test "缺 playtime 置空不伪造" {
  let text = "{\"result\":[{\"msg\":\"x\",\"type\":\"6\",\"textcolor\":\"FBFFFF\",\"uid\":\"1\",\"commentId\":\"1\"}]}"
  let batch = import_text(text)
  assert_eq(position_of(batch.records[0]), None)
}

test "非法 colorList 不进 style 进 raw" {
  let text = "{\"result\":[{\"msg\":\"x\",\"playtime\":1,\"type\":\"6\",\"textcolor\":\"FBFFFF\",\"colorList\":\"not-a-color\",\"uid\":\"1\",\"commentId\":\"1\"}]}"
  let batch = import_text(text)
  let o = batch.origins[0]
  assert_false(ext(o, @sem.MIGU_EXT_STYLE).contains("colorList"))
  assert_true(ext(o, @sem.MIGU_EXT_RAW).contains("colorList"))
}

test "非对象元素跳过 + FieldLoss" {
  let text = "{\"result\":[1,\"x\",{\"msg\":\"ok\",\"playtime\":1,\"type\":\"6\",\"textcolor\":\"FBFFFF\",\"uid\":\"1\",\"commentId\":\"1\"}]}"
  let batch = import_text(text)
  assert_eq(batch.records.length(), 1)
  assert_true(batch.preservation.unwrap().field_losses.any(l => l.field_path == "[0]"))
}

test "非 envelope JSON → UnsupportedFormat" {
  match try_import("{}") {
    Err(_) => ()
    Ok(_) => assert_false(true)
  }
}

test "原始字节附件 SHA256" {
  let batch = import_text(real_envelope)
  assert_eq(batch.attachments[0].data, @utf8.encode(real_envelope))
  assert_eq(batch.attachments[0].sha256.length(), 32)
}
