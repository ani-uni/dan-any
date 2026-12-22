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

fn pipeline_test_danmaku(text : String) -> @v3.Danmaku {
  {
    time: Some({ position_ms: 1000U, duration_ms: None }),
    author: None,
    classification: None,
    appearance: None,
    content: Some({ body: @v3.DanmakuContent_Body::Text(text) }),
    send_time: None,
  }
}

fn pipeline_test_bundle(text : String) -> @v3.DanmakuBundle {
  {
    ..@v3.DanmakuBundle::default(),
    records: [{
      id: "r1",
      data: Some(pipeline_test_danmaku(text)),
      content_digest: None,
    }],
  }
}

fn pipeline_test_bundle_with_stale_digest(text : String) -> @v3.DanmakuBundle {
  {
    ..@v3.DanmakuBundle::default(),
    records: [{
      id: "r1",
      data: Some(pipeline_test_danmaku(text)),
      content_digest: Some({ algorithm: "stale", value: b"old" }),
    }],
  }
}

fn pipeline_test_encode(bundle : @v3.DanmakuBundle) -> Bytes {
  let buf : Buffer = Buffer()
  bundle.write(buf) catch { _ => abort("bundle 编码失败") }
  buf.to_bytes()
}

fn pipeline_test_decode(bytes : Bytes) -> @v3.DanmakuBundle {
  @v3.DanmakuBundle::read(@lib.BytesReader::from_bytes(bytes)) catch {
    _ => abort("bundle 解码失败")
  }
}

fn pipeline_test_request(
  bundle_bytes : Bytes,
  steps : Array[@abiv1.PluginPipelineStep],
  mode : @abiv1.PipelineDigestMode,
) -> @abiv1.Request {
  req(@abiv1.Request_Payload::RunPipeline({
    bundle: bundle_bytes,
    steps,
    digest_mode: mode,
    created_at_ms: Some(12345UL),
  }))
}

fn pipeline_test_set_first_text(
  bundle : @v3.DanmakuBundle,
  text : String,
) -> @v3.DanmakuBundle {
  let records : Array[@v3.DanmakuRecord] = []
  let mut first = true
  for rec in bundle.records {
    if first {
      first = false
      match rec.data {
        Some(d) =>
          records.push({
            ..rec,
            data: Some({
              ..d,
              content: Some({ body: @v3.DanmakuContent_Body::Text(text) }),
            }),
          })
        None => records.push(rec)
      }
    } else {
      records.push(rec)
    }
  }
  { ..bundle, records }
}

fn pipeline_test_append(
  bundle : @v3.DanmakuBundle,
  id : String,
  text : String,
) -> @v3.DanmakuBundle {
  let records : Array[@v3.DanmakuRecord] = []
  for rec in bundle.records {
    records.push(rec)
  }
  records.push({
    id,
    data: Some(pipeline_test_danmaku(text)),
    content_digest: None,
  })
  { ..bundle, records }
}

fn pipeline_test_encode_response(resp : @v3.PluginResponse) -> Bytes {
  let buf : Buffer = Buffer()
  resp.write(buf) catch { _ => abort("PluginResponse 编码失败") }
  buf.to_bytes()
}

