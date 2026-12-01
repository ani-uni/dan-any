// 组件 ABI v1：所有 adapter 组件共用同一导出面。
// - JS 目标：Bytes ↔ Uint8Array（字符串/元信息用 UTF-8 编码）
// - WASM/WASM-GC 目标：标量 + 字节缓冲（与 dan-any 主 ABI 相同生命周期）
//
// 导出：
//   component_info()          → AdapterInfo JSON 字节
//   component_detect(bytes)   → 1 命中 / 0 未命中（使用已解压的 normalized_bytes）
//   component_import(bytes)   → ImportBatch 二进制（原始字节内嵌附件）
//   component_export(bytes)   → 目标格式字节（ImportBatch 二进制输入）

///| 组件持有的 adapter 实例
let adapter : &@adapter_api.DanmakuAdapter = @adapter.DanuniV2JsonAdapter::new()
let transformer : &@adapter_api.DanmakuTransformer = @adapter.DanuniV2JsonTransformer::new()

///| AdapterInfo → JSON 字节
#export_name("component_info")
pub fn component_info() -> Bytes {
  let info = @adapter_api.DanmakuAdapter::info(adapter)
  let text = "{\"id\":\"\{info.id}\",\"version\":\"\{info.version}\",\"format\":\"\{@adapter_api.AdapterInfo::format_string(info)}\"}"
  @utf8.encode(text)
}

///| 检测（输入需已解压）
#export_name("component_detect")
pub fn component_detect(bytes : Bytes) -> Int32 {
  if @adapter_api.DanmakuAdapter::detect(adapter, bytes) {
    1
  } else {
    0
  }
}

///| 导入：原始字节 → ImportBatch（内嵌原始字节附件）
#export_name("component_import")
pub fn component_import(bytes : Bytes) -> Bytes {
  let idp = @identity.DeterministicRecordIdProvider::new(1L)
  let r : Result[@v3.ImportBatch, Error] = try Ok(
    @adapter_api.DanmakuAdapter::import_bytes(adapter, bytes, idp),
  ) catch { e => Err(e) }
  let batch = match r {
    Ok(b) => b
    Err(_) => return Bytes::make(0, b'\x00')
  }
  let attachments = batch.attachments
  attachments.push({
    sha256: Bytes::make(32, b'\x00'),
    data: bytes,
  })
  let out : @v3.ImportBatch = { ..batch, attachments }
  encode_batch(out)
}

///| 导出：ImportBatch → 目标格式字节
#export_name("component_export")
pub fn component_export(bytes : Bytes) -> Bytes {
  let batch = try @v3.ImportBatch::read(@lib.BytesReader::from_bytes(bytes)) catch {
    _ => return Bytes::make(0, b'\x00')
  }
  let r : Result[Bytes, Error] = try Ok(
    @adapter_api.DanmakuTransformer::export_bytes(transformer, batch),
  ) catch { e => Err(e) }
  match r {
    Ok(b) => b
    Err(_) => Bytes::make(0, b'\x00')
  }
}

///| 编码 ImportBatch（错误处理）
fn encode_batch(b : @v3.ImportBatch) -> Bytes {
  let r : Result[Bytes, Error] = try Ok({
    let buf : @buffer.Buffer = Buffer()
    b.write(buf)
    buf.to_bytes()
  }) catch { e => Err(e) }
  match r {
    Ok(bytes) => bytes
    Err(_) => Bytes::make(0, b'\x00')
  }
}
