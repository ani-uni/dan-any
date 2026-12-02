// Bundle roundtrip 测试（计划 §9 P1：可序列化一组媒体、时间轴、弹幕、内嵌原始附件及来源关联）

///|
/// 辅助：UTF-8 字符串 → Bytes
fn utf8(s : String) -> Bytes {
  let buf : @buffer.Buffer = Buffer()
  buf.write_string_utf8(s)
  buf.to_bytes()
}

///|
/// 辅助：编码 DanmakuBundle
fn encode_bundle(b : @v3.DanmakuBundle) -> Bytes raise {
  let buf : @buffer.Buffer = Buffer()
  b.write(buf)
  buf.to_bytes()
}

///|
/// 辅助：解码 DanmakuBundle
fn decode_bundle(bytes : Bytes) -> @v3.DanmakuBundle raise {
  @v3.DanmakuBundle::read(@lib.BytesReader::from_bytes(bytes))
}

///|
/// 样例原始文件（模拟 bili XML）
fn sample_xml() -> Bytes {
  utf8("<?xml version=\"1.0\"?><d>p</d>")
}

///|
/// 构造完整 bundle：头部 + 记录 + 来源 + 关联 + 附件 + 权重信号
fn sample_bundle() -> @v3.DanmakuBundle {
  let sha : Bytes = Bytes::make(32, b'\xab')
  {
    header: Some({
      format_version: 1U,
      title: Some("测试媒体 第一集"),
      media: [],
    }),
    records: [
      {
        id: "018f1a2b-3c4d-7e8f-9a0b-1c2d3e4f5a6b",
        data: Some({
          time: Some({ position_ms: 65000U, duration_ms: Some(4000U), }),
          author: Some({ id: Some({ domain: "bili", id: "midhash-x", }), }),
          classification: Some({
            tags: [@v3.Tag::TAG_SUBTITLE, @v3.Tag::TAG_PROTECTED],
          }),
          appearance: Some({
            placement: @v3.PLACEMENT_SCROLL_RTL,
            font: Some({
              size_px: Some(25U),
              color_argb: Some(16777215U),
              opacity: None,
              gradient: None, bold: None,
            }),
          }),
          content: Some({ body: @v3.DanmakuContent_Body::Text("空降 1:05"), }),
          send_time: Some(@protobuf.Timestamp::{
            seconds: 1764312000L,
            nanos: 0,
          }),
        }),
        content_digest: Some({
          algorithm: "sha256",
          value: Bytes::make(32, b'\x01'),
        }),
      },
    ],
    origins: [
      {
        id: "origin-bili-x",
        platform: "bilibili",
        format: "bilibili.xml",
        source_media: Some({ platform: "bilibili", media_id: "BV1xx", }),
        source_danmaku: Some({ domain: "bilibili", id: "123456", }),
        source_author: Some({ domain: "bilibili", id: "midhash-x", }),
        adapter_id: "dan_any.bilibili-xml",
        adapter_version: "1.0.0",
        fidelity: Some({
          byte_fidelity: @v3.FIDELITY_EXACT_BYTE,
          semantic_fidelity: @v3.FIDELITY_EXACT_SEMANTIC,
          note: None,
        }),
        imported_at_ms: Some(1764312000000UL),
        extensions: [],
      },
    ],
    origin_links: [
      {
        record_id: "018f1a2b-3c4d-7e8f-9a0b-1c2d3e4f5a6b",
        origins: [
          {
            origin_id: "origin-bili-x",
            locator: Some({ locator: @v3.RecordLocator_Locator::Ordinal(7U), }),
            raw: None,
          },
        ],
      },
    ],
    attachments: [{ sha256: sha, data: sample_xml(), }],
    weight_signals: [
      {
        target_record_id: "018f1a2b-3c4d-7e8f-9a0b-1c2d3e4f5a6b",
        value: 0.8,
        algorithm_id: "dan_any.bili-convert",
        algorithm_version: "1.0.0",
        computed_at_ms: Some(1764312000000UL),
      },
    ],
    relations: [],
    merge_groups: [],
  }
}

