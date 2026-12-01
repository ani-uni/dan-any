// XML 词法归一化（交给严格解析器之前的一次预处理）。
//
// 目的：把"常见但严格 XML 不接受"的写法按语义翻译成严格 XML，让 Milky2018/xml 的
// 严格 Reader 一次解析成功；同时留下归一化串与原始串的位置对应关系，供记录级
// ByteRange 换算出**原始文件字节偏移**。
//
// 处理原则（2026-11-29 定案）：能按语义转义就转义；确实无法用任何 XML 形式表达的
// 字符（C0 控制符等）才剔除，并逐项计数上报，不静默丢。
//
// 规则：
//   - 命名实体（&nbsp; &hellip; &NotEqualTilde; …）按 HTML5 表解码成**真实字符**
//     写进文本：content 里是 U+00A0 而不是字面 "&nbsp;"；导出时再按 XML 规则转回。
//   - 数字引用（&#160; / &#x1F600;）与 5 个预定义实体原样交给解析器。
//   - 表外实体 / 裸 `&` / 指向非法码点的数字引用：只把 `&` 转成 `&amp;`，保留字面量。
//   - 文本内 CR → `&#13;`（抵消解析器的 CRLF→LF 归一）。
//   - 属性值内 TAB/LF/CR → `&#9;`/`&#10;`/`&#13;`（抵消解析器的属性空白归一）。
//   - 文本内 `]]>` → `]]&gt;`（解析器禁止字面 `]]>`）；属性值内 `<` → `&lt;`。
//   - 注释 / CDATA / PI / DOCTYPE 内部不改写（按 XML 定义即字面量），只剔除非法字符。

///|
/// 归一化结果
pub(all) struct Normalized {
  /// 归一化后的文本（交给严格 XML 解析器）
  text : String
  /// 映射锚点 (归一化 u16 偏移, 原始 u16 偏移, 原始字节偏移)，按第一项非严格递增
  anchors : Array[(Int32, Int32, Int32)]
  /// 按语义解码的命名实体处数
  named_entities : Int32
  /// 为可解析而补的转义处数（裸 `&` / 表外实体 / 非法数字引用 / 属性内空白 / `<`）
  escaped_parts : Int32
  /// 剔除的非法字符个数（XML 无法表达的码点）
  dropped_chars : Int32
  /// 文本内保留 CR 的处数（写成 `&#13;`）
  preserved_crs : Int32
}

///|
/// 归一化修复摘要（进 preservation note 用；无修复返回空串）
pub fn Normalized::repair_summary(self : Normalized) -> String {
  let parts : Array[String] = []
  if self.named_entities > 0 {
    parts.push("按语义解码命名实体 \{self.named_entities} 处")
  }
  if self.escaped_parts > 0 {
    parts.push("转义非法片段 \{self.escaped_parts} 处")
  }
  if self.preserved_crs > 0 {
    parts.push("保留原文 CR \{self.preserved_crs} 处")
  }
  if self.dropped_chars > 0 {
    parts.push(
      "剔除 XML 无法表示的非法字符 \{self.dropped_chars} 个",
    )
  }
  parts.join("，")
}

///|
/// 位移：(原始 u16 下标, 原始字节偏移, 归一化 u16 下标)，三者在锚点处对齐
pub fn Normalized::byte_offset(self : Normalized, norm_u16 : Int32) -> Int32 {
  let text = self.text
  let n = self.anchors.length()
  if n == 0 {
    return 0
  }
  // 找最后一个 anchor.0 <= norm_u16
  let mut lo = 0
  let mut hi = n - 1
  let mut idx = 0
  while lo <= hi {
    let mid = (lo + hi) / 2
    let a = self.anchors[mid]
    if a.0 <= norm_u16 {
      idx = mid
      lo = mid + 1
    } else {
      if mid == 0 {
        break
      }
      hi = mid - 1
    }
  }
  let a = self.anchors[idx]
  // 锚点之后是恒等区段：按归一化串逐字符推进字节数。
  // 遇到下一个锚点（变更区段起点）即停止——变更区段内部不保证逐字符对应，
  // 其后的位置必须由该锚点自身的 (原始 u16, 原始字节) 重新起算。
  let mut byte = a.2
  let mut k = a.0
  let limit = if idx + 1 < n { self.anchors[idx + 1].0 } else { norm_u16 }
  let stop = if limit < norm_u16 { limit } else { norm_u16 }
  while k < stop {
    match text.get_char(k) {
      Some(c) => {
        byte += utf8_len(c.to_int())
        k += u16_width(c)
      }
      None => break
    }
  }
  byte
}

