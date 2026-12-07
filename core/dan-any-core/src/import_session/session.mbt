// 统一导入会话：按块接收原始输入，finish 时整份解压/解析，输出完整 ImportBatch 或帧流。
//
// 进度：push 阶段按输入字节上报（DECODE/PARSE 阶段），finish 阶段推进
// DEDUPE/SERIALIZE，最终按记录口径收尾。历史逐 item 流式已删除：在本项目
// 的真实载体上它比 Whole 慢且不减少峰值内存，Whole 是唯一导入路径。
//
// 源附件策略：适配器历史上会把自己的输入整份塞进 attachments；会话统一剥离
// 「与原始/归一化输入完全相同的附件」，再按策略补一份（或不补）。

///| 会话输出模式。
pub(all) enum ImportOutputMode {
  Batch
  Frames
}

///| 源输入附件策略。
pub(all) enum ImportAttachmentPolicy {
  NoAttachment
  Original
  Normalized
}

///| 导入会话配置。
pub(all) struct ImportOptions {
  adapter_id : String
  output_mode : ImportOutputMode
  source_hint : @parserproto.SourceHint?
  codec_hint : @parserproto.Codec?
  job_index : Int
  total_bytes : Int64
  attachment : ImportAttachmentPolicy
  dedupe : Bool
  ///| 宿主提供的真实创建时间（毫秒）。仅供业务记录/时间语义使用，不参与 record ID。
  created_at_ms : Int64
  ///| 确定性 record ID 种子（通常由输入文件哈希派生）。仅此决定 record ID。
  seed : Int64
  ///| true 且 seed==0 时，finish 按原始输入字节哈希（@identity.seed_from_bytes）自动派生种子。
  ///| 显式 seed（含由 CLI/client 传入的哈希值）应关闭此项。
  auto_seed : Bool
}

pub fn ImportOptions::new(adapter_id : String) -> Self {
  {
    adapter_id,
    output_mode: ImportOutputMode::Batch,
    source_hint: None,
    codec_hint: None,
    job_index: 0,
    total_bytes: 0L,
    attachment: ImportAttachmentPolicy::NoAttachment,
    dedupe: false,
    created_at_ms: 0L,
    seed: 0L,
    auto_seed: false,
  }
}

///| 导入会话状态。
pub(all) struct ImportSession {
  mut options : ImportOptions
  input : Buffer
  mut idp : @identity.DeterministicRecordIdProvider
  mut output : Bytes
  mut output_pos : Int
  mut finished : Bool
  mut done : Bool
  mut record_count : Int
  mut error : String?
  /// FINISH 解析后暂存的 batch；job 模式下由 postprocess 分片消费。
  mut pending_batch : @v3.ImportBatch?
  /// 附件策略需要的原始/归一化字节。
  mut pending_raw : Bytes
  mut pending_normalized : Bytes
}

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
    pending_batch: None,
    pending_raw: Bytes::make(0, b'\x00'),
    pending_normalized: Bytes::make(0, b'\x00'),
  }
}

///| 喂一块原始输入（压缩或未压缩，任意字节边界）。
pub fn ImportSession::push(self : ImportSession, chunk : Bytes) -> Unit {
  if self.finished {
    return
  }
  self.input.write_bytesview(chunk[:])
  @progress.enter_phase(@abiv1.PROGRESS_PHASE_DECODE, "")
  // 不在此处推进主进度：输入读取很快，真正耗时的解析在 finish。让 PARSE 阶段
  // 的 import 批次计数成为唯一主进度，避免“字节跑满后卡住等解析”。
}

///| 解析本次会话的最终 record ID 种子：auto_seed 且显式 seed 为 0 时按输入字节哈希派生。
///| 幂等（派生后 seed 非 0）；ABI 宿主需在 finish 前取得它以构造组件 Registry。
pub fn ImportSession::resolve_seed(self : ImportSession) -> Int64 {
  self.derive_auto_seed(self.input.to_bytes())
  self.options.seed
}

