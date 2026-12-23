// iQiyi（爱奇艺）弹幕 XML 导出 Transformer。
//
// v2 无 iqiyi 导出实现（`git show main:src/adapters/iqiyi.ts` 只有 Adapter + Metadata），
// 故本 transformer 的字段序**以官方 APK Danmu.proto 的 BulletInfo 声明顺序为准**
// （与线上 `.z` XML 的元素顺序一致，实测样本逐元素核对）。
//
// 输出结构（对齐官方）：
//   <?xml version="1.0" encoding="UTF-8"?><danmu>
//     <code>A00000</code>
//     <dan_any client=".." impl=".." version=".." transformer=".." transformer_version=".." data=".." />
//     <data><entry><int>0</int><list>
//       <bulletInfo>…</bulletInfo>…
//     </list></entry></data>
//     <sum>N</sum><validSum>N</validSum><duration>0</duration>
//     <ts>…</ts><makeVersion>106</makeVersion>
//   </danmu>
//
// 规则：
// - contentId → 直接采用记录的 source_danmaku.id；缺失时由 send_time + 序号构造 19 位
//   雪花式 ID（前 13 位毫秒 + 9 位序列），保证可反向推导时间。
// - showTime ← position_ms 最近整秒；contentType ← iqiyi.position 扩展优先，
//   否则由 Placement 反推（0/100/200）。
// - font/opacity 无标准语义 → 从 iqiyi.extra 扩展原值还原，缺省写官方保守值
//   （font="14"、opacity="5" 是本格式最常见的取值，实测最大众组合）。
// - addTime 由 send_time 写回（毫秒）；send_time 缺失时由 contentId 前 13 位推导。
// - specialEffectType 存在（1/2/3）→ 记录应为 Native；导出仍写原文。
// - 反向转换器（§22/§23/§27）：带 iqiyi 来源 → 直接还原（升级产物+运行时有损→强制
//   lossy）；无来源 → Embed 内嵌 hex(DanmakuRecord) 于 <danAny> / Lossy 写 "lossy"。
//   载体选择：<bulletInfo> 内的 <danAny> 子元素——官方解析器按元素名取值，
//   未知元素被忽略（与 dplayer 的第 6 段、artplayer 的 dan_any 字段同构）。

///|
pub const IQIYI_XML_TRANSFORMER_ID : String = "dan_any.transformer.iqiyi-xml"

///|
fn is_iqiyi_origin(metas : Array[@v3.OriginMeta], o : @v3.OriginRecord) -> Bool {
  @json_ext.origin_platform(metas, o) == @sem.IQIYI_PLATFORM &&
  (@json_ext.origin_format(metas, o) == "iqiyi.xml" || @json_ext.origin_format(metas, o) == "iqiyi.pb")
}

///|
#derive(Eq, Debug)
pub struct IqiyiXmlTransformer {
  /// 无 iqiyi 来源记录的语义转换模式
  embed : @adapter_api.ExportEmbedPolicy
}

///|
pub fn IqiyiXmlTransformer::new() -> Self {
  { embed: @adapter_api.ExportEmbedPolicy::Embed }
}

///|
pub fn IqiyiXmlTransformer::with_options(
  embed : @adapter_api.ExportEmbedPolicy,
) -> Self {
  { embed, }
}

///|
pub impl @adapter_api.DanmakuTransformer for IqiyiXmlTransformer with fn info(
  self,
) -> @adapter_api.AdapterInfo {
  ignore(self)
  {
    id: IQIYI_XML_TRANSFORMER_ID,
    version: IQIYI_XML_ADAPTER_VERSION,
    platform: "iqiyi", carrier: "xml", format_version: None, source: None,
  }
}

///|
/// 是否携带指定扩展

///|
/// 读扩展 JSON 对象
fn read_ext_obj(
  o : @v3.OriginRecord,
  payload_type : String,
) -> Map[String, @json.Json]? {
  for e in o.extensions {
    if e.payload_type == payload_type {
      let r : Result[Map[String, @json.Json]?, Error] = Ok(
        match @json.parse(@utf8.decode(e.data.clamped_view())) {
          @json.Json::Object(m) => Some(m)
          _ => None
        },
      ) catch {
        _ => Ok(None)
      }
      match r {
        Ok(v) => return v
        Err(_) => return None
      }
    }
  }
  None
}

///|
/// 从 JSON 对象取字符串值
fn jstr(m : Map[String, @json.Json], key : String) -> String? {
  match m.get(key) {
    Some(@json.Json::String(s)) => Some(s)
    _ => None
  }
}

