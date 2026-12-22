///|
fn ascii_bytes(s : String) -> Bytes {
  let arr : Array[Byte] = []
  for c in s.to_array() {
    arr.push(c.to_int().to_byte())
  }
  Bytes::from_array(arr)
}

///|
fn hex_of_bytes(bytes : Bytes) -> String {
  let digits = "0123456789abcdef"
  let sb = StringBuilder()
  for b in bytes {
    let v = b.to_int()
    sb.write_char(digits.get_char(v >> 4).unwrap())
    sb.write_char(digits.get_char(v & 0xF).unwrap())
  }
  sb.to_string()
}

///|
test "hmac_sha256 RFC 2104 vectors" {
  let rfc_case2 = @watermark.hmac_sha256(
    ascii_bytes("Jefe"),
    ascii_bytes("what do ya want for nothing?"),
  )
  assert_eq(
    hex_of_bytes(rfc_case2),
    "5bdcc146bf60754e6a042426089575c75a003f089d2739839dec58b964ec3843",
  )
  let rfc_case1 = @watermark.hmac_sha256(
    Bytes::from_array(Array::make(20, b'\x0b')),
    ascii_bytes("Hi There"),
  )
  assert_eq(
    hex_of_bytes(rfc_case1),
    "b0344c61d8db38535ca8afceaf0bf12b881dc200c9833da726e9376c2e32cff7",
  )
  let rfc_case6 = @watermark.hmac_sha256(
    Bytes::from_array(Array::make(131, b'\xaa')),
    ascii_bytes("Test Using Larger Than Block-Size Key - Hash Key First"),
  )
  assert_eq(
    hex_of_bytes(rfc_case6),
    "60e431591ee0b67f0d8a26aacbf5b77f8e0bc6213728c5140546040f0ee37f54",
  )
}

///|
test "payload roundtrip and resource match" {
  let secret = "test-secret-0123456789"
  let resource = "episode:123"
  let ts = 1700000000000L
  let payload = @watermark.build_trace_payload(
    secret, resource, ts, b'\xAB', b'\xCD',
  )
  assert_eq(payload.to_array().length(), 76)
  let (visible, _) = @watermark.obfuscate_visible_text("测试水印", 123U)
  let text = @watermark.inject_into_text("hello", visible, payload, true)
  let decoded = @watermark.decode_watermark(
    text,
    secret,
    expected_resource_key=Some(resource),
  )
  assert_true(decoded.valid)
  assert_eq(decoded.reason, "")
  assert_eq(decoded.deployment_tag.length(), 4)
  assert_eq(decoded.resource_hash.length(), 8)
  assert_eq(decoded.resource_matched, Some(true))
  assert_eq(decoded.timestamp_minutes, (ts / 60000L).to_uint())
  assert_eq(@watermark.strip_zero_width(text), "测试水印 hello")
}

///|
test "decode failure reasons and resource_matched variants" {
  let secret = "test-secret-0123456789"
  let payload = @watermark.build_trace_payload(
    secret, "res-a", 1700000000000L, b'\x01', b'\x02',
  )
  let text = "prefix " + payload + " suffix"
  let wrong = @watermark.decode_watermark(text, "wrong-secret-123456")
  assert_true(!wrong.valid)
  assert_eq(wrong.reason, "invalid-signature")
  let missing = @watermark.decode_watermark("no payload here", secret)
  assert_true(!missing.valid)
  assert_eq(missing.reason, "signature-not-found")
  let no_secret = @watermark.decode_watermark(text, "   ")
  assert_true(!no_secret.valid)
  assert_eq(no_secret.reason, "missing-secret")
  let no_expected = @watermark.decode_watermark(text, secret)
  assert_true(no_expected.valid)
  assert_eq(no_expected.resource_matched, None)
  let other = @watermark.decode_watermark(
    text,
    secret,
    expected_resource_key=Some("res-b"),
  )
  assert_true(other.valid)
  assert_eq(other.resource_matched, Some(false))
  let trimmed_secret = @watermark.decode_watermark(
    text,
    "  \{secret}  ",
    expected_resource_key=Some("res-a"),
  )
  assert_true(trimmed_secret.valid)
  assert_eq(trimmed_secret.resource_matched, Some(true))
}

