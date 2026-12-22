// DanDanPlay（弹弹play）注释弹幕 JSON 适配器。
//
// v2 参照：git show main:src/adapters/ddplay.ts（DdplayAdapter）。
// 输入：{"count":N,"comments":[{"cid":..,"p":"..","m":".."}]}（+ 可选 danuni tip）。
// p 官方 4 段（api.dandanplay.net swagger 定论，2026-11-28 调研）：
//   "出现时间(秒,\"0.00\"),模式,颜色(0xRRGGBB 十进制),用户ID(字符串)"
//   官方模式仅 1/4/5（GET 文档；POST schema 4/5 写反系笔误）；6/7-9 属 B 站 XML
//   体系，按 v2 transMode 的 bili 风格解释并保留原始值；>4 段为非官方多余段，
//   不作语义解释（"第 5 段=发送时间戳"说法查无官方实据，不采纳）。
//
// 保真：
// - 原始字节整块内嵌 BlobAttachment（EXACT_BYTE），记录级 Ordinal 定位。
// - cid/uid 原样进 ddplay.extra 扩展（v2 ExtraDdPlay 对齐）、mode 原始值进
//   ddplay.origin_mode 扩展（EXACT_SEMANTIC）。
// - 官方 JSON 无发送时间字段：v2 会填导入时刻，v3 不伪造 → 批级 note（计划 §5.2）。
// - 格式无 weight 字段：v2 填默认 0，v3 不发 WeightSignal。
// - 空文本弹幕跳过（validate_record 会拒绝 EMPTY_TEXT）→ FieldLoss + 记录级 PARTIAL。
//
// 反向转换器导入语义（2026-11-28 定案，对齐 §22/§23）：
// - comment.dan_any="lossy"（有损转换标记）→ AdapterError::LossyReimportRejected
//   （有损产物不允许反向还原，专门错误码）
// - comment.dan_any="HEX"（内嵌标准 DanmakuRecord，content_digest 复核通过）→
//   无损还原：记录 id/语义取内嵌值；p/cid/uid 仍作来源定位（origin/扩展照常）
// - 无 dan_any 字段：原生路径
// - dan_any 字段为非官方扩展载体（官方 schema additionalProperties:false，但生态
//   先例证明主流客户端宽容未知字段；与 bili XML dan_any 属性 / PB dan_any_ext 同策略）

///|
pub const DDPLAY_JSON_ID : String = "dan_any.adapter.ddplay-json"

///|
const DDPLAY_ADAPTER_VERSION : String = "0.1.0"

///|
/// DanDanPlay 注释弹幕 JSON 适配器
#derive(Eq)
pub struct DdplayJsonAdapter {
  /// 媒体标识缺省 episodeId（v2 DdplayAdapter 第二参数默认 "0"；
  /// 文件本身不携带剧集 id，从 API 抓取时可用 with_episode_id 注入）
  episode_id : String
}

///|
pub fn DdplayJsonAdapter::new() -> Self {
  { episode_id: "0", }
}

///|
/// 指定 episodeId（对齐 v2 DdplayAdapter(…, episodeId) 入参）
pub fn DdplayJsonAdapter::with_episode_id(episode_id : String) -> Self {
  { episode_id, }
}

///|
fn bytes_to_string(b : Bytes) -> String raise {
  @utf8.decode(b.clamped_view())
}

///|
fn utf8(s : String) -> Bytes {
  @utf8.encode(s)
}

///|
/// 元信息
pub impl @adapter_api.DanmakuAdapter for DdplayJsonAdapter with fn info(
  self,
) -> @adapter_api.AdapterInfo {
  ignore(self)
  { id: DDPLAY_JSON_ID, version: DDPLAY_ADAPTER_VERSION, platform: "ddplay", carrier: "json", format_version: None, source: None, }
}

