// Non-JS target stub for JS fast-path exporters.

///|
pub fn export_js_records_fast(
  _records_js : @scan.JsVal,
  _target_adapter_id : String,
  _opts : @model.LiteExportOptions,
) -> Bytes? {
  None
}
