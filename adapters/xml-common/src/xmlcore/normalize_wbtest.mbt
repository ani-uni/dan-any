// xmlcore 单元测试：命名实体语义解码 + 归一化规则 + 位置映射。

///|
test "实体表：来自 moonbit-community/html 的 WHATWG 表，含多码点实体" {
  // &nbsp; 按语义是 NBSP（U+00A0），不是空格也不是字面串
  assert_eq(lookup_named_entity("nbsp"), Some("\u{00A0}"))
  assert_eq(lookup_named_entity("ensp"), Some("\u{2002}"))
  assert_eq(lookup_named_entity("hellip"), Some("\u{2026}"))
  assert_eq(lookup_named_entity("mdash"), Some("\u{2014}"))
  assert_eq(lookup_named_entity("amp"), Some("&"))
  assert_eq(lookup_named_entity("lt"), Some("<"))
  // 多码点实体：U+2242 + U+0338
  assert_eq(lookup_named_entity("NotEqualTilde"), Some("\u{2242}\u{338}"))
  // 表外
  assert_eq(lookup_named_entity("noSuchEntity"), None)
}

///|
test "归一化：命名实体按语义落成真实字符" {
  let n = normalize_xml("<d>a&nbsp;b&hellip;c</d>")
  assert_eq(n.text, "<d>a\u{00A0}b\u{2026}c</d>")
  assert_eq(n.named_entities, 2)
  assert_eq(n.dropped_chars, 0)
  assert_eq(n.escaped_parts, 0)
}

///|
test "归一化：5 个预定义实体与数字引用留给解析器" {
  let src = "<d>a&amp;b&lt;c&gt;d&quot;e&apos;f&#160;g&#x1F600;h</d>"
  let n = normalize_xml(src)
  assert_eq(n.text, src)
  assert_eq(n.named_entities, 0)
  assert_eq(n.escaped_parts, 0)
}

///|
test "归一化：裸 & 与表外实体只转义 &，保留字面量" {
  let n = normalize_xml("<d>a & b</d>")
  assert_eq(n.text, "<d>a &amp; b</d>")
  assert_eq(n.escaped_parts, 1)

  let n2 = normalize_xml("<d>&foo;</d>")
  assert_eq(n2.text, "<d>&amp;foo;</d>")
  assert_eq(n2.escaped_parts, 1)
  assert_eq(n2.named_entities, 0)
}

///|
test "归一化：非法码点的数字引用只转义 &" {
  let n = normalize_xml("<d>&#0;x&#xD800;y</d>")
  assert_eq(n.text, "<d>&amp;#0;x&amp;#xD800;y</d>")
  assert_eq(n.escaped_parts, 2)
}

///|
test "归一化：非法控制字符剔除并计数" {
  let n = normalize_xml("<d>a\u{01}b\u{02}c</d>")
  assert_eq(n.text, "<d>abc</d>")
  assert_eq(n.dropped_chars, 2)
  assert_true(n.repair_summary().contains("剔除"))
}

///|
test "归一化：文本内 CR 转 &#13;，属性内空白转数字引用" {
  let n = normalize_xml("<d>a\rb\rc</d>")
  assert_eq(n.text, "<d>a&#13;b&#13;c</d>")
  assert_eq(n.preserved_crs, 2)

  let n2 = normalize_xml("<d p=\"a\tb\nc\rd\">x</d>")
  assert_eq(n2.text, "<d p=\"a&#9;b&#10;c&#13;d\">x</d>")
  assert_eq(n2.escaped_parts, 3)
}

///|
test "归一化：内容里 ]]> 与属性里 < 转义" {
  let n = normalize_xml("<d>a]]>b</d>")
  assert_eq(n.text, "<d>a]]&gt;b</d>")
  assert_eq(n.escaped_parts, 1)

  let n2 = normalize_xml("<d p=\"a<b\">x</d>")
  assert_eq(n2.text, "<d p=\"a&lt;b\">x</d>")
  assert_eq(n2.escaped_parts, 1)
}

///|
test "归一化：注释 / CDATA / PI 内部不改写，只剔除非法字符" {
  let n = normalize_xml("<d><!-- &nbsp; --><![CDATA[&nbsp;]]></d>")
  assert_eq(n.text, "<d><!-- &nbsp; --><![CDATA[&nbsp;]]></d>")
  assert_eq(n.named_entities, 0)

  let n2 = normalize_xml("<d><!-- a\u{01}b --></d>")
  assert_eq(n2.text, "<d><!-- ab --></d>")
  assert_eq(n2.dropped_chars, 1)
}

///|
test "归一化：无修复的输入保持逐字节不变，摘要为空" {
  let src = "<?xml version=\"1.0\" encoding=\"UTF-8\"?><i><chatid>42</chatid><d p=\"1,1,25,0,0,0,a,1,1\">正文</d></i>"
  let n = normalize_xml(src)
  assert_eq(n.text, src)
  assert_eq(n.repair_summary(), "")
}

///|
test "位置映射：无修复时字节偏移与原文一致" {
  let src = "<i><d>a</d></i>"
  let n = normalize_xml(src)
  // "<d>" 起点 3，原始字节 3
  assert_eq(n.byte_offset(3), 3)
  assert_eq(n.byte_range(3, 10), (3, 7))
}

///|
test "位置映射：非 BMP 字符按 4 字节计" {
  let src = "<i>😀<d>x</d></i>"
  let n = normalize_xml(src)
  // "<i>" 3 u16 / 3 字节；emoji 2 u16 / 4 字节 → '<d>' 在 u16 5，字节 7
  assert_eq(n.byte_offset(5), 7)
}

///|
test "位置映射：替换/剔除后仍能切回原始字节" {
  // 头部含 emoji + 裸 & + 非法控制字符，记录在它们之后
  let src = "<i>😀 & \u{01}<d p=\"1\">x</d></i>"
  let n = normalize_xml(src)
  assert_true(n.text.contains("<d p=\"1\">"))
  // 归一化串里 "<d" 的位置
  let idx = match n.text.find("<d ") {
    Some(v) => v
    None => fail("归一化串缺少 <d")
  }
  let (off, len) = n.byte_range(idx, idx + 12)
  // 直接按原始字节切出来比对
  let orig = @utf8.encode(src)
  let slice = Bytes::from_array(Array::makei(len, i => orig[off + i]))
  assert_eq(@utf8.decode(slice), "<d p=\"1\">x</")
}

///|
test "长文档每 512 u16 打锚点，映射仍正确" {
  let mut body = ""
  let mut i = 0
  while i < 1000 {
    body = body + "中"
    i += 1
  }
  let src = "<i>\{body}<d>x</d></i>"
  let n = normalize_xml(src)
  // 每 512 u16 一个锚点，1015 u16 命中 1 次（含起始锚点共 2 个）
  assert_true(n.anchors.length() >= 2)
  let idx = match n.text.find("<d>") {
    Some(v) => v
    None => fail("缺少 <d>")
  }
  // 1000 个 CJK 各 3 字节 → <d> 字节偏移 = 3 + 3000
  assert_eq(n.byte_offset(idx), 3 + 3000)
}