///|
/// iqiyi.extra（记录级原始字段）中的字段值
fn extra_field(o : @v3.OriginRecord, key : String) -> String? {
  match read_ext_obj(o, @sem.IQIYI_EXT_RAW) {
    Some(m) => jstr(m, key)
    None => None
  }
}

///|
///|
/// 分片导出会话：状态由闭包捕获（游标 + 原始循环的局部变量），每片最多处理 budget 条记录。
pub struct IqiyiXmlExportSession {
  step_fn : (Int) -> @adapter_api.ExportStep raise
}

///|
pub fn IqiyiXmlExportSession::new(t : IqiyiXmlTransformer, batch : @v3.DanmakuBundle) -> IqiyiXmlExportSession raise {
  IqiyiXmlExportSession::new_with_state(t, batch)
}

///|
pub fn IqiyiXmlExportSession::new_with_state(t : IqiyiXmlTransformer, batch : @v3.DanmakuBundle) -> IqiyiXmlExportSession raise {

  let origin_by_record = @dan_any.select_primary_origins_by(
    batch,
    o => is_iqiyi_origin(batch.origin_metas, o),
  )
  let mut media_id = "0"
  let mut found_media = false
  let rows : Array[BulletRow] = []
  let mut count = 0
  let mut seq = 0
  let total = batch.records.length()
  let mut cursor = 0
  let finish = fn() -> Bytes raise {

  // 文档级头部
  let mut head_extra_code = "A00000"
  let mut head_sum = count.to_string()
  let mut head_valid = count.to_string()
  let mut head_duration = "0"
  let mut head_ts = ""
  let mut head_make_version = "106"
  // 优先采用来源文档元数据（round-trip 保真）
  for r in batch.records {
    match origin_by_record.get(r.id) {
      Some(o) => {
        match @json_ext.find_origin_ext(batch.origin_metas, o, @sem.IQIYI_EXT_DOC) {
          Some(_) => {
            let m = @json_ext.read_origin_ext_object(batch.origin_metas, o, @sem.IQIYI_EXT_DOC)
            match jstr(m, "code") {
              Some(v) if v != "" => head_extra_code = v
              _ => ()
            }
            match jstr(m, "sum") {
              Some(v) if v != "" => head_sum = v
              _ => ()
            }
            match jstr(m, "valid_sum") {
              Some(v) if v != "" => head_valid = v
              _ => ()
            }
            match jstr(m, "duration") {
              Some(v) if v != "" => head_duration = v
              _ => ()
            }
            match jstr(m, "ts") {
              Some(v) => head_ts = v
              None => ()
            }
            match jstr(m, "make_version") {
              Some(v) if v != "" => head_make_version = v
              _ => ()
            }
          }
          None => ()
        }
        break
      }
      None => ()
    }
  }
  // ---- 写出（@x.Writer 负责转义与结构校验）----
  let safe_media_id = @xmlcore.sanitize_xml_text(media_id)
  let body = try {
    let writer = @x.Writer::new()
    writer.start_element("danmu", [])
    el(writer, "code", head_extra_code)
    if t.embed != @adapter_api.ExportEmbedPolicy::Pure {
      // 产物客户端信息（core dan_any.ClientInfo 唯一口径；data=media_id）
      let info = @sem.client_info(
        IQIYI_XML_TRANSFORMER_ID,
        IQIYI_XML_ADAPTER_VERSION,
        safe_media_id,
      )
      writer.empty_element(
        "dan_any",
        info.fields().map(fn(pair) {
          (pair.0, @xmlcore.sanitize_xml_text(pair.1))
        }),
      )
    }
    writer.start_element("data", [])
    writer.start_element("entry", [])
    el(writer, "int", "0")
    writer.start_element("list", [])
    for row in rows {
      build_bullet(
        writer,
        row.content_id,
        row.content,
        row.raw,
        row.user,
        row.min_version,
        row.show_time,
        row.font,
        row.color,
        row.opacity,
        row.position,
        row.content_type,
        row.uid,
        row.add_time,
        row.dan_any,
      )
    }
    writer.end_element("list")
    writer.end_element("entry")
    writer.end_element("data")
    el(writer, "sum", head_sum)
    el(writer, "validSum", head_valid)
    el(writer, "duration", head_duration)
    el(writer, "ts", head_ts)
    el(writer, "makeVersion", head_make_version)
    writer.end_element("danmu")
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
    e => raise e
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
    if !found_media {
      match origin {
        Some(o) =>
          match @json_ext.origin_source_media(batch.origin_metas, o) {
            Some(m) => {
              media_id = m.media_id
              found_media = true
            }
            None => ()
          }
        None => ()
      }
    }
    // ---- 内容 ----
    let content = match d.content {
      Some(c) =>
        match c.body {
          @v3.DanmakuContent_Body::Text(t) => t
          @v3.DanmakuContent_Body::Native(b) => @utf8.decode(b.clamped_view())
          _ => ""
        }
      None => ""
    }
    // ---- 时间 ----
    let position_ms = match d.time {
      Some(t) => t.position_ms
      None => 0U
    }
    let show_time = @sem.ms_to_seconds_str(position_ms)
    // ---- 发送时间 → addTime（毫秒）----
    let add_time : String = match d.send_time {
      Some(ts) =>
        (ts.seconds * 1000L + ts.nanos.to_int64() / 1000000L).to_string()
      None => "0"
    }
    // ---- contentId ----
    let content_id : String = match origin {
      Some(o) =>
        match o.source_danmaku {
          Some(sd) if sd.id != "" => sd.id
          _ => synth_content_id(add_time, seq)
        }
      None => synth_content_id(add_time, seq)
    }
    // ---- contentType / position ----
    let placement = match d.appearance {
      Some(a) => a.placement
      None => @v3.PLACEMENT_UNSPECIFIED
    }
    let derived_ct = @sem.placement_to_content_type(placement)
    let (ct_out, pos_out) = match origin {
      Some(o) => {
        let ct = match extra_field(o, "contentType") {
          Some(v) => v
          None => derived_ct.to_string()
        }
        let pos = match extra_field(o, "position") {
          Some(v) => v
          None => ct
        }
        (ct, pos)
      }
      None => (derived_ct.to_string(), derived_ct.to_string())
    }
    // ---- 样式原值（font/opacity 无标准语义）----
    let font_out = match origin {
      Some(o) =>
        match extra_field(o, "font") {
          Some(v) => v
          None => @sem.DEFAULT_FONT
        }
      None => @sem.DEFAULT_FONT
    }
    let opacity_out = match origin {
      Some(o) =>
        match extra_field(o, "opacity") {
          Some(v) => v
          None => @sem.DEFAULT_OPACITY
        }
      None => @sem.DEFAULT_OPACITY
    }
    // ---- 颜色 ----
    let color_out = match d.appearance {
      Some(a) =>
        match a.font {
          Some(f) =>
            match f.color_argb {
              Some(c) => @sem.format_color_hex(c)
              None => @sem.format_color_hex(@sem.IQIYI_DEF_COLOR)
            }
          None => @sem.format_color_hex(@sem.IQIYI_DEF_COLOR)
        }
      None => @sem.format_color_hex(@sem.IQIYI_DEF_COLOR)
    }
    // ---- 作者 ----
    let uid_out = match d.author {
      Some(a) =>
        match a.id {
          Some(id) => id.id
          None => ""
        }
      None => ""
    }
    // ---- 其余原始字段：从 iqiyi.raw 扩展整体回放（缺失写空元素）----
    let raw_map : Map[String, @json.Json] = match origin {
      Some(o) =>
        match read_ext_obj(o, @sem.IQIYI_EXT_RAW) {
          Some(m) => m
          None => Map([])
        }
      None => Map([])
    }
    // ---- 反向转换器载体 ----
    let kind = @dan_any.classify_origin_opt_with(
      origin,
      o => is_iqiyi_origin(batch.origin_metas, o),
    )
    let dan_any_value : String = match
      @dan_any.resolve_carrier_action(origin, kind, t.embed, metas=batch.origin_metas) {
      @dan_any.CarrierAction::Omit => ""
      @dan_any.CarrierAction::Lossy => "lossy"
      @dan_any.CarrierAction::Embed => @sem.encode_dan_any(r)
    }
    // userInfo / minVersion 扩展（导入时各自独立持久化，导出必须回放）
    let user_map : Map[String, @json.Json] = match origin {
      Some(o) =>
        match read_ext_obj(o, @sem.IQIYI_EXT_USER) {
          Some(m) => m
          None => Map([])
        }
      None => Map([])
    }
    let min_version_map : Map[String, @json.Json] = match origin {
      Some(o) =>
        match read_ext_obj(o, @sem.IQIYI_EXT_MIN_VERSION) {
          Some(m) => m
          None => Map([])
        }
      None => Map([])
    }
    rows.push({
      content_id,
      content,
      raw: raw_map,
      user: user_map,
      min_version: min_version_map,
      show_time,
      font: font_out,
      color: color_out,
      opacity: opacity_out,
      position: pos_out,
      content_type: ct_out,
      uid: uid_out,
      add_time,
      dan_any: dan_any_value,
    })
    count += 1
    seq += 1
    }
    if cursor < total {
      return @adapter_api.ExportStep::Running(cursor, total)
    }
    @adapter_api.ExportStep::Done(finish())
  }
  { step_fn, }
}

