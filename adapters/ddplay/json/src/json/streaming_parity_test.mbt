// P2 parity：ddplay JSON 逐 item 单遍解析 vs Whole 兜底。

fn parity_json() -> Bytes {
  let json = "{\"count\":6,\"dan_any\":{}," +
    "\"danuni\":{\"meassage\":\"m\",\"version\":\"v\",\"data\":\"d\"},\"comments\":[" +
    "{\"cid\":1,\"p\":\"1.00,1,16777215,uid1\",\"m\":\"one\"}," +
    "{\"cid\":2,\"p\":\"2.00,4,16711680,uid2\",\"m\":\"two\"}," +
    "{\"cid\":3,\"p\":\"3.00,5,255,uid3\",\"m\":\"three\"}," +
    "{\"cid\":\"\",\"p\":\"4.00,6,16777215,uid4\",\"m\":\"four\"}," +
    "{\"cid\":5,\"p\":\"bad\",\"m\":\"bad\"}," +
    "{\"cid\":6,\"p\":\"5.00,1,16777215,uid6,e1,e2\",\"m\":\"extra\"}" +
    "]}"
  @utf8.encode(json)
}

fn parity_options(total : Int) -> @import_session.ImportOptions {
  {
    ..@import_session.ImportOptions::new(DDPLAY_JSON_ID),
    total_bytes: total.to_int64(),
    created_at_ms: 0L,
  }
}

fn parity_registry() -> @adapter_api.Registry {
  let reg = @adapter_api.Registry::new()
  reg.register(DdplayJsonAdapter::new())
  reg.register_streaming(DDPLAY_JSON_ID, DdplayJsonAdapter::new().streaming())
  reg
}

fn slice_at(bytes : Bytes, start : Int, end : Int) -> Bytes {
  Bytes::from_iter(bytes[start:end].to_array().iter())
}

fn run_import(bytes : Bytes, chunk_size : Int, streaming : Bool) -> Bytes {
  @progress.clear_run()
  let reg = parity_registry()
  let s = @import_session.ImportSession::new(
    parity_options(bytes.length()),
    if streaming {
      reg.streaming(DDPLAY_JSON_ID)
    } else {
      None
    },
  )
  let size = if chunk_size <= 0 { bytes.length() } else { chunk_size }
  let mut off = 0
  while off < bytes.length() {
    let end = if off + size < bytes.length() {
      off + size
    } else {
      bytes.length()
    }
    s.push(slice_at(bytes, off, end))
    off = end
  }
  s.finish(reg)
  match s.peek_error() {
    Some(e) => abort("导入失败: \{e}")
    None => ()
  }
  s.pull(0)
}

fn decode_import(bytes : Bytes) -> @v3.ImportBatch {
  let r : Result[@v3.ImportBatch, Error] = try Ok(
    @v3.ImportBatch::read(@lib.BytesReader::from_bytes(bytes)),
  ) catch {
    e => Err(e)
  }
  r.unwrap()
}

///|
test "ddplay JSON 流式 vs Whole：分块矩阵解码后逐字段一致" {
  let bytes = parity_json()
  let reference = run_import(bytes, 0, false)
  let ref_batch = decode_import(reference)
  for size in [1, 2, 3, 7, 64, 1024] {
    let out = run_import(bytes, size, true)
    assert_eq(out, reference)
    let batch = decode_import(out)
    assert_eq(batch.records.length(), ref_batch.records.length())
    assert_eq(batch.origins.length(), ref_batch.origins.length())
    assert_eq(batch.origin_links.length(), ref_batch.origin_links.length())
    assert_eq(
      batch.preservation.unwrap().field_losses.length(),
      ref_batch.preservation.unwrap().field_losses.length(),
    )
    assert_eq(
      batch.preservation.unwrap().note,
      ref_batch.preservation.unwrap().note,
    )
    for i in 0..<batch.records.length() {
      assert_eq(batch.records[i].id, ref_batch.records[i].id)
    }
  }
}

///|
test "ddplay JSON 流式：push 阶段已推进解析进度" {
  @progress.clear_run()
  let bytes = parity_json()
  let reg = parity_registry()
  let s = @import_session.ImportSession::new(
    parity_options(bytes.length()),
    reg.streaming(DDPLAY_JSON_ID),
  )
  let first_item_end = match find_item_end_for_test(bytes, 0) {
    Some(e) => e
    None => abort("样本缺少完整记录")
  }
  s.push(slice_at(bytes, 0, first_item_end + 1))
  let snap = @progress.snapshot()
  assert_eq(snap.operation.to_enum().0, 1U) // IMPORT
  assert_eq(snap.phase.to_enum().0, 4U) // PARSE
  assert_true(snap.processed > 0UL)
  s.push(slice_at(bytes, first_item_end + 1, bytes.length()))
  s.finish(reg)
  assert_true(s.peek_error() is None)
  assert_eq(s.record_count(), 5)
}

///| 找 comments 数组内第一条完整对象记录的结束位置。
fn find_item_end_for_test(bytes : Bytes, from : Int) -> Int? {
  // 先定位 comments 数组的 `[`（避免命中前面 danuni 对象的 "},"）。
  let mut open = from
  let mut found_open = false
  while open < bytes.length() {
    if bytes[open] == b'[' {
      found_open = true
      break
    }
    open += 1
  }
  if !found_open {
    return None
  }
  let needle = @utf8.encode("},")
  let n = needle.length()
  let mut i = open + 1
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
