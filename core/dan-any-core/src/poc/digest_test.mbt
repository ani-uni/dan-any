// SHA-256 选型验证（计划 P0）：moonbitlang/x@0.5.9 的纯 MoonBit 实现，
// 依赖标准测试向量 + 跨目标一致性（native/js/wasm 同一套断言）。

///|
/// 将字符串按 UTF-8 编码为 Bytes
fn utf8_bytes(s : String) -> Bytes {
  let buf : @buffer.Buffer = Buffer()
  buf.write_string_utf8(s)
  buf.to_bytes()
}

///|
/// 辅助：digest 转小写 hex
fn hex(bs : FixedArray[Byte]) -> String {
  @crypto.bytes_to_hex_string(bs)
}

///|
test "SHA-256 标准向量：abc" {
  assert_eq(
    hex(@crypto.sha256(utf8_bytes("abc"))),
    "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad",
  )
}

///|
test "SHA-256 标准向量：空串" {
  assert_eq(
    hex(@crypto.sha256(utf8_bytes(""))),
    "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855",
  )
}

///|
test "SHA-256 标准向量：448位消息" {
  assert_eq(
    hex(
      @crypto.sha256(
        utf8_bytes("abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq"),
      ),
    ),
    "248d6a61d20638b8e5c026930c3e6039a33ce45964ff2167f6ecedd419db06c1",
  )
}

///|
test "SHA-256 标准向量：长消息（100万个 a）跨块处理" {
  let buf : @buffer.Buffer = Buffer()
  for _ in 0..<1_000_000 {
    buf.write_byte(b'a')
  }
  assert_eq(
    hex(@crypto.sha256(buf.to_bytes())),
    "cdc76e5c9914fb9281a1c7e284d73e67f1809a48a497200e046d39ccc7112cd0",
  )
}

///|
test "SHA-256：UTF-8 多字节文本（含中文）跨实现一致" {
  // 期望值由 Node.js 原生 crypto（独立实现）计算，三目标（native/js/wasm）一致
  assert_eq(
    hex(@crypto.sha256(utf8_bytes("你好弹幕 dan-any"))),
    "8632d4dfae64a846b7fe4b3ee41176cf5e1fa94bc47eaca6b5fd6bc7cc3d48d5",
  )
}

///|
test "SHA-256：poc 编码产物可计算稳定摘要（digest 管线 smoke）" {
  let msg : @pocproto.TestRecord = {
    id: "digest-smoke",
    position_ms: 42U,
    duration_ms: None,
    tags: [],
    labels: {},
    kind: @pocproto.TEST_KIND_UNSPECIFIED,
    created_at: None,
    content: @pocproto.TestRecord_Content::Text("digest"),
  }
  let buf : @buffer.Buffer = Buffer()
  msg.write(buf)
  let bytes = buf.to_bytes()
  let h = hex(@crypto.sha256(bytes))
  assert_eq(h.length(), 64)
  // 同一输入重复计算必须一致
  assert_eq(hex(@crypto.sha256(bytes)), h)
}