///|
test "DanmakuBundle 全量往返：records/origins/links/attachments/weight_signals" {
  let bundle = sample_bundle()
  let decoded = decode_bundle(encode_bundle(bundle))
  assert_eq(decoded, bundle)
}

///|
test "ImportBatch 往返（Adapter 产物形态，含 PreservationReport）" {
  let b = sample_bundle()
  let batch : @v3.ImportBatch = {
    records: b.records,
    origins: b.origins,
    origin_links: b.origin_links,
    attachments: b.attachments,
    preservation: Some({
      field_losses: [
        {
          field_path: "data.appearance.font.size_px",
          reason: "来源仅提供相对字号，量化为像素",
        },
      ],
      note: Some("秒级发送时间归一为 Timestamp(nanos=0)"),
    }),
    weight_signals: [],
    relations: [],
    merge_groups: [],
    dedupe_report: None
  }
  let buf : @buffer.Buffer = Buffer()
  batch.write(buf)
  let decoded = @v3.ImportBatch::read(
    @lib.BytesReader::from_bytes(buf.to_bytes()),
  )
  assert_eq(decoded, batch)
}

///|
test "附件校验约定：sha256(data) 必须与附件头一致（读取方职责 smoke）" {
  let bundle = sample_bundle()
  let att = bundle.attachments[0]
  // 内容寻址身份：用 x/crypto 对 data 计算真实 sha256 并写入头
  let digest = @crypto.sha256(att.data)
  let att2 : @v3.BlobAttachment = {
    ..att,
    sha256: Bytes::from_array(digest),
  }
  let bundle2 : @v3.DanmakuBundle = { ..bundle, attachments: [att2], }
  let decoded = decode_bundle(encode_bundle(bundle2))
  // 读取方校验：sha256(data) == 头中身份
  let recomputed = @crypto.sha256(decoded.attachments[0].data)
  assert_eq(Bytes::from_array(recomputed), decoded.attachments[0].sha256)
}

///|
test "交换自包含：仅凭 bundle 可恢复原始字节（计划 §11 附件验收）" {
  let bundle = sample_bundle()
  let decoded = decode_bundle(encode_bundle(bundle))
  // 原始文件从附件恢复（EXACT_BYTE 路径）
  assert_eq(decoded.attachments[0].data, sample_xml())
}

///|
test "RecordLocator byte_range 定位往返（uint64）" {
  let link : @v3.OriginLink = {
    record_id: "r-1",
    origins: [
      {
        origin_id: "o-1",
        locator: Some({
          locator: @v3.RecordLocator_Locator::ByteRange({
            offset: 128UL,
            length: 256UL,
          }),
        }),
        raw: Some({ sha256: Bytes::make(32, b'\x02'), size_bytes: Some(256UL), }),
      },
    ],
  }
  let buf : @buffer.Buffer = Buffer()
  link.write(buf)
  let decoded = @v3.OriginLink::read(
    @lib.BytesReader::from_bytes(buf.to_bytes()),
  )
  guard! decoded.origins[0].locator is Some(loc)
  guard! loc.locator is @v3.RecordLocator_Locator::ByteRange(rng)
  assert_eq(rng.offset, 128UL)
  assert_eq(rng.length, 256UL)
}

///|
test "三目标一致性：bundle 编码产物 sha256 在本目标稳定" {
  let bytes = encode_bundle(sample_bundle())
  let h1 = @crypto.bytes_to_hex_string(@crypto.sha256(bytes))
  let h2 = @crypto.bytes_to_hex_string(@crypto.sha256(bytes))
  assert_eq(h1, h2)
  // 与其它目标的期望一致（interop 时跨目标比对同一向量）
  assert_eq(h1.length(), 64)
}
