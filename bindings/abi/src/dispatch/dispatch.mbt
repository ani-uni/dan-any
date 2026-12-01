// ABI v1 请求分发（计划 §7）。
// JS 与 WASM 绑定共用：输入 Request 二进制，输出 Response 二进制。
// 传输层不抛异常：解码失败返回结构化 Response（status < 0）。

const STATUS_OK : Int32 = 0
const STATUS_VALIDATION_ISSUES : Int32 = 1
const STATUS_REQUEST_DECODE : Int32 = -1
const STATUS_BATCH_DECODE : Int32 = -2
const STATUS_UNSUPPORTED_OP : Int32 = -3
const STATUS_INTERNAL : Int32 = -4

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
        Some(v) => v.to_int64()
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
      ) catch {
        _ => return error_response(STATUS_INTERNAL, "merge failed")
      }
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
        }
        None => error_response(STATUS_INTERNAL, "batch encode failed")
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
