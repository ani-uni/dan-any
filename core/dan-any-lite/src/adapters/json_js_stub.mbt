// Non-JS target stubs for host-FFI JSON object parsing.

///|
pub fn parse_json_object_js(
  _adapter_id : String,
  _root : @scan.JsVal,
) -> Array[@model.LiteRecord]? {
  None
}

///|
pub fn parse_json_bytes_via_js_host(
  _adapter_id : String,
  _bytes : Bytes,
) -> Array[@model.LiteRecord]? {
  None
}
