// P0 PoC 测试：工具链与类型映射验证（计划 §10）。
// 这些测试同时跑 Native/JS/WASM 三目标：moon test --target native/js/wasm

///|
/// 辅助：编码为 Bytes
fn encode_record(msg : @pocproto.TestRecord) -> Bytes raise {
  let buf : @buffer.Buffer = (Buffer() : @buffer.Buffer)
  msg.write(buf)
  buf.to_bytes()
}

///|
/// 辅助：从 Bytes 解码
fn decode_record(bytes : Bytes) -> @pocproto.TestRecord raise {
  @pocproto.TestRecord::read(@lib.BytesReader::from_bytes(bytes))
}

///|
test "全字段往返：编码 → 解码 → 相等（覆盖 string/uint32/optional/repeated/map/enum/WKT/oneof-text）" {
  let msg : @pocproto.TestRecord = {
    id: "rec-001",
    position_ms: 123456U,
    duration_ms: Some(65000U),
    tags: ["a", "b", "字幕"],
    labels: { "lang": "zh", "src": "bili" },
    kind: @pocproto.TEST_KIND_TEXT,
    created_at: Some(@protobuf.Timestamp::{ seconds: 1764312000L, nanos: 0, }),
    content: @pocproto.TestRecord_Content::Text("你好弹幕"),
  }
  let bytes = encode_record(msg)
  let decoded = decode_record(bytes)
  assert_eq(decoded, msg)
}

///|
test "oneof bytes 分支：Native(Bytes) 往返" {
  let payload : Bytes = Bytes::from_array([0x00, 0xff, 0x10, 0x7f])
  let msg : @pocproto.TestRecord = {
    id: "rec-002",
    position_ms: 1U,
    duration_ms: None,
    tags: [],
    labels: {},
    kind: @pocproto.TEST_KIND_NATIVE,
    created_at: None,
    content: @pocproto.TestRecord_Content::Native(payload),
  }
  let decoded = decode_record(encode_record(msg))
  guard! decoded.content is Native(b)
  assert_eq(b, payload)
}

///|
test "oneof NotSet：未设置分支往返保持" {
  let msg : @pocproto.TestRecord = {
    id: "rec-003",
    position_ms: 0U,
    duration_ms: None,
    tags: [],
    labels: {},
    kind: @pocproto.TEST_KIND_UNSPECIFIED,
    created_at: None,
    content: @pocproto.TestRecord_Content::NotSet,
  }
  let decoded = decode_record(encode_record(msg))
  assert_eq(decoded.content, @pocproto.TestRecord_Content::NotSet)
}

///|
test "optional 存在性：Some(0) 与 None 在 proto3 零值下必须区分" {
  let encode = (duration_ms : UInt32?) => {
    let msg : @pocproto.TestRecord = {
      id: "x",
      position_ms: 0U,
      duration_ms,
      tags: [],
      labels: {},
      kind: @pocproto.TEST_KIND_UNSPECIFIED,
      created_at: None,
      content: @pocproto.TestRecord_Content::NotSet,
    }
    encode_record(msg)
  }
  let d1 = decode_record(encode(Some(0U)))
  let d2 = decode_record(encode(None))
  assert_eq(d1.duration_ms, Some(0U))
  assert_eq(d2.duration_ms, None)
}

///|
test "map 字段往返" {
  let msg : @pocproto.TestRecord = {
    id: "m",
    position_ms: 5U,
    duration_ms: None,
    tags: [],
    labels: { "k1": "v1", "k2": "中文值", "k3": "" },
    kind: @pocproto.TEST_KIND_UNSPECIFIED,
    created_at: None,
    content: @pocproto.TestRecord_Content::NotSet,
  }
  let decoded = decode_record(encode_record(msg))
  assert_eq(decoded.labels.get("k1"), Some("v1"))
  assert_eq(decoded.labels.get("k2"), Some("中文值"))
  assert_eq(decoded.labels.get("k3"), Some(""))
  assert_eq(decoded.labels.length(), 3)
}

///|
test "未知枚举值：open enum 生成 Unknown 变体，decode 保留不丢失" {
  // 直接写一个未知枚举值 99 到 field 8
  let buf : @buffer.Buffer = (Buffer() : @buffer.Buffer)
  @lib.write_varint(buf, 64UL) // field 8 << 3 | varint
  @lib.write_enum(buf, @lib.Enum(99U))
  let bytes = buf.to_bytes()
  let decoded = decode_record(bytes)
  guard! decoded.kind is @pocproto.TestKind::Unknown(e)
  assert_eq(e.0, 99U)
  // 再编码后未知值不丢失（转发语义由 Unknown 变体支撑）
  let re_decoded = decode_record(encode_record(decoded))
  guard! re_decoded.kind is @pocproto.TestKind::Unknown(e2)
  assert_eq(e2.0, 99U)
}

///|
test "未知字段：runtime decode 跳过（丢弃），其余字段完好 —— Raw 兜底策略的依据" {
  // 手工构造：field 1 (id="ok") + 未知 field 15 (varint 777) + field 2 (position_ms=42)
  let buf : @buffer.Buffer = (Buffer() : @buffer.Buffer)
  @lib.write_varint(buf, 10UL) // field 1, length-delimited
  @lib.write_string(buf, "ok")
  @lib.write_varint(buf, 120UL) // 未知 field 15, varint
  @lib.write_varint(buf, 777UL)
  @lib.write_varint(buf, 16UL) // field 2, varint
  @lib.write_uint32(buf, 42U)
  let raw = buf.to_bytes()
  let decoded = decode_record(raw)
  // 未知字段被静默跳过：id 与 position_ms 完好
  assert_eq(decoded.id, "ok")
  assert_eq(decoded.position_ms, 42U)
  // 把 decoded 重新编码，未知字段已丢失 —— 这就是计划 §12 已验证结论
  let re_encoded = encode_record(decoded)
  let re_decoded = decode_record(re_encoded)
  assert_eq(re_decoded.id, "ok")
  assert_eq(re_decoded.position_ms, 42U)
  // Raw 兜底约定：调用方必须同时持有 raw bytes（raw 比重编码更长，证明未知字段只在 raw 里）
  assert_true(raw.length() > re_encoded.length())
}

///|
test "畸形输入：length 前缀超过剩余字节必须抛错而非返回半成品" {
  let buf : @buffer.Buffer = (Buffer() : @buffer.Buffer)
  @lib.write_varint(buf, 10UL) // field 1, length-delimited
  @lib.write_varint(buf, 100UL) // 声明长度 100
  @lib.write_string(buf, "short") // 实际只有 5 字节
  let raw = buf.to_bytes()
  let result : Result[Unit, Error] = Ok(decode_record(raw) |> ignore) catch {
    e => Err(e)
  }
  assert_true(result is Err(_))
}

///|
test "空消息与空字段：全默认值往返" {
  let msg : @pocproto.TestRecord = {
    id: "",
    position_ms: 0U,
    duration_ms: None,
    tags: [],
    labels: {},
    kind: @pocproto.TEST_KIND_UNSPECIFIED,
    created_at: None,
    content: @pocproto.TestRecord_Content::NotSet,
  }
  let decoded = decode_record(encode_record(msg))
  assert_eq(decoded.id, "")
  assert_eq(decoded.position_ms, 0U)
  assert_eq(decoded.tags.length(), 0)
  assert_eq(decoded.labels.length(), 0)
}