///|
fn ImportSession::derive_auto_seed(self : ImportSession, raw : Bytes) -> Unit {
  if self.options.auto_seed && self.options.seed == 0L {
    let derived = @identity.seed_from_bytes(raw)
    self.options = { ..self.options, seed: derived }
    self.idp = @identity.DeterministicRecordIdProvider::new(derived)
  }
}

///| 输入结束：解压 + 解析 + 输出。完成后用 pull 取结果。
///| 默认一次跑完；job 模式下调用方改用 finish_parse + postprocess。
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
  let codec = @parser.resolve_codec(raw, self.options.codec_hint, self.options.source_hint)
  @progress.enter_phase(@abiv1.PROGRESS_PHASE_DECODE, "")
  let normalized = match @parser.decompress(raw, codec) {
    Ok(b) => b
    Err(e) => {
      ImportSession::fail(self, "解压失败: \{e}")
      return
    }
  }
  @progress.enter_phase(@abiv1.PROGRESS_PHASE_PARSE, "")
  let adapter = match registry.get(self.options.adapter_id) {
    Some(a) => a
    None => {
      ImportSession::fail(self, "未注册的 adapter: \{self.options.adapter_id}")
      return
    }
  }
  let batch = try adapter.import_bytes(normalized, self.idp) catch {
    e => {
      ImportSession::fail(self, "解析失败: \{e}")
      return
    }
  }
  self.pending_batch = Some(batch)
  self.pending_raw = raw
  self.pending_normalized = normalized
}

///| 默认一次跑完：解析 + 后处理。
pub fn ImportSession::finish(
  self : ImportSession,
  registry : @adapter_api.Registry,
) -> Unit {
  self.finish_parse(registry)
  self.postprocess()
}

///| FINISH 的后处理：去重 + 附件策略 + 编码。job 模式下按片推进（进度口径：去重/序列化）。
pub fn ImportSession::postprocess(self : ImportSession) -> Unit {
  let batch = match self.pending_batch {
    Some(b) => b
    None => {
      ImportSession::fail(self, "导入尚未解析")
      return
    }
  }
  @progress.enter_phase(@abiv1.PROGRESS_PHASE_DEDUPE, "")
  let batch = if self.options.dedupe {
    let (deduped, _) = @processing.import_dedupe(batch)
    deduped
  } else {
    batch
  }
  @progress.enter_phase(@abiv1.PROGRESS_PHASE_SERIALIZE, "")
  let attachments = ImportSession::apply_attachment_policy(
    self,
    batch.attachments,
    self.pending_raw,
    self.pending_normalized,
  )
  let batch = { ..batch, attachments }
  self.record_count = batch.records.length()
  // 主进度由 adapter 解析循环里的 begin_import_batch/report_advance 驱动；
  // 这里不再提前 report_current(N,N)，保证 100% 与解析完成同步。
  let encoded = match self.options.output_mode {
    ImportOutputMode::Batch => encode_batch(batch)
    ImportOutputMode::Frames => encode_frames(batch.records)
  }
  match encoded {
    Ok(bytes) => {
      self.output = bytes
      self.output_pos = 0
      self.done = true
      @progress.finish_run()
    }
    Err(e) => ImportSession::fail(self, e)
  }
}

fn ImportSession::fail(self : ImportSession, message : String) -> Unit {
  self.error = Some(message)
  self.done = false
  @progress.abort_run(message)
}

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
      out.push({
        sha256: Bytes::from_array(@crypto.sha256(raw)),
        data: raw,
      })
    ImportAttachmentPolicy::Normalized =>
      out.push({
        sha256: Bytes::from_array(@crypto.sha256(normalized)),
        data: normalized,
      })
  }
  out
}

///| 拉取输出；max_bytes <= 0 表示拉走全部剩余。
pub fn ImportSession::pull(self : ImportSession, max_bytes : Int) -> Bytes {
  let total = self.output.length()
  if self.output_pos >= total {
    return Bytes::make(0, b'\x00')
  }
  let end = if max_bytes > 0 && self.output_pos + max_bytes < total {
    self.output_pos + max_bytes
  } else {
    total
  }
  let chunk = Bytes::from_iter(self.output[self.output_pos:end].to_array().iter())
  self.output_pos = end
  chunk
}

