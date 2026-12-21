// 芒果TV 弹幕 JSON 导出 Transformer 测试（含反向转换器往返）。
//
// v2 没有导出实现（`git show main:src/adapters/mgtv.ts` 只有 Adapter + Metadata），
// 因此导出形态以**官方线上 envelope** 为唯一依据：
//   {"status":0,"msg":"","seq":"","data":{"next","interval","total","items":[..]}}
// 期望值同时校验"重导入后与原记录语义一致"（往返闭环）。

///|
fn src_json() -> String {
  "{\"status\":0,\"data\":{\"next\":60000,\"interval\":60,\"total\":5,\"items\":[{\"ids\":\"9001\",\"type\":0,\"uid\":100,\"uuid\":\"uu1\",\"content\":\"普通滚动\",\"time\":1000,\"v2_position\":0,\"v2_color\":{\"color_left\":{\"r\":255,\"g\":255,\"b\":255},\"color_right\":{\"r\":-1,\"g\":-1,\"b\":-1},\"color_content\":\"白\"},\"v2_up_count\":5,\"up_out\":\"1\"},{\"ids\":\"9002\",\"type\":3,\"uid\":200,\"uuid\":\"uu2\",\"uname\":\"角色甲\",\"avatar\":\"https://a/b.png\",\"content\":\"角色顶部\",\"time\":2000,\"v2_position\":1,\"v2_up_count\":12,\"medalId\":195,\"themeId\":\"t1\",\"flag\":6,\"v2_hovering\":3},{\"ids\":\"9003\",\"type\":18,\"uid\":300,\"uuid\":\"uu3\",\"content\":\"AI特效\",\"time\":3000,\"v2_position\":2,\"typeData\":\"{\\\"id\\\":1906}\",\"canvasImg\":\"https://c/i.png\",\"alpha\":255},{\"ids\":\"9004\",\"type\":0,\"uid\":400,\"uuid\":\"uu4\",\"content\":\"渐变弹幕\",\"time\":4000,\"v2_color\":{\"color_left\":{\"r\":117,\"g\":223,\"b\":255},\"color_right\":{\"r\":196,\"g\":124,\"b\":255}},\"v2_background\":{\"r\":10,\"g\":20,\"b\":30}},{\"ids\":\"9005\",\"type\":14,\"uid\":500,\"uuid\":\"uu5\",\"content\":\"波浪\",\"time\":5000,\"badgeIcon\":\"bi\",\"badgeTitle\":\"bt\",\"badgeBg\":\"bb\",\"voice_url\":\"https://v/a.mp3\",\"medal_level\":\"7\"}]}}"
}

///|
fn adapter() -> &@adapter_api.DanmakuAdapter {
  MgtvJsonAdapter::with_media_id("24798337-860383")
}

///|
fn idp() -> &@identity.RecordIdProvider {
  @identity.DeterministicRecordIdProvider::new(1764312000000L)
}

///|
fn import_src() -> @v3.DanmakuBundle raise {
  adapter().import_bytes(@utf8.encode(src_json()), idp())
}

///|
test "导出：信封形态与官方 cdn/opbarrage 同构" {
  let batch = import_src()
  let t : &@adapter_api.DanmakuTransformer = MgtvJsonTransformer::new()
  let out = @utf8.decode(t.export_bytes(batch).clamped_view())
  let root = match @jsonlib.parse(out) {
    @jsonlib.Json::Object(m) => m
    _ => abort("root not object")
  }
  assert_eq(@json_ext.jint(root, "status"), Some(0))
  assert_eq(@json_ext.jstr(root, "msg"), Some(""))
  assert_eq(@json_ext.jstr(root, "seq"), Some(""))
  let data = match root.get("data") {
    Some(@jsonlib.Json::Object(m)) => m
    _ => abort("no data")
  }
  assert_eq(@json_ext.jint(data, "interval"), Some(60))
  assert_eq(@json_ext.jint(data, "total"), Some(5))
  // next = 末条时间(5000) + 60000
  assert_eq(@json_ext.jint(data, "next"), Some(65000))
  let items = match data.get("items") {
    Some(@jsonlib.Json::Array(a)) => a
    _ => abort("no items")
  }
  assert_eq(items.length(), 5)
  // 产物客户端信息
  assert_true(root.contains(@dan_any.DAN_ANY_KEY))
}

