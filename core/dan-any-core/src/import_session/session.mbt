// Whole 导入会话：按块接收原始输入，finish 时整份解压/解析，输出完整 DanmakuBundle 字节。
// FRAMES 流式由 core/stream 独立承担，本包不产出帧。
//
// 进度：push 阶段进入 DECODE；finish 阶段推进 DEDUPE/SERIALIZE，最终按记录口径收尾。
// finish_parse + postprocess 把解析与后处理拆开，供宿主把 DEDUPE/SERIALIZE
// 注册为可让出的 resumable 作业（Whole 唯一的续跑边界）。
//
// 源附件策略：适配器历史上会把自己的输入整份塞进 attachments；会话统一剥离
// 「与原始/归一化输入完全相同的附件」，再按策略补一份（或不补）。

///|
/// 源输入附件策略。
pub(all) enum ImportAttachmentPolicy {
  NoAttachment
  Original
  Normalized
}

///|
/// 导入会话配置。
pub(all) struct ImportOptions {
  adapter_id : String
  source_hint : @parserproto.SourceHint?
  codec_hint : @parserproto.Codec?
  job_index : Int32
  total_bytes : Int64
  attachment : ImportAttachmentPolicy
  dedupe : Bool
  /// 宿主提供的真实创建时间（毫秒）。仅供业务记录/时间语义使用，不参与 record ID。
  created_at_ms : Int64
  /// 确定性 record ID 种子（通常由输入文件哈希派生）。仅此决定 record ID。
  seed : Int64
  /// true 且 seed==0 时，finish 按原始输入字节哈希（@identity.seed_from_bytes）自动派生种子。
  ///| 显式 seed（含由 CLI/client 传入的哈希值）应关闭此项。
  auto_seed : Bool
  adapter_config : Bytes
}

///|
pub fn ImportOptions::new(adapter_id : String) -> Self {
  {
    adapter_id,
    source_hint: None,
    codec_hint: None,
    job_index: 0,
    total_bytes: 0L,
    attachment: ImportAttachmentPolicy::NoAttachment,
    dedupe: false,
    created_at_ms: 0L,
    seed: 0L,
    auto_seed: false,
    adapter_config: Bytes::make(0, b'\x00'),
  }
}

///|
/// 导入会话状态。
pub(all) struct ImportSession {
  mut options : ImportOptions
  input : Buffer
  mut idp : @identity.DeterministicRecordIdProvider
  mut output : Bytes
  mut output_pos : Int32
  mut finished : Bool
  mut done : Bool
  mut record_count : Int32
  mut error : String?
  /// FINISH 解析后暂存的 bundle；由 postprocess 消费（resumable 作业边界）。
  mut pending_bundle : @v3.DanmakuBundle?
  /// 附件策略需要的原始/归一化字节。
  mut pending_raw : Bytes
  mut pending_normalized : Bytes
}

///|
pub fn ImportSession::new(options : ImportOptions) -> Self {
  @progress.begin_import_session(
    options.adapter_id,
    options.job_index.reinterpret_as_uint(),
    options.total_bytes,
  )
  {
    options,
    input: Buffer(),
    idp: @identity.DeterministicRecordIdProvider::new(options.seed),
    output: Bytes::make(0, b'\x00'),
    output_pos: 0,
    finished: false,
    done: false,
    record_count: 0,
    error: None,
    pending_bundle: None,
    pending_raw: Bytes::make(0, b'\x00'),
    pending_normalized: Bytes::make(0, b'\x00'),
  }
}

///|
/// 喂一块原始输入（压缩或未压缩，任意字节边界）。
pub fn ImportSession::push(self : ImportSession, chunk : Bytes) -> Unit {
  if self.finished {
    return
  }
  self.input.write_bytesview(chunk[:])
  @progress.enter_phase(@v3.PROGRESS_PHASE_DECODE, "")
  // 不在此处推进主进度：输入读取很快，真正耗时的解析在 finish。让 PARSE 阶段
  // 的 import 批次计数成为唯一主进度，避免“字节跑满后卡住等解析”。
}

///| 解析本次会话的最终 record ID 种子：auto_seed 且显式 seed 为 0 时按输入字节哈希派生。

///|
/// 幂等（派生后 seed 非 0）；ABI 宿主需在 finish 前取得它以构造组件 Registry。
pub fn ImportSession::resolve_seed(self : ImportSession) -> Int64 {
  self.derive_auto_seed(self.input.to_bytes())
  self.options.seed
}