pub fn ImportSession::has_output(self : ImportSession) -> Bool {
  self.output_pos < self.output.length()
}

pub fn ImportSession::output_length(self : ImportSession) -> Int {
  self.output.length()
}

pub fn ImportSession::record_count(self : ImportSession) -> Int {
  self.record_count
}

pub fn ImportSession::is_done(self : ImportSession) -> Bool {
  self.done
}

pub fn ImportSession::peek_error(self : ImportSession) -> String? {
  self.error
}

pub fn ImportSession::take_error(self : ImportSession) -> String? {
  let e = self.error
  self.error = None
  e
}

///| ImportBatch 字段级编码：repeated/singular 消息逐条写 tag+len+payload。
///| 不依赖整包 write，字段顺序固定为 proto 声明顺序。
fn encode_batch(batch : @v3.ImportBatch) -> Result[Bytes, String] {
  let r : Result[Bytes, Error] = try Ok(encode_batch_raise(batch)) catch {
    e => Err(e)
  }
  match r {
    Ok(b) => Ok(b)
    Err(e) => Err("ImportBatch 编码失败: \{e}")
  }
}

fn encode_batch_raise(batch : @v3.ImportBatch) -> Bytes raise {
  let buf : Buffer = Buffer()
  for r in batch.records {
    write_field(buf, 1, encode_msg_raise(r))
  }
  for o in batch.origins {
    write_field(buf, 2, encode_msg_raise(o))
  }
  for l in batch.origin_links {
    write_field(buf, 3, encode_msg_raise(l))
  }
  for a in batch.attachments {
    write_field(buf, 4, encode_msg_raise(a))
  }
  match batch.preservation {
    Some(p) => write_field(buf, 5, encode_msg_raise(p))
    None => ()
  }
  for s in batch.weight_signals {
    write_field(buf, 6, encode_msg_raise(s))
  }
  for rel in batch.relations {
    write_field(buf, 7, encode_msg_raise(rel))
  }
  for m in batch.merge_groups {
    write_field(buf, 8, encode_msg_raise(m))
  }
  match batch.dedupe_report {
    Some(d) => write_field(buf, 9, encode_msg_raise(d))
    None => ()
  }
  buf.to_bytes()
}

fn[T : @lib.Write] encode_msg_raise(msg : T) -> Bytes raise {
  let tmp : Buffer = Buffer()
  msg.write(tmp)
  tmp.to_bytes()
}

fn write_field(buf : Buffer, field : Int, payload : Bytes) -> Unit {
  buf.write_byte(((field << 3) | 2).to_byte())
  write_varint(buf, payload.length().reinterpret_as_uint())
  buf.write_bytesview(payload[:])
}

///| record 帧流编码（varint 长度 + DanmakuRecord）。
fn encode_frames(records : Array[@v3.DanmakuRecord]) -> Result[Bytes, String] {
  let buf : Buffer = Buffer()
  for r in records {
    let tmp : Buffer = Buffer()
    let ok : Result[Unit, Error] = try {
      r.write(tmp)
      Ok(())
    } catch {
      e => Err(e)
    }
    match ok {
      Err(e) => return Err("记录编码失败: \{e}")
      Ok(_) => {
        let bytes = tmp.to_bytes()
        write_varint(buf, bytes.length().reinterpret_as_uint())
        buf.write_bytesview(bytes[:])
      }
    }
  }
  Ok(buf.to_bytes())
}

fn write_varint(buf : Buffer, v0 : UInt) -> Unit {
  let mut v = v0
  while v >= 0x80U {
    buf.write_byte(((v.reinterpret_as_int() & 0x7F) | 0x80).to_byte())
    v = v >> 7
  }
  buf.write_byte(v.reinterpret_as_int().to_byte())
}