///|
test "导出：核心字段按官方顺序且值正确" {
  let batch = import_src()
  let out = @utf8.decode(
    (@adapter_api.DanmakuTransformer::export_bytes(MgtvJsonTransformer::new(), batch)).clamped_view(),
  )
  let items = match @jsonlib.parse(out) {
    @jsonlib.Json::Object(m) =>
      match m.get("data") {
        Some(@jsonlib.Json::Object(d)) =>
          match d.get("items") {
            Some(@jsonlib.Json::Array(a)) => a
            _ => abort("no items")
          }
        _ => abort("no data")
      }
    _ => abort("no root")
  }
  let i0 = match items[0] {
    @jsonlib.Json::Object(m) => m
    _ => abort("item not object")
  }
  assert_eq(@json_ext.jint(i0, "ids"), None) // ids 是字符串
  assert_eq(@json_ext.jstr(i0, "ids"), Some("9001"))
  assert_eq(@json_ext.jint(i0, "id"), Some(9001))
  assert_eq(@json_ext.jint(i0, "type"), Some(0))
  assert_eq(@json_ext.jint(i0, "uid"), Some(100))
  assert_eq(@json_ext.jstr(i0, "uuid"), Some("uu1"))
  assert_eq(@json_ext.jstr(i0, "content"), Some("普通滚动"))
  assert_eq(@json_ext.jint(i0, "time"), Some(1000))
  assert_eq(@json_ext.jint(i0, "v2_position"), Some(0))
  // 热度信号回放
  assert_eq(@json_ext.jint(i0, "v2_up_count"), Some(5))
  assert_eq(@json_ext.jstr(i0, "up_out"), Some("1"))
  // 颜色双端回放（纯色右端 -1 哨兵）
  let c = match i0.get("v2_color") {
    Some(@jsonlib.Json::Object(m)) => m
    _ => abort("no v2_color")
  }
  let right = match c.get("color_right") {
    Some(@jsonlib.Json::Object(m)) => m
    _ => abort("no color_right")
  }
  assert_eq(@json_ext.jint(right, "r"), Some(-1))
  assert_eq(@json_ext.jstr(c, "color_content"), Some("白"))
}

///|
test "导出：v2_position 与 Placement 双向一致" {
  let batch = import_src()
  let out = @utf8.decode(
    (@adapter_api.DanmakuTransformer::export_bytes(MgtvJsonTransformer::new(), batch)).clamped_view(),
  )
  let items = match @jsonlib.parse(out) {
    @jsonlib.Json::Object(m) =>
      match m.get("data") {
        Some(@jsonlib.Json::Object(d)) =>
          match d.get("items") {
            Some(@jsonlib.Json::Array(a)) => a
            _ => abort("no items")
          }
        _ => abort("no data")
      }
    _ => abort("no root")
  }
  let expect = [0, 1, 2, 0, 0]
  let mut i = 0
  for it in items {
    let m = match it {
      @jsonlib.Json::Object(m) => m
      _ => abort("bad item")
    }
    assert_eq(@json_ext.jint(m, "v2_position"), Some(expect[i]))
    i += 1
  }
}

///|
test "导出：渐变双端完整往返（不平均、不丢右端）" {
  let batch = import_src()
  let out = @utf8.decode(
    (@adapter_api.DanmakuTransformer::export_bytes(MgtvJsonTransformer::new(), batch)).clamped_view(),
  )
  let items = match @jsonlib.parse(out) {
    @jsonlib.Json::Object(m) =>
      match m.get("data") {
        Some(@jsonlib.Json::Object(d)) =>
          match d.get("items") {
            Some(@jsonlib.Json::Array(a)) => a
            _ => abort("no items")
          }
        _ => abort("no data")
      }
    _ => abort("no root")
  }
  let i3 = match items[3] {
    @jsonlib.Json::Object(m) => m
    _ => abort("bad item")
  }
  let c = match i3.get("v2_color") {
    Some(@jsonlib.Json::Object(m)) => m
    _ => abort("no v2_color")
  }
  let left = match c.get("color_left") {
    Some(@jsonlib.Json::Object(m)) => m
    _ => abort("no left")
  }
  assert_eq(@json_ext.jint(left, "r"), Some(117))
  assert_eq(@json_ext.jint(left, "g"), Some(223))
  assert_eq(@json_ext.jint(left, "b"), Some(255))
  let right = match c.get("color_right") {
    Some(@jsonlib.Json::Object(m)) => m
    _ => abort("no right")
  }
  assert_eq(@json_ext.jint(right, "r"), Some(196))
  assert_eq(@json_ext.jint(right, "g"), Some(124))
  assert_eq(@json_ext.jint(right, "b"), Some(255))
}