///|
/// 归一化串的 [start, end) u16 区间 → 原始文本的 (offset, length) 字节区间
pub fn Normalized::byte_range(
  self : Normalized,
  start : Int32,
  end : Int32,
) -> (Int32, Int32) {
  let off = self.byte_offset(start)
  let stop = self.byte_offset(end)
  (off, stop - off)
}

///|
fn utf8_len(code : Int32) -> Int32 {
  if code < 0x80 {
    1
  } else if code < 0x800 {
    2
  } else if code < 0x10000 {
    3
  } else {
    4
  }
}

///|
/// 字符占用的 UTF-16 码元数（MoonBit String 以码元索引，非 BMP 占 2）
fn u16_width(c : Char) -> Int32 {
  if c.to_int() > 0xFFFF {
    2
  } else {
    1
  }
}

///|
/// XML 1.0 合法字符（Char 产生式）
fn is_legal_char(code : Int32) -> Bool {
  code == 0x9 ||
  code == 0xA ||
  code == 0xD ||
  (code >= 0x20 && code <= 0xD7FF) ||
  (code >= 0xE000 && code <= 0xFFFD) ||
  (code >= 0x10000 && code <= 0x10FFFF)
}

///|
/// source 下标 i 起是否匹配 needle
fn starts_at(source : String, i : Int32, needle : String) -> Bool {
  let n = needle.length()
  if i + n > source.length() {
    return false
  }
  let mut k = 0
  while k < n {
    if source.get_char(i + k) != needle.get_char(k) {
      return false
    }
    k += 1
  }
  true
}

///|
/// 5 个 XML 预定义实体（交给解析器解码）
fn is_predefined_entity(name : String) -> Bool {
  name == "lt" ||
  name == "gt" ||
  name == "amp" ||
  name == "quot" ||
  name == "apos"
}

///|
/// 引用分类
priv enum RefKind {
  /// 原样保留：消费 n 个字符，交给解析器
  Keep(Int32)
  /// 按语义替换成字符串：消费 n 个字符
  Replace(String, Int32)
  /// 无法识别：调用方只转义 `&`
  Broken
}

///|
fn is_ref_name_char(c : Char) -> Bool {
  let code = c.to_int()
  (code >= 0x30 && code <= 0x39) ||
  (code >= 0x41 && code <= 0x5A) ||
  (code >= 0x61 && code <= 0x7A) ||
  code == 0x23
}

///|
/// 数字引用的码点（`&#NN;` / `&#xHH;`），非法返回 None
fn parse_char_ref(body : String) -> Int32? {
  let n = body.length()
  if n == 0 {
    return None
  }
  let hex = body.get_char(0) == Some('x') || body.get_char(0) == Some('X')
  let start = if hex { 1 } else { 0 }
  if start >= n {
    return None
  }
  let mut code = 0
  let mut i = start
  while i < n {
    let c = match body.get_char(i) {
      Some(c) => c
      None => return None
    }
    let cv = c.to_int()
    let d = if cv >= 0x30 && cv <= 0x39 {
      cv - 0x30
    } else if hex && cv >= 0x61 && cv <= 0x66 {
      cv - 0x57
    } else if hex && cv >= 0x41 && cv <= 0x46 {
      cv - 0x37
    } else {
      return None
    }
    code = if hex { code * 16 + d } else { code * 10 + d }
    if code > 0x10FFFF {
      return None
    }
    i += 1
  }
  Some(code)
}

///|
/// 命名实体查表（moonbit-community/html 的 WHATWG 表）。
/// 该表对 106 个 HTML5 遗留实体同时收录带/不带分号两种键，其余只收带分号形式
/// （已实测：`hellip` 无、`hellip;` 有）。故先查带分号形式，未命中再试不带分号的。
/// 返回展开后的字符（可能多码点）。
fn lookup_named_entity(name : String) -> String? {
  match html_lookup(name + ";") {
    Some(v) => Some(v)
    None => html_lookup(name)
  }
}

///|
/// `lookup_entity` 返回码点数组，这里拼成字符串
fn html_lookup(name : String) -> String? {
  match @html.lookup_entity(name) {
    Some(cps) => {
      let buf = StringBuilder()
      for c in cps {
        buf.write_char(Int::unsafe_to_char(c.to_int()))
      }
      Some(buf.to_string())
    }
    None => None
  }
}