///|
pub fn IqiyiXmlExportSession::step(
  self : IqiyiXmlExportSession,
  budget : Int,
) -> @adapter_api.ExportStep raise {
  (self.step_fn)(budget)
}

pub impl @adapter_api.DanmakuTransformer for IqiyiXmlTransformer with fn export_bytes(
  self,
  batch : @v3.DanmakuBundle,
) -> Bytes raise {
  let session = IqiyiXmlExportSession::new(self, batch)
  match session.step(0) {
    @adapter_api.ExportStep::Done(bytes) => bytes
    @adapter_api.ExportStep::Running(_, _) => Bytes::make(0, b'\x00')
  }}

///|
/// 构造 19 位雪花式 contentId（前 13 位毫秒时间戳 + 9 位序列）。
/// addTime 为 "0"/非法时退化为 0 前缀（与官方异常数据同形态）。
fn synth_content_id(add_time : String, seq : Int32) -> String {
  let ts = match @sem.parse_int64_str(add_time) {
    Some(v) => if v > 0L { v.to_string() } else { "0" }
    None => "0"
  }
  let mut head = ts
  while head.length() < 13 {
    head = "0" + head
  }
  let mut tail = seq.to_string()
  while tail.length() < 9 {
    tail = "0" + tail
  }
  head + tail
}

