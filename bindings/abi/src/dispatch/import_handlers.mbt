// Whole 导入会话：ImportOpen / Push / Finish / Pull / Close。
// FRAMES 流式的 Stream* 请求在 stream_handlers.mbt，二者互不相交。

///| 会话表：handle → ImportSession。
let import_sessions : Ref[Map[UInt, @import_session.ImportSession]] = Ref(Map([]))
let import_next_handle : Ref[UInt] = Ref(1U)

///| @abiv1.ImportAttachment → core 的源附件策略。
fn to_attachment_policy(a : @abiv1.ImportAttachment) -> @import_session.ImportAttachmentPolicy {
  match a {
    @abiv1.ImportAttachment::IMPORT_ATTACHMENT_ORIGINAL =>
      @import_session.ImportAttachmentPolicy::Original
    @abiv1.ImportAttachment::IMPORT_ATTACHMENT_NORMALIZED =>
      @import_session.ImportAttachmentPolicy::Normalized
    _ => @import_session.ImportAttachmentPolicy::NoAttachment
  }
}

///| WholeImportConfig → core 的 ImportOptions。codec 已是 @parserproto.Codec?，无需数字转换。
fn to_import_options(
  cfg : @abiv1.WholeImportConfig,
) -> @import_session.ImportOptions {
  let base = @import_session.ImportOptions::new(cfg.adapter_id)
  let hint : @parserproto.SourceHint = {
    filename: cfg.source_filename,
    url: None,
    content_type: None,
    content_encoding: None,
  }
  let source_hint = match cfg.source_filename {
    Some(_) => Some(hint)
    None => None
  }
  let seed = cfg.import_seed.reinterpret_as_int64()
  {
    ..base,
    source_hint,
    codec_hint: cfg.codec,
    job_index: cfg.job_index.reinterpret_as_int(),
    total_bytes: cfg.total_bytes.reinterpret_as_int64(),
    attachment: to_attachment_policy(cfg.attachment),
    dedupe: cfg.dedupe,
    created_at_ms: match cfg.created_at_ms {
      Some(v) => v.reinterpret_as_int64()
      None => 0L
    },
    seed,
    // import_seed==0 视为“未指定”：core 在 finish 时按输入字节哈希派生种子。
    auto_seed: cfg.import_seed == 0UL,
    adapter_config: cfg.adapter_config,
  }
}

///| 供 ImportFinishJob 使用的会话访问（句柄 → 会话）。
pub fn import_session_of(handle : UInt) -> @import_session.ImportSession? {
  import_sessions.val.get(handle)
}

///| ImportOpen：新建 Whole 会话，返回 SessionOpen(handle)。
pub fn handle_import_open(cfg : @abiv1.WholeImportConfig) -> @abiv1.Response {
  let handle = import_next_handle.val
  import_next_handle.val = handle + 1U
  let session = @import_session.ImportSession::new(to_import_options(cfg))
  import_sessions.val[handle] = session
  ok_response(@abiv1.Response_Payload::SessionOpen({ handle, }))
}

///| ImportPush：喂一块原始输入，返回 SessionPush（输入字节口径进度）。
pub fn handle_import_push(req : @abiv1.ImportPushRequest) -> @abiv1.Response {
  let session = match import_session_of(req.handle) {
    Some(s) => s
    None => return error_response(
      @abiv1.AbiStatus::ABI_STATUS_INTERNAL_ERROR,
      "未知 import handle",
    )
  }
  match session.peek_error() {
    Some(e) => return error_response(@abiv1.AbiStatus::ABI_STATUS_INTERNAL_ERROR, e)
    None => ()
  }
  session.push(req.chunk)
  ok_response(
    @abiv1.Response_Payload::SessionPush({
      progress_read: req.chunk.length().to_uint64(),
      progress_total: 0UL,
    }),
  )
}

///| ImportFinish：解析 + 后处理；返回 SessionFinish（record_count / output_length）。
pub fn handle_import_finish(
  req : @abiv1.ImportFinishRequest,
) -> @abiv1.Response {
  let session = match import_session_of(req.handle) {
    Some(s) => s
    None => return error_response(
      @abiv1.AbiStatus::ABI_STATUS_INTERNAL_ERROR,
      "未知 import handle",
    )
  }
  let seed = session.resolve_seed().reinterpret_as_uint64()
  session.finish(registry_for_seed(seed))
  match session.peek_error() {
    Some(e) => return error_response(@abiv1.AbiStatus::ABI_STATUS_INTERNAL_ERROR, e)
    None => ()
  }
  ok_response(
    @abiv1.Response_Payload::SessionFinish({
      record_count: session.record_count().reinterpret_as_uint(),
      done: true,
      output_length: session.output_length().reinterpret_as_uint(),
    }),
  )
}

///| ImportPull：从会话输出拉一块字节；拉尽时 done=true。
pub fn handle_import_pull(req : @abiv1.ImportPullRequest) -> @abiv1.Response {
  let session = match import_session_of(req.handle) {
    Some(s) => s
    None => return error_response(
      @abiv1.AbiStatus::ABI_STATUS_INTERNAL_ERROR,
      "未知 import handle",
    )
  }
  let bytes = session.pull(req.max_bytes.reinterpret_as_int())
  ok_response(@abiv1.Response_Payload::SessionPull({ output: bytes, }))
}

///| ImportClose：释放会话。
pub fn handle_import_close(req : @abiv1.ImportCloseRequest) -> @abiv1.Response {
  import_sessions.val.remove(req.handle)
  ok_response(@abiv1.Response_Payload::NotSet)
}