///|
/// 从 `&`（下标 ci）起分类引用
fn classify_ref(source : String, ci : Int32) -> RefKind {
  let len = source.length()
  let mut j = ci + 1
  while j < len && j - ci <= 40 {
    match source.get_char(j) {
      Some(';') => {
        let body : String = source[ci + 1:j].to_owned()
        let raw_len = j - ci + 1
        if body.has_prefix("#") {
          return match parse_char_ref(body[1:].to_owned()) {
            Some(code) =>
              if is_legal_char(code) && code != 0 {
                Keep(raw_len)
              } else {
                Broken
              }
            None => Broken
          }
        }
        if is_predefined_entity(body) {
          return Keep(raw_len)
        }
        return match lookup_named_entity(body) {
          Some(v) => Replace(v, raw_len)
          None => Broken
        }
      }
      Some(c) => if is_ref_name_char(c) { j += 1 } else { return Broken }
      None => return Broken
    }
  }
  Broken
}

///|
/// 输出缓冲 + 锚点表
priv struct Sink {
  buf : StringBuilder
  /// 归一化串当前 u16 长度
  mut n : Int32
  anchors : Array[(Int32, Int32, Int32)]
  /// 距上次锚点的 u16 数（超阈值再打一个，保证 byte_offset 行走距离有界）
  mut since_anchor : Int32
  /// 待提交的变更锚点：(原始 u16, 原始字节)，在下一次输出前落表
  mut pending : (Int32, Int32)?
}

///|
fn Sink::new() -> Sink {
  {
    buf: StringBuilder(),
    n: 0,
    anchors: [(0, 0, 0)],
    since_anchor: 0,
    pending: None,
  }
}

///|
/// 提交待落表的变更锚点（在输出新字符之前调用：此时 n 即变更后的归一化位置）
fn Sink::flush_anchor(self : Sink) -> Unit {
  match self.pending {
    Some(p) => {
      self.anchors.push((self.n, p.0, p.1))
      self.pending = None
      self.since_anchor = 0
    }
    None => ()
  }
}

///|
/// 声明接下来在原始串的 (s_u16, s_byte) 处发生了长度/内容变化
fn Sink::mark(self : Sink, s_u16 : Int32, s_byte : Int32) -> Unit {
  self.pending = Some((s_u16, s_byte))
}

///|
/// 变更区段结束后的复位锚点：此后归一化串与原始串重新逐字符对应。
/// 必须在替换文本写完之后调用，并在下一次输出前落表（flush_anchor）。
fn Sink::resume_after(self : Sink, s_u16 : Int32, s_byte : Int32) -> Unit {
  self.pending = None
  self.anchors.push((self.n, s_u16, s_byte))
  self.since_anchor = 0
}

///|
fn Sink::put(self : Sink, c : Char) -> Unit {
  self.flush_anchor()
  self.buf.write_char(c)
  let w = if c.to_int() > 0xFFFF { 2 } else { 1 }
  self.n += w
  self.since_anchor += w
}

///|
fn Sink::put_str(self : Sink, s : String) -> Unit {
  for c in s {
    self.put(c)
  }
}

///|
/// 长恒等区段每 512 个 u16 打一个锚点
fn Sink::checkpoint(self : Sink, s_u16 : Int32, s_byte : Int32) -> Unit {
  if self.since_anchor >= 512 {
    self.mark(s_u16, s_byte)
  }
}

///|
/// 扫描状态
priv enum ScanState {
  Content
  InTag
  InAttrValue(Char)
}

