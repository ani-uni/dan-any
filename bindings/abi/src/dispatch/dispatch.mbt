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

const DEFAULT_SIMILAR_THRESHOLD : Double = 0.75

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
    status,
    batch: None,
    errors: [],
    error: Some(message),
    detect: None,
    component_result: None,
          convert_result: None,
          exported_bytes: None,
  }
}

///| 把 ImportBatch 的字段换成处理结果（其余原样保留）
fn rebuild_batch(
  base : @v3.ImportBatch,
  records : Array[@v3.DanmakuRecord],
  origins : Array[@v3.OriginRecord],
  relations : Array[@v3.DanmakuRelation],
  merge_groups : Array[@v3.MergeGroup],
) -> @v3.ImportBatch {
  {
    records,
    origins,
    origin_links: base.origin_links,
    attachments: base.attachments,
    preservation: base.preservation,
    weight_signals: base.weight_signals,
    relations,
    merge_groups,
  }
}

///|
fn append_relations(
  a : Array[@v3.DanmakuRelation],
  b : Array[@v3.DanmakuRelation],
) -> Array[@v3.DanmakuRelation] {
  let out = []
  for r in a {
    out.push(r)
  }
  for r in b {
    out.push(r)
  }
  out
}

///| 组件调用器：由宿主注入的 map（id -> (Bytes) -> Bytes?）
let component_registry : Ref[Map[String, (Bytes) -> Bytes?]] = Ref(Map([]))

///| 注册组件调用器（宿主 JS/WASM loader 初始化时调用）
pub fn register_component(id : String, handler : (Bytes) -> Bytes?) -> Unit {
  component_registry.val[id] = handler
}

