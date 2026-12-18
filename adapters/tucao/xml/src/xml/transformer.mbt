// tucao 弹幕 XML 导出转换器。
//
// 输出（与站点 `mukio init` 响应的字节布局一致）：
//   <?xml version="1.0" encoding="utf-8"?><i><dan_any .../><d p='秒,mode,字号,颜色,发送秒'>正文</d>
//   <d ...></d>
//   </i>
// - 原生 tucao 记录：p 原串回放（tucao.raw），不重新格式化。
// - 非原生记录：由标准语义生成；时间最多 3 位小数（去尾零），mode 写回官网口径的 1/2/3；
//   若来源是 tucao 且带原始 mode，则优先原值（保住 4/5/6/7 的 bilibili 口径）。
// - 反向转换器：无 tucao 来源 → 默认内嵌 hex(DanmakuRecord)（dan_any 属性，重导入无损还原）；
//   Lossy 策略 / 有损升级产物 → 写 "lossy"，重导入抛 LossyReimportRejected。
// - 文档级 <dan_any .../> 为产物客户端信息（站点只查 <d>，未知元素/属性透明）。

///|
pub const TUCAO_XML_TRANSFORMER_ID : String = "dan_any.transformer.tucao-xml"

///|
#derive(Eq, Debug)
pub struct TucaoXmlTransformer {
  /// 无 tucao 来源记录的语义转换模式
  embed : @sem.TucaoEmbedMode
}

///|
pub fn TucaoXmlTransformer::new() -> Self {
  { embed: @sem.TucaoEmbedMode::Embed, }
}

///|
pub fn TucaoXmlTransformer::with_options(embed : @sem.TucaoEmbedMode) -> Self {
  { embed, }
}

///|
pub impl @adapter_api.DanmakuTransformer for TucaoXmlTransformer with fn info(
  self,
) -> @adapter_api.AdapterInfo {
  ignore(self)
  {
    id: TUCAO_XML_TRANSFORMER_ID,
    version: XML_ADAPTER_VERSION,
    platform: "tucao",
    carrier: "xml",
    format_version: None, source: None,
  }
}

///|
/// 待写出的 <d> 行
priv struct ExportRow {
  p : String
  dan_any : String?
  content : String
}

///|
fn content_text(body : @v3.DanmakuContent_Body) -> String {
  match body {
    @v3.DanmakuContent_Body::Text(s) => s
    @v3.DanmakuContent_Body::Native(b) => {
      let s : String = @utf8.decode(b) catch { _ => "" }
      s
    }
    _ => ""
  }
}

///|
fn has_extension(o : @v3.OriginRecord, payload_type : String) -> Bool {
  o.extensions.iter().any(e => e.payload_type == payload_type)
}

///|
/// 读取逐条原始 p（tucao.raw.p）
fn raw_p_of(o : @v3.OriginRecord) -> String? {
  let m = @json_ext.read_ext_object(o, @sem.TUCAO_EXT_RAW)
  @json_ext.jstr(m, "p")
}

///|
/// 原始 p 里的 mode（仅 0–7 接受；其余视为无效）
fn raw_mode_of(o : @v3.OriginRecord) -> Int32? {
  match raw_p_of(o) {
    Some(p) => {
      let (pp, _) = split_tucao_p(p)
      match @json_ext.parse_int64_str(pp.mode_s) {
        Some(v) if v >= 0L && v <= 7L => Some(v.to_int())
        _ => None
      }
    }
    None => None
  }
}

///|
/// XML 文本转义（& < >；其余原样）
fn escape_text(s : String) -> String {
  let out = StringBuilder()
  for ch in s {
    match ch {
      '&' => out.write_string("&amp;")
      '<' => out.write_string("&lt;")
      '>' => out.write_string("&gt;")
      _ => out.write_char(ch)
    }
  }
  out.to_string()
}

///|
/// XML 属性值转义（在文本转义基础上补单/双引号）
fn escape_attr(s : String) -> String {
  let out = StringBuilder()
  for ch in s {
    match ch {
      '&' => out.write_string("&amp;")
      '<' => out.write_string("&lt;")
      '>' => out.write_string("&gt;")
      '\'' => out.write_string("&apos;")
      '"' => out.write_string("&quot;")
      _ => out.write_char(ch)
    }
  }
  out.to_string()
}

