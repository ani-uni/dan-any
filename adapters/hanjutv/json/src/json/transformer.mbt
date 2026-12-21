// 韩剧TV 弹幕 JSON 导出转换器。
//
// 形状对齐官方 playItem/list 响应（Raw envelope）：
//   {"rescode":0,"ts":...,"lastId":...,"nextAxis":...,"more":0,"danmus":[...]}
// item 恒含 did / t / con / fs / sc / tp，原值回放优先。
//
// 三条路由：
// 1. 带 hanjutv 来源且非内嵌还原标记 → 直接还原（无 dan_any）
// 2. 内嵌还原标记 / 无来源 / 跨格式来源 → Embed 内嵌 hex(DanmakuRecord)（无损往返）
// 3. 升级产物有损 / Lossy 模式 → 写 "lossy"，重导入抛 LossyReimportRejected

///|
fn num(j : Double) -> @jsonlib.Json {
  @jsonlib.Json::number(j)
}

///|
/// 原值优先取扩展里的键
fn ext_num(exts : Array[@v3.ExtensionPayload], key : String) -> @jsonlib.Json? {
  find_in_payloads(exts, key)
}

///|
/// did 还原：数字形态优先（官方是数字），非数字串原样保留。
///
/// **空串必须返回 None**：否则"无 did 的记录"第一次导出没有 `did` 键、
/// 重导入后 `source_danmaku.id == ""`、第二次导出就多出 `"did":""` ——
/// 导出不再幂等，且伪造了一个官方从不发送的空字段。
fn did_json_of(origin : @v3.OriginRecord?) -> @jsonlib.Json? {
  match origin {
    Some(o) =>
      match o.source_danmaku {
        Some(sd) =>
          if sd.id == "" {
            None
          } else {
            match @json_ext.parse_int64_str(sd.id) {
              Some(v) => Some(num(v.to_double()))
              None => Some(@jsonlib.Json::string(sd.id))
            }
          }
        None => None
      }
    None => None
  }
}

///|
/// 导出单条记录为 item JSON 对象（键值对数组）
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
      // ---- did ----
      match did_json_of(origin) {
        Some(j) => out.push(("did", j))
        None =>
          match ext_num(exts, "did") {
            Some(v) => out.push(("did", v))
            None => ()
          }
      }
      // ---- t：扩展原值优先（保往返字节一致），否则由 time 反推 ----
      match ext_num(exts, "t") {
        Some(v) => out.push(("t", v))
        None =>
          match d.time {
            Some(tm) => out.push(("t", num(tm.position_ms.to_int64().to_double())))
            None => ()
          }
      }
      // ---- con ----
      match d.content {
        Some(c) =>
          match c.body {
            @v3.DanmakuContent_Body::Text(s) => out.push(("con", @jsonlib.Json::string(s)))
            @v3.DanmakuContent_Body::Native(b) => {
              let d : String = try {
                @utf8.decode(b)
              } catch {
                _ => ""
              }
              out.push(("con", @jsonlib.Json::string(d)))
            }
            @v3.DanmakuContent_Body::RichText(_) | @v3.DanmakuContent_Body::NotSet =>
              match ext_num(exts, "con") {
                Some(v) => out.push(("con", v))
                None => ()
              }
          }
        None =>
          match ext_num(exts, "con") {
            Some(v) => out.push(("con", v))
            None => ()
          }
      }
      // ---- fs：原值优先（官方恒 5）----
      match ext_num(exts, "fs") {
        Some(v) => out.push(("fs", v))
        None => out.push(("fs", num(5.0)))
      }
      // ---- sc / ec：原值优先；否则由标准 gradient/color_argb 反推 ----
      let color_rgb : @jsonlib.Json? = match d.appearance {
        Some(a) =>
          match a.font {
            Some(f) =>
              match f.color_argb {
                Some(argb) => Some(num(@sem.rgb_of(argb).to_int64().to_double()))
                None => None
              }
            None => None
          }
        None => None
      }
      // 标准渐变 → ec（无原始值时）；两色端都从 gradient.stops 取
      let gradient_rgb : @jsonlib.Json? = match d.appearance {
        Some(a) =>
          match a.font {
            Some(f) =>
              match f.gradient {
                Some(g) =>
                  if g.stops.length() >= 2 {
                    Some(num(@sem.rgb_of(g.stops[1].color_argb).to_int64().to_double()))
                  } else {
                    None
                  }
                None => None
              }
            None => None
          }
        None => None
      }
      let sc_json = match ext_num(exts, "sc") {
        Some(v) => Some(v)
        None => color_rgb
      }
      match sc_json {
        Some(v) => out.push(("sc", v))
        None => ()
      }
      match ext_num(exts, "ec") {
        Some(v) => out.push(("ec", v))
        None =>
          match gradient_rgb {
            Some(v) => out.push(("ec", v))
            None =>
              match sc_json {
                Some(v) => out.push(("ec", v))
                None => ()
              }
          }
      }
      // ---- tp：原值优先，其次由 placement 反推 ----
      match ext_num(exts, "tp") {
        Some(v) => out.push(("tp", v))
        None =>
          match d.appearance {
            Some(a) => out.push(("tp", num(@sem.placement_to_tp(a.placement).to_double())))
            None => ()
          }
      }
    }
    None => {
      // 无语义体：只能回放扩展原值
      for key in ["did", "t", "con", "fs", "sc", "ec", "tp"] {
        match ext_num(exts, key) {
          Some(v) => out.push((key, v))
          None => ()
        }
      }
    }
  }
  // ---- 计数信号按官方顺序回放 ----
  for key in ["lc", "bc", "qua"] {
    match ext_num(exts, key) {
      Some(v) => out.push((key, v))
      None => ()
    }
  }
  // ---- raw 里未建模的键也回放（不静默丢字段）----
  for p in payload_of(exts, @sem.HANJUTV_EXT_RAW) {
    let already : Bool = out.any(kv => kv.0 == p.0)
    if !already {
      out.push(p)
    }
  }
  // ---- 载体标记 ----
  let kind = @dan_any.classify_origin_opt(metas, origin,
    @sem.HANJUTV_PLATFORM,
    "hanjutv.json",
  )
  match @dan_any.resolve_carrier_action(origin, kind, policy, metas~) {
    @dan_any.CarrierAction::Omit => ()
    @dan_any.CarrierAction::Lossy =>
      out.push((@sem.HANJUTV_DAN_ANY_FIELD, @jsonlib.Json::string(@sem.HANJUTV_LOSSY_FLAG)))
    @dan_any.CarrierAction::Embed =>
      out.push((@sem.HANJUTV_DAN_ANY_FIELD, @jsonlib.Json::string(@sem.encode_dan_any(rec))))
  }
  out
}

