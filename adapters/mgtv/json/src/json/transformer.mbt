// 芒果TV（MGTV）弹幕 JSON 导出 Transformer（v2 无导出实现，本文件为 v3 新增）。
//
// v2 只有导入方向（`git show main:src/adapters/mgtv.ts` 里没有 Transformer），
// 因此本文件的字段序与形态以**官方线上 envelope 为唯一依据**（不是照抄 v2）：
//
// 输出（与服务端 cdn/opbarrage 同构，可直接喂给本适配器或其他客户端）：
//   {"status":0,
//    "msg":"",
//    "seq":"",
//    "data":{"next":<末条时间+60000>,"interval":60,"total":N,
//            "items":[{"id":<ids 可解析时>,"ids":"..","type":T,"uid":U,"uuid":"..",
//                      "content":"..","time":MS,
//                      "uname"?,"avatar"?,"v2_color"?,"v2_position"?,
//                      "v2_up_count"?,"v2_background"?,"v2_hovering"?,
//                      "up_out"?,"medalId"?,"typeData"?,"canvasImg"?,
//                      "flag"?,"themeId"?,"badgeBg"?,"badgeIcon"?,"badgeTitle"?,
//                      "voice_url"?,"medal_level"?,
//                      "dan_any"?}],
//           },
//    "dan_any":{<产物客户端信息>}}
//
// 规则：
// - **字段序**：官方 item 的常见顺序 id → ids → type → uid → uuid → content → time，
//   其余可选字段按扩展载荷里的原始键序追加；未知键不丢弃（能从 mgtv.raw 回放）。
// - `id`：仅当 `ids` 是纯数字且不超过 2^53 时才写成 JSON 数字（超 2^53 会让 JS 客户端
//   损精度，官方 CDN 自己也这么写，但我们不发会失真的值）；否则省略。
// - `time`：position_ms 直取（单位已是毫秒）。
// - `v2_position`：优先扩展原始值（与当前 Placement 一致时）；否则 placement_to_position。
//   恒写（官方缺省即滚动，写 0 与省略等价但更明确）。
// - `v2_color`：优先扩展原始双端（完整往返渐变）；否则由 color_argb 合成纯色
//   （color_right 用与官方一致的 `{-1,-1,-1}` 哨兵）。
// - `type`：优先扩展原始值（含负数本地镜像）；否则按 Tag 反推（TAG_ADVANCED→NORMAL 会
//   丢特效语义，所以只作兜底并记损失）。
// - `dan_any`：反向转换器载体（见下）。
//
// 格式边界（不可表达，非静默）：
// - `send_time` 不进导出（格式无该字段）——由调用方在 ConversionReport 里记。
// - `mgtv.doc` 的 `status`/`msg` 恒写 0/""，`next`/`total` 按本次导出内容重算
//   （它们是分页游标与条数，不是可搬运常量）；`interval`/`seq` 从来源 `mgtv.doc`
//   回放，仅当来源没有该载荷时才退回官方缺省 60/""。
// - 内容为 `time: None`（导入时已记 FieldLoss）的记录导出为 `time: 0`。
// - `size_px`/`opacity`/`bold` 不进导出（格式无这些字段）。
// - SCROLL_LTR 折叠为 v2_position=0（芒果无逆向弹幕）。
// - RichText/NotSet 内容按空串发（格式只有纯文本/原生两种）。
//
// 反向转换器（§22/§23）：
// - 带 mgtv 来源元信息（platform="mgtv" && format="mgtv.json"）→ 直接还原，无 dan_any；
//   其中 v1/v2 升级产物 + 运行时检出有损（is_upgrade_lossy）→ 强制 dan_any="lossy"
// - 无来源记录 → 语义转换：
//   * Embed（默认）：dan_any = hex(DanmakuRecord)，重导入经 content_digest 复核无损还原
//   * Lossy：dan_any="lossy" 显式标记；重导入被 LossyReimportRejected 拒绝

///|
pub const MGTV_JSON_TRANSFORMER_ID : String = "dan_any.transformer.mgtv-json"

