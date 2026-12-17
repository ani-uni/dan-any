// FRAMES 流式内核（同步、target-neutral）。
//
// 目标：让「读入 → 解压 → 识别 → 解析 → 去重 → 输出」各阶段解耦，供流式播放器
// 逐条消费 DanmakuRecord。Whole 导入在 core/import_session，本包只处理 FRAMES。
//
// 本包保持同步、target-neutral：native / js / wasm / wasm-gc 共用同一份实现。
//
// 内存特征（诚实说明）：非 gzip 输入按块读入并增量解压，不保留原始压缩块；
// gzip 为检测多成员拼接会保留整块压缩流并在 finish 时做一次整块 gunzip 复核
// （峰值额外约 2×压缩 + 1×解压）。但当前
// adapter.import_bytes 仍要求完整 Bytes、去重保留「最后胜出」语义需要整批记录，
// 因此 normalize/解析/去重/帧缓冲仍与解压后大小线性相关。本阶段降低的是常数倍，
// 尚未实现真正的 O(块大小) 驻留；ByteSink trait 已就位，后续 adapter 流式化可接入。
//
// 交换格式：length-delimited protobuf 帧（varint 长度 + DanmakuRecord）。
// 帧以分块队列输出，pull 按块取走，不反复复制已累积内容。

///|
/// 同步分块输入源。宿主每驱动一次返回一块；None 表示 EOF。
pub(all) struct ChunkSource {
  pull : () -> Bytes?
}

///|
/// 同步分块输出汇。
pub(open) trait ByteSink {
  fn write(self : Self, bytes : Bytes) -> Unit
}

///|
/// 内存输出汇：测试与小结果使用；大结果请用文件/流式宿主汇。
pub(all) struct MemorySink {
  mut chunks : Array[Bytes]
}

///|
pub fn MemorySink::new() -> Self {
  { chunks: [], }
}

///|
pub impl ByteSink for MemorySink with fn write(self : MemorySink, bytes : Bytes) -> Unit {
  if bytes.length() > 0 {
    self.chunks.push(bytes)
  }
}

///|
pub fn MemorySink::concat(self : Self) -> Bytes {
  let buf : Buffer = Buffer()
  for c in self.chunks {
    buf.write_bytesview(c[:])
  }
  buf.to_bytes()
}

///|
/// 流式内核配置（Import Session FRAMES 模式，ABI OP_IMPORT_OPEN 的 payload）。
pub(all) struct StreamConfig {
  adapter_id : String
  source_hint_filename : String?
  codec_hint : @parserproto.Codec?
  /// 分块大小（字节）。0 表示使用默认值 64 KiB。
  chunk_size : Int32
  /// 外部已持久化去重键（跨批次过滤）。
  seen_strict : Array[String]
  seen_content : Array[String]
  /// 作业序号：并行编排器用它保证 ID 命名空间与输出顺序确定。
  job_index : Int32
  /// 禁用逐条流式路径（非标准组件/测试 mock 使用）。
  disable_record_stream : Bool
  /// 禁用流式批内去重（宿主保证无重复时可开启，避免 seen 键集合线性驻留）。
  disable_stream_dedupe : Bool
  /// 输入总字节数（0=未知）；进度上报用。
  total_bytes : Int64
}

///|
pub fn StreamConfig::default(adapter_id : String) -> Self {
  {
    adapter_id,
    source_hint_filename: None,
    codec_hint: None,
    chunk_size: 0,
    seen_strict: [],
    seen_content: [],
    job_index: 0,
    disable_record_stream: false,
    disable_stream_dedupe: false,
    total_bytes: 0L,
  }
}

///|
/// 流式解压器；Passthrough 表示不压缩。
enum Inflater {
  Passthrough
  Gzip(@gzip.Reader)
  Zlib(@zlib.Reader)
  Deflate(@deflate.Reader)
  Brotli(@brotli.Reader)
}

///|
/// 创建带 registry/idp 的会话（逐条流式路径需要；整块路径可传 None）。
pub fn StreamSession::new_with_context(
  config : StreamConfig,
  registry : @adapter_api.Registry,
  idp : &@identity.RecordIdProvider,
) -> Self {
  let s = StreamSession::new(config)
  s.record_registry = Some(registry)
  s.record_idp = Some(idp)
  s
}

///|
/// 会话状态。pub(all) 便于 ABI 层把 handle 映射到会话表。
pub(all) struct StreamSession {
  config : StreamConfig
  mut inflater : Inflater?
  mut normalized : Buffer
  mut finished : Bool
  mut output : Array[Bytes]
  mut output_offset : Int32
  mut error : String?
  mut record_count : Int32
  /// 是否在 push 阶段已产出过记录帧（finish 的“已流式处理”判定，与可被处理器调整的 record_count 解耦）。
  mut emitted_records : Bool
  /// codec 判定前暂存的前缀（最多 2 字节；首块不足 2 字节时跨块合并）。
  mut pending_prefix : Buffer
  /// gzip 多成员修正：仅 gzip 时保留压缩字节。
  mut compressed_gzip : Buffer
  mut is_gzip : Bool
  /// 逐条流式路径：由调用方在 OPEN 时注入的 registry/idp（可为 None）。
  mut record_registry : @adapter_api.Registry?
  mut record_idp : &@identity.RecordIdProvider?
  /// 流式去重键集合（O(唯一键)，非 O(文件大小)）。
  mut seen_strict : Map[String, Bool]
  mut seen_content : Map[String, Bool]
  /// 输出汇：在 finish 期间逐块排空输出帧（CLI 设置）。
  mut output_sink : ((Bytes) -> Unit)?
  /// ASS 载体特化：缓存 [Script Info]/[V4+ Styles]/Format 行，逐行重建时保留样式。
  mut ass_header : String
  /// ABI 会话 handle（用于宿主字节存储注册）。
  mut handle : UInt32
  /// 进度：已读输入字节数。
  mut read_bytes : Int64
  /// 进度回调：每块输入后调用（宿主可节流）。
  mut progress_callback : ((Int64, Int64) -> Unit)?
}