///|
/// 检测：根为 JSON 对象且含 comments 数组（提示性，解析仍可能失败）
pub impl @adapter_api.DanmakuAdapter for DdplayJsonAdapter with fn detect(
  self,
  bytes : Bytes,
) -> Bool {
  ignore(self)
  if !@json_ext.bytes_contains(bytes, "\"comments\"") {
    return false
  }
  let result : Result[Bool, Error] = Ok(
    match @jsonlib.parse(bytes_to_string(bytes)) {
      @jsonlib.Json::Object(map) =>
        match map.get("comments") {
          Some(@jsonlib.Json::Array(_)) => true
          _ => false
        }
      _ => false
    },
  ) catch {
    _ => Ok(false)
  }
  match result {
    Ok(v) => v
    Err(_) => false
  }
}

///|
/// 扩展载荷构建
fn ext(_platform : String, payload_type : String, data : String) -> @v3.ExtensionPayload {
  {
payload_type,
data: utf8(data),
  }
}

///|
/// comment.cid → 字符串（官方为 number；容忍字符串形态）
fn cid_to_string(jv : @jsonlib.Json?) -> String {
  match jv {
    Some(@jsonlib.Json::Number(n, ..)) =>
      if n >= -2147483648.0 && n <= 2147483647.0 {
        n.to_int().to_string()
      } else {
        n.to_string()
      }
    Some(@jsonlib.Json::String(s)) => s
    _ => ""
  }
}

///|
/// color_v2 单个色值：十进制 RGB int（0..0xFFFFFF）或 #RRGGBB / 0xRRGGBB。
fn parse_color_v2_token(tok : String) -> UInt32? {
  let t = tok.trim().to_owned()
  if t == "" {
    return None
  }
  let hex_body = if t.has_prefix("#") {
    Some(t[1:].to_owned())
  } else if t.has_prefix("0x") || t.has_prefix("0X") {
    Some(t[2:].to_owned())
  } else {
    None
  }
  match hex_body {
    Some(body) => {
      if body.length() != 6 {
        return None
      }
      let mut v : UInt32 = 0U
      for ch in body {
        let code = ch.to_int()
        let d : UInt32 = if code >= 0x30 && code <= 0x39 {
          (code - 0x30).reinterpret_as_uint()
        } else if code >= 0x61 && code <= 0x66 {
          (code - 0x57).reinterpret_as_uint()
        } else if code >= 0x41 && code <= 0x46 {
          (code - 0x37).reinterpret_as_uint()
        } else {
          return None
        }
        v = v * 16U + d
      }
      Some(v)
    }
    None =>
      match @common.parse_int64_str(t) {
        Some(v) if v >= 0L && v <= 16777215L => Some(v.to_uint())
        _ => None
      }
  }
}

///|
/// color_v2 逗号串 → 标准渐变（>=2 个有效色标）。
fn parse_color_v2_gradient(s : String) -> @v3.TextGradient? {
  let stops : Array[@v3.ColorStop] = []
  for part in s.split(",") {
    match parse_color_v2_token(part.trim().to_owned()) {
      Some(rgb) =>
        stops.push(@v3.ColorStop::{
          color_argb: 0xFF000000U | (rgb & 0xFFFFFFU),
          position_permille: None,
        })
      None => ()
    }
  }
  if stops.length() < 2 {
    return None
  }
  Some(@v3.TextGradient::{ stops, angle_deg: None })
}

///|
/// 旧版 `p[2]` 颜色修复：取末尾 6 位 hex，前缀必须是空或纯 ASCII 字母
/// （如 `biliFF0000` / `FF0000` → 0xFF0000）。
fn repair_legacy_color_token(tok : String) -> UInt32? {
  let t = tok.trim().to_owned()
  let len = t.length()
  if len < 6 {
    return None
  }
  let start = len - 6
  let mut rgb : UInt32 = 0U
  for i in start..<len {
    let code = t.get_char(i).unwrap_or('x').to_int()
    let d : UInt32 = if code >= 0x30 && code <= 0x39 {
      (code - 0x30).reinterpret_as_uint()
    } else if code >= 0x41 && code <= 0x46 {
      (code - 0x37).reinterpret_as_uint()
    } else if code >= 0x61 && code <= 0x66 {
      (code - 0x57).reinterpret_as_uint()
    } else {
      return None
    }
    rgb = rgb * 16U + d
  }
  let mut i = 0
  while i < start {
    let code = t.get_char(i).unwrap_or('x').to_int()
    let is_ascii_letter = (code >= 0x41 && code <= 0x5A) ||
      (code >= 0x61 && code <= 0x7A)
    if !is_ascii_letter {
      return None
    }
    i += 1
  }
  Some(rgb)
}

