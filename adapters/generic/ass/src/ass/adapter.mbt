// ASS 适配器：优先 raw 还原，其次解析可见 Dialogue。

///|
pub struct AssAdapter {
}

///|
pub fn AssAdapter::new() -> Self {
  AssAdapter::{} 
}

///|
fn looks_like_ass(text : String) -> Bool {
  (text.contains("[Script Info]") || text.contains("[Events]")) &&
  (text.contains("Dialogue:") || text.contains("Comment:"))
}

///|
pub impl @adapter_api.DanmakuAdapter for AssAdapter with fn info(self) {
  ignore(self)
  {
    id: ASS_ADAPTER_ID,
    version: ASS_ADAPTER_VERSION,
    platform: ASS_PLATFORM,
    carrier: "ass",
    format_version: None,
    source: None,
  }
}

///|
pub impl @adapter_api.DanmakuAdapter for AssAdapter with fn detect(self, bytes) {
  ignore(self)
  let text = try @utf8.decode(bytes) catch { _ => return false }
  looks_like_ass(text)
}

///|
pub impl @adapter_api.DanmakuAdapter for AssAdapter with fn import_bytes(self, bytes, idp) {
  ignore(self)
  let text = try @utf8.decode(bytes) catch {
    _ => raise @adapter_api.AdapterError::MalformedInput("ASS 输入不是 UTF-8")
  }
  match restore_raw_ass(text, bytes, idp) {
    Some(batch) => {
      batch.attachments.push({
        sha256: Bytes::from_array(@crypto.sha256(bytes)),
        data: bytes,
      })
      batch
    }
    None => parse_visible_ass(text, bytes, idp, AssOptions::default())
  }
}


///| 统一流式接口：所有 adapter 都以 parse_stream(self) 创建有状态会话。
pub impl @adapter_api.StreamParsable for AssAdapter with fn new_stream(self) -> @adapter_api.ChunkAccumulatingStream {
  @adapter_api.ChunkAccumulatingStream::new(self)
}

///| 逐行单遍解析：每个 Dialogue/Comment 行是一个 item；header 为事件区之前的字节。
pub fn AssAdapter::streaming(self : AssAdapter) -> @import_contract.StreamingAdapter {
  {
    carrier: fn() {
      @import_contract.CarrierSpec::LineItems({
        markers: ["Dialogue:", "Comment:"],
      })
    },
    parse_context: fn(header : Bytes) -> @import_contract.ImportContext? {
      let _ = try @utf8.decode(header.clamped_view()) catch {
        _ => return None
      }
      let ctx = @import_contract.line_context(
        header,
        fn(mini : Bytes, idp : &@identity.RecordIdProvider) -> @v3.ImportBatch? {
          let adapter : &@adapter_api.DanmakuAdapter = self
          let r : Result[@v3.ImportBatch, Error] = try Ok(
            adapter.import_bytes(mini, idp),
          ) catch {
            e => Err(e)
          }
          match r {
            Ok(b) => Some(b)
            Err(_) => None
          }
        },
        fn(_n) { false },
        fn(o, ordinal) {
          // 可见行 origin id 用 ass-line:<index>，逐行解析时 index 恒 0，必须按全局序号重算。
          let id = @identity.origin_id_v1(
            ASS_PLATFORM,
            danmaku_id="ass-line:\{ordinal}",
          )
          { ..o, id, }
        },
      )
      // 整份输入若含内嵌 raw 标记，Whole 路径会走 raw 还原；逐行可见解析无法
      // 还原，此时用整份解析结果整体替换 collector（保留 raw 优先级）。
      let finalize : (Bytes, @import_contract.BatchCollector) -> Unit = fn(
        full : Bytes,
        collector : @import_contract.BatchCollector,
      ) {
        let text = try @utf8.decode(full.clamped_view()) catch {
          _ => return
        }
        let has_raw = text.contains(";DanAnyV3:") ||
          text.contains(";RawPb:") ||
          text.contains(";Raw:")
        let adapter : &@adapter_api.DanmakuAdapter = self
        let dummy = @identity.DeterministicRecordIdProvider::new(0L)
        let batch = try adapter.import_bytes(full, dummy) catch {
          _ => return
        }
        if has_raw {
          collector.replace_with(batch)
        } else {
          // 可见行路径：批次级 notes/losses 与 Whole 一致，逐行重复的按整份覆盖。
          collector.replace_preservation(batch)
        }
      }
      match ctx {
        Some(c) => Some({ ..c, finalize: Some(finalize) })
        None => None
      }
    },
  }
}
