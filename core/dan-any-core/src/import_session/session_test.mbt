// ImportSession P0（Whole 兜底）测试。

struct ImportMockAdapter {
  id : String
}

fn ImportMockAdapter::new(id : String) -> Self {
  { id, }
}

impl @adapter_api.DanmakuAdapter for ImportMockAdapter with fn info(self) {
  {
    id: self.id,
    version: "1",
    platform: "test",
    carrier: "text",
    format_version: None,
    source: None,
  }
}

impl @adapter_api.DanmakuAdapter for ImportMockAdapter with fn detect(self, bytes) {
  ignore(self)
  bytes.length() > 0
}

impl @adapter_api.DanmakuAdapter for ImportMockAdapter with fn import_bytes(self, bytes, idp) raise {
  let text = @utf8.decode(bytes.clamped_view())
  let records : Array[@v3.DanmakuRecord] = []
  let origins : Array[@v3.OriginRecord] = []
  let links : Array[@v3.OriginLink] = []
  for raw_line in text.split("\n") {
    let line = raw_line.to_owned()
    if line.is_empty() {
      continue
    }
    let data : @v3.Danmaku = {
      time: None,
      author: None,
      classification: None,
      appearance: None,
      content: Some({ body: @v3.DanmakuContent_Body::Text(line) }),
      send_time: None,
    }
    let rid = idp.new_record_id()
    let oid = "o:" + line
    records.push({
      id: rid,
      data: Some(data),
      content_digest: Some(@digest.semantic_digest(data)),
    })
    origins.push({
      id: oid,
      platform: "test",
      format: "text",
      source_media: None,
      source_danmaku: None,
      source_author: None,
      adapter_id: self.id,
      adapter_version: "1",
      fidelity: None,
      imported_at_ms: None,
      extensions: [@json_ext.make_platform_id_ext("test", line)],
    })
    links.push({
      record_id: rid,
      origins: [{ origin_id: oid, locator: None, raw: None }],
    })
  }
  {
    records,
    origins,
    origin_links: links,
    attachments: [{ sha256: Bytes::from_array(@crypto.sha256(bytes)), data: bytes }],
    preservation: None,
    weight_signals: [],
    relations: [],
    merge_groups: [],
    dedupe_report: None
  }
}

impl @adapter_api.StreamParsable for ImportMockAdapter with fn new_stream(self) -> @adapter_api.ChunkAccumulatingStream {
  @adapter_api.ChunkAccumulatingStream::new(self)
}

fn import_mock_registry() -> @adapter_api.Registry {
  let reg = @adapter_api.Registry::new()
  reg.register(ImportMockAdapter::new("test.import"))
  reg
}

fn decode_batch(bytes : Bytes) -> @v3.ImportBatch {
  let r : Result[@v3.ImportBatch, Error] = try Ok(
    @v3.ImportBatch::read(@lib.BytesReader::from_bytes(bytes)),
  ) catch {
    e => Err(e)
  }
  r.unwrap()
}

///| 数 varint 帧数（frames 模式的输出）。
fn count_frames(bytes : Bytes) -> Int {
  let mut pos = 0
  let mut n = 0
  while pos < bytes.length() {
    let mut len = 0
    let mut shift = 0
    let mut done = false
    while pos < bytes.length() && !done {
      let b = bytes[pos].to_int()
      len = len | ((b & 0x7F) << shift)
      pos += 1
      if (b & 0x80) == 0 {
        done = true
      } else {
        shift += 7
      }
    }
    if !done {
      return -1
    }
    pos += len
    n += 1
  }
  n
}

///|
test "Batch：分块 push + finish 得到完整 batch，源附件默认剥离" {
  @progress.clear_run()
  let options : ImportOptions = {
    ..ImportOptions::new("test.import"),
    total_bytes: 4L,
  }
  let session = ImportSession::new(options, None)
  session.push(@utf8.encode("a\nb"))
  session.push(@utf8.encode("\n"))
  session.finish(import_mock_registry())
  assert_true(session.peek_error() is None)
  assert_eq(session.record_count(), 2)
  assert_true(session.is_done())
  let batch = decode_batch(session.pull(0))
  assert_eq(batch.records.length(), 2)
  assert_eq(batch.origins.length(), 2)
  assert_eq(batch.origin_links.length(), 2)
  assert_eq(batch.attachments.length(), 0)
}

///|
test "Batch：attachment=Original 只补一份原始输入附件" {
  let options : ImportOptions = {
    ..ImportOptions::new("test.import"),
    attachment: ImportAttachmentPolicy::Original,
  }
  let session = ImportSession::new(options, None)
  let raw = @utf8.encode("a\n")
  session.push(raw)
  session.finish(import_mock_registry())
  let batch = decode_batch(session.pull(0))
  assert_eq(batch.attachments.length(), 1)
  assert_eq(batch.attachments[0].data, raw)
}

///|
test "Batch：gzip 输入先解压再解析" {
  let raw = @utf8.encode("a\nb\n")
  let gz = @gzip.gzip(raw)
  let session = ImportSession::new(ImportOptions::new("test.import"), None)
  session.push(gz)
  session.finish(import_mock_registry())
  assert_true(session.peek_error() is None)
  assert_eq(session.record_count(), 2)
  let batch = decode_batch(session.pull(0))
  assert_eq(batch.records.length(), 2)
}

///|
test "Frames：输出 record 帧流" {
  let options : ImportOptions = {
    ..ImportOptions::new("test.import"),
    output_mode: ImportOutputMode::Frames,
  }
  let session = ImportSession::new(options, None)
  session.push(@utf8.encode("a\nb\n"))
  session.finish(import_mock_registry())
  assert_eq(session.record_count(), 2)
  assert_eq(count_frames(session.pull(0)), 2)
}

///|
test "dedupe=true：同 platform_id 重复记录折叠" {
  let options : ImportOptions = {
    ..ImportOptions::new("test.import"),
    dedupe: true,
  }
  let session = ImportSession::new(options, None)
  session.push(@utf8.encode("a\na\n"))
  session.finish(import_mock_registry())
  assert_eq(session.record_count(), 1)
  let batch = decode_batch(session.pull(0))
  assert_eq(batch.records.length(), 1)
  assert_true(batch.dedupe_report is Some(_))
}

///|
test "未注册 adapter：finish 返回错误且不产出结果" {
  let session = ImportSession::new(ImportOptions::new("missing.adapter"), None)
  session.push(@utf8.encode("a\n"))
  session.finish(@adapter_api.Registry::new())
  assert_true(session.peek_error() is Some(_))
  assert_eq(session.is_done(), false)
  assert_eq(session.pull(0).length(), 0)
}

///|
test "进度：IMPORT 操作、BYTES 口径、resumable=false、processed 随 push 前进" {
  @progress.clear_run()
  let options : ImportOptions = {
    ..ImportOptions::new("test.import"),
    total_bytes: 10L,
  }
  let session = ImportSession::new(options, None)
  let snap = @progress.snapshot()
  assert_eq(snap.operation.to_enum().0, 1U) // PROGRESS_OPERATION_IMPORT
  assert_eq(snap.unit.to_enum().0, 1U) // PROGRESS_UNIT_BYTES
  assert_eq(snap.total, 10UL)
  assert_eq(snap.resumable, false)
  session.push(@utf8.encode("abcd"))
  let snap2 = @progress.snapshot()
  assert_eq(snap2.processed, 4UL)
}
