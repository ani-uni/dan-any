// 腾讯视频（Tencent Video / qqlive）弹幕 JSON 适配器。
//
// v2 参照：git show main:src/adapters/tencent.ts（TencentAdapter / TencentMetadata）。
// 字段语义与去向见 adapters/tencent/common/src/sem/sem.mbt 头注释的字段去向总表
// （56 个字段号全表 + 三条"官方否定"结论 + 官方证据）。
//
// == 输入（两种 JSON envelope ，同一 item 形态）==
// 1) 分片列表：GET //dm.video.qq.com/barrage/segment/{vid}/{segName}
//    → {"barrage_list":[{...}, ...]}          ← **本适配器的主形态（v2 唯一形态）**
// 2) 分片索引：GET //dm.video.qq.com/barrage/base/{vid}
//    → {"total","count_to_display","first_segment","segment_index","segment_start",
//       "segment_span","lead_barrage","check_up_time"}   ← 只有索引，没有弹幕
// 索引形态不产出 records，只把元数据记进 preservation note（见 §"索引形态"）。
//
// == 保真 ==
// - 原始字节整块内嵌 BlobAttachment（EXACT_BYTE），记录级 Ordinal 定位。
// - 每个原始字段都有归属（见 sem.mbt 的载荷划分），不静默丢弃 → EXACT_SEMANTIC
//   （仅在该记录自身有 FieldLoss 时降为 PARTIAL）。
// - `dw_time_point`/`time_offset` 已是毫秒：整数直取；缺失/非法置空 + FieldLoss
//   （v2 的 `parseInt(x) || 0` 会把非法值静默变成 0 秒）。
// - `create_time`（Unix 秒）→ send_time；缺失不置（v2 填导入时刻属伪造，计划 §5.2）。
// - 不生成 WeightSignal：官方四个评分信号之间没有合成公式，`show_weight` 出现率仅 ~4%
//   （与 mgtv 同口径；v2 的 `weight = show_weight ?? 0` 未延续）。
// - `id` 全程 Int64（实测 > 2^53，JSON 里官方就给成字符串）。
//
// == 反向转换器（§22/§23/§27）==
// - item.dan_any="lossy" → AdapterError::LossyReimportRejected
// - item.dan_any=HEX（内嵌 DanmakuRecord，content_digest 复核通过）→ 无损还原
// - 无 dan_any 字段：原生路径

///|
pub const TENCENT_JSON_ID : String = "dan_any.adapter.tencent-json"

///|
const TENCENT_JSON_ADAPTER_VERSION : String = "0.1.0"

///|
/// 腾讯视频弹幕 JSON 适配器
#derive(Eq)
pub struct TencentJsonAdapter {
  /// 媒体编号 vid（文件不携带；v2 TencentAdapter 第二参数）
  media_id : String
}

///|
pub fn TencentJsonAdapter::new() -> Self {
  { media_id: "", }
}

