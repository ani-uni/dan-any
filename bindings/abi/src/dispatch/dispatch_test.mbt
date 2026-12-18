// ABI v1 oneof Request/Response 分发测试。

fn call(req : @abiv1.Request) -> @abiv1.Response {
  let buf : Buffer = Buffer()
  req.write(buf) catch {
    e => abort("req 编码失败: \{e}")
  }
  @abiv1.Response::read(@lib.BytesReader::from_bytes(@dispatch.handle_request(buf.to_bytes()))) catch {
    e => abort("resp 解码失败: \{e}")
  }
}

fn req(payload : @abiv1.Request_Payload) -> @abiv1.Request {
  { ..@abiv1.Request::default(), payload, }
}

test "Echo round-trip" {
  let resp = call(req(@abiv1.Request_Payload::Echo({ bundle: b"hello", })))
  assert_eq(resp.status, @abiv1.AbiStatus::ABI_STATUS_OK)
  match resp.payload {
    @abiv1.Response_Payload::Bytes(p) => assert_eq(p.data, b"hello")
    _ => abort("Echo 应返回 Bytes payload")
  }
}

test "AbiStatus error mapping: request decode" {
  let resp = @abiv1.Response::read(
    @lib.BytesReader::from_bytes(@dispatch.handle_request(b"\x08")),
  ) catch {
    _ => abort("应返回可解码 Response")
  }
  assert_eq(resp.status, @abiv1.AbiStatus::ABI_STATUS_REQUEST_DECODE_ERROR)
}

test "AbiStatus error mapping: bundle decode" {
  let resp = call(req(@abiv1.Request_Payload::Validate({ bundle: b"\x0a\x05ab", })))
  assert_eq(resp.status, @abiv1.AbiStatus::ABI_STATUS_BUNDLE_DECODE_ERROR)
}

test "ComponentCall unknown component" {
  let resp = call(req(@abiv1.Request_Payload::ComponentCall({
    component_id: "missing",
    payload: b"x",
    import_seed: 0UL,
    config: b"",
  })))
  assert_eq(resp.status, @abiv1.AbiStatus::ABI_STATUS_UNSUPPORTED_OP)
}

test "ComponentCall registered" {
  @dispatch.register_component("echo", fn(payload, _seed, _config) { Some(payload) })
  let resp = call(req(@abiv1.Request_Payload::ComponentCall({
    component_id: "echo",
    payload: b"abc",
    import_seed: 0UL,
    config: b"",
  })))
  assert_eq(resp.status, @abiv1.AbiStatus::ABI_STATUS_OK)
  match resp.payload {
    @abiv1.Response_Payload::Bytes(p) => assert_eq(p.data, b"abc")
    _ => abort("应返回 Bytes payload")
  }
}

test "WholeImport lifecycle with registered component" {
  @dispatch.register_component("empty.import", fn(_payload, _seed, _config) {
    let bundle : @v3.DanmakuBundle = @v3.DanmakuBundle::default()
    let buf : Buffer = Buffer()
    bundle.write(buf) catch { _ => () }
    Some(buf.to_bytes())
  })
  let cfg = @abiv1.WholeImportConfig::default()
  let cfg = { ..cfg, adapter_id: "empty.import", }
  let opened = call(req(@abiv1.Request_Payload::ImportOpen({ config: Some(cfg), })))
  assert_eq(opened.status, @abiv1.AbiStatus::ABI_STATUS_OK)
  let h = match opened.payload {
    @abiv1.Response_Payload::SessionOpen(p) => p.handle
    _ => abort("ImportOpen 应返回 SessionOpen")
  }
  ignore(call(req(@abiv1.Request_Payload::ImportPush({ handle: h, chunk: b"x", }))))
  let finished = call(req(@abiv1.Request_Payload::ImportFinish({ handle: h, })))
  assert_eq(finished.status, @abiv1.AbiStatus::ABI_STATUS_OK)
  match finished.payload {
    @abiv1.Response_Payload::SessionFinish(p) => assert_eq(p.done, true)
    _ => abort("ImportFinish 应返回 SessionFinish")
  }
  ignore(call(req(@abiv1.Request_Payload::ImportClose({ handle: h, }))))
}

