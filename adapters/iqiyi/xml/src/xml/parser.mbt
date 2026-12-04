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
// 实现（2026-11-29 起）：交给 Milky2018/xml 的严格拉取解析器 Reader，事件驱动。
// - 解析前先过 @xmlcore.normalize_xml：命名实体按语义解码成真实字符（&nbsp; → U+00A0），
//   裸 `&` / 表外实体 / 非法控制字符按"能转义就转义、真非法才剔除"处理。
// - `<bulletInfo>` 内的子元素按官方 APK Danmu.proto 的 BulletInfo 字段名收集（同名同义）；
//   `userInfo`/`minVersion` 两个结构化子元素单独收集其子元素。
// - 未在官方 proto 中的元素也原样收进 fields（不丢字段，供扩展载荷使用）。
// - 旧 XML **不含** `addTime` 与全部线上远未来字段：缺失即缺失，不做默认值填充。
// - 记录级 ByteRange：库的 span 是 UTF-16 码元偏移，经 @xmlcore.Normalized 的锚点表
//   换算回**原始文件字节偏移**。

///|
/// 一个 <bulletInfo> 的原始子元素集合 + 记录级字节定位
pub(all) struct IqiyiXmlBullet {
  /// 子元素名 → 解码后的文本（同名重复时保留首个；官方结构内无重复元素）
  fields : Map[String, String]
  /// userInfo 子元素
  user : Map[String, String]
  /// minVersion 子元素（iPhone/iPad/GPhone/GPad）
  min_version : Map[String, String]
  /// '<bulletInfo' 起始字节偏移（在 import_bytes 输入字节内）
  byte_offset : Int32
  /// '<bulletInfo' 起到 '</bulletInfo>' 结束的字节长度
  byte_length : Int32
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
  /// 词法归一化修复摘要（空串=原文即严格 XML）；进 preservation note
  repair_note : String
}

