// xml 单元测试：命名实体语义解码 + 归一化规则 + 位置映射。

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

// ---------------------------------------------------------------------------
// 结构修复（按需开启；默认关闭，行为与严格 XML 一致）
// ---------------------------------------------------------------------------

///|
fn repair_opts() -> NormalizeOptions {
  { text_only_elements: ["d"], repair_structure: true }
}

///|
/// 按归一化下标切出原始字节并解码
fn orig_slice(
  n : Normalized,
  orig : Bytes,
  idx : Int32,
  len : Int32,
) -> String raise {
  let (off, blen) = n.byte_range(idx, idx + len)
  @utf8.decode(
    Bytes::from_array(Array::makei(blen, i => orig[off + i])).clamped_view(),
  )
}

///|
/// 默认选项不启用结构修复：与 normalize_xml 完全一致
test "结构修复：默认选项下行为不变" {
  let src = "<i><d>前<b>中</b>后</d>"
  let n = normalize_xml_with(
    src,
    { text_only_elements: [], repair_structure: false },
  )
  assert_eq(n.text, src)
  assert_eq(n.text, normalize_xml(src).text)
  assert_eq(n.repair_summary(), "")
}

///|
/// 文本叶子元素内的未转义 `<` 一律按字面量转义——不论后面是空格、符号，
/// 还是能构成标签名的字符（CJK / 泰文数字 / `<b>` 这类标签状片段）
test "结构修复：<d> 内容按纯文本处理，未转义 < 转义为字面量" {
  let src = "<i><d>Ciallo～(∠・ω< )⌒★</d><d><——无处不在</d><d>前<b>中</b>后</d><d>a<长久的>b</d><d>o(๑><๑）</d></i>"
  let n = normalize_xml_with(src, repair_opts())
  assert_eq(
    n.text,
    "<i><d>Ciallo～(∠・ω&lt; )⌒★</d><d>&lt;——无处不在</d><d>前&lt;b>中&lt;/b>后</d><d>a&lt;长久的>b</d><d>o(๑>&lt;๑）</d></i>",
  )
  assert_eq(n.escaped_parts, 6)
  assert_true(n.repair_summary().contains("转义非法片段 6 处"))
}

///|
/// 自身结束标签与 CDATA 仍是标记；祖先的结束标签也不吞（错配交给严格解析器报错）
test "结构修复：<d> 内的结束标签与 CDATA 仍是标记" {
  let src = "<i><d>a</d><d><![CDATA[x<y]]></d></i>"
  let n = normalize_xml_with(src, repair_opts())
  assert_eq(n.text, src)
  assert_eq(n.escaped_parts, 0)

  // 祖先的结束标签同样是标记：不开结构修复时原样放行，错配留给严格解析器报错
  let mismatch = "<i><d>x</i>"
  let text_only : NormalizeOptions = { text_only_elements: ["d"], repair_structure: false }
  assert_eq(normalize_xml_with(mismatch, text_only).text, mismatch)
}

///|
/// 注释 / PI / `<!` 在叶子内也是字面量：未转义的正文若以 `<!--` 开头，
/// 当成真注释会把后面的 `</d><d>…` 一直吞到文件尾
test "结构修复：<d> 内未转义的 <!-- / <? / <! 按字面量，不当成注释 / PI" {
  let src = "<i><d>a<!-- c -->b<?pi?>c<!3</d><d>x</d></i>"
  let n = normalize_xml_with(src, repair_opts())
  assert_eq(n.text, "<i><d>a&lt;!-- c -->b&lt;?pi?>c&lt;!3</d><d>x</d></i>")
  assert_eq(n.escaped_parts, 3)
  assert_eq(n.auto_closed_tags, 0)
  assert_eq(n.dropped_tails, 0)
}

///|
/// 叶子内的 `<![CDATA[` 只有找得到 `]]>` 才是 CDATA；没有闭合的同样会吞到文件尾，
/// 按字面量处理
test "结构修复：<d> 内没有闭合的 <![CDATA[ 按字面量" {
  let src = "<i><d>a<![CDATA[b</d><d>c</d></i>"
  let n = normalize_xml_with(src, repair_opts())
  assert_eq(n.text, "<i><d>a&lt;![CDATA[b</d><d>c</d></i>")
  assert_eq(n.escaped_parts, 1)
  assert_eq(n.dropped_tails, 0)
  // 不开纯文本规则时仍是原来的行为（特殊区段不改写）
  assert_eq(normalize_xml(src).text, src)
}

///|
test "结构修复：文件末尾未闭合的元素补全结束标签" {
  let n = normalize_xml_with("<i><d>a</d>\n", repair_opts())
  assert_eq(n.text, "<i><d>a</d>\n</i>")
  assert_eq(n.auto_closed_tags, 1)
  assert_true(n.repair_summary().contains("补全"))

  let n2 = normalize_xml_with("<i><a><b>x", repair_opts())
  assert_eq(n2.text, "<i><a><b>x</b></a></i>")
  assert_eq(n2.auto_closed_tags, 3)

  // 正常闭合的文档不变
  let ok = "<i><d>a</d></i>"
  let n3 = normalize_xml_with(ok, repair_opts())
  assert_eq(n3.text, ok)
  assert_eq(n3.repair_summary(), "")
}