test "RunPipeline in-memory multi-step order and reports" {
  @dispatch.clear_pipeline_plugins()
  let order : Ref[Array[String]] = Ref([])
  let seen_config : Ref[Bytes] = Ref(b"")
  let seen_created : Ref[UInt64] = Ref(0UL)
  @dispatch.register_pipeline_plugin("pipe.mem.one", fn(bundle, mname, config, created) {
    order.val.push("one:\{mname}")
    seen_config.val = config
    seen_created.val = created
    Ok((pipeline_test_append(bundle, "r2", "b"), b"rep-one"))
  })
  @dispatch.register_pipeline_plugin("pipe.mem.two", fn(bundle, mname, _config, _created) {
    order.val.push("two:\{mname}")
    Ok((pipeline_test_append(bundle, "r3", "c"), b"rep-two"))
  })
  let steps : Array[@abiv1.PluginPipelineStep] = [
    { plugin_id: "pipe.mem.one", method_: "m1", config: b"cfg1" },
    { plugin_id: "pipe.mem.two", method_: "m2", config: b"cfg2" },
  ]
  let resp = call(
    pipeline_test_request(
      pipeline_test_encode(pipeline_test_bundle("a")),
      steps,
      @abiv1.PipelineDigestMode::PIPELINE_DIGEST_ONCE_AT_END,
    ),
  )
  assert_eq(resp.status, @abiv1.AbiStatus::ABI_STATUS_OK)
  assert_eq(order.val.length(), 2)
  assert_eq(order.val[0], "one:m1")
  assert_eq(order.val[1], "two:m2")
  assert_eq(seen_config.val, b"cfg1")
  assert_eq(seen_created.val, 12345UL)
  match resp.payload {
    @abiv1.Response_Payload::RunPipeline(p) => {
      assert_eq(p.step_reports.length(), 2)
      assert_eq(p.step_reports[0].plugin_id, "pipe.mem.one")
      assert_eq(p.step_reports[0].method_, "m1")
      assert_eq(p.step_reports[0].report, b"rep-one")
      assert_eq(p.step_reports[1].plugin_id, "pipe.mem.two")
      assert_eq(p.step_reports[1].method_, "m2")
      assert_eq(p.step_reports[1].report, b"rep-two")
      let final_bundle = pipeline_test_decode(p.bundle)
      assert_eq(final_bundle.records.length(), 3)
      assert_eq(final_bundle.records[0].id, "r1")
      assert_eq(final_bundle.records[1].id, "r2")
      assert_eq(final_bundle.records[2].id, "r3")
    }
    _ => abort("RunPipeline 应返回 RunPipeline payload")
  }
}

test "RunPipeline digest mode ONCE_AT_END, SKIP_FOR_VIEW, EVERY_STEP" {
  @dispatch.clear_pipeline_plugins()
  let stale : @v3.Digest = { algorithm: "stale", value: b"old" }
  let observed : Ref[@v3.Digest] = Ref(stale)
  @dispatch.register_pipeline_plugin("pipe.digest.step1", fn(bundle, _method, _config, _created) {
    Ok((pipeline_test_set_first_text(bundle, "b"), b"step1"))
  })
  @dispatch.register_pipeline_plugin("pipe.digest.step2", fn(bundle, _method, _config, _created) {
    observed.val = match bundle.records[0].content_digest {
      Some(d) => d
      None => stale
    }
    Ok((pipeline_test_set_first_text(bundle, "c"), b"step2"))
  })
  let steps : Array[@abiv1.PluginPipelineStep] = [
    { plugin_id: "pipe.digest.step1", method_: "run", config: b"" },
    { plugin_id: "pipe.digest.step2", method_: "run", config: b"" },
  ]
  let expected_b = @digest.semantic_digest(pipeline_test_danmaku("b"))
  let expected_c = @digest.semantic_digest(pipeline_test_danmaku("c"))
  let run_case = fn(mode : @abiv1.PipelineDigestMode) -> (@v3.Digest, @v3.Digest) {
    observed.val = stale
    let resp = call(
      pipeline_test_request(
        pipeline_test_encode(pipeline_test_bundle_with_stale_digest("a")),
        steps,
        mode,
      ),
    )
    if resp.status != @abiv1.AbiStatus::ABI_STATUS_OK {
      abort("RunPipeline 应返回 OK")
    }
    match resp.payload {
      @abiv1.Response_Payload::RunPipeline(p) => {
        let final_bundle = pipeline_test_decode(p.bundle)
        let final_digest = match final_bundle.records[0].content_digest {
          Some(d) => d
          None => @v3.Digest::default()
        }
        (observed.val, final_digest)
      }
      _ => abort("RunPipeline 应返回 RunPipeline payload")
    }
  }
  let (obs_once, final_once) = run_case(
    @abiv1.PipelineDigestMode::PIPELINE_DIGEST_ONCE_AT_END,
  )
  assert_eq(obs_once, stale)
  assert_eq(final_once, expected_c)
  let (obs_skip, final_skip) = run_case(
    @abiv1.PipelineDigestMode::PIPELINE_DIGEST_SKIP_FOR_VIEW,
  )
  assert_eq(obs_skip, stale)
  assert_eq(final_skip, stale)
  let (obs_every, final_every) = run_case(
    @abiv1.PipelineDigestMode::PIPELINE_DIGEST_EVERY_STEP,
  )
  assert_eq(obs_every, expected_b)
  assert_eq(final_every, expected_c)
}

