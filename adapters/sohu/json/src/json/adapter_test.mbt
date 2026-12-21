// 搜狐视频 JSON 适配器测试。
// 样本：线上真实 dmh5/dmListAll 响应（5 / 13 / 20 条）+ 空分片 + 边界合成样本。
// 期望值来源：官方 Web（danmu_f70e7a.js）与官方 APK 10.2.82 的 SohuDanmuParser。

///|
fn det() -> &@identity.RecordIdProvider {
  @identity.DeterministicRecordIdProvider::new(1700000000000L)
}

///|
fn import_text(text : String) -> @v3.DanmakuBundle raise {
  let a = SohuJsonAdapter::new()
  @adapter_api.DanmakuAdapter::import_bytes(a, @utf8.encode(text), det())
}

///|
fn import_text_media(text : String, media : String) -> @v3.DanmakuBundle raise {
  let a = SohuJsonAdapter::with_media_id(media)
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
  let a = SohuJsonAdapter::new()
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
fn size_of(rec : @v3.DanmakuRecord) -> UInt32? {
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
fn send_ts_of(rec : @v3.DanmakuRecord) -> (Int64, Int)? {
  match rec.data {
    Some(d) =>
      match d.send_time {
        Some(ts) => Some((ts.seconds, ts.nanos))
        None => None
      }
    None => None
  }
}

///|
fn tags_of(rec : @v3.DanmakuRecord) -> Array[@v3.Tag] {
  match rec.data {
    Some(d) =>
      match d.classification {
        Some(c) => c.tags
        None => []
      }
    None => []
  }
}

///|
fn author_of(rec : @v3.DanmakuRecord) -> String? {
  match rec.data {
    Some(d) =>
      match d.author {
        Some(a) =>
          match a.id {
            Some(id) => Some(id.id)
            None => None
          }
        None => None
      }
    None => None
  }
}

///|
fn loss_paths(batch : @v3.DanmakuBundle) -> Array[String] {
  match batch.preservation {
    Some(p) => p.field_losses.map(l => l.field_path)
    None => []
  }
}

test "detect：完整响应 / info-only / 空分片通过" {
  assert_true(detect_text(real_response))
  assert_true(detect_text(real_info_only))
  assert_true(detect_text(real_empty))
  assert_true(detect_text(real_curated))
  assert_true(detect_text(real_variants))
}

test "detect：其它平台与伪造形态拒绝" {
  assert_false(detect_text(""))
  assert_false(detect_text("not json"))
  assert_false(detect_text("[]"))
  assert_false(detect_text("{}"))
  // 空 comments 但没有 dfopt，不足以确认搜狐
  assert_false(detect_text("{\"comments\":[]}"))
  // 人人视频的 d+p 形态
  assert_false(detect_text("{\"data\":[{\"d\":\"hi\",\"p\":\"1.0,1,25,16777215,0,0,1,2\"}]}"))
  // dango 的弹弹play 形态
  assert_false(detect_text("{\"comments\":[{\"p\":\"1.0,1,16777215,1\",\"m\":\"hi\"}]}"))
  // info 存在但不是搜狐 info
  assert_false(detect_text("{\"info\":{\"foo\":1}}"))
}

test "完整响应：5 条全部导入、字段映射与 validate 全绿" {
  let batch = import_text(real_response)
  assert_eq(batch.records.length(), 5)
  assert_eq(batch.origins.length(), 5)
  assert_eq(batch.attachments.length(), 1)
  assert_eq(batch.weight_signals.length(), 0)
  // 全部记录 validate_record 0 issues
  for r in batch.records {
    assert_eq(@validation.validate_record(r).length(), 0)
    assert_eq(placement_of_rec(r), Some(@v3.Placement::PLACEMENT_SCROLL_RTL))
    assert_eq(size_of(r), None)
    assert_eq(tags_of(r).length(), 0)
  }
  // 第一条
  let r0 = by_id(batch, "1205176780117331968")
  assert_eq(text_of(r0), "弹幕取消")
  assert_eq(position_of(r0), Some(10000U))
  assert_eq(color_of(r0), Some(4294967295U))
  assert_eq(author_of(r0), Some("436486098"))
  assert_eq(send_ts_of(r0), Some((1770536535L, 481000000)))
  // uid="0" 保留为不透明 ID（官方不做匿名折叠）
  let r1 = by_id(batch, "1227198140226002944")
  assert_eq(author_of(r1), Some("0"))
  // 媒体标识取 info.vid
  assert_eq(@json_ext.origin_source_media(batch.origin_metas, batch.origins[0]).unwrap().media_id, "10129772")
  // 原始字节附件
  assert_eq(batch.attachments[0].data, @utf8.encode(real_response))
  assert_eq(
    batch.attachments[0].sha256,
    Bytes::from_array(@crypto.sha256(@utf8.encode(real_response))),
  )
}

test "info-only：等价导入，导出与原文逐字节一致" {
  let batch = import_text(real_info_only)
  assert_eq(batch.records.length(), 5)
  assert_eq(@json_ext.origin_source_media(batch.origin_metas, batch.origins[0]).unwrap().media_id, "10129772")
  let t : &@adapter_api.DanmakuTransformer = SohuJsonTransformer::new()
  let out = @adapter_api.DanmakuTransformer::export_bytes(t, batch)
  assert_eq(out, @utf8.encode(real_info_only))
}

test "空分片：0 记录、detect 通过、原始字节保留" {
  let batch = import_text(real_empty)
  assert_eq(batch.records.length(), 0)
  assert_eq(batch.attachments.length(), 1)
  assert_eq(batch.attachments[0].data, @utf8.encode(real_empty))
  // 无记录承载 doc：导出回落为默认空响应（原始字节在附件）
  let t : &@adapter_api.DanmakuTransformer = SohuJsonTransformer::new()
  let out = @adapter_api.DanmakuTransformer::export_bytes(t, batch)
  let text = match @utf8.decode(out) {
    s => s
  }
  assert_true(text.contains("\"comments\":[]"))
  assert_true(text.contains("\"dfopt\""))
}

test "真实 22 条变体：导出与原文逐字节一致，覆盖所有 t 形态" {
  let batch = import_text(real_curated)
  assert_eq(batch.records.length(), 22)
  for r in batch.records {
    assert_eq(@validation.validate_record(r).length(), 0)
  }
  // 至少一条非白颜色来自 t.c
  let mut colored = 0
  for r in batch.records {
    match color_of(r) {
      Some(c) =>
        if c != 4294967295U {
          colored += 1
        }
      None => ()
    }
  }
  assert_true(colored > 0)
  let t : &@adapter_api.DanmakuTransformer = SohuJsonTransformer::new()
  let out = @adapter_api.DanmakuTransformer::export_bytes(t, batch)
  assert_eq(out, @utf8.encode(real_curated))
}

test "22 条真实样本覆盖全部 t 组合（form/p/m/s/vip）" {
  let batch = import_text(real_curated)
  let forms = Map([])
  let ps = Map([])
  let ms = Map([])
  let ss = Map([])
  let vips = Map([])
  for o in batch.origins {
    let st = ext(o, @sem.SOHU_EXT_STYLE)
    match st.get("form") {
      Some(v) => forms[v.stringify()] = true
      None => ()
    }
    for pair in [("p", ps), ("m", ms), ("s", ss), ("vip", vips)] {
      match st.get(pair.0) {
        Some(v) => pair.1[v.stringify()] = true
        None => ()
      }
    }
  }
  // df 与对象两种形态
  assert_true(forms.contains("\"df\""))
  assert_true(forms.contains("\"object\""))
  // p=t/m/b 与 m=l/f 都出现
  for k in ["\"t\"", "\"m\"", "\"b\""] {
    assert_true(ps.contains(k))
  }
  for k in ["\"l\"", "\"f\""] {
    assert_true(ms.contains(k))
  }
  // 字号代码 s/m/l 与旧的 22px 都出现
  for k in ["\"s\"", "\"m\"", "\"l\"", "\"22px\""] {
    assert_true(ss.contains(k))
  }
  // vip 1/2 都出现
  assert_true(vips.contains("1"))
  assert_true(vips.contains("2"))
}

test "t 为对象的 20 条：颜色取 t.c，导出逐字节一致" {
  let batch = import_text(real_object_t)
  assert_eq(batch.records.length(), 20)
  let t : &@adapter_api.DanmakuTransformer = SohuJsonTransformer::new()
  let out = @adapter_api.DanmakuTransformer::export_bytes(t, batch)
  assert_eq(out, @utf8.encode(real_object_t))
}

test "边界样本：跳过/损失/颜色/时间/ID 兜底" {
  let batch = import_text(real_variants)
  assert_eq(batch.records.length(), 13)
  let paths = loss_paths(batch)
  assert_true(paths.any(p => p.has_suffix(".c")))
  assert_true(paths.any(p => p.has_suffix(".v")))
  assert_true(paths.any(p => p.has_suffix(".t")))
  assert_true(paths.any(p => p.has_suffix(".t.c")))
  assert_true(paths.any(p => p.has_suffix(".created")))
  assert_true(paths.any(p => p.has_suffix(".i")))
  // JSON 字符串对象形态的 t → 红色
  let red = by_text(batch, "字符串选项")
  assert_eq(color_of(red), Some(4294901760U))
  // 缺 t / 坏 t / 缺 c 的 t 都回退 info.dfopt.c（白）
  assert_eq(color_of(by_text(batch, "缺 t")), Some(4294967295U))
  assert_eq(color_of(by_text(batch, "坏 t")), Some(4294967295U))
  assert_eq(color_of(by_text(batch, "选项缺 c")), Some(4294967295U))
  // 坏颜色 → 颜色置空
  assert_eq(color_of(by_text(batch, "坏颜色")), None)
  // 秒边界
  assert_eq(position_of(by_text(batch, "边界秒")), Some(4294967000U))
  assert_eq(position_of(by_text(batch, "超界秒")), None)
  assert_eq(position_of(by_text(batch, "小数秒")), None)
  assert_eq(position_of(by_text(batch, "字符串秒")), None)
  // 只有 dd 时 send_time 兜底（2 位小数 → 250ms）
  assert_eq(send_ts_of(by_text(batch, "只有 dd")), Some((1700000005L, 250000000)))
  assert_eq(send_ts_of(by_text(batch, "坏 created")), None)
  // 缺 i：记录 id 由 Provider 生成，source_danmaku / platform_id 均不设置
  let no_id = by_text(batch, "缺 id")
  assert_eq(no_id.id.length(), 36)
  match @contract.first_origin_of(batch, no_id.id) {
    Some(o) => {
      assert_true(o.source_danmaku is None)
      assert_true(@json_ext.read_platform_id(o) is None)
    }
    None => fail("no_id origin 缺失")
  }
  // 全部记录 validate 通过
  for r in batch.records {
    assert_eq(@validation.validate_record(r).length(), 0)
  }
}

test "边界样本：跳过条目按序位保存并可回放" {
  let batch = import_text(real_variants)
  let mut skipped_ext : Map[String, @jsonlib.Json] = Map([])
  for o in batch.origins {
    let e = ext(o, @sem.SOHU_EXT_SKIPPED)
    if e.length() > 0 {
      skipped_ext = e
    }
  }
  match skipped_ext.get("items") {
    Some(@jsonlib.Json::Array(entries)) => assert_eq(entries.length(), 3)
    _ => fail("sohu.skipped 缺失")
  }
}

test "未知键与 recommend_comments：不丢，原样保留" {
  let batch = import_text(real_variants)
  let o = origin_of(batch, "1000000000000000010")
  let raw = ext(o, @sem.SOHU_EXT_RAW)
  assert_eq(raw.get("extTag").unwrap().stringify(), "\"machine\"")
  assert_eq(raw.get("templateId").unwrap().stringify(), "77")
  assert_true(raw.contains("extra_unknown"))
  // recommend_comments 不导入为记录
  for r in batch.records {
    assert_true(text_of(r) != "推荐弹幕")
  }
  // 导出仍保留 recommend_comments
  let t : &@adapter_api.DanmakuTransformer = SohuJsonTransformer::new()
  let out = @adapter_api.DanmakuTransformer::export_bytes(t, batch)
  let text = match @utf8.decode(out) {
    s => s
  }
  assert_true(text.contains("\"recommend_comments\""))
  assert_true(text.contains("推荐弹幕"))
}

test "style/signals/author 载荷：命名镜像完整" {
  let batch = import_text(real_object_t)
  // 找一条 t 对象带 vip 的（若样本有）
  let o = batch.origins[0]
  let style = ext(o, @sem.SOHU_EXT_STYLE)
  assert_eq(style.get("form").unwrap().stringify(), "\"object\"")
  assert_true(style.contains("c"))
  assert_true(style.contains("s"))
  assert_true(style.contains("m"))
  assert_true(style.contains("p"))
  assert_true(style.contains("l"))
  let signals = ext(o, @sem.SOHU_EXT_SIGNALS)
  assert_true(signals.contains("fcount"))
  assert_true(signals.contains("star"))
  assert_true(signals.contains("userVip"))
  let author = ext(o, @sem.SOHU_EXT_AUTHOR)
  assert_true(author.contains("name"))
  assert_true(author.contains("photo"))
}

test "媒体标识：显式注入覆盖响应 vid" {
  let batch = import_text_media(real_response, "custom-vid")
  assert_eq(@json_ext.origin_source_media(batch.origin_metas, batch.origins[0]).unwrap().media_id, "custom-vid")
}