///|
/// 待写出的 <bulletInfo> 行（先收集后写：Writer 需要先写头部再写正文）
priv struct BulletRow {
  content_id : String
  content : String
  raw : Map[String, @json.Json]
  user : Map[String, @json.Json]
  min_version : Map[String, @json.Json]
  show_time : String
  font : String
  color : String
  opacity : String
  position : String
  content_type : String
  uid : String
  add_time : String
  dan_any : String
}

///|
/// 单条 <bulletInfo>（元素顺序对齐官方 Danmu.proto BulletInfo 声明序）。
/// 直接写入 Writer：转义与结构校验由库负责。
fn build_bullet(
  writer : @x.Writer,
  content_id : String,
  content : String,
  raw : Map[String, @json.Json],
  user : Map[String, @json.Json],
  min_version : Map[String, @json.Json],
  show_time : String,
  font : String,
  color : String,
  opacity : String,
  position : String,
  content_type : String,
  uid : String,
  add_time : String,
  dan_any : String,
) -> Unit raise {
  writer.start_element("bulletInfo", [])
  el(writer, "contentId", content_id)
  el(writer, "content", content)
  el(writer, "parentId", raw_or(raw, "parentId", "0"))
  el(writer, "gagEventId", raw_or(raw, "gagEventId", ""))
  el(writer, "gagResources", raw_or(raw, "gagResources", ""))
  el(writer, "showTime", show_time)
  el(writer, "font", font)
  el(writer, "color", color)
  el(writer, "opacity", opacity)
  el(writer, "position", position)
  el(writer, "background", raw_or(raw, "background", "0"))
  el(writer, "contentType", content_type)
  el(writer, "isReply", raw_or(raw, "isReply", "null"))
  el(writer, "likeCount", raw_or(raw, "likeCount", "0"))
  el(writer, "plusCount", raw_or(raw, "plusCount", "0"))
  el(writer, "dissCount", raw_or(raw, "dissCount", "0"))
  // userInfo（uid 以标准语义为准，其余从 iqiyi.user 扩展原样回放）
  writer.start_element("userInfo", [])
  el(writer, "senderAvatar", raw_or(user, "senderAvatar", ""))
  el(writer, "uid", uid)
  el(writer, "udid", raw_or(user, "udid", "null"))
  el(writer, "name", raw_or(user, "name", ""))
  // 其余 userInfo 叶子字段（avatarVipLevel/avatarId/picL/desc/nameColor/vipLevel 等）原样回放
  for k in user.keys().to_array() {
    if k == "senderAvatar" || k == "uid" || k == "udid" || k == "name" {
      continue
    }
    match user.get(k) {
      Some(@json.Json::String(v)) => el(writer, k, v)
      _ => ()
    }
  }
  writer.end_element("userInfo")
  el(writer, "isShowLike", raw_or(raw, "isShowLike", "false"))
  el(writer, "isShowLikeTest", raw_or(raw, "isShowLikeTest", "false"))
  el(writer, "isShowReplyFlag", raw_or(raw, "isShowReplyFlag", "false"))
  el(writer, "replyCnt", raw_or(raw, "replyCnt", "0"))
  el(writer, "subType", raw_or(raw, "subType", "0"))
  el(writer, "src", raw_or(raw, "src", "0"))
  el(writer, "spoiler", raw_or(raw, "spoiler", "false"))
  el(writer, "halfScreenShow", raw_or(raw, "halfScreenShow", "1"))
  el(writer, "scoreLevel", raw_or(raw, "scoreLevel", "0"))
  // specialEffectType 只在原始数据里有时写出（普通弹幕本就没有该元素）
  match raw_or_opt(raw, "specialEffectType") {
    Some(v) => el(writer, "specialEffectType", v)
    None => ()
  }
  el(writer, "emotionType", raw_or(raw, "emotionType", "0"))
  el(writer, "imageEmotionType", raw_or(raw, "imageEmotionType", "0"))
  el(writer, "variableEffectId", raw_or(raw, "variableEffectId", "0"))
  el(writer, "addTime", add_time)
  // minVersion（结构化子元素；有才写）
  if min_version.length() > 0 {
    writer.start_element("minVersion", [])
    for k in min_version.keys().to_array() {
      match min_version.get(k) {
        Some(@json.Json::String(v)) => el(writer, k, v)
        _ => ()
      }
    }
    writer.end_element("minVersion")
  }
  // 其余未单独建模的原始叶子字段：整体回放，保证未来新字段不丢
  for k in raw.keys().to_array() {
    if already_emitted(raw, k) {
      continue
    }
    match raw.get(k) {
      Some(@json.Json::String(v)) => el(writer, k, v)
      _ => ()
    }
  }
  if dan_any != "" {
    el(writer, "danAny", dan_any)
  }
  writer.end_element("bulletInfo")
}

