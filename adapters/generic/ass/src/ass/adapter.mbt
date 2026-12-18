// ASS 适配器：优先 raw 还原，其次解析可见 Dialogue。

///|
pub struct AssAdapter {
}

///|
pub fn AssAdapter::new() -> Self {
  AssAdapter::{} 
}

///|
fn looks_like_ass(text : String) -> Bool {
  (text.contains("[Script Info]") ||
    text.contains("[Events]") ||
    text.contains("[V4 Styles]") ||
    text.contains("[V4+ Styles]")) &&
  (text.contains("Dialogue:") || text.contains("Comment:"))
}

///|
pub impl @adapter_api.DanmakuAdapter for AssAdapter with fn info(self) {
  ignore(self)
  {
    id: ASS_ADAPTER_ID,
    version: ASS_ADAPTER_VERSION,
    platform: ASS_PLATFORM,
    carrier: "ass",
    format_version: None,
    source: None,
  }
}

///|
pub impl @adapter_api.DanmakuAdapter for AssAdapter with fn detect(self, bytes) {
  ignore(self)
  let text = try @utf8.decode(bytes) catch { _ => return false }
  looks_like_ass(text)
}

///|
pub impl @adapter_api.DanmakuAdapter for AssAdapter with fn import_bytes(self, bytes, idp) {
  ignore(self)
  let text = try @utf8.decode(bytes) catch {
    _ => raise @adapter_api.AdapterError::MalformedInput("ASS 输入不是 UTF-8")
  }
  match restore_raw_ass(text, bytes, idp) {
    Some(batch) => {
      batch.attachments.push({
        sha256: Bytes::from_array(@crypto.sha256(bytes)),
        data: bytes,
      })
      batch
    }
    None => parse_visible_ass(text, bytes, idp, AssOptions::default())
  }
}


///| 统一流式接口：所有 adapter 都以 parse_stream(self) 创建有状态会话。
pub impl @adapter_api.StreamParsable for AssAdapter with fn new_stream(self) -> @adapter_api.ChunkAccumulatingStream {
  @adapter_api.ChunkAccumulatingStream::new(self)
}
