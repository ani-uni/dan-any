// FRAMES 流式导入：StreamOpen / Push / Finish / Pull / Close / SetStore。
// Uses @stream.StreamSession. Whole 导入在 import_handlers.mbt。

///| 流式会话表与当前会话 handle（SetStore 无 handle 字段，作用于最近打开的会话）。
let stream_sessions : Ref[Map[UInt, @stream.StreamSession]] = Ref(Map([]))
let stream_next_handle : Ref[UInt] = Ref(1U)
let stream_current : Ref[UInt] = Ref(0U)

///| 每个会话的流式处理器（可选插件）。
priv struct ProcessorSpec {
  plugin_id : String
  method_name : String
  config : Bytes
  created_at_ms : UInt64
  env_entries : Array[@v3.PluginEnvEntry]
  seq : Ref[Int]
}

let stream_processors : Ref[Map[UInt, ProcessorSpec]] = Ref(Map([]))

///| StreamImportConfig → @stream.StreamConfig。codec 已是 @parserproto.Codec?。
fn to_stream_config(cfg : @abiv1.StreamImportConfig) -> @stream.StreamConfig {
  let base = @stream.StreamConfig::default(cfg.adapter_id)
  {
    ..base,
    source_hint_filename: cfg.source_filename,
    codec_hint: cfg.codec,
    job_index: cfg.job_index.reinterpret_as_int(),
    total_bytes: cfg.total_bytes.reinterpret_as_int64(),
    chunk_size: cfg.chunk_size.reinterpret_as_int(),
    seen_strict: cfg.seen_strict,
    seen_content: cfg.seen_content,
    disable_record_stream: cfg.disable_record_stream,
    disable_stream_dedupe: cfg.disable_stream_dedupe,
  }
}

fn processor_spec_of(
  cfg : @abiv1.StreamImportConfig,
  env_entries : Array[@abiv1.EnvEntry],
) -> ProcessorSpec? {
  if cfg.processor_plugin_id.length() == 0 {
    return None
  }
  let env : Array[@v3.PluginEnvEntry] = []
  for e in env_entries {
    env.push({ key: e.key, value: e.value, })
  }
  Some({
    plugin_id: cfg.processor_plugin_id,
    method_name: if cfg.processor_method.length() > 0 {
      cfg.processor_method
    } else {
      "run"
    },
    config: cfg.processor_config,
    created_at_ms: match cfg.created_at_ms {
      Some(v) => v
      None => 0UL
    },
    env_entries: env,
    seq: Ref(0),
  })
}

fn encode_plugin_request(req : @v3.PluginRequest) -> Bytes? {
  let r : Result[Bytes, Error] = try {
    let buf : Buffer = Buffer()
    req.write(buf)
    Ok(buf.to_bytes())
  } catch {
    e => Err(e)
  }
  match r {
    Ok(b) => Some(b)
    Err(_) => None
  }
}

fn decode_plugin_response(bytes : Bytes) -> @v3.PluginResponse? {
  let r : Result[@v3.PluginResponse, Error] = try {
    Ok(@v3.PluginResponse::read(@lib.BytesReader::from_bytes(bytes)))
  } catch {
    e => Err(e)
  }
  match r {
    Ok(v) => Some(v)
    Err(_) => None
  }
}

