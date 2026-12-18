// 爱壹帆 / 酷播弹幕 JSON 导出 Transformer（v2 无此平台，本文件为 v3 新增）。
//
// 输出形态 = **Web 通道形态**（用户 2026-11-29 定案）：
//   {"ret":200,
//    "data":{"code":0,"msg":null,
//            "info":[{"guid":"..","contxt":"..","second":322.605,"position":0,
//                     "color":"#ffffff","font":"","nickName":"..","avatar":"..",
//                     "country":"..","userKey":"..","prefix":3,"good":0,"gid":0,
//                     "lid":35448,"vid":877900,"cid":1,"id":0,"addTime":"..",
//                     "isDeleted":0,"isOfficalUP":false,"processContext":null,
//                     "reportCount":0,"isLike":false,"dan_any"?}]},
//    "msg":null,
//    "dan_any":{<产物客户端信息>}}
//
// 为什么选 Web 形态：字段集是 App 通道的超集（多 addTime/font/gid/lid/vid/cid/id/
// isDeleted/isOfficalUP/processContext/reportCount），且 second 是浮点 ——
// 用 App 形态会把毫秒精度截掉、并丢掉 11 个字段。
//
// 规则：
// - `second` = position_ms / 1000（浮点，最多 3 位小数）
// - `position` ← placement_to_position（TOP=1 / BOTTOM=2 / 其余=0）
// - `color`：**优先 style.color_raw 整段回放**（保留大小写与 6/8 位形态）；
//   无原串时按 color_argb 格式化；源侧 color 不存在则不写该键（不合成）
// - `addTime`：time 载荷原串回放（**不参与任何时间计算**）
// - `font`：style.font_raw 回放；源侧没有则不写
// - 空文本等不可表达情形不静默：见下"格式边界"
// - `dan_any`：反向载体（见下）
//
// 格式边界（不可表达，非静默）：
// - `size_px`/`opacity`/`bold` 不进产物（格式没有这些字段，官方客户端也不读）
// - SCROLL_LTR 折叠为 position=0（爱壹帆无逆向滚动）
// - send_time 不写 addTime（addTime 语义是"发布者本地墙钟"，不是绝对时刻）
//
// 反向载体（§22/§23）：
// - 带 aiyifan 来源 且非内嵌还原标记 → 直接还原，无 dan_any
// - v1/v2 升级产物 + 运行时检出有损 → 强制 dan_any="lossy"
// - 内嵌还原标记 / 无来源 / 跨格式来源 → Embed：dan_any=hex(DanmakuRecord)；Lossy：dan_any="lossy"

///|
pub const AIYIFAN_JSON_TRANSFORMER_ID : String = "dan_any.transformer.aiyifan-json"

///|
const AIYIFAN_TRANSFORMER_VERSION : String = "0.1.0"

///|
#derive(Eq, Debug)
pub struct AiyifanJsonTransformer {
  embed : @sem.AiyifanEmbedMode
}

///|
pub fn AiyifanJsonTransformer::new() -> Self {
  { embed: @sem.AiyifanEmbedMode::Embed }
}

///|
pub fn AiyifanJsonTransformer::with_options(embed : @sem.AiyifanEmbedMode) -> Self {
  { embed, }
}

