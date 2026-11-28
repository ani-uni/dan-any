// BlobStore 测试（计划 §9 P2 验收：put/get/exists 和 Digest 校验通过）

///|
test "MemoryBlobStore：put → exists → get 往返" {
  let store = MemoryBlobStore::new()
  let data = Bytes::from_array([0x01, 0x02, 0x03])
  let sha = BlobStore::put(store, data)
  assert_eq(sha.length(), 32)
  assert_true(BlobStore::exists(store, sha))
  let fetched = BlobStore::get(store, sha)
  assert_eq(fetched, data)
}

///|
test "MemoryBlobStore：内容寻址去重（同内容 put 不产生新身份）" {
  let store = MemoryBlobStore::new()
  let a = BlobStore::put(store, Bytes::from_array([0xaa]))
  let b = BlobStore::put(store, Bytes::from_array([0xaa]))
  assert_eq(a, b)
}

///|
test "MemoryBlobStore：不存在 → 结构化 BlobNotFound" {
  let store = MemoryBlobStore::new()
  let result : Result[Bytes, Error] = Ok(
    BlobStore::get(store, Bytes::make(32, b'\x00')),
  ) catch {
    e => Err(e)
  }
  assert_true(result is Err(_))
}

///|
test "MemoryBlobStore：身份与内容不符 → 结构化 DigestMismatch" {
  // 人为构造损坏场景：写入后篡改存储内容
  let store = MemoryBlobStore::new()
  let data = Bytes::from_array([0x01])
  let sha = BlobStore::put(store, data)
  // 模拟存储损坏：直接改 map（MemoryBlobStore 是测试实现，可注入损坏）
  store.blobs[@crypto.bytes_to_hex_string(sha)] = Bytes::from_array([0x02])
  let result : Result[Bytes, Error] = Ok(BlobStore::get(store, sha)) catch {
    e => Err(e)
  }
  assert_true(result is Err(_))
}

///|
test "Blob digest helper：blob_digest 与 verify_blob 一致" {
  let data = Bytes::from_array([0xde, 0xad])
  let d = @digest.blob_digest(data)
  assert_eq(d.algorithm, "sha256")
  assert_true(@digest.verify_blob(data, d))
  let wrong : @v3.Digest = { ..d, value: Bytes::make(32, b'\x00'), }
  assert_true(!@digest.verify_blob(data, wrong))
}