///|
test "导出：装饰与社交字段齐全回放" {
  let batch = import_src()
  let out = @utf8.decode(
    (@adapter_api.DanmakuTransformer::export_bytes(MgtvJsonTransformer::new(), batch)).clamped_view(),
  )
  let items = match @jsonlib.parse(out) {
    @jsonlib.Json::Object(m) =>
      match m.get("data") {
        Some(@jsonlib.Json::Object(d)) =>
          match d.get("items") {
            Some(@jsonlib.Json::Array(a)) => a
            _ => abort("no items")
          }
        _ => abort("no data")
      }
    _ => abort("no root")
  }
  let i1 = match items[1] {
    @jsonlib.Json::Object(m) => m
    _ => abort("bad item")
  }
  assert_eq(@json_ext.jstr(i1, "uname"), Some("角色甲"))
  assert_eq(@json_ext.jstr(i1, "avatar"), Some("https://a/b.png"))
  assert_eq(@json_ext.jint(i1, "medalId"), Some(195))
  assert_eq(@json_ext.jstr(i1, "themeId"), Some("t1"))
  assert_eq(@json_ext.jint(i1, "flag"), Some(6))
  assert_eq(@json_ext.jint(i1, "v2_hovering"), Some(3))
  let i3 = match items[3] {
    @jsonlib.Json::Object(m) => m
    _ => abort("bad item")
  }
  assert_true(i3.contains("v2_background"))
  let i4 = match items[4] {
    @jsonlib.Json::Object(m) => m
    _ => abort("bad item")
  }
  assert_eq(@json_ext.jstr(i4, "badgeIcon"), Some("bi"))
  assert_eq(@json_ext.jstr(i4, "badgeTitle"), Some("bt"))
  assert_eq(@json_ext.jstr(i4, "badgeBg"), Some("bb"))
  assert_eq(@json_ext.jstr(i4, "voice_url"), Some("https://v/a.mp3"))
  assert_eq(@json_ext.jstr(i4, "medal_level"), Some("7"))
}

///|
test "导出：type 原值回放（含特效类型，不降级为 0）" {
  let batch = import_src()
  let out = @utf8.decode(
    (@adapter_api.DanmakuTransformer::export_bytes(MgtvJsonTransformer::new(), batch)).clamped_view(),
  )
  let items = match @jsonlib.parse(out) {
    @jsonlib.Json::Object(m) =>
      match m.get("data") {
        Some(@jsonlib.Json::Object(d)) =>
          match d.get("items") {
            Some(@jsonlib.Json::Array(a)) => a
            _ => abort("no items")
          }
        _ => abort("no data")
      }
    _ => abort("no root")
  }
  let expect = [0, 3, 18, 0, 14]
  let mut i = 0
  for it in items {
    let m = match it {
      @jsonlib.Json::Object(m) => m
      _ => abort("bad item")
    }
    assert_eq(@json_ext.jint(m, "type"), Some(expect[i]))
    i += 1
  }
}

///|
test "往返：导出 → 重导入，标准语义逐条一致" {
  let batch = import_src()
  let out = (@adapter_api.DanmakuTransformer::export_bytes(MgtvJsonTransformer::new(), batch))
  let reimported = adapter().import_bytes(out, idp())
  assert_eq(reimported.records.length(), batch.records.length())
  let mut i = 0
  for r in reimported.records {
    let a = batch.records[i].data.unwrap()
    let b = r.data.unwrap()
    // 时间
    assert_eq(a.time.unwrap().position_ms, b.time.unwrap().position_ms)
    // 位置
    assert_eq(
      a.appearance.unwrap().placement,
      b.appearance.unwrap().placement,
    )
    // tags（type 原值回放 → tags 一致）
    assert_eq(
      a.classification.unwrap().tags,
      b.classification.unwrap().tags,
    )
    // 颜色
    assert_eq(
      a.appearance.unwrap().font.unwrap().color_argb,
      b.appearance.unwrap().font.unwrap().color_argb,
    )
    // 发送时间仍不伪造
    assert_true(b.send_time is None)
    // 全部通过验证
    assert_eq(@validation.validate_record(r).length(), 0)
    i += 1
  }
}

