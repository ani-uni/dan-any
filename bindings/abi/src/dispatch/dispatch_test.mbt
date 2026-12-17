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
  })))
  assert_eq(resp.status, @abiv1.AbiStatus::ABI_STATUS_UNSUPPORTED_OP)
}

test "ComponentCall registered" {
  @dispatch.register_component("echo", fn(payload, _seed) { Some(payload) })
  let resp = call(req(@abiv1.Request_Payload::ComponentCall({
    component_id: "echo",
    payload: b"abc",
    import_seed: 0UL,
  })))
  assert_eq(resp.status, @abiv1.AbiStatus::ABI_STATUS_OK)
  match resp.payload {
    @abiv1.Response_Payload::Bytes(p) => assert_eq(p.data, b"abc")
    _ => abort("应返回 Bytes payload")
  }
}

test "WholeImport lifecycle with registered component" {
  @dispatch.register_component("empty.import", fn(_payload, _seed) {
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
    }),
  })))
  assert_eq(resp.status, @abiv1.AbiStatus::ABI_STATUS_UNSUPPORTED_OP)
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