///|
test "zero width helpers and text sanitization" {
  let dirty = "a\u{200B}b\u{200C}c\u{200D}d\u{2060}e"
  assert_eq(@watermark.strip_zero_width(dirty), "abcde")
  assert_eq(
    @watermark.sanitize_watermark_text("\u{200B}Hello\u{0007}World\u{2060}"),
    "Hello World",
  )
  assert_eq(@watermark.sanitize_watermark_text("  ab\n\t"), "ab")
  assert_eq(@watermark.sanitize_watermark_text("正常水印"), "正常水印")
}

///|
test "obfuscate_visible_text deterministic and xorshift seeded" {
  let (a, sa) = @watermark.obfuscate_visible_text("水印文本", 42U)
  let (b, sb) = @watermark.obfuscate_visible_text("水印文本", 42U)
  assert_eq(a, b)
  assert_eq(sa, sb)
  assert_eq(@watermark.strip_zero_width(a), "水印文本")
  assert_true(@watermark.strip_zero_width(a) != a)
  let (c, sc) = @watermark.obfuscate_visible_text("水印文本", 43U)
  assert_true(a != c || sa != sc)
  let (single, s1) = @watermark.obfuscate_visible_text("甲", 0U)
  assert_eq(single, "甲")
  assert_eq(s1, 0x9E3779B9U)
}

///|
test "create_schedule deterministic, bounded and starts at first_sec" {
  let (sched1, st1) = @watermark.create_schedule(120000U, 30, 5, 3, 7U)
  let (sched2, st2) = @watermark.create_schedule(120000U, 30, 5, 3, 7U)
  assert_eq(sched1, sched2)
  assert_eq(st1, st2)
  assert_eq(sched1[0], 5000U)
  assert_true(sched1.length() <= 3)
  assert_true(sched1.length() >= 2)
  for i in 1..<sched1.length() {
    assert_true(sched1[i] > sched1[i - 1])
    assert_true(sched1[i] <= 120000U)
  }
  let (short, _) = @watermark.create_schedule(30000U, 30, 5, 10, 7U)
  assert_eq(short, [5000U])
  let (none, _) = @watermark.create_schedule(120000U, 30, 5, 0, 7U)
  assert_eq(none.length(), 0)
}

///|
test "inject_into_text prefix and suffix forms" {
  assert_eq(
    @watermark.inject_into_text("原文", "水印", "\u{200B}", true),
    "水印\u{200B} 原文",
  )
  assert_eq(
    @watermark.inject_into_text("原文", "水印", "\u{200B}", false),
    "原文 水印\u{200B}",
  )
  assert_eq(@watermark.build_trace_payload("", "r", 0L, b'\x00', b'\x00'), "")
}

///|
fn marker_check_of(text : String) -> String {
  let body = text.trim().to_owned()
  let segments : Array[String] = []
  for part in body.split("|") {
    segments.push(part.to_owned())
  }
  segments[segments.length() - 1]
}

///|
fn hex_prefix8(bytes : Bytes) -> String {
  let hex = hex_of_bytes(bytes)
  hex[:8].to_owned()
}

///|
fn expect_corrupted(text : String) -> Unit raise {
  let expected = text.trim().to_owned()
  match @watermark.decode_export_marker(text) {
    @watermark.ExportMarkerDecode::Corrupted(raw) => assert_eq(raw, expected)
    _ => fail("expected Corrupted for \{text}")
  }
}

///|
test "export marker：管道分隔纯文本，无 JSON 与可被过滤/转义的特殊字符" {
  let marker = @watermark.encode_export_marker(
    "3.5.1",
    "pure",
    "ddplay-json",
    ["tencent", "bili"],
  )
  assert_eq(
    marker,
    "DANANY|1|3.5.1|pure|ddplay-json|bili+tencent|\{marker_check_of(marker)}",
  )
  let segments : Array[String] = []
  for part in marker.split("|") {
    segments.push(part.to_owned())
  }
  assert_eq(segments.length(), 7)
  assert_eq(marker_check_of(marker).length(), 8)
  for c in marker.to_array() {
    assert_true(
      (c >= 'A' && c <= 'Z') ||
      (c >= 'a' && c <= 'z') ||
      (c >= '0' && c <= '9') ||
      c == '.' ||
      c == '_' ||
      c == '+' ||
      c == '-' ||
      c == '|',
    )
  }
  for forbidden in "{}[]\"' :,<>&;\\".to_array() {
    assert_false(marker.contains(forbidden.to_string()))
  }
  assert_false(marker.contains("\\"))
  assert_false(marker.contains(" "))
}

