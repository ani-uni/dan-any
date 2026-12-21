// ImportSession P0（Whole 兜底）测试。

///|
struct ImportMockAdapter {
  id : String
}

///|
fn ImportMockAdapter::new(id : String) -> Self {
  { id, }
}

///|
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

///|
impl @adapter_api.DanmakuAdapter for ImportMockAdapter with fn detect(
  self,
  bytes,
) {
  ignore(self)
  bytes.length() > 0
}

///|
impl @adapter_api.DanmakuAdapter for ImportMockAdapter with fn import_bytes(
  self,
  bytes,
  idp,
) raise {
  let text = @utf8.decode(bytes.clamped_view())
  let records : Array[@v3.DanmakuRecord] = []
  let origins : Array[@v3.OriginRecord] = []
  let links : Array[@v3.OriginLink] = []
  let lines : Array[String] = []
  for raw in text.split("\n") {
    let line = raw.to_owned()
    if !line.is_empty() {
      lines.push(line)
    }
  }
  @progress.begin_import_batch(lines.length())
  for line in lines {
    @progress.report_advance()
    if line.is_empty() {
      continue
    }
    let data : @v3.Danmaku = {
      time: None,
      author: None,
      classification: None,
      appearance: None,
      content: Some({ body: @v3.DanmakuContent_Body::Text(line), }),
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
      meta_index: 0U,
      source_danmaku: None,
      source_author: None,
      fidelity: None,
      imported_at_ms: None,
      extensions: [],
      platform_id: line,
    })
    links.push({
      record_id: rid,
      origins: [{ origin_id: oid, locator: None, raw: None, }],
    })
  }
  @progress.finish_import_batch()
  {
    records,
    origins,
    origin_links: links,
    attachments: [
      { sha256: Bytes::from_array(@crypto.sha256(bytes)), data: bytes, },
    ],
    preservation: None,
    weight_signals: [],
    relations: [],
    merge_groups: [],
    header: None,
    dedupe_report: None,
    origin_metas: [{
      platform: "test",
      format: "text",
      source_media: None,
      adapter_id: self.id,
      adapter_version: "1",
      default_fidelity: None,
      extensions: [],
    }],
  }
}

///|
impl @adapter_api.StreamParsable for ImportMockAdapter with fn new_stream(self) -> @adapter_api.ChunkAccumulatingStream {
  @adapter_api.ChunkAccumulatingStream::new(self)
}

///|
fn import_mock_registry() -> @adapter_api.Registry {
  let reg = @adapter_api.Registry::new()
  reg.register(ImportMockAdapter::new("test.import"))
  reg
}

///|
fn decode_batch(bytes : Bytes) -> @v3.DanmakuBundle {
  let r : Result[@v3.DanmakuBundle, Error] = Ok(
    @v3.DanmakuBundle::read(@lib.BytesReader::from_bytes(bytes)),
  ) catch {
    e => Err(e)
  }
  r.unwrap()
}

///|
test "Batch：分块 push + finish 得到完整 batch，源附件默认剥离" {
  @progress.clear_run()
  let options : ImportOptions = {
    ..ImportOptions::new("test.import"),
    total_bytes: 4L,
  }
  let session = ImportSession::new(options)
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
  let session = ImportSession::new(options)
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
  let session = ImportSession::new(ImportOptions::new("test.import"))
  session.push(gz)
  session.finish(import_mock_registry())
  assert_true(session.peek_error() is None)
  assert_eq(session.record_count(), 2)
  let batch = decode_batch(session.pull(0))
  assert_eq(batch.records.length(), 2)
}

///|
test "dedupe=true：同 platform_id 重复记录折叠" {
  let options : ImportOptions = {
    ..ImportOptions::new("test.import"),
    dedupe: true,
  }
  let session = ImportSession::new(options)
  session.push(@utf8.encode("a\na\n"))
  session.finish(import_mock_registry())
  assert_eq(session.record_count(), 1)
  let batch = decode_batch(session.pull(0))
  assert_eq(batch.records.length(), 1)
  assert_true(batch.dedupe_report is Some(_))
}

///|
test "未注册 adapter：finish 返回错误且不产出结果" {
  let session = ImportSession::new(ImportOptions::new("missing.adapter"))
  session.push(@utf8.encode("a\n"))
  session.finish(@adapter_api.Registry::new())
  assert_true(session.peek_error() is Some(_))
  assert_eq(session.is_done(), false)
  assert_eq(session.pull(0).length(), 0)
}