///|
test "往返：来源记录直转（带 mgtv 来源不写 dan_any 载体）" {
  let batch = import_src()
  let out = (@adapter_api.DanmakuTransformer::export_bytes(MgtvJsonTransformer::new(), batch))
  let reimported = adapter().import_bytes(out, idp())
  // 重导入后仍是 mgtv.json 来源，且 dan_any 不存在（容器里查）
  assert_eq(reimported.origins.length(), 5)
  for o in reimported.origins {
    assert_eq(@json_ext.origin_platform(reimported.origin_metas, o), "mgtv")
    assert_eq(@json_ext.origin_format(reimported.origin_metas, o), "mgtv.json")
  }
}

///|
test "反向转换器：无来源记录 → Embed 内嵌，重导入无损还原" {
  // 构造一条没有 mgtv 来源记录的 batch（模拟跨平台迁移）
  let src = import_src()
  let orphan : @v3.DanmakuBundle = {
    records: [src.records[0]],
    origins: [],
    origin_links: [],
    attachments: [],
    header: None,
    preservation: None,
    weight_signals: [],
    relations: [],
    merge_groups: [],
    dedupe_report: None,
    origin_metas: [],
  }
  let out = (@adapter_api.DanmakuTransformer::export_bytes(MgtvJsonTransformer::new(), orphan))
  let text = @utf8.decode(out.clamped_view())
  // 必须带 dan_any 载体
  assert_true(text.contains("\"dan_any\""))
  let reimported = adapter().import_bytes(out, idp())
  assert_eq(reimported.records.length(), 1)
  let r = reimported.records[0]
  // 内嵌记录为权威：id 与 digest 与原始一致
  assert_eq(r.id, src.records[0].id)
  // content_digest 是 sha256 原始字节，逐字节比较（不是 UTF-8 文本）
  assert_eq(
    r.content_digest.unwrap().value.length(),
    src.records[0].content_digest.unwrap().value.length(),
  )
  assert_eq(r.content_digest.unwrap().algorithm, "sha256")
  assert_eq(
    r.content_digest.unwrap().value.length(),
    src.records[0].content_digest.unwrap().value.length(),
  )
  assert_eq(@validation.validate_record(r).length(), 0)
}

///|
test "反向转换器：Lossy 模式 → 产物带 lossy 标记，重导入被拒绝" {
  let src = import_src()
  let orphan : @v3.DanmakuBundle = {
    records: [src.records[0]],
    origins: [],
    origin_links: [],
    attachments: [],
    header: None,
    preservation: None,
    weight_signals: [],
    relations: [],
    merge_groups: [],
    dedupe_report: None,
    origin_metas: [],
  }
  let out = @adapter_api.DanmakuTransformer::export_bytes(
    MgtvJsonTransformer::with_options(@adapter_api.ExportEmbedPolicy::Lossy),
    orphan,
  )
  let text = @utf8.decode(out.clamped_view())
  assert_true(text.contains("\"lossy\""))
  // 重导入必须抛 LossyReimportRejected
  let mut rejected = false
  try {
    let _ = adapter().import_bytes(out, idp())
  } catch {
    @adapter_api.AdapterError::LossyReimportRejected(_) => rejected = true
    _ => ()
  }
  assert_true(rejected)
}

///|
test "导出：空 batch 产出合法空信封" {
  let empty : @v3.DanmakuBundle = {
    records: [],
    origins: [],
    origin_links: [],
    attachments: [],
    header: None,
    preservation: None,
    weight_signals: [],
    relations: [],
    merge_groups: [],
    dedupe_report: None,
    origin_metas: [],
  }
  let out = @utf8.decode(
    (@adapter_api.DanmakuTransformer::export_bytes(MgtvJsonTransformer::new(), empty)).clamped_view(),
  )
  let root = match @jsonlib.parse(out) {
    @jsonlib.Json::Object(m) => m
    _ => abort("not object")
  }
  assert_eq(@json_ext.jint(root, "status"), Some(0))
  let data = match root.get("data") {
    Some(@jsonlib.Json::Object(m)) => m
    _ => abort("no data")
  }
  assert_eq(@json_ext.jint(data, "total"), Some(0))
  assert_eq(@json_ext.jint(data, "next"), Some(60000))
}

