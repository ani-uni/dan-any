// 统一导入会话（P0 Whole 兜底 + P1 逐 item 单遍解析）。
//
// 输入按块喂入。注册了 StreamingAdapter 的载体（当前 bili XML）在 push 阶段按
// CarrierSpec 切出完整 item，单遍映射到 BatchCollector；其余载体在 finish 时走
// adapter.import_bytes（Whole 兜底）。两条路径共用 collector 与字段级编码。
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
  ///| 确定性记录 ID 的时间种子（与宿主 created_at_ms 一致）。
  created_at_ms : Int64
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
  }
}

///| 导入会话状态。
pub(all) struct ImportSession {
  options : ImportOptions
  input : Buffer
  idp : @identity.DeterministicRecordIdProvider
  streaming : @import_contract.StreamingAdapter?
  mut output : Bytes
  mut output_pos : Int
  mut finished : Bool
  mut done : Bool
  mut record_count : Int
  mut error : String?
  // ---- 逐 item 单遍解析状态（未注册 StreamingAdapter 时保持为空）----
  mut pending : Bytes
  mut header_done : Bool
  mut ctx : @import_contract.ImportContext?
  mut collector : @import_contract.BatchCollector?
  mut abs_offset : Int
  mut item_index : Int
  mut force_whole : Bool
  mut codec_checked : Bool
  // ---- 增量解压（压缩输入的流式路径）----
  mut inflater : Inflater?
  mut raw_prefix : Buffer
  mut normalized : Buffer
  ///| PB 载体：push 阶段只扫记录边界报进度，finish 走整份权威解析。
  mut pb_scan_only : Bool
}

///| 增量解压器：与 core/stream 同口径，按块喂入、逐块产出。
enum Inflater {
  Passthrough
  Gzip(@gzip.Reader)
  Zlib(@zlib.Reader)
  Deflate(@deflate.Reader)
  Brotli(@brotli.Reader)
}

pub fn ImportSession::new(
  options : ImportOptions,
  streaming : @import_contract.StreamingAdapter?,
) -> Self {
  @progress.begin_import_session(
    options.adapter_id,
    options.job_index.reinterpret_as_uint(),
    options.total_bytes,
  )
  {
    options,
    input: Buffer(),
    idp: @identity.DeterministicRecordIdProvider::new(options.created_at_ms),
    streaming,
    output: Bytes::make(0, b'\x00'),
    output_pos: 0,
    finished: false,
    done: false,
    record_count: 0,
    error: None,
    pending: Bytes::make(0, b'\x00'),
    header_done: false,
    ctx: None,
    collector: None,
    abs_offset: 0,
    item_index: 0,
    force_whole: false,
    codec_checked: false,
    inflater: None,
    raw_prefix: Buffer(),
    normalized: Buffer(),
    pb_scan_only: false,
  }
}

///| 喂一块原始输入（压缩或未压缩，任意字节边界）。
pub fn ImportSession::push(self : ImportSession, chunk : Bytes) -> Unit {
  if self.finished {
    return
  }
  self.input.write_bytesview(chunk[:])
  match self.streaming {
    Some(adapter) if !self.force_whole => {
      ImportSession::feed(self, chunk)
      if !self.force_whole {
        ImportSession::process_streaming(self, adapter)
      }
    }
    _ => ()
  }
  @progress.report_current(self.input.length(), self.options.total_bytes.to_int())
}

///| 创建增量解压器。
fn new_inflater(codec : @parserproto.Codec) -> Inflater {
  match codec {
    @parserproto.CODEC_GZIP => Inflater::Gzip(@gzip.Reader::new())
    @parserproto.CODEC_ZLIB => Inflater::Zlib(@zlib.Reader::new())
    @parserproto.CODEC_DEFLATE => Inflater::Deflate(@deflate.Reader::new())
    @parserproto.CODEC_BROTLI => Inflater::Brotli(@brotli.Reader::new())
    _ => Inflater::Passthrough
  }
}

///| 判定 codec 是否已经可以锁定（显式 hint / 文件名可立即判定，否则等 2 字节魔数）。
fn ImportSession::codec_decidable(self : ImportSession) -> Bool {
  match self.options.codec_hint {
    Some(c) =>
      if c != @parserproto.CODEC_UNKNOWN && c != @parserproto.CODEC_NONE {
        return true
      }
    None => ()
  }
  match @parser.codec_from_hint(self.options.source_hint) {
    @parserproto.CODEC_UNKNOWN => ()
    @parserproto.CODEC_NONE => ()
    _ => return true
  }
  self.raw_prefix.length() >= 2
}

