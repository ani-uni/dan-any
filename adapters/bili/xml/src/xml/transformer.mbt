// bili XML 导出 Transformer（v2 BiliXmlTransformer/BiliCommonBuilder 字段序对齐）。
//
// 输出（v2 字段序）：
//   <?xml version="1.0" encoding="UTF-8"?><i><chatserver>chat.bilibili.com</chatserver>
//   <chatid>{首个记录 source_media.media_id|0}</chatid><mission>0</mission>
//   <maxlimit>{导出条数}</maxlimit><state>0</state><real_name>0</real_name>
//   <source>k-v</source><d p="秒出现时间(5位小数),mode,字号,颜色,ctime秒,pool,发送者,dmid,weight">正文</d>...</i>
//
// 规则：
// - mode：优先 origin_mode 扩展原始值；Native 内容无扩展时回退 1（v2 BiliCommonModeRec 行为）。
// - pool：优先 origin_mode 扩展原始值；否则 tags 反推。
// - command 弹幕（携带 bili.command 扩展）不可表达 → 默认跳过（skip_command，v2 对齐）。
// - 发送者：Author.id 原样（v3 身份不含 @domain 后缀）。
// - weight：取首个匹配 WeightSignal；缺失写 0。
// - send_time 缺失写 0（不伪造当前时刻，与 v2 行为差异记录在案）。
// - 产物客户端信息：doc 级 `<dan_any client=".." impl=".." version=".."
//   transformer=".." transformer_version=".." data="chatid" />` 自闭合元素，
//   字段定义见 core/dan-any-core/src/dan_any/client.mbt（唯一归属处）。
// - v1/v2 升级产物（danuni tip 检测）+ 运行时检出有损 → 显式有损标记，不直转。
// - 反向转换器（2026-11-28 定案）：带 bili 来源元数据的记录直接还原（无内嵌）；
//   无来源记录走语义转换——Embed 模式内嵌标准 DanmakuRecord（dan_any="HEX"，重导入
//   经 content_digest 校验无损还原）；Lossy 模式有损转换（dan_any="lossy"，重导入被
//   LossyReimportRejected 拒绝）。

///|
pub const BILI_XML_TRANSFORMER_ID : String = "dan_any.transformer.bili-xml"

///|
fn is_bili_seg_origin(metas : Array[@v3.OriginMeta], o : @v3.OriginRecord) -> Bool {
  @json_ext.origin_platform(metas, o) == @sem.BILI_PLATFORM &&
  (@json_ext.origin_format(metas, o) == "bili.xml" || @json_ext.origin_format(metas, o) == "bili.pb")
}

///|
#derive(Eq, Debug)
pub struct BiliXmlTransformer {
  /// 跳过 command 弹幕（默认 true，v2 skipBiliCommand 对齐）
  skip_command : Bool
  /// 无 bili 来源记录的语义转换模式（默认 Embed=内嵌标准弹幕无损还原；
  /// Lossy=有损转换，产物带 dan_any="lossy" 标记，重导入被拒绝）
  embed : @adapter_api.ExportEmbedPolicy
  /// 8 字段旧版兼容：p 只写 8 段（省略 weight）
  legacy_p8 : Bool
}

///|
pub fn BiliXmlTransformer::new() -> Self {
  {
    skip_command: true,
    embed: @adapter_api.ExportEmbedPolicy::Embed,
    legacy_p8: false,
  }
}

///|
pub fn BiliXmlTransformer::with_options(
  skip_command : Bool,
  embed : @adapter_api.ExportEmbedPolicy,
) -> Self {
  { skip_command, embed, legacy_p8: false, }
}

///|
pub impl @adapter_api.DanmakuTransformer for BiliXmlTransformer with fn info(
  self,
) -> @adapter_api.AdapterInfo {
  ignore(self)
  {
    id: BILI_XML_TRANSFORMER_ID,
    version: XML_ADAPTER_VERSION,
    platform: "bili", carrier: "xml", format_version: None, source: None,
  }
}