///|
test "export marker：check8 为前缀 SHA-256 的前 4 字节小写十六进制" {
  let marker = @watermark.encode_export_marker("3.5.1", "pure", "ddplay-json", [
    "bili",
  ])
  let prefix = "DANANY|1|3.5.1|pure|ddplay-json|bili"
  assert_eq(marker, "\{prefix}|\{hex_prefix8(Bytes::from_array(@crypto.sha256(ascii_bytes(prefix))))}")
  let check = marker_check_of(marker)
  for c in check.to_array() {
    assert_true((c >= '0' && c <= '9') || (c >= 'a' && c <= 'f'))
  }
  assert_eq(
    marker_check_of(@watermark.encode_export_marker("3.5.1", "pure", "x", [])),
    hex_prefix8(Bytes::from_array(@crypto.sha256(ascii_bytes("DANANY|1|3.5.1|pure|x|unknown")))),
  )
}

///|
test "export marker：encode/decode roundtrip" {
  let marker = @watermark.encode_export_marker(
    "3.5.1",
    "pure",
    "ddplay-json",
    ["tencent", "bili"],
  )
  match @watermark.decode_export_marker(marker) {
    @watermark.ExportMarkerDecode::Valid(info) => {
      assert_eq(info.schema_ver, 1)
      assert_eq(info.client_ver, "3.5.1")
      assert_eq(info.mode, "pure")
      assert_eq(info.transformer, "ddplay-json")
      assert_eq(info.sources, ["bili", "tencent"])
      assert_eq(info.raw, marker)
    }
    _ => fail("expected Valid")
  }
  match
    @watermark.decode_export_marker("  \{marker}\n") {
    @watermark.ExportMarkerDecode::Valid(info) => {
      assert_eq(info.raw, marker)
      assert_eq(info.sources, ["bili", "tencent"])
    }
    _ => fail("expected Valid for trimmed text")
  }
  let lossy_prefix = "DANANY|1|9.9.9|lossy|bili-xml|unknown"
  let lossy = "\{lossy_prefix}|\{hex_prefix8(Bytes::from_array(@crypto.sha256(ascii_bytes(lossy_prefix))))}"
  assert_eq(@watermark.encode_export_marker("9.9.9", "lossy", "bili-xml", []), lossy)
  match @watermark.decode_export_marker(lossy) {
    @watermark.ExportMarkerDecode::Valid(info) => {
      assert_eq(info.mode, "lossy")
      assert_eq(info.sources, [])
      assert_eq(info.client_ver, "9.9.9")
    }
    _ => fail("expected Valid for unknown sources")
  }
}

///|
test "export marker：非标记文本返回 NotMarker" {
  assert_true(@watermark.decode_export_marker("") is NotMarker)
  assert_true(@watermark.decode_export_marker("普通弹幕 text") is NotMarker)
  assert_true(@watermark.decode_export_marker("danany|1|3.5.1|pure|x|bili|00000000") is NotMarker)
  assert_true(@watermark.decode_export_marker(" DANANY") is NotMarker)
  assert_true(@watermark.decode_export_marker("xx DANANY|1|3.5.1|pure|x|bili|00000000") is NotMarker)
  assert_true(@watermark.decode_export_marker("{}\"c\":\"dan-any\"}") is NotMarker)
}

