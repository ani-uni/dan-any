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
///| 分片未完成：调用方带 job_handle 继续（只有显式设置 job_budget_units 的调用会收到）。
const STATUS_IN_PROGRESS : Int32 = 2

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
  @progress.abort_run(message)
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

///| 可分片组件：id -> (begin, step, abort)。begin 返回 u32_be(总单位数)，0 表示不可分片。
let component_jobs : Ref[
  Map[String, ((Bytes) -> Bytes, (Int32) -> Bytes, () -> Unit)],
] = Ref(Map([]))

///| 活动作业：句柄 -> (component_id, step, abort)。
let active_jobs : Ref[Map[UInt, (String, (Int32) -> Bytes, () -> Unit)]] = Ref(Map([]))

///| 作业句柄分配（0 保留为「无作业」）。
let job_next_handle : Ref[UInt] = Ref(1U)

///| 注册可分片组件（full 组合包与 JS 宿主包装层使用）。
pub fn register_component_job(
  id : String,
  begin : (Bytes) -> Bytes,
  step : (Int32) -> Bytes,
  abort : () -> Unit,
) -> Unit {
  component_jobs.val[id] = (begin, step, abort)
}

///| 组件帧 u32_be(id_len) + id + u64_be(seed) + payload → payload；
///| id 与 component_id 不一致时按裸 payload 处理（插件调用直接传 PluginRequest 字节，不带帧）。
fn unframe_payload(component_id : String, payload : Bytes) -> Bytes {
  if payload.length() < 12 {
    return payload
  }
  let id_len = decode_be_u32(payload, 0)
  if id_len <= 0 || 4 + id_len + 8 > payload.length() {
    return payload
  }
  let id = @utf8.decode_lossy(Bytes::from_iter(payload[4:4 + id_len].to_array().iter()))
  if id != component_id {
    return payload
  }
  Bytes::from_iter(payload[4 + id_len + 8:].to_array().iter())
}

fn decode_be_u32(b : Bytes, at : Int) -> Int {
  let mut v = 0
  for i in 0..<4 {
    v = (v << 8) | b[at + i].to_int()
  }
  v
}

///| 分片合并的一步 → job 帧：0=Running，1=Done+bytes，2=Failed+message。
fn merge_step_frame(step : @processing.MergeStep) -> Bytes {
  let buf : Buffer = Buffer()
  match step {
    @processing.MergeStep::Running => buf.write_byte(b'\x00')
    @processing.MergeStep::Done(bytes) => {
      buf.write_byte(b'\x01')
      buf.write_bytesview(bytes[:])
    }
    @processing.MergeStep::Failed(message) => {
      buf.write_byte(b'\x02')
      buf.write_bytesview(@utf8.encode(message)[:])
    }
  }
  buf.to_bytes()
}

///| 推进一个作业：Running（空帧）→ IN_PROGRESS；Done（首字节 1 + 结果）→ 最终结果。
fn run_job_step(handle : UInt, budget : UInt) -> @abiv1.Response {
  match active_jobs.val.get(handle) {
    None => error_response(STATUS_INTERNAL, "未知 job_handle")
    Some((id, step, abort)) => {
      let frame = step(budget.reinterpret_as_int())
      if frame.length() == 0 {
        active_jobs.val.remove(handle)
        abort()
        return error_response(STATUS_INTERNAL, "job step failed: \{id}")
      }
      if frame[0] == b'\x00' {
        {
          ..@abiv1.Response::default(),
          status: STATUS_IN_PROGRESS,
          job_handle: Some(handle),
        }
      } else if frame[0] == b'\x02' {
        active_jobs.val.remove(handle)
        let message = @utf8.decode_lossy(
          Bytes::from_iter(frame[1:].to_array().iter()),
        )
        error_response(STATUS_CONVERT_ERROR, message)
      } else {
        active_jobs.val.remove(handle)
        {
          ..@abiv1.Response::default(),
          status: STATUS_OK,
          component_result: Some(Bytes::from_iter(frame[1:].to_array().iter())),
        }
      }
    }
  }
}