///|
/// 产物客户端信息元素（属性顺序 = ClientInfo.fields()）
fn client_tag_xml(info : @sem.ClientInfo) -> String {
  let mut s = "<dan_any"
  for pair in info.fields() {
    s = s + " " + pair.0 + "=\"" + escape_attr(pair.1) + "\""
  }
  s + "/>"
}

///|
/// p[2] 与记录字号是否一致（记录未设置字号时视为一致）
fn raw_size_ok(pp : TucaoXmlP, size : UInt32?) -> Bool {
  match size {
    None => true
    Some(v) =>
      match @json_ext.parse_int64_str(pp.size_s) {
        Some(raw) => raw == v.to_int64()
        None => false
      }
  }
}

///|
/// p[3] 与记录颜色是否一致（记录未设置颜色时视为一致）
fn raw_color_ok(pp : TucaoXmlP, color : UInt32?) -> Bool {
  match color {
    None => true
    Some(argb) =>
      match @sem.parse_rgb_decimal(pp.color_s) {
        Some(rgb) => argb == @sem.rgb_to_argb(rgb)
        None => false
      }
  }
}

///|
/// p[0] 与记录出现时间是否一致（记录未设置时间时视为一致）
fn raw_time_ok(pp : TucaoXmlP, time : @v3.DanmakuTime?) -> Bool {
  match time {
    None => true
    Some(t) =>
      match @sem.parse_decimal_seconds_ms(pp.time_s) {
        Some(ms) => t.position_ms == ms
        None => false
      }
  }
}

///|
/// p[4] 与记录发送时间是否一致（记录未设置发送时间时视为一致）
fn raw_addtime_ok(pp : TucaoXmlP, send : @protobuf.Timestamp?) -> Bool {
  match send {
    None => true
    Some(ts) =>
      match @json_ext.parse_int64_str(pp.addtime_s) {
        Some(sec) => ts.seconds == sec && ts.nanos == 0
        None => false
      }
  }
}

///|
/// 原始 p 是否仍与记录的标准语义一致（仅一致时才逐字节回放）。
/// 任一标准字段被下游改过 → 重新生成 p，避免导出忽略编辑。
/// 额外段（>5）无法重新生成，存在即优先保留原串。
fn raw_replay_ok(o : @v3.OriginRecord, d : @v3.Danmaku) -> Bool {
  let p = match raw_p_of(o) {
    Some(p) => p
    None => return false
  }
  let (pp, extra) = split_tucao_p(p)
  if extra.length() > 0 {
    return true
  }
  let placement = match d.appearance {
    Some(a) => a.placement
    None => @v3.PLACEMENT_UNSPECIFIED
  }
  // mode → placement 必须一致
  let expected_placement = match @json_ext.parse_int64_str(pp.mode_s) {
    Some(v) =>
      if v >= 0L && v <= 7L {
        @sem.mode_to_placement(v.to_int())
      } else {
        @v3.Placement::PLACEMENT_SCROLL_RTL
      }
    None => @v3.Placement::PLACEMENT_SCROLL_RTL
  }
  if placement != expected_placement {
    return false
  }
  let (size, color) = match d.appearance {
    Some(a) =>
      match a.font {
        Some(f) => (f.size_px, f.color_argb)
        None => (None, None)
      }
    None => (None, None)
  }
  raw_time_ok(pp, d.time) &&
  raw_size_ok(pp, size) &&
  raw_color_ok(pp, color) &&
  raw_addtime_ok(pp, d.send_time)
}

///|
/// 原生 tucao 来源（同一格式；不含内嵌还原标记）
fn is_native_tucao(o : @v3.OriginRecord) -> Bool {
  o.platform == @sem.TUCAO_PLATFORM &&
  o.format == XML_FORMAT &&
  !has_extension(o, @sem.TUCAO_EXT_RESTORED)
}

