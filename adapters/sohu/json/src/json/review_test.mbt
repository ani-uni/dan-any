// 搜狐视频 JSON 适配器回归测试（独立 code review 发现的边界）。
//
// 覆盖：
// 1. 多分片合并时 Ordinal 从 0 重新开始 → 导出不得静默丢记录
// 2. 文档 dfopt.c 非白时，跨格式/还原的白色记录必须显式写 c，不能写 "df"
// 3. 原生 item 缺失 t/created/dd 时导出不伪造 key
// 4. 原生 origin 但 raw 缺失 → 退回 15 键重建

///|
fn review_append_json(
  dst : Array[@jsonlib.Json],
  src : Array[@jsonlib.Json],
) -> Unit {
  for x in src {
    dst.push(x)
  }
}

///|
fn review_strip_payload(
  exts : Array[@v3.ExtensionPayload],
  payload_type : String,
) -> Array[@v3.ExtensionPayload] {
  let out : Array[@v3.ExtensionPayload] = []
  for e in exts {
    if e.payload_type != payload_type {
      out.push(e)
    }
  }
  out
}

///|
/// dfopt.c 为红色的单条响应（用于 doc 默认色场景）
fn review_red_response() -> String {
  "{\"msg\":\"ok\",\"ver\":\"201707\",\"status\":1,\"info\":{" +
  "\"vid\":77,\"pct\":2,\"tt\":1,\"dfopt\":{\"c\":\"16711680\",\"s\":\"m\",\"m\":\"l\",\"p\":\"t\",\"l\":\"n\"}," +
  "\"comments\":[{\"dd\":1700000000,\"uid\":\"1\",\"c\":\"红色默认\",\"star\":0,\"t\":\"df\",\"v\":1,\"created\":\"1700000000.000\",\"name\":\"\",\"i\":\"red-1\",\"photo\":\"\",\"fcount\":0,\"roleType\":0,\"roleId\":0,\"userVip\":0,\"type\":0}]}}"
}

test "多分片合并：Ordinal 冲突不丢记录" {
  let a = import_text(real_response) // 5 条，media 10129772
  let b = import_text(real_object_t) // 20 条，media 3781753
  let records : Array[@v3.DanmakuRecord] = []
  let origins : Array[@v3.OriginRecord] = []
  let links : Array[@v3.OriginLink] = []
  let attachments : Array[@v3.BlobAttachment] = []
  for r in a.records {
    records.push(r)
  }
  for r in b.records {
    records.push(r)
  }
  for o in a.origins {
    origins.push(o)
  }
  for o in b.origins {
    origins.push(o)
  }
  for l in a.origin_links {
    links.push(l)
  }
  for l in b.origin_links {
    links.push(l)
  }
  for x in a.attachments {
    attachments.push(x)
  }
  for x in b.attachments {
    attachments.push(x)
  }
  let combined : @v3.ImportBatch = {
    records,
    origins,
    origin_links: links,
    attachments,
    preservation: a.preservation,
    weight_signals: [],
    relations: [],
    merge_groups: [],
  }
  let out = texport(combined)
  let b2 = import_text(out)
  // 25 条全部保留（旧实现只输出第一分片的 5 条）
  assert_eq(b2.records.length(), 25)
  assert_true(text_of(by_text(b2, "弹幕取消")) == "弹幕取消")
  // 第二分片第一条仍在
  assert_true(text_of(by_text(b2, text_of(b.records[0]))) == text_of(b.records[0]))
}

test "dfopt.c 非白：跨格式白色记录显式写 c，不写 df" {
  let red = import_text(review_red_response())
  let white = import_text(real_response)
  let rec = white.records[0] // 白色记录
  // 只带红色 doc、不建立 origin link → 记录走跨格式重建，doc 仍是红色
  let naked : @v3.ImportBatch = {
    records: [rec],
    origins: red.origins,
    origin_links: [],
    attachments: [],
    preservation: None,
    weight_signals: [],
    relations: [],
    merge_groups: [],
  }
  let out = texport(naked)
  assert_true(out.contains("\"dfopt\":{\"c\":\"16711680\""))
  assert_true(out.contains("\"t\":{\"c\":\"16777215\""))
  let b2 = import_text(out)
  assert_eq(color_of(b2.records[0]), Some(4294967295U))
}

test "原生 item 缺失 t/created/dd：导出不伪造 key" {
  let batch = import_text(real_variants)
  let out = texport(batch)
  // “缺 t” 条：c 后面直接是 v
  assert_true(out.contains("\"c\":\"缺 t\",\"star\":0,\"v\":2"))
  // “只有 dd” 条：没有 created
  assert_true(out.contains("\"c\":\"只有 dd\",\"star\":0,\"t\":\"df\",\"v\":5,\"name\""))
  assert_false(out.contains("\"c\":\"只有 dd\",\"star\":0,\"t\":\"df\",\"v\":5,\"created\""))
}

test "原生 origin 但 raw 缺失：退回 15 键重建" {
  let b = import_text(real_response)
  let rec = b.records[0]
  let o = b.origins[0]
  let trimmed : @v3.OriginRecord = {
    id: o.id,
    platform: o.platform,
    format: o.format,
    source_media: o.source_media,
    source_danmaku: o.source_danmaku,
    source_author: o.source_author,
    adapter_id: o.adapter_id,
    adapter_version: o.adapter_version,
    fidelity: o.fidelity,
    imported_at_ms: o.imported_at_ms,
    extensions: review_strip_payload(o.extensions, @sem.SOHU_EXT_RAW),
  }
  let batch : @v3.ImportBatch = {
    records: [rec],
    origins: [trimmed],
    origin_links: b.origin_links,
    attachments: [],
    preservation: None,
    weight_signals: [],
    relations: [],
    merge_groups: [],
  }
  let out = texport(batch)
  // 15 键齐全（重建路径），正文与时间保留
  for key in [
    "\"dd\"", "\"uid\"", "\"c\"", "\"star\"", "\"t\"", "\"v\"", "\"created\"",
    "\"name\"", "\"i\"", "\"photo\"", "\"fcount\"", "\"roleType\"", "\"roleId\"",
    "\"userVip\"", "\"type\"",
  ] {
    assert_true(out.contains(key))
  }
  assert_true(out.contains("弹幕取消"))
  assert_true(out.contains("\"v\":10"))
}