///| 注册组件调用器（宿主 JS/WASM loader 初始化时调用）
pub fn register_component(id : String, handler : (Bytes) -> Bytes?) -> Unit {
  component_registry.val[id] = handler
}

///| 流式会话表（模块级；每次 handle_request 独立调用也能跨请求保持状态）。
let stream_sessions : Ref[Map[UInt, @stream.StreamSession]] = Ref(Map([]))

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

///| 统一导入会话表（OP_IMPORT_*）。
let import_sessions : Ref[Map[UInt, @import_session.ImportSession]] = Ref(Map([]))
///| 每个导入会话的 import_seed（用于组件帧与确定性 ID）。
let import_seeds : Ref[Map[UInt, UInt64]] = Ref(Map([]))
let import_next_handle : Ref[UInt] = Ref(1U)

///| detaolu 插件 id（非严格模式的跨批去重作用域由插件配置决定）。
const DETEOLU_PLUGIN_ID : String = "dan_any.plugin.detaolu"

///| 从处理器配置解出 detaolu 的 non_strict；其它插件/解码失败一律 false。
fn detaolu_non_strict(plugin_id : String, config : Bytes) -> Bool {
  if plugin_id != DETEOLU_PLUGIN_ID || config.length() == 0 {
    return false
  }
  let cfg = try @v3.DetaoluConfig::read(@lib.BytesReader::from_bytes(config)) catch {
    _ => return false
  }
  cfg.non_strict
}

///| FRAMES 模式使用旧流式解析内核：把 ImportConfig 转成它的 StreamConfig。
fn to_frame_stream_config(c : @abiv1.ImportConfig) -> @stream.StreamConfig {
  let cfg = @stream.StreamConfig::default(c.adapter_id)
  {
    ..cfg,
    source_hint_filename: c.source_filename,
    codec_hint: match c.codec {
      Some(v) => Some(codec_from_number(v.reinterpret_as_int()))
      None => None
    },
    job_index: c.job_index.reinterpret_as_int(),
    total_bytes: c.total_bytes.reinterpret_as_int64(),
    chunk_size: c.chunk_size.reinterpret_as_int(),
    seen_strict: c.seen_strict,
    seen_content: c.seen_content,
    disable_record_stream: c.disable_record_stream,
    disable_stream_dedupe: detaolu_non_strict(
      c.processor_plugin_id,
      c.processor_config,
    ) ||
      c.disable_stream_dedupe,
  }
}

///| OPEN 时构造 FRAMES 会话所需的 registry（显式注册优先，否则组件表自动推断）。
fn frame_registry_for_open(req : @abiv1.Request, seed : UInt64) -> @adapter_api.Registry {
  if req.adapter_registrations.length() > 0 {
    return registry_for_request(req, seed)
  }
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
  registry_from_registrations(auto, component_caller, seed)
}