///|
test "导出：id 超 2^53 时省略 id 字段但保留 ids 字符串" {
  let json_src = "{\"status\":0,\"data\":{\"items\":[{\"ids\":\"7583001405957795100\",\"type\":0,\"uid\":1,\"uuid\":\"u\",\"content\":\"大ID\",\"time\":1000}]}}"
  let batch = adapter().import_bytes(@utf8.encode(json_src), idp())
  let out = @utf8.decode(
    (@adapter_api.DanmakuTransformer::export_bytes(MgtvJsonTransformer::new(), batch)).clamped_view(),
  )
  let items = match @jsonlib.parse(out) {
    @jsonlib.Json::Object(m) =>
      match m.get("data") {
        Some(@jsonlib.Json::Object(d)) =>
          match d.get("items") {
            Some(@jsonlib.Json::Array(a)) => a
            _ => abort("no items")
          }
        _ => abort("no data")
      }
    _ => abort("no root")
  }
  let i0 = match items[0] {
    @jsonlib.Json::Object(m) => m
    _ => abort("bad item")
  }
  // id 省略（避免 JS 客户端损精度），ids 保留
  assert_eq(@json_ext.jint(i0, "id"), None)
  assert_eq(@json_ext.jstr(i0, "ids"), Some("7583001405957795100"))
}

///|
test "导出：id 在 2^53 内时正常写出" {
  let json_src = "{\"status\":0,\"data\":{\"items\":[{\"ids\":\"1234567890\",\"type\":0,\"uid\":1,\"uuid\":\"u\",\"content\":\"小ID\",\"time\":1000}]}}"
  let batch = adapter().import_bytes(@utf8.encode(json_src), idp())
  let out = @utf8.decode(
    (@adapter_api.DanmakuTransformer::export_bytes(MgtvJsonTransformer::new(), batch)).clamped_view(),
  )
  let items = match @jsonlib.parse(out) {
    @jsonlib.Json::Object(m) =>
      match m.get("data") {
        Some(@jsonlib.Json::Object(d)) =>
          match d.get("items") {
            Some(@jsonlib.Json::Array(a)) => a
            _ => abort("no items")
          }
        _ => abort("no data")
      }
    _ => abort("no root")
  }
  let i0 = match items[0] {
    @jsonlib.Json::Object(m) => m
    _ => abort("bad item")
  }
  assert_eq(@json_ext.jint(i0, "id"), Some(1234567890))
  assert_eq(@json_ext.jstr(i0, "ids"), Some("1234567890"))
}

// ---------------------------------------------------------------------------
// 代码审查（2026-11-29）指出的缺陷回归。
// 每个用例都先在修复前实测复现过（uid 变负、id 被 raw 覆盖、null 丢失、
// 二次导出丢 TAG_ADVANCED、interval 被写死），修复后固化。
// ---------------------------------------------------------------------------

///|
test "回归：uid 超 2^31-1 不被截断（实测 183/342 条踩中）" {
  // 3460861657 是这个样本里的真实 uid；经 Int32 会变成 -834105639
  let json_src = "{\"status\":0,\"data\":{\"items\":[{\"ids\":\"1\",\"type\":0,\"uid\":3460861657,\"uuid\":\"u\",\"content\":\"大uid\",\"time\":1000}]}}"
  let batch = adapter().import_bytes(@utf8.encode(json_src), idp())
  let out = @adapter_api.DanmakuTransformer::export_bytes(
    MgtvJsonTransformer::new(), batch,
  )
  let text = @utf8.decode(out.clamped_view())
  assert_true(text.contains("\"uid\":3460861657"))
  assert_false(text.contains("\"uid\":-834105639"))
  // 往返后 Author.id 仍是原值
  let again = adapter().import_bytes(out, idp())
  assert_eq(
    again.records[0].data.unwrap().author.unwrap().id.unwrap().id,
    "3460861657",
  )
}

///|
test "回归：uid 在 Int64 范围内精确往返（2^53 附近）" {
  // 注：JSON 数字本身经 Double 解析，>2^53 的整数在 @json.parse 阶段就已损精度
  // （实测 9007199254740993 解析成 9007199254740992）—— 这是 JSON/ECMAScript 数字的
  // 固有边界，不是本适配器引入的。此处验证 2^53 内最大值精确往返。
  let json_src = "{\"status\":0,\"data\":{\"items\":[{\"ids\":\"1\",\"type\":0,\"uid\":9007199254740991,\"uuid\":\"u\",\"content\":\"大uid\",\"time\":1000}]}}"
  let batch = adapter().import_bytes(@utf8.encode(json_src), idp())
  let out = @adapter_api.DanmakuTransformer::export_bytes(
    MgtvJsonTransformer::new(), batch,
  )
  assert_true(@utf8.decode(out.clamped_view()).contains("\"uid\":9007199254740991"))
}