///|
pub fn StreamSession::new(config : StreamConfig) -> Self {
  {
    config,
    inflater: None,
    normalized: Buffer(),
    finished: false,
    output: [],
    output_offset: 0,
    error: None,
    record_count: 0,
    emitted_records: false,
    pending_prefix: Buffer(),
    compressed_gzip: Buffer(),
    is_gzip: false,
    record_registry: None,
    record_idp: None,
    seen_strict: {
      let m : Map[String, Bool] = Map([])
      for k in config.seen_strict {
        m[k] = true
      }
      m
    },
    seen_content: {
      let m : Map[String, Bool] = Map([])
      for k in config.seen_content {
        m[k] = true
      }
      m
    },
    output_sink: None,
    ass_header: "[Script Info]\nPlayResX: 1920\nPlayResY: 1080\n\n[Events]\nFormat: Layer, Start, End, Style, Name, MarginL, MarginR, MarginV, Effect, Text\n",
    handle: 0U,
    read_bytes: 0L,
    progress_callback: None,
  }
}

///|
/// 写一帧：varint(len) + protobuf message bytes（复用 core/wire 帧编码）。
fn write_frame(buf : Buffer, msg : @v3.DanmakuRecord) -> Unit {
  let tmp : Buffer = Buffer()
  let r : Result[Unit, String] = try {
    msg.write(tmp)
    Ok(())
  } catch {
    e => Err("帧编码失败: \{e}")
  }
  match r {
    Err(_) => ()
    Ok(_) => @wire.encode_length_delimited_frame(buf, tmp.to_bytes())
  }
}

///|
/// 读一帧：返回 (record, 已消费字节数)；缓冲不足返回 None。
fn read_frame(bytes : Bytes, start : Int32) -> (@v3.DanmakuRecord, Int32)? {
  let mut pos = start
  let mut len = 0U
  let mut shift = 0
  let mut done = false
  while pos < bytes.length() && !done {
    let b = bytes[pos].to_int()
    len = len | ((b & 0x7F).reinterpret_as_uint() << shift)
    pos += 1
    if (b & 0x80) == 0 {
      done = true
    } else {
      shift += 7
      if shift > 35 {
        return None
      }
    }
  }
  if !done {
    return None
  }
  let n = len.reinterpret_as_int()
  if n < 0 || pos + n > bytes.length() {
    return None
  }
  let arrbuf : Buffer = Buffer()
  arrbuf.write_bytesview(bytes[pos:pos + n])
  let msg = @v3.DanmakuRecord::read(
    @lib.BytesReader::from_bytes(arrbuf.to_bytes()),
  ) catch {
    _ => return None
  }
  Some((msg, pos + n))
}

///|
fn new_inflater(codec : @parserproto.Codec) -> Inflater {
  match codec {
    @parserproto.CODEC_GZIP => Inflater::Gzip(@gzip.Reader::new())
    @parserproto.CODEC_ZLIB => Inflater::Zlib(@zlib.Reader::new())
    @parserproto.CODEC_DEFLATE => Inflater::Deflate(@deflate.Reader::new())
    @parserproto.CODEC_BROTLI => Inflater::Brotli(@brotli.Reader::new())
    _ => Inflater::Passthrough
  }
}

///|
/// 文件名 codec 提示（委托 core/parser，保持单一判定口径）。
fn codec_from_filename(name : String?) -> @parserproto.Codec {
  @parser.codec_from_filename(name)
}

///|
/// resolve：显式 hint > 文件名 > 魔数（委托 core/parser）。
fn resolve_codec(bytes : Bytes, config : StreamConfig) -> @parserproto.Codec {
  @parser.resolve_codec_from_hint_and_bytes(
    bytes,
    config.codec_hint,
    config.source_hint_filename,
  )
}

///| gzip 单块解压；错误写入会话。

///| 注意：moonzip 的 gzip.Reader 只解一个成员；多成员 gzip（cat a.gz b.gz）

///|
/// 的后续成员会被库忽略。这是已知限制（parser.decompress 同样如此）。
fn StreamSession::feed_gzip(
  self : StreamSession,
  r : @gzip.Reader,
  chunk : Bytes,
) -> Unit {
  let res : Result[Unit, String] = try {
    self.normalized.write_bytesview(r.push(chunk[:])[:])
    Ok(())
  } catch {
    e => Err("gzip 解压失败: \{e}")
  }
  match res {
    Err(e) => self.error = Some(e)
    Ok(_) => ()
  }
}

///|
fn StreamSession::feed_zlib(
  self : StreamSession,
  r : @zlib.Reader,
  chunk : Bytes,
) -> Unit {
  let res : Result[Unit, String] = try {
    self.normalized.write_bytesview(r.push(chunk[:])[:])
    Ok(())
  } catch {
    e => Err("zlib 解压失败: \{e}")
  }
  match res {
    Err(e) => self.error = Some(e)
    Ok(_) => ()
  }
}