///|
/// 待写出的 <d> 行（先收集后写：Writer 需要先写头部再写正文）
priv struct ExportRow {
  p : String
  dan_any : String?
  content : String
}

///|
/// 毫秒 → "S.SSSSS"（5 位小数零填充；XML 原生 5 位小数格式）
fn format_progress_seconds(ms : UInt32) -> String {
  let sec = ms / 1000U
  let rem = ms % 1000U
  let mut frac = (rem * 100U).to_string()
  while frac.length() < 5 {
    frac = "0" + frac
  }
  "\{sec}.\{frac}"
}

///|
/// 是否携带指定扩展
fn has_extension(o : @v3.OriginRecord, payload_type : String) -> Bool {
  o.extensions.iter().any(e => e.payload_type == payload_type)
}

///|
/// 读取 origin_mode 扩展 {"mode":M,"pool":P}
fn read_origin_mode(o : @v3.OriginRecord) -> (Int32?, Int32?) {
  let mut mode : Int32? = None
  let mut pool : Int32? = None
  for e in o.extensions {
    if e.payload_type == "bili.origin_mode" {
      let r : Result[Unit, Error] = try {
        match @json.parse(@utf8.decode(e.data.clamped_view())) {
          @json.Json::Object(m) => {
            match m.get("mode") {
              Some(@json.Json::Number(n, ..)) => mode = Some(n.to_int())
              _ => ()
            }
            match m.get("pool") {
              Some(@json.Json::Number(n, ..)) => pool = Some(n.to_int())
              _ => ()
            }
          }
          _ => ()
        }
        Ok(())
      } catch {
        _ => Ok(())
      }
      let _ = r
    }
  }
  (mode, pool)
}

///|
///|
/// 分片导出会话：状态由闭包捕获（游标 + 原始循环的局部变量），每片最多处理 budget 条记录。
pub struct BiliXmlExportSession {
  step_fn : (Int) -> @adapter_api.ExportStep raise
}

///|
pub fn BiliXmlExportSession::new(t : BiliXmlTransformer, batch : @v3.DanmakuBundle) -> BiliXmlExportSession raise {
  BiliXmlExportSession::new_with_state(t, batch)
}

