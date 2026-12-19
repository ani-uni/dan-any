// 文本编码归一测试。

///|
test "normalize_text_encoding: UTF-8 BOM 剥离" {
  let input = Bytes::from_array([b'\xef', b'\xbb', b'\xbf', b'h', b'i'])
  let (out, enc) = normalize_text_encoding(input)
  assert_eq(enc, "utf-8-bom")
  assert_eq(out, b"hi")
}

///|
test "normalize_text_encoding: UTF-16LE BOM（ASCII + CJK + emoji 代理对）" {
  let input = Bytes::from_array([
    b'\xff', b'\xfe',
    b'\x48', b'\x00',
    b'\x69', b'\x00',
    b'\x20', b'\x00',
    b'\x2d', b'\x4e',
    b'\x87', b'\x65',
    b'\x20', b'\x00',
    b'\x3d', b'\xd8',
    b'\x00', b'\xde',
  ])
  let (out, enc) = normalize_text_encoding(input)
  assert_eq(enc, "utf-16le-bom")
  assert_eq(out, @utf8.encode("Hi 中文 😀"))
}

///|
test "normalize_text_encoding: UTF-16BE BOM（ASCII + CJK + emoji 代理对）" {
  let input = Bytes::from_array([
    b'\xfe', b'\xff',
    b'\x00', b'\x48',
    b'\x00', b'\x69',
    b'\x00', b'\x20',
    b'\x4e', b'\x2d',
    b'\x65', b'\x87',
    b'\x00', b'\x20',
    b'\xd8', b'\x3d',
    b'\xde', b'\x00',
  ])
  let (out, enc) = normalize_text_encoding(input)
  assert_eq(enc, "utf-16be-bom")
  assert_eq(out, @utf8.encode("Hi 中文 😀"))
}

///|
test "normalize_text_encoding: UTF-16 孤立代理替换为 U+FFFD" {
  let input = Bytes::from_array([
    b'\xff', b'\xfe',
    b'\x00', b'\xd8',
    b'\x41', b'\x00',
    b'\x00', b'\xdc',
  ])
  let (out, enc) = normalize_text_encoding(input)
  assert_eq(enc, "utf-16le-bom")
  assert_eq(out, @utf8.encode("\u{FFFD}A\u{FFFD}"))
}

///|
test "normalize_text_encoding: BOM-less UTF-16LE 启发式" {
  let bytes : Array[Byte] = []
  for ch in "Hello world" {
    let code = ch.to_int()
    bytes.push((code & 0xFF).to_byte())
    bytes.push(((code >> 8) & 0xFF).to_byte())
  }
  let (out, enc) = normalize_text_encoding(Bytes::from_iter(bytes.iter()))
  assert_eq(enc, "utf-16le")
  assert_eq(out, @utf8.encode("Hello world"))
}

///|
test "normalize_text_encoding: BOM-less UTF-16BE 启发式" {
  let bytes : Array[Byte] = []
  for ch in "Hello world" {
    let code = ch.to_int()
    bytes.push(((code >> 8) & 0xFF).to_byte())
    bytes.push((code & 0xFF).to_byte())
  }
  let (out, enc) = normalize_text_encoding(Bytes::from_iter(bytes.iter()))
  assert_eq(enc, "utf-16be")
  assert_eq(out, @utf8.encode("Hello world"))
}

///|
test "normalize_text_encoding: 二进制魔数 / 空输入原样透传" {
  let sqlite = Bytes::from_array([
    b'S', b'Q', b'L', b'i', b't', b'e', b' ', b'f',
    b'o', b'r', b'm', b'a', b't', b' ', b'3', 0,
    b'\x00', b'\x10',
  ])
  assert_eq(normalize_text_encoding(sqlite), (sqlite, "binary"))
  let gzip = Bytes::from_array([0x1f, 0x8b, 0x08, 0x00])
  assert_eq(normalize_text_encoding(gzip), (gzip, "binary"))
  let zstd = Bytes::from_array([0x28, 0xb5, 0x2f, 0xfd, 0x00])
  assert_eq(normalize_text_encoding(zstd), (zstd, "binary"))
  let zlib = Bytes::from_array([0x78, 0x9c])
  assert_eq(normalize_text_encoding(zlib), (zlib, "binary"))
  let empty = Bytes::from_array([])
  assert_eq(normalize_text_encoding(empty), (empty, "binary"))
  let protobuf = Bytes::from_array([0x0a, 0x03, 0x08, 0x96, 0x01])
  let (pb_out, pb_enc) = normalize_text_encoding(protobuf)
  assert_eq(pb_out, protobuf)
  assert_true(pb_enc != "utf-16le" && pb_enc != "utf-16be")
}

