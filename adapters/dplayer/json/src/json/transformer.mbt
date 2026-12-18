// DPlayer 弹幕 JSON 导出 Transformer（v2 DplayerTransformer 字段序 + 官方 api.js 五元组对齐）。
//
// 输出：
//   {"dan_any":{"client":"dan-any","impl":"mbt","version":"0.1.0",
//               "transformer":"dan_any.transformer.dplayer-json","transformer_version":"0.1.0","data":"<playerID>"},
//    "code":0,
//    "data":[[time(秒),type,color,author,text][, "dan_any" 内嵌][, ...多余段]]}
//
// 规则（对齐 v2 DplayerTransformer，差异见下）：
// - 五元组恒 5 段（官方 api.js read 只读 [0..4]）；额外内嵌载体写第 6 段。
// - time：position_ms → 秒的十进制原文（"65"/"65.5"/"65.012"，v2 `progress/1000`）。
// - type：placement_to_type（Top→1、Bottom→2、其余→0，对齐 v2）。SCROLL_LTR 与
//   UNSPECIFIED 折叠为 0（DPlayer 无逆向/高级表示）——格式边界，非静默：
//   经 dplayer.extra 有原始 type 时优先还原。
// - color：0xRRGGBB 十进制整数（官方 number2Color 反向；**不带 "#"**）。
//   官方 draw 对 falsy color 用 0xFFFFFF，故导出恒写十进制数。
// - author：优先 dplayer.extra 原始值；否则 Author.id（v3 身份无 @domain 后缀）。
// - 产物客户端信息：根级 dan_any 键（结构化字段，core ClientInfo 唯一口径）。
//   code 恒 0（官方 api.js 判 code!==0 即失败）。
// - 格式边界（不可表达）：send_time 不进导出；size_px 无载体（不写）；
//   TAG_ADVANCED/Native 内容按文本原样发（DPlayer 无高级弹幕表示）。
//
// 反向转换器（2026-11-29 定案，对齐 §22/§23/§27）：
// - 带 dplayer 来源（OriginRecord.format="dplayer.json"）→ 直接还原，无内嵌段；
//   其中 v1/v2 升级产物 + 运行时检出有损（is_upgrade_lossy）→ 强制 "lossy" 标记
// - 无来源记录 → 语义转换：
//   * Embed（默认）：第 6 段 = hex(序列化 DanmakuRecord)，重导入经 content_digest
//     复核无损还原
//   * Lossy：有损转换，第 6 段 = "lossy"；重导入被 LossyReimportRejected 拒绝

///|
pub const DPLAYER_JSON_TRANSFORMER_ID : String = "dan_any.transformer.dplayer-json"

///|
#derive(Eq, Debug)
pub struct DplayerJsonTransformer {
  /// 无 dplayer 来源记录的语义转换模式
  embed : @common.DplayerEmbedMode
}

///|
pub fn DplayerJsonTransformer::new() -> Self {
  { embed: @common.DplayerEmbedMode::Embed, }
}

///|
/// 指定无来源记录的语义转换模式（Embed/Lossy）
pub fn DplayerJsonTransformer::with_options(embed : @common.DplayerEmbedMode) -> Self {
  { embed, }
}

///|
pub impl @adapter_api.DanmakuTransformer for DplayerJsonTransformer with fn info(
  self,
) -> @adapter_api.AdapterInfo {
  ignore(self)
  {
    id: DPLAYER_JSON_TRANSFORMER_ID,
    version: DPLAYER_ADAPTER_VERSION,
    platform: "dplayer", carrier: "json", format_version: None, source: None,
  }
}

///|
pub impl @adapter_api.DanmakuTransformer for DplayerJsonTransformer with fn export_bytes(
  self,
  batch : @v3.DanmakuBundle,
) -> Bytes raise {
  let session = DplayerJsonExportSession::new(self, batch)
  match session.step(batch.records.length()) {
    @adapter_api.ExportStep::Done(bytes) => bytes
    @adapter_api.ExportStep::Running(_, _) => Bytes::make(0, b'\x00')
  }
}