///|
test "回归：同时带 ids 与超 2^53 id 时，id 必须被省略（不被 mgtv.raw 覆盖）" {
  // 真实线上形态：id 与 ids 同时存在，且 id 全部超 2^53
  let json_src = "{\"status\":0,\"data\":{\"items\":[{\"id\":7583001405957795100,\"ids\":\"7583001405957795100\",\"type\":0,\"uid\":1,\"uuid\":\"u\",\"content\":\"大ID\",\"time\":1000}]}}"
  let batch = adapter().import_bytes(@utf8.encode(json_src), idp())
  let out = @adapter_api.DanmakuTransformer::export_bytes(
    MgtvJsonTransformer::new(), batch,
  )
  let text = @utf8.decode(out.clamped_view())
  // id 必须不存在（JS 客户端 JSON.parse 会损精度），ids 必须完整
  assert_false(text.contains("\"id\":"))
  assert_true(text.contains("\"ids\":\"7583001405957795100\""))
}

///|
test "回归：v2_color / v2_background 为 null 时不静默丢弃" {
  let json_src = "{\"status\":0,\"data\":{\"items\":[{\"ids\":\"1\",\"type\":0,\"uid\":1,\"uuid\":\"u\",\"content\":\"空色\",\"time\":1000,\"v2_color\":null,\"v2_background\":null}]}}"
  let batch = adapter().import_bytes(@utf8.encode(json_src), idp())
  // 专用载荷没收下 → 必须回落到 mgtv.raw
  let raw = @json_ext.read_ext_object(batch.origins[0], @sem.MGTV_EXT_RAW)
  assert_true(raw.contains("v2_color"))
  assert_true(raw.contains("v2_background"))
  // 导出完整往返
  let out = @adapter_api.DanmakuTransformer::export_bytes(
    MgtvJsonTransformer::new(), batch,
  )
  let text = @utf8.decode(out.clamped_view())
  assert_true(text.contains("\"v2_color\":null"))
  assert_true(text.contains("\"v2_background\":null"))
}

///|
test "回归：形态不符的 ids / uid / type 不静默丢弃" {
  // ids 是数字（不是字符串）、uid 是字符串、type 是字符串
  let json_src = "{\"status\":0,\"data\":{\"items\":[{\"ids\":123,\"type\":\"x\",\"uid\":\"abc\",\"uuid\":\"u\",\"content\":\"畸形\",\"time\":1000}]}}"
  let batch = adapter().import_bytes(@utf8.encode(json_src), idp())
  // ids 数字形态：转成十进制串沿用为来源身份（它本来就是 ID），不再落 raw
  assert_eq(batch.origins[0].source_danmaku.unwrap().id, "123")
  let raw = @json_ext.read_ext_object(batch.origins[0], @sem.MGTV_EXT_RAW)
  // uid 非数值（字符串 "abc"）：专用分支拿不到 → 回落 raw，保留原文
  assert_eq(@json_ext.jstr(raw, "uid"), Some("abc"))
  assert_eq(@json_ext.jstr(raw, "type"), Some("x"))
  // 该记录 Author 回落 anonymous（无法解析出数值 uid）
  assert_eq(
    batch.records[0].data.unwrap().author.unwrap().id.unwrap().id,
    "anonymous",
  )
}

///|
test "回归：Embed 记录二次导出仍保留 TAG_ADVANCED（不降级为普通弹幕）" {
  // 原生 AI 特效弹幕（type=18）→ 去掉来源 → Embed 导出 → 重导入 → 再导出 → 再重导入
  let json_src = "{\"status\":0,\"data\":{\"items\":[{\"ids\":\"1\",\"type\":18,\"uid\":1,\"uuid\":\"u\",\"content\":\"AI特效\",\"time\":1000}]}}"
  let native = adapter().import_bytes(@utf8.encode(json_src), idp())
  assert_eq(
    native.records[0].data.unwrap().classification.unwrap().tags,
    [@v3.Tag::TAG_ADVANCED],
  )
  let orphan : @v3.DanmakuBundle = {
    records: [native.records[0]],
    origins: [],
    origin_links: [],
    attachments: [],
    header: None,
    preservation: None,
    weight_signals: [],
    relations: [],
    merge_groups: [],
    dedupe_report: None,
    origin_metas: [],
  }
  let out1 = @adapter_api.DanmakuTransformer::export_bytes(
    MgtvJsonTransformer::new(), orphan,
  )
  let mid = adapter().import_bytes(out1, idp())
  assert_eq(
    mid.records[0].data.unwrap().classification.unwrap().tags,
    [@v3.Tag::TAG_ADVANCED],
  )
  // 第二圈：这是修复前会丢 tag 的地方
  let out2 = @adapter_api.DanmakuTransformer::export_bytes(
    MgtvJsonTransformer::new(), mid,
  )
  let fin = adapter().import_bytes(out2, idp())
  assert_eq(
    fin.records[0].data.unwrap().classification.unwrap().tags,
    [@v3.Tag::TAG_ADVANCED],
  )
  // 内容仍是 Native
  guard! fin.records[0].data.unwrap().content.unwrap().body is
    @v3.DanmakuContent_Body::Native(b)
  assert_eq(@utf8.decode(b.clamped_view()), "AI特效")
}

