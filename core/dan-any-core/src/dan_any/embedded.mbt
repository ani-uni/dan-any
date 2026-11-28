// dan_any 反向转换器内嵌载体（唯一归属处，2026-11-28 用户定案）。
//
// 无来源记录做语义转换时，可选把标准 DanmakuRecord 内嵌进产物（"无损还原"路径）：
//   - Embed：内嵌 hex(DanmakuRecord protobuf)，重导入经 content_digest 复核后
//     无损还原（记录 id/作者/语义全取内嵌值）
//   - Lossy：有损转换，写 "lossy" 哨兵，重导入返回 LossyReimportRejected
// 此前该编解码在 bili-common/sem、ddplay/common、baha/common 各复制一份（算法完全
// 相同，仅注释不同），会漂移；现收敛到这里，各适配器统一引用。

///|
/// 内嵌解析结果（反向转换器共享，三处适配器同构）
pub(all) enum DanAnyDecodeResult {
  /// 无字段/空串：原生弹幕（无内嵌）
  Empty
  /// "lossy"：有损转换标记——重导入必须被拒绝（LossyReimportRejected）
  Lossy
  /// 校验通过的内嵌标准弹幕（content_digest 已复核）
  Restored(@v3.DanmakuRecord)
  /// hex/protobuf 解码或摘要校验失败（输入存在但损坏）
  Invalid(String)
}

///|
/// 解析内嵌串（XML per-record 属性 / JSON per-record 字段 / PB hex）。
/// Restored 结果已复核 semantic_digest(data) == content_digest。
pub fn decode_embedded(input : String) -> DanAnyDecodeResult raise {
  if input == "" {
    return Empty
  }
  if input == LOSSY {
    return Lossy
  }
  let bytes = match hex_decode(input) {
    Some(b) => b
    None => return Invalid("dan_any hex 解码失败")
  }
  decode_embedded_bytes(bytes)
}

///|
/// bytes 版解码（PB `dan_any_ext` 直接携带 protobuf 字节时用）
pub fn decode_embedded_bytes(bytes : Bytes) -> DanAnyDecodeResult raise {
  if bytes.length() == 0 {
    return Empty
  }
  let record : @v3.DanmakuRecord = try {
    @v3.DanmakuRecord::read(@libpb.BytesReader::from_bytes(bytes))
  } catch {
    _ => return Invalid("dan_any protobuf 解码失败")
  }
  let d = match record.data {
    Some(d) => d
    None => return Invalid("内嵌 DanmakuRecord 缺少 data")
  }
  let computed : @v3.Digest = try {
    @digest.semantic_digest(d)
  } catch {
    _ => return Invalid("内嵌数据 semantic_digest 计算失败")
  }
  match record.content_digest {
    Some(stored) =>
      if stored == computed {
        Restored(record)
      } else {
        Invalid("content_digest 校验失败（内嵌数据被篡改或损坏）")
      }
    None => Invalid("内嵌 DanmakuRecord 缺少 content_digest")
  }
}

///|
/// 序列化标准弹幕记录为内嵌串（hex(DanmakuRecord protobuf)）
pub fn encode_embedded(r : @v3.DanmakuRecord) -> String raise {
  let buf : @buffer.Buffer = Buffer()
  r.write(buf)
  hex_encode(buf.to_bytes())
}

///|
/// bytes 版编码（PB `dan_any_ext` 直接写 protobuf 字节）
pub fn encode_embedded_bytes(r : @v3.DanmakuRecord) -> Bytes raise {
  let buf : @buffer.Buffer = Buffer()
  r.write(buf)
  buf.to_bytes()
}

///|
/// hex 编码（小写）
pub fn hex_encode(b : Bytes) -> String {
  let mut out = ""
  let n = b.length()
  let digits : Array[Char] = ['0', '1', '2', '3', '4', '5', '6', '7', '8', '9', 'a', 'b', 'c', 'd', 'e', 'f']
  for i in 0..<n {
    let v = b[i].to_int()
    out = out + digits[v >> 4].to_string()
    out = out + digits[v & 0xF].to_string()
  }
  out
}

///|
/// hex（大小写兼容）→ Bytes；长度奇数或含非 hex 字符返回 None
pub fn hex_decode(s : String) -> Bytes? {
  let t = s.trim().to_string()
  let n = t.length()
  if n % 2 != 0 {
    return None
  }
  let arr : FixedArray[Byte] = FixedArray::make(n / 2, (0).to_byte())
  let mut i = 0
  while i < n {
    let hi = hex_val_of(t.get_char(i))
    let lo = hex_val_of(t.get_char(i + 1))
    match (hi, lo) {
      (Some(h), Some(l)) => arr[i / 2] = ((h << 4) | l).to_byte()
      _ => return None
    }
    i += 2
  }
  Some(Bytes::from_fixedarray(arr))
}

///|
fn hex_val_of(c : Char?) -> Int? {
  match c {
    Some(ch) => {
      let v = ch.to_int()
      if v >= 48 && v <= 57 {
        Some(v - 48)
      } else if v >= 97 && v <= 102 {
        Some(v - 87)
      } else if v >= 65 && v <= 70 {
        Some(v - 55)
      } else {
        None
      }
    }
    None => None
  }
}
