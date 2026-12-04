// ABI v1 请求分发。
// JS 与 WASM 绑定共用：输入 Request 二进制，输出 Response 二进制。
// 传输层不抛异常：解码失败返回结构化 Response（status < 0）。

const STATUS_OK : Int32 = 0
const STATUS_VALIDATION_ISSUES : Int32 = 1
const STATUS_REQUEST_DECODE : Int32 = -1
const STATUS_BATCH_DECODE : Int32 = -2
const STATUS_UNSUPPORTED_OP : Int32 = -3
const STATUS_INTERNAL : Int32 = -4
const STATUS_CONVERT_ERROR : Int32 = -5

///| ABI 版本
pub const ABI_VERSION : Int32 = 1

///|
fn encode_batch(b : @v3.ImportBatch) -> Bytes? {
  let r : Result[Bytes, Error] = try Ok(encode_batch_raise(b)) catch {
    e => Err(e)
  }
  match r {
    Ok(v) => Some(v)
    Err(_) => None
  }
}

///|
fn encode_batch_raise(b : @v3.ImportBatch) -> Bytes raise {
  let buf : @buffer.Buffer = Buffer()
  b.write(buf)
  buf.to_bytes()
}

///|
fn decode_batch(bytes : Bytes) -> Result[@v3.ImportBatch, Unit] {
  let r : Result[@v3.ImportBatch, Error] = try Ok(
    @v3.ImportBatch::read(@lib.BytesReader::from_bytes(bytes)),
  ) catch {
    e => Err(e)
  }
  match r {
    Ok(b) => Ok(b)
    Err(_) => Err(())
  }
}

///|
fn error_response(status : Int32, message : String) -> @abiv1.Response {
  {
    ..@abiv1.Response::default(),
    status,
    error: Some(message),
  }
}

fn decode_be_u64(b : Bytes, at : Int) -> UInt64 {
  let mut v = 0UL
  for i in 0..<8 {
    v = (v << 8) | b[at + i].to_uint64()
  }
  v
}

///| 组件调用器：由宿主注入的 map（id -> (Bytes) -> Bytes?）
let component_registry : Ref[Map[String, (Bytes) -> Bytes?]] = Ref(Map([]))

///| 注册组件调用器（宿主 JS/WASM loader 初始化时调用）
pub fn register_component(id : String, handler : (Bytes) -> Bytes?) -> Unit {
  component_registry.val[id] = handler
}

///| 流式会话表（模块级；每次 handle_request 独立调用也能跨请求保持状态）。
let stream_sessions : Ref[Map[UInt, @stream.StreamSession]] = Ref(Map([]))
let stream_next_handle : Ref[UInt] = Ref(1U)

///| 流式处理器（可选）：按会话 handle 保存插件调用参数。
priv struct ProcessorSpec {
  plugin_id : String
  method_name : String
  config : Bytes
  created_at_ms : UInt64
  /// 每次处理器调用的单调序号，保证各批合并记录的确定性 ID 不复用。
  seq : Ref[Int]
}

let stream_processors : Ref[Map[UInt, ProcessorSpec]] = Ref(Map([]))

///| detaolu 插件 id（非严格模式的跨批去重作用域由插件配置决定）。
const DETEOLU_PLUGIN_ID : String = "dan_any.plugin.detaolu"

///| 从处理器配置解出 detaolu 的 non_strict；其它插件/解码失败一律 false。
fn detaolu_non_strict(c : @abiv1.StreamConfig) -> Bool {
  if c.processor_plugin_id != DETEOLU_PLUGIN_ID || c.processor_config.length() == 0 {
    return false
  }
  let cfg = try @v3.DetaoluConfig::read(@lib.BytesReader::from_bytes(c.processor_config)) catch {
    _ => return false
  }
  cfg.non_strict
}

