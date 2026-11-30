// tucao 弹幕 XML 解析器。
//
// 格式（2026-11-30 实测 4546 条，见仓库外 tucao-research/tucao-api-research.md §2）：
//   <?xml version="1.0" encoding="utf-8"?><i>
//   <d p='329.9,1,25,16777215,1409441773'>正文</d>
//   ...
//   </i>
// p 恒 5 段：秒出现时间,mode,字号,十进制 RGB,Unix 发送秒。
// 空池：<?xml version="1.0" encoding="utf-8"?><i></i>
// p 用单引号；<d> 之间是 LF；正文是文本节点（实体需解码）。
//
// 实现：Milky2018/xml 严格 Reader + @xmlcore.normalize_xml 词法归一化；
// 记录级 ByteRange 经锚点表换算回原始文件字节偏移。

///|
/// 单条 <d> 弹幕元素
pub(all) struct TucaoXmlDanmaku {
  /// 原始 p 属性值（导出原生回放的权威来源）
  p : String
  /// dan-any 反向转换器属性：""=原生；"lossy"=有损标记；其余=hex(DanmakuRecord)
  dan_any : String
  /// 正文（实体解码后，不 trim）
  text : String
  /// '<d' 起始字节偏移（在 import_bytes 输入字节内）
  byte_offset : Int32
  /// '<d' 起到 '</d>' 结束的字节长度
  byte_length : Int32
}

///|
/// 文档级产物客户端信息（<dan_any ... />，属性与 JSON 键同名同义）。
/// 内容定义见 core/dan-any-core/src/dan_any/client.mbt。
pub(all) struct TucaoXmlClientTag {
  mut client : String
  /// 字段名避开 MoonBit 关键字 impl（XML 属性仍写 "impl"）
  mut impl_ : String
  mut version : String
  mut transformer : String
  mut transformer_version : String
  mut data : String
}

///|
/// 解析出的 XML 文档
pub(all) struct TucaoXmlDoc {
  /// 产物客户端信息（原生站点响应无此元素）
  mut client_tag : TucaoXmlClientTag?
  danmakus : Array[TucaoXmlDanmaku]
  /// 词法归一化修复摘要（空串=原文即严格 XML）；进 preservation note
  repair_note : String
}

///|
/// 解析 tucao 弹幕 XML。解码失败/无 <i> 根/标签畸形 → AdapterError。
pub fn parse_tucao_xml(bytes : Bytes) -> TucaoXmlDoc raise {
  let text : String = @utf8.decode(bytes.clamped_view()) catch {
    _ =>
      raise @adapter_api.AdapterError::MalformedInput(
        "弹幕 XML 不是合法 UTF-8",
      )
  }
  parse_tucao_xml_str(text)
}

///|
/// 读元素属性（缺失返回空串）
fn attr_of(elem : @x.XmlElement, name : String) -> String {
  match elem.get(name) {
    Some(v) => v
    None => ""
  }
}

///|
fn client_tag_of(elem : @x.XmlElement) -> TucaoXmlClientTag {
  {
    client: attr_of(elem, "client"),
    impl_: attr_of(elem, "impl"),
    version: attr_of(elem, "version"),
    transformer: attr_of(elem, "transformer"),
    transformer_version: attr_of(elem, "transformer_version"),
    data: attr_of(elem, "data"),
  }
}

