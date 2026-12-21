// 咪咕视频弹幕 JSON 导出转换器。
//
// 形状对齐官方 AES 解密后的响应：
//   {"code":200,"message":null,"body":{"result":[...]}}
// 桶结构：咪咕按 30 秒分片请求，result 内是**扁平条目数组**（不是按秒分桶），
// 元素自带 playtime 秒，故导出直接用扁平数组，按 playtime 升序。
//
// 三条路由（§22/§23/§24）：
// 1. 带 migu 来源且非内嵌还原标记 → 直接还原（无 dan_any）
// 2. 内嵌还原标记 / 无来源 / 跨格式来源 → Embed 内嵌 hex(DanmakuRecord)（无损往返）
// 3. 升级产物有损 / Lossy 模式 → 写 "lossy"，重导入抛 LossyReimportRejected

///|
fn num(j : Double) -> @jsonlib.Json {
  @jsonlib.Json::number(j)
}

///|
/// 原值优先取扩展里的键
fn ext_json(exts : Array[@v3.ExtensionPayload], key : String) -> @jsonlib.Json? {
  find_in_payloads(exts, key)
}

///|
/// commentId 还原：数字形态优先（线上是数字串），非数字串原样保留。
/// 空串返回 None（不伪造官方从不发送的空字段）。
fn id_json_of(origin : @v3.OriginRecord?) -> @jsonlib.Json? {
  match origin {
    Some(o) =>
      match o.source_danmaku {
        Some(sd) =>
          if sd.id == "" {
            None
          } else {
            // 官方 commentId 可达 22 位（如 6869605871794310072083），超过 Double 安全整数，
            // 绝不能经 Double 中转（会丢精度）；一律按字符串回放。
            Some(@jsonlib.Json::string(sd.id))
          }
        None => None
      }
    None => None
  }
}