///| 把生成的 StreamConfig（abi proto）转成 core 的 StreamConfig。
fn to_stream_config(c : @abiv1.StreamConfig) -> @stream.StreamConfig {
  let cfg = @stream.StreamConfig::default(c.adapter_id)
  {
    ..cfg,
    source_hint_filename: c.source_filename,
    codec_hint: match c.codec {
      Some(v) => Some(codec_from_number(v.reinterpret_as_int()))
      None => None
    },
    chunk_size: c.chunk_size.reinterpret_as_int(),
    seen_strict: c.seen_strict,
    seen_content: c.seen_content,
    job_index: c.job_index.reinterpret_as_int(),
    disable_record_stream: c.disable_record_stream,
    disable_stream_dedupe: c.disable_stream_dedupe,
    total_bytes: c.total_bytes.reinterpret_as_int64(),
  }
}

fn codec_from_number(v : Int) -> @parserproto.Codec {
  match v {
    0 => @parserproto.CODEC_UNKNOWN
    1 => @parserproto.CODEC_NONE
    2 => @parserproto.CODEC_GZIP
    3 => @parserproto.CODEC_ZLIB
    4 => @parserproto.CODEC_DEFLATE
    5 => @parserproto.CODEC_BROTLI
    _ => @parserproto.CODEC_UNKNOWN
  }
}

///|
fn component_call(id : String, payload : Bytes) -> Bytes? {
  match component_registry.val.get(id) {
    Some(handler) => handler(payload)
    None => None
  }
}

///|
fn encode_plugin_request_raise(r : @v3.PluginRequest) -> Bytes raise {
  let buf : @buffer.Buffer = Buffer()
  r.write(buf)
  buf.to_bytes()
}

///|
fn encode_plugin_request(r : @v3.PluginRequest) -> Bytes? {
  let result : Result[Bytes, Error] = try Ok(encode_plugin_request_raise(r)) catch {
    e => Err(e)
  }
  match result {
    Ok(v) => Some(v)
    Err(_) => None
  }
}

///|
fn decode_plugin_response(bytes : Bytes) -> Result[@v3.PluginResponse, Unit] {
  let result : Result[@v3.PluginResponse, Error] = try Ok(
    @v3.PluginResponse::read(@lib.BytesReader::from_bytes(bytes)),
  ) catch {
    e => Err(e)
  }
  match result {
    Ok(v) => Ok(v)
    Err(_) => Err(())
  }
}

///| 对本次 PUSH/FINISH 新产生的记录帧运行处理器插件，用插件输出替换这些帧。
/// 失败时恢复原始帧并返回错误（不静默丢记录）。
fn run_processor_on_new_frames(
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
  let batch : @v3.ImportBatch = { ..@v3.ImportBatch::default(), records }
  let batch_bytes = match encode_batch(batch) {
    Some(v) => v
    None => {
      restore()
      return Err("processor: batch encode failed")
    }
  }
  // 每次 PUSH 的处理种子取会话内单调序号，避免各批合并记录的确定性 ID 碰撞；
  // 不用 record_count（它会被处理器输出条数调整，可能重复或回退）。
  let seq = spec.seq.val
  spec.seq.val = seq + 1
  let seed_ms = spec.created_at_ms + seq.to_uint64()
  let req : @v3.PluginRequest = {
    ..@v3.PluginRequest::default(),
    plugin_id: spec.plugin_id,
    method_: spec.method_name,
    batch: batch_bytes,
    config: spec.config,
    created_at_ms: seed_ms,
  }
  let req_bytes = match encode_plugin_request(req) {
    Some(v) => v
    None => {
      restore()
      return Err("processor: request encode failed")
    }
  }
  let resp_bytes = match component_call(spec.plugin_id, req_bytes) {
    Some(v) => v
    None => {
      restore()
      return Err("processor: plugin not registered: \{spec.plugin_id}")
    }
  }
  let resp = match decode_plugin_response(resp_bytes) {
    Ok(v) => v
    Err(_) => {
      restore()
      return Err("processor: response decode failed")
    }
  }
  if resp.status != 0 {
    restore()
    return Err("processor failed: \{resp.error}")
  }
  let out_batch = match decode_batch(resp.batch) {
    Ok(v) => v
    Err(_) => {
      restore()
      return Err("processor: output batch decode failed")
    }
  }
  session.append_frames(@stream.encode_record_frames(out_batch.records))
  session.adjust_record_count(out_batch.records.length() - records.length())
  Ok(())
}

