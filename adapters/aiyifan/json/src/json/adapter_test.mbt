// 爱壹帆 / 酷播弹幕 JSON 适配器测试。
//
// 样本来源：2026-11-29 实测抓取（Web 通道 m10.kubb.tv/api/video/getBarrage、
// App 通道 api.tripdata.app/api/Video/GetBarrages），详见仓库外
// iyf-research/aiyifan-api-research.md。testdata.mbt 内 10 条为原样内嵌。
// 期望值来源：官方 APK kubb-1-8-1.apk（com.ppde.ppcd.video.danmaku.b.<init> 的
// position 分支）+ 官方网页前端位置枚举 QP6B + 2986 条线上样本。

///|
fn det() -> &@identity.RecordIdProvider {
  @identity.DeterministicRecordIdProvider::new(1700000000000L)
}

///|
fn import_text(text : String) -> @v3.DanmakuBundle raise {
  let a = AiyifanJsonAdapter::new()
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
fn import_web() -> @v3.DanmakuBundle raise {
  import_text(@json.aiyifan_web_sample())
}

///|
fn import_app() -> @v3.DanmakuBundle raise {
  import_text(@json.aiyifan_app_sample())
}

///|
/// 从 origin 取扩展对象
fn ext(o : @v3.OriginRecord, payload_type : String) -> Map[String, @jsonlib.Json] {
  @json_ext.read_ext_object(o, payload_type)
}

// ---------------------------------------------------------------------------
// detect / envelope
// ---------------------------------------------------------------------------

///|
test "detect：Web 与 App 两种 envelope 都命中" {
  let a = AiyifanJsonAdapter::new()
  assert_true(
    @adapter_api.DanmakuAdapter::detect(a, @utf8.encode(@json.aiyifan_web_sample())),
  )
  assert_true(
    @adapter_api.DanmakuAdapter::detect(a, @utf8.encode(@json.aiyifan_app_sample())),
  )
}

///|
test "detect：裸数组兜底" {
  let a = AiyifanJsonAdapter::new()
  let bare = "[{\"guid\":\"g1\",\"contxt\":\"hi\",\"second\":1.5,\"position\":0,\"uid\":7}]"
  assert_true(@adapter_api.DanmakuAdapter::detect(a, @utf8.encode(bare)))
}

///|
test "detect：与其它平台 JSON 互不误判（11 例）" {
  let a = AiyifanJsonAdapter::new()
  for s in [
    "{\"status\":0,\"data\":{\"items\":[]}}", // mgtv
    "{\"barrage_list\":[]}", // tencent
    "{\"count\":0,\"comments\":[]}", // ddplay
    "{\"data\":{\"danmu\":[],\"totalCount\":0}}", // baha
    "{\"code\":0,\"data\":[[1,0,16777215,\"a\",\"x\"]]}", // dplayer
    "[{\"text\":\"x\",\"time\":1}]", // artplayer
    "{\"code\":1,\"data\":{\"list\":[]}}", // 空数组
    "{\"data\":{\"info\":[{\"contxt\":\"c\",\"second\":1,\"position\":0,\"uid\":1}]}}", // 缺 guid
    "{\"data\":{\"info\":[{\"guid\":\"g\",\"second\":1}]}}", // 缺 contxt
    "{\"code\":1,\"data\":{\"result\":[{\"propertis\":\"{}\",\"playat\":1}]}}", // youku
    "not json",
  ] {
    assert_false(@adapter_api.DanmakuAdapter::detect(a, @utf8.encode(s)))
  }
}

///|
test "envelope 判别：Web 走 data.info、App 走 data.list" {
  let web = detect_envelope(@utf8.encode(@json.aiyifan_web_sample()))
  let app = detect_envelope(@utf8.encode(@json.aiyifan_app_sample()))
  match web {
    Some(AiyifanEnvelope::Web(_)) => ()
    _ => fail("Web envelope 判别失败")
  }
  match app {
    Some(AiyifanEnvelope::App(_)) => ()
    _ => fail("App envelope 判别失败")
  }
}

///|
test "envelope 判别：畸形元素混在最前也能识别（扫描而非只看 [0]）" {
  let s = "{\"data\":{\"info\":[123,{\"guid\":\"g\",\"contxt\":\"c\",\"second\":1,\"position\":0,\"uid\":9}]}}"
  match detect_envelope(@utf8.encode(s)) {
    Some(AiyifanEnvelope::Web(_)) => ()
    _ => fail("未识别出混入畸形元素的 Web envelope")
  }
}

///|
test "doc 元数据：四个字段互不覆盖（ret/msg 与 data.code/data.msg）" {
  let web = detect_envelope(@utf8.encode(@json.aiyifan_web_sample())).unwrap()
  let dw = doc_of(web)
  // 顶层 ret/msg 与内层 data_code/data_msg 是四个不同字段
  assert_true(dw.contains("ret"))
  assert_true(dw.contains("msg"))
  assert_true(dw.contains("data_code"))
  assert_true(dw.contains("data_msg"))
  // 实测样本：ret=200、data.code=0（若同名覆盖，ret 会变成 0）
  assert_eq(envelope_code(web), Some(0))
  match dw.get("ret") {
    Some(@jsonlib.Json::Number(n, ..)) => assert_eq(n.to_int(), 200)
    _ => fail("ret 应为 200")
  }
}

///|
test "doc 元数据：App 通道没有 data.code/data.msg（原样不伪造）" {
  let app = detect_envelope(@utf8.encode(@json.aiyifan_app_sample())).unwrap()
  let da = doc_of(app)
  // App 响应是 {ret,data:{list},msg} —— data 层没有 code/msg，不合成
  assert_true(da.contains("ret"))
  assert_true(da.contains("msg"))
  assert_false(da.contains("data_code"))
  assert_false(da.contains("data_msg"))
  assert_true(envelope_code(app) is None)
}

// ---------------------------------------------------------------------------
// 导入：字段映射
// ---------------------------------------------------------------------------

///|
test "导入：10 条全部成功，条数一致" {
  let b = import_web()
  assert_eq(b.records.length(), 10)
  assert_eq(b.origins.length(), 10)
  assert_eq(b.origin_links.length(), 10)
}

///|
test "导入：position 映射（0/1/2 → 滚动/顶部/底部）" {
  let b = import_web()
  // 样本前 5 条 position=1（顶部），其余 position=0（滚动）
  let placements : Array[@v3.Placement] = []
  for r in b.records {
    match r.data {
      Some(d) =>
        match d.appearance {
          Some(a) => placements.push(a.placement)
          None => placements.push(@v3.Placement::PLACEMENT_UNSPECIFIED)
        }
      None => placements.push(@v3.Placement::PLACEMENT_UNSPECIFIED)
    }
  }
  // 前 5 条全是 TOP
  for i in 0..<5 {
    assert_eq(placements[i], @v3.Placement::PLACEMENT_TOP)
  }
  // 后 5 条全是 SCROLL_RTL
  for i in 5..<10 {
    assert_eq(placements[i], @v3.Placement::PLACEMENT_SCROLL_RTL)
  }
}

///|
test "导入：second → position_ms 毫秒精度保留" {
  let b = import_web()
  let ms : Array[UInt32] = []
  for r in b.records {
    match r.data {
      Some(d) =>
        match d.time {
          Some(t) => ms.push(t.position_ms)
          None => ms.push(999999U)
        }
      None => ms.push(999999U)
    }
  }
  // 实测原值
  assert_eq(ms[0], 1099643U) // 1099.643
  assert_eq(ms[1], 2618371U) // 2618.371
  assert_eq(ms[2], 1168167U) // 1168.167
  assert_eq(ms[3], 1526033U) // 1526.033
  assert_eq(ms[4], 2232930U) // 2232.93
  assert_eq(ms[5], 1200000U) // 1200.0
  assert_eq(ms[6], 315000U) // 315.0
  assert_eq(ms[7], 833000U) // 833.0
  assert_eq(ms[8], 1519000U) // 1519.0
  assert_eq(ms[9], 753000U) // 753.0
}

///|
test "导入：color 六位/八位/空串三态" {
  let b = import_web()
  let colors : Array[UInt32?] = []
  for r in b.records {
    match r.data {
      Some(d) =>
        match d.appearance {
          Some(a) =>
            match a.font {
              Some(f) => colors.push(f.color_argb)
              None => colors.push(None)
            }
          None => colors.push(None)
        }
      None => colors.push(None)
    }
  }
  assert_eq(colors[0], Some(4294967295U)) // #ffffff
  assert_eq(colors[1], Some(4292716517U)) // #dda7e5
  assert_eq(colors[2], Some(4294836224U)) // #fe0000
  assert_eq(colors[5], Some(4278237903U)) // #ff00bacf
  assert_eq(colors[6], Some(4294836224U)) // #fffe0000
  // 空串 → 不置（第 8、9 条）
  assert_eq(colors[7], None)
  assert_eq(colors[8], None)
  assert_eq(colors[9], Some(4294967295U)) // #ffffffff
}

///|
test "导入：不发 size_px / opacity / bold（格式无此字段）" {
  let b = import_web()
  for r in b.records {
    match r.data {
      Some(d) =>
        match d.appearance {
          Some(a) =>
            match a.font {
              Some(f) => {
                assert_true(f.size_px is None)
                assert_true(f.opacity is None)
                assert_true(f.bold is None)
              }
              None => fail("font 应存在")
            }
          None => fail("appearance 应存在")
        }
      None => fail("data 应存在")
    }
  }
}

///|
test "导入：不置 send_time（addTime 是本地墙钟 + 伪造 Z）" {
  let b = import_web()
  for r in b.records {
    match r.data {
      Some(d) => assert_true(d.send_time is None)
      None => fail("data 应存在")
    }
  }
}

///|
test "导入：不发 WeightSignal" {
  let b = import_web()
  assert_eq(b.weight_signals.length(), 0)
}

///|
test "导入：作者 uid → author.id{domain=aiyifan}" {
  let b = import_web()
  match b.origins[0].source_author {
    Some(a) => {
      assert_eq(a.domain, "aiyifan")
      assert_eq(a.id, "128766027")
    }
    None => fail("source_author 应存在")
  }
}

///|
test "导入：uid=0 或缺 uid → anonymous（不伪造）" {
  let s = "{\"data\":{\"info\":[{\"guid\":\"g1\",\"contxt\":\"a\",\"second\":1,\"position\":0,\"uid\":0},{\"guid\":\"g2\",\"contxt\":\"b\",\"second\":2,\"position\":0}]}}"
  let b = import_text(s)
  assert_eq(b.records.length(), 2)
  for o in b.origins {
    match o.source_author {
      Some(a) => assert_eq(a.id, "anonymous")
      None => fail("source_author 应存在")
    }
  }
}

///|
test "导入：媒体标识 = {lid}_{vid}（= 官方 uniqueKey）" {
  let b = import_web()
  // 样本第 0 条 lid=35448 vid=877903
  match @json_ext.origin_source_media(b.origin_metas, b.origins[0]) {
    Some(m) => {
      assert_eq(m.platform, "aiyifan")
      assert_eq(m.media_id, "35448_877903")
    }
    None => fail("source_media 应存在")
  }
  // 第 1 条 lid=38166 vid=986901
  match @json_ext.origin_source_media(b.origin_metas, b.origins[1]) {
    Some(m) => assert_eq(m.media_id, "38166_986901")
    None => fail("source_media 应存在")
  }
}

///|
test "导入：App 通道无 lid/vid 时用适配器配置兜底" {
  let s = "{\"data\":{\"list\":[{\"guid\":\"g\",\"contxt\":\"x\",\"second\":1,\"position\":0,\"uid\":5}]}}"
  let a = AiyifanJsonAdapter::with_media_id("custom_media")
  let b = @adapter_api.DanmakuAdapter::import_bytes(a, @utf8.encode(s), det())
  match @json_ext.origin_source_media(b.origin_metas, b.origins[0]) {
    Some(m) => assert_eq(m.media_id, "custom_media")
    None => fail("source_media 应存在")
  }
}

///|
test "导入：source_danmaku.id = guid" {
  let b = import_web()
  match b.origins[0].source_danmaku {
    Some(sd) => {
      assert_eq(sd.domain, "aiyifan")
      assert_eq(sd.id, "95b35e1f-5a4e-4af5-96a3-4be13b9e86a5")
    }
    None => fail("source_danmaku 应存在")
  }
}

// ---------------------------------------------------------------------------
// 导入：扩展载荷
// ---------------------------------------------------------------------------

///|
test "扩展：作者信息进 aiyifan.author" {
  let b = import_web()
  let a = ext(b.origins[0], "aiyifan.author")
  assert_eq(@json_ext.jstr(a, "nickName"), Some("lawrence"))
  assert_eq(@json_ext.jstr(a, "country"), Some("美国"))
  assert_true(a.contains("avatar"))
  assert_true(a.contains("userKey"))
  assert_eq(@json_ext.jint(a, "prefix"), Some(0))
}

///|
test "扩展：good/gid 进 aiyifan.signals" {
  let b = import_web()
  // 第 1 条 good=2
  let s1 = ext(b.origins[1], "aiyifan.signals")
  assert_eq(@json_ext.jint(s1, "good"), Some(2))
  // 第 2 条 gid=3
  let s2 = ext(b.origins[2], "aiyifan.signals")
  assert_eq(@json_ext.jint(s2, "gid"), Some(3))
}

///|
test "扩展：color 原串无条件进 aiyifan.style.color_raw（保留大小写与位数）" {
  let b = import_web()
  // #ff00bacf 是 8 位形态，解析后虽与 #00bacf 同值，原串必须保留
  let s5 = ext(b.origins[5], "aiyifan.style")
  assert_eq(@json_ext.jstr(s5, "color_raw"), Some("#ff00bacf"))
  // #ffffffff 同理
  let s9 = ext(b.origins[9], "aiyifan.style")
  assert_eq(@json_ext.jstr(s9, "color_raw"), Some("#ffffffff"))
  // 空串也是合法原值 → 必须进 color_raw，保证导出逐字节还原
  let s7 = ext(b.origins[7], "aiyifan.style")
  assert_eq(@json_ext.jstr(s7, "color_raw"), Some(""))
}

///|
test "扩展：font 原串进 aiyifan.style.font" {
  let b = import_web()
  let s = ext(b.origins[0], "aiyifan.style")
  assert_eq(@json_ext.jstr(s, "font"), Some(""))
}

///|
test "扩展：addTime 原串进 aiyifan.time（不进 send_time）" {
  let b = import_web()
  let t = ext(b.origins[0], "aiyifan.time")
  assert_eq(@json_ext.jstr(t, "addTime"), Some("2023-06-25T11:34:00"))
}

///|
test "扩展：lid/vid/cid/id 进 aiyifan.media" {
  let b = import_web()
  let m = ext(b.origins[0], "aiyifan.media")
  assert_eq(@json_ext.jint(m, "lid"), Some(35448))
  assert_eq(@json_ext.jint(m, "vid"), Some(877903))
  assert_eq(@json_ext.jint(m, "cid"), Some(1))
  assert_eq(@json_ext.jint(m, "id"), Some(0))
}

///|
test "扩展：未建模字段进 aiyifan.raw（isLike/isDeleted/reportCount/processContext/isOfficalUP）" {
  let b = import_web()
  let r = ext(b.origins[0], "aiyifan.raw")
  assert_true(r.contains("isLike"))
  assert_eq(@json_ext.jint(r, "isDeleted"), Some(0))
  assert_eq(@json_ext.jint(r, "reportCount"), Some(0))
  assert_true(r.contains("processContext"))
  assert_true(r.contains("isOfficalUP"))
}

///|
test "扩展：uid 被标准语义消费后从 raw 摘掉" {
  let b = import_web()
  let r = ext(b.origins[0], "aiyifan.raw")
  assert_false(r.contains("uid"))
}

///|
test "扩展：doc 元数据每条都带" {
  let b = import_web()
  for o in b.origins {
    let d = @utf8.decode(@json_ext.find_origin_ext(b.origin_metas, o, "aiyifan.doc").unwrap().data.clamped_view())
    assert_true(d.contains("ret"))
  }
}

///|
test "扩展：扩展载荷无重复 payload_type" {
  let b = import_web()
  for o in b.origins {
    let seen : Array[String] = []
    for e in o.extensions {
      for s in seen {
        assert_true(s != e.payload_type)
      }
      seen.push(e.payload_type)
    }
  }
}

///|
test "扩展：App 通道无 Web 专有字段时不写对应载荷" {
  let b = import_app()
  let r = ext(b.origins[0], "aiyifan.raw")
  // App 通道没有 isDeleted/reportCount/processContext 等
  assert_false(r.contains("isDeleted"))
  assert_false(r.contains("reportCount"))
  // addTime 也没有 → aiyifan.time 不存在
  assert_eq(ext(b.origins[0], "aiyifan.time").keys().to_array().length(), 0)
  // media 也没有
  assert_eq(ext(b.origins[0], "aiyifan.media").keys().to_array().length(), 0)
}

// ---------------------------------------------------------------------------
// 导入：边界
// ---------------------------------------------------------------------------

///|
test "导入边界：空文本弹幕跳过 + FieldLoss" {
  let s = "{\"data\":{\"info\":[{\"guid\":\"g1\",\"contxt\":\"\",\"second\":1,\"position\":0,\"uid\":1},{\"guid\":\"g2\",\"contxt\":\"ok\",\"second\":2,\"position\":0,\"uid\":2}]}}"
  let b = import_text(s)
  assert_eq(b.records.length(), 1)
  match b.preservation {
    Some(p) => {
      assert_true(p.field_losses.length() > 0)
      assert_true(p.field_losses[0].field_path.contains("contxt"))
    }
    None => fail("preservation 应存在")
  }
}

///|
test "导入边界：纯空白文本同样跳过" {
  let s = "{\"data\":{\"info\":[{\"guid\":\"g1\",\"contxt\":\"   \\t \",\"second\":1,\"position\":0,\"uid\":1}]}}"
  let b = import_text(s)
  assert_eq(b.records.length(), 0)
}

///|
test "导入边界：非对象元素跳过 + FieldLoss" {
  let s = "{\"data\":{\"info\":[123,{\"guid\":\"g\",\"contxt\":\"ok\",\"second\":1,\"position\":0,\"uid\":1}]}}"
  let b = import_text(s)
  assert_eq(b.records.length(), 1)
  match b.preservation {
    Some(p) => assert_true(p.field_losses.length() > 0)
    None => fail("preservation 应存在")
  }
}

///|
test "导入边界：负数 second → 时间置空 + FieldLoss" {
  let s = "{\"data\":{\"info\":[{\"guid\":\"g\",\"contxt\":\"ok\",\"second\":-1,\"position\":0,\"uid\":1}]}}"
  let b = import_text(s)
  assert_eq(b.records.length(), 1)
  match b.records[0].data {
    Some(d) => assert_true(d.time is None)
    None => fail("data 应存在")
  }
  match b.preservation {
    Some(p) => assert_true(p.field_losses.iter().any(l => l.field_path.contains("second")))
    None => fail("preservation 应存在")
  }
}

///|
test "导入边界：非法 position → 按滚动 + FieldLoss" {
  let s = "{\"data\":{\"info\":[{\"guid\":\"g\",\"contxt\":\"ok\",\"second\":1,\"position\":7,\"uid\":1}]}}"
  let b = import_text(s)
  match b.records[0].data {
    Some(d) =>
      match d.appearance {
        Some(a) => assert_eq(a.placement, @v3.Placement::PLACEMENT_SCROLL_RTL)
        None => fail("appearance 应存在")
      }
    None => fail("data 应存在")
  }
  match b.preservation {
    Some(p) => assert_true(p.field_losses.iter().any(l => l.field_path.contains("position")))
    None => fail("preservation 应存在")
  }
}

///|
test "导入边界：非字符串 color → 不置颜色 + FieldLoss（原值留 raw）" {
  let s = "{\"data\":{\"info\":[{\"guid\":\"g\",\"contxt\":\"ok\",\"second\":1,\"position\":0,\"uid\":1,\"color\":123}]}}"
  let b = import_text(s)
  match b.records[0].data {
    Some(d) =>
      match d.appearance {
        Some(a) =>
          match a.font {
            Some(f) => assert_true(f.color_argb is None)
            None => fail("font 应存在")
          }
        None => fail("appearance 应存在")
      }
    None => fail("data 应存在")
  }
  // 非字符串形态必须回落到 raw（不能静默丢）
  let r = ext(b.origins[0], "aiyifan.raw")
  assert_eq(@json_ext.jint(r, "color"), Some(123))
  match b.preservation {
    Some(p) => assert_true(p.field_losses.iter().any(l => l.field_path.contains("color")))
    None => fail("preservation 应存在")
  }
}

///|
test "导入边界：缺 second 仍能识别，但该条时间置空并记 FieldLoss" {
  // 签名只认 guid+contxt（见 envelopes.mbt 说明：导出产物可能合理不含 second）。
  // 缺 second 不阻止识别，由导入侧记损失。
  let s = "{\"data\":{\"info\":[{\"guid\":\"g\",\"contxt\":\"ok\",\"position\":0,\"uid\":1}]}}"
  let a = AiyifanJsonAdapter::new()
  assert_true(@adapter_api.DanmakuAdapter::detect(a, @utf8.encode(s)))
  let b = import_text(s)
  assert_eq(b.records.length(), 1)
  match b.records[0].data {
    Some(d) => assert_true(d.time is None)
    None => fail("data 应存在")
  }
  match b.preservation {
    Some(p) => assert_true(p.field_losses.iter().any(l => l.field_path.contains("second")))
    None => fail("preservation 应存在")
  }
}

///|
test "导入边界：畸形 addTime 记 FieldLoss 但仍导入" {
  let s = "{\"data\":{\"info\":[{\"guid\":\"g\",\"contxt\":\"ok\",\"second\":1,\"position\":0,\"uid\":1,\"addTime\":\"not-a-date\"}]}}"
  let b = import_text(s)
  assert_eq(b.records.length(), 1)
  match b.preservation {
    Some(p) => assert_true(p.field_losses.iter().any(l => l.field_path.contains("addTime")))
    None => fail("preservation 应存在")
  }
}

///|
test "导入边界：非法输入 → UnsupportedFormat" {
  let r = try_import("not json")
  match r {
    Ok(_) => fail("应报错")
    Err(_) => ()
  }
}

// ---------------------------------------------------------------------------
// 保真
// ---------------------------------------------------------------------------

///|
test "保真：原始字节 EXACT_BYTE 完整内嵌" {
  let text = @json.aiyifan_web_sample()
  let b = import_text(text)
  assert_eq(b.attachments.length(), 1)
  let expect = @utf8.encode(text)
  assert_eq(b.attachments[0].data.length(), expect.length())
}

///|
test "保真：每条 origin 的 locator 是 Ordinal 且递增" {
  let b = import_web()
  for i in 0..<b.origin_links.length() {
    match b.origin_links[i].origins[0].locator {
      Some(loc) =>
        match loc.locator {
          @v3.RecordLocator_Locator::Ordinal(n) => assert_eq(n.reinterpret_as_int(), i)
          _ => fail("应为 Ordinal")
        }
      None => fail("locator 应存在")
    }
  }
}

///|
test "保真：addTime 恒产生 FieldLoss（10 条都有 addTime）" {
  let b = import_web()
  match b.preservation {
    Some(p) => {
      let n = p.field_losses.iter().filter(l => l.field_path.contains("addTime")).count()
      assert_eq(n, 10)
    }
    None => fail("preservation 应存在")
  }
}

///|
test "保真：App 通道无 addTime → 无 addTime FieldLoss" {
  let b = import_app()
  match b.preservation {
    Some(p) => {
      let n = p.field_losses.iter().filter(l => l.field_path.contains("addTime")).count()
      assert_eq(n, 0)
    }
    None => fail("preservation 应存在")
  }
}

///|
test "保真：notes 记录关键设计决策" {
  let b = import_web()
  match b.preservation {
    Some(p) =>
      match p.note {
        Some(n) => {
          assert_true(n.contains("position 0/1/2"))
          assert_true(n.contains("不发 size_px"))
          assert_true(n.contains("不发 WeightSignal"))
          assert_true(n.contains("addTime"))
        }
        None => fail("note 应存在")
      }
    None => fail("preservation 应存在")
  }
}

///|
test "保真：adapter info 的 id/format" {
  let a = AiyifanJsonAdapter::new()
  let i = @adapter_api.DanmakuAdapter::info(a)
  assert_eq(i.id, "dan_any.adapter.aiyifan-json")
  assert_eq(i.format_string(), "aiyifan.json")
  assert_eq(i.version, "0.1.0")
}

// ---------------------------------------------------------------------------
// 回归：自查抓到的两个真实缺陷（2026-11-29）
// ---------------------------------------------------------------------------

///|
test "回归：uid 为 null 的条目不让整份文件失去识别（detect 不要求 uid 是数值）" {
  // 官方偶有 uid:null（会员注销等）。若把 uid 纳入签名，一条畸形条目就会让整份文件被拒。
  let s = "{\"data\":{\"info\":[{\"guid\":\"g1\",\"contxt\":\"a\",\"second\":1,\"position\":0,\"uid\":null},{\"guid\":\"g2\",\"contxt\":\"b\",\"second\":2,\"position\":0,\"uid\":7}]}}"
  let a = AiyifanJsonAdapter::new()
  assert_true(@adapter_api.DanmakuAdapter::detect(a, @utf8.encode(s)))
  let b = import_text(s)
  assert_eq(b.records.length(), 2)
  // uid:null → anonymous，不伪造
  match b.origins[0].source_author {
    Some(x) => assert_eq(x.id, "anonymous")
    None => fail("source_author 应存在")
  }
  // 原值留在 raw（不能静默丢）
  assert_true(ext(b.origins[0], "aiyifan.raw").contains("uid"))
}

///|
test "回归：uid 为字符串形态也进 raw（标准侧按数字消费，字符串保留原值）" {
  let s = "{\"data\":{\"info\":[{\"guid\":\"g\",\"contxt\":\"x\",\"second\":1,\"position\":0,\"uid\":\"123\"}]}}"
  let b = import_text(s)
  // 字符串 uid 被标准语义消费（author=123）
  match b.origins[0].source_author {
    Some(x) => assert_eq(x.id, "123")
    None => fail("source_author 应存在")
  }
  // 且从 raw 摘掉（避免导出时重复写同名键）
  assert_false(ext(b.origins[0], "aiyifan.raw").contains("uid"))
}

///|
test "回归：非字符串 addTime 不静默丢失（落 raw 并能在导出回放）" {
  // 字符串形态进 aiyifan.time；非字符串（数字/null/对象）必须落 raw，
  // 否则既不在专用载荷也不在 raw —— 永久丢失。
  let s = "{\"data\":{\"info\":[{\"guid\":\"g\",\"contxt\":\"x\",\"second\":1,\"position\":0,\"uid\":1,\"addTime\":12345}]}}"
  let b = import_text(s)
  assert_true(ext(b.origins[0], "aiyifan.raw").contains("addTime"))
  assert_false(ext(b.origins[0], "aiyifan.time").contains("addTime"))
}

///|
test "回归：字符串 addTime 进 time 载荷且从 raw 摘掉" {
  let s = "{\"data\":{\"info\":[{\"guid\":\"g\",\"contxt\":\"x\",\"second\":1,\"position\":0,\"uid\":1,\"addTime\":\"2024-01-02T03:04:00\"}]}}"
  let b = import_text(s)
  assert_eq(
    @json_ext.jstr(ext(b.origins[0], "aiyifan.time"), "addTime"),
    Some("2024-01-02T03:04:00"),
  )
  assert_false(ext(b.origins[0], "aiyifan.raw").contains("addTime"))
}

///|
test "回归：prefix/gid 为字符串形态时仍在专用载荷（不落 raw）" {
  let s = "{\"data\":{\"info\":[{\"guid\":\"g\",\"contxt\":\"x\",\"second\":1,\"position\":0,\"uid\":1,\"prefix\":\"3\",\"gid\":\"2\"}]}}"
  let b = import_text(s)
  assert_true(ext(b.origins[0], "aiyifan.author").contains("prefix"))
  assert_true(ext(b.origins[0], "aiyifan.signals").contains("gid"))
  // 不重复出现在 raw
  assert_false(ext(b.origins[0], "aiyifan.raw").contains("prefix"))
  assert_false(ext(b.origins[0], "aiyifan.raw").contains("gid"))
}

///|
test "回归：未知字段进 raw 并能往返" {
  let s = "{\"data\":{\"info\":[{\"guid\":\"g\",\"contxt\":\"x\",\"second\":1,\"position\":0,\"uid\":1,\"futureField\":{\"nested\":true}}]}}"
  let b = import_text(s)
  assert_true(ext(b.origins[0], "aiyifan.raw").contains("futureField"))
  let t = AiyifanJsonTransformer::new()
  let out = @utf8.decode(
    @adapter_api.DanmakuTransformer::export_bytes(t, b).clamped_view(),
  )
  assert_true(out.contains("futureField"))
}

///|
test "回归：非字符串 color 往返后仍是原形态（不写成字符串也不丢）" {
  let s = "{\"data\":{\"info\":[{\"guid\":\"g\",\"contxt\":\"x\",\"second\":1,\"position\":0,\"uid\":1,\"color\":123}]}}"
  let b = import_text(s)
  // 标准侧拿不到颜色 → 记损失
  match b.preservation {
    Some(p) => assert_true(p.field_losses.iter().any(l => l.field_path.contains("color")))
    None => fail("preservation 应存在")
  }
  let t = AiyifanJsonTransformer::new()
  let out = @utf8.decode(
    @adapter_api.DanmakuTransformer::export_bytes(t, b).clamped_view(),
  )
  // 原值 123（数字）在产物里，不是 "#..." 字符串
  assert_true(out.contains("\"color\":123"))
}

///|
test "回归：非法 second 保留在 raw 并能原样导出（不被洗成 0）" {
  let s = "{\"data\":{\"info\":[{\"guid\":\"g\",\"contxt\":\"x\",\"second\":-5,\"position\":0,\"uid\":1}]}}"
  let b = import_text(s)
  assert_true(ext(b.origins[0], "aiyifan.raw").contains("second"))
  let t = AiyifanJsonTransformer::new()
  let out = @utf8.decode(
    @adapter_api.DanmakuTransformer::export_bytes(t, b).clamped_view(),
  )
  // 原值 -5 回放，不是 0
  assert_true(out.contains("\"second\":-5"))
}

///|
test "回归：非法 position 保留在 raw 并能原样导出（不被洗成 0）" {
  let s = "{\"data\":{\"info\":[{\"guid\":\"g\",\"contxt\":\"x\",\"second\":1,\"position\":7,\"uid\":1}]}}"
  let b = import_text(s)
  assert_true(ext(b.origins[0], "aiyifan.raw").contains("position"))
  let t = AiyifanJsonTransformer::new()
  let out = @utf8.decode(
    @adapter_api.DanmakuTransformer::export_bytes(t, b).clamped_view(),
  )
  // 原值 7 回放，不是折叠后的 0
  assert_true(out.contains("\"position\":7"))
}

///|
test "回归：合法 second/position 不重复出现在 raw（避免导出双写）" {
  let s = "{\"data\":{\"info\":[{\"guid\":\"g\",\"contxt\":\"x\",\"second\":1.5,\"position\":1,\"uid\":1}]}}"
  let b = import_text(s)
  assert_false(ext(b.origins[0], "aiyifan.raw").contains("second"))
  assert_false(ext(b.origins[0], "aiyifan.raw").contains("position"))
}

///|
test "无 guid：origin_id 使用内容摘要退化材料" {
  let text = "{\"data\":{\"info\":[{\"guid\":\"\",\"contxt\":\"无 ID\",\"second\":1,\"position\":0,\"uid\":1}]}}"
  let b = import_text(text)
  let d = b.records[0].content_digest.unwrap()
  let hex = @crypto.bytes_to_hex_string(d.value)
  assert_eq(
    b.origins[0].id,
    @identity.origin_id_v1(
      "aiyifan",
      media_id="",
      danmaku_id="digest:\{hex}:0",
      author_id="1",
    ),
  )
  assert_true(b.origins[0].source_danmaku is None)
  assert_true(@json_ext.read_platform_id(b.origins[0]) is None)
  let adapter : &@adapter_api.DanmakuAdapter = AiyifanJsonAdapter::new()
  let transformer : &@adapter_api.DanmakuTransformer = AiyifanJsonTransformer::new()
  @contract.assert_no_id_roundtrip_stable(adapter, transformer, @utf8.encode(text))
}