///|
fn component_call(id : String, payload : Bytes) -> Bytes? {
  match component_registry.val.get(id) {
    Some(handler) => handler(payload)
    None => None
  }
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

///| 广播 detect：对每个组件调用器调用，payload 为 input_bytes（组件自行解析）
fn detect_via_components(input : Bytes, options : @parserproto.DetectOptions?) -> @parserproto.DetectResult {
  ignore(options)
  let candidates : Array[@parserproto.FormatCandidate] = []
  for id, handler in component_registry.val {
    match handler(input) {
      Some(_) =>
        candidates.push({
          adapter_id: id,
          format: id,
          platform: "",
          confidence: 1.0,
          codec: None,
          evidence: "组件 detect 命中",
        })
      None => ()
    }
  }
  if candidates.length() > 0 { candidates.sort_by(fn(a,b) { if a.adapter_id < b.adapter_id { -1 } else if a.adapter_id > b.adapter_id { 1 } else { 0 } }) }
  {
    candidates,
    codec: @parserproto.CODEC_NONE,
    original_size: input.length(),
    normalized_size: input.length(),
    error: None,
  }
}

///| parse_for 错误归一（Result[String]）

///| import_parsed 错误归一

///| 组件调用器适配为 (component_id, input) -> result，供组件桥接 Registry 使用
fn component_caller(id : String, input : Bytes) -> Bytes? {
  component_call(id, encode_component_request(input, id, None))
}

///| Request.input_selection → @converter.InputAdapterSelection
fn to_input_selection(sel : @abiv1.InputSelection?) -> @converter.InputAdapterSelection {
  match sel {
    None => @converter.InputAdapterSelection::Auto
    Some(s) =>
      match s.kind {
        @abiv1.InputSelection_Kind::NotSet => @converter.InputAdapterSelection::Auto
        @abiv1.InputSelection_Kind::Auto(_) => @converter.InputAdapterSelection::Auto
        @abiv1.InputSelection_Kind::Platform(p) => @converter.InputAdapterSelection::PlatformAuto(p)
        @abiv1.InputSelection_Kind::ExplicitAdapterId(id) => @converter.InputAdapterSelection::Explicit(id)
        @abiv1.InputSelection_Kind::Group(g) => @converter.InputAdapterSelection::GroupAuto(g.adapter_ids)
      }
  }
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
          status: STATUS_OK,
          batch: Some(bytes),
          errors: [],
          error: None,
          detect: None,
          component_result: None,
          convert_result: None,
          exported_bytes: None,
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
    @abiv1.OP_DEDUPE => {
      let result = @processing.exact_dedupe(
        batch.records,
        batch.origins,
        batch.origin_links,
        req.created_at_ms,
      )
      let merged_relations = append_relations(batch.relations, result.relations)
      let out = rebuild_batch(
        batch,
        batch.records,
        result.deduped_origins,
        merged_relations,
        batch.merge_groups,
      )
      match encode_batch(out) {
        Some(bytes) => {
          status: STATUS_OK,
          batch: Some(bytes),
          errors: [],
          error: None,
          detect: None,
          component_result: None,
          convert_result: None,
          exported_bytes: None,
        }
        None => error_response(STATUS_INTERNAL, "batch encode failed")
      }
    }
    @abiv1.OP_MERGE => {
      let lifetime = match req.lifetime_ms {
        Some(v) => v
        None => 0U
      }
      let ts = match req.created_at_ms {
        Some(v) => v.reinterpret_as_int64()
        None => 0L
      }
      let idp = @identity.DeterministicRecordIdProvider::new(ts)
      let outcome = @processing.merge_duplicates(
        batch.records,
        batch.origins,
        batch.origin_links,
        idp,
        @processing.MergeConfig::new(lifetime),
        req.created_at_ms,
      )
      let merged_relations = append_relations(batch.relations, outcome.relations)
      let merged_groups = []
      for g in batch.merge_groups {
        merged_groups.push(g)
      }
      for g in outcome.merge_groups {
        merged_groups.push(g)
      }
      let out = rebuild_batch(
        batch,
        outcome.records,
        batch.origins,
        merged_relations,
        merged_groups,
      )
      match encode_batch(out) {
        Some(bytes) => {
          status: STATUS_OK,
          batch: Some(bytes),
          errors: [],
          error: None,
          detect: None,
          component_result: None,
          convert_result: None,
          exported_bytes: None,
        }
        None => error_response(STATUS_INTERNAL, "batch encode failed")
      }
    }
    @abiv1.OP_SIMILAR => {
      let threshold = match req.threshold {
        Some(v) => v
        None => DEFAULT_SIMILAR_THRESHOLD
      }
      let algo : &@processing.SimilarityAlgorithm = @processing.SimpleSimilarity::default()
      let rels = @processing.find_similar(
        batch.records,
        algo,
        threshold,
        req.created_at_ms,
      )
      let merged_relations = append_relations(batch.relations, rels)
      let out = rebuild_batch(
        batch,
        batch.records,
        batch.origins,
        merged_relations,
        batch.merge_groups,
      )
      match encode_batch(out) {
        Some(bytes) => {
          status: STATUS_OK,
          batch: Some(bytes),
          errors: [],
          error: None,
          detect: None,
          component_result: None,
          convert_result: None,
          exported_bytes: None,
        }
        None => error_response(STATUS_INTERNAL, "batch encode failed")
      }
    }
    @abiv1.OP_DETECT => {
      // 统一解析器模式①②：DetectOptions 决定仅文件/平台收窄/指定解析器。
      // 主包不内置 adapter：宿主通过 register_component 注入组件调用器，
      // 这里把输入字节广播给所有已注册组件，收集各自 detect 结果。
      let detected = detect_via_components(req.input_bytes, req.detect_options)
      let buf : @buffer.Buffer = Buffer()
      let wr : Result[Unit, Error] = try Ok(detected.write(buf)) catch { e => Err(e) }
      match wr {
        Err(_) => return error_response(STATUS_INTERNAL, "detect result encode failed")
        Ok(_) => ()
      }
      {
        status: STATUS_OK,
        batch: None,
        errors: [],
        error: None,
        detect: Some(buf.to_bytes()),
        component_result: None,
          convert_result: None,
          exported_bytes: None,
      }
    }
    @abiv1.OP_PARSE_IMPORT => {
      let adapter_id = match req.adapter_id {
        Some(id) => id
        None => return error_response(STATUS_INTERNAL, "OP_PARSE_IMPORT 需要 adapter_id")
      }
      // 组件外置：组件调用器接收 input_bytes，返回 ImportBatch 编码
      let payload = encode_component_request(req.input_bytes, adapter_id, req.detect_options)
      let batch_bytes = match component_call(adapter_id, payload) {
        Some(b) => b
        None => return error_response(STATUS_UNSUPPORTED_OP, "adapter 组件未注册: \{adapter_id}")
      }
      let batch = match decode_batch(batch_bytes) {
        Ok(b) => b
        Err(_) => return error_response(STATUS_BATCH_DECODE, "component returned invalid ImportBatch")
      }
      match encode_batch(batch) {
        Some(bytes) => {
          status: STATUS_OK,
          batch: Some(bytes),
          errors: [],
          error: None,
          detect: None,
          component_result: None,
          convert_result: None,
          exported_bytes: None,
        }
        None => error_response(STATUS_INTERNAL, "batch encode failed")
      }
    }
    @abiv1.OP_COMPONENT_CALL => {
      let component_id = match req.component_id {
        Some(id) => id
        None => return error_response(STATUS_INTERNAL, "OP_COMPONENT_CALL 需要 component_id")
      }
      match component_call(component_id, req.component_payload) {
        Some(result) => {
          status: STATUS_OK,
          batch: None,
          errors: [],
          error: None,
          detect: None,
          component_result: Some(result),
          convert_result: None,
          exported_bytes: None,
        }
        None => error_response(STATUS_UNSUPPORTED_OP, "unknown component: \{component_id}")
      }
    }
    @abiv1.OP_CONVERT => {
      let output = match req.output_adapter_id {
        Some(id) if id != "" => id
        _ => return convert_response_error("OP_CONVERT 需要 output_adapter_id")
      }
      let registry = registry_for_request(req)
      let ts = match req.created_at_ms {
        Some(v) => v.reinterpret_as_int64()
        None => 0L
      }
      let idp = @identity.DeterministicRecordIdProvider::new(ts)
      let selection = to_input_selection(req.input_selection)
      let options = match req.detect_options {
        Some(o) => o
        None => @parserproto.DetectOptions::DetectOptions()
      }
      let result = try @converter.convert(
        req.input_bytes,
        selection,
        output,
        registry,
        idp,
        options,
      ) catch {
        e => return convert_response_error(e.message())
      }
      {
        status: STATUS_OK,
        batch: None,
        errors: [],
        error: None,
        detect: None,
        component_result: None,
        convert_result: Some({
          bytes: result.bytes,
          input_adapter_id: result.input_adapter_id,
          input_format: result.input_format,
          output_transformer_id: result.output_transformer_id,
          output_format: result.output_format,
        }),
        exported_bytes: None,
      }
    }
    @abiv1.OP_EXPORT => {
      let output_id = match req.output_adapter_id {
        Some(id) if id != "" => id
        _ => return convert_response_error("OP_EXPORT 需要 output_adapter_id")
      }
      let batch = match decode_batch(req.batch) {
        Ok(b) => b
        Err(_) => return error_response(STATUS_BATCH_DECODE, "batch decode failed")
      }
      let registry = registry_for_request(req)
      let transformer : &@adapter_api.DanmakuTransformer = if output_id == "auto" || output_id == "dan_any.adapter.auto" {
        try @converter.infer_transformer(batch, registry) catch {
          e => return convert_response_error(e.message())
        }
      } else {
        try @converter.resolve_transformer(output_id, registry) catch {
          e => return convert_response_error(e.message())
        }
      }
      let bytes = try @adapter_api.DanmakuTransformer::export_bytes(transformer, batch) catch {
        e => return convert_response_error(e.to_string())
      }
      {
        status: STATUS_OK,
        batch: None,
        errors: [],
        error: None,
        detect: None,
        component_result: None,
        convert_result: None,
        exported_bytes: Some(bytes),
      }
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