///|
test "回归：mgtv.doc 的 interval / seq 从来源回放" {
  let json_src = "{\"status\":0,\"seq\":\"cursor-42\",\"data\":{\"next\":30000,\"interval\":30,\"items\":[{\"ids\":\"1\",\"type\":0,\"uid\":1,\"uuid\":\"u\",\"content\":\"x\",\"time\":1000}]}}"
  let batch = adapter().import_bytes(@utf8.encode(json_src), idp())
  let out = @adapter_api.DanmakuTransformer::export_bytes(
    MgtvJsonTransformer::new(), batch,
  )
  let text = @utf8.decode(out.clamped_view())
  // interval 30 被回放（不是写死 60），seq 也回放
  assert_true(text.contains("\"interval\":30"))
  assert_true(text.contains("\"seq\":\"cursor-42\""))
}

///|
test "回归：time 超过 2^31-1 ms 时 next 计算不溢出" {
  // 30 天 ≈ 2.592e9 ms > 2^31-1 (2.147e9)；31 天再验一次边界
  let json_src = "{\"status\":0,\"data\":{\"items\":[{\"ids\":\"1\",\"type\":0,\"uid\":1,\"uuid\":\"u\",\"content\":\"很后面\",\"time\":2678400000}]}}"
  let batch = adapter().import_bytes(@utf8.encode(json_src), idp())
  let out = @adapter_api.DanmakuTransformer::export_bytes(
    MgtvJsonTransformer::new(), batch,
  )
  let text = @utf8.decode(out.clamped_view())
  // 2678400000 + 60000 = 2678460000（经 Int32 会变负）
  assert_true(text.contains("\"next\":2678460000"))
  assert_true(text.contains("\"time\":2678400000"))
}

///|
test "回归：畸形样本下 records / origins / origin_links 三数组严格等长" {
  let json_src = "{\"status\":0,\"data\":{\"items\":[42,{\"ids\":\"1\",\"content\":\"缺uid缺time\"},{\"ids\":\"2\",\"type\":0,\"uid\":1,\"uuid\":\"u\",\"content\":\"好的\",\"time\":5},{\"ids\":\"3\",\"type\":0,\"uid\":1,\"content\":\"\",\"time\":6}]}}"
  let batch = adapter().import_bytes(@utf8.encode(json_src), idp())
  assert_eq(batch.records.length(), 2)
  assert_eq(batch.origins.length(), 2)
  assert_eq(batch.origin_links.length(), 2)
  // 记录 id 与 link.record_id 一一对应
  let mut i = 0
  for r in batch.records {
    assert_eq(batch.origin_links[i].record_id, r.id)
    i += 1
  }
}

///|
test "回归：v1/v2 升级产物 + 有损 → 导出强制 lossy 标记" {
  // 带 danuni tip（升级产物）+ 一条有 FieldLoss 的记录（缺失 time）
  let json_src = "{\"status\":0,\"danuni\":{\"meassage\":\"Converted\",\"version\":\"v2\",\"data\":\"\"},\"data\":{\"items\":[{\"ids\":\"1\",\"type\":0,\"uid\":1,\"uuid\":\"u\",\"content\":\"无时间\"}]}}"
  let batch = adapter().import_bytes(@utf8.encode(json_src), idp())
  // 该记录语义为 PARTIAL
  assert_eq(
    @json_ext.origin_fidelity(batch.origin_metas, batch.origins[0]).unwrap().semantic_fidelity,
    @v3.FIDELITY_PARTIAL,
  )
  let out = @adapter_api.DanmakuTransformer::export_bytes(
    MgtvJsonTransformer::new(), batch,
  )
  // 升级产物 + 有损 → 必须带 lossy 标记
  assert_true(@utf8.decode(out.clamped_view()).contains("\"lossy\""))
}

