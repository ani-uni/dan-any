// 身份 API（计划 §9 P2）：
// - UUIDv7（RFC 9562）记录 ID：纯组装函数可跨目标验证；随机源由 Host 注入。
// - OriginID：确定性生成，相同来源身份跨节点/跨目标得到相同 id。

///| UUIDv7 组装（RFC 9562 §5.1）。

///| ts_ms: Unix 毫秒（48bit）；rand_a: 12bit；rand_b: 62bit 原始随机数（version/variant 位由本函数填充）。

///|
/// 相同输入产出相同字符串（确定性，可测试）；ID 创建后不因内容编辑、转换或节点迁移而变化。
pub fn uuid7_from_parts(
  ts_ms : Int64,
  rand_a : UInt32,
  rand_b : UInt64,
) -> String {
  let b = FixedArray::make(16, b'\x00')
  // 48bit 时间戳，大端
  for i in 0..<6 {
    let shift = 40 - 8 * i
    b[i] = ((ts_ms >> shift) & 0xFF).to_byte()
  }
  // b6: version(7) 高 4bit + rand_a 高 4bit；b7: rand_a 低 8bit
  b[6] = (0x70 | ((rand_a >> 8) & 0x0F).reinterpret_as_int()).to_byte()
  b[7] = (rand_a & 0xFF).reinterpret_as_int().to_byte()
  // b8: variant(10) 高 2bit + rand_b 高 6bit；b9-b15: rand_b 剩余 56bit
  b[8] = (0x80 | ((rand_b >> 56) & 0x3F).to_int()).to_byte()
  for i in 0..<7 {
    let shift = 48 - 8 * i
    b[9 + i] = ((rand_b >> shift) & 0xFF).to_int().to_byte()
  }
  hex_uuid(b)
}

///|
/// 标准格式化 8-4-4-4-12
fn hex_uuid(b : FixedArray[Byte]) -> String {
  let digits = "0123456789abcdef"
  let out = StringBuilder()
  for i in 0..<16 {
    if i == 4 || i == 6 || i == 8 || i == 10 {
      out.write_char('-')
    }
    let v = b[i].to_int()
    out.write_char(hex_digit(digits, (v >> 4) & 0x0F))
    out.write_char(hex_digit(digits, v & 0x0F))
  }
  out.to_string()
}

///|
fn hex_digit(digits : String, i : Int32) -> Char {
  match digits.get_char(i) {
    Some(c) => c
    None => abort("hex digit index out of range")
  }
}

///|
/// 记录 ID Provider：由 Host 注入（计划 §5.3）。实现必须保证创建后 ID 稳定且不重复。
pub trait RecordIdProvider {
  fn new_record_id(self : Self) -> String
  ///| record ID 种子：转换器用它派生 ImportOptions.seed。
  ///| 默认返回 0（不参与文件哈希种子的宿主仍可工作）；确定性 Provider 覆盖为注入值。
  fn seed(self : Self) -> Int64 = _
}

///| 默认 seed：对未覆盖该方法的 Provider 返回 0，保持与旧行为一致。
impl RecordIdProvider with fn seed(self) {
  ignore(self)
  0L
}

///| 测试/离线用确定性 Provider：由调用方注入时间，内部计数器模拟随机源，保证可复现。

///|
/// 生产环境 Host 应提供系统熵源实现。
pub struct DeterministicRecordIdProvider {
  ts_ms : Int64
  counter : Ref[UInt32]
}

///|
pub fn DeterministicRecordIdProvider::new(ts_ms : Int64) -> Self {
  { ts_ms, counter: Ref(0U), }
}

///|
/// 暴露构造时注入的确定性种子（也用作 UUID7 时间戳区），
/// 供转换器从调用方注入的 provider 派生 ImportOptions.seed。
pub impl RecordIdProvider for DeterministicRecordIdProvider with fn seed(self) {
  self.ts_ms
}

///|
pub impl RecordIdProvider for DeterministicRecordIdProvider with fn new_record_id(
  self,
) {
  let n = self.counter.val
  self.counter.val = n + 1
  // rand_a 只有 12bit：计数器直接取低 12 位会在第 4096 条回绕撞已有 ID。
  // 计数器整体进 rand_b（UUID7 的 62bit 随机区），rand_a 仅作 12bit 装饰性噪声。
  let rand_a = n & 0x0FFF
  let rand_b = n.to_uint64()
  uuid7_from_parts(self.ts_ms, rand_a, rand_b)
}

