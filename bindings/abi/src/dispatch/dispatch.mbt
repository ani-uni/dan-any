// ABI v1 请求分发：Request 二进制 → Response 二进制。
// 传输层不抛异常：解码失败返回结构化 Response。

///| ABI 版本（与 dan_any.abi.v1 协议一致）。
pub const ABI_VERSION : Int32 = 1

///| 编码 Response（按需附带进度快照）。
fn encode_response(resp : @abiv1.Response, want_progress : Bool) -> Bytes {
  let resp = if want_progress && resp.progress_state is None {
    { ..resp, progress_state: Some(@progress.snapshot()), }
  } else {
    resp
  }
  let r : Result[Bytes, Error] = try {
    let buf : Buffer = Buffer()
    resp.write(buf)
    Ok(buf.to_bytes())
  } catch {
    e => Err(e)
  }
  match r {
    Ok(b) => b
    Err(_) => Bytes::make(0, b'\x00')
  }
}

///| 编码 Request 解码失败响应。
pub fn request_decode_error_response() -> Bytes {
  encode_response(
    error_response(
      @abiv1.AbiStatus::ABI_STATUS_REQUEST_DECODE_ERROR,
      "request decode failed",
    ),
    false,
  )
}

///| 处理已解码的 Request，避免外层路由重复反序列化。
pub fn handle_request_decoded(req : @abiv1.Request) -> Bytes {
  encode_response(process(req), req.want_progress)
}

///| 顶层入口：按 Request.payload 分发到各领域处理器。
pub fn handle_request(request_bytes : Bytes) -> Bytes {
  let decoded : Result[@abiv1.Request, Error] = try {
    Ok(@abiv1.Request::read(@lib.BytesReader::from_bytes(request_bytes)))
  } catch {
    e => Err(e)
  }
  match decoded {
    Ok(req) => handle_request_decoded(req)
    Err(_) => request_decode_error_response()
  }
}