///|
fn StreamSession::feed_deflate(
  self : StreamSession,
  r : @deflate.Reader,
  chunk : Bytes,
) -> Unit {
  let res : Result[Unit, String] = try {
    self.normalized.write_bytesview(r.push(chunk[:])[:])
    Ok(())
  } catch {
    e => Err("deflate 解压失败: \{e}")
  }
  match res {
    Err(e) => self.error = Some(e)
    Ok(_) => ()
  }
}

///|
fn StreamSession::feed_brotli(
  self : StreamSession,
  r : @brotli.Reader,
  chunk : Bytes,
) -> Unit {
  let res : Result[Unit, String] = try {
    self.normalized.write_bytesview(r.push(chunk[:])[:])
    Ok(())
  } catch {
    e => Err("brotli 解压失败: \{e}")
  }
  match res {
    Err(e) => self.error = Some(e)
    Ok(_) => ()
  }
}

///|
/// 把单块喂给 inflater，产出的解压字节追加到 normalized。
fn StreamSession::feed(self : StreamSession, chunk : Bytes) -> Unit {
  match self.inflater {
    None => {
      let prefix = self.pending_prefix.to_bytes()
      let codec = if prefix.length() > 0 {
        resolve_codec(prefix, self.config)
      } else {
        @parserproto.CODEC_NONE
      }
      self.inflater = Some(new_inflater(codec))
      self.pending_prefix = Buffer()
      StreamSession::feed(self, prefix)
    }
    Some(inflater) =>
      match inflater {
        Passthrough => self.normalized.write_bytesview(chunk[:])
        Gzip(r) => StreamSession::feed_gzip(self, r, chunk)
        Zlib(r) => StreamSession::feed_zlib(self, r, chunk)
        Deflate(r) => StreamSession::feed_deflate(self, r, chunk)
        Brotli(r) => StreamSession::feed_brotli(self, r, chunk)
      }
  }
}

///|
/// 流式去重：调用 filter_by_keys 并把新键写回会话 seen 集合。
fn StreamSession::dedupe_stream(
  self : StreamSession,
  batch : @v3.DanmakuBundle,
) -> @v3.DanmakuBundle {
  if self.config.disable_stream_dedupe {
    return batch
  }
  // 轻量流式去重：单条 batch 直接提取键、查 seen、写回；避免 filter_by_keys
  // 每次都重建 origins/links/record_of 等 O(batch) 结构（流式下单 batch 仅 1 条）。
  let keys = @processing.extract_dedupe_keys(batch)
  let drop = if keys.strict.length() > 0 &&
    self.seen_strict.contains(keys.strict[0]) {
    true
  } else if keys.content.length() > 0 &&
    self.seen_content.contains(keys.content[0]) {
    true
  } else {
    false
  }
  if !drop {
    for k in keys.strict {
      self.seen_strict[k] = true
    }
    for k in keys.content {
      self.seen_content[k] = true
    }
    batch
  } else {
    Default::default()
  }
}

///| ASS 增量行流式：只解析完整行，保留尾部不完整行。

///|
/// 先缓存 [Script Info]/[V4+ Styles]/Format 行作为 envelope，逐 Dialogue 行输出帧。
fn StreamSession::drain_ass_lines(self : StreamSession) -> Unit {
  if self.config.disable_record_stream {
    return
  }
  if self.config.adapter_id != "dan_any.adapter.generic-ass" {
    return
  }
  let registry = match self.record_registry {
    Some(r) => r
    None => return
  }
  let idp = match self.record_idp {
    Some(i) => i
    None => return
  }
  let all = self.normalized.to_bytes()
  let mut last_nl = -1
  let mut i = 0
  while i < all.length() {
    if all[i] == b'\n' {
      last_nl = i
    }
    i += 1
  }
  if last_nl < 0 {
    return
  }
  let complete = all[:last_nl + 1]
  let tail = all[last_nl + 1:]
  let text = @utf8.decode(complete) catch { _ => return }
  // 首块时缓存真实 header（含 Style 定义与 Format 行）。
  if self.ass_header.has_prefix(
      "[Script Info]\nPlayResX: 1920\nPlayResY: 1080\n",
    ) {
    let hb : StringBuilder = StringBuilder()
    let mut found_fmt = false
    for raw in text.split("\n") {
      let line = raw.trim()
      if line.has_prefix("Dialogue:") || line.has_prefix("Comment:") {
        break
      }
      hb.write_string(line.to_owned())
      hb.write_char('\n')
      if line.has_prefix("Format:") {
        found_fmt = true
      }
    }
    if found_fmt {
      self.ass_header = hb.to_string()
    }
  }
  let adapter = match registry.get(self.config.adapter_id) {
    Some(a) => a
    None => return
  }
  let frames : Buffer = Buffer()
  let mut any = false
  for raw in text.split("\n") {
    let line = raw.trim()
    if line.has_prefix("Dialogue:") || line.has_prefix("Comment:") {
      let doc = "\{self.ass_header}\{line}\n"
      let parsed : Result[@v3.DanmakuBundle, Unit] = Ok(
        adapter.import_bytes(@utf8.encode(doc), idp),
      ) catch {
        _ => Err(())
      }
      match parsed {
        Ok(batch) => {
          let deduped = StreamSession::dedupe_stream(self, batch)
          for r in deduped.records {
            write_frame(frames, r)
          }
          self.record_count += deduped.records.length()
          if deduped.records.length() > 0 {
            self.emitted_records = true
          }
          any = true
        }
        Err(_) => () // 跳过单行解析失败，不终止整流
      }
    }
  }
  if any {
    self.append_output(frames.to_bytes())
  }
  let tailbuf : Buffer = Buffer()
  tailbuf.write_bytesview(tail)
  self.normalized = tailbuf
}

