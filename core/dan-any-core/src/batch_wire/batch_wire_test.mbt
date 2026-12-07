// ImportBatch 字节级摘要/投影测试：计数、position 范围、三层 mask、未知字段保留、
// 空 mask 逐字节不变、截断输入报错。

fn rec(id : String, pos : UInt?) -> @v3.DanmakuRecord {
  let time : @v3.DanmakuTime? = match pos {
    Some(p) => Some({ position_ms: p, duration_ms: None })
    None => None
  }
  let data : @v3.Danmaku = {
    time,
    author: None,
    classification: None,
    appearance: None,
    content: None,
    send_time: None,
  }
  { id, data: Some(data), content_digest: None }
}

fn sample() -> @v3.ImportBatch {
  {
    records: [
      rec("1", Some(1000U)),
      rec("2", Some(500U)),
      rec("3", Some(2000U)),
      rec("4", None),
    ],
    origins: [
      {
        id: "o1",
        platform: "test",
        format: "test.json",
        source_media: None,
        source_danmaku: None,
        source_author: None,
        adapter_id: "dan_any.adapter.test",
        adapter_version: "1",
        fidelity: None,
        imported_at_ms: None,
        extensions: [],
      },
    ],
    origin_links: [],
    attachments: [{ sha256: Bytes::make(32, 0xAA), data: b"x" }],
    preservation: Some({
      field_losses: [{ field_path: "a", reason: "b" }],
      note: None,
    }),
    weight_signals: [],
    relations: [],
    merge_groups: [],
    dedupe_report: None,
  }
}

fn encode(batch : @v3.ImportBatch) -> Bytes {
  let buf = Buffer()
  try batch.write(buf) catch {
    _ => abort("ImportBatch 编码失败")
  }
  buf.to_bytes()
}

fn summarize_ok(bytes : Bytes) -> BatchStats {
  match summarize(bytes) {
    Ok(v) => v
    Err(e) => abort("summarize 失败: \{e}")
  }
}

fn project_ok(
  bytes : Bytes,
  top : Array[UInt],
  records : Array[UInt],
  origins : Array[UInt],
) -> Bytes {
  match project(bytes, top, records, origins) {
    Ok(v) => v
    Err(e) => abort("project 失败: \{e}")
  }
}

fn same_bytes(a : Bytes, b : Bytes) -> Bool {
  if a.length() != b.length() {
    return false
  }
  let mut i = 0
  while i < a.length() {
    if a[i] != b[i] {
      return false
    }
    i += 1
  }
  true
}

///|
test "batch summary：计数与 position 范围" {
  let stats = summarize_ok(encode(sample()))
  assert_eq(stats.records, 4)
  assert_eq(stats.origins, 1)
  assert_eq(stats.origin_links, 0)
  assert_eq(stats.attachments, 1)
  assert_true(stats.has_preservation)
  assert_true(!stats.has_dedupe_report)
  assert_true(stats.min_position_ms == Some(500U))
  assert_true(stats.max_position_ms == Some(2000U))
  assert_eq(stats.records_without_position, 1)
}

///|
test "batch project：空 mask 逐字节不变" {
  let input = encode(sample())
  let projected = project_ok(input, [], [], [])
  assert_true(same_bytes(input, projected))
}

///|
test "batch project：只保留 records" {
  let input = encode(sample())
  let projected = project_ok(input, [1U], [], [])
  let stats = summarize_ok(projected)
  assert_eq(stats.records, 4)
  assert_eq(stats.origins, 0)
  assert_eq(stats.attachments, 0)
  assert_true(!stats.has_preservation)
}

///|
test "batch project：record 只保留 id 后丢 position" {
  let input = encode(sample())
  let projected = project_ok(input, [1U], [1U], [])
  let stats = summarize_ok(projected)
  assert_eq(stats.records, 4)
  assert_eq(stats.records_without_position, 4)
  assert_true(stats.min_position_ms == None)
}

///|
test "batch project：过滤 origins 字段" {
  let input = encode(sample())
  // OriginRecord.id=1, platform=2；只保留 id 后 platform 消失。
  let projected = project_ok(input, [2U], [], [1U])
  let stats = summarize_ok(projected)
  assert_eq(stats.origins, 1)
  assert_eq(stats.records, 0)
}

///|
test "batch project：未知顶层字段在空 mask 下保留" {
  let input = encode(sample())
  let buf = Buffer()
  buf.write_bytesview(input[:])
  // 未知字段 100（wire type 2）：tag = 100<<3|2 = 802 -> 0xA2 0x06。
  @wire.write_varint(buf, 802UL)
  @wire.write_varint(buf, 3UL)
  buf.write_byte(b'x')
  buf.write_byte(b'y')
  buf.write_byte(b'z')
  let with_unknown = buf.to_bytes()
  let projected = project_ok(with_unknown, [], [], [])
  assert_true(same_bytes(with_unknown, projected))
  let trimmed = project_ok(with_unknown, [1U], [], [])
  assert_true(trimmed.length() < with_unknown.length())
}

///|
test "batch summary：截断输入报错" {
  let bad = Bytes::from_array([b'\x0A', b'\x05', b'\x01'])
  let r = summarize(bad)
  assert_true(r is Err(_))
}
