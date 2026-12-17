// SQLite 载体特化流式：分块喂入 + 有界页缓存 + 逐行吐出。
//
// 思路：
// 1. ChunkedRangeSource 只持有已喂入的块（调用方边读边喂，块大小固定）。
// 2. CachedSource 用 FIFO 固定块缓存包住它，驻留页数有界（默认 64 页 ≈ 256KB）。
// 3. open_range_source 从源打开只读 DB（初始化只读 100 字节头）。
// 4. SqliteRowStream 用 BTreeCursor 逐行吐出；每读到 batch_rows 行就调用
//    row 转换助手生成小 DanmakuBundle 并交给回调，随即丢弃。
// 这样峰值内存与数据库文件大小解耦。

///| 分块字节范围源：持有 Array[Bytes] 块，按绝对偏移读取。
pub struct ChunkedRangeSource {
  chunks : Array[Bytes]
  mut total : Int
  chunk_size : Int
}

pub fn ChunkedRangeSource::new(chunk_size : Int) -> Self {
  { chunks: [], total: 0, chunk_size }
}

pub fn ChunkedRangeSource::push(self : ChunkedRangeSource, chunk : Bytes) -> Unit {
  self.chunks.push(chunk)
  self.total += chunk.length()
}

pub impl @sqlite.RangeSource for ChunkedRangeSource with fn byte_length64(self) -> Int64 {
  self.total.to_int64()
}

pub impl @sqlite.RangeSource for ChunkedRangeSource with fn read_range64(self, offset : Int64, count : Int) -> Bytes raise @sqlite.SourceError {
  let start = offset.to_int()
  if start < 0 || count < 0 || start + count > self.total {
    raise @sqlite.SourceError::RangeOutOfBounds("offset=\\{offset} count=\\{count} total=\\{self.total}")
  }
  let out : Buffer = Buffer()
  let mut pos = start
  let end = start + count
  while pos < end {
    let idx = pos / self.chunk_size
    let inner = pos % self.chunk_size
    if idx >= self.chunks.length() {
      raise @sqlite.SourceError::ShortRead("缺少块 \\{idx}")
    }
    let chunk = self.chunks[idx]
    let take = if inner + (end - pos) < chunk.length() { end - pos } else { chunk.length() - inner }
    out.write_bytesview(chunk[inner:inner + take])
    pos += take
  }
  out.to_bytes()
}

///| 从分块源打开只读 DB（有界页缓存）。
pub fn open_chunked_db(
  source : ChunkedRangeSource,
  cache_pages : Int,
) -> @sqlite.Database raise @sqlite.SqliteError {
  let cache = @sqlite.CachedSource::new(source, block_size=4096, max_pages=cache_pages)
  let limits : @sqlite.Limits = {
    max_rows: 5000000,
    max_payload_bytes: 67108864,
    max_pages: 5000000,
    max_depth: 64,
  }
  @sqlite.open_range_source(cache, limits=limits)
}