///|
/// 按 adapter 选择逐条记录配置；None 表示该载体需整份输入。
fn record_config_for(adapter_id : String) -> RecordStreamConfig? {
  match adapter_id {
    "dan_any.adapter.bili-xml" => Some(RecordStreamConfig::bili_xml())
    "dan_any.adapter.tucao-xml" => Some(RecordStreamConfig::bili_xml())
    "dan_any.adapter.iqiyi-xml" => Some(RecordStreamConfig::iqiyi_xml())
    _ => None
  }
}

///|
/// JSON 数组类 adapter（根或 envelope 内含顶层数组）。
fn is_json_adapter(adapter_id : String) -> Bool {
  adapter_id.contains("-json") || adapter_id == "dan_any.adapter.danuni-v2-json"
}

///| 通用 JSON 流式 drain：对完整顶层数组按元素切分并逐条输出。

///|
/// 输入不完整（数组未闭合）时不处理；下次 push 再试。
fn StreamSession::drain_json(self : StreamSession) -> Unit {
  if self.config.disable_record_stream {
    return
  }
  if !is_json_adapter(self.config.adapter_id) {
    return
  }
  let registry = match self.record_registry {
    Some(r) => r
    None => return
  }
  let idp = match self.record_idp {
    Some(i) => i
    None => return
  }
  let all = self.normalized.to_bytes()
  // 找第一个顶层 `[`（不要求闭合）。
  let mut bracket = -1
  let mut ins = false
  let mut esc = false
  let mut bi = 0
  while bi < all.length() && bracket < 0 {
    let b = all[bi]
    if ins {
      if esc {
        esc = false
      } else if b == b'\\' {
        esc = true
      } else if b == b'"' {
        ins = false
      }
    } else if b == b'"' {
      ins = true
    } else if b == b'[' {
      bracket = bi
    }
    bi += 1
  }
  if bracket < 0 {
    return
  }
  let adapter = match registry.get(self.config.adapter_id) {
    Some(a) => a
    None => {
      self.error = Some("JSON 流式：未注册的 adapter")
      return
    }
  }
  let pre : Buffer = Buffer()
  pre.write_bytesview(all[:bracket + 1])
  let pre_bytes = pre.to_bytes()
  // 根据 envelope 前缀中未闭合的 `{` / `[` 推导后缀（如 {"danmuku":[ → ]}）。
  let closers : Array[Byte] = [b']']
  let mut ci = 0
  while ci < bracket {
    let c = all[ci]
    if c == b'{' {
      closers.push(b'}')
    }
    ci += 1
  }
  // 逆序输出内部 `{` 的闭合符，数组 `]` 在最前。
  let suf_buf : Buffer = Buffer()
  suf_buf.write_byte(b']')
  let mut k = closers.length() - 1
  while k >= 1 {
    suf_buf.write_byte(closers[k])
    k -= 1
  }
  let suf_bytes = suf_buf.to_bytes()
  let frames : Buffer = Buffer()
  let mut pos = bracket + 1
  let mut any = false
  let mut carry = pos
  while pos < all.length() {
    while pos < all.length() &&
          (
            all[pos] == b' ' ||
            all[pos] == b'\n' ||
            all[pos] == b'\r' ||
            all[pos] == b'\t' ||
            all[pos] == b','
          ) {
      pos += 1
    }
    if pos >= all.length() || all[pos] == b']' {
      break
    }
    let elem_start = pos
    carry = elem_start
    let open = all[pos]
    if open != b'{' && open != b'[' {
      break
    }
    let close : Byte = if open == b'{' { b'}' } else { b']' }
    let mut depth = 0
    let mut q = false
    let mut e = false
    let mut complete = false
    while pos < all.length() {
      let c = all[pos]
      if q {
        if e {
          e = false
        } else if c == b'\\' {
          e = true
        } else if c == b'"' {
          q = false
        }
      } else if c == b'"' {
        q = true
      } else if c == open {
        depth += 1
      } else if c == close {
        depth -= 1
        if depth == 0 {
          pos += 1
          complete = true
          break
        }
      }
      pos += 1
    }
    if !complete {
      break
    } // 未完整：carry 指向元素起点，保留待下一块。
    let doc : Buffer = Buffer()
    doc.write_bytesview(pre_bytes[:])
    doc.write_bytesview(all[elem_start:pos])
    doc.write_bytesview(suf_bytes[:])
    let batch = adapter.import_bytes(doc.to_bytes(), idp) catch {
      err => {
        self.error = Some("JSON 逐条解析失败: \{err}")
        return
      }
    }
    let deduped = StreamSession::dedupe_stream(self, batch)
    for r in deduped.records {
      write_frame(frames, r)
    }
    self.record_count += deduped.records.length()
    if deduped.records.length() > 0 {
      self.emitted_records = true
    }
    any = true
    carry = pos
  }
  if any {
    self.append_output(frames.to_bytes())
  }
  // 无论是否解析出新元素，都保留 `[` + 从 carry 起的未处理字节。
  let rest : Buffer = Buffer()
  rest.write_bytesview(b"[")
  if carry < all.length() {
    rest.write_bytesview(all[carry:])
  }
  self.normalized = rest
}