///|
test "进度：IMPORT 操作、BYTES 口径、resumable=false；push 只进 DECODE 阶段不推进主进度" {
  @progress.clear_run()
  let options : ImportOptions = {
    ..ImportOptions::new("test.import"),
    total_bytes: 10L,
  }
  let session = ImportSession::new(options)
  let snap = @progress.snapshot()
  assert_eq(snap.operation.to_enum().0, 1U) // PROGRESS_OPERATION_IMPORT
  assert_eq(snap.unit.to_enum().0, 1U) // PROGRESS_UNIT_BYTES
  assert_eq(snap.total, 10UL)
  assert_eq(snap.resumable, false)
  session.push(@utf8.encode("abcd"))
  let snap2 = @progress.snapshot()
  // 主进度留给 PARSE 阶段的 import 批次；push 不应让进度提前跑满。
  assert_eq(snap2.processed, 0UL)
  assert_eq(snap2.total, 10UL)
}

///|
test "导入 PARSE 进度：逐条递增且 100% 紧邻解析完成" {
  @progress.clear_run()
  let events : Array[(Int32, Int32)] = []
  @progress.register_progress_sink("import", fn(p, t) { events.push((p, t)) })
  @progress.set_current_name("import")
  let options : ImportOptions = {
    ..ImportOptions::new("test.import"),
    total_bytes: 6L,
  }
  let session = ImportSession::new(options)
  session.push(@utf8.encode("a\nb\nc\n"))
  session.finish(import_mock_registry())
  @progress.unregister_progress_sink("import")
  assert_true(session.peek_error() is None)
  assert_eq(session.record_count(), 3)
  // push 不再上报主进度；PARSE 阶段 0/3 → 3/3（小样本每 100 条节流只在末条上报）。
  assert_true(events.length() >= 2)
  assert_eq(events[0].0, 0)
  assert_eq(events[0].1, 3)
  assert_eq(events[events.length() - 1].0, 3)
  assert_eq(events[events.length() - 1].1, 3)
}

///|
test "seed 决定 record id：同 seed 同 id，异 seed 异 id，与 created_at_ms 无关" {
  let options_a : ImportOptions = {
    ..ImportOptions::new("test.import"),
    seed: 42L,
    created_at_ms: 1000L,
  }
  let session_a = ImportSession::new(options_a)
  session_a.push(@utf8.encode("a\nb\n"))
  session_a.finish(import_mock_registry())
  assert_true(session_a.peek_error() is None)
  let batch_a = decode_batch(session_a.pull(0))
  let ids_a : Array[String] = []
  for r in batch_a.records {
    ids_a.push(r.id)
  }
  let options_b : ImportOptions = {
    ..ImportOptions::new("test.import"),
    seed: 42L,
    created_at_ms: 999999L,
  }
  let session_b = ImportSession::new(options_b)
  session_b.push(@utf8.encode("a\nb\n"))
  session_b.finish(import_mock_registry())
  assert_true(session_b.peek_error() is None)
  let batch_b = decode_batch(session_b.pull(0))
  let ids_b : Array[String] = []
  for r in batch_b.records {
    ids_b.push(r.id)
  }
  let options_c : ImportOptions = {
    ..ImportOptions::new("test.import"),
    seed: 43L,
    created_at_ms: 1000L,
  }
  let session_c = ImportSession::new(options_c)
  session_c.push(@utf8.encode("a\nb\n"))
  session_c.finish(import_mock_registry())
  assert_true(session_c.peek_error() is None)
  let batch_c = decode_batch(session_c.pull(0))
  let ids_c : Array[String] = []
  for r in batch_c.records {
    ids_c.push(r.id)
  }
  assert_true(ids_a == ids_b) // 同 seed，不同 created_at_ms → 同 id
  assert_true(ids_a != ids_c) // 异 seed，同 created_at_ms → 异 id
}

///|
test "Batch：auto_seed 在 finish 时按原始输入派生 seed" {
  let raw = @utf8.encode("a\nb\n")
  let expected_seed = @identity.seed_from_bytes(raw)
  let auto_session = ImportSession::new({
    ..ImportOptions::new("test.import"),
    auto_seed: true,
  })
  auto_session.push(raw)
  // ABI 宿主在 finish 前解析 seed 以构造组件 Registry；此处验证与 finish 内派生一致。
  assert_eq(auto_session.resolve_seed(), expected_seed)
  auto_session.finish(import_mock_registry())
  assert_true(auto_session.peek_error() is None)
  let auto_ids : Array[String] = []
  for r in decode_batch(auto_session.pull(0)).records {
    auto_ids.push(r.id)
  }
  let explicit_session = ImportSession::new({
    ..ImportOptions::new("test.import"),
    seed: expected_seed,
  })
  explicit_session.push(raw)
  explicit_session.finish(import_mock_registry())
  let explicit_ids : Array[String] = []
  for r in decode_batch(explicit_session.pull(0)).records {
    explicit_ids.push(r.id)
  }
  assert_true(auto_ids.length() > 0)
  assert_true(auto_ids == explicit_ids)
}