///|
/// 归一化：返回严格 XML 文本 + 位置映射 + 修复计数
pub fn normalize_xml(source : String) -> Normalized {
  let sink = Sink::new()
  let len = source.length()
  let mut i = 0
  let mut bi = 0
  let mut state = Content
  let mut named_entities = 0
  let mut escaped_parts = 0
  let mut dropped_chars = 0
  let mut preserved_crs = 0
  while i < len {
    let c = match source.get_char(i) {
      Some(c) => c
      None => break
    }
    let code = c.to_int()
    // 非法字符：任何上下文都剔除
    if !is_legal_char(code) {
      sink.mark(i, bi)
      dropped_chars += 1
      i += u16_width(c)
      bi += utf8_len(code)
      sink.resume_after(i, bi)
      continue
    }
    // 特殊区段（仅内容态识别）：内部原样复制，只剔除非法字符
    let special_end = match state {
      Content =>
        if starts_at(source, i, "<!--") {
          Some("-->")
        } else if starts_at(source, i, "<![CDATA[") {
          Some("]]>")
        } else if starts_at(source, i, "<?") {
          Some("?>")
        } else if starts_at(source, i, "<!") {
          Some(">")
        } else {
          None
        }
      _ => None
    }
    match special_end {
      Some(terminator) => {
        let mut j = i
        let mut done = false
        while j < len {
          if j > i && starts_at(source, j, terminator) {
            done = true
            break
          }
          let cc = match source.get_char(j) {
            Some(x) => x
            None => break
          }
          let cc_code = cc.to_int()
          if is_legal_char(cc_code) {
            sink.checkpoint(j, bi)
            sink.put(cc)
            bi += utf8_len(cc_code)
          } else {
            sink.mark(j, bi)
            dropped_chars += 1
            bi += utf8_len(cc_code)
            sink.resume_after(j + u16_width(cc), bi)
          }
          j += u16_width(cc)
        }
        if done {
          let mut k = 0
          while k < terminator.length() {
            match source.get_char(j + k) {
              Some(cc) => {
                sink.checkpoint(j + k, bi)
                sink.put(cc)
                bi += utf8_len(cc.to_int())
                k += u16_width(cc)
              }
              None => k += 1
            }
          }
          i = j + terminator.length()
        } else {
          i = len
        }
        continue
      }
      None => ()
    }
    // 引用：内容态与属性值态都要处理
    if c == '&' {
      match classify_ref(source, i) {
        Keep(n) => {
          let mut k = 0
          while k < n {
            match source.get_char(i + k) {
              Some(cc) => {
                sink.put(cc)
                bi += utf8_len(cc.to_int())
                k += u16_width(cc)
              }
              None => k += 1
            }
          }
          i += n
        }
        Replace(v, n) => {
          sink.mark(i, bi)
          sink.put_str(v)
          named_entities += 1
          let mut k = 0
          while k < n {
            match source.get_char(i + k) {
              Some(cc) => {
                bi += utf8_len(cc.to_int())
                k += u16_width(cc)
              }
              None => k += 1
            }
          }
          i += n
          sink.resume_after(i, bi)
        }
        Broken => {
          sink.mark(i, bi)
          sink.put_str("&amp;")
          escaped_parts += 1
          bi += 1
          i += u16_width(c)
          sink.resume_after(i, bi)
        }
      }
      continue
    }
    match state {
      Content =>
        if c == '<' {
          state = InTag
          sink.put(c)
          bi += 1
          i += u16_width(c)
        } else if c == '\r' {
          sink.mark(i, bi)
          sink.put_str("&#13;")
          preserved_crs += 1
          bi += 1
          i += u16_width(c)
          sink.resume_after(i, bi)
        } else if c == ']' && starts_at(source, i, "]]>") {
          sink.mark(i, bi)
          sink.put_str("]]&gt;")
          escaped_parts += 1
          bi += 3
          i += 3
          sink.resume_after(i, bi)
        } else {
          sink.checkpoint(i, bi)
          sink.put(c)
          bi += utf8_len(code)
          i += u16_width(c)
        }
      InTag =>
        if c == '>' {
          state = Content
          sink.put(c)
          bi += 1
          i += u16_width(c)
        } else if c == '"' || c == '\'' {
          state = InAttrValue(c)
          sink.put(c)
          bi += 1
          i += u16_width(c)
        } else {
          // 标签内空白与属性名原样保留
          sink.checkpoint(i, bi)
          sink.put(c)
          bi += utf8_len(code)
          i += u16_width(c)
        }
      InAttrValue(quote) =>
        if c == quote {
          state = InTag
          sink.put(c)
          bi += 1
          i += u16_width(c)
        } else if c == '\t' {
          sink.mark(i, bi)
          sink.put_str("&#9;")
          escaped_parts += 1
          bi += 1
          i += u16_width(c)
          sink.resume_after(i, bi)
        } else if c == '\n' {
          sink.mark(i, bi)
          sink.put_str("&#10;")
          escaped_parts += 1
          bi += 1
          i += u16_width(c)
          sink.resume_after(i, bi)
        } else if c == '\r' {
          sink.mark(i, bi)
          sink.put_str("&#13;")
          escaped_parts += 1
          bi += 1
          i += u16_width(c)
          sink.resume_after(i, bi)
        } else if c == '<' {
          sink.mark(i, bi)
          sink.put_str("&lt;")
          escaped_parts += 1
          bi += 1
          i += u16_width(c)
          sink.resume_after(i, bi)
        } else {
          sink.checkpoint(i, bi)
          sink.put(c)
          bi += utf8_len(code)
          i += u16_width(c)
        }
    }
  }
  sink.flush_anchor()
  {
    text: sink.buf.to_string(),
    anchors: sink.anchors,
    named_entities,
    escaped_parts,
    dropped_chars,
    preserved_crs,
  }
}