///|
test "export marker：损坏的 DANANY 标记返回 Corrupted 并保留原文" {
  let marker = @watermark.encode_export_marker("3.5.1", "pure", "ddplay-json", ["bili"])
  expect_corrupted("DANANY|1|3.5.1|pure|ddplay-json|bili|badcheck")
  expect_corrupted("DANANY|1|3.5.1|pure|ddplay-json|bili|0000000")
  expect_corrupted("DANANY|1|3.5.1|pure|ddplay-json|bili|0000000000")
  expect_corrupted("\{marker}X")
  assert_true(@watermark.decode_export_marker("DANANY") is NotMarker)
  assert_true(@watermark.decode_export_marker("DANANYX|1|3.5.1|pure|ddplay-json|bili|\{marker_check_of(marker)}") is NotMarker)
  expect_corrupted("DANANY|")
  expect_corrupted("DANANY|1")
  expect_corrupted("DANANY|1|3.5.1|pure|ddplay-json|bili")
  expect_corrupted("DANANY|2|3.5.1|pure|ddplay-json|bili|\{marker_check_of(marker)}")
  expect_corrupted("DANANY|0|3.5.1|pure|ddplay-json|bili|\{marker_check_of(marker)}")
  expect_corrupted("DANANY|1||pure|ddplay-json|bili|\{marker_check_of(marker)}")
  expect_corrupted("DANANY|1|3.5.1|pure|ddplay-json|bili|\{marker_check_of(marker).to_upper()}")
  let tampered = marker.replace(old="|pure|", new="|lossy|")
  assert_true(tampered != marker)
  expect_corrupted(tampered)
  expect_corrupted(marker.replace(old="|bili|", new="|bili+tencent|"))
  expect_corrupted(marker.replace(old="ddplay-json", new="ddplay json"))
  expect_corrupted(marker.replace(old="ddplay-json", new="ddplay\"json"))
  expect_corrupted(marker.replace(old="ddplay-json", new="ddplay.json"))
  expect_corrupted("DANANY|1|3.5.1|pure|ddplay-json|bili++tencent|\{marker_check_of(marker)}")
  expect_corrupted("DANANY|1|3.5.1|pure|ddplay-json||\{marker_check_of(marker)}")
  expect_corrupted("DANANY|1|3.5.1|pure|ddplay-json|bili|extra|\{marker_check_of(marker)}")
}

///|
test "export marker：非法字符净化与来源去重排序" {
  let sanitized = @watermark.encode_export_marker(
    "3.5.1 (mbt)",
    "pure mode",
    "dan_any.transformer.ddplay json",
    ["b", "a", "b", "c d"],
  )
  let prefix = "DANANY|1|3.5.1--mbt-|pure-mode|dan_any.transformer.ddplay-json|a+b+c-d"
  assert_eq(sanitized, "\{prefix}|\{marker_check_of(sanitized)}")
  assert_eq(
    marker_check_of(sanitized),
    hex_prefix8(Bytes::from_array(@crypto.sha256(ascii_bytes(prefix)))),
  )
  let empty_tokens = @watermark.encode_export_marker("", "", "", [])
  assert_eq(empty_tokens, "DANANY|1|unknown|unknown|unknown|unknown|\{marker_check_of(empty_tokens)}")
  match @watermark.decode_export_marker(empty_tokens) {
    @watermark.ExportMarkerDecode::Valid(info) => {
      assert_eq(info.client_ver, "unknown")
      assert_eq(info.sources, [])
    }
    _ => fail("expected Valid")
  }
  let unicode = @watermark.encode_export_marker("版本", "pure", "x", ["弹幕"])
  match @watermark.decode_export_marker(unicode) {
    @watermark.ExportMarkerDecode::Valid(info) => {
      assert_eq(info.client_ver, "--")
      assert_eq(info.sources, ["--"])
    }
    _ => fail("expected Valid")
  }
}

///|
test "export marker：与用户水印载荷互不串扰" {
  let secret = "test-secret-0123456789"
  let payload = @watermark.build_trace_payload(
    secret, "episode:1", 1700000000000L, b'\x01', b'\x02',
  )
  let (visible, _) = @watermark.obfuscate_visible_text("水印", 9U)
  let watermarked = @watermark.inject_into_text("正文", visible, payload, true)
  assert_true(@watermark.decode_export_marker(watermarked) is NotMarker)

  let marker = @watermark.encode_export_marker("3.5.1", "pure", "x", ["bili"])
  assert_true(!@watermark.decode_watermark(marker, secret).valid)
  assert_eq(@watermark.decode_watermark(marker, secret).reason, "signature-not-found")
  assert_eq(@watermark.strip_zero_width(marker), marker)
}



///|
test "export marker：来源按字典序而非内置长度序排列（yt+bili → bili+yt）" {
  let marker = @watermark.encode_export_marker("3.5.1", "pure", "x", ["yt", "bili"])
  assert_true(marker.has_prefix("DANANY|1|3.5.1|pure|x|bili+yt|"))
  let marker2 = @watermark.encode_export_marker("3.5.1", "pure", "x", ["bili", "yt"])
  assert_eq(marker, marker2)
  match @watermark.decode_export_marker(marker) {
    @watermark.ExportMarkerDecode::Valid(info) => {
      assert_eq(info.sources, ["bili", "yt"])
    }
    _ => fail("expected Valid")
  }
}