///|
/// 官方分片粒度（getctlbarrage.data.interval 实测恒为 60，单位秒）
const MGTV_SEGMENT_SECONDS : Int = 60

///|
#derive(Eq, Debug)
pub struct MgtvJsonTransformer {
  /// 无 mgtv 来源记录的语义转换模式（默认 Embed=内嵌标准弹幕无损还原；
  /// Lossy=有损转换，产物带 dan_any="lossy" 标记，重导入被拒绝）
  embed : @sem.MgtvEmbedMode
}

///|
pub fn MgtvJsonTransformer::new() -> Self {
  { embed: @sem.MgtvEmbedMode::Embed, }
}

///|
/// 指定无来源记录的语义转换模式（Embed/Lossy）
pub fn MgtvJsonTransformer::with_options(embed : @sem.MgtvEmbedMode) -> Self {
  { embed, }
}

///|
pub impl @adapter_api.DanmakuTransformer for MgtvJsonTransformer with fn info(
  self,
) -> @adapter_api.AdapterInfo {
  ignore(self)
  {
    id: MGTV_JSON_TRANSFORMER_ID,
    version: MGTV_ADAPTER_VERSION,
    platform: "mgtv", carrier: "json", format_version: None, source: None,
  }
}

///|
/// 扩展对象读取（缺失 → 空 Map）
fn ext_obj(o : @v3.OriginRecord, payload_type : String) -> Map[String, @jsonlib.Json] {
  @json_ext.read_ext_object(o, payload_type)
}

///|
/// 从扩展对象取原始 JSON 值（用于原样回放；类型不限）
fn ext_raw(m : Map[String, @jsonlib.Json], key : String) -> @jsonlib.Json? {
  m.get(key)
}

///|
/// 从扩展对象取整数（容忍数值与数字字符串）
fn ext_int(m : Map[String, @jsonlib.Json], key : String) -> Int? {
  match m.get(key) {
    Some(@jsonlib.Json::Number(n, ..)) => Some(n.to_int())
    Some(@jsonlib.Json::String(s)) =>
      match @sem.parse_int64_str(s) {
        Some(v) => Some(v.to_int())
        None => None
      }
    _ => None
  }
}

///|
/// 从扩展对象取 Int64（**不经过 Int 中转**）。
/// 芒果 `uid` 实测 183/342 条超过 2^31-1（如 3460861657），`id` 全部超过 2^53。
/// `Int64::to_int` / `Double::to_int` 都是截断到低 32 位（回绕，不是饱和），
/// 用 `ext_int` 取这些字段会把 3460861657 变成 -834105639，静默毁掉身份。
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
/// 从扩展对象取字符串
fn ext_str(m : Map[String, @jsonlib.Json], key : String) -> String? {
  match m.get(key) {
    Some(@jsonlib.Json::String(s)) => Some(s)
    _ => None
  }
}


///|
/// JSON 的 {r,g,b} → (r,g,b)；三通道全 -1 视为"无右端"，返回 None。
fn json_rgb_of(jv : @jsonlib.Json) -> (Int, Int, Int)? {
  match jv {
    @jsonlib.Json::Object(m) => {
      let get = fn(k : String) -> Int? {
        match m.get(k) {
          Some(@jsonlib.Json::Number(n, ..)) => Some(n.to_int())
          _ => None
        }
      }
      match (get("r"), get("g"), get("b")) {
        (Some(r), Some(g), Some(b)) =>
          if r == -1 && g == -1 && b == -1 {
            None
          } else {
            Some((r, g, b))
          }
        _ => None
      }
    }
    _ => None
  }
}

///|
/// 标准 ARGB → (r,g,b)
fn argb_rgb(argb : UInt32) -> (Int, Int, Int) {
  (
    ((argb >> 16) & 0xFF).reinterpret_as_int(),
    ((argb >> 8) & 0xFF).reinterpret_as_int(),
    (argb & 0xFF).reinterpret_as_int(),
  )
}

///|
///|
/// 分片导出会话：状态由闭包捕获（游标 + 原始循环的局部变量），每片最多处理 budget 条记录。
pub struct MgtvJsonExportSession {
  step_fn : (Int) -> @adapter_api.ExportStep raise
}