///|
pub impl @adapter_api.DanmakuTransformer for AiyifanJsonTransformer with fn info(
  self,
) -> @adapter_api.AdapterInfo {
  ignore(self)
  {
    id: AIYIFAN_JSON_TRANSFORMER_ID,
    version: AIYIFAN_TRANSFORMER_VERSION,
    platform: "aiyifan", carrier: "json", format_version: None, source: None,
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
/// 内容取值（Text/Native 都取原文；RichText 不支持 → 空串）
fn content_text(c : @v3.DanmakuContent?) -> String {
  match c {
    Some(cc) =>
      match cc.body {
        @v3.DanmakuContent_Body::Text(t) => t
        @v3.DanmakuContent_Body::Native(b) => {
          let s : Result[String, Error] = try {
            Ok(@utf8.decode(b.clamped_view()))
          } catch {
            _ => Err(Failure("native content decode failed"))
          }
          match s {
            Ok(t) => t
            Err(_) => ""
          }
        }
        _ => ""
      }
    None => ""
  }
}

///|
/// item 顶层键的写出顺序（固定顺序保证两次导出字节一致）。
/// 该顺序取自官方 Web 通道响应实测字段序。
fn web_item_key_order() -> Array[String] {
  [
    "isLike",
    "guid",
    "contxt",
    "color",
    "font",
    "isDeleted",
    "second",
    "addTime",
    "position",
    "reportCount",
    "gid",
    "nickName",
    "avatar",
    "country",
    "prefix",
    "isOfficalUP",
    "bigV",
    "good",
    "processContext",
    "uid",
    "vid",
    "lid",
    "cid",
    "userKey",
    "id",
  ]
}

///|
///|
/// 分片导出会话：状态由闭包捕获（游标 + 原始循环的局部变量），每片最多处理 budget 条记录。
pub struct AiyifanJsonExportSession {
  step_fn : (Int) -> @adapter_api.ExportStep raise
}

///|
pub fn AiyifanJsonExportSession::new(t : AiyifanJsonTransformer, batch : @v3.DanmakuBundle) -> AiyifanJsonExportSession raise {
  AiyifanJsonExportSession::new_with_state(t, batch)
}

///|
pub fn AiyifanJsonExportSession::new_with_state(t : AiyifanJsonTransformer, batch : @v3.DanmakuBundle) -> AiyifanJsonExportSession raise {

  // record_id → aiyifan origin（只认 aiyifan，且保留首个——多条来源时不能绑到别平台）
  let origin_by_record : Map[String, @v3.OriginRecord] = Map([])
  for link in batch.origin_links {
    if origin_by_record.contains(link.record_id) {
      continue
    }
    for att in link.origins {
      for o in batch.origins {
        if o.id == att.origin_id && o.platform == @sem.AIYIFAN_PLATFORM {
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

  // ---- envelope 级文档元数据回放（aiyifan.doc）----
  // ret/msg（顶层）与 data.code/data.msg（内层）是四个不同字段，统一存在 doc 里，
  // 用 data_code/data_msg 前缀避免同名覆盖。按固定键序收集（不用 Map 迭代，
  // 保证两次导出字节一致）。
  let extra_doc : Array[(String, @jsonlib.Json)] = []
  let mut doc_scanned = false
  for o in batch.origins {
    if doc_scanned {
      break
    }
    let m = ext_obj(o, @sem.AIYIFAN_EXT_DOC)
    if m.keys().to_array().length() > 0 {
      doc_scanned = true
      for key in ["ret", "msg", "data_code", "data_msg"] {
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
  let client = @sem.client_info(
    AIYIFAN_JSON_TRANSFORMER_ID,
    AIYIFAN_TRANSFORMER_VERSION,
    media_id,
  )
  // ---- 根级：ret / msg / data / dan_any ----
  let root_pairs : Array[(String, @jsonlib.Json)] = []
  let mut wrote_ret = false
  for pair in extra_doc {
    if pair.0 == "ret" {
      root_pairs.push(pair)
      wrote_ret = true
    }
  }
  if !wrote_ret {
    root_pairs.push(("ret", @jsonlib.Json::number(200.0)))
  }
  let mut wrote_root_msg = false
  for pair in extra_doc {
    if pair.0 == "msg" {
      root_pairs.push(pair)
      wrote_root_msg = true
    }
  }
  if !wrote_root_msg {
    root_pairs.push(("msg", @jsonlib.Json::null()))
  }
  // ---- data 内层：code / msg / info ----
  let data_pairs : Array[(String, @jsonlib.Json)] = []
  let mut wrote_code = false
  for pair in extra_doc {
    if pair.0 == "data_code" {
      data_pairs.push(("code", pair.1))
      wrote_code = true
    }
  }
  if !wrote_code {
    data_pairs.push(("code", @jsonlib.Json::number(0.0)))
  }
  let mut wrote_data_msg = false
  for pair in extra_doc {
    if pair.0 == "data_msg" {
      data_pairs.push(("msg", pair.1))
      wrote_data_msg = true
    }
  }
  if !wrote_data_msg {
    data_pairs.push(("msg", @jsonlib.Json::null()))
  }
  data_pairs.push(("info", @jsonlib.Json::array(result)))
  root_pairs.push(("data", @json_ext.jobj(data_pairs)))
  // 根级 dan_any 写成**结构化对象**（与 mgtv/tencent/youku 一致）
  let info_fields : Array[(String, @jsonlib.Json)] = []
  for pair in client.fields() {
    info_fields.push((pair.0, @jsonlib.Json::string(pair.1)))
  }
  if t.embed != @sem.AiyifanEmbedMode::Pure {
    root_pairs.push((@sem.AIYIFAN_DAN_ANY_FIELD, @json_ext.jobj(info_fields)))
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
      Some(o) => ext_obj(o, @sem.AIYIFAN_EXT_RAW)
      None => Map([])
    }
    let signals = match origin {
      Some(o) => ext_obj(o, @sem.AIYIFAN_EXT_SIGNALS)
      None => Map([])
    }
    let author_x = match origin {
      Some(o) => ext_obj(o, @sem.AIYIFAN_EXT_AUTHOR)
      None => Map([])
    }
    let style = match origin {
      Some(o) => ext_obj(o, @sem.AIYIFAN_EXT_STYLE)
      None => Map([])
    }
    let media = match origin {
      Some(o) => ext_obj(o, @sem.AIYIFAN_EXT_MEDIA)
      None => Map([])
    }
    let time_x = match origin {
      Some(o) => ext_obj(o, @sem.AIYIFAN_EXT_TIME)
      None => Map([])
    }
    // ---- 先算标准侧覆盖的键，raw 回放时跳过它们（避免同名键被覆盖或产生重复）----
    let overrides : Map[String, @jsonlib.Json] = Map([])
    // guid
    let guid_str = match origin {
      Some(o) =>
        match o.source_danmaku {
          Some(sd) if sd.id != "" => sd.id
          _ => r.id
        }
      None => r.id
    }
    overrides["guid"] = @jsonlib.Json::string(guid_str)
    // contxt
    overrides["contxt"] = @jsonlib.Json::string(content_text(d.content))
    // second：raw 里存着 second 说明导入时判它非法（已记 FieldLoss），
    // 此时**原值优先**，不拿 position_ms 覆盖（否则非法值被洗成"真实的 0 秒"）。
    let raw_has_second = raw.contains("second")
    if !raw_has_second {
      match d.time {
        Some(t) =>
          overrides["second"] = @jsonlib.Json::number(
            @sem.position_ms_to_second(t.position_ms),
          )
        // time 缺失且 raw 无原值 → 该键不出现（不伪造 0）
        None => ()
      }
    }
    // position：同理，raw 里有说明源侧值非法，保留原值
    let raw_has_position = raw.contains("position")
    if !raw_has_position {
      match d.appearance {
        Some(a) =>
          overrides["position"] = @jsonlib.Json::number(
            @sem.placement_to_position(a.placement).to_double(),
          )
        None => ()
      }
    }
    // color：原串优先（保留大小写与 6/8 位形态），否则按 ARGB 格式化
    let mut wrote_color = false
    // 用「键是否存在」判定，而不是值非空：空串是官方合法原值
    match style.get("color_raw") {
      Some(v) => {
        overrides["color"] = v
        wrote_color = true
      }
      None => ()
    }
    if !wrote_color {
      match d.appearance {
        Some(a) =>
          match a.font {
            Some(f) =>
              match f.color_argb {
                Some(c) => {
                  overrides["color"] = @jsonlib.Json::string(
                    @sem.format_color_argb(c),
                  )
                  wrote_color = true
                }
                None => ()
              }
            None => ()
          }
        None => ()
      }
    }
    // uid
    match d.author {
      Some(a) =>
        match a.id {
          Some(id) =>
            if id.id != "" && id.id != "anonymous" {
              match @json_ext.parse_int64_str(id.id) {
                Some(v) => overrides["uid"] = @jsonlib.Json::number(v.to_double())
                None => overrides["uid"] = @jsonlib.Json::string(id.id)
              }
            }
          None => ()
        }
      None => ()
    }
    // addTime：time 载荷原串回放（不参与任何时间计算，见 sem.mbt 头注释）
    match ext_str(time_x, "addTime") {
      Some(s) => overrides["addTime"] = @jsonlib.Json::string(s)
      None => ()
    }
    // 媒体身份：media 载荷优先，退化到 source_media（`{lid}_{vid}` 拆分）
    for key in ["lid", "vid", "cid", "id"] {
      match media.get(key) {
        Some(v) => overrides[key] = v
        None => ()
      }
    }
    match media.get("lid") {
      Some(_) => ()
      None =>
        match origin {
          Some(o) =>
            match o.source_media {
              Some(m) if m.media_id != "" =>
                match m.media_id.find("_") {
                  Some(idx) => {
                    let lid_s = m.media_id[:idx].to_owned()
                    let vid_s = m.media_id[idx + 1:].to_owned()
                    match @json_ext.parse_int64_str(lid_s) {
                      Some(v) =>
                        overrides["lid"] = @jsonlib.Json::number(v.to_double())
                      None => ()
                    }
                    match @json_ext.parse_int64_str(vid_s) {
                      Some(v) =>
                        overrides["vid"] = @jsonlib.Json::number(v.to_double())
                      None => ()
                    }
                  }
                  None => ()
                }
              _ => ()
            }
          None => ()
        }
    }
    // ---- 按官方字段序铺 item：标准侧覆盖值优先，其余从扩展回放 ----
    let item : Array[(String, @jsonlib.Json)] = []
    let emitted : Map[String, Bool] = Map([])
    for key in web_item_key_order() {
      match overrides.get(key) {
        Some(v) => {
          item.push((key, v))
          emitted[key] = true
        }
        None => {
          // author / signals / style.font_raw / raw 依次找
          let found = match key {
            "nickName" | "avatar" | "country" | "userKey" | "prefix" =>
              author_x.get(key)
            "good" | "gid" => signals.get(key)
            "font" => style.get("font")
            _ => raw.get(key)
          }
          match found {
            Some(v) => {
              item.push((key, v))
              emitted[key] = true
            }
            None => {
              // color 源侧不存在时不合成（不把"未设置"变成"显式白"）
              // second / position：标准语义没写（= 源侧值非法，已记 FieldLoss），
              // 此时 raw 里存着原始非法值，回放它而不是丢掉。
              if key == "color" || key == "addTime" {
                ()
              } else if key == "second" || key == "position" {
                match raw.get(key) {
                  Some(v) => {
                    item.push((key, v))
                    emitted[key] = true
                  }
                  None => ()
                }
              } else {
                match raw.get(key) {
                  Some(v) => {
                    item.push((key, v))
                    emitted[key] = true
                  }
                  None => ()
                }
              }
            }
          }
        }
      }
    }
    // ---- raw 里其余未知键（按名序追加，保证确定性）----
    let extra : Array[String] = raw
      .keys()
      .to_array()
      .filter(k => {
        if emitted.contains(k) {
          return false
        }
        // 已由专用载荷处理的键不再从 raw 回放
        if k == "nickName" || k == "avatar" || k == "country" || k == "userKey" ||
          k == "prefix" || k == "good" || k == "gid" || k == "font" || k == "addTime" ||
          k == "lid" || k == "vid" || k == "cid" || k == "id" || k == "contxt" ||
          k == "guid" || k == "color" || k == "uid" {
          return false
        }
        true
      })
    extra.sort()
    for key in extra {
      match raw.get(key) {
        Some(v) => item.push((key, v))
        None => ()
      }
    }
    // ---- 反向载体 ----
    let restored = match origin {
      Some(o) =>
        o.extensions.iter().any(e => e.payload_type == @sem.AIYIFAN_EXT_RESTORED)
      None => false
    }
    let upgrade_lossy = match origin {
      Some(o) => @sem.is_upgrade_lossy(o)
      None => false
    }
    // "原生 aiyifan 来源"必须是原生字段来源：平台/格式都对，且不是内嵌还原产物。
    // 跨格式来源（bili/mgtv/youku…）必须走载体，否则重导入会按 aiyifan 原生路径
    // 解析一条本来不是 aiyifan 的记录（丢标签、错挂作者域、媒体 ID 从别平台抄）。
    let native_aiyifan = match origin {
      Some(o) =>
        o.platform == @sem.AIYIFAN_PLATFORM &&
        o.format == "aiyifan.json" &&
        !restored
      None => false
    }
    let needs_carrier = !native_aiyifan
    if t.embed == @sem.AiyifanEmbedMode::Pure {
      ()
    } else if upgrade_lossy || (needs_carrier && t.embed == @sem.AiyifanEmbedMode::Lossy) {
      item.push(
        (@sem.AIYIFAN_DAN_ANY_FIELD, @jsonlib.Json::string(@sem.AIYIFAN_LOSSY_FLAG)),
      )
    } else if needs_carrier {
      item.push(
        (
          @sem.AIYIFAN_DAN_ANY_FIELD,
          @jsonlib.Json::string(@sem.encode_dan_any(r)),
        ),
      )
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
pub fn AiyifanJsonExportSession::step(
  self : AiyifanJsonExportSession,
  budget : Int,
) -> @adapter_api.ExportStep raise {
  (self.step_fn)(budget)
}

pub impl @adapter_api.DanmakuTransformer for AiyifanJsonTransformer with fn export_bytes(
  self,
  batch : @v3.DanmakuBundle,
) -> Bytes raise {
  let session = AiyifanJsonExportSession::new(self, batch)
  match session.step(0) {
    @adapter_api.ExportStep::Done(bytes) => bytes
    @adapter_api.ExportStep::Running(_, _) => Bytes::make(0, b'\x00')
  }}

///|
pub fn AiyifanJsonExportSession::new_with_config(
  t : AiyifanJsonTransformer,
  batch : @v3.DanmakuBundle,
  config : Bytes,
) -> AiyifanJsonExportSession raise {
  let policy = @adapter_api.decode_embed_policy_export_option(
    @adapter_api.DanmakuTransformer::info(t).id,
    config,
  )
  let effective = match policy {
    Some(@adapter_api.ExportEmbedPolicy::Lossy) =>
      AiyifanJsonTransformer::with_options(@sem.AiyifanEmbedMode::Lossy)
    Some(@adapter_api.ExportEmbedPolicy::Embed) =>
      AiyifanJsonTransformer::with_options(@sem.AiyifanEmbedMode::Embed)
    Some(@adapter_api.ExportEmbedPolicy::Pure) =>
      AiyifanJsonTransformer::with_options(@sem.AiyifanEmbedMode::Pure)
    None => t
  }
  AiyifanJsonExportSession::new(effective, batch)
}

///|
pub impl @adapter_api.DanmakuTransformer for AiyifanJsonTransformer with fn export_bytes_with_config(
  self,
  batch : @v3.DanmakuBundle,
  config : Bytes,
) -> Bytes raise {
  let session = AiyifanJsonExportSession::new_with_config(self, batch, config)
  match session.step(0) {
    @adapter_api.ExportStep::Done(bytes) => bytes
    @adapter_api.ExportStep::Running(_, _) => Bytes::make(0, b'\x00')
  }
}
