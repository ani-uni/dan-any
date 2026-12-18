// 腾讯视频（Tencent Video / qqlive）弹幕 JSON 导出 Transformer。
//
// v2 无 tencent 导出（`git show main:src/adapters/tencent.ts` 只有 Adapter + Metadata），
// 因此字段序与形态以**官方线上 envelope 为唯一依据**（不是照抄 v2）：
//
// 输出（与官方 `/barrage/segment/{vid}/{segName}` 同构，可直接喂给本适配器）：
//   {"barrage_list":[
//      {"id":"<十进制串>","is_op":0,"head_url":"","time_offset":"61000",
//       "up_count":"0","bubble_head":"","bubble_level":"","bubble_id":"",
//       "rick_type":0,"content_style":"","user_vip_degree":0,"create_time":"...",
//       "content":"...","hot_type":0,"gift_info":null,"share_item":null,
//       "vuid":"","nick":"","data_key":"id=<id>","content_score":0,
//       "show_weight":0,"track_type":0,"show_like_type":0,"report_like_score":0,
//       "relate_sku_info":[],"block_quality_subtype":[],
//       "dan_any"?},
//      ...]}
//
// 字段序照官方实测顺序（v2 的 `TencentBarrage` interface 顺序与线上完全一致）。
// 官方 JSON 的类型约定（实测，务必照抄）：
//   - `id` / `time_offset` / `up_count` / `create_time` 都是**字符串**
//     （id 与 create_time 超 JS 安全整数，官方自己就写成字符串）
//   - `content_style` 是**字符串里套 JSON**
//   - `user_vip_degree` / `show_weight` / `track_type` / `show_like_type` 是数字
//   - `content_score` / `report_like_score` 是浮点数字
//   - `gift_info` / `share_item` 是 null 或子对象
//   - `relate_sku_info` / `block_quality_subtype` 是数组
//
// 规则：
// - 优先从 `tencent.*` 扩展原样回放（完整往返）；缺失时用标准语义合成并保持官方缺省。
// - `content_style`：从 `tencent.color` 回放原始串（含 extras）；否则由 `color_argb`
//   合成 `{"color":"ffffff","gradient_colors":[hex,hex],"position":1}` —— 注意官方渲染
//   只读 gradient_colors[0]，所以合成时**两端都写同一色**（等价纯色），`color` 恒 ffffff
//   （与线上 1689/1689 条观测一致）。
// - `track_type`：从 `tencent.render.track_type` 回放（竖排无法从 Placement 恢复）。
// - `create_time`：从 send_time 回写；无 send_time 时省略该键而不是伪造导入时刻。
// - `dan_any`：反向转换器载体（见下）。
//
// 格式边界（不可表达，非静默）：无字段承载 v3 的 `size_px`/`opacity`/`bold`/`duration_ms`；
// Placement 的 TOP/BOTTOM 无对应字段（协议本身没有顶/底枚举）。
//
// 反向转换器（§22/§23/§27）：
// - 带 tencent 来源（platform="tencent" && format="tencent.json"）且非"载体内嵌还原"
//   → 直接还原，不写 dan_any；其中 v1/v2 升级产物 + 运行时有损 → 强制 dan_any="lossy"
// - 无来源记录 → Embed（默认，hex(DanmakuRecord) 重导入经 digest 复核无损还原）
//   或 Lossy（dan_any="lossy"，重导入被 LossyReimportRejected 拒绝）

///|
pub const TENCENT_JSON_TRANSFORMER_ID : String = "dan_any.transformer.tencent-json"

///|
#derive(Eq, Debug)
pub struct TencentJsonTransformer {
  /// 无 tencent 来源记录的语义转换模式
  embed : @sem.TencentEmbedMode
}

///|
pub fn TencentJsonTransformer::new() -> Self {
  { embed: @sem.TencentEmbedMode::Embed, }
}

