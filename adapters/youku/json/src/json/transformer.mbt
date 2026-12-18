// 优酷弹幕 JSON 导出 Transformer（v2 无导出实现，本文件为 v3 新增）。
//
// 输出形态 = **mtop 内层**（与官方 mopen.youku.danmu.list 的 data.result 同构）：
//   {"code":1,"cost":"0",
//    "data":{"result":[{"id":"<id>","aid":A,"iid":"..","content":"..",
//                       "createtime":"YYYY-MM-DD HH:mm:ss","ct":C,
//                       "extFields":{...},"level":L,"lid":0,"mat":M,"ouid":"..",
//                       "playat":MS,"propertis":"<原始串或重建串>","status":S,
//                       "type":T,"uid":"..","uid2":U,"ver":V,
//                       "likeShow"?,"showDigRank"?,"replies"?,"dan_any"?}],
//           "count":N,"scm":"0"},
//    "dan_any":{<产物客户端信息>}}
//
// 规则：
// - `playat` 直接写 position_ms（毫秒）
// - `propertis`：**优先整段回放原始串**（youku.style.property_raw），无原始串时按各扩展载荷
//   里存的原始键值重建；某键不在扩展里则按标准语义合成（pos ← placement_to_pos、
//   color ← color_argb）。size/alpha 只在扩展里有原始值时才写（不回填默认值）。
// - `id` 写成十进制字符串（原字段是 number，但超 2^53 的风险留给消费方显式处理）
// - `createtime`：send_time → "YYYY-MM-DD HH:mm:ss"（北京时间）；send_time 缺失时**不写该键**
// - `dan_any`：反向载体（见下）
//
// 格式边界（不可表达，非静默）：
// - `size_px`/`opacity`/`bold` 不进产物（格式没有这些字段，官方客户端也不读）
// - SCROLL_LTR 折叠为 pos=3（优酷无逆向滚动）
//
// 反向载体（§22/§23）：
// - 带 youku 来源 且非内嵌还原标记 → 直接还原，无 dan_any
// - v1/v2 升级产物 + 运行时检出有损 → 强制 dan_any="lossy"
// - 内嵌还原标记 / 无来源 → Embed：dan_any=hex(DanmakuRecord)；Lossy：dan_any="lossy"

///|
pub const YOUKU_JSON_TRANSFORMER_ID : String = "dan_any.transformer.youku-json"

///|
const YOUKU_TRANSFORMER_VERSION : String = "0.1.0"

///|
#derive(Eq, Debug)
pub struct YoukuJsonTransformer {
  embed : @sem.YoukuEmbedMode
}

///|
pub fn YoukuJsonTransformer::new() -> Self {
  { embed: @sem.YoukuEmbedMode::Embed }
}

///|
pub fn YoukuJsonTransformer::with_options(embed : @sem.YoukuEmbedMode) -> Self {
  { embed, }
}

///|
pub impl @adapter_api.DanmakuTransformer for YoukuJsonTransformer with fn info(
  self,
) -> @adapter_api.AdapterInfo {
  ignore(self)
  {
    id: YOUKU_JSON_TRANSFORMER_ID,
    version: YOUKU_TRANSFORMER_VERSION,
    platform: "youku", carrier: "json", format_version: None, source: None,
  }
}

///|
fn ext_str(m : Map[String, @jsonlib.Json], key : String) -> String? {
  match m.get(key) {
    Some(@jsonlib.Json::String(s)) => Some(s)
    _ => None
  }
}

///|
fn add(pairs : Array[(String, @jsonlib.Json)], key : String, v : @jsonlib.Json) -> Unit {
  pairs.push((key, v))
}

///|
/// 各专用载荷的键顺序（写出时按此顺序铺，保证两次导出字节一致）
fn payload_order() -> Array[String] {
  [
    @sem.YOUKU_EXT_COLOR,
    @sem.YOUKU_EXT_SKIN,
    @sem.YOUKU_EXT_REPLY,
    @sem.YOUKU_EXT_EFFECT,
    @sem.YOUKU_EXT_STYLE,
    @sem.YOUKU_EXT_PROP,
  ]
}