///|
/// OriginID 域前缀（计划 §5.4：用途前缀防混用）
const ORIGIN_ID_PREFIX : String = "dan-any:origin:v1"

///| 平台标识规范化：trim 首尾空白 + ASCII 小写化。

///|
/// （计划 §5.4 "文本不归一"原则针对内容文本；平台/域标识属于身份材料，规范化使其跨实现稳定。）
fn normalize_platform(s : String) -> String {
  s.trim().to_lower().to_owned()
}

///| 确定性 OriginID：sha256(前缀 ++ 规范化身份材料) → 64 位 hex 字符串。

///| 相同来源身份跨目标/跨节点结果一致；不同 domain 不冲突（材料含 platform）。

///|
/// 无平台稳定 ID 时由调用方改用文档 Digest + 定位信息构造材料（计划 §5.4）。
pub fn origin_id_v1(
  platform : String,
  media_id~ : String = "",
  danmaku_id~ : String = "",
  author_id~ : String = "",
) -> String {
  let buf : Buffer = Buffer()
  buf.write_string_utf8(ORIGIN_ID_PREFIX)
  write_field(buf, normalize_platform(platform))
  write_field(buf, danmaku_id.trim().to_owned())
  write_field(buf, media_id.trim().to_owned())
  write_field(buf, author_id.trim().to_owned())
  sha256_hex(buf.to_bytes())
}

///|
/// 字段编码：长度前缀（u32_be）+ UTF-8 字节，消除拼接歧义
fn write_field(buf : Buffer, s : String) -> Unit {
  let b = utf8_len_prefixed(s)
  write_u32_be(buf, b.length().reinterpret_as_uint())
  buf.write_bytesview(b)
}

///|
fn utf8_len_prefixed(s : String) -> Bytes {
  let tmp : Buffer = Buffer()
  tmp.write_string_utf8(s)
  tmp.to_bytes()
}

///|
fn write_u32_be(buf : Buffer, v : UInt32) -> Unit {
  buf.write_byte(((v >> 24) & 0xFF).reinterpret_as_int().to_byte())
  buf.write_byte(((v >> 16) & 0xFF).reinterpret_as_int().to_byte())
  buf.write_byte(((v >> 8) & 0xFF).reinterpret_as_int().to_byte())
  buf.write_byte((v & 0xFF).reinterpret_as_int().to_byte())
}

///|
/// sha256 → 64 位小写 hex
fn sha256_hex(bytes : Bytes) -> String {
  @crypto.bytes_to_hex_string(@crypto.sha256(bytes))
}

///| 从输入字节派生 record ID 种子：SHA-256 前 8 字节大端转 Int64。
///| 同一文件恒定；不同文件几乎不可能碰撞。与 created_at_ms 无关。
pub fn seed_from_bytes(bytes : Bytes) -> Int64 {
  let d = @crypto.sha256(bytes)
  let mut v : UInt64 = 0UL
  for i in 0..<8 {
    v = (v << 8) | d[i].to_uint64()
  }
  v.reinterpret_as_int64()
}

///| 构造平台作用域限定弹幕 ID（`<scope>:<raw_id>`；`raw_id` 为空返回空串，`scope` 为空返回 `raw_id`）。
pub fn scoped_danmaku_id(scope : String, raw_id : String) -> String {
  if raw_id == "" {
    ""
  } else if scope == "" {
    raw_id
  } else {
    "\{scope}:\{raw_id}"
  }
}

///| 无官方弹幕 ID 时的稳定 origin 退化材料追踪器：按语义内容摘要（sha256 hex）+ 出现次序生成
///| `digest:<hex>:<occ>`，不受坏条跳过或容器重排影响，保证导出→重导入往返稳定。
pub struct DigestOriginTracker {
  counts : Map[String, Int]
}

///|
pub fn DigestOriginTracker::new() -> Self {
  { counts: Map([]) }
}

///|
pub fn DigestOriginTracker::next_fallback_danmaku_id(
  self : Self,
  digest : @v3.Digest,
) -> String {
  let hex = @crypto.bytes_to_hex_string(digest.value)
  let occ = match self.counts.get(hex) {
    Some(n) => n
    None => 0
  }
  self.counts[hex] = occ + 1
  "digest:\{hex}:\{occ}"
}