///|
pub fn TencentJsonTransformer::with_options(embed : @sem.TencentEmbedMode) -> Self {
  { embed, }
}

///|
pub impl @adapter_api.DanmakuTransformer for TencentJsonTransformer with fn info(
  self,
) -> @adapter_api.AdapterInfo {
  ignore(self)
  {
    id: TENCENT_JSON_TRANSFORMER_ID,
    version: TENCENT_JSON_ADAPTER_VERSION,
    platform: "tencent", carrier: "json", format_version: None, source: None,
  }
}

///|
/// 扩展对象读取（缺失 → 空 Map）
fn ext_obj(o : @v3.OriginRecord, payload_type : String) -> Map[String, @jsonlib.Json] {
  @json_ext.read_ext_object(o, payload_type)
}

///|
/// 扩展对象取原始 JSON 值
fn ext_raw(m : Map[String, @jsonlib.Json], key : String) -> @jsonlib.Json? {
  m.get(key)
}

///|
/// 扩展对象取字符串
fn ext_str(m : Map[String, @jsonlib.Json], key : String) -> String? {
  match m.get(key) {
    Some(@jsonlib.Json::String(s)) => Some(s)
    _ => None
  }
}

///|
/// 扩展对象取 Int64（**不经过 Int 中转**：id 实测 > 2^53）
fn ext_int64(m : Map[String, @jsonlib.Json], key : String) -> Int64? {
  match m.get(key) {
    Some(@jsonlib.Json::Number(n, ..)) =>
      if n >= -9.2233720368547758e18 && n <= 9.2233720368547758e18 {
        Some(n.to_int64())
      } else {
        None
      }
    Some(@jsonlib.Json::String(s)) => @sem.parse_int64_str(s)
    _ => None
  }
}

///|
/// 扩展对象取 Int
fn ext_int(m : Map[String, @jsonlib.Json], key : String) -> Int? {
  match ext_int64(m, key) {
    Some(v) => Some(v.to_int())
    None => None
  }
}

///|
///|
/// 分片导出会话：状态由闭包捕获（游标 + 原始循环的局部变量），每片最多处理 budget 条记录。
pub struct TencentJsonExportSession {
  step_fn : (Int) -> @adapter_api.ExportStep raise
}

///|
pub fn TencentJsonExportSession::new(t : TencentJsonTransformer, batch : @v3.DanmakuBundle) -> TencentJsonExportSession raise {
  TencentJsonExportSession::new_with_state(t, batch)
}