///| 对本次 PUSH/FINISH 新产生的帧运行处理器，用插件输出替换这些帧；
///| 失败时恢复原始帧并返回错误（不静默丢记录）。
fn run_processor(
  session : @stream.StreamSession,
  marker : Int,
  spec : ProcessorSpec,
) -> Result[Unit, String] {
  let frames = session.take_output_since(marker)
  if frames.length() == 0 {
    return Ok(())
  }
  let restore = fn() { session.append_frames(frames) }
  let records = @stream.decode_frames(frames)
  let bundle : @v3.DanmakuBundle = {
    ..@v3.DanmakuBundle::default(),
    records,
  }
  let buf : Buffer = Buffer()
  bundle.write(buf) catch {
    _ => {
      restore()
      return Err("processor: bundle encode failed")
    }
  }
  let seq = spec.seq.val
  spec.seq.val = seq + 1
  let req : @v3.PluginRequest = {
    plugin_id: spec.plugin_id,
    method_: spec.method_name,
    payload: buf.to_bytes(),
    config: spec.config,
    created_at_ms: spec.created_at_ms + seq.to_uint64(),
    env_entries: spec.env_entries,
  }
  let req_bytes = match encode_plugin_request(req) {
    Some(b) => b
    None => {
      restore()
      return Err("processor: request encode failed")
    }
  }
  let resp_bytes = match call_component(spec.plugin_id, req_bytes, 0UL) {
    Some(b) => b
    None => {
      restore()
      return Err("processor: plugin not registered: \{spec.plugin_id}")
    }
  }
  let resp = match decode_plugin_response(resp_bytes) {
    Some(r) => r
    None => {
      restore()
      return Err("processor: response decode failed")
    }
  }
  if resp.status != @v3.PLUGIN_STATUS_OK {
    restore()
    return Err("processor failed: \{resp.error}")
  }
  let out_bundle : @v3.DanmakuBundle = @v3.DanmakuBundle::read(
    @lib.BytesReader::from_bytes(resp.output_bundle),
  ) catch {
    _ => {
      restore()
      return Err("processor: output_bundle decode failed")
    }
  }
  session.append_frames(@stream.encode_record_frames(out_bundle.records))
  session.adjust_record_count(out_bundle.records.length() - records.length())
  Ok(())
}

fn stream_session_of(handle : UInt) -> @stream.StreamSession? {
  stream_sessions.val.get(handle)
}

///| StreamOpen：新建 FRAMES 会话；返回 SessionOpen(handle)。
pub fn handle_stream_open(
  cfg : @abiv1.StreamImportConfig,
  env_entries : Array[@abiv1.EnvEntry],
) -> @abiv1.Response {
  let handle = stream_next_handle.val
  stream_next_handle.val = handle + 1U
  stream_current.val = handle
  let seed = cfg.import_seed.reinterpret_as_int64()
  let registry = registry_for_seed(cfg.import_seed)
  let idp = @identity.DeterministicRecordIdProvider::new(seed)
  let session = @stream.StreamSession::new_with_context(
    to_stream_config(cfg),
    registry,
    idp,
  )
  stream_sessions.val[handle] = session
  record_stream_seed(handle, cfg.import_seed)
  match processor_spec_of(cfg, env_entries) {
    Some(spec) => stream_processors.val[handle] = spec
    None => ()
  }
  ok_response(
    @abiv1.Response_Payload::SessionOpen({ handle, }),
  )
}

///| StreamPush：喂一块输入并运行处理器；返回 SessionPush(进度)。
pub fn handle_stream_push(req : @abiv1.StreamPushRequest) -> @abiv1.Response {
  let session = match stream_session_of(req.handle) {
    Some(s) => s
    None => return error_response(
      @abiv1.AbiStatus::ABI_STATUS_INTERNAL_ERROR,
      "未知 stream handle",
    )
  }
  match session.peek_error() {
    Some(e) => return error_response(@abiv1.AbiStatus::ABI_STATUS_INTERNAL_ERROR, e)
    None => ()
  }
  let marker = session.output_chunk_count()
  session.push(req.chunk)
  match stream_processors.val.get(req.handle) {
    Some(spec) => match run_processor(session, marker, spec) {
      Ok(_) => ()
      Err(e) => {
        session.set_error(e)
        return error_response(@abiv1.AbiStatus::ABI_STATUS_INTERNAL_ERROR, e)
      }
    }
    None => ()
  }
  let (read, total) = session.progress()
  ok_response(
    @abiv1.Response_Payload::SessionPush({
      progress_read: read.reinterpret_as_uint64(),
      progress_total: total.reinterpret_as_uint64(),
    })
  )
}