test "SummarySection enum mapping" {
  let summary_req : @abiv1.BatchSummaryRequest = {
    bundle: b"",
    include_: [
      @abiv1.SummarySection::SUMMARY_SECTION_POSITION,
      @abiv1.SummarySection::SUMMARY_SECTION_ADVANCED,
      @abiv1.SummarySection::SUMMARY_SECTION_AUTHORS,
    ],
  }
  let resp = call(req(@abiv1.Request_Payload::BatchSummary(summary_req)))
  assert_eq(resp.status, @abiv1.AbiStatus::ABI_STATUS_OK)
  match resp.payload {
    @abiv1.Response_Payload::BatchSummary(s) => assert_eq(s.records, 0U)
    _ => abort("BatchSummary 应返回 BatchSummary payload")
  }
}

test "StreamOpen..StreamClose vs ImportOpen..ImportClose" {
  let stream_cfg = @abiv1.StreamImportConfig::default()
  let opened = call(req(@abiv1.Request_Payload::StreamOpen({ config: Some(stream_cfg), })))
  assert_eq(opened.status, @abiv1.AbiStatus::ABI_STATUS_OK)
  let h = match opened.payload {
    @abiv1.Response_Payload::SessionOpen(p) => p.handle
    _ => abort("StreamOpen 应返回 SessionOpen")
  }
  ignore(call(req(@abiv1.Request_Payload::StreamPush({ handle: h, chunk: b"x", }))))
  ignore(call(req(@abiv1.Request_Payload::StreamFinish({ handle: h, }))))
  ignore(call(req(@abiv1.Request_Payload::StreamPull({ handle: h, max_bytes: 0U, }))))
  let closed = call(req(@abiv1.Request_Payload::StreamClose({ handle: h, })))
  assert_eq(closed.status, @abiv1.AbiStatus::ABI_STATUS_OK)
}

test "SplitMode enum mapping" {
  let cfg : @abiv1.SplitBatchConfig = {
    records_per_chunk: 1U,
    mode: @abiv1.SplitMode::SPLIT_MODE_RECORDS_ONLY,
  }
  let resp = call(req(@abiv1.Request_Payload::SplitBatch({
    bundle: b"",
    config: Some(cfg),
  })))
  assert_eq(resp.status, @abiv1.AbiStatus::ABI_STATUS_OK)
}

test "JobStart merge budget 0 runs to completion" {
  let resp = call(req(@abiv1.Request_Payload::JobStart({
    budget_units: 0U,
    target: @abiv1.JobStartRequest_Target::Merge({ bundles: [], dedupe: false }),
  })))
  assert_eq(resp.status, @abiv1.AbiStatus::ABI_STATUS_OK)
}

test "JobStart unknown component" {
  let resp = call(req(@abiv1.Request_Payload::JobStart({
    budget_units: 0U,
    target: @abiv1.JobStartRequest_Target::ComponentCall({
      component_id: "missing",
      payload: b"",
      import_seed: 0UL,
      config: b"",
    }),
  })))
  assert_eq(resp.status, @abiv1.AbiStatus::ABI_STATUS_UNSUPPORTED_OP)
  assert_true(resp.error.unwrap().has_prefix("unknown component:"))
}

test "JobStart ComponentCall falls back to non-chunked component" {
  @dispatch.register_component("sync.only", fn(payload, _seed, _config) { Some(payload) })
  let resp = call(req(@abiv1.Request_Payload::JobStart({
    budget_units: 10U,
    target: @abiv1.JobStartRequest_Target::ComponentCall({
      component_id: "sync.only",
      payload: b"fallback-ok",
      import_seed: 0UL,
      config: b"",
    }),
  })))
  assert_eq(resp.status, @abiv1.AbiStatus::ABI_STATUS_OK)
  match resp.payload {
    @abiv1.Response_Payload::Bytes(p) => assert_eq(p.data, b"fallback-ok")
    _ => abort("回退同步组件应返回 Bytes payload")
  }
}

