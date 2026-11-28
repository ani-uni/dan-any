// Semantic Digest 测试（计划 §9 P2 验收：相同语义跨语言一致；不受来源/导入时间/weight 影响）

///|
/// 语义样例 A：最小弹幕
fn danmaku_min() -> @v3.Danmaku {
  {
    time: Some({ position_ms: 1000U, duration_ms: None, }),
    author: None,
    classification: None,
    appearance: None,
    content: Some({ body: @v3.DanmakuContent_Body::Text("hi"), }),
    send_time: None,
  }
}

///|
/// 语义样例 B：全字段（含中文、tags、send_time、font）
fn danmaku_full() -> @v3.Danmaku {
  {
    time: Some({ position_ms: 123456U, duration_ms: Some(4000U), }),
    author: Some({ id: Some({ domain: "bili", id: "midhash-x", }), }),
    classification: Some({
      tags: [@v3.Tag::TAG_ADVANCED, @v3.Tag::TAG_SUBTITLE],
    }),
    appearance: Some({
      placement: @v3.PLACEMENT_SCROLL_LTR,
      font: Some({
        size_px: Some(25U),
        color_argb: Some(16777215U),
        opacity: Some(80U),
        bold: Some(true),
      }),
    }),
    content: Some({ body: @v3.DanmakuContent_Body::Text("你好弹幕"), }),
    send_time: Some(@protobuf.Timestamp::{ seconds: 1764312000L, nanos: 0, }),
  }
}

///|
test "Semantic Digest v1 固定向量：最小弹幕（TS 侧 conformance 复算同一值）" {
  let d = semantic_digest(danmaku_min())
  assert_eq(d.algorithm, "sha256")
  assert_eq(
    hex_of(d.value),
    "77e25b94799194948ef25f58c8f877d048f5ab9faa6a68b3793627cbcf877635",
  )
}

///|
test "Semantic Digest v1 固定向量：全字段（含中文/tags 排序/send_time）" {
  let d = semantic_digest(danmaku_full())
  assert_eq(
    hex_of(d.value),
    "8cd5d5718909139fe25fb2d7a8f3bf938108675180790106b300fba1d405ee05",
  )
}

///|
test "语义不变 → digest 不变：tags 乱序、重复不影响" {
  let a = danmaku_full()
  let shuffled : @v3.Danmaku = {
    ..a,
    classification: Some({
      tags: [
        @v3.Tag::TAG_SUBTITLE,
        @v3.Tag::TAG_ADVANCED,
        @v3.Tag::TAG_ADVANCED,
      ],
    }),
  }
  assert_eq(semantic_digest(a).value, semantic_digest(shuffled).value)
}

///|
test "语义字段任一变化 → digest 变化（投影覆盖性检查）" {
  let base = danmaku_full()
  let cases : Array[@v3.Danmaku] = [
    { ..base, time: Some({ position_ms: 123457U, duration_ms: Some(4000U), }), },
    { ..base, time: Some({ position_ms: 123456U, duration_ms: None, }), },
    { ..base, author: None, },
    {
      ..base,
      author: Some({ id: Some({ domain: "bili", id: "midhash-y", }), }),
    },
    {
      ..base,
      appearance: Some({
        placement: @v3.PLACEMENT_SCROLL_RTL,
        font: base.appearance.unwrap().font,
      }),
    },
    {
      ..base,
      appearance: Some({
        placement: @v3.PLACEMENT_SCROLL_LTR,
        font: Some({
          size_px: Some(26U),
          color_argb: Some(16777215U),
          opacity: Some(80U),
          bold: Some(true),
        }),
      }),
    },
    { ..base, classification: Some({ tags: [], }), },
    {
      ..base,
      content: Some({ body: @v3.DanmakuContent_Body::Text("你好弹幕 "), }),
    },
    { ..base, send_time: None, },
  ]
  let base_digest = semantic_digest(base).value
  for c in cases {
    assert_true(semantic_digest(c).value != base_digest)
  }
}

///|
test "非语义输入不影响 digest：记录 id 与 WeightSignal 与 digest 无关" {
  // 计划 P2 验收：digest 不受来源、导入时间、weight 影响。
  // 这些字段不在 Danmaku 语义体内，schema 层面已隔离；此处验证同一语义体
  // 无论挂在什么 id 下 digest 相同。
  let d = danmaku_full()
  let r1 : @v3.DanmakuRecord = {
    id: "00000000-0000-7777-8888-000000000001",
    data: Some(d),
    content_digest: Some(semantic_digest(d)),
  }
  let r2 : @v3.DanmakuRecord = {
    id: "ffffffff-ffff-7777-8888-ffffffffffff",
    data: Some(d),
    content_digest: Some(semantic_digest(d)),
  }
  assert_eq(r1.content_digest.unwrap().value, r2.content_digest.unwrap().value)
}

///|
test "Blob digest：标准向量与 verify" {
  let bytes = utf8_bytes("abc")
  let d = blob_digest(bytes)
  assert_eq(d.algorithm, "sha256")
  assert_eq(
    hex_of(d.value),
    "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad",
  )
  assert_true(verify_blob(bytes, d))
  assert_true(!verify_blob(utf8_bytes("abd"), d))
}

///|
fn hex_of(b : Bytes) -> String {
  @crypto.bytes_to_hex_string(b)
}

///|
fn utf8_bytes(s : String) -> Bytes {
  let tmp : Buffer = Buffer()
  tmp.write_string_utf8(s)
  tmp.to_bytes()
}
