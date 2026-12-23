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
//
// 以上是默认规则。另有按需开启的结构规则（NormalizeOptions，默认全关），供"格式本身
// 简单、但导出方不守 XML 规矩"的文件使用——非标 bili XML 三种实测形态都靠它：
//   - text_only_elements：指定元素（如 bili 的 `<d>`，格式上是没有子元素的叶子）内容按
//     纯文本处理，其中未转义的 `<` 不论后面接什么（空格 / em dash / 能起名的 CJK、泰文
//     数字 / `<b>` 标签状片段 / `<!--`）一律转义成字面量；只有结束标签与闭合的 CDATA 仍是标记。
//   - repair_structure：文件截断没写 `</i>` → 补全；写到一半的记录 / 标签 / 注释 → 剔除；
//     已闭合的 `</i>` 后面又被追加了记录 → 忽略那个闭合标签。

///|
/// 归一化结果
pub(all) struct Normalized {
  /// 归一化后的文本（交给严格 XML 解析器）
  text : String
  /// 映射锚点 (归一化 u16 偏移, 原始 u16 偏移, 原始字节偏移)，按第一项非严格递增
  anchors : Array[(Int32, Int32, Int32)]
  /// 按语义解码的命名实体处数
  named_entities : Int32
  /// 为可解析而补的转义处数（裸 `&` / 表外实体 / 非法数字引用 / 属性内空白 / `<`，
  /// 含文本叶子元素内的裸 `<`）
  escaped_parts : Int32
  /// 剔除的非法字符个数（XML 无法表达的码点）
  dropped_chars : Int32
  /// 文本内保留 CR 的处数（写成 `&#13;`）
  preserved_crs : Int32
  /// 文件末尾未闭合、补了结束标签的元素个数
  auto_closed_tags : Int32
  /// 根元素闭合后又出现元素、因而被忽略的闭合标签个数
  stray_end_tags : Int32
  /// 文件末尾不完整（写到一半）而被剔除的片段个数
  dropped_tails : Int32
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
  if self.auto_closed_tags > 0 {
    parts.push("文件末尾未闭合，补全结束标签 \{self.auto_closed_tags} 处")
  }
  if self.stray_end_tags > 0 {
    parts.push("根元素闭合后仍有元素，忽略其闭合标签 \{self.stray_end_tags} 处")
  }
  if self.dropped_tails > 0 {
    parts.push("剔除文件末尾不完整片段 \{self.dropped_tails} 处")
  }
  parts.join("，")
}

