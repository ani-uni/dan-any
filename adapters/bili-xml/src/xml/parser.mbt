// bili 弹幕 XML 解析器（x/v1/dm/list.so / comment.bilibili.com/{cid}.xml）。
//
// 格式（2026-11-28 实测，见仓库外研究文档 §2）：
//   <?xml version="1.0" encoding="UTF-8"?><i>
//     <chatserver>chat.bilibili.com</chatserver><chatid>1176840</chatid>
//     <mission>0</mission><maxlimit>3000</maxlimit><state>0</state>
//     <real_name>0</real_name><source>k-v</source>
//     <d p="490.19100,1,25,16777215,1584268892,0,a16fe0dd,29950852386521095,10">正文</d>
//   </i>
// p 为逗号分隔 6-9 段（历史兼容）：秒出现时间,mode,字号,颜色,ctime 秒,pool,midHash,dmid,weight。
//
// 设计：单遍字符扫描 + UTF-8 字节偏移跟踪（记录级 ByteRange 保真定位）；
// 实体解码单遍扫描；<i> 头部元素按名读取；其余元素（含 v2 遗留 <danuni> 提示）跳过。

///|
/// 单条 <d> 弹幕元素
pub(all) struct BiliXmlDanmaku {
  /// 原始 p 属性值
  p : String
  /// dan-any 反向转换器属性：""=原生；"lossy"=有损标记（重导入被拒绝）；
  /// 其余=hex(dan_any.v3.DanmakuRecord protobuf)，语义转换无损内嵌
  dan_any : String
  /// 正文（实体解码后）
  text : String
  /// '<d' 起始字节偏移（在 import_bytes 输入字节内）
  byte_offset : Int
  /// '<d' 起到 '</d>' 结束的字节长度
  byte_length : Int
}

///|
/// v1/v2 升级标记（v2 DanUniConvertTip，元素 <danuni>）。
/// v2 导出的 bili XML 携带此元素标识"本文件是 v2 转换产物"；
/// version 形如 "JS/TS dan-any (v2.x.x)"，data 为 v2 SOID。
pub(all) struct BiliXmlDanuniTip {
  mut meassage : String
  mut version : String
  mut data : String
}

///|
/// 产物客户端信息（v3 标记，元素 <dan_any ... />，属性与 JSON 键同名同义）。
/// 内容定义见 core/dan-any-core/src/dan_any/client.mbt。
pub(all) struct BiliXmlClientTag {
  mut client : String
  /// 字段名避开 MoonBit 关键字 impl（XML 属性仍写 "impl"）
  mut impl_ : String
  mut version : String
  mut transformer : String
  mut transformer_version : String
  mut data : String
}

///|
/// 解析出的 XML 文档（头部字段为原文；缺失为空串）
pub(all) struct BiliXmlDoc {
  mut chatserver : String
  mut chatid : String
  mut mission : String
  mut maxlimit : String
  mut state : String
  mut real_name : String
  mut source : String
  /// v1/v2 升级标记（原生 bilibili XML 无此元素）
  mut danuni_tip : BiliXmlDanuniTip?
  /// dan_any 产物客户端信息（<dan_any ... />，反向导出加注；便于后续自动迁移）
  mut client_tag : BiliXmlClientTag?
  danmakus : Array[BiliXmlDanmaku]
}