///|
test "结构修复：根元素闭合后又出现元素时忽略该闭合标签" {
  // 中途 </i>、之后继续追加、文件末尾没有 </i>（增量追加型爬虫产物的形态）
  let n = normalize_xml_with("<i><d>a</d></i><d>b</d>", repair_opts())
  assert_eq(n.text, "<i><d>a</d><d>b</d></i>")
  assert_eq(n.stray_end_tags, 1)
  assert_eq(n.auto_closed_tags, 1)
  assert_true(n.repair_summary().contains("闭合"))

  let n2 = normalize_xml_with("<i><d>a</d></i>\n<d>b</d></i>", repair_opts())
  assert_eq(n2.text, "<i><d>a</d>\n<d>b</d></i>")
  assert_eq(n2.stray_end_tags, 1)
  assert_eq(n2.auto_closed_tags, 0)

  // 其后只有空白 / 注释：这是真正的结尾，不动
  let tail = "<i><d>a</d></i>\n<!-- end -->"
  let n3 = normalize_xml_with(tail, repair_opts())
  assert_eq(n3.text, tail)
  assert_eq(n3.stray_end_tags, 0)
}

///|
test "结构修复：文件末尾不完整的片段剔除并计数" {
  // 正文写到一半
  let n = normalize_xml_with("<i><d>a</d><d p=\"1\">partial", repair_opts())
  assert_eq(n.text, "<i><d>a</d></i>")
  assert_eq(n.dropped_tails, 1)
  assert_eq(n.auto_closed_tags, 1)
  assert_true(n.repair_summary().contains("不完整"))

  // 起始标签没写完
  assert_eq(
    normalize_xml_with("<i><d>a</d><d p=\"1", repair_opts()).text,
    "<i><d>a</d></i>",
  )
  // 结束标签没写完
  assert_eq(
    normalize_xml_with("<i><d>a</d><d>x</", repair_opts()).text,
    "<i><d>a</d></i>",
  )
  // 注释 / CDATA 没写完
  assert_eq(
    normalize_xml_with("<i><d>a</d><!-- partial", repair_opts()).text,
    "<i><d>a</d></i>",
  )
  assert_eq(
    normalize_xml_with("<i><d>a</d><d><![CDATA[partial", repair_opts()).text,
    "<i><d>a</d></i>",
  )
}

///|
test "结构修复：位置映射——含裸 < 的记录与其后的记录都切回原始字节" {
  let src = "<i><d>ω< )⌒</d><d p=\"2\">后</d></i>"
  let n = normalize_xml_with(src, repair_opts())
  let orig = @utf8.encode(src)
  // 第一条：归一化串里是 &lt;，原始字节里是裸 <
  let first = match n.text.find("<d>ω") {
    Some(v) => v
    None => fail("缺少第一条")
  }
  assert_eq(orig_slice(n, orig, first, 15), "<d>ω< )⌒</d>")
  // 第二条：在修复点之后
  let second = match n.text.find("<d p=\"2\">") {
    Some(v) => v
    None => fail("缺少第二条")
  }
  assert_eq(orig_slice(n, orig, second, 14), "<d p=\"2\">后</d>")
}

///|
/// 纯删除（剔除非法字符）的前后在归一化串上是同一下标：终点落在该处取删除**之前**
test "位置映射：终点恰在纯删除处时取删除前的原始位置" {
  // 记录之后紧跟一个被剔除的非法字符：记录的区间不应把它包进来
  let src = "<i><d>a</d>\u{01}<d>b</d></i>"
  let n = normalize_xml(src)
  let orig = @utf8.encode(src)
  assert_eq(n.dropped_chars, 1)
  assert_eq(orig_slice(n, orig, 3, 8), "<d>a</d>")
  let second = match n.text.find("<d>b") {
    Some(v) => v
    None => fail("缺少第二条")
  }
  // 起点取删除之后
  assert_eq(orig_slice(n, orig, second, 8), "<d>b</d>")
}

///|
test "sanitize_xml_text 过滤 XML 1.0 非法字符并保留合法空白与字符" {
  assert_eq(sanitize_xml_text("甲乙"), "甲乙")
  assert_eq(sanitize_xml_text("甲\u{08}乙"), "甲乙")
  assert_eq(
    sanitize_xml_text("\u{00}\u{01}\u{08}\t\n\r\u{0B}\u{0C}\u{1F}ok\u{FFFE}\u{FFFF}😀"),
    "\t\n\rok😀",
  )
}

///|
test "结构修复：位置映射——忽略中途闭合标签 / 剔除长尾之后的记录仍定位正确" {
  let mut tail = ""
  let mut k = 0
  while k < 1500 {
    tail = tail + "中"
    k += 1
  }
  // 中途 </i> 被忽略；文件末尾是一条写了 1500 字还没写完的记录（含多个锚点）
  let src = "<i><d>a</d></i><d p=\"2\">后</d><d p=\"3\">\{tail}"
  let n = normalize_xml_with(src, repair_opts())
  assert_eq(n.text, "<i><d>a</d><d p=\"2\">后</d></i>")
  let orig = @utf8.encode(src)
  assert_eq(orig_slice(n, orig, 3, 8), "<d>a</d>")
  let second = match n.text.find("<d p=\"2\">") {
    Some(v) => v
    None => fail("缺少第二条")
  }
  assert_eq(orig_slice(n, orig, second, 14), "<d p=\"2\">后</d>")
}