///|
/// 归一化的可选结构修复。默认全关：输出与严格 XML 的要求一致，畸形结构留给解析器拒绝。
pub(all) struct NormalizeOptions {
  /// 内容按纯文本处理的元素名（如 bili 的 `<d>`，格式上是没有子元素的叶子）。
  /// 其中未转义的 `<` 除结束标签与闭合的 `<![CDATA[` 外一律按字面量转义——包括注释 /
  /// PI / 标签状片段，适配"导出方用模板拼 XML、根本不转义正文"的非标文件。
  text_only_elements : Array[String]
  /// 容忍截断 / 增量追加型文件：文件末尾未闭合的元素补全结束标签，
  /// 写到一半的片段剔除；根元素闭合后又出现元素时忽略那个闭合标签。
  repair_structure : Bool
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
/// 归一化下标 n 上最早的锚点（n 上没有锚点返回 None）
fn Normalized::anchor_at(self : Normalized, n : Int32) -> (Int32, Int32, Int32)? {
  let count = self.anchors.length()
  // 二分找第一个 a.0 >= n
  let mut lo = 0
  let mut hi = count
  while lo < hi {
    let mid = (lo + hi) / 2
    if self.anchors[mid].0 < n {
      lo = mid + 1
    } else {
      hi = mid
    }
  }
  if lo < count && self.anchors[lo].0 == n {
    Some(self.anchors[lo])
  } else {
    None
  }
}

///|
/// 归一化串的 [start, end) u16 区间 → 原始文本的 (offset, length) 字节区间。
/// 终点恰好落在锚点上时取该下标**最早**的锚点：纯删除（剔除非法字符 / 忽略闭合标签）
/// 的前后在归一化串上是同一下标，被删内容不属于该区间——起点取删除之后、终点取删除之前。
pub fn Normalized::byte_range(
  self : Normalized,
  start : Int32,
  end : Int32,
) -> (Int32, Int32) {
  let off = self.byte_offset(start)
  let stop = match self.anchor_at(end) {
    Some(a) => a.2
    None => self.byte_offset(end)
  }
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
pub fn is_xml_char(code : Int32) -> Bool {
  code == 0x9 ||
  code == 0xA ||
  code == 0xD ||
  (code >= 0x20 && code <= 0xD7FF) ||
  (code >= 0xE000 && code <= 0xFFFD) ||
  (code >= 0x10000 && code <= 0x10FFFF)
}

///|
fn is_legal_char(code : Int32) -> Bool {
  is_xml_char(code)
}

///|
pub fn sanitize_xml_text(s : String) -> String {
  let mut needs_clean = false
  for ch in s {
    if !is_xml_char(ch.to_int()) {
      needs_clean = true
      break
    }
  }
  if !needs_clean {
    return s
  }
  let out = StringBuilder()
  for ch in s {
    if is_xml_char(ch.to_int()) {
      out.write_char(ch)
    }
  }
  out.to_string()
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
/// 纯删除的起点：归一化串上不产生任何输出，所以"删除之前"的锚点要立刻落表，
/// 否则会与紧随其后的 resume_after（"删除之后"）挤在同一下标上丢掉。
fn Sink::delete_begin(self : Sink, s_u16 : Int32, s_byte : Int32) -> Unit {
  self.mark(s_u16, s_byte)
  self.flush_anchor()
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
/// 把输出回退到归一化下标 n（只用于文件末尾没写完的片段）。
/// 落在回退点之后的锚点一并丢弃；之前的区间映射不受影响。
fn Sink::truncate(self : Sink, n : Int32) -> Unit {
  if self.n <= n {
    return
  }
  let kept = self.anchors.filter(a => a.0 < n)
  self.anchors.clear()
  for a in kept {
    self.anchors.push(a)
  }
  let text = self.buf.to_string()
  self.buf.reset()
  self.buf.write_string(text[:n].to_owned())
  self.n = n
  self.pending = None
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
/// 归一化（不带结构修复）：返回严格 XML 文本 + 位置映射 + 修复计数
pub fn normalize_xml(source : String) -> Normalized {
  normalize_xml_with(source, { text_only_elements: [], repair_structure: false })
}

///|
/// 归一化：返回严格 XML 文本 + 位置映射 + 修复计数
pub fn normalize_xml_with(
  source : String,
  options : NormalizeOptions,
) -> Normalized {
  // 结构规则（文本叶子元素 / 截断修复）需要跟踪元素栈；都没开时不介入
  let track_tags = options.repair_structure ||
    options.text_only_elements.length() > 0
  let sink = Sink::new()
  let len = source.length()
  let mut i = 0
  let mut bi = 0
  let mut state = Content
  let mut named_entities = 0
  let mut escaped_parts = 0
  let mut dropped_chars = 0
  let mut preserved_crs = 0
  let mut auto_closed_tags = 0
  let mut stray_end_tags = 0
  let mut dropped_tails = 0
  // 元素栈 / 当前标签的扫描态
  let open_stack : Array[OpenElem] = []
  let scan = TagScan::new()
  // 没写完的注释 / CDATA / PI 的起点（归一化下标；-1 = 无）
  let mut unterminated_special_n = -1
  while i < len {
    let c = match source.get_char(i) {
      Some(c) => c
      None => break
    }
    let code = c.to_int()
    // 非法字符：任何上下文都剔除
    if !is_legal_char(code) {
      sink.delete_begin(i, bi)
      dropped_chars += 1
      i += u16_width(c)
      bi += utf8_len(code)
      sink.resume_after(i, bi)
      continue
    }
    // 特殊区段（仅内容态识别）：内部原样复制，只剔除非法字符。
    // 文本叶子元素内只认**闭合的** CDATA：未转义正文里的 `<!--` / `<?` / `<!`（以及没有
    // 闭合的 `<![CDATA[`）若当成标记开始，会把后面的记录一路吞到文件尾
    let top_text_only = match stack_top(open_stack) {
      Some(top) => top.text_only
      None => false
    }
    let in_text_only = track_tags && top_text_only
    let special_end = match state {
      Content =>
        if !in_text_only && starts_at(source, i, "<!--") {
          Some("-->")
        } else if starts_at(source, i, "<![CDATA[") &&
          (!in_text_only || has_sub_from(source, i + 9, "]]>")) {
          Some("]]>")
        } else if !in_text_only && starts_at(source, i, "<?") {
          Some("?>")
        } else if !in_text_only && starts_at(source, i, "<!") {
          Some(">")
        } else {
          None
        }
      _ => None
    }
    match special_end {
      Some(terminator) => {
        let section_n = sink.n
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
            sink.delete_begin(j, bi)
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
          // 没等到结束符：整个区段没写完，末尾修复时回退到这里
          if options.repair_structure {
            unterminated_special_n = section_n
          }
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
          if track_tags {
            // 文本叶子元素内：除结束标签（自身或仍打开的祖先）外都是字面量。
            // CDATA 已在前面按特殊区段处理，不会走到这里。
            match stack_top(open_stack) {
              Some(top) =>
                if top.text_only && !starts_open_end_tag(source, i, open_stack) {
                  sink.mark(i, bi)
                  sink.put_str("&lt;")
                  escaped_parts += 1
                  bi += 1
                  i += 1
                  sink.resume_after(i, bi)
                  continue
                }
              None => ()
            }
            // 栈里只剩根、这是它的结束标签、后面又紧跟新元素：
            // 这是被追加内容"越过"的闭合标签，忽略
            if options.repair_structure &&
              open_stack.length() == 1 &&
              source.get_char(i + 1) == Some('/') &&
              is_stray_root_close(source, i, open_stack) {
              let after = tag_close_at(source, i + 2)
              sink.delete_begin(i, bi)
              while i < after {
                match source.get_char(i) {
                  Some(sk) => {
                    bi += utf8_len(sk.to_int())
                    i += u16_width(sk)
                  }
                  None => break
                }
              }
              sink.resume_after(i, bi)
              stray_end_tags += 1
              continue
            }
            scan.begin(sink.n)
          }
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
          if track_tags {
            scan.complete(open_stack, options)
          }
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
          if track_tags {
            scan.feed(c)
          }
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
  if options.repair_structure {
    // 没写完的标签 / 注释 / CDATA：回退到它的起点
    let cut_n = match state {
      Content =>
        if unterminated_special_n >= 0 {
          Some(unterminated_special_n)
        } else {
          None
        }
      _ => Some(scan.start_n)
    }
    match cut_n {
      Some(n) => {
        sink.truncate(n)
        dropped_tails += 1
      }
      None => ()
    }
    // 没写完的文本叶子元素整条剔除：半截正文不是一条真实内容
    match stack_top(open_stack) {
      Some(top) =>
        if top.text_only {
          sink.truncate(top.start_n)
          ignore(open_stack.pop())
          dropped_tails += 1
        }
      None => ()
    }
    // 其余未闭合的元素补全结束标签
    while open_stack.length() > 0 {
      match open_stack.pop() {
        Some(e) => {
          sink.put_str("</\{e.name}>")
          auto_closed_tags += 1
        }
        None => break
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
    auto_closed_tags,
    stray_end_tags,
    dropped_tails,
  }
}

///|
/// 已打开的元素（结构规则用）
priv struct OpenElem {
  name : String
  /// 在 text_only_elements 里（内容按纯文本处理）
  text_only : Bool
  /// 起始 `<` 在归一化串里的 u16 下标
  start_n : Int32
}

///|
/// 正在扫描的标签
priv struct TagScan {
  mut name : String
  mut is_end : Bool
  /// 标签名已读完（其后是空白 / `/` / `>`）
  mut name_done : Bool
  /// `>` 之前最后一个标签内字符是否 `/`（自闭合判定）
  mut prev_slash : Bool
  /// 起始 `<` 在归一化串里的 u16 下标
  mut start_n : Int32
}

///|
fn TagScan::new() -> TagScan {
  { name: "", is_end: false, name_done: false, prev_slash: false, start_n: 0 }
}

///|
fn TagScan::begin(self : TagScan, start_n : Int32) -> Unit {
  self.name = ""
  self.is_end = false
  self.name_done = false
  self.prev_slash = false
  self.start_n = start_n
}

///|
/// 标签内（非属性值）的一个字符：取标签名、识别结束标签
fn TagScan::feed(self : TagScan, c : Char) -> Unit {
  self.prev_slash = c == '/'
  if self.name_done {
    return
  }
  let code = c.to_int()
  if self.name == "" && c == '/' && !self.is_end {
    self.is_end = true
  } else if is_xml_ws(code) || c == '/' {
    self.name_done = true
  } else {
    self.name = self.name + c.to_string()
  }
}

///|
/// 标签 `>` 读完：维护元素栈。结束标签只在名字对得上栈顶时出栈——
/// 对不上的结束标签不在这里"修"，原样留给严格解析器报错
fn TagScan::complete(
  self : TagScan,
  stack : Array[OpenElem],
  options : NormalizeOptions,
) -> Unit {
  if self.is_end {
    match stack_top(stack) {
      Some(top) =>
        if top.name == self.name {
          ignore(stack.pop())
        }
      None => ()
    }
  } else if !self.prev_slash {
    stack.push({
      name: self.name,
      text_only: options.text_only_elements.contains(self.name),
      start_n: self.start_n,
    })
  }
}

///|
fn stack_top(stack : Array[OpenElem]) -> OpenElem? {
  if stack.length() == 0 {
    None
  } else {
    Some(stack[stack.length() - 1])
  }
}

///|
fn is_xml_ws(code : Int32) -> Bool {
  code == 0x20 || code == 0x9 || code == 0xA || code == 0xD
}

///|
/// `source[i]` 为 `<`：读出 (是否结束标签, 标签名, 标签名后的下标)
fn scan_tag_head(source : String, i : Int32) -> (Bool, String, Int32)? {
  if source.get_char(i) != Some('<') {
    return None
  }
  let mut j = i + 1
  let mut is_end = false
  if source.get_char(j) == Some('/') {
    is_end = true
    j += 1
  }
  let mut name = ""
  let mut scanning = true
  while scanning {
    match source.get_char(j) {
      Some(nc) => {
        if is_xml_ws(nc.to_int()) || nc == '>' || nc == '/' {
          scanning = false
        } else {
          name = name + nc.to_string()
          j += u16_width(nc)
        }
      }
      None => scanning = false
    }
  }
  Some((is_end, name, j))
}

///|
/// 标签名之后必须是 `>` / 空白 / `/` 到头（避免 `</dx>` 误配 `</d`）
fn tag_name_ends(source : String, j : Int32) -> Bool {
  match source.get_char(j) {
    Some(c) => c == '>' || c == '/' || is_xml_ws(c.to_int())
    None => true
  }
}

///|
/// `source[i]`（`<`）处是否栈中某个已打开元素的结束标签
fn starts_open_end_tag(source : String, i : Int32, stack : Array[OpenElem]) -> Bool {
  match scan_tag_head(source, i) {
    Some((true, name, after)) =>
      tag_name_ends(source, after) && stack.any(e => e.name == name)
    _ => false
  }
}

///|
/// 下标 j 起跳过空白后，是否是新的元素起始（`<` + 名称起始字符）
fn element_follows(source : String, j : Int32) -> Bool {
  let mut k = j
  let mut skipping = true
  while skipping {
    match source.get_char(k) {
      Some(c) =>
        if is_xml_ws(c.to_int()) {
          k += u16_width(c)
        } else {
          skipping = false
        }
      None => skipping = false
    }
  }
  if source.get_char(k) != Some('<') {
    return false
  }
  match source.get_char(k + 1) {
    // ASCII 字母 / `_` / `:`；非 ASCII 一律按可能起名处理
    Some(c) => {
      let code = c.to_int()
      (code >= 0x41 && code <= 0x5A) ||
      (code >= 0x61 && code <= 0x7A) ||
      code == 0x5F ||
      code == 0x3A ||
      code >= 0x80
    }
    None => false
  }
}

///|
/// 下标 j 起找结束标签的 `>`，返回其后的下标；没有则返回串长
fn tag_close_at(source : String, j : Int32) -> Int32 {
  let len = source.length()
  let mut k = j
  while k < len {
    match source.get_char(k) {
      Some('>') => return k + 1
      Some(c) => k += u16_width(c)
      None => return len
    }
  }
  len
}

///|
/// `from` 起是否还有 `needle`（线性扫描；只用来确认 CDATA 是否闭合）
fn has_sub_from(source : String, from : Int32, needle : String) -> Bool {
  let mut j = from
  let limit = source.length() - needle.length()
  while j <= limit {
    if starts_at(source, j, needle) {
      return true
    }
    j += 1
  }
  false
}

///|
/// `source[i]`（`<`）处是否"被越过的根闭合标签"：栈里只剩一个元素、
/// 这是它的结束标签，且其后（跳过空白）紧跟着新的元素
fn is_stray_root_close(source : String, i : Int32, stack : Array[OpenElem]) -> Bool {
  if stack.length() != 1 {
    return false
  }
  match scan_tag_head(source, i) {
    Some((true, name, after)) =>
      if tag_name_ends(source, after) && name == stack[0].name {
        element_follows(source, tag_close_at(source, after))
      } else {
        false
      }
    _ => false
  }
}
