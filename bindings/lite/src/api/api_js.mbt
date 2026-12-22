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
  opts_bytes : Bytes,
) -> @scan.JsVal {
  let records = @liteabi.js_to_records(records_js)
  let opts = @process.parse_process_options(opts_bytes)
  @liteabi.records_to_js(@process.process_lite(records, opts))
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
) -> String {
  @liteabi.convert_script_text(text, direction, custom_raw)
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