///|
pub fn TencentJsonExportSession::new_with_state(t : TencentJsonTransformer, batch : @v3.DanmakuBundle) -> TencentJsonExportSession raise {

  let origin_by_record : Map[String, @v3.OriginRecord] = Map([])
  for link in batch.origin_links {
    for att in link.origins {
      for o in batch.origins {
        if o.id == att.origin_id && o.platform == @sem.TENCENT_PLATFORM {
          if !origin_by_record.contains(link.record_id) {
            origin_by_record[link.record_id] = o
          }
        }
      }
    }
  }
  let mut media_id = ""
  let items : Array[@jsonlib.Json] = []
  let total = batch.records.length()
  let mut cursor = 0
  let finish = fn() -> Bytes raise {

  let root_pairs : Array[(String, @jsonlib.Json)] = [
    ("barrage_list", @jsonlib.Json::array(items)),
  ]
  if t.embed != @sem.TencentEmbedMode::Pure {
    // ---- 产物客户端信息（根级 dan_any，结构化）----
    let info = @sem.client_info(
      TENCENT_JSON_TRANSFORMER_ID,
      TENCENT_JSON_ADAPTER_VERSION,
      media_id,
    )
    let info_fields : Array[(String, @jsonlib.Json)] = []
    for pair in info.fields() {
      info_fields.push((pair.0, @jsonlib.Json::string(pair.1)))
    }
    root_pairs.push((@dan_any.DAN_ANY_KEY, @json_ext.jobj(info_fields)))
  }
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
    let origin : @v3.OriginRecord? = origin_by_record.get(r.id)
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
    // ---- 各扩展载荷 ----
    let raw = match origin {
      Some(o) => ext_obj(o, @sem.TENCENT_EXT_RAW)
      None => Map([])
    }
    let author = match origin {
      Some(o) => ext_obj(o, @sem.TENCENT_EXT_AUTHOR)
      None => Map([])
    }
    let bubble = match origin {
      Some(o) => ext_obj(o, @sem.TENCENT_EXT_BUBBLE)
      None => Map([])
    }
    let color_ext = match origin {
      Some(o) => ext_obj(o, @sem.TENCENT_EXT_COLOR)
      None => Map([])
    }
    let signals = match origin {
      Some(o) => ext_obj(o, @sem.TENCENT_EXT_SIGNALS)
      None => Map([])
    }
    let render = match origin {
      Some(o) => ext_obj(o, @sem.TENCENT_EXT_RENDER)
      None => Map([])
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
    // ---- 时间（毫秒，官方是字符串）----
    let position_ms = match d.time {
      Some(t) => t.position_ms
      None => 0U
    }
    // ---- id（字符串；来源身份优先，其次数字记录 id）----
    let id_str = match origin {
      Some(o) =>
        match o.source_danmaku {
          Some(sd) if sd.id != "" => sd.id
          _ => if is_all_digits(r.id) { r.id } else { "" }
        }
      None => if is_all_digits(r.id) { r.id } else { "" }
    }
    // ---- 作者 ----
    let vuid = match ext_str(author, "vuid") {
      Some(s) => s
      None => ""
    }
    // ---- 颜色：原始 content_style 串优先；没有原始串时按已存的 gradient/position/
    //      extras 重建；再没有才由 color_argb 合成纯色 ----
    let content_style : String = match ext_str(color_ext, "content_style_raw") {
      Some(s) => s
      None => {
        // 导入侧解析出了内容但没有原始串（跨格式来源）：
        // 用已存的 gradient（含右端）+ position + extras 重建，避免丢双色与配色 ID。
        let pairs : Array[(String, @jsonlib.Json)] = []
        match ext_raw(color_ext, "gradient") {
          Some(g) => pairs.push(("gradient_colors", g))
          None => {
            let cur : UInt32? = match d.appearance {
              Some(a) =>
                match a.font {
                  Some(f) => f.color_argb
                  None => None
                }
              None => None
            }
            match cur {
              Some(c) => {
                let h = @sem.color_to_hex(c)
                pairs.push(
                  (
                    "gradient_colors",
                    @jsonlib.Json::array([
                      @jsonlib.Json::string(h),
                      @jsonlib.Json::string(h),
                    ]),
                  ),
                )
              }
              None => ()
            }
          }
        }
        if pairs.length() == 0 {
          ""
        } else {
          // color 恒为 ffffff（官方线上 1689/1689 条如此，它不是主色）
          pairs.push(("color", @jsonlib.Json::string("ffffff")))
          match ext_int(color_ext, "position") {
            Some(p) => pairs.push(("position", @jsonlib.Json::number(p.to_double())))
            None => pairs.push(("position", @jsonlib.Json::number(1.0)))
          }
          // extras（animationElementUrl / colorConfigId / lowVipDegree 等）
          for key in color_ext.keys() {
            if key == "gradient" ||
              key == "position" ||
              key == "primary" ||
              key == "is_gradient" ||
              key == "content_style_raw" ||
              key == "highlight_color" ||
              key == "colors" {
              continue
            }
            match color_ext.get(key) {
              Some(v) => pairs.push((key, v))
              None => ()
            }
          }
          @json_ext.jobj(pairs).stringify()
        }
      }
    }
    // ---- 官方字段序（照线上实测顺序）----
    let fields : Array[(String, @jsonlib.Json)] = []
    fields.push(("id", @jsonlib.Json::string(id_str)))
    fields.push(("is_op", @jsonlib.Json::number(num_or(raw, "is_op", 0).to_double())))
    fields.push(("head_url", @jsonlib.Json::string(str_or(author, "head_url"))))
    // 时间缺失（导入时已记 FieldLoss）时**不写该键**：写 "0" 会让重导入得到
    // 真实的 position_ms=0，等于伪造时间（2026-11-29 代码审查 I1）。
    match d.time {
      Some(t) =>
        fields.push(
          ("time_offset", @jsonlib.Json::string(t.position_ms.to_int64().to_string())),
        )
      None => ()
    }
    let _ = position_ms
    fields.push(
      ("up_count", @jsonlib.Json::string(num_or(signals, "up_count", 0).to_string())),
    )
    fields.push(("bubble_head", @jsonlib.Json::string(str_or(bubble, "head_pic"))))
    fields.push(("bubble_level", @jsonlib.Json::string(str_or(bubble, "level_pic"))))
    fields.push(("bubble_id", @jsonlib.Json::string(str_or(bubble, "id"))))
    fields.push(
      ("rick_type", @jsonlib.Json::number(num_or(raw, "rich_id_type", 0).to_double())),
    )
    fields.push(("content_style", @jsonlib.Json::string(content_style)))
    fields.push(
      (
        "user_vip_degree",
        @jsonlib.Json::number(num_or(raw, "user_vip_degree", 0).to_double()),
      ),
    )
    // create_time：有 send_time 才写（不伪造导入时刻）
    match d.send_time {
      Some(ts) =>
        fields.push(("create_time", @jsonlib.Json::string(ts.seconds.to_string())))
      None =>
        // 保留原始值（若扩展里有）以维持往返
        match ext_int64(raw, "create_time") {
          Some(v) =>
            fields.push(("create_time", @jsonlib.Json::string(v.to_string())))
          None => fields.push(("create_time", @jsonlib.Json::string("0")))
        }
    }
    fields.push(("content", @jsonlib.Json::string(content)))
    fields.push(("hot_type", @jsonlib.Json::number(num_or(raw, "hot_type", 0).to_double())))
    // gift_info / share_item：子树原样回放；无则 null
    fields.push(("gift_info", sub_or_null(origin, @sem.TENCENT_EXT_GIFT, "gift_info")))
    fields.push(
      ("share_item", sub_or_null(origin, @sem.TENCENT_EXT_SHARE, "share_item")),
    )
    fields.push(("vuid", @jsonlib.Json::string(vuid)))
    fields.push(("nick", @jsonlib.Json::string(str_or(author, "nick"))))
    fields.push(
      (
        "data_key",
        @jsonlib.Json::string(match ext_str(raw, "data_key") {
          Some(s) => s
          None => "id=\{id_str}"
        }),
      ),
    )
    fields.push(
      (
        "content_score",
        @jsonlib.Json::number(float_or(signals, "content_score", 0.0)),
      ),
    )
    fields.push(
      ("show_weight", @jsonlib.Json::number(num_or(signals, "show_weight", 0).to_double())),
    )
    // track_type：从扩展回放（竖排无法从 Placement 恢复）
    fields.push(
      (
        "track_type",
        @jsonlib.Json::number(num_or(render, "track_type", 0).to_double()),
      ),
    )
    fields.push(
      (
        "show_like_type",
        @jsonlib.Json::number(num_or(signals, "show_like_type", 0).to_double()),
      ),
    )
    fields.push(
      (
        "report_like_score",
        @jsonlib.Json::number(float_or(signals, "report_like_score", 0.0)),
      ),
    )
    // relate_sku_info / block_quality_subtype：数组
    fields.push(
      (
        "relate_sku_info",
        sub_or_empty_array(origin, @sem.TENCENT_EXT_SKU, "relate_sku_info"),
      ),
    )
    fields.push(
      (
        "block_quality_subtype",
        match ext_raw(raw, "block_quality_subtype") {
          Some(@jsonlib.Json::Array(a)) => @jsonlib.Json::array(a)
          _ => @jsonlib.Json::array([])
        },
      ),
    )
    // ---- 其余专用载荷里的键（导入时收进了各载荷，导出必须逐个回放）----
    // 2026-11-29 代码审查 I2：这些键由 is_modeled_key 排除出 raw 兜底，
    // 若导出侧不显式回放就会静默丢失（实测 qq_head_url/back_pic/back_color/
    // highlight_color/priority/hold_time/content_type/first_tag 全部丢失）。
    for pair in [
      ("qq_head_url", author, "qq_head_url"),
      ("uin", author, "uin"),
      ("danmu_back_pic", bubble, "back_pic"),
      ("danmu_back_color", bubble, "back_color"),
      ("highlight_color", color_ext, "highlight_color"),
      ("priority", render, "priority"),
      ("hold_time", render, "hold_time"),
      ("content_type", render, "content_type"),
      ("first_tag", render, "first_tag"),
    ] {
      match ext_raw(pair.1, pair.2) {
        Some(v) => fields.push((pair.0, v))
        None => ()
      }
    }
    // ---- tencent.raw 里尚未回放的键（前向兼容）----
    for key in raw.keys() {
      if is_emitted_key(key) {
        continue
      }
      match raw.get(key) {
        Some(v) => fields.push((key, v))
        None => ()
      }
    }
    // ---- 反向转换器 dan_any 载体 ----
    let has_tencent_origin = match origin {
      Some(o) =>
        o.platform == @sem.TENCENT_PLATFORM &&
        o.format == "tencent.json" &&
        !o.extensions.any(e => e.payload_type == @sem.TENCENT_EXT_RESTORED)
      None => false
    }
    let dan_any_value : @jsonlib.Json? = if t.embed == @sem.TencentEmbedMode::Pure {
      None
    } else if has_tencent_origin {
      match origin {
        Some(o) if @sem.is_upgrade_lossy(o) =>
          Some(@jsonlib.Json::string(@sem.TENCENT_LOSSY_FLAG))
        _ => None
      }
    } else {
      match t.embed {
        @sem.TencentEmbedMode::Embed =>
          Some(@jsonlib.Json::string(@sem.encode_dan_any(r)))
        @sem.TencentEmbedMode::Lossy =>
          Some(@jsonlib.Json::string(@sem.TENCENT_LOSSY_FLAG))
        @sem.TencentEmbedMode::Pure => None
      }
    }
    match dan_any_value {
      Some(v) => fields.push((@sem.TENCENT_DAN_ANY_FIELD, v))
      None => ()
    }
    items.push(@json_ext.jobj(fields))
    }
    if cursor < total {
      return @adapter_api.ExportStep::Running(cursor, total)
    }
    @adapter_api.ExportStep::Done(finish())
  }
  { step_fn, }
}

