// Standalone Lite JS foreign-library exports (zero protobuf, host JSON FFI).

#export_name("js_lite_detect")
pub fn js_lite_detect(bytes : Bytes, filename : String, content_type : String) -> String {
  @liteabi.detect_lite(bytes, filename, content_type)
}

#export_name("js_lite_import_soa")
pub fn js_lite_import_soa(bytes : Bytes, adapter_id : String) -> Bytes {
  match @liteabi.import_lite_bytes(bytes, adapter_id) {
    Ok(records) => @liteabi.encode_soa(records)
    Err(msg) => {
      @scan.js_throw_error(msg)
      Bytes::make(0, b'\x00')
    }
  }
}

#export_name("js_lite_import_bytes")
pub fn js_lite_import_bytes(bytes : Bytes, adapter_id : String) -> @scan.JsVal {
  match @liteabi.import_lite_bytes(bytes, adapter_id) {
    Ok(records) => @liteabi.records_to_js(records)
    Err(msg) => {
      @scan.js_throw_error(msg)
      @scan.js_empty_array()
    }
  }
}

#export_name("js_lite_import_object")
pub fn js_lite_import_object(parsed : @scan.JsVal, adapter_id : String) -> @scan.JsVal {
  match @liteabi.import_lite_object(parsed, adapter_id) {
    Ok(records) => @liteabi.records_to_js(records)
    Err(msg) => {
      @scan.js_throw_error(msg)
      @scan.js_empty_array()
    }
  }
}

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

#export_name("js_lite_export_records")
pub fn js_lite_export_records(
  records_js : @scan.JsVal,
  target_adapter_id : String,
  opts_bytes : Bytes,
) -> Bytes {
  match @liteabi.export_lite_js_records(records_js, target_adapter_id, opts_bytes) {
    Ok(out) => out
    Err(msg) => {
      @scan.js_throw_error(msg)
      Bytes::make(0, b'\x00')
    }
  }
}

#export_name("js_lite_transcode")
pub fn js_lite_transcode(
  bytes : Bytes,
  src_adapter_id : String,
  dst_adapter_id : String,
  opts_bytes : Bytes,
) -> Bytes {
  let records = match @liteabi.import_lite_bytes(bytes, src_adapter_id) {
    Ok(r) => r
    Err(msg) => {
      @scan.js_throw_error(msg)
      return Bytes::make(0, b'\x00')
    }
  }
  match @liteabi.export_lite(records, dst_adapter_id, opts_bytes) {
    Ok(out) => out
    Err(msg) => {
      @scan.js_throw_error(msg)
      Bytes::make(0, b'\x00')
    }
  }
}