///|
/// `<name>value</name>`（值为空也写出，保持元素存在性可预期）
fn el(writer : @x.Writer, name : String, value : String) -> Unit raise {
  writer.start_element(name, [])
  writer.text(@xmlcore.sanitize_xml_text(value))
  writer.end_element(name)
}

///|
/// 从原始字段表取值（缺失 → dflt），并做转义
fn raw_or(raw : Map[String, @json.Json], key : String, dflt : String) -> String {
  match raw.get(key) {
    Some(@json.Json::String(s)) => s
    _ =>
      match raw.get(key) {
        Some(@json.Json::Number(n, ..)) => n.to_string()
        _ => dflt
      }
  }
}

///|
/// 从原始字段表取可选值（缺失 → None）
fn raw_or_opt(raw : Map[String, @json.Json], key : String) -> String? {
  match raw.get(key) {
    Some(@json.Json::String(s)) => Some(s)
    Some(@json.Json::Number(n, ..)) => Some(n.to_string())
    _ => None
  }
}

///|
/// build_bullet 已用固定顺序写出的原始键（避免重复回放）
fn already_emitted(raw : Map[String, @json.Json], k : String) -> Bool {
  let fixed = [
    "contentId", "content", "parentId", "gagEventId", "gagResources", "showTime",
    "font", "color", "opacity", "position", "background", "contentType", "isReply",
    "likeCount", "plusCount", "dissCount", "isShowLike", "isShowLikeTest", "isShowReplyFlag",
    "replyCnt", "subType", "src", "spoiler", "halfScreenShow", "scoreLevel", "specialEffectType",
    "emotionType", "imageEmotionType", "variableEffectId", "addTime", "danAny", "userInfo",
    "minVersion", "senderAvatar", "uid", "udid", "name",
  ]
  let _ = raw
  let mut found = false
  for name in fixed {
    if name == k {
      found = true
      break
    }
  }
  found
}

///|
pub fn IqiyiXmlExportSession::new_with_config(
  t : IqiyiXmlTransformer,
  batch : @v3.DanmakuBundle,
  config : Bytes,
) -> IqiyiXmlExportSession raise {
  let policy = @adapter_api.decode_embed_policy_export_option(
    @adapter_api.DanmakuTransformer::info(t).id,
    config,
  )
  let effective = match policy {
    Some(p) => IqiyiXmlTransformer::with_options(p)
    None => t
  }
  IqiyiXmlExportSession::new(effective, batch)
}

///|
pub impl @adapter_api.DanmakuTransformer for IqiyiXmlTransformer with fn export_bytes_with_config(
  self,
  batch : @v3.DanmakuBundle,
  config : Bytes,
) -> Bytes raise {
  let session = IqiyiXmlExportSession::new_with_config(self, batch, config)
  match session.step(0) {
    @adapter_api.ExportStep::Done(bytes) => bytes
    @adapter_api.ExportStep::Running(_, _) => Bytes::make(0, b'\x00')
  }
}
