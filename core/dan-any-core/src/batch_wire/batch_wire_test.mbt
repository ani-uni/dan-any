// DanmakuBundle 字节级摘要/投影测试：计数、position 范围、三层 include、未知字段保留、
// 空 mask 逐字节不变、截断输入报错、header/preservation/dedupe_report 按新字段号计数。

///|
fn rec(id : String, pos : UInt32?) -> @v3.DanmakuRecord {
  let time : @v3.DanmakuTime? = match pos {
    Some(p) => Some({ position_ms: p, duration_ms: None, })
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
  { id, data: Some(data), content_digest: None, }
}

///|
fn sample() -> @v3.DanmakuBundle {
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
        meta_index: 0U,
        source_danmaku: None,
        source_author: None,
        fidelity: None,
        imported_at_ms: None,
        extensions: [],
        platform_id: "p1",
      },
    ],
    origin_links: [],
    attachments: [{ sha256: Bytes::make(32, 0xAA), data: b"x", }],
    header: None,
    preservation: Some({
      field_losses: [{ field_path: "a", reason: "b", }],
      note: None,
    }),
    weight_signals: [],
    relations: [],
    merge_groups: [],
    dedupe_report: None,
    origin_metas: [
      {
        platform: "test",
        format: "test.json",
        source_media: None,
        adapter_id: "dan_any.adapter.test",
        adapter_version: "1",
        default_fidelity: None,
        extensions: [],
      },
    ],
  }
}

///|
fn encode(batch : @v3.DanmakuBundle) -> Bytes {
  let buf = Buffer()
  batch.write(buf) catch {
    _ => abort("DanmakuBundle 编码失败")
  }
  buf.to_bytes()
}

///|
fn summarize_ok(bytes : Bytes) -> BatchStats {
  match summarize(bytes, SummaryInclude::default()) {
    Ok(v) => v
    Err(e) => abort("summarize 失败: \{e}")
  }
}

///|
fn summarize_inc(bytes : Bytes, includes : SummaryInclude) -> BatchStats {
  match summarize(bytes, includes) {
    Ok(v) => v
    Err(e) => abort("summarize 失败: \{e}")
  }
}

///|
fn project_ok(
  bytes : Bytes,
  top : Array[UInt32],
  records : Array[UInt32],
  origins : Array[UInt32],
) -> Bytes {
  match project(bytes, top, records, origins, []) {
    Ok(v) => v
    Err(e) => abort("project 失败: \{e}")
  }
}

///|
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
test "batch summary：默认只做顶层计数，不扫 position" {
  let stats = summarize_ok(encode(sample()))
  assert_eq(stats.records, 4)
  assert_eq(stats.origins, 1)
  assert_eq(stats.origin_links, 0)
  assert_eq(stats.attachments, 1)
  assert_true(stats.has_header == false)
  assert_true(stats.has_preservation)
  assert_true(stats.has_dedupe_report == false)
  assert_true(stats.min_position_ms == None)
  assert_true(stats.max_position_ms == None)
  assert_eq(stats.records_without_position, 0)
}

///|
test "batch summary：include position 才计算范围" {
  let stats = summarize_inc(encode(sample()), SummaryInclude::{
    position: true,
    advanced: false,
    authors: false,
  })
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
  assert_true(stats.has_header == false)
  assert_true(stats.has_preservation == false)
}

///|
test "batch project：record 只保留 id 后丢 position" {
  let input = encode(sample())
  let projected = project_ok(input, [1U], [1U], [])
  let stats = summarize_inc(projected, SummaryInclude::{
    position: true,
    advanced: false,
    authors: false,
  })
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
  let r = summarize(bad, SummaryInclude::default())
  assert_true(r is Err(_))
}