///|
fn ImportSession::derive_auto_seed(self : ImportSession, raw : Bytes) -> Unit {
  if self.options.auto_seed && self.options.seed == 0L {
    let derived = @identity.seed_from_bytes(raw)
    self.options = { ..self.options, seed: derived, }
    self.idp = @identity.DeterministicRecordIdProvider::new(derived)
  }
}

///|
/// 输入结束：解压 + 解析。后处理交给 postprocess，或用 finish 一次跑完。
pub fn ImportSession::finish_parse(
  self : ImportSession,
  registry : @adapter_api.Registry,
) -> Unit {
  if self.finished {
    return
  }
  self.finished = true
  let raw = self.input.to_bytes()
  self.derive_auto_seed(raw)
  let filename = match self.options.source_hint {
    Some(h) => h.filename
    None => None
  }
  let codec = @parser.resolve_codec_from_hint_and_bytes(
    raw,
    self.options.codec_hint,
    filename,
  )
  @progress.enter_phase(@v3.PROGRESS_PHASE_DECODE, "")
  let decompressed = match @parser.decompress(raw, codec) {
    Ok(b) => b
    Err(e) => {
      ImportSession::fail(self, "解压失败: \{e}")
      return
    }
  }
  let adapter = match registry.get(self.options.adapter_id) {
    Some(a) => a
    None => {
      ImportSession::fail(
        self,
        "未注册的 adapter: \{self.options.adapter_id}",
      )
      return
    }
  }
  let normalized = if @parser.is_binary_adapter(adapter.info()) {
    decompressed
  } else {
    let (norm, _) = @parser.normalize_text_encoding(decompressed)
    norm
  }
  @progress.enter_phase(@v3.PROGRESS_PHASE_PARSE, "")
  let allow = @adapter_api.decode_allow_lossy_reimport(self.options.adapter_config)
  let (raw_bundle, bare_hits) = @dan_any.run_with_lossy_reimport_scope(
    allow,
    fn() raise {
      adapter.import_bytes_with_config(
        normalized,
        self.idp,
        self.options.adapter_config,
      )
    },
  ) catch {
    e => {
      ImportSession::fail(self, "解析失败: \{e}")
      return
    }
  }
  let bundle = @dan_any.guard_lossy_reimport(
    raw_bundle,
    allow,
    bare_lossy_hits=bare_hits,
  ) catch {
    e => {
      ImportSession::fail(self, "解析失败: \{e.message()}")
      return
    }
  }
  self.pending_bundle = Some(bundle)
  self.pending_raw = raw
  self.pending_normalized = normalized
}

///|
/// 默认一次跑完：解析 + 后处理。
pub fn ImportSession::finish(
  self : ImportSession,
  registry : @adapter_api.Registry,
) -> Unit {
  self.finish_parse(registry)
  if self.error is None {
    self.postprocess()
  }
}

///|
/// FINISH 后处理：去重 + 附件策略 + 编码。
pub fn ImportSession::postprocess(self : ImportSession) -> Unit {
  self.postprocess_dedupe()
  if self.error is None {
    self.postprocess_serialize()
  }
}

///|
/// FINISH 后处理阶段 1：可选去重。
pub fn ImportSession::postprocess_dedupe(self : ImportSession) -> Unit {
  if self.error is Some(_) {
    return
  }
  let bundle = match self.pending_bundle {
    Some(b) => b
    None => {
      ImportSession::fail(self, "导入尚未解析")
      return
    }
  }
  @progress.enter_phase(@v3.PROGRESS_PHASE_DEDUPE, "")
  if self.options.dedupe {
    let (deduped, _) = @processing.import_dedupe(bundle)
    self.pending_bundle = Some(deduped)
  }
}

///|
/// FINISH 后处理阶段 2：附件策略与编码。
pub fn ImportSession::postprocess_serialize(self : ImportSession) -> Unit {
  if self.error is Some(_) {
    return
  }
  let bundle = match self.pending_bundle {
    Some(b) => b
    None => {
      ImportSession::fail(self, "导入尚未解析")
      return
    }
  }
  @progress.enter_phase(@v3.PROGRESS_PHASE_SERIALIZE, "")
  let attachments = ImportSession::apply_attachment_policy(
    self,
    bundle.attachments,
    self.pending_raw,
    self.pending_normalized,
  )
  let bundle = { ..bundle, attachments, }
  self.record_count = bundle.records.length()
  match encode_bundle(bundle) {
    Ok(bytes) => {
      self.output = bytes
      self.output_pos = 0
      self.done = true
      self.pending_bundle = None
      @progress.finish_run()
    }
    Err(e) => ImportSession::fail(self, e)
  }
}

///|
fn ImportSession::fail(self : ImportSession, message : String) -> Unit {
  self.error = Some(message)
  self.done = false
  @progress.abort_run(message)
}

