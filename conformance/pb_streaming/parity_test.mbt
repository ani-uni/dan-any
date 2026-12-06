// PB 载体的分块矩阵 parity：streaming（进度扫描 + 整份解析）vs Whole 逐字节。

///|
fn pb_first_diff(a : Bytes, b : Bytes) -> String {
  let n = if a.length() < b.length() { a.length() } else { b.length() }
  let mut i = 0
  while i < n && a[i] == b[i] {
    i += 1
  }
  "byte \{i} (len \{a.length()}/\{b.length()})"
}

///|
fn run_pb_parity(
  adapter : &@adapter_api.DanmakuAdapter,
  streaming : @import_contract.StreamingAdapter,
  data : Bytes,
) -> Unit {
  let id = adapter.info().id
  @progress.clear_run()
  let ref_reg = @adapter_api.Registry::new()
  ref_reg.register(adapter)
  let ref_opts : @import_session.ImportOptions = {
    ..@import_session.ImportOptions::new(id),
    total_bytes: data.length().to_int64(),
    created_at_ms: 0L,
  }
  let whole = @import_session.ImportSession::new(ref_opts, None)
  whole.push(data)
  whole.finish(ref_reg)
  match whole.peek_error() {
    Some(e) => abort("Whole 导入失败 \{id}: \{e}")
    None => ()
  }
  let reference = whole.pull(0)
  for size in [1, 2, 3, 7, 64, 1024] {
    @progress.clear_run()
    let reg = @adapter_api.Registry::new()
    reg.register(adapter)
    reg.register_streaming(id, streaming)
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
      Some(e) => abort("流式导入失败 \{id} size=\{size}: \{e}")
      None => ()
    }
    let out = s.pull(0)
    if !(out == reference) {
      abort("parity 失败 \{id} size=\{size} | \{pb_first_diff(reference, out)}")
    }
  }
}

///|
test "xigua PB parity" {
  let data = match @dan_any.hex_decode(@xigua.page_proto_hex) {
    Some(b) => b
    None => abort("bad hex")
  }
  run_pb_parity(
    @xigua.XiguaPbAdapter::new(),
    @import_contract.pb_streaming([1U]),
    data,
  )
}

///|
test "tencent PB parity" {
  let data = Bytes::from_array(@tencent.sample_seg_58())
  run_pb_parity(
    @tencent.TencentPbAdapter::new(),
    @import_contract.pb_streaming([1U]),
    data,
  )
}
