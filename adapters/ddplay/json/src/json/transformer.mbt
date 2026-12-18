// DanDanPlay 注释弹幕 JSON 导出 Transformer（v2 DdplayTransformer 字段序对齐）。
//
// 输出：
//   {"dan_any":{"client":"dan-any","impl":"mbt","version":"0.1.0",
//               "transformer":"dan_any.transformer.ddplay-json","transformer_version":"0.1.0","data":"<episodeId>"},
//    "count":N,"comments":[{"cid":C,"p":"时间秒,模式,颜色,用户ID"[,"dan_any":"..."],"m":"正文"}...]}
//
// 规则：
// - p 恒 4 段（官方格式定论，v2 DdplayTransformer 对齐："progress/1000,mode,color,uid"）。
//   官方 JSON 无发送时间字段，send_time 不进导出（格式边界，非静默——其它来源
//   记录的 send_time 在本格式不可表达）。
// - 模式：优先 ddplay.origin_mode 扩展原始值（恢复 v2 丢失的 Reverse=6 /
//   高级=7/8/9 折叠）；无扩展回退 v2 规则（Top→5、Bottom→4、其余→1）。
// - cid：优先 ddplay.extra 扩展原始值；否则记录 id 为纯数字时用之；
//   否则 0（v2 的 0x hex DMID 回退产生溢出垃圾值，v3 不复刻，差异已记录）。
// - uid：优先 ddplay.extra 扩展原始值；否则 Author.id（v3 身份无 @domain 后缀）；
//   空时回退 "0"（官方 uid 为"不含特殊字符的字符串"，Infuse 兼容先例）。
// - 产物客户端信息：根级 dan_any 键，结构化字段（定义见 core/dan-any-core/src/dan_any/client.mbt）。
// - count：导出条数（对齐 v2 udanmakus.length）。
//
// 反向转换器（2026-11-28 定案，对齐 §22/§23）：
// - 带 ddplay 来源元信息（OriginRecord.format="ddplay.json"）→ 直接还原
//   （无 dan_any 字段，原生行形态）；其中 v1/v2 升级产物 + 运行时检出有损
//   （is_upgrade_lossy）→ 强制显式有损标记 dan_any="lossy"，不作原生行直转
// - 无来源记录 → 语义转换：
//   * Embed（默认）：comment.dan_any = hex(序列化 DanmakuRecord)，重导入经
//     content_digest 复核无损还原（记录 id/作者/语义全取内嵌值）
//   * Lossy：有损转换，dan_any="lossy" 显式标记；重导入被
//     AdapterError::LossyReimportRejected 拒绝
//   * 有损产物必须带标记——无标记无法与原生行区分，重导入拒绝无法执行

///|
pub const DDPLAY_JSON_TRANSFORMER_ID : String = "dan_any.transformer.ddplay-json"

///|
#derive(Eq, Debug)
pub struct DdplayJsonTransformer {
  /// 无 ddplay 来源记录的语义转换模式（默认 Embed=内嵌标准弹幕无损还原；
  /// Lossy=有损转换，产物带 dan_any="lossy" 标记，重导入被拒绝）
  embed : @common.DdplayEmbedMode
  /// 导出 color_v2 渐变扩展字段（默认 false，不改变既有产物）
  emit_color_v2 : Bool
}

///|
pub fn DdplayJsonTransformer::new() -> Self {
  { embed: @common.DdplayEmbedMode::Embed, emit_color_v2: false, }
}

///|
/// 指定无来源记录的语义转换模式（Embed/Lossy）
pub fn DdplayJsonTransformer::with_options(embed : @common.DdplayEmbedMode) -> Self {
  { embed, emit_color_v2: false, }
}

///|
pub impl @adapter_api.DanmakuTransformer for DdplayJsonTransformer with fn info(
  self,
) -> @adapter_api.AdapterInfo {
  ignore(self)
  {
    id: DDPLAY_JSON_TRANSFORMER_ID,
    version: DDPLAY_ADAPTER_VERSION,
    platform: "ddplay", carrier: "json", format_version: None, source: None,
  }
}