///|
fn write_u32_be(buf : @buffer.Buffer, v : Int) -> Unit {
  let x = v.reinterpret_as_uint()
  buf.write_byte(((x >> 24) & 0xFF).reinterpret_as_int().to_byte())
  buf.write_byte(((x >> 16) & 0xFF).reinterpret_as_int().to_byte())
  buf.write_byte(((x >> 8) & 0xFF).reinterpret_as_int().to_byte())
  buf.write_byte((x & 0xFF).reinterpret_as_int().to_byte())
}

///| 组件协议：调用器 payload = adapter_id 长度前缀 + UTF-8 + input_bytes（简单布局）
fn encode_component_request(input : Bytes, adapter_id : String, options : @parserproto.DetectOptions?) -> Bytes {
  ignore(options)
  let buf : @buffer.Buffer = Buffer()
  let id_bytes = @utf8.encode(adapter_id)
  write_u32_be(buf, id_bytes.length())
  buf.write_bytesview(id_bytes)
  buf.write_bytesview(input)
  buf.to_bytes()
}


///| parse_for 错误归一（Result[String]）

///| import_parsed 错误归一

///| 组件调用器适配为 (component_id, input) -> result，供组件桥接 Registry 使用
fn component_caller(id : String, input : Bytes) -> Bytes? {
  component_call(id, encode_component_request(input, id, None))
}


///| 从 Request.adapter_registrations 构造组件桥接 Registry
fn registry_for_request(req : @abiv1.Request) -> @adapter_api.Registry {
  registry_from_registrations(req.adapter_registrations, component_caller)
}

///|
fn convert_response_error(message : String) -> @abiv1.Response {
  error_response(STATUS_CONVERT_ERROR, message)
}

