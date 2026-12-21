// Validation 测试（计划 §9 P1 验收：非法数据可定位到字段路径并返回稳定错误码）

///|
/// 构造合法记录的辅助
fn valid_record() -> @v3.DanmakuRecord {
  {
    id: "018f1a2b-3c4d-7e8f-9a0b-1c2d3e4f5a6b",
    data: Some({
      time: Some({ position_ms: 123456U, duration_ms: None, }),
      author: Some({ id: Some({ domain: "danuni", id: "user-1", }), }),
      classification: Some({ tags: [], }),
      appearance: Some({ placement: @v3.PLACEMENT_SCROLL_RTL, font: None, }),
      content: Some({ body: @v3.DanmakuContent_Body::Text("hello"), }),
      send_time: None,
    }),
    content_digest: Some({
      algorithm: "sha256",
      value: Bytes::make(32, b'\x00'),
    }),
  }
}

///|
test "合法记录：0 issues" {
  assert_eq(validate_record(valid_record()).length(), 0)
}

///|
test "MISSING_RECORD_ID：id 为空可定位" {
  let base = valid_record()
  let r : @v3.DanmakuRecord = { ..base, id: "", }
  let issues = validate_record(r)
  assert_true(
    issues.iter().any(i => i.code == "MISSING_RECORD_ID" && i.path == "id"),
  )
}

///|
test "MISSING_DATA：语义体缺省可定位" {
  let base = valid_record()
  let r : @v3.DanmakuRecord = { ..base, data: None, }
  let issues = validate_record(r)
  assert_true(
    issues.iter().any(i => i.code == "MISSING_DATA" && i.path == "data"),
  )
}

///|
test "MISSING_CONTENT：oneof NotSet 可定位到 data.content.body" {
  let base = valid_record()
  let data : @v3.Danmaku = {
    ..base.data.unwrap(),
    content: Some({ body: @v3.DanmakuContent_Body::NotSet, }),
  }
  let r : @v3.DanmakuRecord = { ..base, data: Some(data), }
  let issues = validate_record(r)
  assert_true(
    issues
    .iter()
    .any(i => i.code == "MISSING_CONTENT" && i.path == "data.content.body"),
  )
}

///|
test "EMPTY_TEXT：空文本弹幕可定位" {
  let base = valid_record()
  let data : @v3.Danmaku = {
    ..base.data.unwrap(),
    content: Some({ body: @v3.DanmakuContent_Body::Text(""), }),
  }
  let r : @v3.DanmakuRecord = { ..base, data: Some(data), }
  let issues = validate_record(r)
  assert_true(
    issues
    .iter()
    .any(i => i.code == "EMPTY_TEXT" && i.path == "data.content.body.text"),
  )
}

///|
test "TAG_INCONSISTENT：TAG_ADVANCED 但内容是纯文本" {
  let base = valid_record()
  let data : @v3.Danmaku = {
    ..base.data.unwrap(),
    classification: Some({ tags: [@v3.Tag::TAG_ADVANCED], }),
  }
  let r : @v3.DanmakuRecord = { ..base, data: Some(data), }
  let issues = validate_record(r)
  assert_true(
    issues
    .iter()
    .any(i => {
      i.code == "TAG_INCONSISTENT" && i.path == "data.classification.tags"
    }),
  )
}

///|
test "TAG_ADVANCED + native 内容：一致，无 issue" {
  let base = valid_record()
  let data : @v3.Danmaku = {
    ..base.data.unwrap(),
    classification: Some({ tags: [@v3.Tag::TAG_ADVANCED], }),
    content: Some({
      body: @v3.DanmakuContent_Body::Native(Bytes::from_array([0x01, 0x02])),
    }),
  }
  let r : @v3.DanmakuRecord = { ..base, data: Some(data), }
  assert_eq(validate_record(r).length(), 0)
}

///|
test "TAG_DOWNGRADED：TAG_ADVANCED + 文本/富文本载体一致，无 issue" {
  let base = valid_record()
  for body in [
    @v3.DanmakuContent_Body::Text("降级文本"),
    @v3.DanmakuContent_Body::RichText({ blocks: [{ block: @v3.RichTextBlock_Block::Text("降级") }] }),
  ] {
    let data : @v3.Danmaku = {
      ..base.data.unwrap(),
      classification: Some({
        tags: [@v3.Tag::TAG_ADVANCED, @v3.Tag::TAG_DOWNGRADED],
      }),
      content: Some({ body, }),
    }
    let r : @v3.DanmakuRecord = { ..base, data: Some(data), }
    assert_eq(validate_record(r).length(), 0)
  }
}

///|
test "TAG_DOWNGRADED：载体仍是 native 时 TAG_INCONSISTENT" {
  let base = valid_record()
  let data : @v3.Danmaku = {
    ..base.data.unwrap(),
    classification: Some({
      tags: [@v3.Tag::TAG_ADVANCED, @v3.Tag::TAG_DOWNGRADED],
    }),
    content: Some({
      body: @v3.DanmakuContent_Body::Native(Bytes::from_array([0x01, 0x02])),
    }),
  }
  let r : @v3.DanmakuRecord = { ..base, data: Some(data), }
  let issues = validate_record(r)
  assert_true(issues.iter().any(i => i.code == "TAG_INCONSISTENT"))
}

