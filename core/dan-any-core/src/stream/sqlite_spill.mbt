// ABI/WASM SQLite 有界流式路径：宿主持有 DB 字节，MoonBit 只持有有界页缓存。
//
// 与 CLI FileRangeSource 对称：宿主（JS/WASM）在 OP_IMPORT_PUSH 时把每块字节
// 交给宿主存储（如 IndexedDB/内存 Map/Blob），并注册一个 range reader 回调；
// MoonBit 侧用 HostRangeSource + CachedSource 随机读页，逐行吐出，
// DB 主体不进入 MoonBit 堆。四目标统一：内存与 DB 文件大小解耦。

///| 宿主字节存储接口（由绑定层注入）。

///|
/// read(offset, count) 返回恰好 count 字节；越界/短读由宿主处理。
pub struct HostByteStore {
  byte_length : () -> Int64
  read_range : (Int64, Int32) -> Bytes
}

///|
pub fn HostByteStore::new(
  byte_length : () -> Int64,
  read_range : (Int64, Int32) -> Bytes,
) -> Self {
  { byte_length, read_range, }
}

///|
/// 模块级宿主存储表（按会话 handle 区分；单实例内会话串行使用）。
let host_byte_stores : Ref[Map[UInt32, HostByteStore]] = Ref(Map([]))

///|
/// 注册宿主字节存储（由 ABI 层在 OPEN 后调用）。
pub fn register_host_byte_store(handle : UInt32, store : HostByteStore) -> Unit {
  host_byte_stores.val[handle] = store
}

///|
/// 释放宿主字节存储（CLOSE）。
pub fn unregister_host_byte_store(handle : UInt32) -> Unit {
  host_byte_stores.val.remove(handle)
}

///|
/// 把宿主存储适配为 moonsqlitefile 的 RangeSource。
pub struct HostRangeSource {
  store : HostByteStore
}

///|
pub impl @sqlite.RangeSource for HostRangeSource with fn byte_length64(self) -> Int64 {
  (self.store.byte_length)()
}

///|
pub impl @sqlite.RangeSource for HostRangeSource with fn read_range64(
  self,
  offset : Int64,
  count : Int32,
) -> Bytes raise @sqlite.SourceError {
  let data = (self.store.read_range)(offset, count)
  if data.length() != count {
    raise @sqlite.SourceError::ShortRead("host range short read")
  }
  data
}

///|
/// 从宿主存储打开 bounded SQLite DB 并逐行吐出。
pub fn stream_sqlite_from_host(
  store : HostByteStore,
  emit : (@v3.DanmakuBundle) -> Unit,
) -> Result[Unit, String] {
  let source = HostRangeSource::{ store, }
  let limits : @sqlite.Limits = {
    max_rows: 5000000,
    max_payload_bytes: 1073741824,
    max_pages: 5000000,
    max_depth: 64,
  }
  let cache : Result[@sqlite.CachedSource, String] = Ok(
    @sqlite.CachedSource::new(source, block_size=4096, max_pages=64),
  ) catch {
    _ => Err("cache init failed")
  }
  let c = match cache {
    Err(e) => return Err(e)
    Ok(v) => v
  }
  let len = (store.byte_length)()
  let slen = (store.byte_length)()
  let db = @sqlite.open_range_source(c, limits~) catch {
    _ => return Err("open failed len=\{slen}")
  }
  let root = match @animeko_db.danmaku_root_page(db) {
    Some(r) => r
    None => return Err("no danmaku table")
  }
  let idp = @identity.DeterministicRecordIdProvider::new(0L)
  let r : Result[Unit, Unit] = try {
    @animeko_db.import_db_stream(db, root, false, idp, emit)
    Ok(())
  } catch {
    _ => Err(())
  }
  match r {
    Ok(_) => Ok(())
    Err(_) => Err("stream failed len=\{len}")
  }
}

///|
/// 宿主存储组件请求编码：length 查询（op=0）。
pub fn encode_store_length_request() -> Bytes {
  let buf : Buffer = Buffer()
  buf.write_byte(0)
  buf.to_bytes()
}

///|
/// 宿主存储组件请求编码：range 读（op=1 + u64_be(offset) + u32_be(len)）。
pub fn encode_store_read_request(offset : Int64, count : Int32) -> Bytes {
  let buf : Buffer = Buffer()
  buf.write_byte(1)
  let x = offset.reinterpret_as_uint64()
  for i in 0..<8 {
    let shift = (7 - i) * 8
    buf.write_byte(((x >> shift) & 0xFFUL).to_int().to_byte())
  }
  let n = count.reinterpret_as_uint()
  for i in 0..<4 {
    buf.write_byte(
      ((n >> ((3 - i) * 8)) & 0xFFU).reinterpret_as_int().to_byte(),
    )
  }
  buf.to_bytes()
}

///|
/// 取会话注册的宿主字节存储。
pub fn host_byte_store(handle : UInt32) -> HostByteStore? {
  host_byte_stores.val.get(handle)
}

///|
/// 当前活跃会话 handle（ABI 会话串行；SET_STORE 时设置）。
let current_stream_handle : Ref[UInt32] = Ref(0U)

///|
pub fn set_current_stream_handle(h : UInt32) -> Unit {
  current_stream_handle.val = h
}

///|
pub fn current_handle() -> UInt32 {
  current_stream_handle.val
}
