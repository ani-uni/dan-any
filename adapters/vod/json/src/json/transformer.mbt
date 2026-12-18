// VOD JSON 导出 Transformer（dmku 原生口径，严格输出；§22/§23/§27）。
//
// 输出形态（dmku/init.php 原生 + v2/danmu_api 都能解析的交集）：
//   {"code":23,"name":"<media_id>","danum":N,
//    "danmuku":[[秒,mode,"#RRGGBB",cid,文本,ip,日期,"NNpx",user][,...]]}
//   + 根级 dan_any 产物标记 + 可选第 10 段内嵌载体
//
// 严格规则：
// - code=23（dmku 前端只认 23；v2 Zod 只要求 number，接受 23）
// - 颜色 6 位大写 #RRGGBB（v2 正则接受，dmku CSS 接受；不学 v2 不补零）
// - 字号整数 px（v2 正则接受，dmku CSS 接受；无 size_px 时不写第 8 段）
// - danum = 真实记录数（不含系统提示）；系统提示从 vod.skipped 恢复在开头
// - 有 vod 来源 → 原生直接还原，无内嵌；无来源 → Embed/Lossy
// - 产物标记：根级 dan_any（结构化 ClientInfo）

///|
pub const VOD_JSON_TRANSFORMER_ID : String = "dan_any.transformer.vod-json"

///|
#derive(Eq, Debug)
pub struct VodJsonTransformer {
  embed : @common.VodEmbedMode
}

///|
pub fn VodJsonTransformer::new() -> Self {
  { embed: @common.VodEmbedMode::Embed, }
}

///|
pub fn VodJsonTransformer::with_options(embed : @common.VodEmbedMode) -> Self {
  { embed, }
}

///|
pub impl @adapter_api.DanmakuTransformer for VodJsonTransformer with fn info(
  self,
) -> @adapter_api.AdapterInfo {
  ignore(self)
  { id: VOD_JSON_TRANSFORMER_ID, version: "0.1.0", platform: "vod", carrier: "json", format_version: None, source: None, }
}

///|
fn ext_value(
  exts : Array[@v3.ExtensionPayload],
  payload_type : String,
  key : String,
) -> String {
  for e in exts {
    if e.payload_type == payload_type {
      let text : String = @utf8.decode(e.data.clamped_view()) catch {
        _ => return ""
      }
      let parsed : Result[@jsonlib.Json, Error] = Ok(
        @jsonlib.parse(text, preserve_number_repr=true),
      ) catch {
        _ => return ""
      }
      match parsed {
        Ok(@jsonlib.Json::Object(m)) =>
          match m.get(key) {
            Some(@jsonlib.Json::String(s)) => return s
            _ => ()
          }
        _ => ()
      }
    }
  }
  ""
}

///|
/// 从整行原文读某段（保留原值形态，如 rgb()/小数 px）；越界返回空串

///|
/// 原始行文本 → JSON 数组段（解析失败返回空数组）
fn parse_line(raw : String) -> Array[@jsonlib.Json] {
  let parsed : Result[@jsonlib.Json, Error] = Ok(
    @jsonlib.parse(raw, preserve_number_repr=true),
  ) catch {
    _ => Err(Failure("bad raw line"))
  }
  match parsed {
    Ok(@jsonlib.Json::Array(arr)) => arr
    _ => []
  }
}

///|
/// 读原行的第 index 段为字符串（越界/非标量 → ""）
fn seg_at(raw : Array[@jsonlib.Json], index : Int32) -> String {
  if index >= raw.length() {
    return ""
  }
  match raw[index] {
    @jsonlib.Json::String(s) => s
    @jsonlib.Json::Number(n, repr~) =>
      match repr {
        Some(r) => r.to_string()
        None => n.to_string()
      }
    _ => ""
  }
}

///|
/// 重建 9 段严格输出行：语义字段取标准模型，未知段（ip/日期/user）取原始行。
/// 恒 9 段（不足补空串），使第 10 段内嵌载体恒落在 index 9。
fn line_of(
  raw : Array[@jsonlib.Json],
  seconds : String,
  mode : String,
  color : String,
  cid : String,
  content : String,
  font : String,
) -> Array[@jsonlib.Json] {
  let row : Array[@jsonlib.Json] = [
    @jsonlib.Json::string(seconds),
    @jsonlib.Json::string(mode),
    @jsonlib.Json::string(color),
    @jsonlib.Json::string(cid),
    @jsonlib.Json::string(content),
    @jsonlib.Json::string(seg_at(raw, 5)), // ip
    @jsonlib.Json::string(seg_at(raw, 6)), // 日期
    @jsonlib.Json::string(if font == "" { seg_at(raw, 7) } else { font }),
    @jsonlib.Json::string(seg_at(raw, 8)), // user
  ]
  row
}