///|
pub fn TencentJsonExportSession::step(
  self : TencentJsonExportSession,
  budget : Int,
) -> @adapter_api.ExportStep raise {
  (self.step_fn)(budget)
}

pub impl @adapter_api.DanmakuTransformer for TencentJsonTransformer with fn export_bytes(
  self,
  batch : @v3.DanmakuBundle,
) -> Bytes raise {
  let session = TencentJsonExportSession::new(self, batch)
  match session.step(0) {
    @adapter_api.ExportStep::Done(bytes) => bytes
    @adapter_api.ExportStep::Running(_, _) => Bytes::make(0, b'\x00')
  }}

///|
/// 扩展对象里取数字（缺省 dflt）
fn num_or(m : Map[String, @jsonlib.Json], key : String, dflt : Int) -> Int {
  match m.get(key) {
    Some(@jsonlib.Json::Number(n, ..)) => n.to_int()
    Some(@jsonlib.Json::String(s)) =>
      match @sem.parse_int64_str(s) {
        Some(v) => v.to_int()
        None => dflt
      }
    _ => dflt
  }
}

///|
/// 扩展对象里取浮点（缺省 dflt）
fn float_or(m : Map[String, @jsonlib.Json], key : String, dflt : Double) -> Double {
  match m.get(key) {
    Some(@jsonlib.Json::Number(n, ..)) => n
    _ => dflt
  }
}

