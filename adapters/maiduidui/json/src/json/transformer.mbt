// 埋堆堆弹幕 JSON 导出转换器。
//
// 形状对齐官方 vodBarrage396.action 响应：
//   {"msgType":0,"msg":"操作成功","data":[{"times":N,"barrageList":[...]}, ...]}
// item 恒含 uuid / content / times / colorList / barrageUuid，原值回放优先。
//
// 桶分组：官方 `data` 是**按秒分桶**的数组（每个桶 {times, barrageList}，
// 桶号 == 桶内条目的 times）。导出时按记录时间重建同样结构：
// 每个不同的秒一个桶，桶按时间升序。
//
// 三条路由：
// 1. 带 maiduidui 来源且非内嵌还原标记 → 直接还原（无 dan_any）
// 2. 内嵌还原标记 / 无来源 / 跨格式来源 → Embed 内嵌 hex(DanmakuRecord)（无损往返）
// 3. 升级产物有损 / Lossy 模式 → 写 "lossy"，重导入抛 LossyReimportRejected

///|
/// 导出策略
#derive(Eq)
pub(all) enum MaiduiduiExportPolicy {
  /// 默认：原生记录直转，非原生记录内嵌（Embed）
  Default
  /// 强制有损：所有记录写 "lossy" 标记（不可逆）
  Lossy
  /// 纯原生输出：不写任何 dan_any 载体
  Pure
}

///|
priv struct RouteInfo {
  is_native : Bool
  lossy : Bool
}

///|
fn num(j : Double) -> @jsonlib.Json {
  @jsonlib.Json::number(j)
}

///|
/// 判定一条记录的导出路由。
///
/// 原生条件：origin.platform == "maiduidui" 且 extensions 里**没有** restored_carrier 标记。
/// 与 aiyifan / mgtv / hanjutv 同款：平台 + 格式双条件，避免把同平台其它格式的来源误判为原生。
fn route_of(origin : @v3.OriginRecord?) -> RouteInfo {
  match origin {
    None => { is_native: false, lossy: false }
    Some(o) => {
      let restored = o.extensions.any(e => e.payload_type == @sem.MAIDUIDUI_EXT_RESTORED)
      let native = o.platform == @sem.MAIDUIDUI_PLATFORM &&
        o.format == "maiduidui.json" &&
        !restored
      let lossy = @sem.is_upgrade_lossy(o)
      { is_native: native, lossy }
    }
  }
}

///|
/// 原值优先取扩展里的键
fn ext_num(exts : Array[@v3.ExtensionPayload], key : String) -> @jsonlib.Json? {
  find_in_payloads(exts, key)
}

