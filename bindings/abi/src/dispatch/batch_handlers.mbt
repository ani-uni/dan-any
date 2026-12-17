// 字节级批量操作：Echo / Validate / MergeBundles / BatchSummary / BatchProject / SplitBatch。

fn bundle_from_bytes(bytes : Bytes) -> @v3.DanmakuBundle? {
  let r : Result[@v3.DanmakuBundle, Error] = try {
    Ok(@v3.DanmakuBundle::read(@lib.BytesReader::from_bytes(bytes)))
  } catch {
    e => Err(e)
  }
  match r {
    Ok(b) => Some(b)
    Err(_) => None
  }
}


///| Echo：原样返回 bundle 字节。
pub fn handle_echo(req : @abiv1.EchoRequest) -> @abiv1.Response {
  ok_bytes(req.bundle)
}

///| Validate：逐记录校验，返回错误列表。
pub fn handle_validate(req : @abiv1.ValidateRequest) -> @abiv1.Response {
  let bundle = match bundle_from_bytes(req.bundle) {
    Some(b) => b
    None => return error_response(
      @abiv1.AbiStatus::ABI_STATUS_BUNDLE_DECODE_ERROR,
      "bundle decode failed",
    )
  }
  let errors : Array[String] = []
  for r in bundle.records {
    for issue in @validation.validate_record(r) {
      errors.push("\{r.id}: \{issue.code}@\{issue.path}: \{issue.message}")
    }
  }
  let status = if errors.length() > 0 {
    @abiv1.AbiStatus::ABI_STATUS_VALIDATION_ISSUES
  } else {
    @abiv1.AbiStatus::ABI_STATUS_OK
  }
  { ..@abiv1.Response::default(), status, payload: @abiv1.Response_Payload::Validate({ errors, }), }
}

///| MergeBundles：复用 core 唯一合并实现。
pub fn handle_merge_bundles(
  req : @abiv1.MergeBundlesRequest,
) -> @abiv1.Response {
  let result : Result[Bytes, @api.CoreError] = try Ok(
    @api.merge_bundles(req.bundles, dedupe=req.dedupe),
  ) catch {
    e => Err(e)
  }
  match result {
    Ok(bytes) => ok_bytes(bytes)
    Err(e) => error_response(
      core_error_to_status(e),
      e.message(),
    )
  }
}

///| Array[@abiv1.SummarySection] → @batch_wire.SummaryInclude。
fn to_summary_include(sections : Array[@abiv1.SummarySection]) -> @batch_wire.SummaryInclude {
  let base = @batch_wire.SummaryInclude::default()
  let mut out = base
  for s in sections {
    match s {
      @abiv1.SummarySection::SUMMARY_SECTION_POSITION => out = { ..out, position: true, }
      @abiv1.SummarySection::SUMMARY_SECTION_ADVANCED => out = { ..out, advanced: true, }
      @abiv1.SummarySection::SUMMARY_SECTION_AUTHORS => out = { ..out, authors: true, }
      _ => ()
    }
  }
  out
}

///| BatchSummary：字节级扫描，不解码成对象。
pub fn handle_batch_summary(
  req : @abiv1.BatchSummaryRequest,
) -> @abiv1.Response {
  let result : Result[@batch_wire.BatchStats, @api.CoreError] = try Ok(
    @api.batch_summary(req.bundle, to_summary_include(req.include_)),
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
      ok_response(
        @abiv1.Response_Payload::BatchSummary(summary),
      )
    }
    Err(e) => error_response(
      core_error_to_status(e),
      e.message(),
    )
  }
}

///| BatchProject：字节级字段投影。
pub fn handle_batch_project(
  req : @abiv1.BatchProjectRequest,
) -> @abiv1.Response {
  let projection = match req.projection {
    Some(p) => p
    None => @abiv1.BatchProjection::default()
  }
  let result : Result[Bytes, @api.CoreError] = try Ok(
    @api.project_batch(
      req.bundle,
      projection.top_level_fields,
      projection.record_fields,
      projection.origin_fields,
      projection.link_fields,
    ),
  ) catch {
    e => Err(e)
  }
  match result {
    Ok(bytes) => ok_bytes(bytes)
    Err(e) => error_response(
      core_error_to_status(e),
      e.message(),
    )
  }
}

///| @abiv1.SplitMode → @batch_wire.SplitMode。
fn to_split_mode(mode : @abiv1.SplitMode) -> @batch_wire.SplitMode {
  match mode {
    @abiv1.SplitMode::SPLIT_MODE_FULL_METADATA => @batch_wire.SplitMode::FullMetadata
    _ => @batch_wire.SplitMode::RecordsOnly
  }
}

///| SplitBatch：字节级分片。
pub fn handle_split_batch(req : @abiv1.SplitBatchRequest) -> @abiv1.Response {
  let cfg = match req.config {
    Some(c) => c
    None => @abiv1.SplitBatchConfig::default()
  }
  match @api.split_batch(
    req.bundle,
    cfg.records_per_chunk.reinterpret_as_int(),
    to_split_mode(cfg.mode),
  ) {
    Ok(chunks) => ok_response(
      @abiv1.Response_Payload::SplitBatch({ chunks, }),
    )
    Err(msg) => error_response(
      @abiv1.AbiStatus::ABI_STATUS_BUNDLE_DECODE_ERROR,
      msg,
    )
  }
}

