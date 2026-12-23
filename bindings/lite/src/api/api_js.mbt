// Standalone Lite JS foreign-library exports (zero protobuf, host JSON FFI).

///|
#export_name("js_lite_detect")
pub fn js_lite_detect(
  bytes : Bytes,
  filename : String,
  content_type : String,
) -> String {
  @liteabi.detect_lite(bytes, filename, content_type)
}

///|
#export_name("js_lite_import_soa")
pub fn js_lite_import_soa(
  bytes : Bytes,
  adapter_id : String,
  allow_lossy_reimport : Bool,
) -> Bytes {
  match @liteabi.import_lite_bytes(bytes, adapter_id, allow_lossy_reimport~) {
    Ok(records) => @liteabi.encode_soa(records)
    Err(msg) => {
      @scan.js_throw_error(msg)
      Bytes::make(0, b'\x00')
    }
  }
}

///|
#export_name("js_lite_import_bytes")
pub fn js_lite_import_bytes(
  bytes : Bytes,
  adapter_id : String,
  allow_lossy_reimport : Bool,
) -> @scan.JsVal {
  match @liteabi.import_lite_bytes(bytes, adapter_id, allow_lossy_reimport~) {
    Ok(records) => @liteabi.records_to_js(records)
    Err(msg) => {
      @scan.js_throw_error(msg)
      @scan.js_empty_array()
    }
  }
}

///|
#export_name("js_lite_import_object")
pub fn js_lite_import_object(
  parsed : @scan.JsVal,
  adapter_id : String,
  allow_lossy_reimport : Bool,
) -> @scan.JsVal {
  match @liteabi.import_lite_object(parsed, adapter_id, allow_lossy_reimport~) {
    Ok(records) => @liteabi.records_to_js(records)
    Err(msg) => {
      @scan.js_throw_error(msg)
      @scan.js_empty_array()
    }
  }
}

///|
#export_name("js_lite_export_soa")
pub fn js_lite_export_soa(
  soa_bytes : Bytes,
  target_adapter_id : String,
  opts_bytes : Bytes,
) -> Bytes {
  let records = @liteabi.decode_soa(soa_bytes)
  match @liteabi.export_lite(records, target_adapter_id, opts_bytes) {
    Ok(out) => out
    Err(msg) => {
      @scan.js_throw_error(msg)
      Bytes::make(0, b'\x00')
    }
  }
}

///|
#export_name("js_lite_export_records")
pub fn js_lite_export_records(
  records_js : @scan.JsVal,
  target_adapter_id : String,
  opts_bytes : Bytes,
) -> Bytes {
  match
    @liteabi.export_lite_js_records(records_js, target_adapter_id, opts_bytes) {
    Ok(out) => out
    Err(msg) => {
      @scan.js_throw_error(msg)
      Bytes::make(0, b'\x00')
    }
  }
}

///|
#export_name("js_lite_transcode")
pub fn js_lite_transcode(
  bytes : Bytes,
  src_adapter_id : String,
  dst_adapter_id : String,
  opts_bytes : Bytes,
) -> Bytes {
  let allow_lossy = @liteabi.opts_allow_lossy_reimport(opts_bytes)
  let mut records = match
    @liteabi.import_lite_bytes(bytes, src_adapter_id, allow_lossy_reimport=allow_lossy) {
    Ok(r) => r
    Err(msg) => {
      @scan.js_throw_error(msg)
      return Bytes::make(0, b'\x00')
    }
  }
  if @process.has_process_options(opts_bytes) {
    records = @process.process_lite(
      records,
      @process.parse_process_options(opts_bytes),
    )
  }
  match @liteabi.export_lite(records, dst_adapter_id, opts_bytes) {
    Ok(out) => out
    Err(msg) => {
      @scan.js_throw_error(msg)
      Bytes::make(0, b'\x00')
    }
  }
}

///|
#export_name("js_lite_process_soa")
pub fn js_lite_process_soa(soa_bytes : Bytes, opts_bytes : Bytes) -> Bytes {
  @liteabi.process_soa(soa_bytes, opts_bytes)
}

///|
#export_name("js_lite_process_soa_with_report")
pub fn js_lite_process_soa_with_report(soa_bytes : Bytes, opts_bytes : Bytes) -> Bytes {
  @liteabi.process_soa_with_report(soa_bytes, opts_bytes)
}

///|
#export_name("js_lite_process_records")
pub fn js_lite_process_records(
  records_js : @scan.JsVal,
  opts_js : @scan.JsVal,
) -> @scan.JsVal {
  let records = @liteabi.js_to_records(records_js)
  let opts = @liteabi.js_to_process_options(opts_js)
  @liteabi.records_to_js(@process.process_lite(records, opts))
}