///|
/// 导出单条记录为 item JSON 对象（键值对数组）。
/// 键序对齐官方样本：msg/uid/cid/numid/playtime/type/textcolor/... 但以"原值优先，
/// 标准语义兜底"为原则；导出字节稳定即可（官方响应本身键序不固定）。
fn item_of(
  metas : Array[@v3.OriginMeta],
  rec : @v3.DanmakuRecord,
  origin : @v3.OriginRecord?,
  policy : @adapter_api.ExportEmbedPolicy,
) -> Array[(String, @jsonlib.Json)] raise {
  let out : Array[(String, @jsonlib.Json)] = []
  let exts = match origin {
    Some(o) => o.extensions
    None => []
  }
  match rec.data {
    Some(d) => {
      // ---- msg ----
      match ext_json(exts, "msg") {
        Some(v) => out.push(("msg", v))
        None =>
          match d.content {
            Some(c) =>
              match c.body {
                @v3.DanmakuContent_Body::Text(s) => out.push(("msg", @jsonlib.Json::string(s)))
                @v3.DanmakuContent_Body::Native(b) => {
                  let s : String = try {
                    @utf8.decode(b)
                  } catch {
                    _ => ""
                  }
                  out.push(("msg", @jsonlib.Json::string(s)))
                }
                @v3.DanmakuContent_Body::RichText(_) | @v3.DanmakuContent_Body::NotSet => ()
              }
            None => ()
          }
      }
      // ---- playtime：扩展原值优先，否则由 time 反推整秒 ----
      match ext_json(exts, "playtime") {
        Some(v) => out.push(("playtime", v))
        None =>
          match d.time {
            Some(tm) => out.push(("playtime", num(@sem.position_ms_to_playtime(tm.position_ms).to_double())))
            None => ()
          }
      }
      // ---- type：扩展原值优先，否则由 placement 反推 ----
      match ext_json(exts, "type") {
        Some(v) => out.push(("type", v))
        None =>
          match d.appearance {
            Some(a) => out.push(("type", @jsonlib.Json::string(@sem.placement_to_type(a.placement))))
            None => ()
          }
      }
      // ---- textcolor：扩展原值优先；否则从 color_argb 反推 6 位大写 hex ----
      match ext_json(exts, "textcolor") {
        Some(v) => out.push(("textcolor", v))
        None =>
          match d.appearance {
            Some(a) =>
              match a.font {
                Some(f) =>
                  match f.color_argb {
                    Some(argb) => {
                      let hex = @sem.rgb_to_hex(@sem.rgb_of(argb))
                      out.push(("textcolor", @jsonlib.Json::string(hex[1:].to_owned())))
                    }
                    None => ()
                  }
                None => ()
              }
            None => ()
          }
      }
      // ---- uid：扩展原值优先，否则由 author.id 反推 ----
      match ext_json(exts, "uid") {
        Some(v) => out.push(("uid", v))
        None =>
          match d.author {
            Some(au) =>
              match au.id {
                Some(id) =>
                  if id.id != "" {
                    out.push(("uid", @jsonlib.Json::string(id.id)))
                  }
                None => ()
              }
            None => ()
          }
      }
      // ---- commentId ----
      match id_json_of(origin) {
        Some(j) => out.push(("commentId", j))
        None =>
          match ext_json(exts, "commentId") {
            Some(v) => out.push(("commentId", v))
            None => ()
          }
      }
      // ---- tsl：扩展原值优先；否则从 send_time 反推 ----
      match ext_json(exts, "tsl") {
        Some(v) => out.push(("tsl", v))
        None =>
          match d.send_time {
            Some(ts) => out.push(("tsl", @jsonlib.Json::string(@sem.timestamp_to_tsl(ts))))
            None => ()
          }
      }
      // ---- 其它专用载荷与 raw：按 known 键序回放（避免静默丢字段）----
      for pt in [
        @sem.MIGU_EXT_STYLE,
        @sem.MIGU_EXT_SIGNALS,
        @sem.MIGU_EXT_META,
        @sem.MIGU_EXT_RAW,
      ] {
        for p in payload_of(exts, pt) {
          let already : Bool = out.any(kv => kv.0 == p.0)
          if !already {
            out.push(p)
          }
        }
      }
    }
    None => {
      // 无语义体：只能回放扩展原值
      for pt in [
        @sem.MIGU_EXT_STYLE,
        @sem.MIGU_EXT_SIGNALS,
        @sem.MIGU_EXT_META,
        @sem.MIGU_EXT_RAW,
      ] {
        for p in payload_of(exts, pt) {
          let already : Bool = out.any(kv => kv.0 == p.0)
          if !already {
            out.push(p)
          }
        }
      }
    }
  }
  // ---- 载体标记 ----
  let kind = @dan_any.classify_origin_opt(metas, origin, @sem.MIGU_PLATFORM, "migu.json")
  match @dan_any.resolve_carrier_action(origin, kind, policy, metas~) {
    @dan_any.CarrierAction::Omit => ()
    @dan_any.CarrierAction::Lossy =>
      out.push(
        (
          @sem.MIGU_DAN_ANY_FIELD,
          @jsonlib.Json::string(@sem.MIGU_LOSSY_FLAG),
        ),
      )
    @dan_any.CarrierAction::Embed =>
      out.push(
        (
          @sem.MIGU_DAN_ANY_FIELD,
          @jsonlib.Json::string(@sem.encode_dan_any(rec)),
        ),
      )
  }
  out
}

///|
///|
/// migu json 弹幕导出转换器。
#derive(Eq)
pub struct MiguJsonTransformer {
  embed : @adapter_api.ExportEmbedPolicy
}

///|
pub fn MiguJsonTransformer::new() -> Self {
  { embed: @adapter_api.ExportEmbedPolicy::Embed }
}

///|
pub fn MiguJsonTransformer::with_options(
  embed : @adapter_api.ExportEmbedPolicy,
) -> Self {
  { embed, }
}

///|
pub impl @adapter_api.DanmakuTransformer for MiguJsonTransformer with fn info(
  self,
) -> @adapter_api.AdapterInfo {
  ignore(self)
  {
    id: "dan_any.transformer.migu-json",
    version: MIGU_ADAPTER_VERSION,
    platform: "migu", carrier: "json", format_version: None, source: None,
  }
}

///|
///|
/// 分片导出会话：状态由闭包捕获（游标 + 原始循环的局部变量），每片最多处理 budget 条记录。
pub struct MiguJsonExportSession {
  step_fn : (Int) -> @adapter_api.ExportStep raise
}