///|
fn is_pb_adapter(adapter_id : String) -> Bool {
  adapter_id == "dan_any.adapter.bili-pb" ||
  adapter_id == "dan_any.adapter.bili-pb-bstar" ||
  adapter_id == "dan_any.adapter.bili-pb-command" ||
  adapter_id == "dan_any.adapter.danuni-v2-pb" ||
  adapter_id == "dan_any.adapter.tencent-pb" ||
  adapter_id == "dan_any.adapter.iqiyi-pb" ||
  adapter_id == "dan_any.adapter.xigua-pb" ||
  adapter_id == "dan_any.adapter.danuni-v3-bundle"
}

///| 逐条流式：在 push 阶段把 normalized 中的完整记录切出并解析输出，

///|
/// 只保留尾部未完成记录，防止内存随文件大小增长。
fn StreamSession::drain_records(self : StreamSession) -> Unit {
  if self.config.disable_record_stream {
    return
  }
  let cfg = match record_config_for(self.config.adapter_id) {
    Some(c) => c
    None => return
  }
  let registry = match self.record_registry {
    Some(r) => r
    None => return
  }
  let idp = match self.record_idp {
    Some(i) => i
    None => return
  }
  let all = self.normalized.to_bytes()
  let open = @utf8.encode(cfg.open_marker)
  let close = @utf8.encode(cfg.close_marker)
  let prefix = @utf8.encode(cfg.wrapper_prefix)
  let suffix = @utf8.encode(cfg.wrapper_suffix)
  let mut pos = 0
  let mut last_end = 0
  let frames : Buffer = Buffer()
  while pos < all.length() {
    let start = match find_bytes(all, pos, open) {
      Some(s) => s
      None => break
    }
    let end = match find_bytes(all, start, close) {
      Some(e) => e + close.length()
      None => break
    }
    let doc : Buffer = Buffer()
    doc.write_bytesview(prefix[:])
    doc.write_bytesview(all[start:end])
    doc.write_bytesview(suffix[:])
    let adapter = match registry.get(self.config.adapter_id) {
      Some(a) => a
      None => {
        self.error = Some("逐条解析：未注册的 adapter")
        return
      }
    }
    let batch = adapter.import_bytes(doc.to_bytes(), idp) catch {
      e => {
        self.error = Some("逐条解析失败: \{e}")
        return
      }
    }
    let deduped = StreamSession::dedupe_stream(self, batch)
    for r in deduped.records {
      write_frame(frames, r)
    }
    self.record_count += deduped.records.length()
    if deduped.records.length() > 0 {
      self.emitted_records = true
    }
    pos = end
    last_end = end
  }
  if last_end > 0 {
    self.append_output(frames.to_bytes())
    // 只保留最后一条不完整记录（从最后一个 <d 开始到末尾）。
    let rest : Buffer = Buffer()
    // 保留 last_end 之后的全部字节（可能是已完整但未解析的最后一条，或下一条的前缀）。
    rest.write_bytesview(all[last_end:])
    self.normalized = rest
  }
}

///|
fn find_bytes(bytes : Bytes, start : Int32, needle : Bytes) -> Int32? {
  let n = needle.length()
  if n == 0 {
    return None
  }
  let mut i = start
  while i + n <= bytes.length() {
    let mut ok = true
    for j in 0..<n {
      if bytes[i + j] != needle[j] {
        ok = false
        break
      }
    }
    if ok {
      return Some(i)
    }
    i += 1
  }
  None
}

///|
/// 喂入一块输入。可在任意字节边界切分；首块用于锁定 codec。
pub fn StreamSession::push(self : StreamSession, chunk : Bytes) -> Unit {
  if self.finished {
    self.error = Some("会话已结束，不能继续 push")
    return
  }
  if self.error is Some(_) {
    return
  }
  // 进度：每块输入后累加并上报（输入字节口径）。
  self.read_bytes += chunk.length().to_int64()
  match self.progress_callback {
    Some(cb) => cb(self.read_bytes, self.config.total_bytes)
    None => ()
  }
  match self.inflater {
    Some(_) => {
      if self.is_gzip {
        self.compressed_gzip.write_bytesview(chunk[:])
      }
      // SQLite：分块源在 push 阶段直接累积（DB 本身不可压缩，不重复驻留 normalized）。
      if self.config.adapter_id == "dan_any.adapter.animeko-sqlite" &&
        !self.config.disable_record_stream {
        // 宿主字节存储已注册时由宿主持有块；否则保留块供 CLI 之外的回退路径。
        if host_byte_store(self.handle) is None {
          self.compressed_gzip.write_bytesview(chunk[:])
        }
      } else {
        StreamSession::feed(self, chunk)
      }
      StreamSession::drain_records(self)
      StreamSession::drain_json(self)
      StreamSession::drain_ass_lines(self)
    }
    None => {
      // 尚未锁定 codec：累积前缀直到能判定（魔数需 2 字节；显式 hint / 文件名可立即判定）。
      let explicit = match self.config.codec_hint {
        Some(c) => c != @parserproto.CODEC_UNKNOWN
        None => false
      }
      let from_name = codec_from_filename(self.config.source_hint_filename) !=
        @parserproto.CODEC_UNKNOWN
      self.pending_prefix.write_bytesview(chunk[:])
      let prefix = self.pending_prefix.to_bytes()
      if explicit || from_name || prefix.length() >= 2 {
        let codec = resolve_codec(prefix, self.config)
        if codec == @parserproto.CODEC_GZIP {
          self.is_gzip = true
          self.compressed_gzip.write_bytesview(prefix[:])
        }
        self.inflater = Some(new_inflater(codec))
        // 回放暂存前缀后再喂当前块（当前块已在 prefix 中）。
        self.pending_prefix = Buffer()
        StreamSession::feed(self, prefix)
        // 首块也可能是完整记录（例如首块即含若干条 <d>）：锁定 codec 后立即按块 drain，
        // 保证“每次 PUSH 的记录各成一批”的语义与后续块一致。
        StreamSession::drain_records(self)
        StreamSession::drain_json(self)
        StreamSession::drain_ass_lines(self)
      }
    }
  }
}