///|
test "batch summary：advanced/authors 只在 include 时扫描" {
  let mk = fn(
    id : String,
    body : @v3.DanmakuContent_Body,
    author : @v3.Author?,
  ) -> @v3.DanmakuRecord {
    {
      id,
      data: Some({
        time: None,
        author,
        classification: None,
        appearance: None,
        content: Some({ body, }),
        send_time: None,
      }),
      content_digest: None,
    }
  }
  let aid : @v3.Identifier = { domain: "bili", id: "u1", }
  let batch : @v3.DanmakuBundle = {
    records: [
      mk(
        "1",
        @v3.DanmakuContent_Body::Native(b"x"),
        Some(@v3.Author::{ id: Some(aid), }),
      ),
      mk(
        "2",
        @v3.DanmakuContent_Body::Native(b"y"),
        Some(@v3.Author::{ id: Some(aid), }),
      ),
      mk("3", @v3.DanmakuContent_Body::Text("plain"), None),
    ],
    header: None,
    origins: [],
    origin_links: [],
    attachments: [],
    preservation: None,
    weight_signals: [],
    relations: [],
    merge_groups: [],
    dedupe_report: None,
    origin_metas: [],
  }
  let bytes = encode(batch)
  let plain = summarize_ok(bytes)
  assert_eq(plain.advanced_records, 0)
  assert_eq(plain.records_with_author, 0)
  let full = summarize_inc(bytes, SummaryInclude::{
    position: false,
    advanced: true,
    authors: true,
  })
  assert_eq(full.advanced_records, 2)
  assert_eq(full.records_with_author, 2)
  assert_eq(full.distinct_authors, 1)
}

///|
test "batch summary：header/preservation/dedupe_report 按新字段号计数" {
  let batch : @v3.DanmakuBundle = {
    records: [],
    origins: [],
    origin_links: [],
    attachments: [],
    header: Some({ format_version: 1U, title: None, }),
    preservation: Some({ field_losses: [], note: None, }),
    weight_signals: [
      {
        target_record_id: "r1",
        value: 1.0,
        algorithm_id: "a",
        algorithm_version: "1",
        computed_at_ms: None,
      },
    ],
    relations: [],
    merge_groups: [],
    dedupe_report: Some(@v3.ImportDedupeReport::default()),
    origin_metas: [],
  }
  let stats = summarize_ok(encode(batch))
  assert_true(stats.has_header)
  assert_true(stats.has_preservation)
  assert_true(stats.has_dedupe_report)
  assert_eq(stats.weight_signals, 1)
}

///|
test "batch project：linkFields 只保留 record_id，丢掉 byte locator" {
  let batch : @v3.DanmakuBundle = {
    records: [],
    origins: [],
    origin_links: [
      {
        record_id: "r1",
        origins: [{ origin_id: "o1", locator: None, raw: None, }],
      },
    ],
    attachments: [],
    header: None,
    preservation: None,
    weight_signals: [],
    relations: [],
    merge_groups: [],
    dedupe_report: None,
    origin_metas: [],
  }
  let input = encode(batch)
  let projected = match project(input, [3U], [], [], [1U]) {
    Ok(v) => v
    Err(e) => abort("project 失败: \{e}")
  }
  let r : Result[@v3.DanmakuBundle, Error] = Ok(
    @v3.DanmakuBundle::read(@lib.BytesReader::from_bytes(projected)),
  ) catch {
    e => Err(e)
  }
  let decoded = match r {
    Ok(v) => v
    Err(_) => abort("投影结果解码失败")
  }
  assert_eq(decoded.origin_links.length(), 1)
  assert_eq(decoded.origin_links[0].record_id, "r1")
  assert_eq(decoded.origin_links[0].origins.length(), 0)
}

///|
test "splitBatch：recordsOnly 按记录数切片，丢失元数据" {
  let input = encode(sample())
  let chunks = match split(input, 2, SplitMode::RecordsOnly) {
    Ok(v) => v
    Err(e) => abort("split 失败: \{e}")
  }
  assert_eq(chunks.length(), 2)
  let a = summarize_ok(chunks[0])
  let b = summarize_ok(chunks[1])
  assert_eq(a.records, 2)
  assert_eq(b.records, 2)
  assert_eq(a.origins, 0)
  assert_eq(a.attachments, 0)
}