///|
pub fn BiliXmlExportSession::new_with_state(t : BiliXmlTransformer, batch : @v3.DanmakuBundle) -> BiliXmlExportSession raise {

  // record → origin / weight 索引
  let origin_by_record = @dan_any.select_primary_origins_by(
    batch,
    o => is_bili_seg_origin(batch.origin_metas, o),
  )
  let weight_by_record : Map[String, String] = Map([])
  for s in batch.weight_signals {
    match weight_by_record.get(s.target_record_id) {
      Some(_) => ()
      None => weight_by_record[s.target_record_id] = (s.value * 100.0).to_uint().to_string()
    }
  }
  let mut chatid = "0"
  let rows : Array[ExportRow] = []
  let mut count = 0
  let total = batch.records.length()
  let mut cursor = 0
  let finish = fn() -> Bytes raise {

  // ---- 写出（@x.Writer 负责转义与结构校验）----
  let safe_chatid = @xmlcore.sanitize_xml_text(chatid)
  let body = try {
    let writer = @x.Writer::new()
    writer.start_element("i", [])
    writer.start_element("chatserver", [])
    writer.text("chat.bilibili.com")
    writer.end_element("chatserver")
    writer.start_element("chatid", [])
    writer.text(safe_chatid)
    writer.end_element("chatid")
    writer.start_element("mission", [])
    writer.text("0")
    writer.end_element("mission")
    writer.start_element("maxlimit", [])
    writer.text(count.to_string())
    writer.end_element("maxlimit")
    writer.start_element("state", [])
    writer.text("0")
    writer.end_element("state")
    writer.start_element("real_name", [])
    writer.text("0")
    writer.end_element("real_name")
    writer.start_element("source", [])
    writer.text("k-v")
    writer.end_element("source")
    if t.embed != @adapter_api.ExportEmbedPolicy::Pure && !t.legacy_p8 {
      // 产物客户端信息（core dan_any.ClientInfo 唯一口径；data=chatid）
      let info = @sem.client_info(
        BILI_XML_TRANSFORMER_ID,
        XML_ADAPTER_VERSION,
        safe_chatid,
      )
      writer.empty_element(
        "dan_any",
        info.fields().map(fn(pair) {
          (pair.0, @xmlcore.sanitize_xml_text(pair.1))
        }),
      )
    }
    for row in rows {
      let d_attrs : Array[(String, String)] = [
        ("p", @xmlcore.sanitize_xml_text(row.p)),
      ]
      match row.dan_any {
        Some(v) => d_attrs.push(("dan_any", @xmlcore.sanitize_xml_text(v)))
        None => ()
      }
      writer.start_element("d", d_attrs)
      writer.text(@xmlcore.sanitize_xml_text(row.content))
      writer.end_element("d")
    }
    writer.end_element("i")
    writer.to_string()
  } catch {
    @x.WriterError::InvalidName(m) =>
      raise @adapter_api.AdapterError::UnsupportedFeature(m)
    @x.WriterError::InvalidContent(m) =>
      raise @adapter_api.AdapterError::UnsupportedFeature(m)
    @x.WriterError::InvalidStructure(m) =>
      raise @adapter_api.AdapterError::UnsupportedFeature(m)
    @x.WriterError::InvalidDeclaration(m) =>
      raise @adapter_api.AdapterError::UnsupportedFeature(m)
  }
  let xml = "<?xml version=\"1.0\" encoding=\"UTF-8\"?>" + body
  @utf8.encode(xml)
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
        if has_extension(o, "bili.command") {
          if t.skip_command {
            continue
          }
        }
      None => ()
    }
    if count == 0 {
      match origin {
        Some(o) =>
          match @json_ext.origin_source_media(batch.origin_metas, o) {
            Some(m) => chatid = m.media_id
            None => ()
          }
        None => ()
      }
    }
    // ---- 字段还原 ----
    let placement = match d.appearance {
      Some(a) => a.placement
      None => @v3.PLACEMENT_UNSPECIFIED
    }
    let is_native = match d.content {
      Some(c) =>
        match c.body {
          @v3.DanmakuContent_Body::Native(_) => true
          _ => false
        }
      None => false
    }
    let (orig_mode, orig_pool) = match origin {
      Some(o) => read_origin_mode(o)
      None => (None, None)
    }
    let mode = match orig_mode {
      Some(m) =>
        // 原始 mode 与当前语义一致性检查：Native 必须是 7/8/9
        if is_native && m >= 7 && m <= 9 {
          m
        } else if !is_native && m >= 1 && m <= 6 {
          m
        } else if is_native {
          1 // v2 BiliCommonModeRec：Ext 无 extra 回退 1
        } else {
          @sem.placement_to_mode(placement)
        }
      None => @sem.placement_to_mode(placement)
    }
    let tags = match d.classification {
      Some(c) => c.tags
      None => []
    }
    let is_downgraded = tags.contains(@v3.Tag::TAG_DOWNGRADED)
    let pool = match orig_pool {
      Some(p) => if is_downgraded && p == 2 { @sem.tags_to_pool(tags) } else { p }
      None => @sem.tags_to_pool(tags)
    }
    let (size_px, color_argb) = match d.appearance {
      Some(a) =>
        match a.font {
          Some(f) => (f.size_px, f.color_argb)
          None => (None, None)
        }
      None => (None, None)
    }
    let progress_ms = match d.time {
      Some(t) => t.position_ms
      None => 0U
    }
    let ctime_s = match d.send_time {
      Some(ts) => ts.seconds.to_string()
      None => "0"
    }
    let sender = match d.author {
      Some(a) =>
        match a.id {
          Some(id) => id.id
          None => ""
        }
      None => ""
    }
    let content = match d.content {
      Some(c) =>
        match c.body {
          @v3.DanmakuContent_Body::Text(text) => text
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
          @v3.DanmakuContent_Body::Native(data) =>
            @utf8.decode(data.clamped_view())
          _ => ""
        }
      None => ""
    }
    let weight = match weight_by_record.get(r.id) {
      Some(w) => w
      None => "0"
    }
    let kind = @dan_any.classify_origin_opt_with(
      origin,
      o => is_bili_seg_origin(batch.origin_metas, o),
    )
    let export_dmid : String = if kind is @dan_any.OriginKind::Native {
      match origin {
        Some(o) =>
          match o.source_danmaku {
            Some(sd) if sd.id != "" && sd.id != "0" => sd.id
            _ => "0"
          }
        None => "0"
      }
    } else {
      "0"
    }
    let p_parts : Array[String] = [
      format_progress_seconds(progress_ms),
      mode.to_string(),
      match size_px {
        Some(v) => v.to_string()
        None => XML_DEF_FONTSIZE.to_string()
      },
      match color_argb {
        Some(v) => @sem.argb_to_rgb(v).to_string()
        None => XML_DEF_COLOR.to_string()
      },
      ctime_s,
      pool.to_string(),
      sender,
      export_dmid,
    ]
    if !t.legacy_p8 {
      p_parts.push(weight)
    }
    let p = p_parts.join(",")
    let dan_any_value : String? = match
      @dan_any.resolve_carrier_action(origin, kind, t.embed, metas=batch.origin_metas) {
      @dan_any.CarrierAction::Omit => None
      @dan_any.CarrierAction::Lossy => Some("lossy")
      @dan_any.CarrierAction::Embed => Some(@sem.encode_dan_any(r))
    }
    rows.push({ p, dan_any: dan_any_value, content, })
    count += 1
    }
    if cursor < total {
      return @adapter_api.ExportStep::Running(cursor, total)
    }
    @adapter_api.ExportStep::Done(finish())
  }
  { step_fn, }
}

