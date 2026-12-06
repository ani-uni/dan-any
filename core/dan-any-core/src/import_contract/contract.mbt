// 导入会话的载体契约（P1）。
//
// 适配器声明 carrier（item 边界）与 parse_context（文档级上下文）；核心扫描器把
// 每个完整 item 交给 ImportContext.map_item，跨 item 的累积由 BatchSink 实现负责。
// Whole 兜底（adapter.import_bytes）与逐 item 单遍解析共享同一份 BatchCollector，
// 保证两条路径的可比性。

///| XML item 边界。
pub(all) struct XmlItemsSpec {
  open_marker : String
  close_marker : String
}

///| 按行切分：item = 以任一 marker 开头的整行（含行内字节，不含行尾换行）。
pub(all) struct LineItemsSpec {
  markers : Array[String]
}

///| PB 记录边界扫描：field_path 为顶层（可嵌套）repeated message 字段号链。
///| 仅用于 PARSE 阶段进度；最终结果仍由整份 import_bytes 权威产出。
pub(all) struct PbItemsSpec {
  field_path : Array[UInt]
}

///| JSON item 数组定位。
pub(all) struct JsonItemsSpec {
  ///| 候选对象键（按最早出现取）；空 = 首个字符串外 `[`。
  array_keys : Array[String]
}

///| 载体扫描方式。
pub(all) enum CarrierSpec {
  ///| XML 风格：header = 首个 open_marker 之前的字节；item = open_marker 到
  ///| 其后首个 close_marker（含两端）。
  XmlItems(XmlItemsSpec)
  ///| JSON 风格：header = item 数组的 `[`（含）；item = 数组元素（对象/数组）。
  JsonItems(JsonItemsSpec)
  ///| 行风格（ASS 等）：header = 首个 marker 行之前的字节；item = marker 行整行。
  LineItems(LineItemsSpec)
  ///| PB repeated message：按字段号链扫记录边界用于进度；finish 走整份解析。
  PbItems(PbItemsSpec)
  ///| 不可增量：回退到 adapter.import_bytes 整块解析。
  Whole
}

///| 单个 item 的视图。
pub(all) struct ItemView {
  ///| item 原始字节（含 open/close 标记）。
  bytes : Bytes
  ///| item 在归一化输入中的绝对字节偏移（用于 ByteRange locator）。
  offset : Int
  ///| item 的全局序号（0 基，用于损失路径 [n] 与确定性 ID 顺序）。
  ordinal : Int
}

///| 适配器向批次累加器提交数据的接口。
pub(open) trait BatchSink {
  fn push_record(self : Self, record : @v3.DanmakuRecord) -> Unit
  fn push_origin(self : Self, origin : @v3.OriginRecord, link : @v3.OriginLink) -> Unit
  fn push_signal(self : Self, signal : @v3.WeightSignal) -> Unit
  fn push_loss(self : Self, loss : @v3.FieldLoss) -> Unit
  fn note(self : Self, message : String) -> Unit
  ///| 是否有 field_path 包含给定子串的损失（适配器保真判定用）。
  fn has_loss(self : Self, path_contains : String) -> Bool
}

///| 文档级导入上下文：notes 在首个 item 前写入；map_item 由适配器用解析后的
///| header 闭包实现，核心只负责在正确的绝对偏移/序号上调用。
pub(all) struct ImportContext {
  notes : Array[String]
  map_item : (ItemView, &@identity.RecordIdProvider, &BatchSink) -> String?
  ///| 输入结束时的文档级对账：用完整输入修正 doc 级 notes / 扩展（可选）。
  finalize : ((Bytes, BatchCollector) -> Unit)?
}

///| 仅进度载体：parse_context 返回空上下文（map_item 不会被调用）。
pub fn progress_only_context() -> ImportContext {
  {
    notes: [],
    map_item: fn(_item, _idp, _sink) { None },
    finalize: None,
  }
}

///| PB 进度载体的通用构造：按字段号链扫记录边界报进度，finish 走整份解析。
pub fn pb_streaming(field_path : Array[UInt]) -> StreamingAdapter {
  {
    carrier: fn() { CarrierSpec::PbItems({ field_path, }) },
    parse_context: fn(_header) { Some(progress_only_context()) },
  }
}