test "JobStart ImportFinish yields by phase and keeps output for pull" {
  @dispatch.register_component("one.record.import", fn(_payload, _seed, _config) {
    let d : @v3.Danmaku = {
      time: Some({ position_ms: 1000U, duration_ms: None }),
      author: None, classification: None, appearance: None,
      content: Some({ body: @v3.DanmakuContent_Body::Text("hi") }), send_time: None,
    }
    let bundle : @v3.DanmakuBundle = {
      ..@v3.DanmakuBundle::default(),
      records: [{ id: "r1", data: Some(d), content_digest: None }],
    }
    let buf : Buffer = Buffer()
    bundle.write(buf) catch { _ => () }
    Some(buf.to_bytes())
  })
  let cfg : @abiv1.WholeImportConfig = {
    ..@abiv1.WholeImportConfig::default(),
    adapter_id: "one.record.import",
  }
  let opened = call(req(@abiv1.Request_Payload::ImportOpen({ config: Some(cfg), })))
  let h = match opened.payload {
    @abiv1.Response_Payload::SessionOpen(p) => p.handle
    _ => abort("ImportOpen 应返回 SessionOpen")
  }
  ignore(call(req(@abiv1.Request_Payload::ImportPush({ handle: h, chunk: b"raw", }))))
  let s0 = call({
    ..req(@abiv1.Request_Payload::JobStart({
      budget_units: 10U,
      target: @abiv1.JobStartRequest_Target::ImportFinish({ handle: h }),
    })),
    want_progress: true,
  })
  assert_eq(s0.status, @abiv1.AbiStatus::ABI_STATUS_IN_PROGRESS)
  let jh = match s0.payload {
    @abiv1.Response_Payload::JobProgress(p) => p.job_handle
    _ => abort("JobStart ImportFinish 应返回 JobProgress")
  }
  let s1 = call({
    ..req(@abiv1.Request_Payload::JobStep({ job_handle: jh, budget_units: 10U })),
    want_progress: true,
  })
  assert_eq(s1.status, @abiv1.AbiStatus::ABI_STATUS_IN_PROGRESS)
  assert_eq(s1.progress_state.unwrap().phase, @v3.ProgressPhase::PROGRESS_PHASE_DEDUPE)
  let s2 = call({
    ..req(@abiv1.Request_Payload::JobStep({ job_handle: jh, budget_units: 10U })),
    want_progress: true,
  })
  assert_eq(s2.status, @abiv1.AbiStatus::ABI_STATUS_OK)
  match s2.payload {
    @abiv1.Response_Payload::SessionFinish(p) => {
      assert_eq(p.done, true)
      assert_eq(p.record_count, 1U)
      assert_true(p.output_length > 0U)
    }
    _ => abort("完成时应返回 SessionFinish")
  }
  let pulled = call(req(@abiv1.Request_Payload::ImportPull({ handle: h, max_bytes: 0U })))
  match pulled.payload {
    @abiv1.Response_Payload::SessionPull(p) => {
      assert_true(p.output.length() > 0)
      let decoded = @v3.DanmakuBundle::read(@lib.BytesReader::from_bytes(p.output)) catch {
        _ => abort("pull 字节应可解码为 DanmakuBundle")
      }
      assert_eq(decoded.records.length(), 1)
    }
    _ => abort("ImportPull 应返回 SessionPull")
  }
  ignore(call(req(@abiv1.Request_Payload::ImportClose({ handle: h, }))))
}

test "handle_request_decoded dispatches without re-decoding" {
  let raw = @dispatch.handle_request_decoded(req(@abiv1.Request_Payload::Echo({ bundle: b"ok", })))
  let resp = @abiv1.Response::read(@lib.BytesReader::from_bytes(raw)) catch {
    _ => abort("应返回可解码 Response")
  }
  assert_eq(resp.status, @abiv1.AbiStatus::ABI_STATUS_OK)
  match resp.payload {
    @abiv1.Response_Payload::Bytes(p) => assert_eq(p.data, b"ok")
    _ => abort("应返回 Bytes payload")
  }
}

test "JobStart ImportFinish unknown handle" {
  let resp = call(req(@abiv1.Request_Payload::JobStart({
    budget_units: 0U,
    target: @abiv1.JobStartRequest_Target::ImportFinish({ handle: 999999U }),
  })))
  assert_eq(resp.status, @abiv1.AbiStatus::ABI_STATUS_INTERNAL_ERROR)
}

test "JobAbort unknown handle is no-op" {
  let resp = call(req(@abiv1.Request_Payload::JobAbort({ job_handle: 999999U })))
  assert_eq(resp.status, @abiv1.AbiStatus::ABI_STATUS_OK)
}

test "ProgressQuery carries snapshot" {
  let resp = call(req(@abiv1.Request_Payload::ProgressQuery(@abiv1.ProgressQueryRequest::default())))
  assert_eq(resp.status, @abiv1.AbiStatus::ABI_STATUS_OK)
  assert_true(resp.progress_state is Some(_))
}