///|
/// 解析 iQiyi 弹幕 XML（已解压的明文）。
/// 无 <danmu> 根 / 结构畸形 → MalformedInput。
pub fn parse_iqiyi_xml(bytes : Bytes) -> IqiyiXmlDoc raise {
  let text = @utf8.decode(bytes.clamped_view())
  parse_iqiyi_xml_str(text)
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
fn client_tag_of(elem : @x.XmlElement) -> IqiyiXmlClientTag {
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
/// 字符串入口
pub fn parse_iqiyi_xml_str(text : String) -> IqiyiXmlDoc raise {
  // content（弹幕正文）与 userInfo/name（昵称）是用户自由文本的叶子元素。导出方若用模板
  // 拼 XML 而不走 XML 库，其中的 `<` 不会转义：按字面量修复，不当成子元素、也不整份拒绝。
  let norm = @xmlcore.normalize_xml_with(
    text,
    { text_only_elements: ["content", "name"], repair_structure: false },
  )
  let reader = @x.Reader::from_string(norm.text)
  let code : Ref[String] = Ref("")
  let sum : Ref[String] = Ref("")
  let valid_sum : Ref[String] = Ref("")
  let duration : Ref[String] = Ref("")
  let ts : Ref[String] = Ref("")
  let make_version : Ref[String] = Ref("")
  let danuni_tip : Ref[IqiyiXmlDanuniTip?] = Ref(None)
  let client_tag : Ref[IqiyiXmlClientTag?] = Ref(None)
  let bullets : Array[IqiyiXmlBullet] = []
  // 深度：<danmu> 开始时 depth=1
  let mut depth = 0
  let mut saw_root = false
  // <bulletInfo> 累积态
  let mut in_bullet = false
  let mut bullet_depth = 0
  let mut b_start = 0
  let mut fields : Map[String, String] = Map([])
  let mut user : Map[String, String] = Map([])
  let mut min_version : Map[String, String] = Map([])
  // 容器上下文：0=无，1=userInfo，2=minVersion
  let mut sub_container = 0
  // 叶子文本累积态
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
          if elem.name != "danmu" {
            raise @adapter_api.AdapterError::MalformedInput(
              "缺少 <danmu> 根元素（非 iQiyi 弹幕 XML）：根为 <\{elem.name}>",
            )
          }
          saw_root = true
        } else if in_bullet {
          if depth == bullet_depth + 1 {
            if elem.name == "userInfo" {
              sub_container = 1
            } else if elem.name == "minVersion" {
              sub_container = 2
            } else {
              sub_container = 0
              text_name = elem.name
              text_depth = depth
              text_buf = StringBuilder()
            }
          } else if depth == bullet_depth + 2 && sub_container != 0 {
            text_name = elem.name
            text_depth = depth
            text_buf = StringBuilder()
          }
        } else {
          if !saw_root {
            raise @adapter_api.AdapterError::MalformedInput(
              "缺少 <danmu> 根元素（非 iQiyi 弹幕 XML）",
            )
          }
          if depth == 2 {
            match elem.name {
              "dan_any" => client_tag.val = Some(client_tag_of(elem))
              "danuni" =>
                danuni_tip.val = Some({ meassage: "", version: "", data: "", })
              _ => {
                text_name = elem.name
                text_depth = 2
                text_buf = StringBuilder()
              }
            }
          } else if depth == 3 && is_tip_some(danuni_tip.val) {
            text_name = elem.name
            text_depth = 3
            text_buf = StringBuilder()
          }
        }
        if !in_bullet && elem.name == "bulletInfo" {
          in_bullet = true
          bullet_depth = depth
          b_start = ev.span.start.offset
          fields = Map([])
          user = Map([])
          min_version = Map([])
          sub_container = 0
          text_name = ""
          text_depth = 0
        }
      }
      @x.EventKind::Empty(elem) =>
        if in_bullet && depth == bullet_depth + 1 {
          // <bulletInfo> 内的自闭合叶子：按空文本收进对应容器
          if sub_container == 1 {
            if !user.contains(elem.name) {
              user[elem.name] = ""
            }
          } else if sub_container == 2 {
            if !min_version.contains(elem.name) {
              min_version[elem.name] = ""
            }
          } else if !fields.contains(elem.name) {
            fields[elem.name] = ""
          }
        } else if depth == 1 && elem.name == "dan_any" {
          client_tag.val = Some(client_tag_of(elem))
        }
      @x.EventKind::Text(t) => if text_depth > 0 { text_buf.write_string(t) }
      @x.EventKind::CData(t) => if text_depth > 0 { text_buf.write_string(t) }
      @x.EventKind::End(name) => {
        if in_bullet && name == "bulletInfo" && depth == bullet_depth {
          let (off, len) = norm.byte_range(b_start, ev.span.end.offset)
          bullets.push({
            fields,
            user,
            min_version,
            byte_offset: off,
            byte_length: len,
          })
          in_bullet = false
          sub_container = 0
          text_name = ""
          text_depth = 0
        } else if text_name == name && text_depth == depth {
          let value = text_buf.to_string()
          if in_bullet {
            if depth == bullet_depth + 2 && sub_container == 1 {
              if !user.contains(name) {
                user[name] = value
              }
            } else if depth == bullet_depth + 2 && sub_container == 2 {
              if !min_version.contains(name) {
                min_version[name] = value
              }
            } else if depth == bullet_depth + 1 {
              if !fields.contains(name) {
                fields[name] = value
              }
            }
          } else {
            match name {
              "code" => code.val = value
              "sum" => sum.val = value
              "validSum" => valid_sum.val = value
              "duration" => duration.val = value
              "ts" => ts.val = value
              "makeVersion" => make_version.val = value
              "meassage" =>
                match danuni_tip.val {
                  Some(tip) =>
                    danuni_tip.val = Some({ ..tip, meassage: value, })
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
      "缺少 <danmu> 根元素（非 iQiyi 弹幕 XML）",
    )
  }
  {
    code: code.val,
    sum: sum.val,
    valid_sum: valid_sum.val,
    duration: duration.val,
    ts: ts.val,
    make_version: make_version.val,
    danuni_tip: danuni_tip.val,
    client_tag: client_tag.val,
    bullets,
    repair_note: norm.repair_summary(),
  }
}

///|
fn is_tip_some(tip : IqiyiXmlDanuniTip?) -> Bool {
  match tip {
    Some(_) => true
    None => false
  }
}