///| 适配器注册到 Registry 的流式能力。
pub(all) struct StreamingAdapter {
  carrier : () -> CarrierSpec
  ///| header 字节 → 上下文；None 表示头解析失败。
  parse_context : (Bytes) -> ImportContext?
}

///| 批次累加器：Whole 兜底与流式路径共用。
pub(all) struct BatchCollector {
  mut records : Array[@v3.DanmakuRecord]
  mut origins : Array[@v3.OriginRecord]
  mut links : Array[@v3.OriginLink]
  mut signals : Array[@v3.WeightSignal]
  mut losses : Array[@v3.FieldLoss]
  mut notes : Array[String]
}

pub fn BatchCollector::new() -> Self {
  {
    records: [],
    origins: [],
    links: [],
    signals: [],
    losses: [],
    notes: [],
  }
}

pub impl BatchSink for BatchCollector with fn push_record(
  self,
  record,
) -> Unit {
  self.records.push(record)
}

pub impl BatchSink for BatchCollector with fn push_origin(
  self,
  origin,
  link,
) -> Unit {
  self.origins.push(origin)
  self.links.push(link)
}

pub impl BatchSink for BatchCollector with fn push_signal(
  self,
  signal,
) -> Unit {
  self.signals.push(signal)
}

pub impl BatchSink for BatchCollector with fn push_loss(self, loss) -> Unit {
  self.losses.push(loss)
}

pub impl BatchSink for BatchCollector with fn note(self, message) -> Unit {
  self.notes.push(message)
}

///| 用另一批次整体替换内容（ASS raw 还原等需要整份重解析的场景）。
pub fn BatchCollector::replace_with(self : Self, batch : @v3.ImportBatch) -> Unit {
  self.records = batch.records
  self.origins = batch.origins
  self.links = batch.origin_links
  self.signals = batch.weight_signals
  self.losses = match batch.preservation {
    Some(p) => p.field_losses
    None => []
  }
  self.notes = match batch.preservation {
    Some(p) =>
      match p.note {
        Some(n) => {
          let out : Array[String] = []
          for line in n.split("\n") {
            out.push(line.to_owned())
          }
          out
        }
        None => []
      }
    None => []
  }
}

///| 用另一批次的 notes/losses 覆盖（保留 records/origins 等）。
pub fn BatchCollector::replace_preservation(
  self : Self,
  batch : @v3.ImportBatch,
) -> Unit {
  self.losses = match batch.preservation {
    Some(p) => p.field_losses
    None => []
  }
  self.notes = match batch.preservation {
    Some(p) =>
      match p.note {
        Some(n) => {
          let out : Array[String] = []
          for line in n.split("\n") {
            out.push(line.to_owned())
          }
          out
        }
        None => []
      }
    None => []
  }
}

pub fn BatchCollector::clear_preservation(self : Self) -> Unit {
  self.losses = []
  self.notes = []
}

pub impl BatchSink for BatchCollector with fn has_loss(
  self,
  path_contains,
) -> Bool {
  for l in self.losses {
    if l.field_path.contains(path_contains) {
      return true
    }
  }
  false
}

///| 产出 ImportBatch（attachments 默认空，由 import_session 按策略补源附件）。
pub fn BatchCollector::to_batch(self : BatchCollector) -> @v3.ImportBatch {
  let preservation : @v3.PreservationReport? = Some({
    field_losses: self.losses,
    note: Some(self.notes.join("\n")),
  })
  {
    records: self.records,
    origins: self.origins,
    origin_links: self.links,
    attachments: [],
    preservation,
    weight_signals: self.signals,
    relations: [],
    merge_groups: [],
    dedupe_report: None,
  }
}

// ---------------------------------------------------------------------------
// 通用 JSON item 上下文（平台 JSON 适配器共用）。
//
// prefix 为 `[`（含）之前的字节；suffix 由 prefix 中未闭合的 `{` 推导（如 `]}`）。
// 每个 item 复用 import_bytes(prefix + item + suffix)，再统一做：
// - 损失路径 [0] → [全局序号]
// - Ordinal locator → 全局序号
// - 去掉每个 mini 批次里重复的文档级 note，只把该 item 自己的 note 写入 sink。