///|
/// uuid 还原：数字形态优先（官方是数字），非数字串原样保留。
///
/// **空串必须返回 None**：否则"无 uuid 的记录"第一次导出没有 `uuid` 键、
/// 重导入后 `source_danmaku.id == ""`、第二次导出就多出 `"uuid":""` ——
/// 导出不再幂等，且伪造了一个官方从不发送的空字段。
fn uuid_json_of(origin : @v3.OriginRecord?) -> @jsonlib.Json? {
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
/// 导出单条记录为 item JSON 对象（键值对数组）。
///
/// 键序对齐官方响应：
/// color, memberUuid, roleImage, uuid, barrageUuid, roleUuid, content, colorList,
/// likeNum, times, isBarrageEmoji, vodUuid, unLikeNum, roleName, sactionUuid,
/// emojiUuidList
fn item_of(
  rec : @v3.DanmakuRecord,
  origin : @v3.OriginRecord?,
  policy : MaiduiduiExportPolicy,
) -> Array[(String, @jsonlib.Json)] raise {
  let info = route_of(origin)
  let force_lossy = policy is MaiduiduiExportPolicy::Lossy
  let lossy = force_lossy || info.lossy
  let out : Array[(String, @jsonlib.Json)] = []
  let exts = match origin {
    Some(o) => o.extensions
    None => []
  }
  match rec.data {
    Some(d) => {
      // ---- colorList：原值优先；否则由 color_argb 反推单色方案 ----
      let color_json : @jsonlib.Json? = match d.appearance {
        Some(a) =>
          match a.font {
            Some(f) =>
              match f.color_argb {
                Some(argb) => Some(@jsonlib.Json::string(@sem.rgb_to_hex(@sem.rgb_of(argb))))
                None => None
              }
            None => None
          }
        None => None
      }
      let color_list_json = match ext_num(exts, "colorList") {
        Some(v) => Some(v)
        None =>
          match color_json {
            Some(c) => Some(@jsonlib.Json::array([c]))
            None => None
          }
      }
      // ---- color：官方弃用冗余字段。原生记录从 colorList[0] 派生，
      //      与官方实际发送一致（barrageUuid=1 时小写 #ffffff，其余大写）；
      //      不做大小写猜测——直接沿用 colorList[0] 的写法。----
      match ext_num(exts, "color") {
        Some(v) => out.push(("color", v))
        None =>
          match color_list_json {
            Some(@jsonlib.Json::Array(a)) =>
              if a.length() > 0 {
                out.push(("color", a[0]))
              }
            Some(v) => out.push(("color", v))
            None => ()
          }
      }
      // ---- memberUuid：扩展原值优先（保空串与逐字节形态），其次由 author.id 反推 ----
      match ext_num(exts, "memberUuid") {
        Some(v) => out.push(("memberUuid", v))
        None =>
          match d.author {
            Some(au) =>
              match au.id {
                Some(id) =>
                  if id.id != "" {
                    out.push(("memberUuid", @jsonlib.Json::string(id.id)))
                  }
                None => ()
              }
            None => ()
          }
      }
      // ---- roleImage / roleUuid / roleName：只有扩展有（本剧恒空，不伪造）----
      match ext_num(exts, "roleImage") {
        Some(v) => out.push(("roleImage", v))
        None => ()
      }
      // ---- uuid ----
      match uuid_json_of(origin) {
        Some(j) => out.push(("uuid", j))
        None =>
          match ext_num(exts, "uuid") {
            Some(v) => out.push(("uuid", v))
            None => ()
          }
      }
      // ---- barrageUuid：原值优先（配色方案 ID）；否则 1（默认白色方案）----
      match ext_num(exts, "barrageUuid") {
        Some(v) => out.push(("barrageUuid", v))
        None => out.push(("barrageUuid", num(1.0)))
      }
      match ext_num(exts, "roleUuid") {
        Some(v) => out.push(("roleUuid", v))
        None => ()
      }
      // ---- content ----
      match d.content {
        Some(c) =>
          match c.body {
            @v3.DanmakuContent_Body::Text(s) => out.push(("content", @jsonlib.Json::string(s)))
            @v3.DanmakuContent_Body::Native(b) => {
              let s : String = try {
                @utf8.decode(b)
              } catch {
                _ => ""
              }
              out.push(("content", @jsonlib.Json::string(s)))
            }
            @v3.DanmakuContent_Body::RichText(_) | @v3.DanmakuContent_Body::NotSet =>
              match ext_num(exts, "content") {
                Some(v) => out.push(("content", v))
                None => ()
              }
          }
        None =>
          match ext_num(exts, "content") {
            Some(v) => out.push(("content", v))
            None => ()
          }
      }
      match color_list_json {
        Some(v) => out.push(("colorList", v))
        None => ()
      }
      // ---- likeNum / unLikeNum：只有扩展有（不发 WeightSignal，无标准位可反推）----
      match ext_num(exts, "likeNum") {
        Some(v) => out.push(("likeNum", v))
        None => ()
      }
      // ---- times：扩展原值优先（保往返字节一致），否则由 time 反推整秒 ----
      match ext_num(exts, "times") {
        Some(v) => out.push(("times", v))
        None =>
          match d.time {
            Some(tm) => out.push(("times", num(@sem.position_ms_to_times(tm.position_ms).to_double())))
            None => ()
          }
      }
      // ---- isBarrageEmoji：原值优先；否则按 content 是否含 $$TOKEN$$ 推断 ----
      match ext_num(exts, "isBarrageEmoji") {
        Some(v) => out.push(("isBarrageEmoji", v))
        None => {
          let mut flag = 0.0
          match d.content {
            Some(c) =>
              match c.body {
                @v3.DanmakuContent_Body::Text(s) =>
                  if @sem.has_emoji_token(s) {
                    flag = 1.0
                  }
                _ => ()
              }
            None => ()
          }
          out.push(("isBarrageEmoji", num(flag)))
        }
      }
      match ext_num(exts, "vodUuid") {
        Some(v) => out.push(("vodUuid", v))
        None => ()
      }
      match ext_num(exts, "unLikeNum") {
        Some(v) => out.push(("unLikeNum", v))
        None => ()
      }
      match ext_num(exts, "roleName") {
        Some(v) => out.push(("roleName", v))
        None => ()
      }
      match ext_num(exts, "sactionUuid") {
        Some(v) => out.push(("sactionUuid", v))
        None => ()
      }
      // ---- emojiUuidList：只有扩展有（token↔ID 非双射，无法反推）----
      match ext_num(exts, "emojiUuidList") {
        Some(v) => out.push(("emojiUuidList", v))
        None => ()
      }
    }
    None => {
      // 无语义体：只能回放扩展原值
      for key in [
        "color", "memberUuid", "roleImage", "uuid", "barrageUuid", "roleUuid",
        "content", "colorList", "likeNum", "times", "isBarrageEmoji", "vodUuid",
        "unLikeNum", "roleName", "sactionUuid", "emojiUuidList",
      ] {
        match ext_num(exts, key) {
          Some(v) => out.push((key, v))
          None => ()
        }
      }
    }
  }
  // ---- raw 里未建模的键也回放（不静默丢字段）----
  for p in payload_of(exts, @sem.MAIDUIDUI_EXT_RAW) {
    let already : Bool = out.any(kv => kv.0 == p.0)
    if !already {
      out.push(p)
    }
  }
  // ---- 载体标记 ----
  if policy == MaiduiduiExportPolicy::Pure {
    ()
  } else if lossy {
    out.push((@sem.MAIDUIDUI_DAN_ANY_FIELD, @jsonlib.Json::string(@sem.MAIDUIDUI_LOSSY_FLAG)))
  } else if !info.is_native {
    out.push((@sem.MAIDUIDUI_DAN_ANY_FIELD, @jsonlib.Json::string(@sem.encode_dan_any(rec))))
  }
  out
}

///|
/// 记录 → 桶号（秒）。无语义体时回退 0。
fn bucket_second_of(
  rec : @v3.DanmakuRecord,
  origin : @v3.OriginRecord?,
) -> Int64 {
  let exts = match origin {
    Some(o) => o.extensions
    None => []
  }
  match ext_num(exts, "times") {
    Some(@jsonlib.Json::Number(n, ..)) => n.to_int64()
    _ =>
      match rec.data {
        Some(d) =>
          match d.time {
            Some(tm) => @sem.position_ms_to_times(tm.position_ms)
            None => 0L
          }
        None => 0L
      }
  }
}

///|
///|
/// maiduidui json 弹幕导出转换器。
#derive(Eq)
pub struct MaiduiduiJsonTransformer {}

///|
pub fn MaiduiduiJsonTransformer::new() -> Self {
  MaiduiduiJsonTransformer::{ }
}

///|
pub impl @adapter_api.DanmakuTransformer for MaiduiduiJsonTransformer with fn info(
  self,
) -> @adapter_api.AdapterInfo {
  ignore(self)
  {
    id: "dan_any.transformer.maiduidui-json",
    version: MAIDUIDUI_ADAPTER_VERSION,
    platform: "maiduidui", carrier: "json", format_version: None, source: None,
  }
}

///|
///|
/// 分片导出会话：状态由闭包捕获（游标 + 原始循环的局部变量），每片最多处理 budget 条记录。
pub struct MaiduiduiJsonExportSession {
  step_fn : (Int) -> @adapter_api.ExportStep raise
}

///|
pub fn MaiduiduiJsonExportSession::new_with_state(
  t : MaiduiduiJsonTransformer,
  batch : @v3.DanmakuBundle,
  policy : MaiduiduiExportPolicy,
) -> MaiduiduiJsonExportSession raise {

  // record_id → origin
  let link_map : Map[String, String] = Map([])
  for l in batch.origin_links {
    match l.origins {
      [] => ()
      first => {
        if !link_map.contains(l.record_id) {
          link_map[l.record_id] = first[0].origin_id
        }
      }
    }
  }
  let origin_by_id : Map[String, @v3.OriginRecord] = Map([])
  for o in batch.origins {
    origin_by_id[o.id] = o
  }
  // ---- 按秒分桶（官方 data 结构）----
  let buckets : Array[(Int64, Array[@jsonlib.Json])] = []
  let total = batch.records.length()
  let mut cursor = 0
  let finish = fn() -> Bytes raise {

  // 桶按时间升序（官方响应天然升序）
  buckets.sort_by(fn(a, b) { a.0.compare(b.0) })
  let bucket_json : Array[@jsonlib.Json] = []
  for (sec, list) in buckets {
    bucket_json.push(
      obj_of([("times", num(sec.to_double())), ("barrageList", @jsonlib.Json::array(list))]),
    )
  }
  // ---- 根级 ----
  let root_pairs : Array[(String, @jsonlib.Json)] = [
    ("msgType", num(0.0)),
    ("msg", @jsonlib.Json::string("操作成功")),
    ("data", @jsonlib.Json::array(bucket_json)),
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
    let origin : @v3.OriginRecord? = match link_map.get(rec.id) {
      Some(oid) =>
        match origin_by_id.get(oid) {
          Some(o) => Some(o)
          None => None
        }
      None => None
    }
    let item = obj_of(item_of(rec, origin, policy))
    let sec = bucket_second_of(rec, origin)
    // 线性查找桶（记录数在单集量级，桶数 ≤ 秒数；不引入排序依赖）
    let mut placed = false
    for i = 0; i < buckets.length(); i = i + 1 {
      if buckets[i].0 == sec {
        buckets[i].1.push(item)
        placed = true
        break
      }
    }
    if !placed {
      let list : Array[@jsonlib.Json] = [item]
      buckets.push((sec, list))
    }
    }
    if cursor < total {
      return @adapter_api.ExportStep::Running(cursor, total)
    }
    @adapter_api.ExportStep::Done(finish())
  }
  { step_fn, }
}

///|
pub fn MaiduiduiJsonExportSession::step(
  self : MaiduiduiJsonExportSession,
  budget : Int,
) -> @adapter_api.ExportStep raise {
  (self.step_fn)(budget)
}

///|
pub fn MaiduiduiJsonExportSession::new(t : MaiduiduiJsonTransformer, batch : @v3.DanmakuBundle) -> MaiduiduiJsonExportSession raise {
  MaiduiduiJsonExportSession::new_with_state(t, batch, MaiduiduiExportPolicy::Default)
}

pub impl @adapter_api.DanmakuTransformer for MaiduiduiJsonTransformer with fn export_bytes(
  self,
  batch : @v3.DanmakuBundle,
) -> Bytes raise {
  MaiduiduiJsonTransformer::export_with_policy(self, batch, MaiduiduiExportPolicy::Default)
}

///|
/// 指定策略导出（Lossy 用于"强制有损"路径）
pub fn MaiduiduiJsonTransformer::export_with_policy(
  self : MaiduiduiJsonTransformer,
  batch : @v3.DanmakuBundle,
  policy : MaiduiduiExportPolicy,
) -> Bytes raise {
  export_with_policy(self, batch, policy)
}

///|
fn export_with_policy(
  t : MaiduiduiJsonTransformer,
  batch : @v3.DanmakuBundle,
  policy : MaiduiduiExportPolicy,
) -> Bytes raise {
  let session = MaiduiduiJsonExportSession::new_with_state(t, batch, policy)
  match session.step(0) {
    @adapter_api.ExportStep::Done(bytes) => bytes
    @adapter_api.ExportStep::Running(_, _) => Bytes::make(0, b'\x00')
  }}

///|
pub fn MaiduiduiJsonExportSession::new_with_config(
  t : MaiduiduiJsonTransformer,
  batch : @v3.DanmakuBundle,
  config : Bytes,
) -> MaiduiduiJsonExportSession raise {
  let policy_opt = @adapter_api.decode_embed_policy_export_option(
    @adapter_api.DanmakuTransformer::info(t).id,
    config,
  )
  let policy = match policy_opt {
    Some(@adapter_api.ExportEmbedPolicy::Lossy) => MaiduiduiExportPolicy::Lossy
    Some(@adapter_api.ExportEmbedPolicy::Pure) => MaiduiduiExportPolicy::Pure
    _ => MaiduiduiExportPolicy::Default
  }
  MaiduiduiJsonExportSession::new_with_state(t, batch, policy)
}

///|
pub impl @adapter_api.DanmakuTransformer for MaiduiduiJsonTransformer with fn export_bytes_with_config(
  self,
  batch : @v3.DanmakuBundle,
  config : Bytes,
) -> Bytes raise {
  let session = MaiduiduiJsonExportSession::new_with_config(self, batch, config)
  match session.step(0) {
    @adapter_api.ExportStep::Done(bytes) => bytes
    @adapter_api.ExportStep::Running(_, _) => Bytes::make(0, b'\x00')
  }
}