///| 把原始块喂给增量解压器，解压字节追加到 normalized + pending。
fn ImportSession::feed(self : ImportSession, chunk : Bytes) -> Unit {
  match self.inflater {
    None => {
      self.raw_prefix.write_bytesview(chunk[:])
      if !ImportSession::codec_decidable(self) {
        return
      }
      let prefix = self.raw_prefix.to_bytes()
      let codec = @parser.resolve_codec(
        prefix,
        self.options.codec_hint,
        self.options.source_hint,
      )
      self.inflater = Some(new_inflater(codec))
      self.raw_prefix = Buffer()
      ImportSession::feed_decompressed(self, prefix)
    }
    Some(_) => ImportSession::feed_decompressed(self, chunk)
  }
}

fn ImportSession::feed_decompressed(self : ImportSession, chunk : Bytes) -> Unit {
  let out = match self.inflater {
    None => chunk
    Some(Passthrough) => chunk
    Some(Gzip(r)) =>
      try r.push(chunk[:]) catch {
        e => {
          ImportSession::fail(self, "gzip 解压失败: \{e}")
          return
        }
      }
    Some(Zlib(r)) =>
      try r.push(chunk[:]) catch {
        e => {
          ImportSession::fail(self, "zlib 解压失败: \{e}")
          return
        }
      }
    Some(Deflate(r)) =>
      try r.push(chunk[:]) catch {
        e => {
          ImportSession::fail(self, "deflate 解压失败: \{e}")
          return
        }
      }
    Some(Brotli(r)) =>
      try r.push(chunk[:]) catch {
        e => {
          ImportSession::fail(self, "brotli 解压失败: \{e}")
          return
        }
      }
  }
  self.normalized.write_bytesview(out[:])
  self.pending = concat_bytes(self.pending, out)
}

///| 输入结束：把解压器剩余字节刷出（流式路径）。
fn ImportSession::flush_inflater(self : ImportSession) -> Unit {
  match self.inflater {
    None => {
      // 从未锁 codec：把 raw_prefix 当作 passthrough 直接处理。
      let rest = self.raw_prefix.to_bytes()
      self.raw_prefix = Buffer()
      if rest.length() > 0 {
        self.normalized.write_bytesview(rest[:])
        self.pending = concat_bytes(self.pending, rest)
      }
    }
    Some(Passthrough) => ()
    Some(Gzip(r)) => {
      let res : Result[Bytes, String] = try Ok(r.finish()) catch {
        e => Err("gzip 解压失败: \{e}")
      }
      ImportSession::absorb_flush(self, res)
    }
    Some(Zlib(r)) => {
      let res : Result[Bytes, String] = try Ok(r.finish()) catch {
        e => Err("zlib 解压失败: \{e}")
      }
      ImportSession::absorb_flush(self, res)
    }
    Some(Deflate(r)) => {
      let res : Result[Bytes, String] = try Ok(r.finish()) catch {
        e => Err("deflate 解压失败: \{e}")
      }
      ImportSession::absorb_flush(self, res)
    }
    Some(Brotli(r)) => {
      let res : Result[Bytes, String] = try Ok(r.finish()) catch {
        e => Err("brotli 解压失败: \{e}")
      }
      ImportSession::absorb_flush(self, res)
    }
  }
}

fn ImportSession::absorb_flush(self : ImportSession, res : Result[Bytes, String]) -> Unit {
  match res {
    Ok(out) => {
      self.normalized.write_bytesview(out[:])
      self.pending = concat_bytes(self.pending, out)
    }
    Err(e) => ImportSession::fail(self, e)
  }
}