pub fn json_context(
  prefix : Bytes,
  import_mini : (Bytes, &@identity.RecordIdProvider) -> @v3.ImportBatch?,
  drop_note : (String) -> Bool,
  rebase_origin : (@v3.OriginRecord, Int) -> @v3.OriginRecord,
  ///| 覆盖 mini-doc 的尾部（默认由 prefix 未闭合栈推导）；用于数组后还有 detect 必需键的载体。
  suffix_override~ : String? = None,
) -> ImportContext? {
  let n = prefix.length()
  if n == 0 || prefix[n - 1] != b'[' {
    return None
  }
  let stack : Array[Byte] = []
  let mut ins = false
  let mut esc = false
  let mut i = 0
  while i < n - 1 {
    let c = prefix[i]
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
    } else if c == b'{' {
      stack.push(b'}')
    } else if c == b'[' {
      stack.push(b']')
    } else if c == b'}' || c == b']' {
      if stack.length() > 0 && stack[stack.length() - 1] == c {
        ignore(stack.pop())
      }
    }
    i += 1
  }
  let suffix_buf : Buffer = Buffer()
  suffix_buf.write_byte(b']')
  let mut k = stack.length() - 1
  while k >= 0 {
    suffix_buf.write_byte(stack[k])
    k -= 1
  }
  let suffix = match suffix_override {
    Some(t) => @utf8.encode(t)
    None => suffix_buf.to_bytes()
  }
  let dummy = @identity.DeterministicRecordIdProvider::new(0L)
  let empty_doc = concat_parts([prefix, suffix])
  let context_notes : Array[String] = []
  // 部分适配器的 detect 不接受空数组；此时退化为「首个 item 的 note 即文档级 note」，
  // 靠 seen_notes 去重，后续 item 只补自己的 note。
  match import_mini(empty_doc, dummy) {
    Some(empty) => {
      for note in notes_of(empty) {
        if !drop_note(note) {
          context_notes.push(note)
        }
      }
    }
    None => ()
  }
  let seen_notes : Map[String, Bool] = Map([])
  for note in context_notes {
    seen_notes[note] = true
  }
  Some({
    notes: context_notes,
    map_item: fn(
      item : ItemView,
      idp : &@identity.RecordIdProvider,
      sink : &BatchSink,
    ) -> String? {
      let mini = concat_parts([prefix, item.bytes, suffix])
      let batch = match import_mini(mini, idp) {
        Some(b) => b
        None => return Some("JSON item 解析失败")
      }
      match batch.preservation {
        Some(p) =>
          for loss in p.field_losses {
            let path = if loss.field_path.has_prefix("[0]") {
              "[\{item.ordinal}]" + loss.field_path[3:].to_owned()
            } else {
              loss.field_path
            }
            sink.push_loss({ field_path: path, reason: loss.reason })
          }
        None => ()
      }
      for rec in batch.records {
        sink.push_record(rec)
      }
      for sig in batch.weight_signals {
        sink.push_signal(sig)
      }
      for o in batch.origins {
        let o2 = rebase_origin(o, item.ordinal)
        match rebased_link_for_origin(
          batch.origin_links,
          o.id,
          o2.id,
          item.ordinal,
        ) {
          Some(link) => sink.push_origin(o2, link)
          None => ()
        }
      }
      for note in notes_of(batch) {
        if !seen_notes.contains(note) && !drop_note(note) {
          seen_notes[note] = true
          let rebased_note = if note.has_prefix("[0]") {
            "[\{item.ordinal}]" + note[3:].to_owned()
          } else {
            note
          }
          sink.note(rebased_note)
        }
      }
      None
    },
    finalize: Some(fn(full : Bytes, collector : BatchCollector) -> Unit {
      let full_batch = match import_mini(full, dummy) {
        Some(b) => b
        None => return
      }
      match full_batch.preservation {
        Some(pr) => {
          let notes : Array[String] = []
          for line in notes_of(full_batch) {
            if !drop_note(line) {
              notes.push(line)
            }
          }
          collector.clear_preservation()
          for note in notes {
            BatchSink::note(collector, note)
          }
          for loss in pr.field_losses {
            BatchSink::push_loss(collector, loss)
          }
        }
        None => ()
      }
      // 文档级扩展（doc/skipped 等）来自数组之后的键，逐 item mini-doc 无法重建；
      // 两条路径的 origin 与 item 一一对应，按位置从整文档解析结果覆盖扩展。
      let n = if collector.origins.length() < full_batch.origins.length() {
        collector.origins.length()
      } else {
        full_batch.origins.length()
      }
      for i = 0; i < n; i = i + 1 {
        collector.origins[i].extensions = full_batch.origins[i].extensions
      }
    }),
  })
}