///|
/// 分片导出会话：逐条投影到 data 数组，跑完后一次性序列化（JSON 需要先收齐数组）。
pub struct DplayerJsonExportSession {
  batch : @v3.DanmakuBundle
  embed : @common.DplayerEmbedMode
  origin_by_record : Map[String, @v3.OriginRecord]
  mut player_id : String
  rows : Array[@jsonlib.Json]
  mut cursor : Int
  total : Int
}

///|
pub fn DplayerJsonExportSession::new(
  transformer : DplayerJsonTransformer,
  batch : @v3.DanmakuBundle,
) -> DplayerJsonExportSession raise {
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
  {
    batch,
    embed: transformer.embed,
    origin_by_record,
    player_id: "",
    rows: [],
    cursor: 0,
    total: batch.records.length(),
  }
}

///|
pub fn DplayerJsonExportSession::step(
  self : DplayerJsonExportSession,
  budget : Int,
) -> @adapter_api.ExportStep raise {
  let limit = if budget <= 0 {
    self.total
  } else if self.cursor + budget > self.total {
    self.total
  } else {
    self.cursor + budget
  }
  while self.cursor < limit {
    let r = self.batch.records[self.cursor]
    self.cursor = self.cursor + 1
    @progress.report_advance()
    let d = match r.data {
      Some(d) => d
      None => continue
    }
    let origin = self.origin_by_record.get(r.id)
    // ---- 媒体编号（首个带来源媒体的记录）----
    match origin {
      Some(o) =>
        match o.source_media {
          Some(m) =>
            if self.player_id == "" && m.media_id != "" {
              self.player_id = m.media_id
            }
          None => ()
        }
      None => ()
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
    // ---- 时间 ----
    let position_ms = match d.time {
      Some(t) => t.position_ms
      None => 0U
    }
    // ---- 类型（原始值优先，且需与当前语义一致）----
    let placement = match d.appearance {
      Some(a) => a.placement
      None => @v3.PLACEMENT_UNSPECIFIED
    }
    let ext_type : Int? = match origin {
      Some(o) =>
        match @json_ext.read_ext_object(o, @common.DPLAYER_EXT_EXTRA).get("type") {
          Some(@jsonlib.Json::Number(n, ..)) => Some(n.to_int())
          _ => None
        }
      None => None
    }
    let type_val = match ext_type {
      Some(t) =>
        if @common.type_to_placement(t) == placement {
          t
        } else {
          @common.placement_to_type(placement)
        }
      None => @common.placement_to_type(placement)
    }
    // ---- 颜色 ----
    let color : UInt32 = match d.appearance {
      Some(a) =>
        match a.font {
          Some(f) =>
            match f.color_argb {
              Some(c) => c
              None => @common.DPLAYER_DEF_COLOR
            }
          None => @common.DPLAYER_DEF_COLOR
        }
      None => @common.DPLAYER_DEF_COLOR
    }
    // ---- 作者（扩展原始值优先）----
    let ext_author : String? = match origin {
      Some(o) =>
        match @json_ext.read_ext_object(o, @common.DPLAYER_EXT_EXTRA).get("author") {
          Some(@jsonlib.Json::String(s)) => Some(s)
          _ => None
        }
      None => None
    }
    let author = match ext_author {
      Some(a) => a
      None =>
        match d.author {
          Some(aa) =>
            match aa.id {
              Some(id) => id.id
              None => ""
            }
          None => ""
        }
    }
    // ---- 反向转换器段 ----
    let has_dplayer_origin = match origin {
      Some(o) =>
        o.platform == @common.DPLAYER_PLATFORM && o.format == "dplayer.json"
      None => false
    }
    let dan_any_value : String? = if self.embed == @common.DplayerEmbedMode::Pure {
      None
    } else if has_dplayer_origin {
      match origin {
        Some(o) if @common.is_upgrade_lossy(o) => Some(@common.DPLAYER_LOSSY_FLAG)
        _ => None
      }
    } else {
      match self.embed {
        @common.DplayerEmbedMode::Embed => Some(@common.encode_dan_any(r))
        @common.DplayerEmbedMode::Lossy => Some(@common.DPLAYER_LOSSY_FLAG)
        @common.DplayerEmbedMode::Pure => None
      }
    }
    let row : Array[@jsonlib.Json] = [
      json_seconds(position_ms),
      @jsonlib.Json::number(type_val.to_double()),
      @jsonlib.Json::number(color.to_double()),
      @jsonlib.Json::string(author),
      @jsonlib.Json::string(content),
    ]
    match dan_any_value {
      Some(v) => row.push(@jsonlib.Json::string(v))
      None => ()
    }
    self.rows.push(@jsonlib.Json::array(row))
  }
  if self.cursor < self.total {
    return @adapter_api.ExportStep::Running(self.cursor, self.total)
  }
  let root_pairs : Array[(String, @jsonlib.Json)] = []
  if self.embed != @common.DplayerEmbedMode::Pure {
    // ---- 产物客户端信息（根级 dan_any，结构化；core ClientInfo 唯一口径）----
    let info = @common.client_info(
      DPLAYER_JSON_TRANSFORMER_ID,
      DPLAYER_ADAPTER_VERSION,
      self.player_id,
    )
    let info_fields : Array[(String, @jsonlib.Json)] = []
    for pair in info.fields() {
      info_fields.push((pair.0, @jsonlib.Json::string(pair.1)))
    }
    root_pairs.push((@dan_any.DAN_ANY_KEY, @json_ext.jobj(info_fields)))
  }
  root_pairs.push(("code", @jsonlib.Json::number(0.0)))
  root_pairs.push(("data", @jsonlib.Json::array(self.rows)))
  let root = @json_ext.jobj(root_pairs)
  @adapter_api.ExportStep::Done(utf8(root.stringify()))
}


///|
/// 秒数字面量：值 = ms/1000，repr 保留最短十进制原文（"65" 而非 "65.0"，
/// "65.5" 而非 "65.50000000000001"），官方 read 直接把它当秒与 currentTime 比较。
fn json_seconds(ms : UInt32) -> @jsonlib.Json {
  let text = @common.format_seconds(ms)
  @jsonlib.Json::number(ms.to_double() / 1000.0, repr=text)
}

///|
pub fn DplayerJsonExportSession::new_with_config(
  t : DplayerJsonTransformer,
  batch : @v3.DanmakuBundle,
  config : Bytes,
) -> DplayerJsonExportSession raise {
  let policy = @adapter_api.decode_embed_policy_export_option(
    @adapter_api.DanmakuTransformer::info(t).id,
    config,
  )
  let effective = match policy {
    Some(@adapter_api.ExportEmbedPolicy::Lossy) =>
      DplayerJsonTransformer::with_options(@common.DplayerEmbedMode::Lossy)
    Some(@adapter_api.ExportEmbedPolicy::Embed) =>
      DplayerJsonTransformer::with_options(@common.DplayerEmbedMode::Embed)
    Some(@adapter_api.ExportEmbedPolicy::Pure) =>
      DplayerJsonTransformer::with_options(@common.DplayerEmbedMode::Pure)
    None => t
  }
  DplayerJsonExportSession::new(effective, batch)
}

///|
pub impl @adapter_api.DanmakuTransformer for DplayerJsonTransformer with fn export_bytes_with_config(
  self,
  batch : @v3.DanmakuBundle,
  config : Bytes,
) -> Bytes raise {
  let session = DplayerJsonExportSession::new_with_config(self, batch, config)
  match session.step(0) {
    @adapter_api.ExportStep::Done(bytes) => bytes
    @adapter_api.ExportStep::Running(_, _) => Bytes::make(0, b'\x00')
  }
}