///|
test "TAG_DOWNGRADED：缺少 TAG_ADVANCED 时 TAG_INCONSISTENT" {
  let base = valid_record()
  let data : @v3.Danmaku = {
    ..base.data.unwrap(),
    classification: Some({ tags: [@v3.Tag::TAG_DOWNGRADED], }),
  }
  let r : @v3.DanmakuRecord = { ..base, data: Some(data), }
  let issues = validate_record(r)
  assert_true(issues.iter().any(i => i.code == "TAG_INCONSISTENT"))
}

///|
test "DIGEST_LENGTH_MISMATCH：sha256 摘要长度不对" {
  let base = valid_record()
  let r : @v3.DanmakuRecord = {
    ..base,
    content_digest: Some({
      algorithm: "sha256",
      value: Bytes::make(16, b'\x00'),
    }),
  }
  let issues = validate_record(r)
  assert_true(
    issues
    .iter()
    .any(i => i.code == "DIGEST_LENGTH_MISMATCH" && i.path == "content_digest"),
  )
}

///|
test "DIGEST_ALGORITHM_EMPTY：未标注算法" {
  let base = valid_record()
  let r : @v3.DanmakuRecord = {
    ..base,
    content_digest: Some({ algorithm: "", value: Bytes::make(32, b'\x00'), }),
  }
  let issues = validate_record(r)
  assert_true(issues.iter().any(i => i.code == "DIGEST_ALGORITHM_EMPTY"))
}

///|
test "多问题聚合：同一记录返回全部 issues" {
  let base = valid_record()
  let r : @v3.DanmakuRecord = {
    id: "",
    data: Some({
      ..base.data.unwrap(),
      content: Some({ body: @v3.DanmakuContent_Body::NotSet, }),
    }),
    content_digest: Some({
      algorithm: "sha256",
      value: Bytes::make(16, b'\x00'),
    }),
  }
  let issues = validate_record(r)
  assert_eq(issues.length(), 3) // MISSING_RECORD_ID + MISSING_CONTENT + DIGEST_LENGTH_MISMATCH
}

///|
fn record_with_gradient(g : @v3.TextGradient) -> @v3.DanmakuRecord {
  let base = valid_record()
  let d = base.data.unwrap()
  let app = d.appearance.unwrap()
  let font : @v3.FontStyle = {
    size_px: None,
    color_argb: None,
    opacity: None,
    bold: None,
    gradient: Some(g),
  }
  {
    ..base,
    data: Some({ ..d, appearance: Some({ ..app, font: Some(font) }) }),
  }
}

///|
test "渐变色标边界：2 色标 + 0/1000 位置 + 0/360 角度合法" {
  let r0 = record_with_gradient({
    stops: [
      { color_argb: 0xFFFF0000U, position_permille: Some(0U) },
      { color_argb: 0xFF0000FFU, position_permille: Some(1000U) },
    ],
    angle_deg: Some(0U),
  })
  let r360 = record_with_gradient({
    stops: [
      { color_argb: 0xFFFF0000U, position_permille: None },
      { color_argb: 0xFF0000FFU, position_permille: Some(500U) },
    ],
    angle_deg: Some(360U),
  })
  assert_eq(validate_record(r0).length(), 0)
  assert_eq(validate_record(r360).length(), 0)
}

///|
test "渐变色标非法：少于 2 个色标 / position_permille > 1000 / angle_deg > 360" {
  let r = record_with_gradient({
    stops: [{ color_argb: 0xFFFF0000U, position_permille: Some(1001U) }],
    angle_deg: Some(361U),
  })
  let issues = validate_record(r)
  assert_true(
    issues
    .iter()
    .any(i => {
      i.code == "GRADIENT_TOO_FEW_STOPS" &&
      i.path == "data.appearance.font.gradient.stops"
    }),
  )
  assert_true(
    issues
    .iter()
    .any(i => {
      i.code == "GRADIENT_POSITION_OUT_OF_RANGE" &&
      i.path == "data.appearance.font.gradient.stops"
    }),
  )
  assert_true(
    issues
    .iter()
    .any(i => {
      i.code == "GRADIENT_POSITION_OUT_OF_RANGE" &&
      i.path == "data.appearance.font.gradient.angle_deg"
    }),
  )
  assert_eq(issues.length(), 3)
}

///|
test "摘要校验：未登记算法不做长度检查" {
  let base = valid_record()
  let r : @v3.DanmakuRecord = {
    ..base,
    content_digest: Some({ algorithm: "blake3", value: Bytes::make(16, b'\x01') }),
  }
  assert_eq(validate_record(r).length(), 0)
}
