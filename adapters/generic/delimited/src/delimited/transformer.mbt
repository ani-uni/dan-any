// 通用分隔文本导出转换器：DanmakuBundle → `<秒>,<文本>\n`。

///|
pub const DELIMITED_TRANSFORMER_ID : String = "dan_any.transformer.generic-delimited"

///|
pub struct DelimitedTransformer {
}

///|
pub fn DelimitedTransformer::new() -> Self {
  DelimitedTransformer::{}
}

///|
fn record_export_text(r : @v3.DanmakuRecord) -> String? {
  match r.data {
    Some(d) =>
      match d.content {
        Some(content) =>
          match content.body {
            @v3.DanmakuContent_Body::Text(text) => Some(text)
            _ => None
          }
        None => None
      }
    None => None
  }
}

///|
fn record_export_time_ms(r : @v3.DanmakuRecord) -> UInt {
  match r.data {
    Some(d) =>
      match d.time {
        Some(t) => t.position_ms
        None => 0U
      }
    None => 0U
  }
}

///|
fn format_seconds_text(ms : UInt) -> String {
  let sec = ms / 1000U
  let rem = ms % 1000U
  if rem == 0U {
    return sec.to_string()
  }
  let mut frac = rem.to_string()
  while frac.length() < 3 {
    frac = "0" + frac
  }
  let mut end = frac.length()
  while end > 1 && frac.get_char(end - 1) == Some('0') {
    end -= 1
  }
  let mut out = ""
  for i in 0..<end {
    match frac.get_char(i) {
      Some(ch) => out = out + ch.to_string()
      None => ()
    }
  }
  "\{sec}.\{out}"
}

///|
fn escape_delimited_text(text : String) -> String {
  let sb = StringBuilder()
  for ch in text {
    match ch {
      '\r' | '\n' => sb.write_char(' ')
      _ => sb.write_char(ch)
    }
  }
  sb.to_string()
}

///|
/// 分片导出会话：逐条追加 `<秒>,<文本>\n`。
pub struct DelimitedExportSession {
  step_fn : (Int) -> @adapter_api.ExportStep raise
}

///|
pub fn DelimitedExportSession::new(
  t : DelimitedTransformer,
  batch : @v3.DanmakuBundle,
) -> DelimitedExportSession raise {
  ignore(t)
  let total = batch.records.length()
  let out = StringBuilder()
  let mut cursor = 0
  let step_fn = fn(budget : Int) -> @adapter_api.ExportStep raise {
    let limit = if budget <= 0 {
      total
    } else if cursor + budget > total {
      total
    } else {
      cursor + budget
    }
    while cursor < limit {
      let record = batch.records[cursor]
      cursor = cursor + 1
      @progress.report_advance()
      let text = match record_export_text(record) {
        Some(v) => v
        None => continue
      }
      if text.trim().length() == 0 {
        continue
      }
      let escaped = escape_delimited_text(text)
      if escaped.trim().length() == 0 {
        continue
      }
      out.write_string(format_seconds_text(record_export_time_ms(record)))
      out.write_char(',')
      out.write_string(escaped)
      out.write_char('\n')
    }
    if cursor < total {
      @adapter_api.ExportStep::Running(cursor, total)
    } else {
      @adapter_api.ExportStep::Done(@utf8.encode(out.to_string()))
    }
  }
  { step_fn, }
}

///|
pub fn DelimitedExportSession::step(
  self : DelimitedExportSession,
  budget : Int,
) -> @adapter_api.ExportStep raise {
  (self.step_fn)(budget)
}

///|
pub impl @adapter_api.DanmakuTransformer for DelimitedTransformer with fn info(
  self,
) -> @adapter_api.AdapterInfo {
  ignore(self)
  {
    id: DELIMITED_TRANSFORMER_ID,
    version: DELIMITED_ADAPTER_VERSION,
    platform: DELIMITED_PLATFORM,
    carrier: "delimited",
    format_version: None,
    source: None,
  }
}

///|
pub impl @adapter_api.DanmakuTransformer for DelimitedTransformer with fn export_bytes(
  self,
  batch : @v3.DanmakuBundle,
) -> Bytes raise {
  let session = DelimitedExportSession::new(self, batch)
  match session.step(0) {
    @adapter_api.ExportStep::Done(bytes) => bytes
    @adapter_api.ExportStep::Running(_, _) => Bytes::make(0, b'\x00')
  }
}
