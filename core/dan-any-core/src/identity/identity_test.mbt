// identity 测试（计划 §9 P2 验收）

///|
test "UUIDv7 RFC 9562 样例：组装与官方示例一致" {
  // RFC 9562 附录 B 正例：017f22e2-79b0-7cc3-98c4-dc0c0c07398f
  // unix_ts_ms = 0x017f22e279b0 = 1645557742000，rand_a = 0xCC3，rand_b 原始 62bit
  let ts : Int64 = 1645557742000L
  let rand_a : UInt32 = 0xCC3U
  // 官方样例 b8-b15 = 0x98c4dc0c0c07398f；variant 位 10 已在高位——rand_b 原始 62bit = 去掉 variant 位
  let full_b : UInt64 = 0x98C4DC0C0C07398FUL
  let rand_b = full_b & 0x3FFFFFFFFFFFFFFFUL
  assert_eq(
    uuid7_from_parts(ts, rand_a, rand_b),
    "017f22e2-79b0-7cc3-98c4-dc0c0c07398f",
  )
}

///|
test "UUIDv7 确定性 Provider：同参数同 ID，多次生成不重复" {
  let p = DeterministicRecordIdProvider::new(1764312000000L)
  let ids = []
  for _ in 0..<8 {
    ids.push(RecordIdProvider::new_record_id(p))
  }
  // 全部是合法 UUIDv7 格式（8-4-4-4-12，version 位 = 7）
  for id in ids {
    assert_eq(id.length(), 36)
    assert_eq(id.get_char(14), Some('7'))
    // variant 位 = 8/9/a/b
    assert_true(
      id.get_char(19) is Some(c) &&
      (c == '8' || c == '9' || c == 'a' || c == 'b'),
    )
  }
  // 不重复（两两比较）
  for i in 0..<ids.length() {
    for j in 0..<ids.length() {
      if i != j {
        assert_not_eq(ids[i], ids[j])
      }
    }
  }
}

///|
/// UUIDv7 只有 12bit rand_a：计数器直接取低位会在 4096 条后回绕，
/// 同一 ts_ms 下产生重复 ID。大批量导入（几十万条）必须避免。
test "确定性 Provider：超过 4096 条仍不重复" {
  let p = DeterministicRecordIdProvider::new(1764312000000L)
  let seen : Map[String, Bool] = Map([])
  for _ in 0..<10000 {
    let id = RecordIdProvider::new_record_id(p)
    assert_true(!seen.contains(id))
    seen[id] = true
  }
}

///|
test "OriginID：相同来源身份跨目标一致（固定向量）" {
  // 该向量同时由 TS 侧 conformance 独立实现计算（interop/origin.test.ts）
  assert_eq(
    origin_id_v1(
      "bilibili",
      media_id="BV1xx411c7mD",
      danmaku_id="123456789",
      author_id="midhash-abc",
    ),
    "6fb82b6cac5cd81a827d7166ace885912f7bbea47974c43c4d2b4548ff53e148",
  )
}

///|
test "OriginID：平台标识规范化（大小写/空白）结果一致" {
  let a = origin_id_v1(" Bilibili ", danmaku_id="123")
  let b = origin_id_v1("bilibili", danmaku_id="123")
  assert_eq(a, b)
  // 固定向量（conformance/vectors/origin_id.json 的 platform-normalized 用例）
  assert_eq(a, "739326fa5c6adea14f0a9c34f6b1efb06cce0de9ef5ceb0f966be0aec9cb7e3f")
}

///|
test "OriginID：不同 domain 不冲突" {
  let a = origin_id_v1("bilibili", danmaku_id="123")
  let b = origin_id_v1("youku", danmaku_id="123")
  assert_not_eq(a, b)
  // 固定向量（conformance/vectors/origin_id.json 的 different-domain 用例）
  assert_eq(b, "7fb05975fd507b5cfab07b91059ca99ed50adda565338749177a8b25554a5b93")
}

///|
test "OriginID：身份材料变化产生不同 ID" {
  let base = origin_id_v1("danuni", danmaku_id="abc")
  assert_not_eq(base, origin_id_v1("danuni", danmaku_id="abd"))
  assert_not_eq(base, origin_id_v1("danuni", danmaku_id="abc", media_id="m1"))
  // 不带可选材料与空材料一致
  assert_eq(
    base,
    origin_id_v1("danuni", danmaku_id="abc", media_id="", author_id=""),
  )
}

///|
test "scoped_danmaku_id：作用域拼接与空值处理" {
  assert_eq(scoped_danmaku_id("old", "100"), "old:100")
  assert_eq(scoped_danmaku_id("new", "100"), "new:100")
  assert_eq(scoped_danmaku_id("", "100"), "100")
  assert_eq(scoped_danmaku_id("old", ""), "")
}

///|
test "DigestOriginTracker：同摘要按出现次序递增、不同摘要互不干扰" {
  let tracker = DigestOriginTracker::new()
  let d1 : @v3.Digest = { algorithm: "sha256", value: Bytes::from_array([b'\xab', b'\xcd']) }
  let d2 : @v3.Digest = { algorithm: "sha256", value: Bytes::from_array([b'\x01', b'\x02']) }
  assert_eq(tracker.next_fallback_danmaku_id(d1), "digest:abcd:0")
  assert_eq(tracker.next_fallback_danmaku_id(d2), "digest:0102:0")
  assert_eq(tracker.next_fallback_danmaku_id(d1), "digest:abcd:1")
}

///|
test "seed_from_bytes：同字节同种子，异字节异种子" {
  let s1 = seed_from_bytes(b"abc")
  let s2 = seed_from_bytes(b"abc")
  let s3 = seed_from_bytes(b"abd")
  assert_eq(s1, s2)
  assert_not_eq(s1, s3)
}