///|
#export_name("js_lite_process_records_with_report")
pub fn js_lite_process_records_with_report(
  records_js : @scan.JsVal,
  opts_js : @scan.JsVal,
) -> @scan.JsVal {
  let records = @liteabi.js_to_records(records_js)
  let opts = @liteabi.js_to_process_options(opts_js)
  let (out, report) = @process.process_lite_with_report(records, opts)
  @scan.js_pair(
    @liteabi.records_to_js(out),
    @process.encode_process_report_json(report),
  )
}

///|
#export_name("js_lite_timeline_records")
pub fn js_lite_timeline_records(
  records_js : @scan.JsVal,
  opts_js : @scan.JsVal,
) -> @scan.JsVal {
  let records = @liteabi.js_to_records(records_js)
  let opts = @liteabi.js_to_timeline_options(opts_js)
  let (out, report) = @process.run_timeline_lite(records, opts)
  @scan.js_pair(
    @liteabi.records_to_js(out),
    @process.encode_process_report_json(report),
  )
}

///|
#export_name("js_lite_script_convert_stage_records")
pub fn js_lite_script_convert_stage_records(
  records_js : @scan.JsVal,
  opts_js : @scan.JsVal,
) -> @scan.JsVal {
  let records = @liteabi.js_to_records(records_js)
  let opts = @liteabi.js_to_script_convert_options(opts_js)
  let (out, report) = @process.run_script_convert_lite(records, opts)
  @scan.js_pair(
    @liteabi.records_to_js(out),
    @process.encode_process_report_json(report),
  )
}

///|
#export_name("js_lite_detaolu_records")
pub fn js_lite_detaolu_records(
  records_js : @scan.JsVal,
  opts_js : @scan.JsVal,
) -> @scan.JsVal {
  let records = @liteabi.js_to_records(records_js)
  let opts = @liteabi.js_to_detaolu_options(opts_js)
  let (out, report) = @process.run_detaolu_lite(records, opts)
  @scan.js_pair(
    @liteabi.records_to_js(out),
    @process.encode_process_report_json(report),
  )
}

///|
#export_name("js_lite_transform_records")
pub fn js_lite_transform_records(
  records_js : @scan.JsVal,
  opts_js : @scan.JsVal,
) -> @scan.JsVal {
  let records = @liteabi.js_to_records(records_js)
  let opts = @liteabi.js_to_transform_options(opts_js)
  let (out, report) = @process.run_transform_lite(records, opts)
  @scan.js_pair(
    @liteabi.records_to_js(out),
    @process.encode_process_report_json(report),
  )
}

///|
#export_name("js_lite_inject_watermark_records")
pub fn js_lite_inject_watermark_records(
  records_js : @scan.JsVal,
  opts_js : @scan.JsVal,
) -> @scan.JsVal {
  let records = @liteabi.js_to_records(records_js)
  let opts = @liteabi.js_to_watermark_options(opts_js)
  let (out, report) = @process.run_watermark_inject_lite(records, opts)
  @scan.js_pair(
    @liteabi.records_to_js(out),
    @process.encode_process_report_json(report),
  )
}

///|
#export_name("js_lite_align_merge_records")
pub fn js_lite_align_merge_records(
  batches_js : @scan.JsVal,
  opts_js : @scan.JsVal,
) -> @scan.JsVal {
  let batches = @liteabi.js_to_batches(batches_js)
  let opts = @liteabi.js_to_align_options(opts_js)
  @liteabi.records_to_js(@process.align_and_merge_lite(batches, opts))
}

///|
#export_name("js_lite_align_batches_records")
pub fn js_lite_align_batches_records(
  batches_js : @scan.JsVal,
  opts_js : @scan.JsVal,
) -> @scan.JsVal {
  let batches = @liteabi.js_to_batches(batches_js)
  let opts = @liteabi.js_to_align_options(opts_js)
  let (aligned, estimates) = @process.align_batches_lite(batches, opts)
  @scan.js_pair(
    @liteabi.batches_to_js(aligned),
    @process.encode_align_estimates_json(estimates),
  )
}

///|
#export_name("js_lite_curate_batches_records")
pub fn js_lite_curate_batches_records(
  batches_js : @scan.JsVal,
  opts_js : @scan.JsVal,
  time_tolerance_ms : UInt,
  apply_alignment : Bool,
) -> @scan.JsVal {
  let batches = @liteabi.js_to_batches(batches_js)
  let (result, report_json) = @process.curate_lite_json(
    batches,
    @liteabi.js_to_align_options(opts_js),
    time_tolerance_ms,
    apply_alignment,
  )
  @scan.js_pair(@liteabi.batches_to_js(result), report_json)
}