///|
/// 毫秒 → 秒字符串（v2 `\{progress / 1000}` 的最短十进制形态对齐：
/// 65000→"65"、65500→"65.5"、65012→"65.012"）
fn format_progress_seconds(ms : UInt32) -> String {
  let sec = ms / 1000U
  let rem = ms % 1000U
  if rem == 0U {
    return sec.to_string()
  }
  let mut frac = rem.to_string()
  while frac.length() < 3 {
    frac = "0" + frac
  }
  // 去尾零（保留至少一位小数）
  let mut end = frac.length()
  while end > 1 && frac.get_char(end - 1) == Some('0') {
    end -= 1
  }
  let mut out = ""
  for i in 0..<end {
    match frac.get_char(i) {
      Some(c) => out = out + c.to_string()
      None => ()
    }
  }
  "\{sec}.\{out}"
}

///|
///|
/// 分片导出会话：状态由闭包捕获（游标 + 原始循环的局部变量），每片最多处理 budget 条记录。
pub struct DdplayJsonExportSession {
  step_fn : (Int) -> @adapter_api.ExportStep raise
}

///|
pub fn DdplayJsonExportSession::new(t : DdplayJsonTransformer, batch : @v3.DanmakuBundle) -> DdplayJsonExportSession raise {
  DdplayJsonExportSession::new_with_state(t, batch)
}