///|
fn primary_origins_in_order(
  batch : @v3.DanmakuBundle,
  selected : Map[String, @v3.OriginRecord],
) -> Array[@v3.OriginRecord] {
  let out : Array[@v3.OriginRecord] = []
  for r in batch.records {
    match selected.get(r.id) {
      Some(o) => out.push(o)
      None => ()
    }
  }
  out
}

///|
fn unattached_origins_in_batch(
  batch : @v3.DanmakuBundle,
) -> Array[@v3.OriginRecord] {
  let attached : Map[String, Bool] = Map([])
  for link in batch.origin_links {
    for att in link.origins {
      attached[att.origin_id] = true
    }
  }
  let out : Array[@v3.OriginRecord] = []
  for o in batch.origins {
    if !attached.contains(o.id) {
      out.push(o)
    }
  }
  out
}

///|
/// 韩剧TV 弹幕 JSON 导出转换器。
#derive(Eq)
pub struct HanjutvJsonTransformer {
  embed : @adapter_api.ExportEmbedPolicy
}

///|
pub fn HanjutvJsonTransformer::new() -> Self {
  { embed: @adapter_api.ExportEmbedPolicy::Embed }
}

///|
pub fn HanjutvJsonTransformer::with_options(
  embed : @adapter_api.ExportEmbedPolicy,
) -> Self {
  { embed, }
}

///|
pub impl @adapter_api.DanmakuTransformer for HanjutvJsonTransformer with fn info(
  self,
) -> @adapter_api.AdapterInfo {
  ignore(self)
  {
    id: "dan_any.transformer.hanjutv-json",
    version: HANJUTV_ADAPTER_VERSION,
    platform: "hanjutv", carrier: "json", format_version: None, source: None,
  }
}

///|
///|
/// 分片导出会话：状态由闭包捕获（游标 + 原始循环的局部变量），每片最多处理 budget 条记录。
pub struct HanjutvJsonExportSession {
  step_fn : (Int) -> @adapter_api.ExportStep raise
}