///| StreamFinish：结束输入、解析、去重、处理器；返回 SessionFinish。
pub fn handle_stream_finish(req : @abiv1.StreamFinishRequest) -> @abiv1.Response {
  let session = match stream_session_of(req.handle) {
    Some(s) => s
    None => return error_response(
      @abiv1.AbiStatus::ABI_STATUS_INTERNAL_ERROR,
      "未知 stream handle",
    )
  }
  let seed = match cfg_seed_of(req.handle) {
    Some(v) => v
    None => 0UL
  }
  let registry = registry_for_seed(seed)
  let idp = @identity.DeterministicRecordIdProvider::new(seed.reinterpret_as_int64())
  let marker = session.output_chunk_count()
  session.finish(registry, idp)
  match session.take_error() {
    Some(e) => return error_response(@abiv1.AbiStatus::ABI_STATUS_CONVERT_ERROR, e)
    None => ()
  }
  match stream_processors.val.get(req.handle) {
    Some(spec) => match run_processor(session, marker, spec) {
      Ok(_) => ()
      Err(e) => {
        session.set_error(e)
        return error_response(@abiv1.AbiStatus::ABI_STATUS_CONVERT_ERROR, e)
      }
    }
    None => ()
  }
  ok_response(
    @abiv1.Response_Payload::SessionFinish({
      record_count: session.record_count().reinterpret_as_uint(),
      done: true,
      output_length: 0U,
    }),
  )
}

///| 每个会话的 import_seed（finish 时构造 registry 用）。
let stream_seeds : Ref[Map[UInt, UInt64]] = Ref(Map([]))

fn cfg_seed_of(handle : UInt) -> UInt64? {
  stream_seeds.val.get(handle)
}

///| StreamPull：拉一块帧字节。
pub fn handle_stream_pull(req : @abiv1.StreamPullRequest) -> @abiv1.Response {
  let session = match stream_session_of(req.handle) {
    Some(s) => s
    None => return error_response(
      @abiv1.AbiStatus::ABI_STATUS_INTERNAL_ERROR,
      "未知 stream handle",
    )
  }
  let bytes = session.pull(req.max_bytes.reinterpret_as_int())
  ok_response(
    @abiv1.Response_Payload::SessionPull({ output: bytes, }),
  )
}

///| StreamClose：释放会话与处理器。
pub fn handle_stream_close(req : @abiv1.StreamCloseRequest) -> @abiv1.Response {
  @stream.unregister_host_byte_store(req.handle)
  stream_sessions.val.remove(req.handle)
  stream_processors.val.remove(req.handle)
  stream_seeds.val.remove(req.handle)
  ok_response(@abiv1.Response_Payload::NotSet)
}

///| StreamSetStore：为最近打开的流会话注册宿主字节存储（SQLite 有界路径）。
pub fn handle_stream_set_store(
  req : @abiv1.StreamSetStoreRequest,
) -> @abiv1.Response {
  let handle = stream_current.val
  if stream_session_of(handle) is None {
    return error_response(
      @abiv1.AbiStatus::ABI_STATUS_INTERNAL_ERROR,
      "没有可设置 store 的流会话",
    )
  }
  let cid = req.store_component_id
  let store = @stream.HostByteStore::new(
    () => {
      match call_component(cid, @stream.encode_store_length_request(), 0UL) {
        Some(b) if b.length() == 8 => decode_be_u64(b, 0).reinterpret_as_int64()
        _ => 0L
      }
    },
    (offset, count) => {
      match call_component(
        cid,
        @stream.encode_store_read_request(offset, count),
        0UL,
      ) {
        Some(b) => b
        None => Bytes::make(0, b'\x00')
      }
    },
  )
  @stream.register_host_byte_store(handle, store)
  @stream.set_current_stream_handle(handle)
  ok_response(@abiv1.Response_Payload::NotSet)
}

fn decode_be_u64(b : Bytes, at : Int) -> UInt64 {
  let mut v = 0UL
  for i in 0..<8 {
    v = (v << 8) | b[at + i].to_uint64()
  }
  v
}

///| 打开时记录 seed（供 finish 构造 registry）。由 dispatch 在 StreamOpen 分支调用。
pub fn record_stream_seed(handle : UInt, seed : UInt64) -> Unit {
  stream_seeds.val[handle] = seed
}
