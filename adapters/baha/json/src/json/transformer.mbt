// Baha 動畫瘋弹幕 JSON 导出 Transformer（v2 BahaTransformer 字段序对齐）。
//
// 输出：
//   {"danuni":{"meassage":"Converted by dan-any!","version":"moonbit dan-any v3 (<id>/<ver>)",
//              "data":"<media_id>"},
//    "data":{"danmu":[{"sn":S,"text":"..","time":T,"color":"#RRGGBB","size":0|1|2,
//                      "position":0|1|2,"userid":".."[,"dan_any":".."]}],
//            "totalCount":N}}
//
// 规则（对齐 v2 BahaTransformer，差异见下）：
// - 字段序：sn、text、time、color、size、position、userid（v2 字面量顺序）。
// - sn：优先 baha.extra 扩展原始值；否则记录 id 为纯数字时用之；否则 0（v2
//   `d.extra?.baha?.sn ?? 0`）。
// - time：position_ms → 100ms 单位，最近舍入半值远离零（v2 `~~(ms/100)` 截断；
//   用户 2026-11-28 定案改为舍入，最大量化误差 99ms → 50ms）。
// - color：恒 "#"+6 位大写 hex（v2 未补零输出 "#FF"/"#0"，属缺陷；用户定案修复）。
//   baha.raw_color 扩展只作原始证据保留（畸形原串不参与导出），导出统一重新格式化，
//   保证产物对下游解析器始终合法；因此畸形颜色行导出会与原文不同（导入时已记 PARTIAL）。
// - size：优先 baha.extra 扩展原始枚举（与当前字号归类一致，或属 0/1/2 之外的野生值时）；
//   否则按 v2 阈值 fontsize_to_size（<=18→0、<=25→1、其余→2）。
// - position：优先 baha.origin_position 扩展原始值（与当前 Placement 一致时）；
//   否则 placement_to_position（Top→1、Bottom→2、其余→0）。
// - userid：优先 baha.extra 扩展原始值；否则 Author.id（v3 身份无 @domain 后缀）。
// - totalCount：**恒为本次导出的真实条数**（`danmu` 数组长度，对齐 v2
//   udanmakus.length）。官方源的 3001 条硬上限只描述官方服务端行为，dan-any
//   产物不受其约束——导出多少条就报多少条（用户 2026-11-28 定案）。
// - 产物客户端信息：根级 dan_any 键，结构化字段（定义见 core/dan-any-core/src/dan_any/client.mbt）
//   （plan §24 dan-any 品牌口径）。
// - 格式边界（不可表达，非静默）：send_time 不进导出；SCROLL_LTR 折叠为 0
//   （Baha 无逆向弹幕）；TAG_ADVANCED/Native 内容按文本原样发（Baha 无高级弹幕表示）。
//
// 反向转换器（2026-11-28 定案，对齐 §22/§23）：
// - 带 baha 来源元信息（OriginRecord.format="baha.json"）→ 直接还原（无 dan_any 字段）；
//   其中 v1/v2 升级产物 + 运行时检出有损（is_upgrade_lossy）→ 强制 dan_any="lossy"
// - 无来源记录 → 语义转换：
//   * Embed（默认）：danmu.dan_any = hex(序列化 DanmakuRecord)，重导入经
//     content_digest 复核无损还原
//   * Lossy：有损转换，dan_any="lossy" 显式标记；重导入被 LossyReimportRejected 拒绝

///|
pub const BAHA_JSON_TRANSFORMER_ID : String = "dan_any.transformer.baha-json"

///|
#derive(Eq, Debug)
pub struct BahaJsonTransformer {
  /// 无 baha 来源记录的语义转换模式（默认 Embed=内嵌标准弹幕无损还原；
  /// Lossy=有损转换，产物带 dan_any="lossy" 标记，重导入被拒绝）
  embed : @common.BahaEmbedMode
}

///|
pub fn BahaJsonTransformer::new() -> Self {
  { embed: @common.BahaEmbedMode::Embed, }
}

///|
/// 指定无来源记录的语义转换模式（Embed/Lossy）
pub fn BahaJsonTransformer::with_options(embed : @common.BahaEmbedMode) -> Self {
  { embed, }
}

///|
pub impl @adapter_api.DanmakuTransformer for BahaJsonTransformer with fn info(
  self,
) -> @adapter_api.AdapterInfo {
  ignore(self)
  {
    id: BAHA_JSON_TRANSFORMER_ID,
    version: BAHA_ADAPTER_VERSION,
    platform: "baha", carrier: "json", format_version: None, source: None,
  }
}