///|
///|
/// 分片导出会话：状态由闭包捕获（游标 + 原始循环的局部变量），每片最多处理 budget 条记录。
pub struct TucaoXmlExportSession {
  step_fn : (Int) -> @adapter_api.ExportStep raise
}

///|
pub fn TucaoXmlExportSession::new(t : TucaoXmlTransformer, batch : @v3.DanmakuBundle) -> TucaoXmlExportSession raise {
  TucaoXmlExportSession::new_with_state(t, batch)
}

///|
pub fn TucaoXmlExportSession::new_with_state(t : TucaoXmlTransformer, batch : @v3.DanmakuBundle) -> TucaoXmlExportSession raise {

  // record → origin 索引（取第一条链接）
  let origin_by_record : Map[String, @v3.OriginRecord] = Map([])
  for link in batch.origin_links {
    for att in link.origins {
      for o in batch.origins {
        if o.id == att.origin_id {
          match origin_by_record.get(link.record_id) {
            Some(_) => ()
            None => origin_by_record[link.record_id] = o
          }
        }
      }
    }
  }
  let rows : Array[ExportRow] = []
  let mut media_id = ""
  let total = batch.records.length()
  let mut cursor = 0
  let finish = fn() -> Bytes raise {

  // ---- 写出（手工拼装：与站点响应的字节布局一致）----
  let mut out = "<?xml version=\"1.0\" encoding=\"utf-8\"?><i>"
  if t.embed != @sem.TucaoEmbedMode::Pure {
    let info = @sem.client_info(
      TUCAO_XML_TRANSFORMER_ID,
      XML_ADAPTER_VERSION,
      media_id,
    )
    out = out + client_tag_xml(info)
  }
  if rows.length() > 0 {
    let lines : Array[String] = []
    for row in rows {
      let mut line = "<d p='" + escape_attr(row.p) + "'"
      match row.dan_any {
        Some(v) => line = line + " dan_any='" + escape_attr(v) + "'"
        None => ()
      }
      line = line + ">" + escape_text(row.content) + "</d>"
      lines.push(line)
    }
    out = out + "\n" + lines.join("\n") + "\n"
  }
  out = out + "</i>"
  @utf8.encode(out)
  }
  let step_fn = fn(budget : Int) -> @adapter_api.ExportStep raise {
    let limit = if budget <= 0 {
      total
    } else if cursor + budget > total {
      total
    } else {
      cursor + budget
    }
    while cursor < limit {
      let r = batch.records[cursor]
      cursor = cursor + 1

    @progress.report_advance()
    let d = match r.data {
      Some(d) => d
      None => continue
    }
    let origin = origin_by_record.get(r.id)
    match origin {
      Some(o) =>
        if media_id == "" {
          match o.source_media {
            Some(m) => media_id = m.media_id
            None => ()
          }
        }
      None => ()
    }
    let placement = match d.appearance {
      Some(a) => a.placement
      None => @v3.PLACEMENT_UNSPECIFIED
    }
    let is_native = match origin {
      Some(o) => is_native_tucao(o)
      None => false
    }
    // ---- 原生回放 ----
    let native_p : String? = if is_native {
      match origin {
        Some(o) => if raw_replay_ok(o, d) { raw_p_of(o) } else { None }
        None => None
      }
    } else {
      None
    }
    match native_p {
      Some(p) => {
        let dan_any_value : String? = match origin {
          Some(o) if @sem.is_upgrade_lossy(o) => Some(@sem.TUCAO_LOSSY_FLAG)
          _ => None
        }
        rows.push({
          p,
          dan_any: dan_any_value,
          content: content_text(
            match d.content {
              Some(c) => c.body
              None => @v3.DanmakuContent_Body::NotSet
            },
          ),
        })
        continue
      }
      None => ()
    }
    // ---- 语义生成 ----
    let (size_px, color_argb) = match d.appearance {
      Some(a) =>
        match a.font {
          Some(f) => (f.size_px, f.color_argb)
          None => (None, None)
        }
      None => (None, None)
    }
    let position = match d.time {
      Some(t) => t.position_ms
      None => 0U
    }
    let addtime = match d.send_time {
      Some(ts) => ts.seconds.to_string()
      None => "0"
    }
    // 来源是 tucao（含内嵌还原）且原始 mode 与当前 placement 一致 → 回放原值
    let mode : Int32 = match origin {
      Some(o) =>
        match raw_mode_of(o) {
          Some(m) =>
            if @sem.mode_to_placement(m) == placement {
              m
            } else {
              @sem.placement_to_mode(placement)
            }
          None => @sem.placement_to_mode(placement)
        }
      None => @sem.placement_to_mode(placement)
    }
    let p = [
      @sem.format_ms_seconds(position),
      mode.to_string(),
      match size_px {
        Some(v) => v.to_string()
        None => @sem.TUCAO_DEFAULT_SIZE.to_string()
      },
      match color_argb {
        Some(v) => @sem.argb_to_rgb(v).to_string()
        None => @sem.TUCAO_DEFAULT_COLOR.to_string()
      },
      addtime,
    ].join(",")
    // 原生 tucao 来源（即使个别字段被改过）仍是原生行，不内嵌；
    // 只有跨格式记录才需要 dan_any 载体
    let dan_any_value : String? = if t.embed == @sem.TucaoEmbedMode::Pure {
      None
    } else if is_native {
      match origin {
        Some(o) if @sem.is_upgrade_lossy(o) => Some(@sem.TUCAO_LOSSY_FLAG)
        _ => None
      }
    } else {
      match t.embed {
        @sem.TucaoEmbedMode::Embed => Some(@sem.encode_dan_any(r))
        @sem.TucaoEmbedMode::Lossy => Some(@sem.TUCAO_LOSSY_FLAG)
        @sem.TucaoEmbedMode::Pure => None
      }
    }
    rows.push({
      p,
      dan_any: dan_any_value,
      content: content_text(
        match d.content {
          Some(c) => c.body
          None => @v3.DanmakuContent_Body::NotSet
        },
      ),
    })
    }
    if cursor < total {
      return @adapter_api.ExportStep::Running(cursor, total)
    }
    @adapter_api.ExportStep::Done(finish())
  }
  { step_fn, }
}