///|
/// 重建 propertis。
/// 返回 None = **源侧本来就没有 propertis**（或它是畸形非字符串值），此时导出侧不写该键，
/// 避免把"缺失"变成"带默认值的存在"（要求 (b) 不合成缺失字段）。
fn rebuild_propertis(
  origin : @v3.OriginRecord?,
  d : @v3.Danmaku,
) -> String? {
  let style = match origin {
    Some(o) => ext_obj(o, @sem.YOUKU_EXT_STYLE)
    None => Map([])
  }
  // 原始串优先（官方也是把一份 JSON 串原样塞进 propertis）
  match ext_str(style, "property_raw") {
    Some(raw) => return Some(raw)
    None => ()
  }
  // 源侧 propertis 非字符串（畸形）：原值在 raw 里，导出侧不合成字符串版本
  if raw_has_propertis(origin) {
    return None
  }
  // 源侧完全没有 propertis：不合成
  if !source_had_propertis(origin) {
    return None
  }
  let pairs : Array[(String, @jsonlib.Json)] = []
  match origin {
    Some(o) =>
      for pt in payload_order() {
      let m = ext_obj(o, pt)
      if pt == @sem.YOUKU_EXT_STYLE {
        // style 里的 property_raw 已在上面处理过；其余键（size/alpha/appVersion/stream）
        for key in ["size", "alpha", "appVersion", "stream"] {
          match m.get(key) {
            Some(v) => add(pairs, key, v)
            None => ()
          }
        }
      } else {
        for key in m.keys() {
          match m.get(key) {
            Some(v) => add(pairs, key, v)
            None => ()
          }
        }
      }
      }
    None => ()
  }
  // pos：扩展无原始值 → 按 placement
  let mut has_pos = false
  for p in pairs {
    if p.0 == "pos" {
      has_pos = true
    }
  }
  if !has_pos {
    let pos = match d.appearance {
      Some(a) => @sem.placement_to_pos(a.placement)
      None => 3
    }
    add(pairs, "pos", @jsonlib.Json::number(pos.to_double()))
  }
  // color：扩展无原始值 → 按 color_argb 合成（取 RGB，丢 alpha）
  let mut has_color = false
  for p in pairs {
    if p.0 == "color" {
      has_color = true
    }
  }
  if !has_color {
    match d.appearance {
      Some(a) =>
        match a.font {
          Some(f) =>
            match f.color_argb {
              Some(c) =>
                add(
                  pairs,
                  "color",
                  @jsonlib.Json::number(
                    (c & 16777215U).to_double(),
                  ),
                )
              None => ()
            }
          None => ()
        }
      None => ()
    }
  }
  Some(@json_ext.jobj(pairs).stringify())
}

///|
/// 源 item 是否有 propertis 键（任何形态）。用 doc 之外的判据：
/// 有 property_raw → 字符串形态；有 prop/color/skin/reply/effect/style 任一载荷 → 解析过。
fn source_had_propertis(origin : @v3.OriginRecord?) -> Bool {
  match origin {
    Some(o) =>
      o.extensions.iter().any(e => {
        let pt = e.payload_type
        pt == @sem.YOUKU_EXT_PROP ||
        pt == @sem.YOUKU_EXT_COLOR ||
        pt == @sem.YOUKU_EXT_SKIN ||
        pt == @sem.YOUKU_EXT_REPLY ||
        pt == @sem.YOUKU_EXT_EFFECT ||
        pt == @sem.YOUKU_EXT_STYLE
      })
    None => false
  }
}

///|
/// 源 item 的 propertis 是非字符串畸形值（已进 raw）
fn raw_has_propertis(origin : @v3.OriginRecord?) -> Bool {
  match origin {
    Some(o) => ext_obj(o, @sem.YOUKU_EXT_RAW).contains("propertis")
    None => false
  }
}

///|
///|
/// 分片导出会话：状态由闭包捕获（游标 + 原始循环的局部变量），每片最多处理 budget 条记录。
pub struct YoukuJsonExportSession {
  step_fn : (Int) -> @adapter_api.ExportStep raise
}

///|
pub fn YoukuJsonExportSession::new(t : YoukuJsonTransformer, batch : @v3.DanmakuBundle) -> YoukuJsonExportSession raise {
  YoukuJsonExportSession::new_with_state(t, batch)
}