///|
pub fn BiliXmlExportSession::step(
  self : BiliXmlExportSession,
  budget : Int,
) -> @adapter_api.ExportStep raise {
  (self.step_fn)(budget)
}

pub impl @adapter_api.DanmakuTransformer for BiliXmlTransformer with fn export_bytes(
  self,
  batch : @v3.DanmakuBundle,
) -> Bytes raise {
  let session = BiliXmlExportSession::new(self, batch)
  match session.step(0) {
    @adapter_api.ExportStep::Done(bytes) => bytes
    @adapter_api.ExportStep::Running(_, _) => Bytes::make(0, b'\x00')
  }
}

///|
pub fn BiliXmlExportSession::new_with_config(
  t : BiliXmlTransformer,
  batch : @v3.DanmakuBundle,
  config : Bytes,
) -> BiliXmlExportSession raise {
  let (policy, skip_cmd, legacy) = @adapter_api.decode_bili_xml_export_options(
    BILI_XML_TRANSFORMER_ID,
    config,
  )
  let embed = match policy {
    Some(p) => p
    None => t.embed
  }
  let skip_command = match skip_cmd {
    Some(v) => v
    None => t.skip_command
  }
  let legacy_p8 = match legacy {
    Some(v) => v
    None => t.legacy_p8
  }
  BiliXmlExportSession::new(
    { skip_command, embed, legacy_p8 },
    batch,
  )
}

///|
pub impl @adapter_api.DanmakuTransformer for BiliXmlTransformer with fn export_bytes_with_config(
  self,
  batch : @v3.DanmakuBundle,
  config : Bytes,
) -> Bytes raise {
  let session = BiliXmlExportSession::new_with_config(self, batch, config)
  match session.step(0) {
    @adapter_api.ExportStep::Done(bytes) => bytes
    @adapter_api.ExportStep::Running(_, _) => Bytes::make(0, b'\x00')
  }
}
