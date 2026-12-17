// CoreError → ABI 状态码映射；统一构造 Response。

///|
pub fn core_error_to_status(e : @api.CoreError) -> @abiv1.AbiStatus {
  match e {
    @api.CoreError::Usage(_) => @abiv1.AbiStatus::ABI_STATUS_INTERNAL_ERROR
    @api.CoreError::Format(_) => @abiv1.AbiStatus::ABI_STATUS_BUNDLE_DECODE_ERROR
    @api.CoreError::ImportError(_) => @abiv1.AbiStatus::ABI_STATUS_CONVERT_ERROR
    @api.CoreError::ExportError(_) => @abiv1.AbiStatus::ABI_STATUS_CONVERT_ERROR
    @api.CoreError::MergeError(_) => @abiv1.AbiStatus::ABI_STATUS_CONVERT_ERROR
  }
}

///|
pub fn error_response(status : @abiv1.AbiStatus, msg : String) -> @abiv1.Response {
  @progress.abort_run(msg)
  { ..@abiv1.Response::default(), status, error: Some(msg), }
}

///|
pub fn ok_response(payload : @abiv1.Response_Payload) -> @abiv1.Response {
  { ..@abiv1.Response::default(), status: @abiv1.AbiStatus::ABI_STATUS_OK, payload, }
}

///|
pub fn ok_bytes(data : Bytes) -> @abiv1.Response {
  ok_response(@abiv1.Response_Payload::Bytes({ data, }))
}