///|
fn StreamSession::finish_gzip(self : StreamSession, r : @gzip.Reader) -> Unit {
  let res : Result[Unit, String] = try {
    self.normalized.write_bytesview(r.finish()[:])
    Ok(())
  } catch {
    e => Err("gzip 收尾失败: \{e}")
  }
  match res {
    Err(e) => self.error = Some(e)
    Ok(_) => ()
  }
}

///|
fn StreamSession::finish_zlib(self : StreamSession, r : @zlib.Reader) -> Unit {
  let res : Result[Unit, String] = try {
    self.normalized.write_bytesview(r.finish()[:])
    Ok(())
  } catch {
    e => Err("zlib 收尾失败: \{e}")
  }
  match res {
    Err(e) => self.error = Some(e)
    Ok(_) => ()
  }
}

///|
fn StreamSession::finish_deflate(
  self : StreamSession,
  r : @deflate.Reader,
) -> Unit {
  let res : Result[Unit, String] = try {
    self.normalized.write_bytesview(r.finish()[:])
    Ok(())
  } catch {
    e => Err("deflate 收尾失败: \{e}")
  }
  match res {
    Err(e) => self.error = Some(e)
    Ok(_) => ()
  }
}

///|
fn StreamSession::finish_brotli(
  self : StreamSession,
  r : @brotli.Reader,
) -> Unit {
  let res : Result[Unit, String] = try {
    self.normalized.write_bytesview(r.finish()[:])
    Ok(())
  } catch {
    e => Err("brotli 收尾失败: \{e}")
  }
  match res {
    Err(e) => self.error = Some(e)
    Ok(_) => ()
  }
}

///| 结束输入并执行解析 + 去重 + 帧输出。

///| 为保证「最后一条胜出 + 首次位置」语义，解析结果需在内存中完成去重；