///|
test "normalize_text_encoding: 含多处偶/奇位 NUL 的二进制 protobuf 不误判为 UTF-16" {
  // 模拟 iqiyi-pb Embed 导出：前 512 字节含 >=4 个偶位 NUL，且包含奇数长度与偶数长度两种形态
  let odd_pb_arr : Array[Byte] = [b'\x0a', b'\x06', b'A', b'0', b'0', b'0', b'0', b'0']
  for i in 0..<40 {
    if i % 8 == 0 {
      odd_pb_arr.push(b'\x00')
      odd_pb_arr.push(b'\x12')
    } else {
      odd_pb_arr.push(b'\x32')
      odd_pb_arr.push(b'\x41')
    }
  }
  odd_pb_arr.push(b'\x3a')
  let odd_pb = Bytes::from_iter(odd_pb_arr.iter())
  let (odd_out, odd_enc) = normalize_text_encoding(odd_pb)
  assert_eq(odd_out, odd_pb)
  assert_eq(odd_enc, "utf-8")

  // 偶数长度但 NUL 稀疏（<25%）且含 C0 控制字符的二进制也不应被误判
  let even_pb_arr : Array[Byte] = [b'\x0a', b'\x06', b'A', b'0', b'0', b'0', b'0', b'0']
  for i in 0..<40 {
    if i % 8 == 0 {
      even_pb_arr.push(b'\x00')
      even_pb_arr.push(b'\x41')
    } else {
      even_pb_arr.push(b'\x32')
      even_pb_arr.push(b'\x41')
    }
  }
  let even_pb = Bytes::from_iter(even_pb_arr.iter())
  let (even_out, even_enc) = normalize_text_encoding(even_pb)
  assert_eq(even_out, even_pb)
  assert_eq(even_enc, "utf-8")
}

///|
test "normalize_text_encoding: BOM-less UTF-16LE 含低字节为 0 的中文字符（如一 U+4E00）仍正常识别" {
  let text = "<d p=\"1,1,25\">一二三</d>"
  let bytes : Array[Byte] = []
  for ch in text {
    let code = ch.to_int()
    bytes.push((code & 0xFF).to_byte())
    bytes.push(((code >> 8) & 0xFF).to_byte())
  }
  let (out, enc) = normalize_text_encoding(Bytes::from_iter(bytes.iter()))
  assert_eq(enc, "utf-16le")
  assert_eq(out, @utf8.encode(text))
}

///|
test "normalize_text_encoding: BOM-less UTF-16LE 含大量 CJK 与低字节为 0 汉字的弹幕文本仍可识别" {
  let text = "<d p=\"1.5,1,25,16777215\">一二三四五六七八九十甲乙丙丁戊己庚辛壬癸</d>"
  let bytes : Array[Byte] = []
  for ch in text {
    let code = ch.to_int()
    bytes.push((code & 0xFF).to_byte())
    bytes.push(((code >> 8) & 0xFF).to_byte())
  }
  let (out, enc) = normalize_text_encoding(Bytes::from_iter(bytes.iter()))
  assert_eq(enc, "utf-16le")
  assert_eq(out, @utf8.encode(text))
}

///|
test "is_binary_carrier 与 is_binary_adapter_id: 二进制判定" {
  assert_true(is_binary_carrier("pb"))
  assert_true(is_binary_carrier("binpb"))
  assert_true(is_binary_carrier("sqlite"))
  assert_true(is_binary_carrier("bundle"))
  assert_true(!is_binary_carrier("xml"))
  assert_true(!is_binary_carrier("json"))
  assert_true(!is_binary_carrier("ass"))
  assert_true(!is_binary_carrier("delimited"))
  assert_true(is_binary_adapter_id("dan_any.adapter.iqiyi-pb"))
  assert_true(is_binary_adapter_id("dan_any.adapter.danuni-v2-pb"))
  assert_true(is_binary_adapter_id("dan_any.adapter.danuni-v3-bundle"))
  assert_true(is_binary_adapter_id("dan_any.adapter.animeko-sqlite"))
  assert_true(!is_binary_adapter_id("dan_any.adapter.iqiyi-xml"))
  assert_true(!is_binary_adapter_id("dan_any.adapter.ddplay-json"))
}