///| 处理一个已解码请求（可能 raise：batch 解码在调用处捕获）
fn process_request(req : @abiv1.Request) -> @abiv1.Response {
  let batch = match decode_batch(req.batch) {
    Ok(b) => b
    Err(_) => return error_response(STATUS_BATCH_DECODE, "batch decode failed")
  }
  match req.op {
    @abiv1.OP_ECHO =>
      match encode_batch(batch) {
        Some(bytes) => {
          ..@abiv1.Response::default(),
          status: STATUS_OK,
          batch: Some(bytes),
        }
        None => error_response(STATUS_INTERNAL, "batch encode failed")
      }
    @abiv1.OP_VALIDATE => {
      let errors = []
      for r in batch.records {
        for issue in @validation.validate_record(r) {
          errors.push(
            "\{r.id}: \{issue.code}@\{issue.path}: \{issue.message}",
          )
        }
      }
      {
        ..@abiv1.Response::default(),
        status: if errors.length() > 0 {
          STATUS_VALIDATION_ISSUES
        } else {
          STATUS_OK
        },
        batch: None,
        errors,
        error: None,
        detect: None,
        component_result: None,
          convert_result: None,
          exported_bytes: None,
      }
    }
    @abiv1.OP_COMPONENT_CALL => {
      let component_id = match req.component_id {
        Some(id) => id
        None => return error_response(STATUS_INTERNAL, "OP_COMPONENT_CALL 需要 component_id")
      }
      match component_call(component_id, req.component_payload) {
        Some(result) => {
          ..@abiv1.Response::default(),
          status: STATUS_OK,
          component_result: Some(result),
        }
        None => error_response(STATUS_UNSUPPORTED_OP, "unknown component: \{component_id}")
      }
    }
    @abiv1.OP_STREAM_OPEN => {
      let cfg = match req.stream_config {
        Some(c) => to_stream_config(c)
        None => return error_response(STATUS_INTERNAL, "OP_STREAM_OPEN 需要 stream_config")
      }
      // 可选处理器：仅在显式配置时启用；detaolu 非严格模式额外关闭跨批严格去重。
      let proc = match req.stream_config {
        Some(c) if c.processor_plugin_id.length() > 0 =>
          Some({
            plugin_id: c.processor_plugin_id,
            method_name: if c.processor_method.length() > 0 { c.processor_method } else { "run" },
            config: c.processor_config,
            created_at_ms: match req.created_at_ms {
              Some(v) => v
              None => 0UL
            },
            seq: Ref(0),
          })
        _ => None
      }
      let non_strict_proc = match req.stream_config {
        Some(c) => detaolu_non_strict(c)
        None => false
      }
      let cfg = if non_strict_proc {
        { ..cfg, disable_stream_dedupe: true }
      } else {
        cfg
      }
      let handle = stream_next_handle.val
      stream_next_handle.val = handle + 1U
      // OPEN 时用请求携带的注册信息构造 registry/idp，注入会话，
      // 让 push 阶段即可走逐条流式路径（四目标统一）。
      let open_registry = if req.adapter_registrations.length() > 0 {
        registry_for_request(req)
      } else {
        let auto : Array[@abiv1.AdapterRegistration] = []
        for id, _ in component_registry.val {
          auto.push({
            ..@abiv1.AdapterRegistration::default(),
            id,
            component_id: id,
            can_import: true,
            can_detect: true,
            detect_component_id: id,
          })
        }
        registry_from_registrations(auto, component_caller)
      }
      let open_ts = match req.created_at_ms {
        Some(v) => v.reinterpret_as_int64()
        None => 0L
      }
      let open_idp = @identity.DeterministicRecordIdProvider::new(open_ts)
      let session = @stream.StreamSession::new_with_context(cfg, open_registry, open_idp)
      session.handle = handle
      stream_sessions.val[handle] = session
      match proc {
        Some(spec) => stream_processors.val[handle] = spec
        None => ()
      }
      {
        ..@abiv1.Response::default(),
        status: STATUS_OK,
        stream_handle: Some(handle),
      }
    }
    @abiv1.OP_STREAM_PUSH => {
      let session = match stream_sessions.val.get(req.stream_handle) {
        Some(s) => s
        None => return error_response(STATUS_INTERNAL, "未知 stream_handle")
      }
      // 会话已因处理器/解析错误中毒：push 内部会直接返回，不能谎报 STATUS_OK。
      match session.peek_error() {
        Some(e) => return error_response(STATUS_INTERNAL, e)
        None => ()
      }
      let marker = session.output_chunk_count()
      session.push(req.stream_chunk)
      match stream_processors.val.get(req.stream_handle) {
        Some(spec) => match run_processor_on_new_frames(session, marker, spec) {
          Ok(_) => ()
          Err(e) => {
            session.set_error(e)
            return error_response(STATUS_INTERNAL, e)
          }
        }
        None => ()
      }
      let (read, total) = session.progress()
      {
        ..@abiv1.Response::default(),
        status: STATUS_OK,
        progress_read: Some(read.reinterpret_as_uint64()),
        progress_total: Some(total.reinterpret_as_uint64()),
      }
    }
    @abiv1.OP_STREAM_FINISH => {
      let session = match stream_sessions.val.get(req.stream_handle) {
        Some(s) => s
        None => return error_response(STATUS_INTERNAL, "未知 stream_handle")
      }
      let registry = if req.adapter_registrations.length() == 0 {
        // 无显式注册时，用全局组件表构造（client.createStream 未传 adapters 的场景）。
        let auto : Array[@abiv1.AdapterRegistration] = []
        for id, _ in component_registry.val {
          auto.push({
            ..@abiv1.AdapterRegistration::default(),
            id,
            component_id: id,
            can_import: true,
            can_detect: true,
            can_export: true,
            detect_component_id: id,
            export_component_id: if id.has_prefix("dan_any.adapter.") {
              "dan_any.transformer." + id[16:].to_owned()
            } else {
              id
            },
          })
        }
        registry_from_registrations(auto, component_caller)
      } else {
        registry_for_request(req)
      }
      let ts = match req.created_at_ms {
        Some(v) => v.reinterpret_as_int64()
        None => 0L
      }
      let idp = @identity.DeterministicRecordIdProvider::new(ts)
      let marker = session.output_chunk_count()
      session.finish(registry, idp)
      match session.take_error() {
        Some(e) => return convert_response_error(e)
        None => ()
      }
      match stream_processors.val.get(req.stream_handle) {
        Some(spec) => match run_processor_on_new_frames(session, marker, spec) {
          Ok(_) => ()
          Err(e) => {
            session.set_error(e)
            return convert_response_error(e)
          }
        }
        None => ()
      }
      {
        ..@abiv1.Response::default(),
        status: STATUS_OK,
        stream_record_count: Some(session.record_count().reinterpret_as_uint()),
      }
    }
    @abiv1.OP_STREAM_PULL => {
      let session = match stream_sessions.val.get(req.stream_handle) {
        Some(s) => s
        None => return error_response(STATUS_INTERNAL, "未知 stream_handle")
      }
      let bytes = session.pull(req.stream_max_bytes.reinterpret_as_int())
      {
        ..@abiv1.Response::default(),
        status: STATUS_OK,
        exported_bytes: Some(bytes),
      }
    }
    @abiv1.OP_STREAM_SET_STORE => {
      let cid = match req.stream_store_component_id {
        Some(c) => c
        None => return error_response(STATUS_INTERNAL, "OP_STREAM_SET_STORE 需要 component id")
      }
      let handle = req.stream_handle
      // 宿主组件协议：payload = u64_be(offset) + u32_be(len) → 返回恰好 len 字节。
      let store = @stream.HostByteStore::new(
        () => {
          let r = component_call(cid, @stream.encode_store_length_request())
          match r {
            Some(b) if b.length() == 8 => decode_be_u64(b, 0).reinterpret_as_int64()
            _ => 0L
          }
        },
        (offset, count) => {
          let r = component_call(cid, @stream.encode_store_read_request(offset, count))
          match r {
            Some(b) => b
            None => Bytes::make(0, b'\x00')
          }
        },
      )
      @stream.register_host_byte_store(handle, store)
      @stream.set_current_stream_handle(handle)
      {
        ..@abiv1.Response::default(),
        status: STATUS_OK,
      }
    }
    @abiv1.OP_PROGRESS_REGISTER => {
      let cid = match req.component_id {
        Some(c) => c
        None => return error_response(STATUS_INTERNAL, "OP_PROGRESS_REGISTER 需要 component_id")
      }
      let name = match req.stream_store_component_id {
        Some(n) => n
        None => cid
      }
      // 进度事件帧：u32_be(processed) + u32_be(total)。
      @progress.register_progress_sink(name, (processed, total) => {
        let buf : Buffer = Buffer()
        for v in [processed, total] {
          let x = v.reinterpret_as_uint()
          buf.write_byte(((x >> 24) & 0xFFU).to_int().to_byte())
          buf.write_byte(((x >> 16) & 0xFFU).to_int().to_byte())
          buf.write_byte(((x >> 8) & 0xFFU).to_int().to_byte())
          buf.write_byte((x & 0xFFU).to_int().to_byte())
        }
        ignore(component_call(cid, buf.to_bytes()))
      })
      {
        ..@abiv1.Response::default(),
        status: STATUS_OK,
      }
    }
    @abiv1.OP_STREAM_CLOSE => {
      match stream_sessions.val.get(req.stream_handle) {
        Some(_) => {
          @stream.unregister_host_byte_store(req.stream_handle)
          stream_sessions.val.remove(req.stream_handle)
        }
        None => ()
      }
      stream_processors.val.remove(req.stream_handle)
      {
        ..@abiv1.Response::default(),
        status: STATUS_OK,
      }
    }
    @abiv1.OP_ENV_SET => {
      for entry in req.env_entries {
        @hostenv.set_env(entry.key, entry.value)
      }
      { ..@abiv1.Response::default(), status: STATUS_OK }
    }
    _ => error_response(STATUS_UNSUPPORTED_OP, "unsupported op")
  }
}