///|
pub fn HanjutvJsonExportSession::new_with_state(
  t : HanjutvJsonTransformer,
  batch : @v3.DanmakuBundle,
  policy : @adapter_api.ExportEmbedPolicy,
) -> HanjutvJsonExportSession raise {

  let origin_by_record = @dan_any.select_primary_origins(
    batch,
    @sem.HANJUTV_PLATFORM,
    "hanjutv.json",
  )
  let extraction_origins = primary_origins_in_order(batch, origin_by_record)
  for o in unattached_origins_in_batch(batch) {
    extraction_origins.push(o)
  }
  let items : Array[@jsonlib.Json] = []
  let total = batch.records.length()
  let mut cursor = 0
  let finish = fn() -> Bytes raise {

  // ---- 根级文档字段（选中主来源的 doc 载荷）----
  let doc : Map[String, @jsonlib.Json] = Map([])
  let mut doc_found = false
  for o in extraction_origins {
    for e in o.extensions {
      if !doc_found && e.payload_type == @sem.HANJUTV_EXT_DOC {
        let text = try {
          @utf8.decode(e.data)
        } catch {
          _ => ""
        }
        let parsed : Result[@jsonlib.Json, Error] = try {
          Ok(@jsonlib.parse(text))
        } catch {
          _ => Err(Failure("bad doc"))
        }
        match parsed {
          Ok(@jsonlib.Json::Object(m)) => {
            for k in m.keys() {
              match m.get(k) {
                Some(v) => doc[k] = v
                None => ()
              }
            }
            doc_found = true
          }
          _ => ()
        }
      }
    }
  }
  let root_pairs : Array[(String, @jsonlib.Json)] = []
  for key in ["rescode", "ts", "lastId", "nextAxis", "more"] {
    // Wrapped envelope 的 data.* 游标：顶层没有同名键时用它回填，
    // 不再静默丢失（顶层值优先，冲突时保留顶层）。
    match doc.get(key) {
      Some(v) => root_pairs.push((key, v))
      None =>
        match doc.get("data_" + key) {
          Some(v) => root_pairs.push((key, v))
          None => ()
        }
    }
  }
  // 官方响应恒含 rescode/more：缺失时补默认，保证产物可被自己的 detect 识别且形状合法
  if !root_pairs.any(kv => kv.0 == "rescode") {
    root_pairs.insert(0, ("rescode", num(0.0)))
  }
  if !root_pairs.any(kv => kv.0 == "more") {
    root_pairs.push(("more", num(0.0)))
  }
  root_pairs.push(("danmus", @jsonlib.Json::array(items)))
  // 媒体标识写在根级（官方响应不回传 pid，但导出时保留可追溯性，且 detect 不依赖它）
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
    items.push(obj_of(item_of(batch.origin_metas, rec, origin, policy)))
    }
    if cursor < total {
      return @adapter_api.ExportStep::Running(cursor, total)
    }
    @adapter_api.ExportStep::Done(finish())
  }
  { step_fn, }
}

///|
pub fn HanjutvJsonExportSession::step(
  self : HanjutvJsonExportSession,
  budget : Int,
) -> @adapter_api.ExportStep raise {
  (self.step_fn)(budget)
}

///|
pub fn HanjutvJsonExportSession::new(t : HanjutvJsonTransformer, batch : @v3.DanmakuBundle) -> HanjutvJsonExportSession raise {
  HanjutvJsonExportSession::new_with_state(t, batch, t.embed)
}

pub impl @adapter_api.DanmakuTransformer for HanjutvJsonTransformer with fn export_bytes(
  self,
  batch : @v3.DanmakuBundle,
) -> Bytes raise {
  HanjutvJsonTransformer::export_with_policy(self, batch, self.embed)
}

///|
/// 指定策略导出（Lossy 用于"强制有损"路径）
pub fn HanjutvJsonTransformer::export_with_policy(
  self : HanjutvJsonTransformer,
  batch : @v3.DanmakuBundle,
  policy : @adapter_api.ExportEmbedPolicy,
) -> Bytes raise {
  export_with_policy(self, batch, policy)
}

///|
fn export_with_policy(
  t : HanjutvJsonTransformer,
  batch : @v3.DanmakuBundle,
  policy : @adapter_api.ExportEmbedPolicy,
) -> Bytes raise {
  let session = HanjutvJsonExportSession::new_with_state(t, batch, policy)
  match session.step(0) {
    @adapter_api.ExportStep::Done(bytes) => bytes
    @adapter_api.ExportStep::Running(_, _) => Bytes::make(0, b'\x00')
  }}

///|
pub fn HanjutvJsonExportSession::new_with_config(
  t : HanjutvJsonTransformer,
  batch : @v3.DanmakuBundle,
  config : Bytes,
) -> HanjutvJsonExportSession raise {
  let policy_opt = @adapter_api.decode_embed_policy_export_option(
    @adapter_api.DanmakuTransformer::info(t).id,
    config,
  )
  let policy = match policy_opt {
    Some(p) => p
    None => t.embed
  }
  HanjutvJsonExportSession::new_with_state(t, batch, policy)
}

///|
pub impl @adapter_api.DanmakuTransformer for HanjutvJsonTransformer with fn export_bytes_with_config(
  self,
  batch : @v3.DanmakuBundle,
  config : Bytes,
) -> Bytes raise {
  let session = HanjutvJsonExportSession::new_with_config(self, batch, config)
  match session.step(0) {
    @adapter_api.ExportStep::Done(bytes) => bytes
    @adapter_api.ExportStep::Running(_, _) => Bytes::make(0, b'\x00')
  }
}