///|
/// 指定媒体编号（vid）——对齐 v2 `TencentAdapter(json, vid)` 入参
pub fn TencentJsonAdapter::with_media_id(media_id : String) -> Self {
  { media_id, }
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
fn ext(platform : String, payload_type : String, data : String) -> @v3.ExtensionPayload {
  { platform, payload_type, version: 1U, data: utf8(data), }
}

///|
fn jnum(n : Int) -> @jsonlib.Json {
  @jsonlib.Json::number(n.to_double())
}

///|
/// 元信息
pub impl @adapter_api.DanmakuAdapter for TencentJsonAdapter with fn info(
  self,
) -> @adapter_api.AdapterInfo {
  ignore(self)
  {
    id: TENCENT_JSON_ID,
    version: TENCENT_JSON_ADAPTER_VERSION,
    platform: "tencent", carrier: "json", format_version: None, source: None,
  }
}

///|
/// 检测：根为 JSON 对象，且**或者**有 `barrage_list` 数组，**或者**是分片索引形态
/// （有 `segment_index` 对象且无 `barrage_list`）。
///
/// 强签名依据：`barrage_list` 是腾讯独有的键名（ddplay 是 comments、baha 是 data.danmu、
/// dplayer 是 data 数组、mgtv 是 data.items、artplayer 是裸数组），不会与其它平台互判。
/// 索引形态用 `segment_index` + `segment_span` 组合，且显式排除 `barrage_list` 存在的情况。
pub impl @adapter_api.DanmakuAdapter for TencentJsonAdapter with fn detect(
  self,
  bytes : Bytes,
) -> Bool {
  ignore(self)
  if !@json_ext.bytes_contains(bytes, "\"barrage_list\"") && !@json_ext.bytes_contains(bytes, "\"segment_index\"") {
    return false
  }
  let result : Result[Bool, Error] = Ok(
    match @jsonlib.parse(bytes_to_string(bytes)) {
      @jsonlib.Json::Object(root) =>
        match root.get("barrage_list") {
          Some(@jsonlib.Json::Array(_)) => true
          _ =>
            match (root.get("segment_index"), root.get("segment_span")) {
              (Some(@jsonlib.Json::Object(_)), Some(_)) => true
              _ => false
            }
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
/// JSON 数值 → Int64（容忍数值与数字字符串；腾讯 JSON 大量用字符串）
fn json_to_int64(jv : @jsonlib.Json?) -> Int64? {
  match jv {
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
/// 可选字符串（缺失/非字符串 → None）
fn jstr_opt(m : Map[String, @jsonlib.Json], key : String) -> String? {
  match m.get(key) {
    Some(@jsonlib.Json::String(s)) => Some(s)
    _ => None
  }
}

///|
/// 可选 Int32（缺失/非数字 → None）
fn jint_opt(m : Map[String, @jsonlib.Json], key : String) -> Int? {
  match json_to_int64(m.get(key)) {
    Some(v) =>
      if v >= -2147483648L && v <= 2147483647L {
        Some(v.to_int())
      } else {
        None
      }
    None => None
  }
}

///|
/// 可选浮点（JSON number；容忍字符串形态）
fn jfloat_opt(m : Map[String, @jsonlib.Json], key : String) -> Double? {
  match m.get(key) {
    Some(@jsonlib.Json::Number(n, ..)) => {
      let d : Double = n
      Some(d)
    }
    Some(@jsonlib.Json::String(s)) => {
      let parsed = try_parse_number(s)
      match parsed {
        Some(d) => Some(d)
        None => None
      }
    }
    _ => None
  }
}

///|
/// 字符串 → Double（只在整串确实是一个数字时成功）
fn try_parse_number(s : String) -> Double? {
  let r : Result[Double?, Error] = try Ok(
    match @jsonlib.parse(s.trim().to_owned()) {
      @jsonlib.Json::Number(d, ..) => {
        let out : Double? = Some(d)
        out
      }
      _ => None
    },
  ) catch {
    _ => Ok(None)
  }
  match r {
    Ok(v) => v
    Err(_) => None
  }
}

///|
/// 只在值非空非缺省时写入 pairs（保持扩展载荷紧凑）
fn push_if_num(pairs : Array[(String, @jsonlib.Json)], key : String, v : Int?) -> Unit {
  match v {
    Some(x) =>
      if x != 0 {
        pairs.push((key, jnum(x)))
      }
    None => ()
  }
}

///|
/// 只在值非零时写入 Int64

///|
/// 只在字符串非空时写入
fn push_if_str(
  pairs : Array[(String, @jsonlib.Json)],
  key : String,
  v : String?,
) -> Unit {
  match v {
    Some(s) =>
      if s != "" {
        pairs.push((key, @jsonlib.Json::string(s)))
      }
    None => ()
  }
}

///|
/// 只在 float 非零时写入
fn push_if_float(
  pairs : Array[(String, @jsonlib.Json)],
  key : String,
  v : Double?,
) -> Unit {
  match v {
    Some(x) =>
      if x != 0.0 {
        pairs.push((key, @jsonlib.Json::number(x)))
      }
    None => ()
  }
}

///|
/// 把任意 Json 值原样放进 pairs（null/缺省不写）
fn push_raw(
  pairs : Array[(String, @jsonlib.Json)],
  key : String,
  v : @jsonlib.Json?,
) -> Unit {
  match v {
    Some(@jsonlib.Json::Null) => ()
    Some(x) => pairs.push((key, x))
    None => ()
  }
}

///|
/// `content_style` 解析结果
priv struct SpotStyle {
  /// 主色（gradient_colors[0] 或 color 兜底）
  primary : String
  /// gradient_colors（原始 2 元素，可缺）
  gradient : Array[String]
  /// position（原始值，语义未知，只保留）
  position : Int?
  /// 其它键原样保留（animationElementUrl / colorConfigId / lowVipDegree）
  extras : Array[(String, @jsonlib.Json)]
}

///|
/// 解析 `content_style` 字符串（形如
/// `{"color":"ffffff","gradient_colors":["CD87FF","CD87FF"],"position":1}`）。
///
/// 官方渲染只读 `gradient_colors[0]`（`ht1.a.i()`），`color` 在同结构里恒为 `ffffff`
/// —— 所以主色必须优先取 gradient，否则所有彩色弹幕会被渲染成白色（v2 的 bug）。
fn parse_content_style(s : String) -> SpotStyle? {
  let r : Result[SpotStyle?, Error] = try Ok(
    match @jsonlib.parse(s) {
      @jsonlib.Json::Object(o) => {
        let gradient : Array[String] = []
        match o.get("gradient_colors") {
          Some(@jsonlib.Json::Array(gs)) =>
            for g in gs {
              match g {
                @jsonlib.Json::String(x) =>
                  if x != "" {
                    gradient.push(x)
                  }
                _ => ()
              }
            }
          _ => ()
        }
        let color = match o.get("color") {
          Some(@jsonlib.Json::String(x)) => x
          _ => ""
        }
        let primary = if gradient.length() > 0 {
          gradient[0]
        } else {
          color
        }
        let position = match json_to_int64(o.get("position")) {
          Some(v) => Some(v.to_int())
          None => None
        }
        let extras : Array[(String, @jsonlib.Json)] = []
        for k in o.keys() {
          if k != "color" && k != "gradient_colors" && k != "position" {
            match o.get(k) {
              Some(v) => extras.push((k, v))
              None => ()
            }
          }
        }
        Some({ primary, gradient, position, extras })
      }
      _ => None
    },
  ) catch {
    _ => Ok(None)
  }
  match r {
    Ok(v) => v
    Err(_) => None
  }
}

///|
/// 单条弹幕的导入结果（records / origins / links 各一条）
priv struct ImportedOne {
  record : @v3.DanmakuRecord
  origin : @v3.OriginRecord
  link : @v3.OriginLink
}

///|
/// 导入主体
pub impl @adapter_api.DanmakuAdapter for TencentJsonAdapter with fn import_bytes(
  self,
  bytes : Bytes,
  idp : &@identity.RecordIdProvider,
) -> @v3.ImportBatch raise {
  let root = @jsonlib.parse(bytes_to_string(bytes))
  let root_map = match root {
    @jsonlib.Json::Object(m) => m
    _ => raise @adapter_api.AdapterError::UnsupportedFormat
  }
  let notes : Array[String] = []
  notes.push(
    "time_offset/dw_time_point 单位为毫秒（官方 jl0.d.c() 用 ms 分桶）→ position_ms 整数直取",
  )
  notes.push(
    "弹幕颜色取 content_style.gradient_colors[0]（官方 ht1.a.i() 只读它）；同结构里的 color 恒为 ffffff，不作主色（v2 顺序反了）",
  )
  notes.push(
    "协议没有 per-comment 的顶部/底部定位枚举：track_type 只区分横向/竖排，content_style.position 实测全为 1（运营配色模板标记）",
  )
  notes.push(
    "不生成 WeightSignal：show_weight/up_count/content_score/report_like_score 是四个独立信号，官方无合成公式（show_weight 出现率约 4%）；v2 的 weight=show_weight 未延续",
  )
  notes.push(
    "JSON 载体的 vuid 恒为空串（同 id 的 PB 记录有实值）：JSON→PB 升级会缺 vuid，属载体固有限制",
  )
  // ---- 分片索引形态：没有弹幕，只记元数据 ----
  let has_list = match root_map.get("barrage_list") {
    Some(@jsonlib.Json::Array(_)) => true
    _ => false
  }
  if has_list == false {
    // 结构校验：只有真的像分片索引才当索引处理（否则任意 JSON 都会被当成"腾讯索引文档"，
    // 而 detect 只是提示、不能替代解析 —— 2026-11-29 代码审查 L3）。
    let looks_like_index = match root_map.get("segment_index") {
      Some(@jsonlib.Json::Object(_)) => true
      _ =>
        root_map.contains("segment_span") ||
        root_map.contains("total") ||
        root_map.contains("first_segment")
    }
    if looks_like_index == false {
      raise @adapter_api.AdapterError::MalformedInput(
        "既没有 barrage_list 数组，也没有分片索引字段（segment_index/segment_span/total/first_segment）",
      )
    }
    let idx_fields : Array[(String, @jsonlib.Json)] = []
    for key in [
      "total",
      "count_to_display",
      "segment_span",
      "segment_start",
      "check_up_time",
      "first_segment",
      "segment_index",
      "lead_barrage",
    ] {
      push_raw(idx_fields, key, root_map.get(key))
    }
    notes.push(
      "输入是分片索引（barrage/base）形态：只含分片清单与头条弹幕版式，没有弹幕记录；索引元数据记录在 tencent.doc 扩展里",
    )
    let doc_ext = ext(
      @sem.TENCENT_PLATFORM,
      @sem.TENCENT_EXT_DOC,
      @json_ext.jobj(idx_fields).stringify(),
    )
    let origin : @v3.OriginRecord = {
      id: @identity.origin_id_v1(
        @sem.TENCENT_PLATFORM,
        media_id=self.media_id,
        danmaku_id="",
        author_id="anonymous",
      ),
      platform: @sem.TENCENT_PLATFORM,
      format: "tencent.json",
      source_media: Some({
        platform: @sem.TENCENT_PLATFORM,
        media_id: self.media_id,
      }),
      source_danmaku: None,
      source_author: None,
      adapter_id: TENCENT_JSON_ID,
      adapter_version: TENCENT_JSON_ADAPTER_VERSION,
      fidelity: Some({
        byte_fidelity: @v3.FIDELITY_EXACT_BYTE,
        semantic_fidelity: @v3.FIDELITY_EXACT_SEMANTIC,
        note: Some("分片索引文档：无弹幕记录"),
      }),
      imported_at_ms: None,
      extensions: [doc_ext],
    }
    return {
      records: [],
      origins: [origin],
      origin_links: [],
      attachments: [
        { sha256: Bytes::from_array(@crypto.sha256(bytes)), data: bytes, },
      ],
      preservation: Some({ field_losses: [], note: Some(notes.join("\n")) }),
      weight_signals: [],
      relations: [],
      merge_groups: [],
    dedupe_report: None
    }
  }
  let items = match root_map.get("barrage_list") {
    Some(@jsonlib.Json::Array(arr)) => arr
    _ => raise @adapter_api.AdapterError::MalformedInput("barrage_list 不是数组")
  }
  // ---- 根级版本/产物标记 ----
  let mut upgrade_tip_ext : @v3.ExtensionPayload? = None
  match root_map.get("danuni") {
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
      let tip_json = @json_ext.jobj([
        ("meassage", @jsonlib.Json::string(tip_message)),
        ("version", @jsonlib.Json::string(tip_version)),
        ("data", @jsonlib.Json::string(tip_data)),
      ])
      notes.push(
        "检测到 v1/v2 版本标记（danuni tip）：version=\{tip_version} data=\{tip_data}；运行时检出有损的记录反向导出将带显式有损标记",
      )
      upgrade_tip_ext = Some(
        ext("danuni", @sem.TENCENT_UPGRADE_TIP_TYPE, tip_json.stringify()),
      )
    }
    _ => ()
  }
  match root_map.get("dan_any") {
    Some(@jsonlib.Json::Object(_)) =>
      notes.push("检测到 dan_any 产物标记（根级 dan_any 键）：不改变导入行为")
    _ => ()
  }
  let source_media : @v3.MediaIdentifier = {
    platform: @sem.TENCENT_PLATFORM,
    media_id: self.media_id,
  }
  let records : Array[@v3.DanmakuRecord] = []
  let origins : Array[@v3.OriginRecord] = []
  let links : Array[@v3.OriginLink] = []
  let losses : Array[@v3.FieldLoss] = []
  let mut index = 0
  for item in items {
    let tag = "[\{index}]"
    let map = match item {
      @jsonlib.Json::Object(m) => m
      _ => {
        losses.push({ field_path: "\{tag}", reason: "非对象元素，已跳过" })
        index += 1
        continue
      }
    }
    // ---- 反向转换器：dan_any 内嵌载体分发 ----
    let dan_any_str = match map.get(@sem.TENCENT_DAN_ANY_FIELD) {
      Some(@jsonlib.Json::String(s)) => s
      Some(_) =>
        raise @adapter_api.AdapterError::MalformedInput(
          "tencent \{tag} dan_any 字段非字符串（dan-any 内嵌载体已损坏）",
        )
      None => ""
    }
    match @sem.decode_dan_any(dan_any_str) {
      @sem.DanAnyDecodeResult::Lossy =>
        raise @adapter_api.AdapterError::LossyReimportRejected(
          "tencent \{tag} 有损转换产物不允许反向还原",
        )
      @sem.DanAnyDecodeResult::Invalid(reason) =>
        raise @adapter_api.AdapterError::MalformedInput("tencent \{tag} \{reason}")
      @sem.DanAnyDecodeResult::Restored(restored) => {
        let (origin, link) = restored_one(
          map,
          restored,
          tag,
          index,
          self.media_id,
          source_media,
          upgrade_tip_ext,
          losses,
        )
        records.push(restored)
        origins.push(origin)
        links.push(link)
        index += 1
        continue
      }
      @sem.DanAnyDecodeResult::Empty => ()
    }
    // ---- 原生路径 ----
    let one = import_native(
      map,
      tag,
      index,
      idp,
      self.media_id,
      source_media,
      upgrade_tip_ext,
      losses,
    )
    match one {
      Some(x) => {
        records.push(x.record)
        origins.push(x.origin)
        links.push(x.link)
      }
      None => ()
    }
    index += 1
  }
  {
    records,
    origins,
    origin_links: links,
    attachments: [
      { sha256: Bytes::from_array(@crypto.sha256(bytes)), data: bytes, },
    ],
    preservation: Some({ field_losses: losses, note: Some(notes.join("\n")) }),
    weight_signals: [],
    relations: [],
    merge_groups: [],
    dedupe_report: None
  }
}

///|
/// 无损还原路径：内嵌记录为权威，来源身份仍按原生字段重建（保留 vid/id/uid）。
fn restored_one(
  map : Map[String, @jsonlib.Json],
  restored : @v3.DanmakuRecord,
  tag : String,
  index : Int,
  media_id : String,
  source_media : @v3.MediaIdentifier,
  upgrade_tip_ext : @v3.ExtensionPayload?,
  losses : Array[@v3.FieldLoss],
) -> (@v3.OriginRecord, @v3.OriginLink) {
  let id_str = match json_to_int64(map.get("id")) {
    Some(v) => v.to_string()
    None => ""
  }
  let (author_id, vuid_used, uin_used) = author_of(map)
  let origin_id = @identity.origin_id_v1(
    @sem.TENCENT_PLATFORM,
    media_id=media_id,
    danmaku_id=id_str,
    author_id=author_id,
  )
  let extensions = build_extensions(
    map,
    id_str != "",
    vuid_used,
    uin_used,
    tag,
    losses,
    None,
    None,
  )
  // 打"语义来自内嵌载体"标记：导出侧据此继续写 dan_any，否则二次导出会从
  // tencent.render 的缺省回退，把竖排/双色等属性降级。
  extensions.push(
    ext(
      @sem.TENCENT_PLATFORM,
      @sem.TENCENT_EXT_RESTORED,
      @json_ext.jobj([("carrier", @jsonlib.Json::string(@sem.TENCENT_DAN_ANY_FIELD))])
        .stringify(),
    ),
  )
  match upgrade_tip_ext {
    Some(t) => extensions.push(t)
    None => ()
  }
  if id_str != "" {
    extensions.push(@json_ext.make_platform_id_ext(@sem.TENCENT_PLATFORM, id_str))
  }
  let origin : @v3.OriginRecord = {
    id: origin_id,
    platform: @sem.TENCENT_PLATFORM,
    format: "tencent.json",
    source_media: Some(source_media),
    source_danmaku: Some({ domain: @sem.TENCENT_PLATFORM, id: id_str, }),
    source_author: Some({ domain: @sem.TENCENT_PLATFORM, id: author_id, }),
    adapter_id: TENCENT_JSON_ID,
    adapter_version: TENCENT_JSON_ADAPTER_VERSION,
    fidelity: Some({
      byte_fidelity: @v3.FIDELITY_EXACT_BYTE,
      semantic_fidelity: @v3.FIDELITY_EXACT_SEMANTIC,
      note: Some("标准语义由 dan-any 内嵌无损还原（content_digest 复核通过）"),
    }),
    imported_at_ms: None,
    extensions,
  }
  let link : @v3.OriginLink = {
    record_id: restored.id,
    origins: [
      {
        origin_id,
        locator: Some({
          locator: @v3.RecordLocator_Locator::Ordinal(index.reinterpret_as_uint()),
        }),
        raw: None,
      },
    ],
  }
  (origin, link)
}

///|
/// 作者 ID：vuid 优先（官方发送者 ID），其次 uin，最后 anonymous。
///
/// `vuid`/`uin` 若是**数字**形态（官方 JSON 里 vuid 是字符串、uin 不出现，
/// 但代理层/畸形数据可能出现数字），也照常取用 —— 它本来就是身份，不该因为
/// 带错类型就整个丢失。取用时返回 true，让扩展载荷知道这两个键已被承接。
/// 返回 `(author_id, vuid_used, uin_used)`，后两者分别表示该键是否已被 Author.id 承载
/// （两键独立判断：vuid 获胜时 uin 仍未承载，必须保留到扩展里，不能一并跳过）。
fn author_of(map : Map[String, @jsonlib.Json]) -> (String, Bool, Bool) {
  // vuid：字符串优先，其次数字形态
  let vuid_str = match jstr_opt(map, "vuid") {
    Some(s) if s != "" => Some(s)
    _ =>
      match json_to_int64(map.get("vuid")) {
        Some(v) if v != 0L => Some(v.to_string())
        _ => None
      }
  }
  let uin_str = match json_to_int64(map.get("uin")) {
    Some(v) if v != 0L => Some(v.to_string())
    _ => None
  }
  match vuid_str {
    Some(s) => {
      let out : (String, Bool, Bool) = (s, true, false)
      out
    }
    None => {
      match uin_str {
        Some(s) => {
          let out : (String, Bool, Bool) = (s, false, true)
          out
        }
        None => {
          let out : (String, Bool, Bool) = ("anonymous", false, false)
          out
        }
      }
    }
  }
}

///|
/// 原生路径的导入：返回 None 表示该条被跳过（空文本 / 缺 content）
fn import_native(
  map : Map[String, @jsonlib.Json],
  tag : String,
  index : Int,
  idp : &@identity.RecordIdProvider,
  media_id : String,
  source_media : @v3.MediaIdentifier,
  upgrade_tip_ext : @v3.ExtensionPayload?,
  losses : Array[@v3.FieldLoss],
) -> ImportedOne? {
  // ---- 内容（空文本跳过）----
  let content = match jstr_opt(map, "content") {
    Some(s) => s
    None => {
      losses.push({
        field_path: "\{tag}.content",
        reason: "content 缺失或非字符串，已跳过该条",
      })
      return None
    }
  }
  if content == "" {
    losses.push({
      field_path: "\{tag}.content",
      reason: "空文本弹幕已跳过（标准模型拒绝空内容），原始字节保留",
    })
    return None
  }
  // ---- ID ----
  let id_str = match json_to_int64(map.get("id")) {
    Some(v) => v.to_string()
    None => ""
  }
  let record_id = if id_str == "" {
    idp.new_record_id()
  } else {
    id_str
  }
  let (author_id, vuid_used, uin_used) = author_of(map)
  let origin_id = @identity.origin_id_v1(
    @sem.TENCENT_PLATFORM,
    media_id=media_id,
    danmaku_id=id_str,
    author_id=author_id,
  )
  // ---- 时间（已是毫秒）----
  let position_ms : UInt32? = match json_to_int64(map.get("time_offset")) {
    Some(v) =>
      match @sem.ms_to_position_ms(v) {
        Some(ms) => Some(ms)
        None => {
          losses.push({
            field_path: "\{tag}.time_offset",
            reason: "time_offset=\{v} 非法（负数或超出毫秒上限），时间置空",
          })
          None
        }
      }
    None => {
      losses.push({
        field_path: "\{tag}.time_offset",
        reason: "time_offset 缺失或非数字，时间置空（v2 用 parseInt||0 静默当 0）",
      })
      None
    }
  }
  // ---- 发送时间（Unix 秒）----
  let send_time : @protobuf.Timestamp? = match json_to_int64(map.get("create_time")) {
    Some(v) =>
      if v > 0L {
        let (secs, nanos) = @sem.unix_secs_to_timestamp(v)
        Some({ seconds: secs, nanos, })
      } else {
        losses.push({
          field_path: "\{tag}.create_time",
          reason: "create_time=\{v} 非正，不伪造 send_time",
        })
        None
      }
    None => {
      losses.push({
        field_path: "\{tag}.create_time",
        reason: "create_time 缺失，不伪造 send_time（v2 填导入时刻，计划 §5.2）",
      })
      None
    }
  }
  // ---- 定位（track_type）----
  let track = match jint_opt(map, "track_type") {
    Some(v) => v
    None => 0
  }
  let placement = @sem.track_to_placement(track)
  // 0=横向滚动、1=顶部弹幕（见 sem.mbt 的 TENCENT_TRACK_TOP 证据）都能表达；
  // 其它未知值（线上 138110 条从未出现）→ UNSPECIFIED + FieldLoss，不静默降级。
  if track != 0 && @sem.is_top(track) == false {
    losses.push({
      field_path: "\{tag}.track_type",
      reason: "track_type=\{track} 在 v3 Placement 里没有对应值，置 UNSPECIFIED（原始值保留于 tencent.render）",
    })
  }
  // ---- 颜色（gradient_colors[0] 才是主色）----
  let mut color_argb : UInt32? = None
  let mut gradient : @v3.TextGradient? = None
  let mut style : SpotStyle? = None
  match jstr_opt(map, "content_style") {
    Some(s) =>
      if s != "" {
        match parse_content_style(s) {
          Some(st) => {
            style = Some(st)
            match @sem.parse_hex_rgb(st.primary) {
              Some(c) => color_argb = Some(c)
              None =>
                losses.push({
                  field_path: "\{tag}.content_style",
                  reason: "content_style 主色 \"\{st.primary}\" 不是合法 6 位 hex，不置 color_argb（原始串保留于 tencent.color）",
                })
            }
            // 双色渐变进标准 TextGradient（2026-12-01 D9）；不再记 FieldLoss。
            if st.gradient.length() >= 2 {
              let l = @sem.parse_hex_rgb(st.gradient[0])
              let r = @sem.parse_hex_rgb(st.gradient[1])
              match (l, r) {
                (Some(lv), Some(rv)) =>
                  if @sem.is_gradient(lv, rv) {
                    gradient = Some(@color.gradient_two(lv, rv))
                  }
                _ => ()
              }
            }
          }
          None =>
            losses.push({
              field_path: "\{tag}.content_style",
              reason: "content_style 不是合法 JSON 对象，不置 color_argb（原始串保留于 tencent.color）",
            })
        }
      }
    None => ()
  }
  // ---- 语义体 ----
  let data_sem : @v3.Danmaku = {
    time: match position_ms {
      Some(ms) => Some({ position_ms: ms, duration_ms: None, })
      None => None
    },
    author: Some({
      id: Some({ domain: @sem.TENCENT_PLATFORM, id: author_id, }),
    }),
    classification: Some({ tags: [], }),
    appearance: Some({
      placement,
      font: Some({
        // 格式无字号字段
        size_px: None,
        color_argb,
        // 格式无透明度字段
        opacity: None,
        gradient, bold: None,
      }),
    }),
    content: Some({ body: @v3.DanmakuContent_Body::Text(content) }),
    send_time,
  }
  let record : @v3.DanmakuRecord = {
    id: record_id,
    data: Some(data_sem),
    content_digest: Some(@digest.semantic_digest(data_sem)),
  }
  let extensions = build_extensions(
    map,
    id_str != "",
    vuid_used,
    uin_used,
    tag,
    losses,
    style,
    Some(track),
  )
  match upgrade_tip_ext {
    Some(t) => extensions.push(t)
    None => ()
  }
  if id_str != "" {
    extensions.push(@json_ext.make_platform_id_ext(@sem.TENCENT_PLATFORM, id_str))
  }
  let semantic_fidelity = if losses
    .iter()
    .any(l => l.field_path.has_prefix(tag + ".")) {
    @v3.FIDELITY_PARTIAL
  } else {
    @v3.FIDELITY_EXACT_SEMANTIC
  }
  let origin : @v3.OriginRecord = {
    id: origin_id,
    platform: @sem.TENCENT_PLATFORM,
    format: "tencent.json",
    source_media: Some(source_media),
    source_danmaku: Some({ domain: @sem.TENCENT_PLATFORM, id: id_str, }),
    source_author: Some({ domain: @sem.TENCENT_PLATFORM, id: author_id, }),
    adapter_id: TENCENT_JSON_ID,
    adapter_version: TENCENT_JSON_ADAPTER_VERSION,
    fidelity: Some({
      byte_fidelity: @v3.FIDELITY_EXACT_BYTE,
      semantic_fidelity,
      note: None,
    }),
    imported_at_ms: None,
    extensions,
  }
  let link : @v3.OriginLink = {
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
  }
  Some({ record, origin, link })
}


///| 统一流式接口：所有 adapter 都以 parse_stream(self) 创建有状态会话。
pub impl @adapter_api.StreamParsable for TencentJsonAdapter with fn new_stream(self) -> @adapter_api.ChunkAccumulatingStream {
  @adapter_api.ChunkAccumulatingStream::new(self)
}


///| 逐 item 单遍解析能力。
pub fn TencentJsonAdapter::streaming(self : TencentJsonAdapter) -> @import_contract.StreamingAdapter {
  {
    carrier: fn() {
      @import_contract.CarrierSpec::JsonItems({
        array_keys: ["barrage_list"],
      })
    },
    parse_context: fn(prefix : Bytes) -> @import_contract.ImportContext? {
      @import_contract.json_context(
        prefix,
        fn(mini : Bytes, idp : &@identity.RecordIdProvider) -> @v3.ImportBatch? {
          let adapter : &@adapter_api.DanmakuAdapter = self
          let r : Result[@v3.ImportBatch, Error] = try Ok(
            adapter.import_bytes(mini, idp),
          ) catch {
            e => Err(e)
          }
          match r {
            Ok(b) => Some(b)
            Err(_) => None
          }
        },
        fn(_n) { false },
        fn(o, _ordinal) { o },
      )
    },
  }
}
