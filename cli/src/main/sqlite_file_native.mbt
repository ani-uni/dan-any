// native SQLite 文件直读：FileRangeSource 从磁盘按需读取页，
// 数据库主体不进入内存；配合 CachedSource 有界驻留页，峰值与 DB 大小解耦。
struct FileRangeSource {
  file : @fs.File
  size : Int64
}

impl @sqlite.RangeSource for FileRangeSource with fn byte_length64(self) -> Int64 {
  self.size
}

impl @sqlite.RangeSource for FileRangeSource with fn read_range64(self, offset : Int64, count : Int) -> Bytes raise @sqlite.SourceError {
  if offset < 0L || count < 0 || offset + count.to_int64() > self.size {
    raise @sqlite.SourceError::RangeOutOfBounds("offset=\{offset} count=\{count}")
  }
  let arr = FixedArray::make(count, b'\x00')
  let n = try self.file.read_into_at(arr.mut_view(), position=offset) catch {
    _ => raise @sqlite.SourceError::HostFailure("read_at failed")
  }
  if n != count {
    raise @sqlite.SourceError::ShortRead("got \{n} expected \{count}")
  }
  Bytes::from_array(arr[:])
}

fn try_sqlite_direct(out_path : String?, input_path : String) -> Unit? {
  match out_path {
    Some(p) if p != "-" => {
      let out = try @fs.create(p) catch { _ => return None }
      defer out.close()
      let path = input_path
      let file = try @fs.open(path, mode=@fs.Mode::ReadOnly) catch { _ => return None }
      defer file.close()
      let size = try @fs.file_size(path) catch { _ => return None }
      let source = FileRangeSource::{ file, size }
      let limits : @sqlite.Limits = { max_rows: 5000000, max_payload_bytes: 1073741824, max_pages: 5000000, max_depth: 64 }
      let db = try @sqlite.open_range_source(@sqlite.CachedSource::new(source, block_size=4096, max_pages=64), limits=limits) catch { _ => return None }
      let root = match @animeko_db.danmaku_root_page(db) {
        Some(r) => r
        None => return None
      }
      let idp = @identity.DeterministicRecordIdProvider::new(0L)
      // 帧编码：varint(len) + DanmakuRecord protobuf（与 stream-import 其它路径一致）。
      let emit = fn(batch : @v3.ImportBatch) {
        let frame : Buffer = Buffer()
        for r in batch.records {
          let tmp : Buffer = Buffer()
          let wr : Result[Unit, Unit] = try { r.write(tmp); Ok(()) } catch { _ => Err(()) }
          match wr {
            Ok(_) => {
              let bytes = tmp.to_bytes()
              let mut n = bytes.length()
              while n >= 0x80 {
                frame.write_byte(((n & 0x7F) | 0x80).to_byte())
                n = n / 128
              }
              frame.write_byte(n.to_byte())
              frame.write_bytesview(bytes[:])
            }
            Err(_) => ()
          }
        }
        let w : Result[Unit, Unit] = try { out.write(frame.to_bytes()[:]); Ok(()) } catch { _ => Err(()) }
        ignore(w)
      }
      let r : Result[Unit, Unit] = try {
        @animeko_db.import_db_stream(db, root, false, idp, emit)
        Ok(())
      } catch { _ => Err(()) }
      match r {
        Ok(_) => Some(())
        Err(_) => None
      }
    }
    _ => None
  }
}