///|
///|
/// 分片导出会话：状态由闭包捕获（游标 + 原始循环的局部变量），每片最多处理 budget 条记录。
pub struct VodJsonExportSession {
  step_fn : (Int) -> @adapter_api.ExportStep raise
}

///|
pub fn VodJsonExportSession::new(t : VodJsonTransformer, batch : @v3.DanmakuBundle) -> VodJsonExportSession raise {
  VodJsonExportSession::new_with_state(t, batch)
}

///|
pub fn VodJsonExportSession::new_with_state(t : VodJsonTransformer, batch : @v3.DanmakuBundle) -> VodJsonExportSession raise {

  // ---- 文档级元数据（首个 origin 的 vod.doc）----
  let mut media_id = ""
  let mut name = ""
  let skipped : Array[@jsonlib.Json] = []
  for o in batch.origins {
    match o.source_media {
      Some(m) => if media_id == "" { media_id = m.media_id }
      None => ()
    }
    if skipped.is_empty() {
      for line in @common.skipped_of(o.extensions) {
        skipped.push(@jsonlib.Json::array(parse_line(line)))
      }
    }
    if name == "" {
      let doc_name = ext_value(o.extensions, @common.VOD_EXT_DOC, "name")
      if doc_name != "" {
        name = doc_name
      }
    }
  }
  // ---- 记录 → 行 ----
  let rows : Array[@jsonlib.Json] = []
  // skipped 行先回放（dmku 原生会 array_unshift 两条系统提示）
  for line in skipped {
    rows.push(line)
  }
  let total = batch.records.length()
  let mut cursor = 0
  let finish = fn() -> Bytes raise {

  let root_pairs : Array[(String, @jsonlib.Json)] = []
  if t.embed != @common.VodEmbedMode::Pure {
    let info = @common.client_info(
      VOD_JSON_TRANSFORMER_ID,
      "0.1.0",
      if name != "" {
        name
      } else {
        media_id
      },
    )
    let info_fields : Array[(String, @jsonlib.Json)] = []
    for pair in info.fields() {
      info_fields.push((pair.0, @jsonlib.Json::string(pair.1)))
    }
    root_pairs.push((@dan_any.DAN_ANY_KEY, @json_ext.jobj(info_fields)))
  }
  root_pairs.push(
    ("code", @jsonlib.Json::number(@common.VOD_SUCCESS_CODE.to_double())),
  )
  root_pairs.push(
    ("name", @jsonlib.Json::string(if name != "" { name } else { media_id })),
  )
  root_pairs.push(
    (
      "danum",
      @jsonlib.Json::number((rows.length() - skipped.length()).to_double()),
    ),
  )
  root_pairs.push(("danmuku", @jsonlib.Json::array(rows)))
  let root = @json_ext.jobj(root_pairs)
  @utf8.encode(root.stringify())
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
    let content = match d.content {
      Some(c) =>
        match c.body {
          @v3.DanmakuContent_Body::Text(text) => text
          @v3.DanmakuContent_Body::Native(data) =>
            @utf8.decode(data.clamped_view())
          _ => ""
        }
      None => ""
    }
    let position_ms : UInt32? = match d.time {
      Some(t) => Some(t.position_ms)
      None => None
    }
    let placement = match d.appearance {
      Some(a) => a.placement
      None => @v3.PLACEMENT_UNSPECIFIED
    }
    let color_argb : UInt32? = match d.appearance {
      Some(a) =>
        match a.font {
          Some(f) => f.color_argb
          None => None
        }
      None => None
    }
    let size_px = match d.appearance {
      Some(a) =>
        match a.font {
          Some(f) => f.size_px
          None => None
        }
      None => None
    }
    // 找对应 origin（决定原生回放 vs 跨格式转换）
    let mut origin : @v3.OriginRecord? = None
    for link in batch.origin_links {
      if link.record_id == r.id {
        for att in link.origins {
          for o in batch.origins {
            if o.id == att.origin_id {
              origin = Some(o)
            }
          }
        }
      }
    }
    let raw = match origin {
      Some(o) => parse_line(@common.raw_of(o.extensions))
      None => []
    }
    let has_vod_origin = match origin {
      Some(o) => o.platform == @common.VOD_PLATFORM && o.format == "vod.json"
      None => false
    }
    let cid = match origin {
      Some(o) =>
        match o.source_danmaku {
          Some(id) => id.id
          None => ""
        }
      None => ""
    }
    // 原生回放：修正语义字段（编辑传播，与 renren/mgtv 同口径）
    // 审查 I2：time/color 语义缺失时回放原始段（重导入重新记 FieldLoss），
    // 不伪造 0 / #FFFFFF；仅跨格式无 raw 时用严格缺省。
    let seconds_out = match position_ms {
      Some(ms) => @common.format_seconds(ms)
      None => if raw.length() > 0 { seg_at(raw, 0) } else { "0" }
    }
    let color_out = match color_argb {
      Some(c) => @common.format_color(c)
      None => if raw.length() > 2 { seg_at(raw, 2) } else { "#FFFFFF" }
    }
    let row = line_of(
      raw,
      seconds_out,
      @common.placement_to_mode(placement),
      color_out,
      cid,
      content,
      match size_px {
        Some(px) => "\{px}px"
        None => ""
      },
    )
    // 反内嵌载体：有 vod 来源 → 原生还原（无内嵌）；v1/v2 升级有损 → lossy
    let dan_any_value : String? = if t.embed == @common.VodEmbedMode::Pure {
      None
    } else if has_vod_origin {
      match origin {
        Some(o) if @common.is_upgrade_lossy(o) => Some(@common.VOD_LOSSY_FLAG)
        _ => None
      }
    } else {
      match t.embed {
        @common.VodEmbedMode::Embed => Some(@common.encode_dan_any(r))
        @common.VodEmbedMode::Lossy => Some(@common.VOD_LOSSY_FLAG)
        @common.VodEmbedMode::Pure => None
      }
    }
    match dan_any_value {
      Some(v) => row.push(@jsonlib.Json::string(v))
      None => ()
    }
    rows.push(@jsonlib.Json::array(row))
    }
    if cursor < total {
      return @adapter_api.ExportStep::Running(cursor, total)
    }
    @adapter_api.ExportStep::Done(finish())
  }
  { step_fn, }
}