test "RunPipeline empty steps returns original bundle bytes" {
  @dispatch.clear_pipeline_plugins()
  let input = pipeline_test_encode(pipeline_test_bundle("a"))
  let resp = call(
    pipeline_test_request(
      input,
      [],
      @abiv1.PipelineDigestMode::PIPELINE_DIGEST_ONCE_AT_END,
    ),
  )
  assert_eq(resp.status, @abiv1.AbiStatus::ABI_STATUS_OK)
  match resp.payload {
    @abiv1.Response_Payload::RunPipeline(p) => {
      assert_eq(p.bundle, input)
      assert_eq(p.step_reports.length(), 0)
    }
    _ => abort("RunPipeline 应返回 RunPipeline payload")
  }
}

test "RunPipeline component fallback path" {
  @dispatch.clear_pipeline_plugins()
  let seen : Ref[@v3.PluginRequest] = Ref(@v3.PluginRequest::default())
  @dispatch.register_component("pipe.comp.basic", fn(payload, seed, _config) {
    if seed != 0UL {
      abort("组件 seed 应为 0")
    }
    let plugin_req = @v3.PluginRequest::read(@lib.BytesReader::from_bytes(payload)) catch {
      _ => abort("组件应收到 PluginRequest")
    }
    seen.val = plugin_req
    let input = pipeline_test_decode(plugin_req.payload)
    let output = pipeline_test_append(input, "r2", "comp")
    let resp : @v3.PluginResponse = {
      status: @v3.PluginStatus::PLUGIN_STATUS_OK,
      output_bundle: pipeline_test_encode(output),
      report: b"comp-report",
      error: "",
    }
    Some(pipeline_test_encode_response(resp))
  })
  let resp = call(
    pipeline_test_request(
      pipeline_test_encode(pipeline_test_bundle("a")),
      [{ plugin_id: "pipe.comp.basic", method_: "run", config: b"comp-cfg" }],
      @abiv1.PipelineDigestMode::PIPELINE_DIGEST_ONCE_AT_END,
    ),
  )
  assert_eq(resp.status, @abiv1.AbiStatus::ABI_STATUS_OK)
  assert_eq(seen.val.plugin_id, "pipe.comp.basic")
  assert_eq(seen.val.method_, "run")
  assert_eq(seen.val.config, b"comp-cfg")
  assert_eq(seen.val.created_at_ms, 12345UL)
  assert_eq(seen.val.env_entries.length(), 0)
  assert_eq(pipeline_test_decode(seen.val.payload).records.length(), 1)
  match resp.payload {
    @abiv1.Response_Payload::RunPipeline(p) => {
      assert_eq(p.step_reports.length(), 1)
      assert_eq(p.step_reports[0].plugin_id, "pipe.comp.basic")
      assert_eq(p.step_reports[0].method_, "run")
      assert_eq(p.step_reports[0].report, b"comp-report")
      let final_bundle = pipeline_test_decode(p.bundle)
      assert_eq(final_bundle.records.length(), 2)
      assert_eq(final_bundle.records[1].id, "r2")
    }
    _ => abort("RunPipeline 应返回 RunPipeline payload")
  }
}