///|
test "Batch：UTF-16LE BOM 输入归一化为 UTF-8，Original 附件保留原始字节" {
  let text = "a\nb\n"
  let raw : Array[Byte] = [b'\xff', b'\xfe']
  for ch in text {
    let cp = ch.to_int()
    raw.push((cp & 0xFF).to_byte())
    raw.push(((cp >> 8) & 0xFF).to_byte())
  }
  let bytes = Bytes::from_iter(raw.iter())
  let session = ImportSession::new({
    ..ImportOptions::new("test.import"),
    attachment: ImportAttachmentPolicy::Original,
  })
  session.push(bytes)
  session.finish(import_mock_registry())
  assert_true(session.peek_error() is None)
  let batch = decode_batch(session.pull(0))
  assert_eq(batch.records.length(), 2)
  assert_eq(batch.attachments.length(), 1)
  assert_eq(batch.attachments[0].data, bytes)
  assert_eq(
    batch.attachments[0].sha256,
    Bytes::from_array(@crypto.sha256(bytes)),
  )
}

///|
struct BinaryEchoAdapter {
  id : String
  carrier : String
  seen : Ref[Bytes]
}

///|
impl @adapter_api.DanmakuAdapter for BinaryEchoAdapter with fn info(self) {
  {
    id: self.id,
    version: "1",
    platform: "test",
    carrier: self.carrier,
    format_version: None,
    source: None,
  }
}

///|
impl @adapter_api.DanmakuAdapter for BinaryEchoAdapter with fn detect(self, bytes) {
  ignore(self)
  bytes.length() > 0
}

///|
impl @adapter_api.DanmakuAdapter for BinaryEchoAdapter with fn import_bytes(
  self,
  bytes,
  _idp,
) raise {
  self.seen.val = bytes
  {
    records: [],
    origins: [],
    origin_links: [],
    attachments: [],
    preservation: None,
    weight_signals: [],
    relations: [],
    merge_groups: [],
    header: None,
    dedupe_report: None,
    origin_metas: [{
      platform: "test",
      format: "text",
      source_media: None,
      adapter_id: self.id,
      adapter_version: "1",
      default_fidelity: None,
      extensions: [],
    }],
  }
}

///|
impl @adapter_api.StreamParsable for BinaryEchoAdapter with fn new_stream(self) -> @adapter_api.ChunkAccumulatingStream {
  @adapter_api.ChunkAccumulatingStream::new(self)
}

///|
test "Batch：二进制载体跳过文本编码归一（含 UTF-16 BOM 前缀与 ABI 空 carrier 兜底）" {
  let raw = Bytes::from_array([
    b'\xff', b'\xfe', b'\x0a', b'\x00', b'\x41', b'\x00', b'\x42', b'\x00',
  ])
  let seen : Ref[Bytes] = Ref(Bytes::make(0, b'\x00'))
  let reg = @adapter_api.Registry::new()
  reg.register(BinaryEchoAdapter::{ id: "test.pb", carrier: "pb", seen })
  let session = ImportSession::new(ImportOptions::new("test.pb"))
  session.push(raw)
  session.finish(reg)
  assert_true(session.peek_error() is None)
  assert_eq(seen.val, raw)

  // ABI 自动注册 carrier="" 时，按内置二进制适配器 ID 仍跳过文本编码归一
  let seen_abi : Ref[Bytes] = Ref(Bytes::make(0, b'\x00'))
  let reg_abi = @adapter_api.Registry::new()
  reg_abi.register(
    BinaryEchoAdapter::{
      id: "dan_any.adapter.iqiyi-pb",
      carrier: "",
      seen: seen_abi,
    },
  )
  let session_abi = ImportSession::new(
    ImportOptions::new("dan_any.adapter.iqiyi-pb"),
  )
  session_abi.push(raw)
  session_abi.finish(reg_abi)
  assert_true(session_abi.peek_error() is None)
  assert_eq(seen_abi.val, raw)
}