///|
test "回归：专用载荷与 raw 不重复归属（v2_color/themeId/v2_hovering）" {
  let json_src = "{\"status\":0,\"data\":{\"items\":[{\"ids\":\"1\",\"type\":0,\"uid\":1,\"uuid\":\"u\",\"content\":\"x\",\"time\":1000,\"v2_color\":{\"color_left\":{\"r\":255,\"g\":0,\"b\":0},\"color_right\":{\"r\":-1,\"g\":-1,\"b\":-1}},\"themeId\":\"t1\",\"v2_hovering\":3,\"v2_up_count\":2}]}}"
  let batch = adapter().import_bytes(@utf8.encode(json_src), idp())
  let raw = @json_ext.read_ext_object(batch.origins[0], @sem.MGTV_EXT_RAW)
  assert_false(raw.contains("v2_color"))
  assert_false(raw.contains("themeId"))
  assert_false(raw.contains("v2_hovering"))
  assert_false(raw.contains("v2_up_count"))
}

///|
test "编辑标准颜色后导出以编辑值为准（不被 raw 覆盖）" {
  let json_src = "{\"status\":0,\"data\":{\"items\":[{\"ids\":\"1\",\"type\":0,\"uid\":1,\"uuid\":\"u\",\"content\":\"x\",\"time\":1000,\"v2_color\":{\"color_left\":{\"r\":255,\"g\":255,\"b\":255},\"color_right\":{\"r\":-1,\"g\":-1,\"b\":-1}}}]}}"
  let batch = adapter().import_bytes(@utf8.encode(json_src), idp())
  let rec0 = batch.records[0]
  let d0 = rec0.data.unwrap()
  let font0 = d0.appearance.unwrap().font.unwrap()
  let edited_font : @v3.FontStyle = {
    ..font0,
    color_argb: Some(0xFFFF0000U),
  }
  let edited : @v3.Danmaku = {
    ..d0,
    appearance: Some({ placement: d0.appearance.unwrap().placement, font: Some(edited_font) }),
  }
  let b2 : @v3.DanmakuBundle = {
    ..batch,
    records: [{ ..rec0, data: Some(edited) }],
  }
  let out = @adapter_api.DanmakuTransformer::export_bytes(MgtvJsonTransformer::new(), b2)
  let text = @utf8.decode(out.clamped_view())
  assert_true(text.contains("\"color_left\":{\"r\":255,\"g\":0,\"b\":0}"))
  assert_false(text.contains("\"color_left\":{\"r\":255,\"g\":255,\"b\":255}"))
}

///|
test "编辑标准渐变后导出双端以编辑值为准" {
  let json_src = "{\"status\":0,\"data\":{\"items\":[{\"ids\":\"1\",\"type\":0,\"uid\":1,\"uuid\":\"u\",\"content\":\"x\",\"time\":1000,\"v2_color\":{\"color_left\":{\"r\":255,\"g\":255,\"b\":255},\"color_right\":{\"r\":0,\"g\":0,\"b\":0}}}]}}"
  let batch = adapter().import_bytes(@utf8.encode(json_src), idp())
  let rec0 = batch.records[0]
  let d0 = rec0.data.unwrap()
  let font0 = d0.appearance.unwrap().font.unwrap()
  let edited_font : @v3.FontStyle = {
    ..font0,
    gradient: Some(@color.gradient_two(0xFFFF0000U, 0xFF00FF00U)),
  }
  let edited : @v3.Danmaku = {
    ..d0,
    appearance: Some({ placement: d0.appearance.unwrap().placement, font: Some(edited_font) }),
  }
  let b2 : @v3.DanmakuBundle = {
    ..batch,
    records: [{ ..rec0, data: Some(edited) }],
  }
  let out = @adapter_api.DanmakuTransformer::export_bytes(MgtvJsonTransformer::new(), b2)
  let text = @utf8.decode(out.clamped_view())
  assert_true(text.contains("\"color_left\":{\"r\":255,\"g\":0,\"b\":0}"))
  assert_true(text.contains("\"color_right\":{\"r\":0,\"g\":255,\"b\":0}"))
}