///|
pub fn YoukuJsonExportSession::new_with_state(t : YoukuJsonTransformer, batch : @v3.DanmakuBundle) -> YoukuJsonExportSession raise {

  // record_id → youku origin（只认 youku，且保留首个——多条来源时不能绑到别平台）
  let origin_by_record : Map[String, @v3.OriginRecord] = Map([])
  for link in batch.origin_links {
    if origin_by_record.contains(link.record_id) {
      continue
    }
    for att in link.origins {
      for o in batch.origins {
        if o.id == att.origin_id && o.platform == @sem.YOUKU_PLATFORM {
          if !origin_by_record.contains(link.record_id) {
            origin_by_record[link.record_id] = o
          }
        }
      }
    }
  }
  let result : Array[@jsonlib.Json] = []
  let total = batch.records.length()
  let mut cursor = 0
  let finish = fn() -> Bytes raise {

  // ---- envelope 级文档元数据回放（youku.doc）----
  // mtop 的 api/ret/traceId/v、CDN 的 message/extendData/success/msgCode/msgInfo/
  // httpStatusCode 都是官方 envelope 的一等字段，不能因为导出就丢。
  // code/cost/count/scm 由本次内容重算（它们是游标/条数，不是可搬运常量）。
  // 按固定键序收集（不用 Map 迭代，保证两次导出字节一致）
  let replay_keys = [
    "message", "extendData", "success", "msgCode", "msgInfo", "httpStatusCode", "interval",
    "total", "next", "api", "ret", "traceId", "v",
  ]
  let extra_doc : Array[(String, @jsonlib.Json)] = []
  let mut doc_scanned = false
  for o in batch.origins {
    if doc_scanned {
      break
    }
    let m = ext_obj(o, @sem.YOUKU_EXT_DOC)
    if m.keys().to_array().length() > 0 {
      doc_scanned = true
      for key in replay_keys {
        match m.get(key) {
          Some(v) => extra_doc.push((key, v))
          None => ()
        }
      }
    }
  }
  // ---- 媒体编号（客户端信息用）----
  let mut media_id = ""
  for o in batch.origins {
    match o.source_media {
      Some(m) =>
        if media_id == "" && m.media_id != "" {
          media_id = m.media_id
        }
      None => ()
    }
  }
  let doc = @json_ext.jobj([
    ("result", @jsonlib.Json::array(result)),
    ("count", @jsonlib.Json::number(result.length().to_double())),
    ("scm", @jsonlib.Json::string("0")),
  ])
  // 根级 dan_any 写成**结构化对象**（与 mgtv/tencent 一致；字符串形态会让
  // 面向对象的消费方解析失败）
  let info_fields : Array[(String, @jsonlib.Json)] = []
  if t.embed != @sem.YoukuEmbedMode::Pure {
    let client = @sem.client_info(
      YOUKU_JSON_TRANSFORMER_ID,
      YOUKU_TRANSFORMER_VERSION,
      media_id,
    )
    for pair in client.fields() {
      info_fields.push((pair.0, @jsonlib.Json::string(pair.1)))
    }
  }
  let root_pairs : Array[(String, @jsonlib.Json)] = [
    ("code", @jsonlib.Json::number(1.0)),
    ("cost", @jsonlib.Json::string("0")),
  ]
  for pair in extra_doc {
    root_pairs.push(pair)
  }
  root_pairs.push(("data", doc))
  if t.embed != @sem.YoukuEmbedMode::Pure {
    root_pairs.push((@sem.YOUKU_DAN_ANY_FIELD, @json_ext.jobj(info_fields)))
  }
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
    let origin : @v3.OriginRecord? = origin_by_record.get(r.id)
    let raw = match origin {
      Some(o) => ext_obj(o, @sem.YOUKU_EXT_RAW)
      None => Map([])
    }
    let signals = match origin {
      Some(o) => ext_obj(o, @sem.YOUKU_EXT_SIGNALS)
      None => Map([])
    }
    let media = match origin {
      Some(o) => ext_obj(o, @sem.YOUKU_EXT_MEDIA)
      None => Map([])
    }
    let item : Array[(String, @jsonlib.Json)] = []
    // ---- id（来源身份优先；全程十进制字符串）----
    let id_str = match origin {
      Some(o) =>
        match o.source_danmaku {
          Some(sd) if sd.id != "" => sd.id
          _ => r.id
        }
      None => r.id
    }
    add(item, "id", @jsonlib.Json::string(id_str))
    // ---- aid / iid（media 载荷优先；退化到 source_media）----
    match media.get("aid") {
      Some(v) => add(item, "aid", v)
      None =>
        match raw.get("aid") {
          Some(v) => add(item, "aid", v)
          None => ()
        }
    }
    match media.get("iid") {
      Some(v) => add(item, "iid", v)
      None => {
        match origin {
          Some(o) =>
            match o.source_media {
              Some(m) if m.media_id != "" =>
                add(item, "iid", @jsonlib.Json::string(m.media_id))
              _ => ()
            }
          None => ()
        }
      }
    }
    add(item, "content", @jsonlib.Json::string(@text.content_text(d.content)))
    // ---- createtime（send_time 缺失则不写；raw 里的非字符串原值稍后回放）----
    let mut wrote_createtime = false
    match d.send_time {
      Some(ts) =>
        match @sem.unix_secs_to_createtime(ts.seconds) {
          Some(s) => {
            add(item, "createtime", @jsonlib.Json::string(s))
            wrote_createtime = true
          }
          None => ()
        }
      None => ()
    }
    // ---- uid（作者；anonymous 时不写，让消费方按缺省处理）----
    let mut wrote_uid = false
    match d.author {
      Some(a) =>
        match a.id {
          Some(id) =>
            if id.id != "" && id.id != "anonymous" {
              add(item, "uid", @jsonlib.Json::string(id.id))
              wrote_uid = true
            }
          None => ()
        }
      None => ()
    }
    // ---- raw 其余键（固定顺序：先官方 item 常见序，再未知键按名序）----
    let known_order = [
      "ct", "level", "lid", "mat", "ouid", "status", "type", "uid2", "ver", "likeShow",
      "showDigRank", "replies",
    ]
    for key in known_order {
      match raw.get(key) {
        Some(v) => add(item, key, v)
        None => ()
      }
    }
    // raw 里可能存着**形态不符**的 createtime/uid（标准侧没消费），要回放；
    // 但标准侧已写出的同名键不能被 raw 覆盖（jobj 是 Map，后写者胜）。
    let extra_keys : Array[String] = raw
      .keys()
      .to_array()
      .filter(k => {
        let mut known = false
        for kk in known_order {
          if kk == k {
            known = true
          }
        }
        // propertis 不再无条件排除：非字符串畸形值在 raw 里，标准侧不合成时必须回放
        if known || k == "id" || k == "aid" || k == "content" {
          return false
        }
        if k == "createtime" && wrote_createtime {
          return false
        }
        // uid：标准侧已写出时跳过 raw（避免覆盖）；未写出（anonymous/缺失）时回放原值
        if k == "uid" {
          !wrote_uid
        } else {
          true
        }
      })
    extra_keys.sort()
    for key in extra_keys {
      match raw.get(key) {
        Some(v) => add(item, key, v)
        None => ()
      }
    }
    // ---- playat（毫秒）----
    // time 缺失时不写：raw 里若有原始（非法）playat 让它站着，否则该键干脆不出现。
    // 写成 0 会把"导入时已记 FieldLoss 的非法值"变成"真实的 0 毫秒"（tencent 同款缺陷）。
    match d.time {
      Some(t) => add(item, "playat", @jsonlib.Json::number(t.position_ms.to_double()))
      None => ()
    }
    // ---- propertis（源侧没有就不写，不合成默认值）----
    match rebuild_propertis(origin, d) {
      Some(v) => add(item, "propertis", @jsonlib.Json::string(v))
      None => ()
    }
    // ---- extFields（signals 全量回放；空则不写键）----
    if signals.keys().to_array().length() > 0 {
      let ef : Array[(String, @jsonlib.Json)] = []
      for key in ["grade", "aigc", "voteUp"] {
        match signals.get(key) {
          Some(v) => ef.push((key, v))
          None => ()
        }
      }
      for key in signals.keys() {
        let mut known = false
        for kk in ["grade", "aigc", "voteUp"] {
          if kk == key {
            known = true
          }
        }
        if !known {
          match signals.get(key) {
            Some(v) => ef.push((key, v))
            None => ()
          }
        }
      }
      add(item, "extFields", @json_ext.jobj(ef))
    }
    // ---- 反向载体 ----
    let restored = match origin {
      Some(o) =>
        o.extensions.iter().any(e => e.payload_type == @sem.YOUKU_EXT_RESTORED)
      None => false
    }
    let upgrade_lossy = match origin {
      Some(o) => @sem.is_upgrade_lossy(o)
      None => false
    }
    // "原生 youku 来源"必须是**原生字段**来源：平台/格式都对，且不是内嵌还原产物。
    // 跨格式来源（bili/mgtv/tencent…）必须走载体，否则重导入会按 youku 原生路径
    // 解析一条本来不是 youku 的记录（丢 TAG_ADVANCED/Native、错挂 youku 作者域）。
    let native_youku = match origin {
      Some(o) =>
        o.platform == @sem.YOUKU_PLATFORM &&
        o.format == "youku.json" &&
        !restored
      None => false
    }
    let needs_carrier = !native_youku
    if t.embed == @sem.YoukuEmbedMode::Pure {
      ()
    } else if upgrade_lossy || (needs_carrier && t.embed == @sem.YoukuEmbedMode::Lossy) {
      add(item, @sem.YOUKU_DAN_ANY_FIELD, @jsonlib.Json::string(@sem.YOUKU_LOSSY_FLAG))
    } else if needs_carrier {
      add(item, @sem.YOUKU_DAN_ANY_FIELD, @jsonlib.Json::string(@sem.encode_dan_any(r)))
    }
    result.push(@json_ext.jobj(item))
    }
    if cursor < total {
      return @adapter_api.ExportStep::Running(cursor, total)
    }
    @adapter_api.ExportStep::Done(finish())
  }
  { step_fn, }
}