///|
/// 扩展数值读取（容忍数值与数字字符串）
fn ext_int(m : Map[String, @jsonlib.Json], key : String) -> Int? {
  match m.get(key) {
    Some(@jsonlib.Json::Number(n, ..)) => Some(n.to_int())
    Some(@jsonlib.Json::String(s)) =>
      match @common.parse_int64_str(s) {
        Some(v) => Some(v.to_int())
        None => None
      }
    _ => None
  }
}

///|
///|
/// 分片导出会话：状态由闭包捕获（游标 + 原始循环的局部变量），每片最多处理 budget 条记录。
pub struct BahaJsonExportSession {
  step_fn : (Int) -> @adapter_api.ExportStep raise
}

///|
pub fn BahaJsonExportSession::new(t : BahaJsonTransformer, batch : @v3.DanmakuBundle) -> BahaJsonExportSession raise {
  BahaJsonExportSession::new_with_state(t, batch)
}

///|
pub fn BahaJsonExportSession::new_with_state(t : BahaJsonTransformer, batch : @v3.DanmakuBundle) -> BahaJsonExportSession raise {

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
  let mut media_id = ""
  let danmu : Array[@jsonlib.Json] = []
  let total = batch.records.length()
  let mut cursor = 0
  let finish = fn() -> Bytes raise {

  let data = @json_ext.jobj([
    ("danmu", @jsonlib.Json::array(danmu)),
    ("totalCount", @jsonlib.Json::number(danmu.length().to_double())),
  ])
  let root_pairs : Array[(String, @jsonlib.Json)] = []
  if t.embed != @common.BahaEmbedMode::Pure {
    // ---- 产物客户端信息（根级 dan_any，结构化；core ClientInfo 唯一口径）----
    let info = @common.client_info(
      BAHA_JSON_TRANSFORMER_ID,
      BAHA_ADAPTER_VERSION,
      media_id,
    )
    let info_fields : Array[(String, @jsonlib.Json)] = []
    for pair in info.fields() {
      info_fields.push((pair.0, @jsonlib.Json::string(pair.1)))
    }
    root_pairs.push((@dan_any.DAN_ANY_KEY, @json_ext.jobj(info_fields)))
  }
  root_pairs.push(("data", data))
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
    // ---- 媒体编号（首个带来源媒体的记录）----
    match origin {
      Some(o) =>
        match o.source_media {
          Some(m) =>
            if media_id == "" && m.media_id != "" {
              media_id = m.media_id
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
          @v3.DanmakuContent_Body::RichText(_) => ""
          @v3.DanmakuContent_Body::NotSet => ""
        }
      None => ""
    }
    // ---- 时间（毫秒 → 100ms，最近舍入）----
    let progress_ms = match d.time {
      Some(t) => t.position_ms
      None => 0U
    }
    let time_units = @common.ms_to_time_units(progress_ms)
    // ---- 颜色 ----
    let color_argb : UInt32? = match d.appearance {
      Some(a) =>
        match a.font {
          Some(f) => f.color_argb
          None => None
        }
      None => None
    }
    let color = match color_argb {
      Some(v) => @common.format_hex_color(v)
      None => @common.format_hex_color(@common.BAHA_DEF_COLOR)
    }
    // ---- Placement → position（原始值优先，但需与当前语义一致）----
    let placement = match d.appearance {
      Some(a) => a.placement
      None => @v3.PLACEMENT_UNSPECIFIED
    }
    let ext_position : Int? = match origin {
      Some(o) => ext_int(@json_ext.read_ext_object(o, @common.BAHA_EXT_ORIGIN_POSITION), "position")
      None => None
    }
    let position = match ext_position {
      Some(p) =>
        // 原始值与当前语义一致才采用（Editor 改过位置时以标准语义为准）
        if @common.position_to_placement(p) == Some(placement) {
          p
        } else {
          @common.placement_to_position(placement)
        }
      None => @common.placement_to_position(placement)
    }
    // ---- 字号（原始枚举优先，同样做一致性检查）----
    let fontsize : UInt32? = match d.appearance {
      Some(a) =>
        match a.font {
          Some(f) => f.size_px
          None => None
        }
      None => None
    }
    let current_size = @common.fontsize_to_size(match fontsize {
      Some(v) => v
      None => @common.BAHA_DEF_FONTSIZE
    })
    let ext_size : Int? = match origin {
      Some(o) => ext_int(@json_ext.read_ext_object(o, @common.BAHA_EXT_EXTRA), "size")
      None => None
    }
    let size = match ext_size {
      Some(s) =>
        // 原始 size 与当前字号归类一致才采用（恢复 v2 原始枚举，含越界野生值）
        if @common.size_to_fontsize(s) == fontsize || (s < 0 || s > 2) {
          s
        } else {
          current_size
        }
      None => current_size
    }
    // ---- sn / userid（扩展原始值优先）----
    let extra = match origin {
      Some(o) => @json_ext.read_ext_object(o, @common.BAHA_EXT_EXTRA)
      None => Map([])
    }
    let ext_sn = ext_int(extra, "sn")
    let sn : Int = match ext_sn {
      Some(v) if v > 0 => v
      _ =>
        // v2 回退 0；v3 额外：记录 id 为纯数字时直接用作 sn（cid 同策略）
        if is_all_digits(r.id) {
          match @common.parse_int64_str(r.id) {
            Some(v) => v.to_int()
            None => 0
          }
        } else {
          0
        }
    }
    let ext_userid : String? = match extra.get("userid") {
      Some(@jsonlib.Json::String(s)) => Some(s)
      _ => None
    }
    let userid = match ext_userid {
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
    // ---- 反向转换器 dan_any 字段 ----
    let has_baha_origin = match origin {
      Some(o) => o.platform == @common.BAHA_PLATFORM && o.format == "baha.json"
      None => false
    }
    let dan_any_value : @jsonlib.Json? = if t.embed == @common.BahaEmbedMode::Pure {
      None
    } else if has_baha_origin {
      match origin {
        Some(o) if @common.is_upgrade_lossy(o) => Some(@jsonlib.Json::string("lossy"))
        _ => None
      }
    } else {
      match t.embed {
        @common.BahaEmbedMode::Embed => Some(@jsonlib.Json::string(@common.encode_dan_any(r)))
        @common.BahaEmbedMode::Lossy => Some(@jsonlib.Json::string("lossy"))
        @common.BahaEmbedMode::Pure => None
      }
    }
    let fields : Array[(String, @jsonlib.Json)] = [
      ("sn", @jsonlib.Json::number(sn.to_double())),
      ("text", @jsonlib.Json::string(content)),
      ("time", @jsonlib.Json::number(time_units.to_double())),
      ("color", @jsonlib.Json::string(color)),
      ("size", @jsonlib.Json::number(size.to_double())),
      ("position", @jsonlib.Json::number(position.to_double())),
      ("userid", @jsonlib.Json::string(userid)),
    ]
    match dan_any_value {
      Some(v) => fields.push((@common.BAHA_DAN_ANY_FIELD, v))
      None => ()
    }
    danmu.push(@json_ext.jobj(fields))
    }
    if cursor < total {
      return @adapter_api.ExportStep::Running(cursor, total)
    }
    @adapter_api.ExportStep::Done(finish())
  }
  { step_fn, }
}

///|
pub fn BahaJsonExportSession::step(
  self : BahaJsonExportSession,
  budget : Int,
) -> @adapter_api.ExportStep raise {
  (self.step_fn)(budget)
}

pub impl @adapter_api.DanmakuTransformer for BahaJsonTransformer with fn export_bytes(
  self,
  batch : @v3.DanmakuBundle,
) -> Bytes raise {
  let session = BahaJsonExportSession::new(self, batch)
  match session.step(0) {
    @adapter_api.ExportStep::Done(bytes) => bytes
    @adapter_api.ExportStep::Running(_, _) => Bytes::make(0, b'\x00')
  }}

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
pub fn BahaJsonExportSession::new_with_config(
  t : BahaJsonTransformer,
  batch : @v3.DanmakuBundle,
  config : Bytes,
) -> BahaJsonExportSession raise {
  let policy = @adapter_api.decode_embed_policy_export_option(
    @adapter_api.DanmakuTransformer::info(t).id,
    config,
  )
  let effective = match policy {
    Some(@adapter_api.ExportEmbedPolicy::Lossy) =>
      BahaJsonTransformer::with_options(@common.BahaEmbedMode::Lossy)
    Some(@adapter_api.ExportEmbedPolicy::Embed) =>
      BahaJsonTransformer::with_options(@common.BahaEmbedMode::Embed)
    Some(@adapter_api.ExportEmbedPolicy::Pure) =>
      BahaJsonTransformer::with_options(@common.BahaEmbedMode::Pure)
    None => t
  }
  BahaJsonExportSession::new(effective, batch)
}

///|
pub impl @adapter_api.DanmakuTransformer for BahaJsonTransformer with fn export_bytes_with_config(
  self,
  batch : @v3.DanmakuBundle,
  config : Bytes,
) -> Bytes raise {
  let session = BahaJsonExportSession::new_with_config(self, batch, config)
  match session.step(0) {
    @adapter_api.ExportStep::Done(bytes) => bytes
    @adapter_api.ExportStep::Running(_, _) => Bytes::make(0, b'\x00')
  }
}