///|
/// 扩展对象里取字符串（缺省空串）
fn str_or(m : Map[String, @jsonlib.Json], key : String) -> String {
  match m.get(key) {
    Some(@jsonlib.Json::String(s)) => s
    _ => ""
  }
}

///|
/// 子树原样回放；无该扩展或无该键 → JSON null
fn sub_or_null(
  origin : @v3.OriginRecord?,
  payload_type : String,
  key : String,
) -> @jsonlib.Json {
  match origin {
    Some(o) => {
      let m = ext_obj(o, payload_type)
      match m.get(key) {
        Some(v) => v
        None => @jsonlib.Json::null()
      }
    }
    None => @jsonlib.Json::null()
  }
}

///|
/// 子树数组原样回放；无该扩展或无该键 → 空数组
fn sub_or_empty_array(
  origin : @v3.OriginRecord?,
  payload_type : String,
  key : String,
) -> @jsonlib.Json {
  match origin {
    Some(o) => {
      let m = ext_obj(o, payload_type)
      match m.get(key) {
        Some(@jsonlib.Json::Array(a)) => @jsonlib.Json::array(a)
        _ => @jsonlib.Json::array([])
      }
    }
    None => @jsonlib.Json::array([])
  }
}

///|
/// 已在前面的专用分支回放过的 raw 键（避免兜底循环重复写出）。
///
/// `id` 必须在列：`@json_ext.jobj` 底层是 Map，若 raw 的原始 `id` 覆盖了上面
/// 由 source_danmaku 算出的值，就会绕过"官方字符串形态"的约定。
fn is_emitted_key(key : String) -> Bool {
  match key {
    "id" | "is_op" | "rich_id_type" | "user_vip_degree" | "create_time" | "hot_type" |
    "data_key" | "block_quality_subtype" | "vuid" => true
    _ => false
  }
}

