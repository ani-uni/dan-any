// ASS 行载体的分块矩阵 parity：streaming vs Whole 兜底（逐字节）。

///|
fn ass_parity_sample() -> String {
  "[Script Info]\nPlayResX: 1920\nPlayResY: 1080\n\n[V4+ Styles]\nFormat: Name, Fontname, Fontsize, PrimaryColour, SecondaryColour, OutlineColour, BackColour, Bold, Italic, Underline, StrikeOut, ScaleX, ScaleY, Spacing, Angle, BorderStyle, Outline, Shadow, Alignment, MarginL, MarginR, MarginV, Encoding\nStyle: Default,SimHei,25,&H00FFFFFF,&H00FFFFFF,&H00000000,&H00000000,0,0,0,0,100,100,0,0,1,2,0,7,0,0,0,0\n\n[Events]\nFormat: Layer, Start, End, Style, Name, MarginL, MarginR, MarginV, Effect, Text\nDialogue: 0,0:00:01.00,0:00:09.00,Default,,0,0,0,,{\\an7\\move(1920,0,-100,0)\\c&H0000FF&\\fs30}hello\nDialogue: 1,0:00:02.00,0:00:06.00,Default,alice,0,0,0,,{\\an8\\pos(960,50)\\c&HFFFFFF&}top\nDialogue: 1,0:00:03.00,0:00:07.00,Default,,0,0,0,,{\\an2\\pos(960,1000)}bottom\nDialogue: 0,0:00:04.00,0:00:12.00,Default,,0,0,0,,{\\an7\\pos(0,0)}a\\{b\\}\\Nc\n"
}

///|
fn ass_decode(bytes : Bytes) -> @v3.ImportBatch {
  let r : Result[@v3.ImportBatch, Error] = try Ok(
    @v3.ImportBatch::read(@lib.BytesReader::from_bytes(bytes)),
  ) catch {
    e => Err(e)
  }
  r.unwrap()
}

///|
fn ass_first_diff(a : Bytes, b : Bytes) -> String {
  let n = if a.length() < b.length() { a.length() } else { b.length() }
  let mut i = 0
  while i < n && a[i] == b[i] {
    i += 1
  }
  "byte \{i} (len \{a.length()}/\{b.length()})"
}

///|
test "ASS 分块矩阵 vs Whole 逐字节一致" {
  let data = @utf8.encode(ass_parity_sample())
  let id = "dan_any.adapter.generic-ass"
  @progress.clear_run()
  let ref_reg = @adapter_api.Registry::new()
  ref_reg.register(AssAdapter::new())
  let ref_opts : @import_session.ImportOptions = {
    ..@import_session.ImportOptions::new(id),
    total_bytes: data.length().to_int64(),
    created_at_ms: 0L,
  }
  let whole = @import_session.ImportSession::new(ref_opts, None)
  whole.push(data)
  whole.finish(ref_reg)
  match whole.peek_error() {
    Some(e) => abort("Whole 导入失败: \{e}")
    None => ()
  }
  let reference = whole.pull(0)
  for size in [1, 2, 3, 7, 64, 1024] {
    @progress.clear_run()
    let reg = @adapter_api.Registry::new()
    reg.register(AssAdapter::new())
    reg.register_streaming(id, AssAdapter::new().streaming())
    let opts : @import_session.ImportOptions = {
      ..@import_session.ImportOptions::new(id),
      total_bytes: data.length().to_int64(),
      created_at_ms: 0L,
    }
    let s = @import_session.ImportSession::new(opts, reg.streaming(id))
    let mut off = 0
    while off < data.length() {
      let end = if off + size < data.length() {
        off + size
      } else {
        data.length()
      }
      s.push(Bytes::from_iter(data[off:end].to_array().iter()))
      off = end
    }
    s.finish(reg)
    match s.peek_error() {
      Some(e) => abort("流式导入失败 size=\{size}: \{e}")
      None => ()
    }
    let out = s.pull(0)
    if !(out == reference) {
      let wb = ass_decode(reference)
      let sb = ass_decode(out)
      abort(
        "parity 失败 size=\{size} | whole rec=\{wb.records.length()} org=\{wb.origins.length()} | stream rec=\{sb.records.length()} org=\{sb.origins.length()} | \{ass_first_diff(reference, out)}",
      )
    }
  }
}