///|
pub fn DdplayJsonExportSession::new_with_state(t : DdplayJsonTransformer, batch : @v3.DanmakuBundle) -> DdplayJsonExportSession raise {

  // record_id → origin
  let origin_by_record : Map[String, @v3.OriginRecord] = Map([])
  for link in batch.origin_links {
    for att in link.origins {
      for o in batch.origins {
        if o.id == att.origin_id {
          origin_by_record[link.record_id] = o
        }
      }
    }
  }
  let mut episode_id = "0"
  let comments : Array[@jsonlib.Json] = []
  let total = batch.records.length()
  let mut cursor = 0
  let finish = fn() -> Bytes raise {

  let root_pairs : Array[(String, @jsonlib.Json)] = []
  if t.embed != @common.DdplayEmbedMode::Pure {
    // ---- 产物客户端信息（根级 dan_any，结构化；core ClientInfo 唯一口径）----
    let info = @common.client_info(
      DDPLAY_JSON_TRANSFORMER_ID,
      DDPLAY_ADAPTER_VERSION,
      episode_id,
    )
    let info_fields : Array[(String, @jsonlib.Json)] = []
    for pair in info.fields() {
      info_fields.push((pair.0, @jsonlib.Json::string(pair.1)))
    }
    root_pairs.push((@dan_any.DAN_ANY_KEY, @json_ext.jobj(info_fields)))
  }
  root_pairs.push(("count", @jsonlib.Json::number(comments.length().to_double())))
  root_pairs.push(("comments", @jsonlib.Json::array(comments)))
  let root = @json_ext.jobj(root_pairs)
  utf8(root.stringify())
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
    // ---- episodeId（首个带来源媒体的记录）----
    match origin {
      Some(o) =>
        match o.source_media {
          Some(m) =>
            if episode_id == "0" && m.media_id != "" {
              episode_id = m.media_id
            }
          None => ()
        }
      None => ()
    }
    // ---- 模式还原 ----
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
    let orig_mode : Int? = match origin {
      Some(o) =>
        match @json_ext.read_ext_object(o, @common.DDPLAY_EXT_ORIGIN_MODE).get("mode") {
          Some(@jsonlib.Json::Number(n, ..)) => Some(n.to_int())
          _ => None
        }
      None => None
    }
    let mode = match orig_mode {
      Some(m) =>
        // 原始 mode 与当前语义一致性检查：Native 必须是 7/8/9，文本必须是 1-6
        if is_native && m >= 7 && m <= 9 {
          m
        } else if !is_native && m >= 1 && m <= 6 {
          m
        } else {
          // v2 DdplayTransformer：Ext 无原始值回退 1
          @common.placement_to_mode(placement)
        }
      None => @common.placement_to_mode(placement)
    }
    // ---- 外观 ----
    let color_argb : UInt32? = match d.appearance {
      Some(a) =>
        match a.font {
          Some(f) => f.color_argb
          None => None
        }
      None => None
    }
    // ---- 内容 ----
    let content = match d.content {
      Some(c) =>
        match c.body {
          @v3.DanmakuContent_Body::Text(text) => text
          @v3.DanmakuContent_Body::Native(data) => @utf8.decode(data.clamped_view())
          _ => ""
        }
      None => ""
    }
    // ---- 身份还原（cid/uid 优先扩展原始值）----
    let (ext_cid, ext_uid, ext_color_v2) = match origin {
      Some(o) => {
        let m = @json_ext.read_ext_object(o, @common.DDPLAY_EXT_EXTRA)
        let cid : @jsonlib.Json? = m.get("cid")
        let uid : String? = match m.get("uid") {
          Some(@jsonlib.Json::String(s)) => Some(s)
          _ => None
        }
        let color_v2 : String? = match m.get("color_v2") {
          Some(@jsonlib.Json::String(s)) => Some(s)
          _ => None
        }
        (cid, uid, color_v2)
      }
      None => (None, None, None)
    }
    let uid = match ext_uid {
      Some(u) => u
      None =>
        match d.author {
          Some(a) =>
            match a.id {
              Some(id) => id.id
              None => ""
            }
          None => ""
        }
    }
    // 官方 uid 为"不含特殊字符的字符串"；空值回退 "0"（Infuse 兼容先例；
    // v2 回退 "uid@ddplay" 含 @ 特殊字符，v3 不复刻）
    let uid_final = if uid == "" { "0" } else { uid }
    let cid_json : @jsonlib.Json = match ext_cid {
      // 空串 cid（导入时无 cid 的畸形行）视为缺失 → 回退
      Some(@jsonlib.Json::String(s)) if s == "" => numeric_cid_fallback(r.id)
      Some(cj) => cj
      None =>
        // v2 回退是 parseInt(0x hex DMID)（大 UUID hex 溢出成垃圾值）——
        // v3 不复刻：记录 id 为纯数字时直接用作 cid，否则 0
        numeric_cid_fallback(r.id)
    }
    // ---- p 串（恒 4 段，官方格式）----
    let progress_ms = match d.time {
      Some(t) => t.position_ms
      None => 0U
    }
    let p = [
      format_progress_seconds(progress_ms),
      mode.to_string(),
      match color_argb {
        Some(v) => v.to_string()
        None => @common.DDPLAY_DEF_COLOR.to_string()
      },
      uid_final,
    ]
    // ---- 反向转换器 dan_any 字段 ----
    // 带 ddplay 来源 → 直接还原（无字段）；升级产物+运行时有损 → "lossy"；
    // 无来源 → Embed 内嵌 / Lossy 带标记
    let has_ddplay_origin = match origin {
      Some(o) =>
        o.platform == @common.DDPLAY_PLATFORM && o.format == "ddplay.json"
      None => false
    }
    let dan_any_value : @jsonlib.Json? = if t.embed == @common.DdplayEmbedMode::Pure {
      None
    } else if has_ddplay_origin {
      match origin {
        Some(o) if @common.is_upgrade_lossy(o) =>
          Some(@jsonlib.Json::string("lossy"))
        _ => None
      }
    } else {
      match t.embed {
        @common.DdplayEmbedMode::Embed =>
          Some(@jsonlib.Json::string(@common.encode_dan_any(r)))
        @common.DdplayEmbedMode::Lossy => Some(@jsonlib.Json::string("lossy"))
        @common.DdplayEmbedMode::Pure => None
      }
    }
    let color_v2_value : String? = if t.emit_color_v2 {
      match d.appearance {
        Some(a) =>
          match a.font {
            Some(f) =>
              match f.gradient {
                Some(g) =>
                  if g.stops.length() >= 2 {
                    match ext_color_v2 {
                      Some(s) => Some(s)
                      None => {
                        let parts : Array[String] = []
                        for stop in g.stops {
                          parts.push((stop.color_argb & 0xFFFFFFU).to_string())
                        }
                        Some(parts.join(","))
                      }
                    }
                  } else {
                    None
                  }
                None => None
              }
            None => None
          }
        None => None
      }
    } else {
      None
    }
    let fields : Array[(String, @jsonlib.Json)] = [
      ("cid", cid_json),
      ("p", @jsonlib.Json::string(p.join(","))),
      ("m", @jsonlib.Json::string(content)),
    ]
    match color_v2_value {
      Some(v) => fields.push(("color_v2", @jsonlib.Json::string(v)))
      None => ()
    }
    match dan_any_value {
      Some(v) => fields.push((@common.DDPLAY_DAN_ANY_FIELD, v))
      None => ()
    }
    comments.push(@json_ext.jobj(fields))
    }
    if cursor < total {
      return @adapter_api.ExportStep::Running(cursor, total)
    }
    @adapter_api.ExportStep::Done(finish())
  }
  { step_fn, }
}