///|
test "splitBatch：fullMetadata 复制 origins/attachments" {
  let input = encode(sample())
  let chunks = match split(input, 3, SplitMode::FullMetadata) {
    Ok(v) => v
    Err(e) => abort("split 失败: \{e}")
  }
  assert_eq(chunks.length(), 2)
  let a = summarize_ok(chunks[0])
  let b = summarize_ok(chunks[1])
  assert_eq(a.records, 3)
  assert_eq(b.records, 1)
  assert_eq(a.origins, 1)
  assert_eq(b.origins, 1)
  assert_eq(a.attachments, 1)
  assert_eq(b.attachments, 1)
}

///|
test "splitBatch：非法 recordsPerChunk 报错" {
  let r = split(encode(sample()), 0, SplitMode::RecordsOnly)
  assert_true(r is Err(_))
}

///|
fn decode_batch(bytes : Bytes) -> @v3.DanmakuBundle {
  let r : Result[@v3.DanmakuBundle, Error] = Ok(
    @v3.DanmakuBundle::read(@lib.BytesReader::from_bytes(bytes)),
  ) catch {
    e => Err(e)
  }
  match r {
    Ok(v) => v
    Err(_) => abort("DanmakuBundle 解码失败")
  }
}

///|
test "splitBatch fullMetadata：links 保留，origins/attachments 按引用过滤" {
  let sha0 = Bytes::make(32, 0x01)
  let sha1 = Bytes::make(32, 0x02)
  let origin = fn(id : String) -> @v3.OriginRecord {
    {
      id,
      meta_index: 0U,
      source_danmaku: None,
      source_author: None,
      fidelity: None,
      imported_at_ms: None,
      extensions: [],
      platform_id: "",
    }
  }
  let link = fn(
    record_id : String,
    origin_id : String,
    sha : Bytes,
  ) -> @v3.OriginLink {
    {
      record_id,
      origins: [
        {
          origin_id,
          locator: None,
          raw: Some({ sha256: sha, }),
        },
      ],
    }
  }
  let batch : @v3.DanmakuBundle = {
    records: [rec("r0", Some(100U)), rec("r1", Some(200U))],
    origins: [origin("o0"), origin("o1")],
    origin_links: [link("r0", "o0", sha0), link("r1", "o1", sha1)],
    attachments: [
      { sha256: sha0, data: b"a0", },
      { sha256: sha1, data: b"a1", },
    ],
    header: None,
    preservation: None,
    weight_signals: [],
    relations: [],
    merge_groups: [],
    dedupe_report: None,
    origin_metas: [],
  }
  let chunks = match split(encode(batch), 1, SplitMode::FullMetadata) {
    Ok(v) => v
    Err(e) => abort("split 失败: \{e}")
  }
  assert_eq(chunks.length(), 2)
  let c0 = decode_batch(chunks[0])
  let c1 = decode_batch(chunks[1])
  assert_eq(c0.records.length(), 1)
  assert_eq(c1.records.length(), 1)
  assert_eq(c0.origin_links.length(), 1)
  assert_eq(c1.origin_links.length(), 1)
  assert_eq(c0.origin_links[0].record_id, "r0")
  assert_eq(c1.origin_links[0].record_id, "r1")
  assert_eq(c0.origins.length(), 1)
  assert_eq(c1.origins.length(), 1)
  assert_eq(c0.origins[0].id, "o0")
  assert_eq(c1.origins[0].id, "o1")
  assert_eq(c0.attachments.length(), 1)
  assert_eq(c1.attachments.length(), 1)
  assert_eq(c0.attachments[0].sha256, sha0)
  assert_eq(c1.attachments[0].sha256, sha1)
}