///|
fn is_all_digits(s : String) -> Bool {
  if s.is_empty() {
    return false
  }
  let mut ok = true
  for i = 0; i < s.length(); i = i + 1 {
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
pub fn TencentJsonExportSession::new_with_config(
  t : TencentJsonTransformer,
  batch : @v3.DanmakuBundle,
  config : Bytes,
) -> TencentJsonExportSession raise {
  let policy = @adapter_api.decode_embed_policy_export_option(
    @adapter_api.DanmakuTransformer::info(t).id,
    config,
  )
  let effective = match policy {
    Some(@adapter_api.ExportEmbedPolicy::Lossy) =>
      TencentJsonTransformer::with_options(@sem.TencentEmbedMode::Lossy)
    Some(@adapter_api.ExportEmbedPolicy::Embed) =>
      TencentJsonTransformer::with_options(@sem.TencentEmbedMode::Embed)
    Some(@adapter_api.ExportEmbedPolicy::Pure) =>
      TencentJsonTransformer::with_options(@sem.TencentEmbedMode::Pure)
    None => t
  }
  TencentJsonExportSession::new(effective, batch)
}

///|
pub impl @adapter_api.DanmakuTransformer for TencentJsonTransformer with fn export_bytes_with_config(
  self,
  batch : @v3.DanmakuBundle,
  config : Bytes,
) -> Bytes raise {
  let session = TencentJsonExportSession::new_with_config(self, batch, config)
  match session.step(0) {
    @adapter_api.ExportStep::Done(bytes) => bytes
    @adapter_api.ExportStep::Running(_, _) => Bytes::make(0, b'\x00')
  }
}
