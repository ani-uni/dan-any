// iQiyi（爱奇艺）弹幕 XML 解析器。
//
// 格式（2026-11-29 线上实测 `.z` 段解压后，见仓库外 iqiyi-research/）：
//   <?xml version="1.0" encoding="UTF-8"?><danmu>
//     <code>A00000</code>
//     <data>
//       <entry><int>1</int><list>
//         <bulletInfo>
//           <contentId>1626608551914007805</contentId>
//           <content>嗯这不是蓝精灵吗</content>
//           <parentId>0</parentId>
//           <showTime>1</showTime>
//           <font>14</font><color>ffffff</color><opacity>5</opacity>
//           <position>0</position><background>0</background>
//           <variableEffectId>0</variableEffectId>
//           <isReply>null</isReply>
//           <likeCount>2</likeCount><plusCount>0</plusCount><dissCount>0</dissCount>
//           <isShowLike>false</isShowLike><isShowLikeTest>false</isShowLikeTest>
//           <isShowReplyFlag>false</isShowReplyFlag><replyCnt>0</replyCnt>
//           <userInfo><senderAvatar>…</senderAvatar><uid>…</uid><udid>null</udid><name>…</name></userInfo>
//           <contentType>0</contentType><subType>0</subType><src>0</src>
//           <spoiler>false</spoiler><halfScreenShow>1</halfScreenShow>
//           <scoreLevel>3</scoreLevel><emotionType>1</emotionType><imageEmotionType>0</imageEmotionType>
//         </bulletInfo>
//       </list></entry>
//     </data>
//     <sum>349451</sum><validSum>183399</validSum><duration>6779</duration>
//     <ts>2026-10-24 19:23:01</ts><makeVersion>106</makeVersion>
//   </danmu>
//
// 设计：
// - 单遍字符扫描 + UTF-8 字节偏移跟踪（记录级 ByteRange 保真定位，同 bili-xml）。
// - `<bulletInfo>` 内的子元素按官方 APK Danmu.proto 的 BulletInfo 字段名收集（同名同义）；
//   `userInfo`/`minVersion` 两个结构化子元素单独收集其子元素。
// - 未在官方 proto 中的元素也原样收进 fields（不丢字段，供扩展载荷使用）。
// - 旧 XML **不含** `addTime` 与全部线上远未来字段（如 colorInfo/score/btnType）：
//   缺失即缺失，不做默认值填充。
// - 实体解码用 unescape（数字实体 &#128514; 实测存在于 content/userInfo.name，
//   前端历史正则 `&#\d{2};` 剥离很可能是针对 2 位十进制控制实体的临时修补，
//   会误伤合法 emoji；v3 完整按 XML 规则解码，原始字节另有 EXACT_BYTE 兜底）。

///|
/// 一个 <bulletInfo> 的原始子元素集合 + 记录级字节定位
pub(all) struct IqiyiXmlBullet {
  /// 子元素名 → 解码后的文本（同名重复时保留首个；官方结构内无重复元素）
  fields : Map[String, String]
  /// userInfo 子元素
  user : Map[String, String]
  /// minVersion 子元素（iPhone/iPad/GPhone/GPad）
  min_version : Map[String, String]
  /// 每行原始元素文本 <name>value</name>（实体解码前），用于逐字段原样保真
  raw_fields : Map[String, String]
  /// '<bulletInfo' 起始字节偏移（在 import_bytes 输入字节内）
  byte_offset : Int
  /// '<bulletInfo' 起到 '</bulletInfo>' 结束的字节长度
  byte_length : Int
}

///|
/// 产物客户端信息（v3 标记，元素 <dan_any ... />，属性与 JSON 键同名同义）。
/// 内容定义见 core/dan-any-core/src/dan_any/client.mbt。
pub(all) struct IqiyiXmlClientTag {
  mut client : String
  /// 字段名避开 MoonBit 关键字 impl（XML 属性仍写 "impl"）
  mut impl_ : String
  mut version : String
  mut transformer : String
  mut transformer_version : String
  mut data : String
}

///|
/// v1/v2 升级标记（v2 DanUniConvertTip，元素 <danuni>）。
pub(all) struct IqiyiXmlDanuniTip {
  mut meassage : String
  mut version : String
  mut data : String
}