///|
pub fn DdplayJsonExportSession::step(
  self : DdplayJsonExportSession,
  budget : Int,
) -> @adapter_api.ExportStep raise {
  (self.step_fn)(budget)
}

pub impl @adapter_api.DanmakuTransformer for DdplayJsonTransformer with fn export_bytes(
  self,
  batch : @v3.DanmakuBundle,
) -> Bytes raise {
  let session = DdplayJsonExportSession::new(self, batch)
  match session.step(0) {
    @adapter_api.ExportStep::Done(bytes) => bytes
    @adapter_api.ExportStep::Running(_, _) => Bytes::make(0, b'\x00')
  }}

///|
/// 无扩展 cid 时的回退：记录 id 为纯数字直接用作 cid，否则 0
///（v2 的 0x hex DMID 回退产生溢出垃圾值，不复刻）
fn numeric_cid_fallback(record_id : String) -> @jsonlib.Json {
  if is_all_digits(record_id) {
    match @common.parse_int64_str(record_id) {
      Some(v) => @jsonlib.Json::number(v.to_double())
      None => @jsonlib.Json::number(0.0)
    }
  } else {
    @jsonlib.Json::number(0.0)
  }
}

///|
fn is_all_digits(s : String) -> Bool {
  if s.is_empty() {
    return false
  }
  let mut ok = true
  for i in 0..<s.length() {
    match s.get_char(i) {
      Some(c) if c >= '0' && c <= '9' => ()
      _ => {
        ok = false
        break
      }
    }
  }
  ok
}

///|
pub fn DdplayJsonExportSession::new_with_config(
  t : DdplayJsonTransformer,
  batch : @v3.DanmakuBundle,
  config : Bytes,
) -> DdplayJsonExportSession raise {
  let (policy, emit_color_v2) = @adapter_api.decode_ddplay_export_options(
    @adapter_api.DanmakuTransformer::info(t).id,
    config,
  )
  let embed = match policy {
    Some(@adapter_api.ExportEmbedPolicy::Lossy) => @common.DdplayEmbedMode::Lossy
    Some(@adapter_api.ExportEmbedPolicy::Embed) => @common.DdplayEmbedMode::Embed
    Some(@adapter_api.ExportEmbedPolicy::Pure) => @common.DdplayEmbedMode::Pure
    None => t.embed
  }
  let emit = match emit_color_v2 {
    Some(v) => v
    None => t.emit_color_v2
  }
  let effective = { embed, emit_color_v2: emit }
  DdplayJsonExportSession::new(effective, batch)
}

///|
pub impl @adapter_api.DanmakuTransformer for DdplayJsonTransformer with fn export_bytes_with_config(
  self,
  batch : @v3.DanmakuBundle,
  config : Bytes,
) -> Bytes raise {
  let session = DdplayJsonExportSession::new_with_config(self, batch, config)
  match session.step(0) {
    @adapter_api.ExportStep::Done(bytes) => bytes
    @adapter_api.ExportStep::Running(_, _) => Bytes::make(0, b'\x00')
  }
}