test "ComponentCall and JobStart forward config" {  @dispatch.register_component("cfg.echo", fn(payload, _seed, config) {
    let buf : Buffer = Buffer()
    buf.write_bytesview(payload[:])
    buf.write_byte(b':')
    buf.write_bytesview(config[:])
    Some(buf.to_bytes())
  })
  let resp = call(req(@abiv1.Request_Payload::ComponentCall({
    component_id: "cfg.echo",
    payload: b"data",
    import_seed: 0UL,
    config: b"opt",
  })))
  assert_eq(resp.status, @abiv1.AbiStatus::ABI_STATUS_OK)
  match resp.payload {
    @abiv1.Response_Payload::Bytes(p) => assert_eq(p.data, b"data:opt")
    _ => abort("应返回 Bytes payload")
  }

  let captured : Ref[Bytes] = Ref(b"")
  @dispatch.register_component_job(
    "cfg.job",
    fn(payload, config) {
      let buf : Buffer = Buffer()
      buf.write_bytesview(payload[:])
      buf.write_byte(b'|')
      buf.write_bytesview(config[:])
      captured.val = buf.to_bytes()
      Bytes::from_array([b'\x00', b'\x00', b'\x00', b'\x01'])
    },
    fn(_budget) {
      let buf : Buffer = Buffer()
      buf.write_byte(b'\x01')
      buf.write_bytesview(captured.val[:])
      buf.to_bytes()
    },
    fn() { () },
  )
  let job_resp = call(req(@abiv1.Request_Payload::JobStart({
    budget_units: 0U,
    target: @abiv1.JobStartRequest_Target::ComponentCall({
      component_id: "cfg.job",
      payload: b"in",
      import_seed: 0UL,
      config: b"cfg",
    }),
  })))
  assert_eq(job_resp.status, @abiv1.AbiStatus::ABI_STATUS_OK)
  match job_resp.payload {
    @abiv1.Response_Payload::Bytes(p) => assert_eq(p.data, b"in|cfg")
    _ => abort("job 应返回 Bytes payload")
  }
}

test "NormalizeInput decompresses and decodes UTF-16LE BOM" {
  let utf16 = Bytes::from_array([
    b'\xff', b'\xfe',
    b'\x68', b'\x00',
    b'\x69', b'\x00',
  ])
  let gz = @gzip.gzip(utf16)
  let resp = call(req(@abiv1.Request_Payload::NormalizeInput({
    data: gz,
    filename: Some("sample.xml.gz"),
    codec_hint: None,
    decode_text_encoding: true,
  })))
  assert_eq(resp.status, @abiv1.AbiStatus::ABI_STATUS_OK)
  match resp.payload {
    @abiv1.Response_Payload::NormalizeInput(p) => {
      assert_eq(p.data, b"hi")
      assert_eq(p.codec, @parserproto.CODEC_GZIP)
      assert_eq(p.original_size, gz.length().to_uint64())
      assert_eq(p.normalized_size, 2UL)
      assert_eq(p.detected_encoding, "utf-16le-bom")
    }
    _ => abort("NormalizeInput 应返回 NormalizeInput payload")
  }
}

test "NormalizeInput decode_text_encoding=false keeps bytes" {
  let utf16 = Bytes::from_array([b'\xff', b'\xfe', b'\x68', b'\x00'])
  let resp = call(req(@abiv1.Request_Payload::NormalizeInput({
    data: utf16,
    filename: None,
    codec_hint: Some(@parserproto.CODEC_NONE),
    decode_text_encoding: false,
  })))
  assert_eq(resp.status, @abiv1.AbiStatus::ABI_STATUS_OK)
  match resp.payload {
    @abiv1.Response_Payload::NormalizeInput(p) => {
      assert_eq(p.data, utf16)
      assert_eq(p.detected_encoding, "")
      assert_eq(p.codec, @parserproto.CODEC_NONE)
    }
    _ => abort("NormalizeInput 应返回 NormalizeInput payload")
  }
}

test "NormalizeInput decompress failure returns CONVERT_ERROR" {
  let resp = call(req(@abiv1.Request_Payload::NormalizeInput({
    data: Bytes::from_array([0x1f, 0x8b, 0x00, 0x00]),
    filename: None,
    codec_hint: Some(@parserproto.CODEC_GZIP),
    decode_text_encoding: true,
  })))
  assert_eq(resp.status, @abiv1.AbiStatus::ABI_STATUS_CONVERT_ERROR)
}
