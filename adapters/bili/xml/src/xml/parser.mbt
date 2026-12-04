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
// 实现（2026-11-29 起）：交给 Milky2018/xml 的严格拉取解析器 Reader，事件驱动。
// - 解析前先过 @xmlcore.normalize_xml：命名实体按语义解码成真实字符（&nbsp; → U+00A0），
//   裸 `&` / 表外实体 / 非法控制字符按"能转义就转义、真非法才剔除"处理。
// - 记录级 ByteRange：库的 span 是 UTF-16 码元偏移，经 @xmlcore.Normalized 的锚点表
//   换算回**原始文件字节偏移**，保真语义不变。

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
  byte_offset : Int32
  /// '<d' 起到 '</d>' 结束的字节长度
  byte_length : Int32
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
  /// 词法归一化修复摘要（空串=原文即严格 XML）；进 preservation note
  repair_note : String
}

///|
/// 解析 bili 弹幕 XML。解码失败/无 <i> 根/标签畸形 → AdapterError。
pub fn parse_bili_xml(bytes : Bytes) -> BiliXmlDoc raise {
  let text = @utf8.decode(bytes.clamped_view())
  parse_bili_xml_str(text)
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
fn client_tag_of(elem : @x.XmlElement) -> BiliXmlClientTag {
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
pub fn parse_bili_xml_str(text : String) -> BiliXmlDoc raise {
  // 非标 bili XML 的三种实测形态（第三方爬虫 / 转存工具，多数是模板拼字符串、不走 XML 库）：
  //   - 正文里的 `<` 不转义（`Ciallo～(∠・ω< )⌒★`、`<——钢丝玩家`）→ `<d>` 按纯文本叶子处理；
  //   - 文件被截断，没有 `</i>`（或最后一条记录只写了一半）→ 补全 / 剔除；
  //   - 文档闭合后又被追加记录，`</i>` 出现在文件中间 → 忽略该闭合标签。
  // 修复全部在归一化层完成并逐项计数（repair_note），原始字节仍整块保留在附件里。
  let norm = @xmlcore.normalize_xml_with(
    text,
    { text_only_elements: ["d"], repair_structure: true },
  )
  let reader = @x.Reader::from_string(norm.text)
  let chatserver : Ref[String] = Ref("")
  let chatid : Ref[String] = Ref("")
  let mission : Ref[String] = Ref("")
  let maxlimit : Ref[String] = Ref("")
  let state : Ref[String] = Ref("")
  let real_name : Ref[String] = Ref("")
  let source : Ref[String] = Ref("")
  let danuni_tip : Ref[BiliXmlDanuniTip?] = Ref(None)
  let client_tag : Ref[BiliXmlClientTag?] = Ref(None)
  let danmakus : Array[BiliXmlDanmaku] = []
  // 深度：<i> 开始时 depth=1
  let mut depth = 0
  let mut saw_root = false
  // <d> 累积态
  let mut in_d = false
  let mut d_p = ""
  let mut d_dan_any = ""
  let mut d_start = 0
  let mut d_text = StringBuilder()
  // 叶子文本累积态（头部元素 / danuni 子元素共用）
  let mut text_name = ""
  let mut text_depth = 0
  let mut text_buf = StringBuilder()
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
              "缺少 <i> 根元素（非 bilibili 弹幕 XML）：根为 <\{elem.name}>",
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
            "danuni" =>
              danuni_tip.val = Some({ meassage: "", version: "", data: "", })
            _ => {
              text_name = elem.name
              text_depth = 2
              text_buf = StringBuilder()
            }
          }
        } else if depth == 3 && !in_d && danuni_tip.val is Some(_) {
          text_name = elem.name
          text_depth = 3
          text_buf = StringBuilder()
        }
      }
      @x.EventKind::Empty(elem) => {
        if !saw_root {
          raise @adapter_api.AdapterError::MalformedInput(
            "缺少 <i> 根元素（非 bilibili 弹幕 XML）",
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
      @x.EventKind::Text(t) =>
        if in_d {
          d_text.write_string(t)
        } else if text_depth > 0 {
          text_buf.write_string(t)
        }
      @x.EventKind::CData(t) =>
        if in_d {
          d_text.write_string(t)
        } else if text_depth > 0 {
          text_buf.write_string(t)
        }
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
        } else if text_name == name && text_depth == depth {
          let value = text_buf.to_string()
          match name {
            "chatserver" => chatserver.val = value
            "chatid" => chatid.val = value
            "mission" => mission.val = value
            "maxlimit" => maxlimit.val = value
            "state" => state.val = value
            "real_name" => real_name.val = value
            "source" => source.val = value
            "meassage" =>
              match danuni_tip.val {
                Some(tip) => danuni_tip.val = Some({ ..tip, meassage: value, })
                None => ()
              }
            "version" =>
              match danuni_tip.val {
                Some(tip) => danuni_tip.val = Some({ ..tip, version: value, })
                None => ()
              }
            "data" =>
              match danuni_tip.val {
                Some(tip) => danuni_tip.val = Some({ ..tip, data: value, })
                None => ()
              }
            _ => ()
          }
          text_name = ""
          text_depth = 0
        }
        depth -= 1
      }
      @x.EventKind::Eof => done = true
      _ => ()
    }
  }
  if !saw_root {
    raise @adapter_api.AdapterError::MalformedInput(
      "缺少 <i> 根元素（非 bilibili 弹幕 XML）",
    )
  }
  {
    chatserver: chatserver.val,
    chatid: chatid.val,
    mission: mission.val,
    maxlimit: maxlimit.val,
    state: state.val,
    real_name: real_name.val,
    source: source.val,
    danuni_tip: danuni_tip.val,
    client_tag: client_tag.val,
    danmakus,
    repair_note: norm.repair_summary(),
  }
}
