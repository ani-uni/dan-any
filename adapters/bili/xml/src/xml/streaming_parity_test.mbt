// P1 parity：bili XML 逐 item 单遍解析 vs Whole 兜底。
// 同一份输入按 1/2/3/7/64/1024/整块喂入，解码后的 ImportBatch 字节逐字段一致。

fn parity_xml() -> Bytes {
  let xml = "<?xml version=\"1.0\" encoding=\"UTF-8\"?><i>" +
    "<chatserver>chat.bilibili.com</chatserver>" +
    "<chatid>42</chatid><mission>0</mission><maxlimit>3000</maxlimit>" +
    "<state>0</state><real_name>0</real_name><source>k-v</source>" +
    "<dan_any client=\"dan-any\" impl=\"mbt\" version=\"0.1.0\" transformer=\"t\" transformer_version=\"1\"/>" +
    "<danuni><meassage>m</meassage><version>JS/TS dan-any (v2.0.0)</version><data>SOID</data></danuni>\n" +
    "<d p=\"1.000,1,25,16777215,1700000000,0,user-1,1001,10\">普通 &amp; 文本</d>\n" +
    "<d p=\"2.500,4,18,16711680,1700000001,1,user-2,1002\">底部</d>\n" +
    "<d p=\"3.000,7,25,255,1700000002,2,user-3,1003\">{\"x\":1}</d>\n" +
    "<d p=\"bad,42,999,abc,0,9,user-4,0\">未知 mode/非法字段</d>\n" +
    "<d p=\"4.000,1,25,16777215,1700000003,0,\">无 dmid/uid</d>" +
    "</i>"
  @utf8.encode(xml)
}

fn parity_options(total : Int) -> @import_session.ImportOptions {
  {
    ..@import_session.ImportOptions::new(BILI_XML_ID),
    total_bytes: total.to_int64(),
    created_at_ms: 0L,
  }
}

fn parity_registry() -> @adapter_api.Registry {
  let reg = @adapter_api.Registry::new()
  reg.register(BiliXmlAdapter::new())
  reg.register_streaming(BILI_XML_ID, BiliXmlAdapter::new().streaming())
  reg
}

fn slice_at(bytes : Bytes, start : Int, end : Int) -> Bytes {
  Bytes::from_iter(bytes[start:end].to_array().iter())
}

///| streaming=false 走 Whole 兜底；true 走逐 item。
fn run_import(bytes : Bytes, chunk_size : Int, streaming : Bool) -> Bytes {
  @progress.clear_run()
  let reg = parity_registry()
  let s = @import_session.ImportSession::new(
    parity_options(bytes.length()),
    if streaming {
      reg.streaming(BILI_XML_ID)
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
test "bili XML 流式 + dedupe：与 Whole 兜底一致" {
  let bytes = parity_dup_xml()
  let reference = run_import_deduped(bytes, false)
  let out = run_import_deduped(bytes, true)
  assert_eq(out, reference)
  assert_eq(decode_import(out).records.length(), 2)
}

fn parity_dup_xml() -> Bytes {
  let xml = "<i><chatid>7</chatid>" +
    "<d p=\"1.000,1,25,16777215,1700000000,0,u,9001\">重复</d>" +
    "<d p=\"1.000,1,25,16777215,1700000000,0,u,9001\">重复</d>" +
    "<d p=\"2.000,1,25,16777215,1700000001,0,u,9002\">另一条</d>" +
    "</i>"
  @utf8.encode(xml)
}

fn run_import_deduped(bytes : Bytes, streaming : Bool) -> Bytes {
  @progress.clear_run()
  let reg = parity_registry()
  let options : @import_session.ImportOptions = {
    ..parity_options(bytes.length()),
    dedupe: true,
  }
  let s = @import_session.ImportSession::new(
    options,
    if streaming {
      reg.streaming(BILI_XML_ID)
    } else {
      None
    },
  )
  s.push(bytes)
  s.finish(reg)
  match s.peek_error() {
    Some(e) => abort("导入失败: \{e}")
    None => ()
  }
  s.pull(0)
}

///|
test "bili XML 流式 vs Whole：分块矩阵解码后逐字段一致" {
  let bytes = parity_xml()
  let reference = run_import(bytes, 0, false)
  let ref_batch = decode_import(reference)
  for size in [1, 2, 3, 7, 64, 1024] {
    let out = run_import(bytes, size, true)
    // 字段级编码是确定性的：字节相等即所有字段相等。
    assert_eq(out, reference)
    let batch = decode_import(out)
    assert_eq(batch.records.length(), ref_batch.records.length())
    assert_eq(batch.origins.length(), ref_batch.origins.length())
    assert_eq(batch.origin_links.length(), ref_batch.origin_links.length())
    assert_eq(
      batch.preservation.unwrap().field_losses.length(),
      ref_batch.preservation.unwrap().field_losses.length(),
    )
    for i in 0..<batch.records.length() {
      assert_eq(batch.records[i].id, ref_batch.records[i].id)
    }
  }
}

///|
test "bili XML 流式：push 阶段已推进解析进度（不是 finish 才解析）" {
  @progress.clear_run()
  let bytes = parity_xml()
  let reg = parity_registry()
  let s = @import_session.ImportSession::new(
    parity_options(bytes.length()),
    reg.streaming(BILI_XML_ID),
  )
  // 喂到第一条完整记录之后；此时未 finish。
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

///| 找第一个 </d> 的结束位置（测试辅助；返回结束字节下标）。
fn find_item_end_for_test(bytes : Bytes, from : Int) -> Int? {
  let needle = @utf8.encode("</d>")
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
      return Some(i + n - 1)
    }
    i += 1
  }
  None
}