///| ABI 入口：Request 二进制 → Response 二进制。
///| 任何情况下都返回可解码的 Response；仅极端编码失败时返回空字节（宿主按传输失败处理）。
pub fn handle_request(input : Bytes) -> Bytes {
  let response = try {
    process_request(@abiv1.Request::read(@lib.BytesReader::from_bytes(input)))
  } catch {
    _ => error_response(STATUS_REQUEST_DECODE, "request decode failed")
  }
  let r : Result[Bytes, Error] = try Ok(encode_response(response)) catch {
    e => Err(e)
  }
  match r {
    Ok(bytes) => bytes
    Err(_) => Bytes::make(0, b'\x00')
  }
}

///|
fn encode_response(response : @abiv1.Response) -> Bytes raise {
  let buf : @buffer.Buffer = Buffer()
  response.write(buf)
  buf.to_bytes()
}

///| 一次性流式导入（供语义入口使用）：OPEN → PUSH(input) → FINISH → 全部 PULL → CLOSE。
///| registry 由宿主组件表提供；无注册组件时无法解析（显式错误）。
pub fn process_stream_once(
  input : Bytes,
  adapter_id : String,
  registrations : Array[@abiv1.AdapterRegistration],
) -> @abiv1.Response {
  let cfg : @abiv1.StreamConfig = {
    ..@abiv1.StreamConfig::default(),
    adapter_id,
  }
  let opened = process_request({
    ..@abiv1.Request::default(),
    op: @abiv1.OP_STREAM_OPEN,
    stream_config: Some(cfg),
  })
  let h = match opened.stream_handle {
    Some(v) => v
    None => return opened
  }
  let pushed = process_request({
    ..@abiv1.Request::default(),
    op: @abiv1.OP_STREAM_PUSH,
    stream_handle: h,
    stream_chunk: input,
  })
  if pushed.status < 0 {
    return pushed
  }
  // 若调用方未显式给注册列表，用当前组件注册表自动构造（语义入口兼容）。
  let regs = if registrations.length() > 0 {
    registrations
  } else {
    let out : Array[@abiv1.AdapterRegistration] = []
    for id, _ in component_registry.val {
      out.push({
        ..@abiv1.AdapterRegistration::default(),
        id,
        component_id: id,
      })
    }
    out
  }
  let finished = process_request({
    ..@abiv1.Request::default(),
    op: @abiv1.OP_STREAM_FINISH,
    stream_handle: h,
    adapter_registrations: regs,
  })
  let frames : Buffer = Buffer()
  if finished.status >= 0 {
    let mut keep = true
    while keep {
      let pulled = process_request({
        ..@abiv1.Request::default(),
        op: @abiv1.OP_STREAM_PULL,
        stream_handle: h,
        stream_max_bytes: 65536U,
      })
      match pulled.exported_bytes {
        Some(b) if b.length() > 0 => frames.write_bytesview(b[:])
        _ => keep = false
      }
    }
  }
  ignore(process_request({
    ..@abiv1.Request::default(),
    op: @abiv1.OP_STREAM_CLOSE,
    stream_handle: h,
  }))
  {
    ..finished,
    exported_bytes: Some(frames.to_bytes()),
  }
}
