// Storage Port（计划 §6.6）：Core 不绑定文件系统、数据库或对象存储；
// 各宿主（JS/Browser、Node/Tauri、WASM Host、Memory 测试）分别提供实现。
// 第一版最小能力：put/get/exists；流式能力待真实大文件测试后再增（计划 §12）。

///|
/// Blob 存储错误（结构化，不跨层传字符串解析——计划 §6.2）
pub(all) suberror BlobStoreError {
  BlobNotFound(Bytes) // 请求的 sha256 不存在
  DigestMismatch(Bytes) // 读取到的内容与身份不符（实现 bug 或存储损坏）
}

///|
/// BlobStore 能力：内容寻址（sha256 为身份）。put 返回内容的 sha256。
pub(open) trait BlobStore {
  fn put(self : Self, bytes : Bytes) -> Bytes raise
  fn get(self : Self, sha256 : Bytes) -> Bytes raise
  fn exists(self : Self, sha256 : Bytes) -> Bool
}

///|
/// 内存实现：测试与离线场景（计划 §9 P2：MemoryBlobStore test store）
#derive(Eq)
pub struct MemoryBlobStore {
  blobs : Map[String, Bytes] // key = sha256 hex
}

///|
pub fn MemoryBlobStore::new() -> Self {
  { blobs: Map::new(), }
}

///|
pub impl BlobStore for MemoryBlobStore with fn put(self, bytes : Bytes) -> Bytes raise {
  let key = @crypto.bytes_to_hex_string(@crypto.sha256(bytes))
  self.blobs[key] = bytes
  Bytes::from_fixedarray(@crypto.sha256(bytes))
}

///|
pub impl BlobStore for MemoryBlobStore with fn get(self, sha256 : Bytes) -> Bytes raise {
  let key = @crypto.bytes_to_hex_string(sha256)
  match self.blobs.get(key) {
    Some(bytes) => {
      // 内容寻址读取必须校验 Digest（计划 §3）
      let recomputed = @crypto.sha256(bytes)
      if Bytes::from_fixedarray(recomputed) != sha256 {
        raise BlobStoreError::DigestMismatch(sha256)
      }
      bytes
    }
    None => raise BlobStoreError::BlobNotFound(sha256)
  }
}

///|
pub impl BlobStore for MemoryBlobStore with fn exists(self, sha256 : Bytes) -> Bool {
  self.blobs.contains(@crypto.bytes_to_hex_string(sha256))
}