///|
/// p[2] 颜色：先按十进制（快路径不变），失败再修复旧版 hex token。
fn parse_p_color(tok : String) -> UInt32? {
  match @common.parse_int64_str(tok) {
    Some(v) => @common.to_uint32(v)
    None => repair_legacy_color_token(tok)
  }
}

///|
pub impl @adapter_api.DanmakuAdapter for DdplayJsonAdapter with fn import_bytes(
  self,
  bytes : Bytes,
  idp : &@identity.RecordIdProvider,
) -> @v3.DanmakuBundle raise {
  let root = @jsonlib.parse(bytes_to_string(bytes))
  let root_map = match root {
    @jsonlib.Json::Object(m) => m
    _ => raise @adapter_api.AdapterError::UnsupportedFormat
  }
  let comments = match root_map.get("comments") {
    Some(@jsonlib.Json::Array(arr)) => arr
    _ =>
      raise @adapter_api.AdapterError::MalformedInput(
        "缺少 comments 数组（非 DanDanPlay 注释弹幕 JSON）",
      )
  }
  let records : Array[@v3.DanmakuRecord] = []
  let origins : Array[@v3.OriginRecord] = []
  let origin_metas : Array[@v3.OriginMeta] = []
  let links : Array[@v3.OriginLink] = []
  let losses : Array[@v3.FieldLoss] = []
  let notes : Array[String] = []
  notes.push(
    "p[0] 为秒（官方 \"0.00\" 格式，实际样本可能更精密），毫秒按最近毫秒半值远离零十进制精确舍入",
  )
  notes.push(
    "官方 JSON p 为 4 段（出现时间,模式,颜色,用户ID），无发送时间字段：v2 会填导入时刻，v3 不伪造 send_time",
  )
  // ---- count 字段（透传校验；不匹配仅 note，不影响导入）----
  let count_from_file : @jsonlib.Json? = root_map.get("count")
  match count_from_file {
    Some(@jsonlib.Json::Number(n, ..)) =>
      if n.to_int() != comments.length() {
        notes.push(
          "count=\{n.to_int()} 与 comments 数 \{comments.length()} 不一致（v2 不校验，v3 仅记 note）",
        )
      }
    Some(@jsonlib.Json::String(s)) =>
      match @common.parse_int64_str(s) {
        Some(v) =>
          if v.to_int() != comments.length() {
            notes.push(
              "count=\{v} 与 comments 数 \{comments.length()} 不一致（v2 不校验，v3 仅记 note）",
            )
          }
        None =>
          notes.push("count 非数字（\"\{s}\"），无法校验")
      }
    _ => ()
  }
  // ---- v1/v2 升级标记（danuni tip，v2 DdplayTransformer 导出附带）----
  // → 每条 origin 挂升级扩展（§23 原则）；升级产物 + 运行时检出有损的记录在
  //   反向导出时带显式 dan_any="lossy" 标记（见 transformer）。
  //   v3 产物客户端信息走根级 dan_any 键（键名分开，无需 version 前缀判别）。
  if root_map.get("dan_any") is Some(_) {
    notes.push("检测到 dan_any 产物标记（根级 dan_any 键）：不改变导入行为")
  }
  let upgrade_tip_ext : @v3.ExtensionPayload? = match root_map.get("danuni") {
    Some(@jsonlib.Json::Object(tip)) => {
      let tip_message = match tip.get("meassage") {
        Some(@jsonlib.Json::String(s)) => s
        _ => ""
      }
      let tip_version = match tip.get("version") {
        Some(@jsonlib.Json::String(s)) => s
        _ => ""
      }
      let tip_data = match tip.get("data") {
        Some(@jsonlib.Json::String(s)) => s
        _ => ""
      }
      notes.push(
        "检测到 v1/v2 版本标记（danuni tip）：version=\{tip_version} data=\{tip_data}",
      )
      Some(
        ext(
          "danuni",
          @common.DAN_ANY_UPGRADE_TIP_TYPE,
          @json_ext.jobj([
            ("meassage", @jsonlib.Json::string(tip_message)),
            ("version", @jsonlib.Json::string(tip_version)),
            ("data", @jsonlib.Json::string(tip_data)),
          ])
          .stringify(),
        ),
      )
    }
    _ => None
  }
  // ---- 媒体标识（episodeId；文件不携带，来自适配器配置）----
  let source_media : @v3.MediaIdentifier = {
    platform: @common.DDPLAY_PLATFORM,
    media_id: self.episode_id,
  }
  notes.push("格式无 weight 字段：v2 填默认 0，v3 不发 WeightSignal")
  let tracker = @identity.DigestOriginTracker::new()
  let mut index = 0
  @progress.begin_import_batch(comments.length())
  for item in comments {
    @progress.report_advance()
    let tag = "[\{index}]"
    let losses_before = losses.length()
    let map = match item {
      @jsonlib.Json::Object(m) => m
      _ => {
        losses.push({
          field_path: "\{tag}",
          reason: "非对象元素，已跳过",
        })
        index += 1
        continue
      }
    }
    // ---- color_v2 渐变（生态扩展字段；非空才生效）----
    let color_v2_raw : String? = match map.get("color_v2") {
      Some(@jsonlib.Json::String(s)) =>
        if s.trim().is_empty() {
          None
        } else {
          Some(s)
        }
      _ => None
    }
    let gradient_v2 : @v3.TextGradient? = match color_v2_raw {
      Some(s) => parse_color_v2_gradient(s)
      None => None
    }
    // ---- cid（平台稳定 ID → 记录 id 与来源身份材料）----
    let cid_str = cid_to_string(map.get("cid"))
    let record_id = if cid_str == "" || cid_str == "0" {
      idp.new_record_id()
    } else {
      cid_str
    }
    let cid_json : @jsonlib.Json = match map.get("cid") {
      Some(cj) =>
        match cj {
          @jsonlib.Json::Number(_, ..) => cj
          @jsonlib.Json::String(_) => cj
          _ => @jsonlib.Json::string(cid_str)
        }
      None => @jsonlib.Json::string(cid_str)
    }
    // ---- p 分段（官方 4 段：出现时间,模式,颜色,用户ID；>4 段为非官方多余段）----
    let p_raw = match map.get("p") {
      Some(@jsonlib.Json::String(s)) => s
      _ => {
        losses.push({
          field_path: "\{tag}.p",
          reason: "p 属性缺失或非字符串，已跳过该条",
        })
        index += 1
        continue
      }
    }
    let segs = @common.split_p(p_raw)
    let seg_len = segs.length()
    if seg_len < 3 {
      losses.push({
        field_path: "\{tag}.p",
        reason: "p 仅 \{seg_len} 段（至少需要 时间/模式/颜色），已跳过该条",
      })
      index += 1
      continue
    }
    if seg_len > 4 {
      notes.push(
        "\{tag} p 含 \{seg_len} 段（官方为 4 段），第 4 段之后的非官方多余段不作语义解释，保留于原始字节",
      )
    }
    let seg_at = fn(idx : Int) -> String {
      if idx < seg_len {
        segs[idx]
      } else {
        ""
      }
    }
    // ---- 反向转换器：dan_any 内嵌字段分发（§22/§23，内嵌记录为权威）----
    let dan_any_str = match map.get(@common.DDPLAY_DAN_ANY_FIELD) {
      Some(@jsonlib.Json::String(s)) => s
      Some(_) =>
        raise @adapter_api.AdapterError::MalformedInput(
          "ddplay \{tag} dan_any 字段非字符串（dan_any 内嵌载体已损坏）",
        )
      None => ""
    }
    match @common.decode_dan_any(dan_any_str) {
      @common.DanAnyDecodeResult::Lossy =>
        raise @adapter_api.AdapterError::LossyReimportRejected(
          "ddplay \{tag} 有损转换产物不允许反向还原（cid=\{cid_str}）",
        )
      @common.DanAnyDecodeResult::Invalid(reason) =>
        raise @adapter_api.AdapterError::MalformedInput("ddplay \{tag} \{reason}")
      @common.DanAnyDecodeResult::Restored(restored) => {
        // 无损还原：内嵌记录为权威（id/语义/digest 全取内嵌值）；p/cid/uid 供来源定位
        let restore_uid = if seg_len >= 4 {
          seg_at(3)
        } else {
          ""
        }
        let raw_mode = match @common.parse_int64_str(seg_at(1)) {
          Some(v) => v.to_int()
          None => 1
        }
        let extensions : Array[@v3.ExtensionPayload] = []
    let mut _origin_pid = ""
        extensions.push(
          ext(
            @common.DDPLAY_PLATFORM,
            @common.DDPLAY_EXT_ORIGIN_MODE,
            @json_ext.jobj([("mode", @jsonlib.Json::number(raw_mode.to_double()))]).stringify(),
          ),
        )
        let restored_extra : Array[(String, @jsonlib.Json)] = [
          ("cid", cid_json),
          ("uid", @jsonlib.Json::string(restore_uid)),
        ]
        match color_v2_raw {
          Some(s) => restored_extra.push(("color_v2", @jsonlib.Json::string(s)))
          None => ()
        }
        extensions.push(
          ext(
            @common.DDPLAY_PLATFORM,
            @common.DDPLAY_EXT_EXTRA,
            @json_ext.jobj(restored_extra).stringify(),
          ),
        )
        match upgrade_tip_ext {
          Some(t) => extensions.push(t)
          None => ()
        }
        records.push(restored)
        let _restored_meta_idx = @json_ext.intern_origin_meta(origin_metas, {
          platform: @common.DDPLAY_PLATFORM,
          format: "ddplay.json",
          source_media: if self.episode_id != "" { Some({ platform: @common.DDPLAY_PLATFORM, media_id: self.episode_id }) } else { None },
          adapter_id: DDPLAY_JSON_ID,
          adapter_version: DDPLAY_ADAPTER_VERSION,
          default_fidelity: None,
          extensions: [],
        })
        let (origin, link) = @dan_any.build_restored_origin(
          platform=@common.DDPLAY_PLATFORM,
          format="ddplay.json",
          adapter_id=DDPLAY_JSON_ID,
          adapter_version=DDPLAY_ADAPTER_VERSION,
          restored=restored,
          media_id=self.episode_id,
          ordinal=index,
          extra_extensions=extensions,
          meta_index=_restored_meta_idx,
        )
        origins.push(origin)
        links.push(link)
        index += 1
        continue
      }
      @common.DanAnyDecodeResult::Empty => ()
    }
    // ---- 出现时间 ----
    let position_ms : UInt32? = match @common.parse_decimal_seconds_ms(seg_at(0)) {
      Some(ms) => Some(ms)
      None => {
        losses.push({
          field_path: "\{tag}.p[0]",
          reason: "出现时间缺失或非法，time 置空",
        })
        None
      }
    }
    // ---- 模式 ----
    let mode = match @common.parse_int64_str(seg_at(1)) {
      Some(v) => v.to_int()
      None => {
        losses.push({
          field_path: "\{tag}.p[1]",
          reason: "mode 缺失或非法，按 1（滚动）处理",
        })
        1
      }
    }
    let is_advanced = @common.is_advanced_mode(mode)
    if mode == 6 || is_advanced {
      notes.push(
        "\{tag} mode=\{mode} 官方 JSON 未定义（官方仅 1/4/5），按 v2 transMode 的 bili 风格解释，原始值保留于 ddplay.origin_mode",
      )
    }
    // ---- 颜色 ----
    let color : UInt32 = match parse_p_color(seg_at(2)) {
      Some(c) => c
      None => {
        losses.push({
          field_path: "\{tag}.p[2]",
          reason: "颜色非法（\{seg_at(2)}），回退 0xffffff",
        })
        @common.DDPLAY_DEF_COLOR
      }
    }
    // ---- 用户 ID（p[3] 官方位置；字符串形态——"通常为数字"，生态中亦有 [来源标签]）----
    // v2 对空值回退 anonymous@ddplay
    let uid_raw = if seg_len >= 4 {
      seg_at(3)
    } else {
      if seg_len == 3 {
        losses.push({
          field_path: "\{tag}.p[3]",
          reason: "p 仅 3 段，用户 ID 缺失，作者按 anonymous 处理",
        })
      }
      ""
    }
    let author_id_str = if uid_raw == "" {
      "anonymous"
    } else {
      uid_raw
    }
    // ---- 内容 ----
    let content = match map.get("m") {
      Some(@jsonlib.Json::String(s)) => s
      _ => {
        losses.push({
          field_path: "\{tag}.m",
          reason: "m 内容缺失或非字符串，已跳过该条",
        })
        index += 1
        continue
      }
    }
    if content == "" {
      // validate_record 会拒绝空文本（EMPTY_TEXT）——跳过并记录，原始字节兜底
      losses.push({
        field_path: "\{tag}.m",
        reason: "空文本弹幕已跳过（标准模型拒绝空内容），原始字节保留",
      })
      index += 1
      continue
    }
    // ---- 语义体 ----
    let tags : Array[@v3.Tag] = []
    let content_body : @v3.DanmakuContent_Body = if is_advanced {
      tags.push(@v3.Tag::TAG_ADVANCED)
      @v3.DanmakuContent_Body::Native(utf8(content))
    } else {
      if mode >= 1 && mode <= 6 {
        @v3.DanmakuContent_Body::Text(content)
      } else {
        losses.push({
          field_path: "\{tag}.p[1]",
          reason: "未知 mode=\{mode}，按滚动弹幕处理",
        })
        @v3.DanmakuContent_Body::Text(content)
      }
    }
    let data : @v3.Danmaku = {
      time: match position_ms {
        Some(ms) => Some({ position_ms: ms, duration_ms: None, })
        None => None
      },
      author: Some({ id: Some({ domain: @common.DDPLAY_PLATFORM, id: author_id_str, }), }),
      classification: Some({ tags, }),
      appearance: Some({
        placement: @common.mode_to_placement(mode),
        font: Some({
          size_px: Some(@common.DDPLAY_DEF_FONTSIZE),
          color_argb: Some(color),
          opacity: None,
          gradient: gradient_v2, bold: None,
        }),
      }),
      content: Some({ body: content_body, }),
      // 官方 JSON p 为 4 段，无发送时间字段——不伪造（计划 §5.2）
      send_time: None,
    }
    let content_digest = @digest.semantic_digest(data)
    records.push({
      id: record_id,
      data: Some(data),
      content_digest: Some(content_digest),
    })
    // ---- 扩展（mode/cid/uid 原始值）----
    let extensions : Array[@v3.ExtensionPayload] = []
    let mut _origin_pid = ""
    extensions.push(
      ext(
        @common.DDPLAY_PLATFORM,
        @common.DDPLAY_EXT_ORIGIN_MODE,
        @json_ext.jobj([("mode", @jsonlib.Json::number(mode.to_double()))]).stringify(),
      ),
    )
    let raw_extra : Array[(String, @jsonlib.Json)] = [
      ("cid", cid_json),
      ("uid", @jsonlib.Json::string(uid_raw)),
    ]
    match color_v2_raw {
      Some(s) => raw_extra.push(("color_v2", @jsonlib.Json::string(s)))
      None => ()
    }
    extensions.push(
      ext(
        @common.DDPLAY_PLATFORM,
        @common.DDPLAY_EXT_EXTRA,
        @json_ext.jobj(raw_extra).stringify(),
      ),
    )
    match upgrade_tip_ext {
      Some(t) => extensions.push(t)
      None => ()
    }
    // ---- 来源 ----
    let origin_danmaku_id = if cid_str == "" || cid_str == "0" {
      tracker.next_fallback_danmaku_id(content_digest)
    } else {
      cid_str
    }
    let origin_id = @identity.origin_id_v1(
      @common.DDPLAY_PLATFORM,
      media_id=self.episode_id,
      danmaku_id=origin_danmaku_id,
      author_id=author_id_str,
    )
    let semantic_fidelity = if losses.length() > losses_before {
      @v3.FIDELITY_PARTIAL
    } else {
      @v3.FIDELITY_EXACT_SEMANTIC
    }
    if cid_str != "" && cid_str != "0" {
      _origin_pid = cid_str
    }
    {
      let _eff_fid : @v3.FidelitySummary? = Some({
        byte_fidelity: @v3.FIDELITY_EXACT_BYTE,
        semantic_fidelity,
        note: None,
      })
      let _default_fid : @v3.FidelitySummary? = match _eff_fid {
        Some(ff) if ff.semantic_fidelity == @v3.FIDELITY_EXACT_SEMANTIC && ff.note is None => Some(ff)
        _ => Some({ byte_fidelity: @v3.FIDELITY_EXACT_BYTE, semantic_fidelity: @v3.FIDELITY_EXACT_SEMANTIC, note: None })
      }
      let _meta_idx = @json_ext.intern_origin_meta(origin_metas, {
        platform: @common.DDPLAY_PLATFORM,
        format: "ddplay.json",
        source_media: Some(source_media),
        adapter_id: DDPLAY_JSON_ID,
        adapter_version: DDPLAY_ADAPTER_VERSION,
        default_fidelity: _default_fid,
        extensions: [],
      })
      let _rec_fid = if _eff_fid == _default_fid { None } else { _eff_fid }
      origins.push({
        id: origin_id,
        meta_index: _meta_idx,
        source_danmaku: if cid_str == "" || cid_str == "0" {
        None
      } else {
        Some({ domain: @common.DDPLAY_PLATFORM, id: cid_str, })
      },
        source_author: Some({ domain: @common.DDPLAY_PLATFORM, id: author_id_str, }),
        fidelity: _rec_fid,
        imported_at_ms: None,
        extensions: extensions,
        platform_id: _origin_pid,
      })
    }
    links.push({
      record_id,
      origins: [
        {
          origin_id,
          locator: Some({
            locator: @v3.RecordLocator_Locator::Ordinal(index.reinterpret_as_uint()),
          }),
          raw: None,
        },
      ],
    })
    index += 1
  }
  @progress.finish_import_batch()
  {
    records,
    origins,
    origin_links: links,
    attachments: [
      { sha256: Bytes::from_array(@crypto.sha256(bytes)), data: bytes, },
    ],
    preservation: Some({ field_losses: losses, note: Some(notes.join("\n")), }),
    weight_signals: [],
    relations: [],
    merge_groups: [],
    header: None,
    dedupe_report: None,
    origin_metas,
  }
}


///| 统一流式接口：所有 adapter 都以 parse_stream(self) 创建有状态会话。
pub impl @adapter_api.StreamParsable for DdplayJsonAdapter with fn new_stream(self) -> @adapter_api.ChunkAccumulatingStream {
  @adapter_api.ChunkAccumulatingStream::new(self)
}

///|
pub impl @adapter_api.DanmakuAdapter for DdplayJsonAdapter with fn import_bytes_with_config(
  self,
  bytes : Bytes,
  idp : &@identity.RecordIdProvider,
  config : Bytes,
) -> @v3.DanmakuBundle raise {
  let media_id = @adapter_api.decode_media_id_import_option(
    @adapter_api.DanmakuAdapter::info(self).id,
    config,
  )
  let target = match media_id {
    Some(id) => DdplayJsonAdapter::with_episode_id(id)
    None => self
  }
  @adapter_api.DanmakuAdapter::import_bytes(target, bytes, idp)
}
