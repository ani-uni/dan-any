// DanmakuContent oneof → 文本（各适配器 transformer 反复实现的取文本辅助）。
//
// 收拢前 `content_text` 在 youku/animeko/aiyifan/renren/sohu/hongguo 6 个包里
// 逐字节相同；Native 按 UTF-8 解码，解码失败按空串（与既有实现一致）。

///|
/// 取标准内容的纯文本；RichText 拼接文本块，Native 按 UTF-8 解码（失败视为空），其它形态为空。
pub fn content_text(c : @v3.DanmakuContent?) -> String {
  match c {
    Some(cc) =>
      match cc.body {
        @v3.DanmakuContent_Body::Text(t) => t
        @v3.DanmakuContent_Body::RichText(rich) => {
          let sb = StringBuilder()
          for block in rich.blocks {
            match block.block {
              @v3.RichTextBlock_Block::Text(t) => sb.write_string(t)
              _ => ()
            }
          }
          sb.to_string()
        }
        @v3.DanmakuContent_Body::Native(b) => {
          let s : Result[String, Error] = try {
            Ok(@utf8.decode(b))
          } catch {
            _ => Err(Failure("native content decode failed"))
          }
          match s {
            Ok(t) => t
            Err(_) => ""
          }
        }
        _ => ""
      }
    None => ""
  }
}

///|
/// 取记录的标准内容文本（无 data 时为空）。
pub fn record_text(r : @v3.DanmakuRecord) -> String {
  match r.data {
    Some(d) => content_text(d.content)
    None => ""
  }
}