// ---------------------------------------------------------------------------
// 行载体上下文（ASS 等）：每个 item 是一整行；mini-doc = header + 行 + "\n"。

pub fn line_context(
  header : Bytes,
  import_mini : (Bytes, &@identity.RecordIdProvider) -> @v3.ImportBatch?,
  drop_note : (String) -> Bool,
  rebase_origin : (@v3.OriginRecord, Int) -> @v3.OriginRecord,
) -> ImportContext? {
  let dummy = @identity.DeterministicRecordIdProvider::new(0L)
  let context_notes : Array[String] = []
  let empty = match import_mini(header, dummy) {
    Some(b) => Some(b)
    None => None
  }
  match empty {
    Some(b) =>
      for note in notes_of(b) {
        if !drop_note(note) {
          context_notes.push(note)
        }
      }
    None => ()
  }
  let seen_notes : Map[String, Bool] = Map([])
  for note in context_notes {
    seen_notes[note] = true
  }
  Some({
    notes: context_notes,
    map_item: fn(
      item : ItemView,
      idp : &@identity.RecordIdProvider,
      sink : &BatchSink,
    ) -> String? {
      let mini = concat_parts([header, item.bytes, b"\n"])
      let batch = match import_mini(mini, idp) {
        Some(b) => b
        None => return Some("行 item 解析失败")
      }
      match batch.preservation {
        Some(p) =>
          for loss in p.field_losses {
            let path = if loss.field_path.has_prefix("[0]") {
              "[\{item.ordinal}]" + loss.field_path[3:].to_owned()
            } else {
              loss.field_path
            }
            sink.push_loss({ field_path: path, reason: loss.reason })
          }
        None => ()
      }
      for rec in batch.records {
        sink.push_record(rec)
      }
      for sig in batch.weight_signals {
        sink.push_signal(sig)
      }
      for o in batch.origins {
        let o2 = rebase_origin(o, item.ordinal)
        match rebased_link_for_origin(
          batch.origin_links,
          o.id,
          o2.id,
          item.ordinal,
        ) {
          Some(link) => sink.push_origin(o2, link)
          None => ()
        }
      }
      for note in notes_of(batch) {
        if !seen_notes.contains(note) && !drop_note(note) {
          seen_notes[note] = true
          let rebased_note = if note.has_prefix("[0]") {
            "[\{item.ordinal}]" + note[3:].to_owned()
          } else {
            note
          }
          sink.note(rebased_note)
        }
      }
      None
    },
    finalize: None,
  })
}

fn notes_of(batch : @v3.ImportBatch) -> Array[String] {
  match batch.preservation {
    Some(p) =>
      match p.note {
        Some(s) => {
          let out : Array[String] = []
          for line in s.split("\n") {
            out.push(line.to_owned())
          }
          out
        }
        None => []
      }
    None => []
  }
}

fn rebased_link_for_origin(
  links : Array[@v3.OriginLink],
  old_id : String,
  new_id : String,
  ordinal : Int,
) -> @v3.OriginLink? {
  for l in links {
    let atts : Array[@v3.OriginAttachment] = []
    for a in l.origins {
      if a.origin_id == old_id {
        let rebased = match a.locator {
          Some(loc) =>
            match loc.locator {
              @v3.RecordLocator_Locator::Ordinal(_) =>
                {
                  ..a,
                  origin_id: new_id,
                  locator: Some({
                    locator: @v3.RecordLocator_Locator::Ordinal(
                      ordinal.reinterpret_as_uint(),
                    ),
                  }),
                }
              _ => { ..a, origin_id: new_id }
            }
          None => { ..a, origin_id: new_id }
        }
        atts.push(rebased)
      }
    }
    if atts.length() > 0 {
      return Some({ record_id: l.record_id, origins: atts })
    }
  }
  None
}

fn concat_parts(parts : Array[Bytes]) -> Bytes {
  let buf : Buffer = Buffer()
  for p in parts {
    buf.write_bytesview(p[:])
  }
  buf.to_bytes()
}