test "RunPipeline component empty output keeps bundle" {
  @dispatch.clear_pipeline_plugins()
  @dispatch.register_component("pipe.comp.noop", fn(_payload, _seed, _config) {
    let resp : @v3.PluginResponse = {
      status: @v3.PluginStatus::PLUGIN_STATUS_OK,
      output_bundle: b"",
      report: b"noop",
      error: "",
    }
    Some(pipeline_test_encode_response(resp))
  })
  let input = pipeline_test_encode(pipeline_test_bundle("a"))
  let resp = call(
    pipeline_test_request(
      input,
      [{ plugin_id: "pipe.comp.noop", method_: "run", config: b"" }],
      @abiv1.PipelineDigestMode::PIPELINE_DIGEST_ONCE_AT_END,
    ),
  )
  assert_eq(resp.status, @abiv1.AbiStatus::ABI_STATUS_OK)
  match resp.payload {
    @abiv1.Response_Payload::RunPipeline(p) => {
      assert_eq(p.bundle, input)
      assert_eq(p.step_reports.length(), 1)
      assert_eq(p.step_reports[0].report, b"noop")
    }
    _ => abort("RunPipeline 应返回 RunPipeline payload")
  }
}

test "RunPipeline mixed in-memory and component steps" {
  @dispatch.clear_pipeline_plugins()
  let seen_in_comp : Ref[Int] = Ref(-1)
  let seen_in_mem_after : Ref[Int] = Ref(-1)
  @dispatch.register_pipeline_plugin("pipe.mixed.mem1", fn(bundle, _method, _config, _created) {
    Ok((pipeline_test_append(bundle, "r2", "mem1"), b"mem1"))
  })
  @dispatch.register_component("pipe.mixed.comp", fn(payload, _seed, _config) {
    let plugin_req = @v3.PluginRequest::read(@lib.BytesReader::from_bytes(payload)) catch {
      _ => abort("组件应收到 PluginRequest")
    }
    let input = pipeline_test_decode(plugin_req.payload)
    seen_in_comp.val = input.records.length()
    let output = pipeline_test_append(input, "r3", "comp")
    let resp : @v3.PluginResponse = {
      status: @v3.PluginStatus::PLUGIN_STATUS_OK,
      output_bundle: pipeline_test_encode(output),
      report: b"comp",
      error: "",
    }
    Some(pipeline_test_encode_response(resp))
  })
  @dispatch.register_pipeline_plugin("pipe.mixed.mem2", fn(bundle, _method, _config, _created) {
    seen_in_mem_after.val = bundle.records.length()
    Ok((pipeline_test_append(bundle, "r4", "mem2"), b"mem2"))
  })
  let steps : Array[@abiv1.PluginPipelineStep] = [
    { plugin_id: "pipe.mixed.mem1", method_: "m", config: b"" },
    { plugin_id: "pipe.mixed.comp", method_: "c", config: b"" },
    { plugin_id: "pipe.mixed.mem2", method_: "m", config: b"" },
  ]
  let resp = call(
    pipeline_test_request(
      pipeline_test_encode(pipeline_test_bundle("a")),
      steps,
      @abiv1.PipelineDigestMode::PIPELINE_DIGEST_ONCE_AT_END,
    ),
  )
  assert_eq(resp.status, @abiv1.AbiStatus::ABI_STATUS_OK)
  assert_eq(seen_in_comp.val, 2)
  assert_eq(seen_in_mem_after.val, 3)
  match resp.payload {
    @abiv1.Response_Payload::RunPipeline(p) => {
      assert_eq(p.step_reports.length(), 3)
      assert_eq(p.step_reports[0].plugin_id, "pipe.mixed.mem1")
      assert_eq(p.step_reports[0].report, b"mem1")
      assert_eq(p.step_reports[1].plugin_id, "pipe.mixed.comp")
      assert_eq(p.step_reports[1].report, b"comp")
      assert_eq(p.step_reports[2].plugin_id, "pipe.mixed.mem2")
      assert_eq(p.step_reports[2].report, b"mem2")
      let final_bundle = pipeline_test_decode(p.bundle)
      assert_eq(final_bundle.records.length(), 4)
      assert_eq(final_bundle.records[0].content_digest, Some(@digest.semantic_digest(pipeline_test_danmaku("a"))))
      assert_eq(final_bundle.records[2].content_digest, Some(@digest.semantic_digest(pipeline_test_danmaku("comp"))))
    }
    _ => abort("RunPipeline 应返回 RunPipeline payload")
  }
}