///|
/// UTF-8 字符字节长度
fn utf8_len(code : Int) -> Int {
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
/// 扫描游标：字符下标 + 字节偏移同步前进
struct Cursor {
  s : String
  mut ci : Int
  mut bi : Int
}

///|
fn Cursor::peek(self : Cursor) -> Char? {
  self.s.get_char(self.ci)
}

///|
fn Cursor::advance(self : Cursor) -> Unit {
  match self.s.get_char(self.ci) {
    Some(c) => {
      self.ci += 1
      self.bi += utf8_len(c.to_int())
    }
    None => self.ci += 1
  }
}

///|
/// 从当前游标位置起做子串匹配（不消费）
fn Cursor::starts_with(self : Cursor, needle : String) -> Bool {
  let n = needle.length()
  let mut i = 0
  while i < n {
    match self.s.get_char(self.ci + i) {
      Some(c) =>
        match needle.get_char(i) {
          Some(t) =>
            if c != t {
              return false
            }
          None => return false
        }
      None => return false
    }
    i += 1
  }
  true
}

///|
/// 消费 needle（调用方保证 starts_with 成立）
fn Cursor::skip(self : Cursor, needle : String) -> Unit {
  let n = needle.length()
  let mut i = 0
  while i < n {
    self.advance()
    i += 1
  }
}

///|
/// 从游标当前位置向后找 needle（不消费），返回命中处游标副本；未找到返回 None
fn Cursor::find(self : Cursor, needle : String) -> Cursor? {
  let c = { s: self.s, ci: self.ci, bi: self.bi }
  let limit = self.s.length() - needle.length()
  while c.ci <= limit {
    if c.starts_with(needle) {
      return Some(c)
    }
    c.advance()
  }
  None
}

///|
/// 解析 bili 弹幕 XML。解码失败/无 <i> 根/标签畸形 → AdapterError。
pub fn parse_bili_xml(bytes : Bytes) -> BiliXmlDoc raise {
  let text = @utf8.decode(bytes.clamped_view())
  parse_bili_xml_str(text)
}

///|
/// 字符串入口（测试便利）
pub fn parse_bili_xml_str(text : String) -> BiliXmlDoc raise {
  let cur = { s: text, ci: 0, bi: 0 }
  // 必须有 <i> 根（允许前置 <?xml?> 声明/空白）
  guard cur.find("<i>") is Some(start)
  cur.ci = start.ci
  cur.bi = start.bi
  cur.skip("<i>")
  let header : Ref[BiliXmlDoc] = Ref({
    chatserver: "",
    chatid: "",
    mission: "",
    maxlimit: "",
    state: "",
    real_name: "",
    source: "",
    danuni_tip: None,
    client_tag: None,
    danmakus: [],
  })
  let dans : Array[BiliXmlDanmaku] = []
  let end_i = text.length()
  while cur.ci < end_i {
    let lt = match cur.find("<") {
      Some(c) => c
      None => break
    }
    cur.ci = lt.ci
    cur.bi = lt.bi
    if cur.starts_with("<!--") {
      match cur.find("-->") {
        Some(c) => {
          cur.ci = c.ci
          cur.bi = c.bi
          cur.skip("-->")
          continue
        }
        None => break
      }
    }
    if cur.starts_with("</i") {
      break
    }
    if cur.starts_with("<d ") || cur.starts_with("<d>") || cur.starts_with("<d\n") {
      parse_d_element(cur, dans)
      continue
    }
    // 头部或未知标签：读取标签名（此时 cur 位于 '<'）
    let name = read_tag_name(cur)
    match name {
      "chatserver" | "chatid" | "mission" | "maxlimit" | "state" | "real_name" | "source" =>
        read_header_element(cur, name, header)
      "danuni" => read_tip_element(cur, header, "danuni")
      "dan_any" => read_client_tag_element(cur, header)
      _ => skip_unknown_element(cur, name)
    }
  }
  { ..header.val, danmakus: dans }
}

///|
/// 读取标签名（cur 位于 '<'，消费 '<' 与名字，停在名字后）
fn read_tag_name(cur : Cursor) -> String {
  cur.advance() // '<'
  let mut name = ""
  let end_i = cur.s.length()
  while cur.ci < end_i {
    match cur.peek() {
      Some('>') | Some(' ') | Some('/') | Some('\n') | Some('\t') => break
      Some(c) => {
        name = name + c.to_string()
        cur.advance()
      }
      None => break
    }
  }
  name
}

///|
/// 解析 <d ...>text</d>，结果追加进 dans；结束时 cur 停在 </d> 之后
fn parse_d_element(cur : Cursor, dans : Array[BiliXmlDanmaku]) -> Unit raise {
  let d_offset = cur.bi
  cur.advance() // '<'
  cur.advance() // 'd'
  // 属性区到 '>'
  let mut attr = ""
  let mut closed = false
  let end_i = cur.s.length()
  while cur.ci < end_i {
    match cur.peek() {
      Some('>') => {
        closed = true
        break
      }
      Some(c) => {
        attr = attr + c.to_string()
        cur.advance()
      }
      None => break
    }
  }
  if !closed {
    raise @adapter_api.AdapterError::MalformedInput("<d 标签未闭合")
  }
  cur.advance() // '>'
  // 正文到 </d>
  let text_start_ci = cur.ci
  let text_start_bi = cur.bi
  let close = match cur.find("</d>") {
    Some(c) => c
    None => raise @adapter_api.AdapterError::MalformedInput("<d 缺少 </d>")
  }
  let raw_text = cur.s.substring(start=text_start_ci, end=close.ci).to_string()
  let byte_length = close.bi + 4 - d_offset // 含 "</d>"
  dans.push({
    p: extract_p_attr(attr),
    dan_any: extract_attr(attr, "dan_any"),
    text: unescape_xml(raw_text),
    byte_offset: d_offset,
    byte_length,
  })
  cur.ci = close.ci
  cur.bi = close.bi
  cur.skip("</d>")
}

///|
/// 读取头部元素 <name>text</name>，写入 header 对应字段
fn read_header_element(
  cur : Cursor,
  name : String,
  header : Ref[BiliXmlDoc],
) -> Unit raise {
  let gt = match cur.find(">") {
    Some(c) => c
    None => raise @adapter_api.AdapterError::MalformedInput("头部标签未闭合: \{name}")
  }
  cur.ci = gt.ci
  cur.bi = gt.bi
  cur.skip(">")
  let close = "</\{name}>"
  let close_cur = match cur.find(close) {
    Some(c) => c
    None => raise @adapter_api.AdapterError::MalformedInput("缺少闭合: \{close}")
  }
  let value = unescape_xml(cur.s.substring(start=cur.ci, end=close_cur.ci).to_string())
  let d = header.val
  if name == "chatserver" {
    d.chatserver = value
  } else if name == "chatid" {
    d.chatid = value
  } else if name == "mission" {
    d.mission = value
  } else if name == "maxlimit" {
    d.maxlimit = value
  } else if name == "state" {
    d.state = value
  } else if name == "real_name" {
    d.real_name = value
  } else if name == "source" {
    d.source = value
  }
  header.val = d
  cur.ci = close_cur.ci
  cur.bi = close_cur.bi
  cur.skip(close)
}

///|
/// 读取 v1/v2 升级标记元素（<danuni>）：子元素 meassage/version/data（缺失为空串）
fn read_tip_element(
  cur : Cursor,
  header : Ref[BiliXmlDoc],
  element : String,
) -> Unit raise {
  let gt = match cur.find(">") {
    Some(c) => c
    None =>
      raise @adapter_api.AdapterError::MalformedInput("<\{element}> 标签未闭合")
  }
  cur.ci = gt.ci
  cur.bi = gt.bi
  cur.skip(">")
  let tip : BiliXmlDanuniTip = {
    meassage: "",
    version: "",
    data: "",
  }
  let end_tag = "</\{element}>"
  let end = match cur.find(end_tag) {
    Some(c) => c
    None => raise @adapter_api.AdapterError::MalformedInput("缺少 \{end_tag}")
  }
  while cur.ci < end.ci {
    let lt = match cur.find("<") {
      Some(c) => c
      None => break
    }
    if lt.starts_with("</") {
      break
    }
    cur.ci = lt.ci
    cur.bi = lt.bi
    let child = read_tag_name(cur)
    let close = "</\{child}>"
    let close_cur = match cur.find(close) {
      Some(c) => c
      None => raise @adapter_api.AdapterError::MalformedInput("danuni 子元素缺少闭合: \{child}")
    }
    let value = unescape_xml(cur.s.substring(start=cur.ci, end=close_cur.ci).to_string())
    if child == "meassage" {
      tip.meassage = value
    } else if child == "version" {
      tip.version = value
    } else if child == "data" {
      tip.data = value
    }
    cur.ci = close_cur.ci
    cur.bi = close_cur.bi
    cur.skip(close)
  }
  let d = header.val
  d.danuni_tip = Some(tip)
  header.val = d
}

///|
/// 读取产物客户端信息元素 `<dan_any client=".." impl=".." version=".."
/// transformer=".." transformer_version=".." data=".." />`（自闭合或空配对均可）。
/// 属性缺失按空串；元素不存在则 client_tag 保持 None。
fn read_client_tag_element(cur : Cursor, header : Ref[BiliXmlDoc]) -> Unit raise {
  let gt = match cur.find(">") {
    Some(c) => c
    None => raise @adapter_api.AdapterError::MalformedInput("<dan_any> 标签未闭合")
  }
  // 属性区：cur 当前位于 '<'，跳过 "<dan_any"
  cur.skip("<dan_any")
  let mut attr = ""
  while cur.ci < gt.ci {
    match cur.peek() {
      Some(c) => {
        attr = attr + c.to_string()
        cur.advance()
      }
      None => break
    }
  }
  cur.ci = gt.ci
  cur.bi = gt.bi
  cur.skip(">")
  // 自闭合：属性区以 '/' 结尾
  let self_closing = attr.trim().to_string().has_suffix("/")
  if !self_closing {
    // 兼容 <dan_any ...></dan_any> 形态：跳过闭合标签
    match cur.find("</dan_any>") {
      Some(c) => {
        cur.ci = c.ci
        cur.bi = c.bi
        cur.skip("</dan_any>")
      }
      None => ()
    }
  }
  let tag : BiliXmlClientTag = {
    client: extract_attr(attr, "client"),
    impl_: extract_attr(attr, "impl"),
    version: extract_attr(attr, "version"),
    transformer: extract_attr(attr, "transformer"),
    transformer_version: extract_attr(attr, "transformer_version"),
    data: extract_attr(attr, "data"),
  }
  let d = header.val
  d.client_tag = Some(tag)
  header.val = d
}

///|
/// 未知元素跳过：跳到 '>'；若非自闭合且存在配对 </name> 则连同内容跳过
fn skip_unknown_element(cur : Cursor, name : String) -> Unit {
  let gt = match cur.find(">") {
    Some(c) => c
    None => {
      cur.ci = cur.s.length()
      cur.bi = cur.s.length()
      return
    }
  }
  let mut self_closing = false
  if gt.ci > 0 {
    match cur.s.get_char(gt.ci - 1) {
      Some('/') => self_closing = true
      _ => ()
    }
  }
  cur.ci = gt.ci
  cur.bi = gt.bi
  cur.skip(">")
  if self_closing || name == "" {
    return
  }
  let close = "</\{name}>"
  match cur.find(close) {
    Some(c) => {
      cur.ci = c.ci
      cur.bi = c.bi
      cur.skip(close)
    }
    None => () // 无闭合：留在原地，主循环继续扫描
  }
}

///|
/// 从属性区文本提取 p 属性值（双/单引号；未找到返回空串）
fn extract_p_attr(attr : String) -> String {
  extract_attr(attr, "p")
}

///|
/// 从属性区文本提取指定属性值（属性名前须为空白或串首；未找到返回空串）
fn extract_attr(attr : String, want : String) -> String {
  let len = attr.length()
  let wl = want.length()
  let mut i = 0
  while i < len {
    // 匹配 want=（名后紧跟等号）
    if i + wl < len && attr.get_char(i + wl) == Some('=') && attr.substring(start=i, end=i + wl) == want {
      let prevNotBlank = match attr.get_char(i - 1) {
        Some(' ') | Some('\n') | Some('\t') => true
        _ => false
      }
      let prev_ok = i == 0 || prevNotBlank
      if prev_ok {
        let mut j = i + wl + 1
        if j < len {
          let quote = attr.get_char(j)
          if quote == Some('"') || quote == Some('\'') {
            j += 1
            let mut v = ""
            while j < len {
              let c = attr.get_char(j)
              if c == quote {
                return unescape_xml(v)
              }
              match c {
                Some(ch) => v = v + ch.to_string()
                None => ()
              }
              j += 1
            }
            return unescape_xml(v)
          }
        }
      }
    }
    i += 1
  }
  ""
}

///|
/// XML 实体单遍解码（&lt; &gt; &quot; &apos; &amp; 与数字实体；未知实体原样保留）
pub fn unescape_xml(s : String) -> String {
  let mut out = ""
  let len = s.length()
  let mut i = 0
  while i < len {
    match s.get_char(i) {
      Some('&') =>
        match find_char_from(s, ';', i + 1, 12) {
          Some(j) => {
            let entity = s.substring(start=i + 1, end=j).to_string()
            match decode_entity(entity) {
              Some(v) => {
                out = out + v
                i = j + 1
              }
              None => {
                out = out + "&"
                i += 1
              }
            }
          }
          None => {
            out = out + "&"
            i += 1
          }
        }
      Some(c) => {
        out = out + c.to_string()
        i += 1
      }
      None => i += 1
    }
  }
  out
}

///|
fn decode_entity(entity : String) -> String? {
  if entity == "lt" {
    Some("<")
  } else if entity == "gt" {
    Some(">")
  } else if entity == "quot" {
    Some("\"")
  } else if entity == "apos" {
    Some("'")
  } else if entity == "amp" {
    Some("&")
  } else if entity.length() >= 3 && (entity.get_char(0) == Some('#')) {
    // 数字实体 &#NN; / &#xNN;
    let rest = entity.substring(start=1).to_string()
    let hex_mode = rest.length() > 0 && (rest.get_char(0) == Some('x') || rest.get_char(0) == Some('X'))
    let digits = if hex_mode {
      rest.substring(start=1).to_string()
    } else {
      rest
    }
    let mut code = 0
    let mut k = 0
    let mut ok = digits.length() > 0
    while k < digits.length() {
      match digits.get_char(k) {
        Some(c) => {
          let cv = c.to_int()
          let d : Int = if cv >= 48 && cv <= 57 {
            cv - 48
          } else if hex_mode && cv >= 97 && cv <= 102 {
            cv - 87
          } else if hex_mode && cv >= 65 && cv <= 70 {
            cv - 55
          } else {
            ok = false
            0
          }
          if ok {
            code = if hex_mode { code * 16 + d } else { code * 10 + d }
          }
        }
        None => ok = false
      }
      if !ok {
        break
      }
      k += 1
    }
    if ok && code > 0 && code <= 0x10FFFF {
      codepoint_to_string(code)
    } else {
      None
    }
  } else {
    None
  }
}

///|
/// 码点 → 1-4 字节 UTF-8 字符串
fn codepoint_to_string(code : Int) -> String? {
  let n : Int = if code < 0x80 {
    1
  } else if code < 0x800 {
    2
  } else if code < 0x10000 {
    3
  } else {
    4
  }
  let arr : FixedArray[Byte] = FixedArray::make(n, (0).to_byte())
  if n == 1 {
    arr[0] = code.to_byte()
  } else if n == 2 {
    arr[0] = (0xC0 | (code >> 6)).to_byte()
    arr[1] = (0x80 | (code & 0x3F)).to_byte()
  } else if n == 3 {
    arr[0] = (0xE0 | (code >> 12)).to_byte()
    arr[1] = (0x80 | ((code >> 6) & 0x3F)).to_byte()
    arr[2] = (0x80 | (code & 0x3F)).to_byte()
  } else {
    arr[0] = (0xF0 | (code >> 18)).to_byte()
    arr[1] = (0x80 | ((code >> 12) & 0x3F)).to_byte()
    arr[2] = (0x80 | ((code >> 6) & 0x3F)).to_byte()
    arr[3] = (0x80 | (code & 0x3F)).to_byte()
  }
  let bytes = Bytes::from_fixedarray(arr)
  let r : Result[String, Error] = try Ok(@utf8.decode(bytes.clamped_view())) catch {
    _ => Ok("")
  }
  match r {
    Ok(s) => Some(s)
    Err(_) => None
  }
}

///|
fn find_char_from(s : String, target : Char, from : Int, max_span : Int) -> Int? {
  let mut i = from
  let limit = if from + max_span < s.length() {
    from + max_span
  } else {
    s.length()
  }
  while i < limit {
    if s.get_char(i) == Some(target) {
      return Some(i)
    }
    i += 1
  }
  None
}

///|
/// XML 文本转义（导出用；& 最先，保证不二次转义）
pub fn escape_xml(s : String) -> String {
  let mut out = ""
  let len = s.length()
  let mut i = 0
  while i < len {
    match s.get_char(i) {
      Some('&') => out = out + "&amp;"
      Some('<') => out = out + "&lt;"
      Some('>') => out = out + "&gt;"
      Some('"') => out = out + "&quot;"
      Some('\'') => out = out + "&apos;"
      Some(c) => out = out + c.to_string()
      None => ()
    }
    i += 1
  }
  out
}