///|
/// 但解压已增量完成（不保留原始块），输出以帧形式增量拉取。
pub fn StreamSession::finish(
  self : StreamSession,
  registry : @adapter_api.Registry,
  idp : &@identity.RecordIdProvider,
) -> Unit {
  if self.finished {
    return
  }
  self.finished = true
  if self.error is Some(_) {
    return
  }
  match self.inflater {
    None => ()
    Some(inflater) =>
      match inflater {
        Passthrough => ()
        Gzip(r) => StreamSession::finish_gzip(self, r)
        Zlib(r) => StreamSession::finish_zlib(self, r)
        Deflate(r) => StreamSession::finish_deflate(self, r)
        Brotli(r) => StreamSession::finish_brotli(self, r)
      }
  }
  if self.error is Some(_) {
    return
  }
  // 多成员 / 损坏 gzip：moonzip 的 Reader 只解一个成员且静默忽略后续字节。
  // 用 gunzip 复核整块输入：它对多成员（拼接流）会报 checksum/length 错误。
  // 单成员时用 gunzip 结果（与增量路径一致），失败则显式报错而非静默丢弃。
  if self.is_gzip {
    let whole = self.compressed_gzip.to_bytes()
    let full : Result[Bytes, String] = Ok(@gzip.gunzip(whole)) catch {
      e =>
        Err(
          "gzip 输入校验失败（可能是多成员拼接或损坏）: \{e}",
        )
    }
    match full {
      Err(e) => {
        self.error = Some(e)
        return
      }
      Ok(b) =>
        // 只在增量结果不完整（多成员已在上一步拒绝，此处 b 应等于增量结果）时修正。
        // 关键：不得用全量 b 覆盖 normalized 后再走逐条路径，否则记录重复输出。
        if b.length() != self.normalized.length() {
          self.normalized = Buffer()
          self.normalized.write_bytesview(b[:])
        }
    }
  }
  // SQLite 载体特化流式：分块源 + 有界缓存 + 逐行吐出。
  if !self.config.disable_record_stream {
    let sqlite_ok = StreamSession::stream_sqlite(self, registry, idp)
    if sqlite_ok {
      return
    }
    if self.error is Some(_) {
      return
    }
  }
  let adapter = match registry.get(self.config.adapter_id) {
    Some(a) => a
    None => {
      self.error = Some("未注册的 adapter: \{self.config.adapter_id}")
      return
    }
  }
  // 逐条流式路径：有明确记录边界的载体（目前 bili XML）按单条解析并立即输出帧，
  // 内存只保留一条记录对象，而非整个 DanmakuBundle。
  let record_cfg : RecordStreamConfig? = if self.config.disable_record_stream {
    None
  } else {
    record_config_for(self.config.adapter_id)
  }
  match record_cfg {
    Some(cfg) => {
      let normalized = self.normalized.to_bytes()
      let result = stream_records(
        normalized,
        self.config.adapter_id,
        cfg,
        registry,
        idp,
        fn(batch) {
          // 逐条 dedupe + 立即写帧（每条 batch 只有一条记录）。
          let deduped = StreamSession::dedupe_stream(self, batch)
          let frame_buf : Buffer = Buffer()
          for r in deduped.records {
            write_frame(frame_buf, r)
          }
          self.append_output(frame_buf.to_bytes())
          self.record_count += deduped.records.length()
          if deduped.records.length() > 0 {
            self.emitted_records = true
          }
        },
      )
      match result {
        Err(e) => {
          self.error = Some(e)
          return
        }
        Ok(n) =>
          if n > 0 || self.emitted_records {
            // 逐条路径已处理（可能在 push 阶段已输出），释放残留字节并返回。
            self.normalized = Buffer()
            return
          }
      }
    }
    None => ()
  }
  // JSON/ASS 流式路径：push 阶段已逐条输出，finish 不再整块重解析。
  if !self.config.disable_record_stream &&
    is_json_adapter(self.config.adapter_id) &&
    self.emitted_records {
    self.normalized = Buffer()
    return
  }
  // ASS 仅在 push 已处理且无尾部残留时跳过；尾部无换行的完整行需在 finish 处理。
  if !self.config.disable_record_stream &&
    self.config.adapter_id == "dan_any.adapter.generic-ass" &&
    self.emitted_records &&
    self.normalized.length() == 0 {
    return
  }
  // ASS 载体特化流式：逐 Dialogue/Comment 行解析（push 阶段已处理；此处仅兜底空输入）。
  if !self.config.disable_record_stream &&
    self.config.adapter_id == "dan_any.adapter.generic-ass" &&
    self.normalized.length() > 0 {
    let normalized = self.normalized.to_bytes()
    let result = stream_ass_lines(
      normalized,
      self.config.adapter_id,
      registry,
      idp,
      fn(batch) {
        let deduped = StreamSession::dedupe_stream(self, batch)
        let frame_buf : Buffer = Buffer()
        for r in deduped.records {
          write_frame(frame_buf, r)
        }
        self.record_count += deduped.records.length()
        if deduped.records.length() > 0 {
          self.emitted_records = true
        }
        self.append_output(frame_buf.to_bytes())
      },
    )
    match result {
      Ok(n) if n > 0 => {
        self.normalized = Buffer()
        return
      }
      _ => {
        // 尾部无法解析（截断/非法行）：帧可能已在 push 阶段输出，直接收尾，
        // 避免统一路径用空 batch 覆盖已累加的 record_count。
        self.normalized = Buffer()
        return
      }
    }
  }
  // PB 流式路径：尝试按 repeated 字段逐条解析；失败则回退整块。
  if !self.config.disable_record_stream && is_pb_adapter(self.config.adapter_id) {
    let normalized = self.normalized.to_bytes()
    let handled : Ref[Bool] = Ref(false)
    let result = stream_pb_records(
      normalized,
      self.config.adapter_id,
      registry,
      idp,
      fn(batch) {
        let deduped = StreamSession::dedupe_stream(self, batch)
        let frame_buf : Buffer = Buffer()
        for r in deduped.records {
          write_frame(frame_buf, r)
        }
        self.append_output(frame_buf.to_bytes())
        self.record_count += deduped.records.length()
        if deduped.records.length() > 0 {
          self.emitted_records = true
        }
        handled.val = true
      },
    )
    match result {
      Ok(n) if n > 0 =>
        if handled.val {
          self.normalized = Buffer()
          return
        }
      _ => ()
    }
  }
  // 统一流式入口：其它载体走有状态会话（按块累积）。
  let stream = @adapter_api.parse_stream(adapter)
  stream.push(self.normalized.to_bytes())
  let batch = stream.finish(idp) catch {
    e => {
      self.error = Some("解析失败: \{e}")
      return
    }
  }
  let deduped = StreamSession::dedupe_stream(self, batch)
  self.record_count = deduped.records.length()
  let frame_buf : Buffer = Buffer()
  for r in deduped.records {
    write_frame(frame_buf, r)
  }
  self.append_output(frame_buf.to_bytes())
}

///|
/// 追加一块输出帧数据（内部使用）。
fn StreamSession::append_output(self : StreamSession, bytes : Bytes) -> Unit {
  if bytes.length() > 0 {
    match self.output_sink {
      Some(sink) => sink(bytes)
      None => self.output.push(bytes)
    }
  }
}

///| 拉取一块输出帧流。max_bytes <= 0 表示拉走全部剩余。

///|
/// 分块队列避免每次 pull 全量复制（原实现为 O(n²)）。
pub fn StreamSession::pull(self : StreamSession, max_bytes : Int32) -> Bytes {
  if self.output.length() == 0 {
    return b""
  }
  let first = self.output[0]
  let remaining = first.length() - self.output_offset
  let take = if max_bytes <= 0 || max_bytes >= remaining {
    remaining
  } else {
    max_bytes
  }
  let partbuf : Buffer = Buffer()
  partbuf.write_bytesview(first[self.output_offset:self.output_offset + take])
  self.output_offset += take
  if self.output_offset >= first.length() {
    let rest : Array[Bytes] = []
    for i in 1..<self.output.length() {
      rest.push(self.output[i])
    }
    self.output = rest
    self.output_offset = 0
  }
  partbuf.to_bytes()
}

///|
/// 本次会话是否还有可拉取的输出。
pub fn StreamSession::has_output(self : StreamSession) -> Bool {
  self.output.length() > 0
}

///|
/// 输出帧队列当前块数（流式处理器用：PUSH/FINISH 前取快照，之后取回新增帧）。
pub fn StreamSession::output_chunk_count(self : StreamSession) -> Int32 {
  self.output.length()
}