///|
/// 字符串入口（测试便利）
pub fn parse_tucao_xml_str(text : String) -> TucaoXmlDoc raise {
  let norm = @xmlcore.normalize_xml(text)
  let reader = @x.Reader::from_string(norm.text)
  let client_tag : Ref[TucaoXmlClientTag?] = Ref(None)
  let danmakus : Array[TucaoXmlDanmaku] = []
  // 深度：<i> 开始时 depth=1
  let mut depth = 0
  let mut saw_root = false
  // <d> 累积态
  let mut in_d = false
  let mut d_p = ""
  let mut d_dan_any = ""
  let mut d_start = 0
  let mut d_text = StringBuilder()
  let mut done = false
  while !done {
    let ev = reader.read_event() catch {
      @x.XmlError::At(error~, span~) =>
        raise @adapter_api.AdapterError::MalformedInput(
          "XML 解析失败（\{error}）at \{span.start.line}:\{span.start.column}",
        )
    }
    match ev.kind {
      @x.EventKind::Start(elem) => {
        depth += 1
        if depth == 1 {
          if elem.name != "i" {
            raise @adapter_api.AdapterError::MalformedInput(
              "缺少 <i> 根元素（非 tucao 弹幕 XML）：根为 <\{elem.name}>",
            )
          }
          saw_root = true
        } else if depth == 2 {
          match elem.name {
            "d" => {
              in_d = true
              d_p = attr_of(elem, "p")
              d_dan_any = attr_of(elem, "dan_any")
              d_start = ev.span.start.offset
              d_text = StringBuilder()
            }
            "dan_any" => client_tag.val = Some(client_tag_of(elem))
            _ => ()
          }
        }
      }
      @x.EventKind::Empty(elem) => {
        // 自闭合根 <i/>：站点真实响应是 <i></i>，这里兼容等价写法
        if depth == 0 && elem.name == "i" {
          saw_root = true
        } else if !saw_root {
          raise @adapter_api.AdapterError::MalformedInput(
            "缺少 <i> 根元素（非 tucao 弹幕 XML）",
          )
        }
        // 自闭合元素：父深度即当前 depth
        if depth == 1 && elem.name == "dan_any" {
          client_tag.val = Some(client_tag_of(elem))
        } else if depth == 1 && elem.name == "d" {
          let (off, len) = norm.byte_range(
            ev.span.start.offset,
            ev.span.end.offset,
          )
          danmakus.push({
            p: attr_of(elem, "p"),
            dan_any: attr_of(elem, "dan_any"),
            text: "",
            byte_offset: off,
            byte_length: len,
          })
        }
      }
      @x.EventKind::Text(t) => if in_d { d_text.write_string(t) }
      @x.EventKind::CData(t) => if in_d { d_text.write_string(t) }
      @x.EventKind::End(name) => {
        if in_d && name == "d" {
          in_d = false
          let (off, len) = norm.byte_range(d_start, ev.span.end.offset)
          danmakus.push({
            p: d_p,
            dan_any: d_dan_any,
            text: d_text.to_string(),
            byte_offset: off,
            byte_length: len,
          })
        }
        depth -= 1
      }
      @x.EventKind::Eof => done = true
      _ => ()
    }
  }
  if !saw_root {
    raise @adapter_api.AdapterError::MalformedInput(
      "缺少 <i> 根元素（非 tucao 弹幕 XML）",
    )
  }
  { client_tag: client_tag.val, danmakus, repair_note: norm.repair_summary(), }
}

// ---------------------------------------------------------------------------
// p 属性拆分
// ---------------------------------------------------------------------------

///|
/// p 五段（缺失段为空串，保持原序）
pub(all) struct TucaoXmlP {
  time_s : String
  mode_s : String
  size_s : String
  color_s : String
  addtime_s : String
}

///|
/// 按逗号拆分 p（不做数量校验；多余段也保留在 extra 里供诊断）
pub fn split_tucao_p(p : String) -> (TucaoXmlP, Array[String]) {
  let segs : Array[String] = []
  let mut cur = ""
  let len = p.length()
  let mut i = 0
  while i < len {
    match p.get_char(i) {
      Some(',') => {
        segs.push(cur)
        cur = ""
      }
      Some(c) => cur = cur + c.to_string()
      None => ()
    }
    i += 1
  }
  segs.push(cur)
  let get = fn(idx : Int32) -> String {
    if idx < segs.length() {
      segs[idx]
    } else {
      ""
    }
  }
  let extra : Array[String] = []
  let mut k = 5
  while k < segs.length() {
    extra.push(segs[k])
    k += 1
  }
  (
    {
      time_s: get(0),
      mode_s: get(1),
      size_s: get(2),
      color_s: get(3),
      addtime_s: get(4),
    },
    extra,
  )
}