///|
test "splitBatch fullMetadata：weights/relations/merge_groups 按 record 引用过滤" {
  let batch : @v3.DanmakuBundle = {
    records: [rec("r0", Some(100U)), rec("r1", Some(200U))],
    origins: [],
    origin_links: [],
    attachments: [],
    header: None,
    preservation: None,
    weight_signals: [
      {
        target_record_id: "r0",
        value: 1.0,
        algorithm_id: "a",
        algorithm_version: "1",
        computed_at_ms: None,
      },
    ],
    relations: [
      {
        source_id: "r0",
        target_id: "r1",
        kind: @v3.RELATION_DUPLICATE,
        algorithm_id: None,
        algorithm_version: None,
        confidence: None,
        created_at_ms: None,
      },
    ],
    merge_groups: [
      {
        merged_record_id: "r0",
        member_ids: ["r1"],
        senders: [],
        member_count: 2U,
        duration_ms: 0U,
        algorithm_id: "m",
        algorithm_version: "1",
      },
    ],
    dedupe_report: None,
    origin_metas: [],
  }
  let chunks = match split(encode(batch), 1, SplitMode::FullMetadata) {
    Ok(v) => v
    Err(e) => abort("split 失败: \{e}")
  }
  assert_eq(chunks.length(), 2)
  let c0 = decode_batch(chunks[0])
  let c1 = decode_batch(chunks[1])
  assert_eq(c0.weight_signals.length(), 1)
  assert_eq(c1.weight_signals.length(), 0)
  assert_eq(c0.relations.length(), 1)
  assert_eq(c1.relations.length(), 1)
  assert_eq(c0.merge_groups.length(), 1)
  assert_eq(c1.merge_groups.length(), 1)
}

///|
test "splitBatch fullMetadata：header/preservation/dedupe_report 每片整段保留" {
  let batch : @v3.DanmakuBundle = {
    records: [rec("r0", Some(100U)), rec("r1", Some(200U))],
    origins: [],
    origin_links: [],
    attachments: [],
    header: Some({ format_version: 1U, title: Some("t"), }),
    preservation: Some({ field_losses: [], note: None, }),
    weight_signals: [],
    relations: [],
    merge_groups: [],
    dedupe_report: Some(@v3.ImportDedupeReport::default()),
    origin_metas: [],
  }
  let chunks = match split(encode(batch), 1, SplitMode::FullMetadata) {
    Ok(v) => v
    Err(e) => abort("split 失败: \{e}")
  }
  assert_eq(chunks.length(), 2)
  for c in chunks {
    let stats = summarize_ok(c)
    assert_true(stats.has_header)
    assert_true(stats.has_preservation)
    assert_true(stats.has_dedupe_report)
  }
}

///|
test "splitBatch fullMetadata：origin_metas（字段 11）每片整段保留且 meta_index 不悬空" {
  let meta : @v3.OriginMeta = {
    platform: "bili",
    format: "bili.xml",
    source_media: Some({ platform: "bili", media_id: "cid1" }),
    adapter_id: "dan_any.adapter.bili-xml",
    adapter_version: "0.1.0",
    default_fidelity: None,
    extensions: [],
  }
  let mk_origin = fn(id : String) -> @v3.OriginRecord {
    {
      id,
      meta_index: 0U,
      source_danmaku: None,
      source_author: None,
      fidelity: None,
      imported_at_ms: None,
      extensions: [],
      platform_id: "",
    }
  }
  let batch : @v3.DanmakuBundle = {
    records: [rec("r0", Some(100U)), rec("r1", Some(200U))],
    origins: [mk_origin("o0"), mk_origin("o1")],
    origin_links: [
      { record_id: "r0", origins: [{ origin_id: "o0", locator: None, raw: None }] },
      { record_id: "r1", origins: [{ origin_id: "o1", locator: None, raw: None }] },
    ],
    attachments: [],
    header: None,
    preservation: None,
    weight_signals: [],
    relations: [],
    merge_groups: [],
    dedupe_report: None,
    origin_metas: [meta],
  }
  let chunks = match split(encode(batch), 1, SplitMode::FullMetadata) {
    Ok(v) => v
    Err(e) => abort("split 失败: \{e}")
  }
  assert_eq(chunks.length(), 2)
  for c in chunks {
    let decoded = @v3.DanmakuBundle::read(@lib.BytesReader::from_bytes(c)) catch {
      _ => abort("split 分片解码失败")
    }
    assert_eq(decoded.origins.length(), 1)
    assert_eq(decoded.origin_metas.length(), 1)
    assert_eq(decoded.origin_metas[0].platform, "bili")
    assert_eq(decoded.origin_metas[0].format, "bili.xml")
  }
}