///|
/// 取走 `marker` 之后追加的全部输出帧，返回拼接后的字节；`marker` 之前的帧保留。
/// 仅在 PUSH/FINISH 内同步调用（期间无 pull），此时新帧必然位于队列尾部。
pub fn StreamSession::take_output_since(
  self : StreamSession,
  marker : Int32,
) -> Bytes {
  if marker < 0 || marker >= self.output.length() {
    return b""
  }
  let buf : Buffer = Buffer()
  for i in marker..<self.output.length() {
    buf.write_bytesview(self.output[i][:])
  }
  let kept : Array[Bytes] = []
  for i in 0..<marker {
    kept.push(self.output[i])
  }
  self.output = kept
  if self.output.length() == 0 {
    self.output_offset = 0
  }
  buf.to_bytes()
}

///|
/// 追加一段已编码的输出帧（流式处理器回写插件结果用）。
pub fn StreamSession::append_frames(
  self : StreamSession,
  bytes : Bytes,
) -> Unit {
  self.append_output(bytes)
}

///|
/// 调整记录计数（流式处理器用插件输出条数替换本批原始条数时使用）。
pub fn StreamSession::adjust_record_count(
  self : StreamSession,
  delta : Int32,
) -> Unit {
  self.record_count += delta
}

///|
/// 把记录数组编码为 varint 帧流（流式处理器回写用）。
pub fn encode_record_frames(records : Array[@v3.DanmakuRecord]) -> Bytes {
  let buf : Buffer = Buffer()
  for r in records {
    write_frame(buf, r)
  }
  buf.to_bytes()
}

///|
/// 设置进度回调（输入字节口径，每块上报）。
pub fn StreamSession::set_progress_callback(
  self : StreamSession,
  cb : (Int64, Int64) -> Unit,
) -> Unit {
  self.progress_callback = Some(cb)
}

///|
/// 进度快照：(已读字节, 总字节)。
pub fn StreamSession::progress(self : StreamSession) -> (Int64, Int64) {
  (self.read_bytes, self.config.total_bytes)
}

///|
/// 设置输出汇（宿主在 finish 期间排空输出，避免帧缓冲累积）。
pub fn StreamSession::set_output_sink(
  self : StreamSession,
  sink : (Bytes) -> Unit,
) -> Unit {
  self.output_sink = Some(sink)
}

///|
/// 去重后记录数（OP_STREAM_FINISH 报告用）。
pub fn StreamSession::record_count(self : StreamSession) -> Int32 {
  self.record_count
}

///|
/// 已解压输入（诊断用）：测试用它验证分块解压与整块解压逐字节一致。
pub fn StreamSession::normalized_bytes(self : StreamSession) -> Bytes {
  self.normalized.to_bytes()
}

///|
/// 取走会话错误信息。
pub fn StreamSession::take_error(self : StreamSession) -> String? {
  let e = self.error
  self.error = None
  e
}

///|
/// 记录会话错误（流式处理器等宿主层回写；保留首个错误）。
pub fn StreamSession::set_error(self : StreamSession, message : String) -> Unit {
  match self.error {
    None => self.error = Some(message)
    Some(_) => ()
  }
}

///|
/// 只读查看会话错误（不清除）；用于每次 PUSH 前判断会话是否已中毒。
pub fn StreamSession::peek_error(self : StreamSession) -> String? {
  self.error
}

///| 从帧流 bytes 中读取完整记录，返回 (记录, 已消费字节数)。

///| 尾部不足一帧时不报错：调用方保留 `bytes[consumed:]` 与下一批拼接后再解码，

///|
/// 因此 `pull(max_bytes)` 切在帧中间也不会丢数据。
pub fn decode_frames_partial(
  bytes : Bytes,
) -> (Array[@v3.DanmakuRecord], Int32) {
  let out : Array[@v3.DanmakuRecord] = []
  let mut pos = 0
  while pos < bytes.length() {
    match read_frame(bytes, pos) {
      Some((rec, next)) => {
        out.push(rec)
        pos = next
      }
      None => break
    }
  }
  (out, pos)
}

///|
/// 一次性帧流解码（输入保证含完整帧）；不完整尾部被忽略。
pub fn decode_frames(bytes : Bytes) -> Array[@v3.DanmakuRecord] {
  let (out, _) = decode_frames_partial(bytes)
  out
}

///| SQLite 载体特化流式：分块源 + 有界缓存 + 逐行吐出。

///| 在 finish 时把已累积的压缩后字节按块喂入 ChunkedRangeSource，

///|
/// 打开 DB 后用 SqliteRowStream 逐行生成小 batch 并立即输出帧。
fn StreamSession::stream_sqlite(
  self : StreamSession,
  registry : @adapter_api.Registry,
  idp : &@identity.RecordIdProvider,
) -> Bool {
  ignore(registry)
  // ABI/WASM 有界路径：宿主字节存储已注册时，按需范围读 + 逐行吐出。
  let lookup_handle = if current_handle() != 0U {
    current_handle()
  } else {
    self.handle
  }
  let store_opt = host_byte_store(lookup_handle)

  match store_opt {
    None => {
      ignore(idp)
      false
    }
    Some(store) => {
      let emit = fn(batch : @v3.DanmakuBundle) {
        let deduped = StreamSession::dedupe_stream(self, batch)
        let frame_buf : Buffer = Buffer()
        for r in deduped.records {
          write_frame(frame_buf, r)
        }
        self.record_count += deduped.records.length()
        if deduped.records.length() > 0 {
          self.emitted_records = true
        }
        self.append_output(frame_buf.to_bytes())
      }
      match stream_sqlite_from_host(store, emit) {
        Ok(_) => true
        Err(e) => {
          self.error = Some("SQLite host store: \{e}")
          false
        }
      }
    }
  }
}