///| 处理器配置 → ProcessorSpec（空 plugin id = 不启用）。
fn processor_spec_of(
  c : @abiv1.ImportConfig,
  created_at_ms : UInt64?,
) -> ProcessorSpec? {
  if c.processor_plugin_id.length() == 0 {
    return None
  }
  Some({
    plugin_id: c.processor_plugin_id,
    method_name: if c.processor_method.length() > 0 {
      c.processor_method
    } else {
      "run"
    },
    config: c.processor_config,
    created_at_ms: match created_at_ms {
      Some(v) => v
      None => 0UL
    },
    seq: Ref(0),
  })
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

///| 把生成的 ImportConfig（abi proto）转成 core 的 ImportOptions。
fn to_import_options(
  c : @abiv1.ImportConfig,
  created_at_ms : UInt64?,
) -> @import_session.ImportOptions {
  let base = @import_session.ImportOptions::new(c.adapter_id)
  {
    ..base,
    output_mode: match c.output {
      @abiv1.IMPORT_OUTPUT_FRAMES => @import_session.ImportOutputMode::Frames
      _ => @import_session.ImportOutputMode::Batch
    },
    source_hint: match c.source_filename {
      Some(f) =>
        Some({
          filename: Some(f),
          url: None,
          content_type: None,
          content_encoding: None,
        })
      None => None
    },
    codec_hint: match c.codec {
      Some(v) => Some(codec_from_number(v.reinterpret_as_int()))
      None => None
    },
    job_index: c.job_index.reinterpret_as_int(),
    total_bytes: c.total_bytes.reinterpret_as_int64(),
    attachment: match c.attachment {
      @abiv1.IMPORT_ATTACHMENT_ORIGINAL => @import_session.ImportAttachmentPolicy::Original
      @abiv1.IMPORT_ATTACHMENT_NORMALIZED => @import_session.ImportAttachmentPolicy::Normalized
      _ => @import_session.ImportAttachmentPolicy::NoAttachment
    },
    dedupe: c.dedupe,
    created_at_ms: match created_at_ms {
      Some(v) => v.reinterpret_as_int64()
      None => 0L
    },
    seed: c.import_seed.reinterpret_as_int64(),
    // import_seed==0 视为「未指定」：由 core 在 finish 时按输入字节哈希自动派生。
    // 显式 seed 0 与未指定不可区分（现有仅测试使用显式 0），故不新增 proto 字段。
    auto_seed: c.import_seed == 0UL,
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

///|
fn write_u64_be(buf : @buffer.Buffer, v : UInt64) -> Unit {
  for i in 0..<8 {
    let shift = (7 - i) * 8
    buf.write_byte(((v >> shift) & 0xFFUL).to_int().to_byte())
  }
}

///| 组件协议：调用器 payload = adapter_id 长度前缀 + UTF-8 + u64_be(seed) + input_bytes
fn encode_component_request(input : Bytes, adapter_id : String, options : @parserproto.DetectOptions?, seed : UInt64) -> Bytes {
  ignore(options)
  let buf : @buffer.Buffer = Buffer()
  let id_bytes = @utf8.encode(adapter_id)
  write_u32_be(buf, id_bytes.length())
  buf.write_bytesview(id_bytes)
  write_u64_be(buf, seed)
  buf.write_bytesview(input)
  buf.to_bytes()
}


///| parse_for 错误归一（Result[String]）

///| import_parsed 错误归一

///| 组件调用器适配为 (component_id, seed, input) -> result，供组件桥接 Registry 使用
fn component_caller(id : String, seed : UInt64, input : Bytes) -> Bytes? {
  component_call(id, encode_component_request(input, id, None, seed))
}


///| 从 Request.adapter_registrations 构造组件桥接 Registry
fn registry_for_request(req : @abiv1.Request, seed : UInt64) -> @adapter_api.Registry {
  registry_from_registrations(req.adapter_registrations, component_caller, seed)
}

///| 导入会话 finish 用的注册表：显式注册优先；否则从全局组件表自动推断。
fn registry_for_import(req : @abiv1.Request, seed : UInt64) -> @adapter_api.Registry {
  let registry = if req.adapter_registrations.length() > 0 {
    registry_for_request(req, seed)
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
    registry_from_registrations(auto, component_caller, seed)
  }
  registry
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
    @abiv1.OP_MERGE_BATCHES => {
      if req.job_budget_units > 0U && req.merge_batch_bytes.length() > 1 {
        // 分片合并：同一 MergeAccumulator，按输入批次让出。
        let run_ref : Ref[@processing.MergeRun] = Ref(
          @processing.MergeRun::new(req.merge_batch_bytes, req.merge_dedupe),
        )
        let handle = job_next_handle.val
        job_next_handle.val += 1U
        active_jobs.val[handle] = (
          "merge",
          fn(budget) { merge_step_frame(run_ref.val.step(budget.to_int())) },
          fn() { run_ref.val.abort() },
        )
        run_job_step(handle, req.job_budget_units)
      } else {
        // 复用 core 唯一合并实现（api.merge_batches 内部解码各 batch 后调用 processing）。
        let merged : Result[Bytes, @api.CoreError] = try Ok(
          @api.merge_batches(req.merge_batch_bytes, dedupe=req.merge_dedupe),
        ) catch {
          e => Err(e)
        }
        match merged {
          Ok(bytes) =>
            {
              ..@abiv1.Response::default(),
              status: STATUS_OK,
              batch: Some(bytes),
            }
          Err(e) =>
            match e {
              @api.CoreError::MergeError(msg) =>
                error_response(STATUS_CONVERT_ERROR, msg)
              @api.CoreError::Format(msg) =>
                error_response(STATUS_BATCH_DECODE, msg)
              @api.CoreError::Usage(msg) => error_response(STATUS_INTERNAL, msg)
              @api.CoreError::ImportError(msg) =>
                error_response(STATUS_INTERNAL, msg)
              @api.CoreError::ExportError(msg) =>
                error_response(STATUS_INTERNAL, msg)
            }
        }
      }
    }
    @abiv1.OP_BATCH_SUMMARY => {
      let result : Result[@batch_wire.BatchStats, @api.CoreError] = try Ok(
        @api.batch_summary(req.batch, req.batch_summary_include),
      ) catch {
        e => Err(e)
      }
      match result {
        Ok(stats) => {
          let summary : @abiv1.BatchSummary = {
            total_bytes: stats.total_bytes.to_uint64(),
            records: stats.records.reinterpret_as_uint(),
            origins: stats.origins.reinterpret_as_uint(),
            origin_links: stats.origin_links.reinterpret_as_uint(),
            attachments: stats.attachments.reinterpret_as_uint(),
            weight_signals: stats.weight_signals.reinterpret_as_uint(),
            relations: stats.relations.reinterpret_as_uint(),
            merge_groups: stats.merge_groups.reinterpret_as_uint(),
            has_preservation: stats.has_preservation,
            has_dedupe_report: stats.has_dedupe_report,
            min_position_ms: stats.min_position_ms,
            max_position_ms: stats.max_position_ms,
            records_without_position: stats.records_without_position.reinterpret_as_uint(),
            advanced_records: stats.advanced_records.reinterpret_as_uint(),
            records_with_author: stats.records_with_author.reinterpret_as_uint(),
            distinct_authors: stats.distinct_authors.reinterpret_as_uint(),
          }
          {
            ..@abiv1.Response::default(),
            status: STATUS_OK,
            batch_summary: Some(summary),
          }
        }
        Err(e) =>
          match e {
            @api.CoreError::Format(msg) => error_response(STATUS_BATCH_DECODE, msg)
            @api.CoreError::MergeError(msg) =>
              error_response(STATUS_CONVERT_ERROR, msg)
            @api.CoreError::Usage(msg) => error_response(STATUS_INTERNAL, msg)
            @api.CoreError::ImportError(msg) =>
              error_response(STATUS_INTERNAL, msg)
            @api.CoreError::ExportError(msg) =>
              error_response(STATUS_INTERNAL, msg)
          }
      }
    }
    @abiv1.OP_BATCH_PROJECT => {
      let projection = match req.projection {
        Some(p) => p
        None => @abiv1.BatchProjection::default()
      }
      let result : Result[Bytes, @api.CoreError] = try Ok(
        @api.project_batch(
          req.batch,
          projection.top_level_fields,
          projection.record_fields,
          projection.origin_fields,
          projection.link_fields,
        ),
      ) catch {
        e => Err(e)
      }
      match result {
        Ok(bytes) =>
          {
            ..@abiv1.Response::default(),
            status: STATUS_OK,
            batch: Some(bytes),
          }
        Err(e) =>
          match e {
            @api.CoreError::Format(msg) => error_response(STATUS_BATCH_DECODE, msg)
            @api.CoreError::MergeError(msg) =>
              error_response(STATUS_CONVERT_ERROR, msg)
            @api.CoreError::Usage(msg) => error_response(STATUS_INTERNAL, msg)
            @api.CoreError::ImportError(msg) =>
              error_response(STATUS_INTERNAL, msg)
            @api.CoreError::ExportError(msg) =>
              error_response(STATUS_INTERNAL, msg)
          }
      }
    }
    @abiv1.OP_SPLIT_BATCH => {
      let cfg = match req.split_batch {
        Some(c) => c
        None => @abiv1.SplitBatchConfig::default()
      }
      match @api.split_batch(
        req.batch,
        cfg.records_per_chunk.reinterpret_as_int(),
        cfg.mode.reinterpret_as_int(),
      ) {
        Ok(chunks) =>
          {
            ..@abiv1.Response::default(),
            status: STATUS_OK,
            split_chunks: chunks,
          }
        Err(msg) => error_response(STATUS_BATCH_DECODE, msg)
      }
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
      if req.job_budget_units > 0U {
        match component_jobs.val.get(component_id) {
          Some((begin, step, abort)) => {
            let head = begin(unframe_payload(component_id, req.component_payload))
            if head.length() == 4 {
              let total = decode_be_u32(head, 0)
              if total > 0 {
                let handle = job_next_handle.val
                job_next_handle.val = handle + 1U
                active_jobs.val[handle] = (component_id, step, abort)
                return run_job_step(handle, req.job_budget_units)
              }
            }
          }
          None => ()
        }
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
    @abiv1.OP_IMPORT_PUSH => {
      match stream_sessions.val.get(req.import_handle) {
        Some(session) => {
          // FRAMES：逐条流式解析（保留 processor）。
          match session.peek_error() {
            Some(e) => return error_response(STATUS_INTERNAL, e)
            None => ()
          }
          let marker = session.output_chunk_count()
          @progress.enter_phase(@abiv1.PROGRESS_PHASE_PARSE, "")
          let chunk_len = req.import_chunk.length()
          session.push(req.import_chunk)
          @progress.advance(chunk_len.to_int64().reinterpret_as_uint64())
          match stream_processors.val.get(req.import_handle) {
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
          if total > 0L {
            @progress.set_total(@abiv1.PROGRESS_UNIT_BYTES, total.to_int())
          }
          {
            ..@abiv1.Response::default(),
            status: STATUS_OK,
            progress_read: Some(read.reinterpret_as_uint64()),
            progress_total: Some(total.reinterpret_as_uint64()),
          }
        }
        None => {
          // BATCH：Whole 兜底，先收字节。
          let session = match import_sessions.val.get(req.import_handle) {
            Some(s) => s
            None => return error_response(STATUS_INTERNAL, "未知 import_handle")
          }
          match session.peek_error() {
            Some(e) => return error_response(STATUS_INTERNAL, e)
            None => ()
          }
          session.push(req.import_chunk)
          {
            ..@abiv1.Response::default(),
            status: STATUS_OK,
          }
        }
      }
    }
    @abiv1.OP_IMPORT_FINISH => {
      match stream_sessions.val.get(req.import_handle) {
        Some(session) => {
          // FRAMES：结束输入并执行解析/去重/处理器。
          let seed = match import_seeds.val.get(req.import_handle) {
            Some(v) => v
            None => 0UL
          }
          let registry = registry_for_import(req, seed)
          let idp = @identity.DeterministicRecordIdProvider::new(seed.reinterpret_as_int64())
          let marker = session.output_chunk_count()
          @progress.enter_phase(@abiv1.PROGRESS_PHASE_DEDUPE, "")
          session.finish(registry, idp)
          match session.take_error() {
            Some(e) => return convert_response_error(e)
            None => ()
          }
          match stream_processors.val.get(req.import_handle) {
            Some(spec) => match run_processor_on_new_frames(session, marker, spec) {
              Ok(_) => ()
              Err(e) => {
                session.set_error(e)
                return convert_response_error(e)
              }
            }
            None => ()
          }
          let records = session.record_count()
          @progress.set_total(@abiv1.PROGRESS_UNIT_RECORDS, records.to_int())
          {
            ..@abiv1.Response::default(),
            status: STATUS_OK,
            import_record_count: Some(records.reinterpret_as_uint()),
            import_done: Some(false),
          }
        }
        None => {
          // BATCH：Whole 兜底一次性解析。
          let session = match import_sessions.val.get(req.import_handle) {
            Some(s) => s
            None => return error_response(STATUS_INTERNAL, "未知 import_handle")
          }
          // 先解析最终 seed（auto_seed 时按输入字节哈希派生），再构造组件 Registry，
          // 保证组件帧 seed 与会话 idp 一致。
          let seed = session.resolve_seed().reinterpret_as_uint64()
          import_seeds.val[req.import_handle] = seed
          let registry = registry_for_import(req, seed)
          if req.job_budget_units > 0U {
            session.finish_parse(registry)
          } else {
            session.finish(registry)
          }
          match session.peek_error() {
            Some(e) => return error_response(STATUS_INTERNAL, e)
            None => ()
          }
          // job 框架：带 job_budget_units 时把去重+序列化注册为可让出作业，
          // 拆出一个响应边界；解析本身仍是一次性的（增量 adapter 解析性能不达标，未实现）。
          if req.job_budget_units > 0U {
            let handle = job_next_handle.val
            job_next_handle.val += 1U
            let run_ref : Ref[@import_session.ImportSession] = Ref(session)
            let post_frame = fn() -> Bytes {
              run_ref.val.postprocess()
              match run_ref.val.peek_error() {
                Some(e) => {
                  let buf : Buffer = Buffer()
                  buf.write_byte(b'\x02')
                  buf.write_bytesview(@utf8.encode(e)[:])
                  buf.to_bytes()
                }
                None => {
                  let buf : Buffer = Buffer()
                  buf.write_byte(b'\x01')
                  buf.to_bytes()
                }
              }
            }
            active_jobs.val[handle] = (
              "import",
              fn(_budget) { post_frame() },
              fn() { @progress.abort_run("import aborted") },
            )
            let step_resp = run_job_step(handle, req.job_budget_units)
            return {
              ..step_resp,
              import_record_count: Some(run_ref.val.record_count().reinterpret_as_uint()),
            }
          }
          {
            ..@abiv1.Response::default(),
            status: STATUS_OK,
            import_record_count: Some(session.record_count().reinterpret_as_uint()),
            // 结果还在会话里，等 PULL 取完才算 done。
            import_done: Some(false),
            import_output_length: Some(session.output_length().reinterpret_as_uint()),
          }
        }
      }
    }
    @abiv1.OP_IMPORT_PULL => {
      match stream_sessions.val.get(req.import_handle) {
        Some(session) => {
          @progress.enter_phase(@abiv1.PROGRESS_PHASE_SERIALIZE, "")
          let bytes = session.pull(req.import_max_bytes.reinterpret_as_int())
          {
            ..@abiv1.Response::default(),
            status: STATUS_OK,
            import_output: Some(bytes),
            import_done: Some(!session.has_output()),
          }
        }
        None => {
          let session = match import_sessions.val.get(req.import_handle) {
            Some(s) => s
            None => return error_response(STATUS_INTERNAL, "未知 import_handle")
          }
          let bytes = session.pull(req.import_max_bytes.reinterpret_as_int())
          {
            ..@abiv1.Response::default(),
            status: STATUS_OK,
            import_output: Some(bytes),
            import_done: Some(session.is_done() && !session.has_output()),
          }
        }
      }
    }
    @abiv1.OP_IMPORT_SET_STORE => {
      let cid = match req.stream_store_component_id {
        Some(c) => c
        None => return error_response(STATUS_INTERNAL, "OP_IMPORT_SET_STORE 需要 component id")
      }
      let handle = req.import_handle
      if stream_sessions.val.get(handle) is None {
        return error_response(STATUS_INTERNAL, "OP_IMPORT_SET_STORE 只支持 FRAMES 会话")
      }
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
      @progress.enter_phase(@abiv1.PROGRESS_PHASE_IO, "")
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
          buf.write_byte(((x >> 24) & 0xFFU).reinterpret_as_int().to_byte())
          buf.write_byte(((x >> 16) & 0xFFU).reinterpret_as_int().to_byte())
          buf.write_byte(((x >> 8) & 0xFFU).reinterpret_as_int().to_byte())
          buf.write_byte((x & 0xFFU).reinterpret_as_int().to_byte())
        }
        ignore(component_call(cid, buf.to_bytes()))
      })
      {
        ..@abiv1.Response::default(),
        status: STATUS_OK,
      }
    }
    @abiv1.OP_IMPORT_CLOSE => {
      match stream_sessions.val.get(req.import_handle) {
        Some(_) => {
          @stream.unregister_host_byte_store(req.import_handle)
          stream_sessions.val.remove(req.import_handle)
        }
        None => ()
      }
      stream_processors.val.remove(req.import_handle)
      import_sessions.val.remove(req.import_handle)
      import_seeds.val.remove(req.import_handle)
      @progress.finish_run()
      {
        ..@abiv1.Response::default(),
        status: STATUS_OK,
      }
    }
    @abiv1.OP_JOB_STEP => {
      run_job_step(req.job_handle, req.job_budget_units)
    }
    @abiv1.OP_JOB_ABORT => {
      match active_jobs.val.get(req.job_handle) {
        Some((_, _, abort)) => {
          abort()
          active_jobs.val.remove(req.job_handle)
          { ..@abiv1.Response::default(), status: STATUS_OK }
        }
        None => { ..@abiv1.Response::default(), status: STATUS_OK }
      }
    }
    @abiv1.OP_PROGRESS_QUERY => {
      {
        ..@abiv1.Response::default(),
        status: STATUS_OK,
        progress_state: Some(@progress.snapshot()),
      }
    }
    @abiv1.OP_ENV_SET => {
      for entry in req.env_entries {
        @hostenv.set_env(entry.key, entry.value)
      }
      { ..@abiv1.Response::default(), status: STATUS_OK }
    }
    @abiv1.OP_IMPORT_OPEN => {
      let cfg = match req.import_config {
        Some(c) => c
        None => return error_response(STATUS_INTERNAL, "OP_IMPORT_OPEN 需要 import_config")
      }
      let handle = import_next_handle.val
      import_next_handle.val = handle + 1U
      // per-handle import_seed：组件帧与确定性 ID 都使用它。
      let seed = cfg.import_seed
      import_seeds.val[handle] = seed
      if cfg.output == @abiv1.IMPORT_OUTPUT_FRAMES {
        // FRAMES：沿用逐条流式内核（含 processor / SQLite byteStore）。
        let stream_cfg = to_frame_stream_config(cfg)
        let open_registry = frame_registry_for_open(req, seed)
        let open_idp = @identity.DeterministicRecordIdProvider::new(seed.reinterpret_as_int64())
        let session = @stream.StreamSession::new_with_context(
          stream_cfg,
          open_registry,
          open_idp,
        )
        session.handle = handle
        stream_sessions.val[handle] = session
        @progress.begin_stream(cfg.adapter_id, cfg.job_index)
        @progress.enter_phase(@abiv1.PROGRESS_PHASE_DETECT, "")
        match processor_spec_of(cfg, req.created_at_ms) {
          Some(spec) => stream_processors.val[handle] = spec
          None => ()
        }
      } else {
        // BATCH：整份解析（Whole），进度按输入字节上报。
        let session = @import_session.ImportSession::new(
          to_import_options(cfg, req.created_at_ms),
        )
        import_sessions.val[handle] = session
      }
      {
        ..@abiv1.Response::default(),
        status: STATUS_OK,
        import_handle: Some(handle),
      }
    }
    @abiv1.OP_IMPORT_STEP => {
      // Whole 兜底没有剩余计算；FRAMES 的解析已在 PUSH/FINISH 内完成。
      match stream_sessions.val.get(req.import_handle) {
        Some(session) =>
          {
            ..@abiv1.Response::default(),
            status: STATUS_OK,
            import_done: Some(!session.has_output()),
            import_record_count: Some(session.record_count().reinterpret_as_uint()),
          }
        None =>
          match import_sessions.val.get(req.import_handle) {
            Some(session) =>
              {
                ..@abiv1.Response::default(),
                status: STATUS_OK,
                import_done: Some(session.is_done()),
                import_record_count: Some(session.record_count().reinterpret_as_uint()),
                import_output_length: Some(session.output_length().reinterpret_as_uint()),
              }
            None => error_response(STATUS_INTERNAL, "未知 import_handle")
          }
      }
    }
    _ => error_response(STATUS_UNSUPPORTED_OP, "unsupported op")
  }
}

///| ABI 入口：Request 二进制 → Response 二进制。
///| 任何情况下都返回可解码的 Response；仅极端编码失败时返回空字节（宿主按传输失败处理）。
pub fn handle_request(input : Bytes) -> Bytes {
  let decoded : Result[@abiv1.Request, Error] = try {
    Ok(@abiv1.Request::read(@lib.BytesReader::from_bytes(input)))
  } catch {
    e => Err(e)
  }
  let (response, want_progress) = match decoded {
    Ok(req) => (process_request(req), req.want_progress)
    Err(_) => (error_response(STATUS_REQUEST_DECODE, "request decode failed"), false)
  }
  // 裸 ABI 调用方不设 want_progress，响应字节与加进度前完全一致（逐字节比较的测试与宿主不受影响）。
  let response = match response.progress_state {
    Some(_) => response
    None =>
      if want_progress {
        { ..response, progress_state: Some(@progress.snapshot()) }
      } else {
        response
      }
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
  let cfg : @abiv1.ImportConfig = {
    ..@abiv1.ImportConfig::default(),
    adapter_id,
    output: @abiv1.IMPORT_OUTPUT_FRAMES,
  }
  let opened = process_request({
    ..@abiv1.Request::default(),
    op: @abiv1.OP_IMPORT_OPEN,
    import_config: Some(cfg),
    adapter_registrations: registrations,
  })
  let h = match opened.import_handle {
    Some(v) => v
    None => return opened
  }
  let pushed = process_request({
    ..@abiv1.Request::default(),
    op: @abiv1.OP_IMPORT_PUSH,
    import_handle: h,
    import_chunk: input,
  })
  if pushed.status < 0 {
    return pushed
  }
  let finished = process_request({
    ..@abiv1.Request::default(),
    op: @abiv1.OP_IMPORT_FINISH,
    import_handle: h,
    adapter_registrations: registrations,
  })
  let frames : Buffer = Buffer()
  if finished.status >= 0 {
    let mut keep = true
    while keep {
      let pulled = process_request({
        ..@abiv1.Request::default(),
        op: @abiv1.OP_IMPORT_PULL,
        import_handle: h,
        import_max_bytes: 65536U,
      })
      match pulled.import_output {
        Some(b) if b.length() > 0 => frames.write_bytesview(b[:])
        _ => keep = false
      }
    }
  }
  ignore(process_request({
    ..@abiv1.Request::default(),
    op: @abiv1.OP_IMPORT_CLOSE,
    import_handle: h,
  }))
  {
    ..finished,
    exported_bytes: Some(frames.to_bytes()),
  }
}