///|
pub fn VodJsonExportSession::step(
  self : VodJsonExportSession,
  budget : Int,
) -> @adapter_api.ExportStep raise {
  (self.step_fn)(budget)
}

pub impl @adapter_api.DanmakuTransformer for VodJsonTransformer with fn export_bytes(
  self,
  batch : @v3.DanmakuBundle,
) -> Bytes raise {
  let session = VodJsonExportSession::new(self, batch)
  match session.step(0) {
    @adapter_api.ExportStep::Done(bytes) => bytes
    @adapter_api.ExportStep::Running(_, _) => Bytes::make(0, b'\x00')
  }}

///|
pub fn VodJsonExportSession::new_with_config(
  t : VodJsonTransformer,
  batch : @v3.DanmakuBundle,
  config : Bytes,
) -> VodJsonExportSession raise {
  let policy = @adapter_api.decode_embed_policy_export_option(
    @adapter_api.DanmakuTransformer::info(t).id,
    config,
  )
  let effective = match policy {
    Some(@adapter_api.ExportEmbedPolicy::Lossy) =>
      VodJsonTransformer::with_options(@common.VodEmbedMode::Lossy)
    Some(@adapter_api.ExportEmbedPolicy::Embed) =>
      VodJsonTransformer::with_options(@common.VodEmbedMode::Embed)
    Some(@adapter_api.ExportEmbedPolicy::Pure) =>
      VodJsonTransformer::with_options(@common.VodEmbedMode::Pure)
    None => t
  }
  VodJsonExportSession::new(effective, batch)
}

///|
pub impl @adapter_api.DanmakuTransformer for VodJsonTransformer with fn export_bytes_with_config(
  self,
  batch : @v3.DanmakuBundle,
  config : Bytes,
) -> Bytes raise {
  let session = VodJsonExportSession::new_with_config(self, batch, config)
  match session.step(0) {
    @adapter_api.ExportStep::Done(bytes) => bytes
    @adapter_api.ExportStep::Running(_, _) => Bytes::make(0, b'\x00')
  }
}