///|
pub fn YoukuJsonExportSession::step(
  self : YoukuJsonExportSession,
  budget : Int,
) -> @adapter_api.ExportStep raise {
  (self.step_fn)(budget)
}

pub impl @adapter_api.DanmakuTransformer for YoukuJsonTransformer with fn export_bytes(
  self,
  batch : @v3.DanmakuBundle,
) -> Bytes raise {
  let session = YoukuJsonExportSession::new(self, batch)
  match session.step(0) {
    @adapter_api.ExportStep::Done(bytes) => bytes
    @adapter_api.ExportStep::Running(_, _) => Bytes::make(0, b'\x00')
  }}

///|
pub fn YoukuJsonExportSession::new_with_config(
  t : YoukuJsonTransformer,
  batch : @v3.DanmakuBundle,
  config : Bytes,
) -> YoukuJsonExportSession raise {
  let policy = @adapter_api.decode_embed_policy_export_option(
    @adapter_api.DanmakuTransformer::info(t).id,
    config,
  )
  let effective = match policy {
    Some(@adapter_api.ExportEmbedPolicy::Lossy) =>
      YoukuJsonTransformer::with_options(@sem.YoukuEmbedMode::Lossy)
    Some(@adapter_api.ExportEmbedPolicy::Embed) =>
      YoukuJsonTransformer::with_options(@sem.YoukuEmbedMode::Embed)
    Some(@adapter_api.ExportEmbedPolicy::Pure) =>
      YoukuJsonTransformer::with_options(@sem.YoukuEmbedMode::Pure)
    None => t
  }
  YoukuJsonExportSession::new(effective, batch)
}

///|
pub impl @adapter_api.DanmakuTransformer for YoukuJsonTransformer with fn export_bytes_with_config(
  self,
  batch : @v3.DanmakuBundle,
  config : Bytes,
) -> Bytes raise {
  let session = YoukuJsonExportSession::new_with_config(self, batch, config)
  match session.step(0) {
    @adapter_api.ExportStep::Done(bytes) => bytes
    @adapter_api.ExportStep::Running(_, _) => Bytes::make(0, b'\x00')
  }
}
