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
#derive(Eq, Show)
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
  {
    id: DPLAYER_JSON_TRANSFORMER_ID,
    version: DPLAYER_ADAPTER_VERSION,
    format: "dplayer.json",
  }
}

///|
/// 读取 dplayer 扩展 JSON 对象（缺失/解析失败容忍 → 空对象）
fn read_ext_object(o : @v3.OriginRecord, payload_type : String) -> Map[String, @json.Json] {
  let mut found : Map[String, @json.Json] = Map::new()
  for e in o.extensions {
    if e.payload_type == payload_type {
      let r : Result[Unit, Error] = try {
        match @json.parse(@utf8.decode(e.data.clamped_view())) {
          @json.Json::Object(m) => found = m
          _ => ()
        }
        Ok(())
      } catch {
        _ => Ok(())
      }
      let _ = r
    }
  }
  found
}

///|
pub impl @adapter_api.DanmakuTransformer for DplayerJsonTransformer with fn export_bytes(
  self,
  batch : @v3.ImportBatch,
) -> Bytes raise {
  // record_id → origin
  let origin_by_record : Map[String, @v3.OriginRecord] = Map::new()
  for link in batch.origin_links {
    for att in link.origins {
      for o in batch.origins {
        if o.id == att.origin_id {
          origin_by_record[link.record_id] = o
        }
      }
    }
  }
  let mut player_id = ""
  let rows : Array[@json.Json] = []
  for r in batch.records {
    let d = match r.data {
      Some(d) => d
      None => continue
    }
    let origin = origin_by_record.get(r.id)
    // ---- 媒体编号（首个带来源媒体的记录）----
    match origin {
      Some(o) =>
        match o.source_media {
          Some(m) =>
            if player_id == "" && m.media_id != "" {
              player_id = m.media_id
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
        match read_ext_object(o, @common.DPLAYER_EXT_EXTRA).get("type") {
          Some(@json.Json::Number(n, ..)) => Some(n.to_int())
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
        match read_ext_object(o, @common.DPLAYER_EXT_EXTRA).get("author") {
          Some(@json.Json::String(s)) => Some(s)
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
    let dan_any_value : String? = if has_dplayer_origin {
      match origin {
        Some(o) if @common.is_upgrade_lossy(o) => Some(@common.DPLAYER_LOSSY_FLAG)
        _ => None
      }
    } else {
      match self.embed {
        @common.DplayerEmbedMode::Embed => Some(@common.encode_dan_any(r))
        @common.DplayerEmbedMode::Lossy => Some(@common.DPLAYER_LOSSY_FLAG)
      }
    }
    let row : Array[@json.Json] = [
      json_seconds(position_ms),
      @json.Json::number(type_val.to_double()),
      @json.Json::number(color.to_double()),
      @json.Json::string(author),
      @json.Json::string(content),
    ]
    match dan_any_value {
      Some(v) => row.push(@json.Json::string(v))
      None => ()
    }
    rows.push(@json.Json::array(row))
  }
  // ---- 产物客户端信息（根级 dan_any，结构化；core ClientInfo 唯一口径）----
  let info = @common.client_info(
    DPLAYER_JSON_TRANSFORMER_ID,
    DPLAYER_ADAPTER_VERSION,
    player_id,
  )
  let info_fields : Array[(String, @json.Json)] = []
  for pair in info.fields() {
    info_fields.push((pair.0, @json.Json::string(pair.1)))
  }
  let root = jobj([
    (@dan_any.DAN_ANY_KEY, jobj(info_fields)),
    ("code", @json.Json::number(0.0)),
    ("data", @json.Json::array(rows)),
  ])
  utf8(root.stringify())
}

///|
/// 秒数字面量：值 = ms/1000，repr 保留最短十进制原文（"65" 而非 "65.0"，
/// "65.5" 而非 "65.50000000000001"），官方 read 直接把它当秒与 currentTime 比较。
fn json_seconds(ms : UInt32) -> @json.Json {
  let text = @common.format_seconds(ms)
  @json.Json::number(ms.to_double() / 1000.0, repr=text)
}