fn process(req : @abiv1.Request) -> @abiv1.Response {
  match req.payload {
    @abiv1.Request_Payload::Echo(r) => handle_echo(r)
    @abiv1.Request_Payload::Validate(r) => handle_validate(r)
    @abiv1.Request_Payload::MergeBundles(r) => handle_merge_bundles(r)
    @abiv1.Request_Payload::BatchSummary(r) => handle_batch_summary(r)
    @abiv1.Request_Payload::BatchProject(r) => handle_batch_project(r)
    @abiv1.Request_Payload::SplitBatch(r) => handle_split_batch(r)
    @abiv1.Request_Payload::ComponentCall(r) => {
      match call_component(r.component_id, r.payload, r.import_seed, config=r.config) {
        Some(b) => ok_bytes(b)
        None => error_response(
          @abiv1.AbiStatus::ABI_STATUS_UNSUPPORTED_OP,
          "unknown component: \{r.component_id}",
        )
      }
    }
    @abiv1.Request_Payload::ImportOpen(r) =>
      match r.config {
        Some(cfg) => handle_import_open(cfg)
        None => error_response(
          @abiv1.AbiStatus::ABI_STATUS_INTERNAL_ERROR,
          "ImportOpen 需要 config",
        )
      }
    @abiv1.Request_Payload::ImportPush(r) => handle_import_push(r)
    @abiv1.Request_Payload::ImportFinish(r) => handle_import_finish(r)
    @abiv1.Request_Payload::ImportPull(r) => handle_import_pull(r)
    @abiv1.Request_Payload::ImportClose(r) => handle_import_close(r)
    @abiv1.Request_Payload::StreamOpen(r) =>
      match r.config {
        Some(cfg) => handle_stream_open(cfg, env_entries_of(req))
        None => error_response(
          @abiv1.AbiStatus::ABI_STATUS_INTERNAL_ERROR,
          "StreamOpen 需要 config",
        )
      }
    @abiv1.Request_Payload::StreamPush(r) => handle_stream_push(r)
    @abiv1.Request_Payload::StreamFinish(r) => handle_stream_finish(r)
    @abiv1.Request_Payload::StreamPull(r) => handle_stream_pull(r)
    @abiv1.Request_Payload::StreamClose(r) => handle_stream_close(r)
    @abiv1.Request_Payload::StreamSetStore(r) => handle_stream_set_store(r)
    @abiv1.Request_Payload::JobStart(r) => handle_job_start(r)
    @abiv1.Request_Payload::JobStep(r) => handle_job_step(r)
    @abiv1.Request_Payload::JobAbort(r) => handle_job_abort(r)
    @abiv1.Request_Payload::EnvSet(r) => {
      for e in r.entries {
        @hostenv.set_env(e.key, e.value)
      }
      ok_response(@abiv1.Response_Payload::NotSet)
    }
    @abiv1.Request_Payload::ProgressRegister(r) => {
      @progress.register_progress_sink(r.listener_name, (processed, total) => {
        for id in [r.component_id] {
          let buf : Buffer = Buffer()
          for v in [processed, total] {
            let x = v.reinterpret_as_uint()
            buf.write_byte(((x >> 24) & 0xFFU).reinterpret_as_int().to_byte())
            buf.write_byte(((x >> 16) & 0xFFU).reinterpret_as_int().to_byte())
            buf.write_byte(((x >> 8) & 0xFFU).reinterpret_as_int().to_byte())
            buf.write_byte((x & 0xFFU).reinterpret_as_int().to_byte())
          }
          ignore(call_component(id, buf.to_bytes(), 0UL))
        }
      })
      ok_response(@abiv1.Response_Payload::NotSet)
    }
    @abiv1.Request_Payload::ProgressQuery(_) => {
      { ..@abiv1.Response::default(), status: @abiv1.AbiStatus::ABI_STATUS_OK, progress_state: Some(@progress.snapshot()), }
    }
    @abiv1.Request_Payload::NormalizeInput(r) => handle_normalize_input(r)
    @abiv1.Request_Payload::RunPipeline(r) => handle_run_pipeline(r)
    @abiv1.Request_Payload::NotSet => error_response(
      @abiv1.AbiStatus::ABI_STATUS_UNSUPPORTED_OP,
      "unsupported op",
    )
  }
}

///| NormalizeInput：解压 + 可选文本编码归一化。
fn handle_normalize_input(
  req : @abiv1.NormalizeInputRequest,
) -> @abiv1.Response {
  let codec = @parser.resolve_codec_from_hint_and_bytes(
    req.data,
    req.codec_hint,
    req.filename,
  )
  let decompressed = match @parser.decompress(req.data, codec) {
    Ok(b) => b
    Err(msg) =>
      return error_response(@abiv1.AbiStatus::ABI_STATUS_CONVERT_ERROR, msg)
  }
  let (norm, enc, raw_data) = if req.decode_text_encoding {
    let (decoded, detected) = @parser.normalize_text_encoding(decompressed)
    let raw = if detected != "" && detected != "utf-8" && detected != "binary" {
      decompressed
    } else {
      Bytes::make(0, b'\x00')
    }
    (decoded, detected, raw)
  } else {
    (decompressed, "", Bytes::make(0, b'\x00'))
  }
  ok_response(
    @abiv1.Response_Payload::NormalizeInput({
      data: norm,
      codec,
      original_size: req.data.length().to_uint64(),
      normalized_size: norm.length().to_uint64(),
      detected_encoding: enc,
      raw_data,
    }),
  )
}

///| EnvSet 条目目前只在 EnvSet 请求里传输；StreamOpen/JobStart 无独立 env 字段，
///| 这里读取进程 env 快照传给处理器插件。
fn env_entries_of(_req : @abiv1.Request) -> Array[@v3.EnvEntry] {
  []
}