///| 输入结束：解压 + 解析 + 输出。完成后用 pull 取结果。
pub fn ImportSession::finish(
  self : ImportSession,
  registry : @adapter_api.Registry,
) -> Unit {
  if self.finished {
    return
  }
  self.finished = true
  let raw = self.input.to_bytes()
  let mut pre_normalized : Bytes? = None
  match self.streaming {
    Some(adapter) if !self.force_whole => {
      if self.pb_scan_only {
        // PB 载体：push 只扫边界；这里刷出解压尾字节，走整份权威解析。
        ImportSession::flush_inflater(self)
        if self.error is Some(_) {
          return
        }
        pre_normalized = Some(self.normalized.to_bytes())
      } else {
        // push 阶段已按块增量解压；这里只需刷出剩余字节后收尾。
        ImportSession::finish_streaming(self, adapter)
        return
      }
    }
    _ => ()
  }
  @progress.enter_phase(@abiv1.PROGRESS_PHASE_DECODE, "")
  let normalized = match pre_normalized {
    Some(b) => b
    None => {
      let codec = @parser.resolve_codec(
        raw,
        self.options.codec_hint,
        self.options.source_hint,
      )
      match @parser.decompress(raw, codec) {
        Ok(b) => b
        Err(e) => {
          ImportSession::fail(self, "解压失败: \{e}")
          return
        }
      }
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
    raw,
    normalized,
  )
  let batch = { ..batch, attachments }
  self.record_count = batch.records.length()
  @progress.set_records_total(self.record_count)
  // 最终状态用记录口径：processed=total=记录数（阶段仍然 DONE）。
  @progress.report_current(self.record_count, self.record_count)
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

// ---------------------------------------------------------------------------
// 逐 item 单遍解析（P1）。

fn ImportSession::collector_or_new(self : ImportSession) -> @import_contract.BatchCollector {
  match self.collector {
    Some(c) => c
    None => {
      let c = @import_contract.BatchCollector::new()
      self.collector = Some(c)
      c
    }
  }
}

///| 从 pending 中切出完整 item 并交给适配器；不完整尾部留到下次 push/finish。
fn ImportSession::process_streaming(
  self : ImportSession,
  adapter : @import_contract.StreamingAdapter,
) -> Unit {
  if self.error is Some(_) {
    return
  }
  match (adapter.carrier)() {
    @import_contract.CarrierSpec::Whole => self.force_whole = true
    @import_contract.CarrierSpec::XmlItems(spec) => {
      let open = @utf8.encode(spec.open_marker)
      let close = @utf8.encode(spec.close_marker)
      if !self.header_done {
        match find_bytes(self.pending, 0, open) {
          None => return
          Some(pos) => {
            let header = slice_bytes(self.pending, 0, pos)
            match (adapter.parse_context)(header) {
              None => {
                self.error = Some("导入上下文解析失败")
                return
              }
              Some(ctx) => {
                let c = ImportSession::collector_or_new(self)
                for note in ctx.notes {
                  @import_contract.BatchSink::note(c, note)
                }
                self.ctx = Some(ctx)
                self.header_done = true
                self.pending = slice_bytes(self.pending, pos, self.pending.length())
                self.abs_offset = self.abs_offset + pos
                @progress.enter_phase(@abiv1.PROGRESS_PHASE_PARSE, "")
              }
            }
          }
        }
      }
      let ctx = match self.ctx {
        Some(c) => c
        None => return
      }
      let c = ImportSession::collector_or_new(self)
      while true {
        let open_pos = match find_bytes(self.pending, 0, open) {
          Some(p) => p
          None => break
        }
        let close_pos = match find_bytes(self.pending, open_pos, close) {
          Some(p) => p
          None => break
        }
        let end = close_pos + close.length()
        let item : @import_contract.ItemView = {
          bytes: slice_bytes(self.pending, open_pos, end),
          offset: self.abs_offset + open_pos,
          ordinal: self.item_index,
        }
        match (ctx.map_item)(item, self.idp, c) {
          Some(e) => {
            self.error = Some(e)
            return
          }
          None => ()
        }
        self.pending = slice_bytes(self.pending, end, self.pending.length())
        self.abs_offset = self.abs_offset + end
        self.item_index = self.item_index + 1
        @progress.report_current(self.abs_offset, self.options.total_bytes.to_int())
      }
    }
    @import_contract.CarrierSpec::JsonItems(spec) =>
      ImportSession::process_json_streaming(self, adapter, spec)
    @import_contract.CarrierSpec::LineItems(spec) =>
      ImportSession::process_line_streaming(self, adapter, spec)
    @import_contract.CarrierSpec::PbItems(spec) => {
      self.pb_scan_only = true
      ImportSession::process_pb_scan(self, spec)
    }
  }
}

///| PB 记录边界扫描：只推进进度，不产出记录（finish 走整份权威解析）。
fn ImportSession::process_pb_scan(
  self : ImportSession,
  spec : @import_contract.PbItemsSpec,
) -> Unit {
  let mut pos = 0
  let bytes = self.pending
  while pos < bytes.length() {
    let field_start = pos
    let tag = match read_varint(bytes, pos) {
      Some((v, next)) => {
        pos = next
        v
      }
      None => break
    }
    let field_no = (tag >> 3).reinterpret_as_int()
    let wire = (tag & 7U).reinterpret_as_int()
    match skip_pb_field(bytes, pos, wire) {
      Some(next) => {
        pos = next
        if spec.field_path.length() > 0 &&
          field_no == spec.field_path[0].reinterpret_as_int() &&
          wire == 2 {
          self.item_index = self.item_index + 1
          @progress.report_current(
            self.abs_offset + pos,
            self.options.total_bytes.to_int(),
          )
        }
      }
      None => {
        pos = field_start
        break
      }
    }
  }
  self.pending = slice_bytes(self.pending, pos, self.pending.length())
  self.abs_offset = self.abs_offset + pos
}

///| 读 varint（含 UInt 值 + 新位置）。
fn read_varint(bytes : Bytes, start : Int) -> (UInt, Int)? {
  let mut v = 0U
  let mut shift = 0
  let mut i = start
  while i < bytes.length() && shift < 64 {
    let b = bytes[i].to_int()
    v = v | ((b & 0x7F).reinterpret_as_uint() << shift)
    i += 1
    if (b & 0x80) == 0 {
      return Some((v, i))
    }
    shift += 7
  }
  None
}

///| 跳过 PB 字段值（wire type 已知），返回新位置。
fn skip_pb_field(bytes : Bytes, start : Int, wire : Int) -> Int? {
  match wire {
    0 => match read_varint(bytes, start) {
      Some((_, next)) => Some(next)
      None => None
    }
    1 => if start + 8 <= bytes.length() { Some(start + 8) } else { None }
    2 => match read_varint(bytes, start) {
      Some((len, next)) =>
        if next + len.reinterpret_as_int() <= bytes.length() {
          Some(next + len.reinterpret_as_int())
        } else {
          None
        }
      None => None
    }
    5 => if start + 4 <= bytes.length() { Some(start + 4) } else { None }
    _ => None
  }
}

///| 行载体（ASS 等）：header = 首个 marker 行之前的字节；item = marker 行整行。
fn ImportSession::process_line_streaming(
  self : ImportSession,
  adapter : @import_contract.StreamingAdapter,
  spec : @import_contract.LineItemsSpec,
) -> Unit {
  if self.error is Some(_) {
    return
  }
  if !self.header_done {
    match find_line_marker(self.pending, 0, spec.markers) {
      None => return
      Some(pos) => {
        let header = slice_bytes(self.pending, 0, pos)
        match (adapter.parse_context)(header) {
          None => {
            self.error = Some("导入上下文解析失败")
            return
          }
          Some(ctx) => {
            let c = ImportSession::collector_or_new(self)
            for note in ctx.notes {
              @import_contract.BatchSink::note(c, note)
            }
            self.ctx = Some(ctx)
            self.header_done = true
            self.pending = slice_bytes(self.pending, pos, self.pending.length())
            self.abs_offset = self.abs_offset + pos
            @progress.enter_phase(@abiv1.PROGRESS_PHASE_PARSE, "")
          }
        }
      }
    }
  }
  let ctx = match self.ctx {
    Some(c) => c
    None => return
  }
  let c = ImportSession::collector_or_new(self)
  while true {
    let start = match find_line_marker(self.pending, 0, spec.markers) {
      Some(p) => p
      None => break
    }
    let nl = match find_bytes(self.pending, start, b"\n") {
      Some(p) => p
      None => break
    }
    let item : @import_contract.ItemView = {
      bytes: slice_bytes(self.pending, start, nl),
      offset: self.abs_offset + start,
      ordinal: self.item_index,
    }
    match (ctx.map_item)(item, self.idp, c) {
      Some(e) => {
        self.error = Some(e)
        return
      }
      None => ()
    }
    self.pending = slice_bytes(self.pending, nl + 1, self.pending.length())
    self.abs_offset = self.abs_offset + nl + 1
    self.item_index = self.item_index + 1
    @progress.report_current(self.abs_offset, self.options.total_bytes.to_int())
  }
}

///| 找行首（行首或紧跟 `\n`）匹配任一 marker 的位置。
fn find_line_marker(bytes : Bytes, from : Int, markers : Array[String]) -> Int? {
  let mut best : Int? = None
  for m in markers {
    let pat = @utf8.encode(m)
    let mut search = from
    while true {
      let idx = match find_bytes(bytes, search, pat) {
        Some(i) => i
        None => break
      }
      let at_line_start = idx == 0 || bytes[idx - 1] == b'\n'
      if at_line_start {
        match best {
          Some(b) =>
            if idx < b {
              best = Some(idx)
            }
          None => best = Some(idx)
        }
        break
      }
      search = idx + 1
    }
  }
  best
}

///| JSON 载体：header = 首个 `[`（含）；item = 数组元素。
fn ImportSession::process_json_streaming(
  self : ImportSession,
  adapter : @import_contract.StreamingAdapter,
  spec : @import_contract.JsonItemsSpec,
) -> Unit {
  if self.error is Some(_) {
    return
  }
  if !self.header_done {
    match find_json_array_keyed(self.pending, spec.array_keys) {
      None => return
      Some(bracket) => {
        let header = slice_bytes(self.pending, 0, bracket + 1)
        match (adapter.parse_context)(header) {
          None => {
            self.error = Some("JSON 上下文解析失败")
            return
          }
          Some(ctx) => {
            let c = ImportSession::collector_or_new(self)
            for note in ctx.notes {
              @import_contract.BatchSink::note(c, note)
            }
            self.ctx = Some(ctx)
            self.header_done = true
            self.pending = slice_bytes(self.pending, bracket + 1, self.pending.length())
            self.abs_offset = self.abs_offset + bracket + 1
            @progress.enter_phase(@abiv1.PROGRESS_PHASE_PARSE, "")
          }
        }
      }
    }
  }
  let ctx = match self.ctx {
    Some(c) => c
    None => return
  }
  let c = ImportSession::collector_or_new(self)
  while true {
    let start = skip_json_sep(self.pending, 0)
    if start >= self.pending.length() {
      break
    }
    if self.pending[start] == b']' {
      break
    }
    let end = match json_item_end(self.pending, start) {
      Some(e) => e
      None => break
    }
    let item : @import_contract.ItemView = {
      bytes: slice_bytes(self.pending, start, end),
      offset: self.abs_offset + start,
      ordinal: self.item_index,
    }
    match (ctx.map_item)(item, self.idp, c) {
      Some(e) => {
        self.error = Some(e)
        return
      }
      None => ()
    }
    self.pending = slice_bytes(self.pending, end, self.pending.length())
    self.abs_offset = self.abs_offset + end
    self.item_index = self.item_index + 1
    @progress.report_current(self.abs_offset, self.options.total_bytes.to_int())
  }
}

///| 按候选键定位 item 数组；keys 为空时回退首个 `[`。
fn find_json_array_keyed(bytes : Bytes, keys : Array[String]) -> Int? {
  if keys.length() == 0 {
    return find_json_array(bytes)
  }
  let mut best : Int? = None
  for key in keys {
    match find_key_array(bytes, key) {
      Some(i) =>
        match best {
          Some(b) =>
            if i < b {
              best = Some(i)
            }
          None => best = Some(i)
        }
      None => ()
    }
  }
  match best {
    Some(i) => Some(i)
    // Bare 数组形态：没有命中任何候选键时回退首个字符串外 `[`。
    None => find_json_array(bytes)
  }
}

///| 找 `"key"` 后紧跟 `:` / `[` 的数组起点。
fn find_key_array(bytes : Bytes, key : String) -> Int? {
  let pat = @utf8.encode("\"" + key + "\"")
  let mut from = 0
  while true {
    let idx = match find_bytes(bytes, from, pat) {
      Some(i) => i
      None => return None
    }
    let mut j = idx + pat.length()
    while j < bytes.length() && is_json_ws(bytes[j]) {
      j += 1
    }
    if j < bytes.length() && bytes[j] == b':' {
      j += 1
      while j < bytes.length() && is_json_ws(bytes[j]) {
        j += 1
      }
      if j < bytes.length() && bytes[j] == b'[' {
        return Some(j)
      }
    }
    from = idx + 1
  }
  None
}

fn is_json_ws(c : Byte) -> Bool {
  c == b' ' || c == b'\n' || c == b'\r' || c == b'\t'
}

///| 首个字符串外的 `[`。
fn find_json_array(bytes : Bytes) -> Int? {
  let mut ins = false
  let mut esc = false
  let mut i = 0
  while i < bytes.length() {
    let c = bytes[i]
    if ins {
      if esc {
        esc = false
      } else if c == b'\\' {
        esc = true
      } else if c == b'"' {
        ins = false
      }
    } else if c == b'"' {
      ins = true
    } else if c == b'[' {
      return Some(i)
    }
    i += 1
  }
  None
}

fn skip_json_sep(bytes : Bytes, from : Int) -> Int {
  let mut i = from
  while i < bytes.length() {
    let c = bytes[i]
    if c == b' ' || c == b'\n' || c == b'\r' || c == b'\t' || c == b',' {
      i += 1
    } else {
      break
    }
  }
  i
}

///| 一个 JSON 值的结束下标（exclusive）；不完整返回 None。
fn json_item_end(bytes : Bytes, start : Int) -> Int? {
  if start >= bytes.length() {
    return None
  }
  let first = bytes[start]
  if first == b'{' || first == b'[' {
    let close : Byte = if first == b'{' { b'}' } else { b']' }
    let mut depth = 0
    let mut ins = false
    let mut esc = false
    let mut i = start
    while i < bytes.length() {
      let c = bytes[i]
      if ins {
        if esc {
          esc = false
        } else if c == b'\\' {
          esc = true
        } else if c == b'"' {
          ins = false
        }
      } else if c == b'"' {
        ins = true
      } else if c == first {
        depth += 1
      } else if c == close {
        depth -= 1
        if depth == 0 {
          return Some(i + 1)
        }
      }
      i += 1
    }
    None
  } else if first == b'"' {
    let mut esc = false
    let mut i = start + 1
    while i < bytes.length() {
      let c = bytes[i]
      if esc {
        esc = false
      } else if c == b'\\' {
        esc = true
      } else if c == b'"' {
        return Some(i + 1)
      }
      i += 1
    }
    None
  } else {
    let mut i = start
    while i < bytes.length() {
      let c = bytes[i]
      if c == b',' || c == b']' {
        return Some(i)
      }
      i += 1
    }
    Some(bytes.length())
  }
}

fn ImportSession::finish_streaming(
  self : ImportSession,
  adapter : @import_contract.StreamingAdapter,
) -> Unit {
  ImportSession::flush_inflater(self)
  if self.error is Some(_) {
    return
  }
  ImportSession::process_streaming(self, adapter)
  if self.error is Some(_) {
    return
  }
  let normalized = self.normalized.to_bytes()
  let c = ImportSession::collector_or_new(self)
  match self.ctx {
    Some(ctx) =>
      match ctx.finalize {
        Some(f) => f(normalized, c)
        None => ()
      }
    None => ()
  }
  if !self.header_done {
    match (adapter.parse_context)(self.pending) {
      None => {
        ImportSession::fail(self, "导入上下文解析失败")
        return
      }
      Some(ctx) => {
        for note in ctx.notes {
          @import_contract.BatchSink::note(c, note)
        }
        self.header_done = true
      }
    }
  }
  let batch = c.to_batch()
  @progress.enter_phase(@abiv1.PROGRESS_PHASE_DEDUPE, "")
  let batch = if self.options.dedupe {
    let (deduped, _) = @processing.import_dedupe(batch)
    deduped
  } else {
    batch
  }
  @progress.enter_phase(@abiv1.PROGRESS_PHASE_SERIALIZE, "")
  let raw = self.input.to_bytes()
  let attachments = ImportSession::apply_attachment_policy(
    self,
    batch.attachments,
    raw,
    normalized,
  )
  let batch = { ..batch, attachments }
  self.record_count = batch.records.length()
  @progress.set_records_total(self.record_count)
  @progress.report_current(self.record_count, self.record_count)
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

fn concat_bytes(a : Bytes, b : Bytes) -> Bytes {
  if a.length() == 0 {
    return b
  }
  if b.length() == 0 {
    return a
  }
  let buf : Buffer = Buffer()
  buf.write_bytesview(a[:])
  buf.write_bytesview(b[:])
  buf.to_bytes()
}

fn slice_bytes(bytes : Bytes, start : Int, end : Int) -> Bytes {
  Bytes::from_iter(bytes[start:end].to_array().iter())
}

fn find_bytes(bytes : Bytes, from : Int, needle : Bytes) -> Int? {
  let n = needle.length()
  if n == 0 || from < 0 || from + n > bytes.length() {
    return None
  }
  let mut i = from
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