test "RunPipeline error propagation" {
  @dispatch.clear_pipeline_plugins()
  let bad_bundle = call(
    pipeline_test_request(
      b"\x0a\x05ab",
      [{ plugin_id: "pipe.err.unknown", method_: "run", config: b"" }],
      @abiv1.PipelineDigestMode::PIPELINE_DIGEST_ONCE_AT_END,
    ),
  )
  assert_eq(bad_bundle.status, @abiv1.AbiStatus::ABI_STATUS_BUNDLE_DECODE_ERROR)

  let unknown = call(
    pipeline_test_request(
      pipeline_test_encode(pipeline_test_bundle("a")),
      [{ plugin_id: "pipe.err.unknown", method_: "run", config: b"" }],
      @abiv1.PipelineDigestMode::PIPELINE_DIGEST_ONCE_AT_END,
    ),
  )
  assert_eq(unknown.status, @abiv1.AbiStatus::ABI_STATUS_UNSUPPORTED_OP)
  assert_eq(unknown.error.unwrap(), "unknown plugin: pipe.err.unknown")

  @dispatch.register_pipeline_plugin("pipe.err.mem", fn(_bundle, _method, _config, _created) {
    Err("mem-boom")
  })
  let mem_failed = call(
    pipeline_test_request(
      pipeline_test_encode(pipeline_test_bundle("a")),
      [{ plugin_id: "pipe.err.mem", method_: "run", config: b"" }],
      @abiv1.PipelineDigestMode::PIPELINE_DIGEST_ONCE_AT_END,
    ),
  )
  assert_eq(mem_failed.status, @abiv1.AbiStatus::ABI_STATUS_INTERNAL_ERROR)
  assert_eq(mem_failed.error.unwrap(), "mem-boom")

  @dispatch.register_component("pipe.err.comp", fn(_payload, _seed, _config) {
    let resp : @v3.PluginResponse = {
      status: @v3.PluginStatus::PLUGIN_STATUS_INTERNAL,
      output_bundle: b"",
      report: b"",
      error: "comp-boom",
    }
    Some(pipeline_test_encode_response(resp))
  })
  let comp_failed = call(
    pipeline_test_request(
      pipeline_test_encode(pipeline_test_bundle("a")),
      [{ plugin_id: "pipe.err.comp", method_: "run", config: b"" }],
      @abiv1.PipelineDigestMode::PIPELINE_DIGEST_ONCE_AT_END,
    ),
  )
  assert_eq(comp_failed.status, @abiv1.AbiStatus::ABI_STATUS_INTERNAL_ERROR)
  assert_eq(comp_failed.error.unwrap(), "comp-boom")

  @dispatch.register_component("pipe.err.badresp", fn(_payload, _seed, _config) {
    Some(b"\x0a\x05ab")
  })
  let bad_response = call(
    pipeline_test_request(
      pipeline_test_encode(pipeline_test_bundle("a")),
      [{ plugin_id: "pipe.err.badresp", method_: "run", config: b"" }],
      @abiv1.PipelineDigestMode::PIPELINE_DIGEST_ONCE_AT_END,
    ),
  )
  assert_eq(bad_response.status, @abiv1.AbiStatus::ABI_STATUS_INTERNAL_ERROR)

  @dispatch.register_component("pipe.err.badout", fn(_payload, _seed, _config) {
    let resp : @v3.PluginResponse = {
      status: @v3.PluginStatus::PLUGIN_STATUS_OK,
      output_bundle: b"\x0a\x05ab",
      report: b"",
      error: "",
    }
    Some(pipeline_test_encode_response(resp))
  })
  let bad_output = call(
    pipeline_test_request(
      pipeline_test_encode(pipeline_test_bundle("a")),
      [{ plugin_id: "pipe.err.badout", method_: "run", config: b"" }],
      @abiv1.PipelineDigestMode::PIPELINE_DIGEST_ONCE_AT_END,
    ),
  )
  assert_eq(bad_output.status, @abiv1.AbiStatus::ABI_STATUS_BUNDLE_DECODE_ERROR)
}