///|
/// 解析出的 XML 文档
pub(all) struct IqiyiXmlDoc {
  mut code : String
  mut sum : String
  mut valid_sum : String
  mut duration : String
  mut ts : String
  mut make_version : String
  /// v1/v2 升级标记（原生 iqiyi XML 无此元素）
  mut danuni_tip : IqiyiXmlDanuniTip?
  /// dan_any 产物客户端信息（<dan_any ... />）
  mut client_tag : IqiyiXmlClientTag?
  bullets : Array[IqiyiXmlBullet]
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
/// 解析 iQiyi 弹幕 XML（已解压的明文）。
/// 无 <danmu> 根 / 结构畸形 → MalformedInput。
pub fn parse_iqiyi_xml(bytes : Bytes) -> IqiyiXmlDoc raise {
  let text = @utf8.decode(bytes.clamped_view())
  parse_iqiyi_xml_str(text)
}

///|
/// 字符串入口
pub fn parse_iqiyi_xml_str(text : String) -> IqiyiXmlDoc raise {
  let cur = { s: text, ci: 0, bi: 0 }
  // 注意：guard 无 else 分支会 panic（不是可捕获错误），故用显式 match 抛结构化错误
  let start = match cur.find("<danmu>") {
    Some(c) => c
    None =>
      raise @adapter_api.AdapterError::MalformedInput(
        "缺少 <danmu> 根元素（非 iQiyi 弹幕 XML）",
      )
  }
  cur.ci = start.ci
  cur.bi = start.bi
  cur.skip("<danmu>")
  let header : Ref[IqiyiXmlDoc] = Ref({
    code: "",
    sum: "",
    valid_sum: "",
    duration: "",
    ts: "",
    make_version: "",
    danuni_tip: None,
    client_tag: None,
    bullets: [],
  })
  let bullets : Array[IqiyiXmlBullet] = []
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
    if cur.starts_with("</danmu") {
      break
    }
    // <data>/<entry>/<list> 是纯容器，直接推进
    if cur.starts_with("<data>") {
      cur.skip("<data>")
      continue
    }
    if cur.starts_with("<data ") {
      skip_open_tag(cur)
      continue
    }
    if cur.starts_with("</data>") {
      cur.skip("</data>")
      continue
    }
    if cur.starts_with("<entry>") {
      cur.skip("<entry>")
      continue
    }
    if cur.starts_with("</entry>") {
      cur.skip("</entry>")
      continue
    }
    if cur.starts_with("<list>") {
      cur.skip("<list>")
      continue
    }
    if cur.starts_with("</list>") {
      cur.skip("</list>")
      continue
    }
    if cur.starts_with("<bulletInfo>") || cur.starts_with("<bulletInfo ") {
      parse_bullet_element(cur, bullets)
      continue
    }
    // 文档级头部或未知标签
    let name = read_tag_name(cur)
    match name {
      "code" | "sum" | "validSum" | "duration" | "ts" | "makeVersion" =>
        read_text_element_into_header(cur, name, header)
      "danuni" => read_tip_element(cur, header)
      "dan_any" => read_client_tag_element(cur, header)
      "int" => skip_text_element(cur)
      _ => skip_unknown_element(cur, name)
    }
  }
  { ..header.val, bullets, }
}