///|
pub fn MiguJsonExportSession::new_with_state(
  t : MiguJsonTransformer,
  batch : @v3.DanmakuBundle,
) -> MiguJsonExportSession raise {

  let origin_by_record = @dan_any.select_primary_origins(
    batch,
    @sem.MIGU_PLATFORM,
    "migu.json",
  )
  // ---- 扁平条目数组：严格按 DanmakuBundle.records 顺序回放 ----
  // 咪咕 result 是扁平数组且官方响应本身不保证按 playtime 排序（实测样本 22→54→43→17→36），
  // 排序会破坏逐字节保真。记录顺序即官方顺序（Ordinal），导出不得重排。
  let item_json : Array[@jsonlib.Json] = []
  let total = batch.records.length()
  let mut cursor = 0
  let finish = fn() -> Bytes raise {

  // ---- 根级（对齐官方 AES 解密后的形状）----
  let root_pairs : Array[(String, @jsonlib.Json)] = [
    ("code", num(200.0)),
    ("message", @jsonlib.Json::null()),
    ("body", @json_ext.jobj([("result", @jsonlib.Json::array(item_json))])),
  ]
  let _ = t
  utf8(obj_of(root_pairs).stringify())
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
      let rec = batch.records[cursor]
      cursor = cursor + 1

    @progress.report_advance()
    let origin : @v3.OriginRecord? = origin_by_record.get(rec.id)
    item_json.push(obj_of(item_of(batch.origin_metas, rec, origin, t.embed)))
    }
    if cursor < total {
      return @adapter_api.ExportStep::Running(cursor, total)
    }
    @adapter_api.ExportStep::Done(finish())
  }
  { step_fn, }
}

///|
pub fn MiguJsonExportSession::step(
  self : MiguJsonExportSession,
  budget : Int,
) -> @adapter_api.ExportStep raise {
  (self.step_fn)(budget)
}

///|
pub fn MiguJsonExportSession::new(t : MiguJsonTransformer, batch : @v3.DanmakuBundle) -> MiguJsonExportSession raise {
  MiguJsonExportSession::new_with_state(t, batch)
}

pub impl @adapter_api.DanmakuTransformer for MiguJsonTransformer with fn export_bytes(
  self,
  batch : @v3.DanmakuBundle,
) -> Bytes raise {
  export_batch(self, batch)
}

///|
/// 指定策略导出（Lossy 用于"强制有损"路径）
pub fn MiguJsonTransformer::export_with_policy(
  self : MiguJsonTransformer,
  batch : @v3.DanmakuBundle,
  policy : @adapter_api.ExportEmbedPolicy,
) -> Bytes raise {
  ignore(self)
  export_batch(MiguJsonTransformer::with_options(policy), batch)
}

///|
fn export_batch(
  t : MiguJsonTransformer,
  batch : @v3.DanmakuBundle,
) -> Bytes raise {
  let session = MiguJsonExportSession::new(t, batch)
  match session.step(0) {
    @adapter_api.ExportStep::Done(bytes) => bytes
    @adapter_api.ExportStep::Running(_, _) => Bytes::make(0, b'\x00')
  }
}

///|
pub fn MiguJsonExportSession::new_with_config(
  t : MiguJsonTransformer,
  batch : @v3.DanmakuBundle,
  config : Bytes,
) -> MiguJsonExportSession raise {
  let policy = @adapter_api.decode_embed_policy_export_option(
    @adapter_api.DanmakuTransformer::info(t).id,
    config,
  )
  let effective = match policy {
    Some(p) => MiguJsonTransformer::with_options(p)
    None => t
  }
  MiguJsonExportSession::new(effective, batch)
}

///|
pub impl @adapter_api.DanmakuTransformer for MiguJsonTransformer with fn export_bytes_with_config(
  self,
  batch : @v3.DanmakuBundle,
  config : Bytes,
) -> Bytes raise {
  let session = MiguJsonExportSession::new_with_config(self, batch, config)
  match session.step(0) {
    @adapter_api.ExportStep::Done(bytes) => bytes
    @adapter_api.ExportStep::Running(_, _) => Bytes::make(0, b'\x00')
  }
}