///|
#export_name("js_lite_convert_script_records")
pub fn js_lite_convert_script_records(
  records_js : @scan.JsVal,
  opts_bytes : Bytes,
) -> @scan.JsVal {
  let records = @liteabi.js_to_records(records_js)
  @liteabi.records_to_js(@process.convert_script_lite(records, opts_bytes))
}

///|
#export_name("js_lite_verify_watermark_records")
pub fn js_lite_verify_watermark_records(
  records_js : @scan.JsVal,
  secret : String,
  expected_resource_key : String,
) -> String {
  let records = @liteabi.js_to_records(records_js)
  let expected = if expected_resource_key.length() > 0 {
    Some(expected_resource_key)
  } else {
    None
  }
  @process.verify_watermark_lite(records, secret, expected)
}

///|
#export_name("js_lite_strip_watermark_records")
pub fn js_lite_strip_watermark_records(records_js : @scan.JsVal) -> @scan.JsVal {
  let records = @liteabi.js_to_records(records_js)
  @liteabi.records_to_js(@process.strip_watermark_lite(records))
}

///|
#export_name("js_lite_analytics_records")
pub fn js_lite_analytics_records(
  records_js : @scan.JsVal,
  method_ : String,
  opts_bytes : Bytes,
) -> String {
  let records = @liteabi.js_to_records(records_js)
  match @liteabi.analytics_records(records, method_, opts_bytes) {
    Ok(json) => json
    Err(msg) => {
      @scan.js_throw_error(msg)
      ""
    }
  }
}

///|
#export_name("js_lite_align_merge_soa")
pub fn js_lite_align_merge_soa(
  packed_batches : Bytes,
  opts_bytes : Bytes,
) -> Bytes {
  match @liteabi.align_merge_packed(packed_batches, opts_bytes) {
    Ok(out) => out
    Err(msg) => {
      @scan.js_throw_error(msg)
      Bytes::make(0, b'\x00')
    }
  }
}

///|
#export_name("js_lite_verify_watermark_soa")
pub fn js_lite_verify_watermark_soa(
  soa_bytes : Bytes,
  secret : String,
  expected_resource_key : String,
) -> String {
  @liteabi.verify_watermark_soa(soa_bytes, secret, expected_resource_key)
}

///|
#export_name("js_lite_strip_watermark_soa")
pub fn js_lite_strip_watermark_soa(soa_bytes : Bytes) -> Bytes {
  @liteabi.strip_watermark_soa(soa_bytes)
}

///|
#export_name("js_lite_analytics_soa")
pub fn js_lite_analytics_soa(
  soa_bytes : Bytes,
  method_ : String,
  opts_bytes : Bytes,
) -> String {
  match @liteabi.analytics_soa(soa_bytes, method_, opts_bytes) {
    Ok(json) => json
    Err(msg) => {
      @scan.js_throw_error(msg)
      ""
    }
  }
}

///|
#export_name("js_lite_convert_script_soa")
pub fn js_lite_convert_script_soa(soa_bytes : Bytes, opts_bytes : Bytes) -> Bytes {
  @liteabi.convert_script_soa(soa_bytes, opts_bytes)
}

///|
#export_name("js_lite_convert_script_text")
pub fn js_lite_convert_script_text(
  text : String,
  direction : String,
  custom_raw : String,
  regional : Bool,
) -> String {
  @liteabi.convert_script_text(text, direction, custom_raw, regional~)
}

///|
#export_name("js_lite_align_batches_soa")
pub fn js_lite_align_batches_soa(
  packed_batches : Bytes,
  opts_bytes : Bytes,
) -> Bytes {
  match @liteabi.align_batches_packed(packed_batches, opts_bytes) {
    Ok(out) => out
    Err(msg) => {
      @scan.js_throw_error(msg)
      Bytes::make(0, b'\x00')
    }
  }
}

///|
#export_name("js_lite_curate_batches_soa")
pub fn js_lite_curate_batches_soa(
  packed_batches : Bytes,
  opts_bytes : Bytes,
  time_tolerance_ms : UInt,
  apply_alignment : Bool,
) -> Bytes {
  match
    @liteabi.curate_batches_packed(
      packed_batches,
      opts_bytes,
      time_tolerance_ms,
      apply_alignment,
    ) {
    Ok(out) => out
    Err(msg) => {
      @scan.js_throw_error(msg)
      Bytes::make(0, b'\x00')
    }
  }
}
