// P2 parity：danuni v2-json（根数组）逐 item 单遍解析 vs Whole 兜底。

fn parity_json() -> Bytes {
  let json = "[" +
    "{\"SOID\":\"100@bili\",\"progress\":65000,\"mode\":0,\"fontsize\":25,\"color\":16777215,\"senderID\":\"u1@bili\",\"content\":\"one\",\"ctime\":\"2023-01-01T12:00:00.000Z\",\"weight\":8,\"pool\":1,\"attr\":[\"Protect\"],\"platform\":\"bili\",\"extra\":{\"danuni\":{\"merge\":{\"count\":2}}},\"DMID\":\"d1\"}," +
    "{\"SOID\":\"100@bili\",\"progress\":120000,\"mode\":4,\"fontsize\":25,\"color\":255,\"senderID\":\"u2@bili\",\"content\":\"two\",\"DMID\":\"d2\"}," +
    "{\"SOID\":\"100@bili\",\"progress\":180000,\"mode\":1,\"fontsize\":25,\"color\":16711680,\"senderID\":\"u3@bili\",\"content\":\"three\"}" +
    "]"
  @utf8.encode(json)
}

fn parity_options(total : Int) -> @import_session.ImportOptions {
  {
    ..@import_session.ImportOptions::new(DANUNI_V2_JSON_ID),
    total_bytes: total.to_int64(),
    created_at_ms: 0L,
  }
}

fn parity_registry() -> @adapter_api.Registry {
  let reg = @adapter_api.Registry::new()
  reg.register(DanuniV2JsonAdapter::new())
  reg.register_streaming(DANUNI_V2_JSON_ID, DanuniV2JsonAdapter::new().streaming())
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
      reg.streaming(DANUNI_V2_JSON_ID)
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
test "danuni v2 JSON 流式 vs Whole：分块矩阵解码后逐字段一致" {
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
test "danuni v2 JSON 流式：push 阶段已推进解析进度" {
  @progress.clear_run()
  let bytes = parity_json()
  let reg = parity_registry()
  let s = @import_session.ImportSession::new(
    parity_options(bytes.length()),
    reg.streaming(DANUNI_V2_JSON_ID),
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
  assert_eq(s.record_count(), 3)
}

///| 找根数组内第一条完整对象记录的结束位置。
fn find_item_end_for_test(bytes : Bytes, from : Int) -> Int? {
  let needle = @utf8.encode("},")
  let n = needle.length()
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