///|
pub fn MgtvJsonExportSession::new(t : MgtvJsonTransformer, batch : @v3.DanmakuBundle) -> MgtvJsonExportSession raise {
  MgtvJsonExportSession::new_with_state(t, batch)
}

///|
pub fn MgtvJsonExportSession::new_with_state(t : MgtvJsonTransformer, batch : @v3.DanmakuBundle) -> MgtvJsonExportSession raise {

  // record_id → origin（一条记录可能有多来源，取第一条 mgtv 来源）
  let origin_by_record : Map[String, @v3.OriginRecord] = Map([])
  for link in batch.origin_links {
    for att in link.origins {
      for o in batch.origins {
        if o.id == att.origin_id && o.platform == @sem.MGTV_PLATFORM {
          if !origin_by_record.contains(link.record_id) {
            origin_by_record[link.record_id] = o
          }
        }
      }
    }
  }
  let mut media_id = ""
  // 段级文档元数据（interval/seq 从来源 mgtv.doc 回放；next/total 按本次导出的真实
  // 内容重算——它们是分页游标与条数，不是可搬运的常量）
  let mut doc_interval : Int64? = None
  let mut doc_seq : String? = None
  // 用 UInt32 全程：position_ms 是 UInt32（上限约 49.7 天），经 Int 中转会把
  // >2^31-1 ms（约 24.8 天）读成负数，导致 next 计算错误。
  let mut max_time_ms : UInt32 = 0U
  let items : Array[@jsonlib.Json] = []
  let total = batch.records.length()
  let mut cursor = 0
  let finish = fn() -> Bytes raise {

  let info_fields : Array[(String, @jsonlib.Json)] = []
  if t.embed != @sem.MgtvEmbedMode::Pure {
    // ---- 产物客户端信息（根级 dan_any，结构化；core ClientInfo 唯一口径）----
    let info = @sem.client_info(
      MGTV_JSON_TRANSFORMER_ID,
      MGTV_ADAPTER_VERSION,
      media_id,
    )
    for pair in info.fields() {
      info_fields.push((pair.0, @jsonlib.Json::string(pair.1)))
    }
  }
  // ---- 信封（与服务端 cdn/opbarrage 同构）----
  let next_ms = max_time_ms.to_int64() + (MGTV_SEGMENT_SECONDS * 1000).to_int64()
  let interval = match doc_interval {
    Some(v) => v
    // 来源无 mgtv.doc（如纯内嵌记录）时的官方缺省：getctlbarrage.data.interval 实测恒 60
    None => MGTV_SEGMENT_SECONDS.to_int64()
  }
  let data = @json_ext.jobj([
    ("next", @jsonlib.Json::number(next_ms.to_double())),
    ("interval", @jsonlib.Json::number(interval.to_double())),
    ("total", @jsonlib.Json::number(items.length().to_double())),
    ("items", @jsonlib.Json::array(items)),
  ])
  let root_pairs : Array[(String, @jsonlib.Json)] = [
    ("status", @jsonlib.Json::number(0.0)),
    ("msg", @jsonlib.Json::string("")),
    ("seq", @jsonlib.Json::string(match doc_seq {
      Some(v) => v
      None => ""
    })),
    ("data", data),
  ]
  if t.embed != @sem.MgtvEmbedMode::Pure {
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
    // 首次遇到的 mgtv.doc 作为信封元数据来源
    match origin {
      Some(o) =>
        if doc_interval is None || doc_seq is None {
          let doc = ext_obj(o, @sem.MGTV_EXT_DOC)
          match doc_interval {
            None =>
              match ext_int64(doc, "interval") {
                Some(v) => doc_interval = Some(v)
                None => ()
              }
            Some(_) => ()
          }
          match doc_seq {
            None =>
              match ext_str(doc, "seq") {
                Some(v) => doc_seq = Some(v)
                None => ()
              }
            Some(_) => ()
          }
        }
      None => ()
    }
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
    // ---- 时间（已是毫秒）----
    let position_ms = match d.time {
      Some(t) => t.position_ms
      None => 0U
    }
    if position_ms > max_time_ms {
      max_time_ms = position_ms
    }
    // ---- 来源扩展（原样回放）----
    let raw = match origin {
      Some(o) => ext_obj(o, @sem.MGTV_EXT_RAW)
      None => Map([])
    }
    let signals = match origin {
      Some(o) => ext_obj(o, @sem.MGTV_EXT_SIGNALS)
      None => Map([])
    }
    let decor = match origin {
      Some(o) => ext_obj(o, @sem.MGTV_EXT_DECOR)
      None => Map([])
    }
    let render = match origin {
      Some(o) => ext_obj(o, @sem.MGTV_EXT_RENDER)
      None => Map([])
    }
    let color_ext = match origin {
      Some(o) => ext_obj(o, @sem.MGTV_EXT_COLOR)
      None => Map([])
    }
    let bg_ext = match origin {
      Some(o) => ext_obj(o, @sem.MGTV_EXT_BACKGROUND)
      None => Map([])
    }
    let ad_ext = match origin {
      Some(o) => ext_obj(o, @sem.MGTV_EXT_AD_LAYOUT)
      None => Map([])
    }
    // ---- ids（来源身份；缺省回退记录 id 为纯数字时）----
    let ids_str = match origin {
      Some(o) =>
        match o.source_danmaku {
          Some(sd) => sd.id
          None => if is_all_digits(r.id) { r.id } else { "" }
        }
      None => if is_all_digits(r.id) { r.id } else { "" }
    }
    // ---- uid（Int64 全程，不落 Int：实测 183/342 条超 2^31-1）----
    let uid : Int64 = match ext_int64(raw, "uid") {
      Some(v) => v
      None =>
        match d.author {
          Some(a) =>
            match a.id {
              Some(id) =>
                match @sem.parse_int64_str(id.id) {
                  Some(v) => v
                  None => 0L
                }
              None => 0L
            }
          None => 0L
        }
    }
    // ---- uuid ----
    let uuid = match ext_str(raw, "uuid") {
      Some(s) => s
      None => ""
    }
    // ---- v2_position（原始值优先，需与当前语义一致）----
    let placement = match d.appearance {
      Some(a) => a.placement
      None => @v3.PLACEMENT_UNSPECIFIED
    }
    let ext_position = ext_int(raw, "v2_position")
    let position = match ext_position {
      Some(p) =>
        // 原始值与当前语义一致才采用（Editor 改过位置时以标准语义为准）；
        // 语义为 UNSPECIFIED 说明原始值不在 v3 映射表内 → 必须回放原值，
        // 否则会写成 0、重导入变成 SCROLL_RTL 并抹掉 FieldLoss。
        if @sem.position_to_placement(p) == Some(placement) ||
          placement == @v3.PLACEMENT_UNSPECIFIED {
          p
        } else {
          @sem.placement_to_position(placement)
        }
      None => @sem.placement_to_position(placement)
    }
    // ---- type（原始值优先；无原始值时才按 Tag 反推）----
    // 注意：TAG_ADVANCED 无法反推具体特效类型（36 个 type 值都可能是 advanced），
    // 因此兜底恒为 NORMAL(0)，并在头注释记录该格式边界。
    let ext_type = ext_int(raw, "type")
    let type_value = match ext_type {
      Some(t) => t
      None => @sem.MGTV_TYPE_NORMAL
    }
    // ---- v2_color（原始双端优先；否则由 color_argb 合成纯色）----
    let current_color : UInt32? = match d.appearance {
      Some(a) =>
        match a.font {
          Some(f) => f.color_argb
          None => None
        }
      None => None
    }
    // 标准渐变（D9）
    let current_gradient = match d.appearance {
      Some(a) =>
        match a.font {
          Some(f) => f.gradient
          None => None
        }
      None => None
    }
    // 原始 v2_color 与标准语义是否仍一致（防编辑被 raw 覆盖）
    let raw_color_matches : Bool = match ext_raw(color_ext, "color_left") {
      Some(left) =>
        match (json_rgb_of(left), current_gradient, current_color) {
          (Some(lr), Some(g), _) =>
            if g.stops.length() >= 2 {
              let (er, eg, eb) = argb_rgb(g.stops[0].color_argb)
              let (fr, fg, fb) = argb_rgb(g.stops[1].color_argb)
              lr == (er, eg, eb) &&
              (match ext_raw(color_ext, "color_right") {
                Some(rj) => json_rgb_of(rj) == Some((fr, fg, fb))
                None => false
              })
            } else {
              false
            }
          (Some(lr), None, Some(c)) => lr == argb_rgb(c)
          // 标准侧无颜色（源侧非法/缺失）：保留原始证据
          (Some(_), None, None) => true
          _ => false
        }
      None => false
    }
    let color_json : @jsonlib.Json? = if raw_color_matches {
      match ext_raw(color_ext, "color_left") {
        Some(left) => {
          let pairs : Array[(String, @jsonlib.Json)] = [
            ("color_left", left),
            (
              "color_right",
              match ext_raw(color_ext, "color_right") {
                Some(v) => v
                None => absent_color_json()
              },
            ),
          ]
          match ext_str(color_ext, "color_content") {
            Some(s) if s != "" => pairs.push(("color_content", @jsonlib.Json::string(s)))
            _ => ()
          }
          Some(@json_ext.jobj(pairs))
        }
        None => None
      }
    } else {
      // 标准语义已编辑（或无原始值）：从标准重建
      match current_gradient {
        Some(g) if g.stops.length() >= 2 => {
          let (lr, lg, lb) = argb_rgb(g.stops[0].color_argb)
          let (rr, rg, rb) = argb_rgb(g.stops[1].color_argb)
          Some(
            @json_ext.jobj([
              ("color_left", rgb_json(lr, lg, lb)),
              ("color_right", rgb_json(rr, rg, rb)),
            ]),
          )
        }
        _ =>
          match current_color {
            Some(c) => {
              let (r, g, b) = argb_rgb(c)
              Some(
                @json_ext.jobj([
                  ("color_left", rgb_json(r, g, b)),
                  ("color_right", absent_color_json()),
                ]),
              )
            }
            None => None
          }
      }
    }
    // ---- 序号字段（官方常见顺序）----
    let fields : Array[(String, @jsonlib.Json)] = []
    // id：仅当 ids 是纯数字且在 2^53 内（否则省略，避免 JS 客户端损精度）
    match ids_json_safe(ids_str) {
      Some(v) => fields.push(("id", v))
      None => ()
    }
    if ids_str != "" {
      fields.push(("ids", @jsonlib.Json::string(ids_str)))
    }
    fields.push(("type", @jsonlib.Json::number(type_value.to_double())))
    fields.push(("uid", @jsonlib.Json::number(uid.to_double())))
    if uuid != "" {
      fields.push(("uuid", @jsonlib.Json::string(uuid)))
    }
    fields.push(("content", @jsonlib.Json::string(content)))
    // time: 标准语义缺失时**不写 0**（否则重导入会伪造 position_ms=0 并抹掉 FieldLoss）
    match d.time {
      Some(t) => fields.push(("time", @jsonlib.Json::number(t.position_ms.to_double())))
      None => ()
    }
    // ---- 位置与颜色 ----
    fields.push(("v2_position", @jsonlib.Json::number(position.to_double())))
    match color_json {
      Some(v) => fields.push(("v2_color", v))
      None => ()
    }
    match ext_raw(bg_ext, "v2_background") {
      Some(v) => fields.push(("v2_background", v))
      None => ()
    }
    // ---- 社交字段 ----
    for key in ["uname", "avatar", "avatarFrame"] {
      match ext_raw(raw, key) {
        Some(v) => fields.push((key, v))
        None => ()
      }
    }
    match ext_raw(raw, "avatarFrameType") {
      Some(v) => fields.push(("avatarFrameType", v))
      None => ()
    }
    // ---- 热度信号 ----
    for key in ["v2_up_count", "up", "up_out", "isPraised"] {
      match ext_raw(signals, key) {
        Some(v) => fields.push((key, v))
        None => ()
      }
    }
    // ---- 装饰 ----
    for pair in [
      ("themeId", "theme_id"),
      ("flag", "flag"),
      ("medalId", "medal_id"),
      ("medal_level", "medal_level"),
      ("badgeBg", "badge_bg"),
      ("badgeIcon", "badge_icon"),
      ("badgeTitle", "badge_title"),
      ("typeData", "type_data"),
      ("canvasImg", "canvas_img"),
      ("voice_url", "voice_url"),
    ] {
      match ext_raw(decor, pair.1) {
        Some(v) => fields.push((pair.0, v))
        None => ()
      }
    }
    // ---- 渲染时序 ----
    for pair in [
      ("v2_hovering", "hovering_seconds"),
      ("duration", "duration"),
      ("alpha", "alpha"),
      ("barrageTextSize", "barrage_text_size"),
    ] {
      match ext_raw(render, pair.1) {
        Some(v) => fields.push((pair.0, v))
        None => ()
      }
    }
    // ---- 广告版式 ----
    for key in [
      "left", "top", "right", "bottom", "padding", "canScale", "adFirstDuration",
      "adFirstView", "adView",
    ] {
      match ext_raw(ad_ext, key) {
        Some(v) => fields.push((key, v))
        None => ()
      }
    }
    // ---- mgtv.raw 里尚未回放的键（前向兼容：未来新增字段不丢）----
    for key in raw.keys() {
      // v2_color / v2_background：只有结构化分支**真的写出**时才跳过 raw；
      // null/畸形值只存在于 raw，必须回放（否则丢键）。
      let structured_emitted = match key {
        "v2_color" => color_json is Some(_)
        "v2_background" => ext_raw(bg_ext, "v2_background") is Some(_)
        _ => false
      }
      if is_emitted_key(key) || structured_emitted {
        continue
      }
      match raw.get(key) {
        Some(v) => fields.push((key, v))
        None => ()
      }
    }
    // ---- 反向转换器 dan_any 载体 ----
    // "原生 mgtv 来源"必须是**原生字段**来源；语义取自 dan_any 内嵌载体的记录
    // （导入时打了 MGTV_EXT_RESTORED 标记）不在此列，否则二次导出会丢 TAG_ADVANCED。
    let has_mgtv_origin = match origin {
      Some(o) =>
        o.platform == @sem.MGTV_PLATFORM &&
        o.format == "mgtv.json" &&
        !o.extensions.any(e => e.payload_type == @sem.MGTV_EXT_RESTORED)
      None => false
    }
    let dan_any_value : @jsonlib.Json? = if t.embed == @sem.MgtvEmbedMode::Pure {
      None
    } else if has_mgtv_origin {
      match origin {
        Some(o) if @sem.is_upgrade_lossy(o) => Some(@jsonlib.Json::string(@sem.MGTV_LOSSY_FLAG))
        _ => None
      }
    } else {
      match t.embed {
        @sem.MgtvEmbedMode::Embed =>
          Some(@jsonlib.Json::string(@sem.encode_dan_any(r)))
        @sem.MgtvEmbedMode::Lossy => Some(@jsonlib.Json::string(@sem.MGTV_LOSSY_FLAG))
        @sem.MgtvEmbedMode::Pure => None
      }
    }
    match dan_any_value {
      Some(v) => fields.push((@sem.MGTV_DAN_ANY_FIELD, v))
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
pub fn MgtvJsonExportSession::step(
  self : MgtvJsonExportSession,
  budget : Int,
) -> @adapter_api.ExportStep raise {
  (self.step_fn)(budget)
}

pub impl @adapter_api.DanmakuTransformer for MgtvJsonTransformer with fn export_bytes(
  self,
  batch : @v3.DanmakuBundle,
) -> Bytes raise {
  let session = MgtvJsonExportSession::new(self, batch)
  match session.step(0) {
    @adapter_api.ExportStep::Done(bytes) => bytes
    @adapter_api.ExportStep::Running(_, _) => Bytes::make(0, b'\x00')
  }}

///|
/// 官方"颜色端点不存在"哨兵对象 `{"r":-1,"g":-1,"b":-1}`
fn absent_color_json() -> @jsonlib.Json {
  rgb_json(-1, -1, -1)
}

///|
fn rgb_json(r : Int, g : Int, b : Int) -> @jsonlib.Json {
  @json_ext.jobj([
    ("r", @jsonlib.Json::number(r.to_double())),
    ("g", @jsonlib.Json::number(g.to_double())),
    ("b", @jsonlib.Json::number(b.to_double())),
  ])
}

///|
/// ids 串 → 可安全写入 JSON 数字的 id（仅纯数字且 ≤ 2^53-1；否则 None）
fn ids_json_safe(ids : String) -> @jsonlib.Json? {
  if !is_all_digits(ids) {
    return None
  }
  match @sem.parse_int64_str(ids) {
    Some(v) =>
      // 2^53-1 = 9007199254740991；超过则 JS 客户端 JSON.parse 会损精度
      if v >= 0L && v <= 9007199254740991L {
        Some(@jsonlib.Json::number(v.to_double()))
      } else {
        None
      }
    None => None
  }
}

///|
/// 已在前面的专用分支回放过的键（避免 mgtv.raw 兜底循环重复写出）。
///
/// `id` 必须在此列：`@json_ext.jobj` 底层是 Map（后者覆盖前者），若 raw 的原始
/// `id` 覆盖了 `ids_json_safe` 计算出的值，就会把 >2^53 的整数原样写成 JSON number
/// —— 正是文件头声称"超过 2^53 时省略 id"要避免的情形。实测 342/342 条 id 都超 2^53。
fn is_emitted_key(key : String) -> Bool {
  match key {
    "id" | "uid" | "uuid" | "type" | "v2_position" | "uname" | "avatar" |
    "avatarFrame" | "avatarFrameType" |
    // 已由 mgtv.color / mgtv.decor / mgtv.render / mgtv.signals / mgtv.background /
    // mgtv.ad_layout 专用分支回放（2026-12-01 审查：raw 曾重复写同一键并覆盖编辑）
    "v2_up_count" | "up" | "up_out" | "isPraised" |
    "themeId" | "flag" | "medalId" | "medal_level" | "badgeBg" | "badgeIcon" |
    "badgeTitle" | "typeData" | "canvasImg" | "voice_url" |
    "v2_hovering" | "duration" | "alpha" | "barrageTextSize" |
    "left" | "top" | "right" | "bottom" | "padding" | "canScale" |
    "adFirstDuration" | "adFirstView" | "adView" => true
    _ => false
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
pub fn MgtvJsonExportSession::new_with_config(
  t : MgtvJsonTransformer,
  batch : @v3.DanmakuBundle,
  config : Bytes,
) -> MgtvJsonExportSession raise {
  let policy = @adapter_api.decode_embed_policy_export_option(
    @adapter_api.DanmakuTransformer::info(t).id,
    config,
  )
  let effective = match policy {
    Some(@adapter_api.ExportEmbedPolicy::Lossy) =>
      MgtvJsonTransformer::with_options(@sem.MgtvEmbedMode::Lossy)
    Some(@adapter_api.ExportEmbedPolicy::Embed) =>
      MgtvJsonTransformer::with_options(@sem.MgtvEmbedMode::Embed)
    Some(@adapter_api.ExportEmbedPolicy::Pure) =>
      MgtvJsonTransformer::with_options(@sem.MgtvEmbedMode::Pure)
    None => t
  }
  MgtvJsonExportSession::new(effective, batch)
}

///|
pub impl @adapter_api.DanmakuTransformer for MgtvJsonTransformer with fn export_bytes_with_config(
  self,
  batch : @v3.DanmakuBundle,
  config : Bytes,
) -> Bytes raise {
  let session = MgtvJsonExportSession::new_with_config(self, batch, config)
  match session.step(0) {
    @adapter_api.ExportStep::Done(bytes) => bytes
    @adapter_api.ExportStep::Running(_, _) => Bytes::make(0, b'\x00')
  }
}