///|
fn ImportSession::apply_attachment_policy(
  self : ImportSession,
  attachments : Array[@v3.BlobAttachment],
  raw : Bytes,
  normalized : Bytes,
) -> Array[@v3.BlobAttachment] {
  let out : Array[@v3.BlobAttachment] = []
  for a in attachments {
    let source = (a.data.length() == raw.length() && a.data == raw) ||
      (a.data.length() == normalized.length() && a.data == normalized)
    if !source {
      out.push(a)
    }
  }
  match self.options.attachment {
    ImportAttachmentPolicy::NoAttachment => ()
    ImportAttachmentPolicy::Original =>
      out.push({ sha256: Bytes::from_array(@crypto.sha256(raw)), data: raw, })
    ImportAttachmentPolicy::Normalized =>
      out.push({
        sha256: Bytes::from_array(@crypto.sha256(normalized)),
        data: normalized,
      })
  }
  out
}

///|
/// 拉取输出；max_bytes <= 0 表示拉走全部剩余。
pub fn ImportSession::pull(self : ImportSession, max_bytes : Int32) -> Bytes {
  let total = self.output.length()
  if self.output_pos >= total {
    return Bytes::make(0, b'\x00')
  }
  let end = if max_bytes > 0 && self.output_pos + max_bytes < total {
    self.output_pos + max_bytes
  } else {
    total
  }
  let chunk = if self.output_pos == 0 && end == total {
    self.output
  } else {
    self.output[self.output_pos:end].to_owned()
  }
  self.output_pos = end
  chunk
}

///|
pub fn ImportSession::has_output(self : ImportSession) -> Bool {
  self.output_pos < self.output.length()
}

///|
pub fn ImportSession::output_length(self : ImportSession) -> Int32 {
  self.output.length()
}

///|
pub fn ImportSession::record_count(self : ImportSession) -> Int32 {
  self.record_count
}

///|
pub fn ImportSession::is_done(self : ImportSession) -> Bool {
  self.done
}

///|
pub fn ImportSession::peek_error(self : ImportSession) -> String? {
  self.error
}

///|
pub fn ImportSession::take_error(self : ImportSession) -> String? {
  let e = self.error
  self.error = None
  e
}

///| DanmakuBundle 字段级编码：repeated/singular 消息逐条写 tag+len+payload。

///|
/// 不依赖整包 write，字段顺序固定为 proto 声明顺序。
fn encode_bundle(bundle : @v3.DanmakuBundle) -> Result[Bytes, String] {
  let r : Result[Bytes, Error] = Ok(encode_bundle_raise(bundle)) catch {
    e => Err(e)
  }
  match r {
    Ok(b) => Ok(b)
    Err(e) => Err("DanmakuBundle 编码失败: \{e}")
  }
}

///|
fn encode_bundle_raise(bundle : @v3.DanmakuBundle) -> Bytes raise {
  let buf : Buffer = Buffer()
  let tmp : Buffer = Buffer()
  for r in bundle.records {
    write_msg_field(buf, tmp, 1, r)
  }
  for o in bundle.origins {
    write_msg_field(buf, tmp, 2, o)
  }
  for l in bundle.origin_links {
    write_msg_field(buf, tmp, 3, l)
  }
  for a in bundle.attachments {
    write_msg_field(buf, tmp, 4, a)
  }
  for s in bundle.weight_signals {
    write_msg_field(buf, tmp, 5, s)
  }
  for rel in bundle.relations {
    write_msg_field(buf, tmp, 6, rel)
  }
  for m in bundle.merge_groups {
    write_msg_field(buf, tmp, 7, m)
  }
  match bundle.header {
    Some(h) => write_msg_field(buf, tmp, 8, h)
    None => ()
  }
  match bundle.preservation {
    Some(p) => write_msg_field(buf, tmp, 9, p)
    None => ()
  }
  match bundle.dedupe_report {
    Some(d) => write_msg_field(buf, tmp, 10, d)
    None => ()
  }
  for meta in bundle.origin_metas {
    write_msg_field(buf, tmp, 11, meta)
  }
  buf.to_bytes()
}

///|
fn[T : @lib.Write] write_msg_field(
  buf : Buffer,
  tmp : Buffer,
  field : Int32,
  msg : T,
) -> Unit raise {
  tmp.reset()
  msg.write(tmp)
  let payload = tmp.to_bytes()
  buf.write_byte(((field << 3) | 2).to_byte())
  @wire.write_varint(buf, payload.length().to_uint64())
  buf.write_bytesview(payload[:])
}