///|
pub fn TucaoXmlExportSession::step(
  self : TucaoXmlExportSession,
  budget : Int,
) -> @adapter_api.ExportStep raise {
  (self.step_fn)(budget)
}

pub impl @adapter_api.DanmakuTransformer for TucaoXmlTransformer with fn export_bytes(
  self,
  batch : @v3.DanmakuBundle,
) -> Bytes raise {
  let session = TucaoXmlExportSession::new(self, batch)
  match session.step(0) {
    @adapter_api.ExportStep::Done(bytes) => bytes
    @adapter_api.ExportStep::Running(_, _) => Bytes::make(0, b'\x00')
  }}

///|
pub fn TucaoXmlExportSession::new_with_config(
  t : TucaoXmlTransformer,
  batch : @v3.DanmakuBundle,
  config : Bytes,
) -> TucaoXmlExportSession raise {
  let policy = @adapter_api.decode_embed_policy_export_option(
    @adapter_api.DanmakuTransformer::info(t).id,
    config,
  )
  let effective = match policy {
    Some(@adapter_api.ExportEmbedPolicy::Lossy) =>
      TucaoXmlTransformer::with_options(@sem.TucaoEmbedMode::Lossy)
    Some(@adapter_api.ExportEmbedPolicy::Embed) =>
      TucaoXmlTransformer::with_options(@sem.TucaoEmbedMode::Embed)
    Some(@adapter_api.ExportEmbedPolicy::Pure) =>
      TucaoXmlTransformer::with_options(@sem.TucaoEmbedMode::Pure)
    None => t
  }
  TucaoXmlExportSession::new(effective, batch)
}

///|
pub impl @adapter_api.DanmakuTransformer for TucaoXmlTransformer with fn export_bytes_with_config(
  self,
  batch : @v3.DanmakuBundle,
  config : Bytes,
) -> Bytes raise {
  let session = TucaoXmlExportSession::new_with_config(self, batch, config)
  match session.step(0) {
    @adapter_api.ExportStep::Done(bytes) => bytes
    @adapter_api.ExportStep::Running(_, _) => Bytes::make(0, b'\x00')
  }
}
