// Provenance 测试（计划 §9 P2：可追溯完整输入文件及原始记录；有损记录可查询）

///|
/// 来源样例
fn origin_lossy(id : String) -> @v3.OriginRecord {
  {
    id,
    platform: "bilibili",
    format: "bilibili.xml",
    source_media: Some({ platform: "bilibili", media_id: "BV1xx", }),
    source_danmaku: None,
    source_author: None,
    adapter_id: "dan_any.bilibili-xml",
    adapter_version: "1.0.0",
    fidelity: Some({
      byte_fidelity: @v3.FIDELITY_EXACT_BYTE,
      semantic_fidelity: @v3.FIDELITY_PARTIAL,
      note: Some("相对字号量化为像素"),
    }),
    imported_at_ms: Some(1764312000000UL),
    extensions: [],
  }
}

///|
fn origin_exact(id : String) -> @v3.OriginRecord {
  {
    id,
    platform: "danuni",
    format: "danuni.v2.json",
    source_media: None,
    source_danmaku: None,
    source_author: None,
    adapter_id: "dan_any.danuni-json",
    adapter_version: "1.0.0",
    fidelity: Some({
      byte_fidelity: @v3.FIDELITY_EXACT_BYTE,
      semantic_fidelity: @v3.FIDELITY_EXACT_SEMANTIC,
      note: None,
    }),
    imported_at_ms: None,
    extensions: [],
  }
}

///|
test "records_with_loss：有损来源被查出，无损来源不误报" {
  let origins = [origin_lossy("o-lossy"), origin_exact("o-clean")]
  let links : Array[@v3.OriginLink] = [
    {
      record_id: "rec-a",
      origins: [{ origin_id: "o-lossy", locator: None, raw: None, }],
    },
    {
      record_id: "rec-b",
      origins: [{ origin_id: "o-clean", locator: None, raw: None, }],
    },
  ]
  assert_eq(records_with_loss(origins, links), ["rec-a"])
}

///|
test "records_with_loss：多来源去重" {
  let origins = [origin_lossy("o-1"), origin_lossy("o-2")]
  let links : Array[@v3.OriginLink] = [
    {
      record_id: "rec-a",
      origins: [
        { origin_id: "o-1", locator: None, raw: None, },
        { origin_id: "o-2", locator: None, raw: None, },
      ],
    },
  ]
  assert_eq(records_with_loss(origins, links), ["rec-a"])
}

///|
test "FidelityStats：字节保留与语义保真分开统计" {
  let origins = [
    origin_lossy("o-lossy"), // byte exact + semantic lossy
    origin_exact("o-clean"), // byte exact + semantic exact
  ]
  let stats = fidelity_stats(origins)
  assert_eq(stats.total_records, 2)
  assert_eq(stats.byte_exact, 2)
  assert_eq(stats.semantic_lossy, 1)
}

///|
test "语义损失 + 原始字节完整：v2 Compatible 场景可还原" {
  // v2 Compatible = "被兼容处理过、可能丢失信息" —— v3 中：
  // 字节保留 EXACT_BYTE（原始可恢复）+ 语义 PARTIAL（有损失）两者独立成立
  let f = origin_lossy("o-1").fidelity.unwrap()
  assert_true(byte_exact(f))
  assert_true(semantic_lossy(f))
}

///|
test "端到端追溯：record → link → origin → locator 定位原始记录" {
  // 计划 §9 P2 验收：可追溯完整输入文件及原始记录
  let store = @storage.MemoryBlobStore::new()
  let raw_file = Bytes::from_array([0x78, 0x6d, 0x6c]) // 模拟 XML 文件
  let sha = @storage.BlobStore::put(store, raw_file)
  let origins = [origin_exact("o-file")]
  let links : Array[@v3.OriginLink] = [
    {
      record_id: "rec-1",
      origins: [
        {
          origin_id: "o-file",
          locator: Some({
            locator: @v3.RecordLocator_Locator::ByteRange({
              offset: 0UL,
              length: 3UL,
            }),
          }),
          raw: Some({ sha256: sha, size_bytes: Some(3UL), }),
        },
      ],
    },
  ]
  // 从 RawBlobRef 取回完整文件字节并校验身份
  let fetched = @storage.BlobStore::get(store, sha)
  assert_eq(fetched, raw_file)
  assert_true(@digest.verify_blob(fetched, @digest.blob_digest(raw_file)))
  // locator 指向文件内单条记录范围
  guard links[0].origins[0].locator is Some(loc)
  guard loc.locator is @v3.RecordLocator_Locator::ByteRange(rng)
  assert_eq(rng.offset, 0UL)
  assert_eq(rng.length, 3UL)
}