///|
/// 读取标签名（cur 位于 '<'，消费 '<' 与名字，停在名字后）
fn read_tag_name(cur : Cursor) -> String {
  cur.advance() // '<'
  let mut name = ""
  let end_i = cur.s.length()
  while cur.ci < end_i {
    match cur.peek() {
      Some('>') | Some(' ') | Some('/') | Some('\n') | Some('\t') | Some('\r') => break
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
/// 跳过开标签剩余部分（直到 '>'，含自闭合）
fn skip_open_tag(cur : Cursor) -> Unit raise {
  let end_i = cur.s.length()
  let mut closed = false
  while cur.ci < end_i {
    match cur.peek() {
      Some('>') => {
        closed = true
        break
      }
      Some(_) => cur.advance()
      None => break
    }
  }
  if !closed {
    raise @adapter_api.AdapterError::MalformedInput("开标签未闭合")
  }
  cur.advance() // '>'
}

///|
/// 读 <name>text</name>，返回解码后文本与消费后游标（cur 停在 </name> 之后）。
/// 自闭合 <name/> → 空文本。
fn read_text_element(cur : Cursor, name : String) -> String raise {
  // 已消费 '<' 与 name
  let mut self_closing = false
  let end_i = cur.s.length()
  while cur.ci < end_i {
    match cur.peek() {
      Some('>') => break
      Some('/') => {
        self_closing = true
        cur.advance()
      }
      Some(_) => cur.advance()
      None => break
    }
  }
  if cur.peek() != Some('>') {
    raise @adapter_api.AdapterError::MalformedInput("<\{name}> 标签未闭合")
  }
  cur.advance() // '>'
  if self_closing {
    return ""
  }
  let start_ci = cur.ci
  let closer = "</\{name}>"
  let close = match cur.find(closer) {
    Some(c) => c
    None => raise @adapter_api.AdapterError::MalformedInput("<\{name}> 缺少 </\{name}>")
  }
  let raw = cur.s.substring(start=start_ci, end=close.ci).to_string()
  cur.ci = close.ci
  cur.bi = close.bi
  cur.skip(closer)
  unescape_xml(raw)
}

///|
/// 原样（实体解码前）读取 <name>text</name>
fn read_raw_element(cur : Cursor, name : String) -> String raise {
  let mut self_closing = false
  let end_i = cur.s.length()
  while cur.ci < end_i {
    match cur.peek() {
      Some('>') => break
      Some('/') => {
        self_closing = true
        cur.advance()
      }
      Some(_) => cur.advance()
      None => break
    }
  }
  if cur.peek() != Some('>') {
    raise @adapter_api.AdapterError::MalformedInput("<\{name}> 标签未闭合")
  }
  cur.advance()
  if self_closing {
    return ""
  }
  let start_ci = cur.ci
  let closer = "</\{name}>"
  let close = match cur.find(closer) {
    Some(c) => c
    None => raise @adapter_api.AdapterError::MalformedInput("<\{name}> 缺少 </\{name}>")
  }
  let raw = cur.s.substring(start=start_ci, end=close.ci).to_string()
  cur.ci = close.ci
  cur.bi = close.bi
  cur.skip(closer)
  raw
}

///|
/// 读取 <name>text</name> 写入 header 对应字段
fn read_text_element_into_header(
  cur : Cursor,
  name : String,
  header : Ref[IqiyiXmlDoc],
) -> Unit raise {
  let v = read_text_element(cur, name)
  let h = header.val
  if name == "code" {
    h.code = v
  } else if name == "sum" {
    h.sum = v
  } else if name == "validSum" {
    h.valid_sum = v
  } else if name == "duration" {
    h.duration = v
  } else if name == "ts" {
    h.ts = v
  } else if name == "makeVersion" {
    h.make_version = v
  }
}

///|
/// 读文本元素并丢弃（<entry><int> 桶编号）
fn skip_text_element(cur : Cursor) -> Unit raise {
  let name = read_tag_name(cur)
  let _ = read_text_element(cur, name)
}

///|
/// 跳过整个未知元素（含其内容与结束标签）
fn skip_unknown_element(cur : Cursor, name : String) -> Unit raise {
  // 已知名字已从 cur 消费；读属性到 '>' 再定位结束标签
  let end_i = cur.s.length()
  while cur.ci < end_i {
    match cur.peek() {
      Some('>') => break
      Some(_) => cur.advance()
      None => break
    }
  }
  if cur.peek() != Some('>') {
    return
  }
  cur.advance()
  let closer = "</\{name}>"
  match cur.find(closer) {
    Some(c) => {
      cur.ci = c.ci
      cur.bi = c.bi
      cur.skip(closer)
    }
    None => ()
  }
}

///|
/// 解析 <bulletInfo> … </bulletInfo>，结果追加进 bullets；结束时 cur 停在结束标签之后
fn parse_bullet_element(
  cur : Cursor,
  bullets : Array[IqiyiXmlBullet],
) -> Unit raise {
  let b_offset = cur.bi
  let _ = read_tag_name(cur) // 消费 "<bulletInfo"
  skip_open_tag(cur)
  let fields : Map[String, String] = Map::new()
  let raw_fields : Map[String, String] = Map::new()
  let user : Map[String, String] = Map::new()
  let min_version : Map[String, String] = Map::new()
  let end_i = cur.s.length()
  while cur.ci < end_i {
    match cur.find("<") {
      Some(c) => {
        cur.ci = c.ci
        cur.bi = c.bi
      }
      None => break
    }
    if cur.starts_with("</bulletInfo") {
      break
    }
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
    let name = read_tag_name(cur)
    if name == "userInfo" {
      parse_nested_fields(cur, "userInfo", user)
      continue
    }
    if name == "minVersion" {
      parse_nested_fields(cur, "minVersion", min_version)
      continue
    }
    // 普通叶子元素：解码值 + 原始值各存一份
    let raw = read_raw_element(cur, name)
    // 同一开标签已被 read_raw_element 消费，故把起始位置复位到元素开头重读解码值
    let value = unescape_xml(raw)
    if !fields.contains(name) {
      fields[name] = value
    }
    raw_fields[name] = raw
  }
  // 结束标签
  let close = match cur.find("</bulletInfo>") {
    Some(c) => c
    None => raise @adapter_api.AdapterError::MalformedInput("<bulletInfo> 缺少 </bulletInfo>")
  }
  let byte_length = close.bi + 13 - b_offset // 含 "</bulletInfo>"
  let _ = close
  cur.ci = close.ci
  cur.bi = close.bi
  cur.skip("</bulletInfo>")
  bullets.push({
    fields,
    user,
    min_version,
    raw_fields,
    byte_offset: b_offset,
    byte_length,
  })
}

///|
/// 解析结构化子元素（<userInfo>/<minVersion>）内的叶子元素到 out
fn parse_nested_fields(
  cur : Cursor,
  outer : String,
  out : Map[String, String],
) -> Unit raise {
  // 跳过属性到 '>'
  skip_open_tag(cur)
  let closer = "</\{outer}>"
  let end_i = cur.s.length()
  while cur.ci < end_i {
    match cur.find("<") {
      Some(c) => {
        cur.ci = c.ci
        cur.bi = c.bi
      }
      None => break
    }
    if cur.starts_with(closer) {
      break
    }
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
    let name = read_tag_name(cur)
    let value = read_text_element(cur, name)
    if !out.contains(name) {
      out[name] = value
    }
  }
  match cur.find(closer) {
    Some(c) => {
      cur.ci = c.ci
      cur.bi = c.bi
      cur.skip(closer)
    }
    None => ()
  }
}

///|
/// 读取 <danuni>meassage/version/data</danuni> 升级标记
fn read_tip_element(cur : Cursor, header : Ref[IqiyiXmlDoc]) -> Unit raise {
  let tip : IqiyiXmlDanuniTip = { meassage: "", version: "", data: "", }
  let inner : Map[String, String] = Map::new()
  parse_nested_fields(cur, "danuni", inner)
  match inner.get("meassage") {
    Some(v) => tip.meassage = v
    None => ()
  }
  match inner.get("version") {
    Some(v) => tip.version = v
    None => ()
  }
  match inner.get("data") {
    Some(v) => tip.data = v
    None => ()
  }
  header.val.danuni_tip = Some(tip)
}

///|
/// 读取 <dan_any client=".." impl=".." version=".." transformer=".."
/// transformer_version=".." data=".." /> 产物客户端信息
fn read_client_tag_element(cur : Cursor, header : Ref[IqiyiXmlDoc]) -> Unit raise {
  let tag : IqiyiXmlClientTag = {
    client: "",
    impl_: "",
    version: "",
    transformer: "",
    transformer_version: "",
    data: "",
  }
  // cur 位于 '<'，名字已读；收集属性直到 '>' 或 '/>'
  let attr = collect_open_tag_attrs(cur)
  match extract_attr(attr, "client") {
    Some(v) => tag.client = v
    None => ()
  }
  match extract_attr(attr, "impl") {
    Some(v) => tag.impl_ = v
    None => ()
  }
  match extract_attr(attr, "version") {
    Some(v) => tag.version = v
    None => ()
  }
  match extract_attr(attr, "transformer") {
    Some(v) => tag.transformer = v
    None => ()
  }
  match extract_attr(attr, "transformer_version") {
    Some(v) => tag.transformer_version = v
    None => ()
  }
  match extract_attr(attr, "data") {
    Some(v) => tag.data = v
    None => ()
  }
  header.val.client_tag = Some(tag)
}

///|
/// 收集开标签属性区（并消费到 '>'；自闭合的 '/>' 也消费）
fn collect_open_tag_attrs(cur : Cursor) -> String raise {
  let mut attr = ""
  let end_i = cur.s.length()
  let mut closed = false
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
    raise @adapter_api.AdapterError::MalformedInput("开标签未闭合")
  }
  cur.advance() // '>'
  attr
}

///|
/// 从属性串里取 `name="value"` / `name='value'` 的值（实体解码后）。
/// 手工扫描（String::find 无 from 参数）：按 token 边界匹配，避免
/// `data` 误命中 `transformer_data` 之类的子串。
pub fn extract_attr(attr : String, name : String) -> String? {
  let needle = name + "="
  let len = attr.length()
  let mut i = 0
  while i < len {
    // 定位 name= 且前一位是空白（token 边界）
    let at_boundary = if i == 0 {
      true
    } else {
      match attr.get_char(i - 1) {
        Some(c) => c == ' ' || c == '\n' || c == '\t' || c == '\r'
        None => false
      }
    }
    if at_boundary && starts_at(attr, i, needle) {
      let mut p = i + needle.length()
      // 允许 `name = "v"` 的空白
      while p < len && attr.get_char(p) == Some(' ') {
        p += 1
      }
      if p >= len {
        return None
      }
      let quote = match attr.get_char(p) {
        Some(q) => q
        None => return None
      }
      if quote != '"' && quote != '\'' {
        return None
      }
      let mut q = p + 1
      while q < len {
        match attr.get_char(q) {
          Some(c) =>
            if c == quote {
              let raw = attr.substring(start=p + 1, end=q).to_string()
              return Some(unescape_xml(raw))
            }
          None => return None
        }
        q += 1
      }
      return None
    }
    i += 1
  }
  None
}

///|
/// s 的下标 i 起是否匹配 needle
fn starts_at(s : String, i : Int, needle : String) -> Bool {
  let n = needle.length()
  if i + n > s.length() {
    return false
  }
  let mut k = 0
  while k < n {
    match s.get_char(i + k) {
      Some(a) =>
        match needle.get_char(k) {
          Some(b) =>
            if a != b {
              return false
            }
          None => return false
        }
      None => return false
    }
    k += 1
  }
  true
}

///|
/// XML 实体解码（&lt; &gt; &quot; &apos; &amp; &#NN; &#xNN;）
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
fn find_char_from(s : String, target : Char, from : Int, max_span : Int) -> Int? {
  let mut i = from
  let limit = if from + max_span < s.length() {
    from + max_span
  } else {
    s.length()
  }
  while i < limit {
    match s.get_char(i) {
      Some(c) =>
        if c == target {
          return Some(i)
        }
      None => return None
    }
    i += 1
  }
  None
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
  } else if entity.length() >= 2 && entity.get_char(0) == Some('#') {
    // 数字实体最短为 "#9"（2 字符）；旧代码写 >=3，导致 &#9; / &#0; 之类
    // 单数字实体一律解码失败（2026-11-29 审查发现）
    let rest = entity.substring(start=1).to_string()
    let hex_mode = rest.length() > 0 &&
      (rest.get_char(0) == Some('x') || rest.get_char(0) == Some('X'))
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
fn codepoint_to_string(code : Int) -> String? {
  if code < 0x80 {
    // ASCII：单字节 UTF-8。注意不能写 `[code].to_string()`——那会得到数组的
    // Show 形式 "[60]" 而不是字符（2026-11-29 审查发现）
    Some(utf8_bytes_to_string([code]))
  } else if code < 0x800 {
    let b0 = 0xC0 | (code >> 6)
    let b1 = 0x80 | (code & 0x3F)
    Some(utf8_bytes_to_string([b0, b1]))
  } else if code < 0x10000 {
    let b0 = 0xE0 | (code >> 12)
    let b1 = 0x80 | ((code >> 6) & 0x3F)
    let b2 = 0x80 | (code & 0x3F)
    Some(utf8_bytes_to_string([b0, b1, b2]))
  } else {
    let b0 = 0xF0 | (code >> 18)
    let b1 = 0x80 | ((code >> 12) & 0x3F)
    let b2 = 0x80 | ((code >> 6) & 0x3F)
    let b3 = 0x80 | (code & 0x3F)
    Some(utf8_bytes_to_string([b0, b1, b2, b3]))
  }
}

///|
fn utf8_bytes_to_string(bytes : Array[Int]) -> String {
  let b : Bytes = Bytes::from_array(bytes.map(x => x.to_byte()))
  // 4 字节序列已在 codepoint_to_string 保证合法，解码不会失败
  let decoded : Result[String, Error] = try Ok(@utf8.decode(b)) catch {
    e => Err(e)
  }
  match decoded {
    Ok(s) => s
    Err(_) => ""
  }
}

///|
/// XML 文本转义（导出）
pub fn escape_xml(s : String) -> String {
  let mut out = ""
  let len = s.length()
  let mut i = 0
  while i < len {
    match s.get_char(i) {
      Some('<') => out = out + "&lt;"
      Some('>') => out = out + "&gt;"
      Some('&') => out = out + "&amp;"
      Some('"') => out = out + "&quot;"
      Some('\'') => out = out + "&apos;"
      Some(c) => out = out + c.to_string()
      None => ()
    }
    i += 1
  }
  out
}

///|
/// 供同包 transformer 使用的转义入口（实现见上方 escape_xml）
pub fn escape_xml_text(s : String) -> String {
  escape_xml(s)
}
