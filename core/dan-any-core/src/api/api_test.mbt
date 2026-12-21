// api 测试：record ID 仅由 ImportOptions.seed 决定，created_at_ms 不参与。
// 通过 api.import_bytes 做行为断言，验证两条 ImportOptions 只改 created_at_ms
// 时 record id 相同、只改 seed 时 record id 不同。

///|
struct ApiIdAdapter {
  id : String
}

///|
fn ApiIdAdapter::new(id : String) -> Self {
  { id, }
}

///|
impl @adapter_api.DanmakuAdapter for ApiIdAdapter with fn info(self) {
  {
    id: self.id,
    version: "1",
    platform: "test",
    carrier: "text",
    format_version: None,
    source: None,
  }
}

///|
impl @adapter_api.DanmakuAdapter for ApiIdAdapter with fn detect(self, bytes) {
  ignore(self)
  bytes.length() > 0
}

///|
impl @adapter_api.DanmakuAdapter for ApiIdAdapter with fn import_bytes(
  self,
  bytes : Bytes,
  idp : &@identity.RecordIdProvider,
) -> @v3.DanmakuBundle raise {
  ignore(self)
  ignore(bytes)
  let records : Array[@v3.DanmakuRecord] = [
    { id: idp.new_record_id(), data: None, content_digest: None, },
  ]
  {
    records,
    origins: [],
    origin_links: [],
    attachments: [],
    preservation: None,
    weight_signals: [],
    relations: [],
    merge_groups: [],
    header: None,
    dedupe_report: None,
    origin_metas: [],
  }
}

///|
impl @adapter_api.StreamParsable for ApiIdAdapter with fn new_stream(self) -> @adapter_api.ChunkAccumulatingStream {
  @adapter_api.ChunkAccumulatingStream::new(self)
}

///|
fn api_id_registry() -> @adapter_api.Registry {
  let reg = @adapter_api.Registry::new()
  reg.register(ApiIdAdapter::new("test.api"))
  reg
}

///|
fn first_record_id(batch_bytes : Bytes) -> String {
  let r : Result[@v3.DanmakuBundle, Error] = Ok(
    @v3.DanmakuBundle::read(@lib.BytesReader::from_bytes(batch_bytes)),
  ) catch {
    e => Err(e)
  }
  r.unwrap().records[0].id
}

///|
test "created_at_ms 不参与 record id 生成" {
  let reg = api_id_registry()
  let input = b"same-file"
  let seed = @identity.seed_from_bytes(input)
  let opts_a : ImportOptions = {
    ..ImportOptions::new("test.api"),
    seed,
    created_at_ms: 1000L,
  }
  let opts_b : ImportOptions = {
    ..ImportOptions::new("test.api"),
    seed,
    created_at_ms: 999999L,
  }
  let opts_c : ImportOptions = {
    ..ImportOptions::new("test.api"),
    seed: seed + 1L,
    created_at_ms: 1000L,
  }
  let ra : Result[Bytes, CoreError] = Ok(import_bytes(input, opts_a, reg)) catch {
    e => Err(e)
  }
  let rb : Result[Bytes, CoreError] = Ok(import_bytes(input, opts_b, reg)) catch {
    e => Err(e)
  }
  let rc : Result[Bytes, CoreError] = Ok(import_bytes(input, opts_c, reg)) catch {
    e => Err(e)
  }
  let id_a = first_record_id(ra.unwrap())
  let id_b = first_record_id(rb.unwrap())
  let id_c = first_record_id(rc.unwrap())
  assert_eq(id_a, id_b) // 同 seed，不同 created_at_ms → 同 record id
  assert_true(id_a != id_c) // 异 seed → 异 record id
}

///|
fn encode_batch_for_merge(batch : @v3.DanmakuBundle) -> Bytes {
  let buf : @buffer.Buffer = Buffer()
  batch.write(buf) catch {
    _ => abort("DanmakuBundle 编码失败")
  }
  buf.to_bytes()
}

///|
fn decode_batch_for_merge(bytes : Bytes) -> @v3.DanmakuBundle raise {
  @v3.DanmakuBundle::read(@lib.BytesReader::from_bytes(bytes))
}

///|
fn merge_test_batch(ids : Array[String]) -> @v3.DanmakuBundle {
  let records : Array[@v3.DanmakuRecord] = []
  for id in ids {
    records.push({ id, data: None, content_digest: None, })
  }
  {
    records,
    origins: [],
    origin_links: [],
    attachments: [],
    preservation: None,
    weight_signals: [],
    relations: [],
    merge_groups: [],
    header: None,
    dedupe_report: None,
    origin_metas: [],
  }
}

///|
/// 两条 batch 字节经 api.merge_bundles 合并后，记录数应为两者之和。
test "merge_bundles 合并两条 batch 字节" {
  let a = encode_batch_for_merge(merge_test_batch(["r1", "r2"]))
  let b = encode_batch_for_merge(merge_test_batch(["r3"]))
  let merged_bytes : Result[Bytes, CoreError] = Ok(merge_bundles([a, b])) catch {
    e => Err(e)
  }
  let decoded : Result[@v3.DanmakuBundle, Error] = Ok(
    decode_batch_for_merge(merged_bytes.unwrap()),
  ) catch {
    e => Err(e)
  }
  assert_eq(decoded.unwrap().records.length(), 3)
}
