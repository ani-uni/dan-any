// iQiyi（爱奇艺）弹幕 protobuf 导出 Transformer。
//
// v2 无 iqiyi 导出（`git show main:src/adapters/iqiyi.ts` 只有 Adapter + Metadata）。
// 输出契约：proto/compat/iqiyi/danmu/v1/danmu.proto（官方 APK `Danmu.proto` 原样）。
//
// 输出结构：
//   Danmu{1 code="A00000", 2 sum, 3 validSum, 4 duration, 5 ts, 6 entry*, 7 makeVersion}
//   Entry{1 int, 2 bulletInfo*}
//   BulletInfo{全部 string 字段；17 userInfo 嵌套；1000 dan_any_ext；1001 dan_any_client}
//
// 规则：
// - 全部字段**从 iqiyi.raw 扩展按号回放**（原始值原样），再用标准语义覆盖
//   content(2) / showTime(6) / contentType(12) / color(8) / addTime(60) / userInfo.uid
//   这几个 v3 有权威投影的字段（编辑器改过的以标准语义为准）。
// - 字段按号升序写出（protobuf wire 不要求字段序；官方读取按号匹配）。
// - contentId 直取 source_danmaku.id；缺失由 addTime + 序号合成 19 位雪花 ID。
// - 反向转换器（§22/§23/§27）：带 iqiyi 来源 → 直接还原（升级产物/运行时有损 →
//   carrier 写 "lossy"）；无来源 → Embed 把 hex(DanmakuRecord) 写进字段 1000。
//   1000 段远高于官方已用最大号 73，官方客户端按 proto3 未知字段规则忽略。
// - 产物客户端信息写字段 1001（只写首个 bulletInfo），对齐 §27 结构化六字段。

///|
pub const IQIYI_PB_TRANSFORMER_ID : String = "dan_any.transformer.iqiyi-pb"

///|
fn is_iqiyi_origin(metas : Array[@v3.OriginMeta], o : @v3.OriginRecord) -> Bool {
  @json_ext.origin_platform(metas, o) == @sem.IQIYI_PLATFORM &&
  (@json_ext.origin_format(metas, o) == "iqiyi.xml" || @json_ext.origin_format(metas, o) == "iqiyi.pb")
}

///|
#derive(Eq, Debug)
pub struct IqiyiPbTransformer {
  /// 无 iqiyi 来源记录的语义转换模式
  embed : @adapter_api.ExportEmbedPolicy
}

///|
pub fn IqiyiPbTransformer::new() -> Self {
  { embed: @adapter_api.ExportEmbedPolicy::Embed }
}

///|
pub fn IqiyiPbTransformer::with_options(
  embed : @adapter_api.ExportEmbedPolicy,
) -> Self {
  { embed, }
}

///|
pub impl @adapter_api.DanmakuTransformer for IqiyiPbTransformer with fn info(
  self,
) -> @adapter_api.AdapterInfo {
  ignore(self)
  {
    id: IQIYI_PB_TRANSFORMER_ID,
    version: IQIYI_PB_ADAPTER_VERSION,
    platform: "iqiyi", carrier: "pb", format_version: None, source: None,
  }
}

///|
/// 读扩展 JSON 对象
fn read_ext_obj(
  o : @v3.OriginRecord,
  payload_type : String,
) -> Map[String, @json.Json]? {
  for e in o.extensions {
    if e.payload_type == payload_type {
      let r : Result[Map[String, @json.Json]?, Error] = try Ok(
        match @json.parse(@utf8.decode(e.data.clamped_view())) {
          @json.Json::Object(m) => Some(m)
          _ => None
        },
      ) catch {
        _ => Ok(None)
      }
      match r {
        Ok(v) => return v
        Err(_) => return None
      }
    }
  }
  None
}

///|
/// 从 JSON 对象取字符串
fn jstr(m : Map[String, @json.Json], key : String) -> String? {
  match m.get(key) {
    Some(@json.Json::String(s)) => Some(s)
    _ => None
  }
}

///|
/// 名字 → 字段号（契约字段名 + 数字键回退）
fn number_of_name(name : String) -> Int? {
  match name {
    "contentId" => Some(1)
    "content" => Some(2)
    "parentId" => Some(3)
    "gagEventId" => Some(4)
    "gagResources" => Some(5)
    "showTime" => Some(6)
    "font" => Some(7)
    "color" => Some(8)
    "opacity" => Some(9)
    "position" => Some(10)
    "background" => Some(11)
    "contentType" => Some(12)
    "isReply" => Some(13)
    "likeCount" => Some(14)
    "plusCount" => Some(15)
    "dissCount" => Some(16)
    "isShowLike" => Some(18)
    "mentionedTvid" => Some(21)
    "mentionedTitle" => Some(22)
    "subType" => Some(23)
    "src" => Some(26)
    "spoiler" => Some(27)
    "halfScreenShow" => Some(28)
    "themeId" => Some(29)
    "themeHead" => Some(30)
    "themeMiddle" => Some(31)
    "themeTail" => Some(32)
    "scoreLevel" => Some(33)
    "songId" => Some(34)
    "isFirstWaterFall" => Some(35)
    "votePicture" => Some(36)
    "giftPicture" => Some(37)
    "starPicture" => Some(38)
    "starNickname" => Some(39)
    "grossType" => Some(40)
    "emotionType" => Some(41)
    "rhymeHits" => Some(42)
    "window" => Some(43)
    "legendaryWord" => Some(44)
    "legendaryEvent" => Some(45)
    "specialEffectType" => Some(46)
    "isShowLikeTest" => Some(47)
    "rhymeInfo" => Some(48)
    "score" => Some(49)
    "plantGrassInfo" => Some(50)
    "extMap" => Some(51)
    "activityId" => Some(52)
    "spoilerGuess" => Some(53)
    "hitMaskWord" => Some(54)
    "isShowReplyFlag" => Some(55)
    "replyCnt" => Some(56)
    "abTestList" => Some(57)
    "btnType" => Some(58)
    "btnExtJson" => Some(59)
    "addTime" => Some(60)
    "isDirty" => Some(61)
    "variableEffectId" => Some(62)
    "colorInfo" => Some(63)
    "totalCommentCount" => Some(67)
    "commentCount" => Some(68)
    "randomOffset" => Some(69)
    "clientExt" => Some(70)
    "wJDuplicateGroupName" => Some(71)
    "bulletPictureJson" => Some(72)
    "imageEmotionType" => Some(73)
    _ =>
      match @sem.parse_int_str(name) {
        Some(n) if n > 0 => Some(n)
        _ => None
      }
  }
}

///|
/// userInfo 名字 → 号
fn user_number_of_name(name : String) -> Int? {
  match name {
    "senderAvatar" => Some(1)
    "uid" => Some(2)
    "udid" => Some(3)
    "avatarVipLevel" => Some(4)
    "avatarId" => Some(5)
    "name" => Some(6)
    "picL" => Some(7)
    "desc" => Some(8)
    "nameColor" => Some(9)
    "vipLevel" => Some(10)
    _ =>
      // 契约外字段号（适配器用纯数字键写入，见 adapter 的 build_origin_extensions）
      match @sem.parse_int_str(name) {
        Some(n) if n > 0 => Some(n)
        _ => None
      }
  }
}

///|
///|
/// 分片导出会话：状态由闭包捕获（游标 + 原始循环的局部变量），每片最多处理 budget 条记录。
pub struct IqiyiPbExportSession {
  step_fn : (Int) -> @adapter_api.ExportStep raise
}

///|
pub fn IqiyiPbExportSession::new(t : IqiyiPbTransformer, batch : @v3.DanmakuBundle) -> IqiyiPbExportSession raise {
  IqiyiPbExportSession::new_with_state(t, batch)
}

///|
pub fn IqiyiPbExportSession::new_with_state(t : IqiyiPbTransformer, batch : @v3.DanmakuBundle) -> IqiyiPbExportSession raise {

  let origin_by_record = @dan_any.select_primary_origins_by(
    batch,
    o => is_iqiyi_origin(batch.origin_metas, o),
  )
  let mut media_id = "0"
  // ---- 文档级元数据（优先来源扩展）----
  let mut code = "A00000"
  let mut sum = ""
  let mut valid_sum = ""
  let mut duration = "0"
  let mut ts = ""
  let mut make_version = "106"
  let mut doc_loaded = false
  for r in batch.records {
    match origin_by_record.get(r.id) {
      Some(o) => {
        if media_id == "0" {
          match @json_ext.origin_source_media(batch.origin_metas, o) {
            Some(m) => media_id = m.media_id
            None => ()
          }
        }
        if !doc_loaded {
          doc_loaded = true
          match @json_ext.find_origin_ext(batch.origin_metas, o, @sem.IQIYI_EXT_DOC) {
            Some(_) => {
              let m = @json_ext.read_origin_ext_object(batch.origin_metas, o, @sem.IQIYI_EXT_DOC)
              match jstr(m, "code") {
                Some(v) if v != "" => code = v
                _ => ()
              }
              match jstr(m, "sum") {
                Some(v) if v != "" => sum = v
                _ => ()
              }
              match jstr(m, "valid_sum") {
                Some(v) if v != "" => valid_sum = v
                _ => ()
              }
              match jstr(m, "duration") {
                Some(v) if v != "" => duration = v
                _ => ()
              }
              match jstr(m, "ts") {
                Some(v) => ts = v
                None => ()
              }
              match jstr(m, "make_version") {
                Some(v) if v != "" => make_version = v
                _ => ()
              }
            }
            None => ()
          }
        }
      }
      None => ()
    }
  }
  // ---- 逐条 ----
  // 桶号（showTime/60）→ bulletInfo 序列。官方 Entry.int 是 60 秒桶编号。
  let buckets : Map[Int, @buffer.Buffer] = Map([])
  let bucket_order : Array[Int] = []
  let mut count = 0
  let mut seq = 0
  let mut client_written = false
  let total = batch.records.length()
  let mut cursor = 0
  let finish = fn() -> Bytes raise {

  if sum == "" {
    sum = count.to_string()
  }
  if valid_sum == "" {
    valid_sum = count.to_string()
  }
  // ---- Danmu ----
  let out : @buffer.Buffer = @buffer.Buffer()
  write_string_field(out, 1, code)
  write_string_field(out, 2, sum)
  write_string_field(out, 3, valid_sum)
  write_string_field(out, 4, duration)
  write_string_field(out, 5, ts)
  // entry{1 int=桶号, 2 bulletInfo*}
  // 官方 Entry.int 是 60 秒桶编号；按 showTime 重新分桶，与官方分组口径一致，
  // 避免把所有弹幕吞进单个 int=0（审查发现的结构性往返偏差）。
  for bucket in sort_uniq(bucket_order) {
    match buckets.get(bucket) {
      Some(buf) => {
        let entry_body : @buffer.Buffer = @buffer.Buffer()
        write_string_field(entry_body, 1, bucket.to_string())
        entry_body.write_bytesview(buf.to_bytes())
        write_bytes_field(out, 6, entry_body.to_bytes())
      }
      None => ()
    }
  }
  write_string_field(out, 7, make_version)
  out.to_bytes()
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
    let content = match d.content {
      Some(c) =>
        match c.body {
          @v3.DanmakuContent_Body::Text(t) => t
          @v3.DanmakuContent_Body::Native(b) => @utf8.decode(b.clamped_view())
          _ => ""
        }
      None => ""
    }
    let position_ms = match d.time {
      Some(t) => t.position_ms
      None => 0U
    }
    let show_time = @sem.ms_to_seconds_str(position_ms)
    let add_time : String = match d.send_time {
      Some(tsd) =>
        (tsd.seconds * 1000L + (tsd.nanos.to_int64() / 1000000L)).to_string()
      None => "0"
    }
    let content_id : String = match origin {
      Some(o) =>
        match o.source_danmaku {
          Some(sd) if sd.id != "" => sd.id
          _ => synth_content_id(add_time, seq)
        }
      None => synth_content_id(add_time, seq)
    }
    let placement = match d.appearance {
      Some(a) => a.placement
      None => @v3.PLACEMENT_UNSPECIFIED
    }
    let color_hex = match d.appearance {
      Some(a) =>
        match a.font {
          Some(f) =>
            match f.color_argb {
              Some(c) => @sem.format_color_hex(c)
              None => @sem.format_color_hex(@sem.IQIYI_DEF_COLOR)
            }
          None => @sem.format_color_hex(@sem.IQIYI_DEF_COLOR)
        }
      None => @sem.format_color_hex(@sem.IQIYI_DEF_COLOR)
    }
    let uid = match d.author {
      Some(a) =>
        match a.id {
          Some(id) => id.id
          None => ""
        }
      None => ""
    }
    // 原始字段回放 → 号→值表
    let field_values : Map[Int, String] = Map([])
    match origin {
      Some(o) =>
        match read_ext_obj(o, @sem.IQIYI_EXT_RAW) {
          Some(m) => {
            for key in m.keys() {
              match number_of_name(key) {
                Some(n) =>
                  match m.get(key) {
                    Some(@json.Json::String(s)) => field_values[n] = s
                    Some(@json.Json::Number(nv, ..)) => field_values[n] = nv.to_string()
                    _ => ()
                  }
                None => ()
              }
            }
          }
          None => ()
        }
      None => ()
    }
    // 标准语义覆盖（v3 权威投影）
    field_values[1] = content_id
    field_values[2] = content
    field_values[6] = show_time
    field_values[8] = color_hex
    // contentType：与 XML 侧一致，优先来源原值（含 2/8/9/10/305 这些 Placement 无法
    // 表达的值）。若无来源才由 Placement 反推——否则 305/10 → UNSPECIFIED → 导出 0
    // → 重导入变 SCROLL_RTL，Placement 在往返中会被悄悄改掉。
    field_values[12] = match origin {
      Some(_) =>
        match field_values.get(12) {
          Some(v) if v != "" => v
          _ => @sem.placement_to_content_type(placement).to_string()
        }
      None => @sem.placement_to_content_type(placement).to_string()
    }
    field_values[60] = add_time
    // userInfo 子消息
    let user_vals : Map[Int, String] = Map([])
    match origin {
      Some(o) =>
        match read_ext_obj(o, @sem.IQIYI_EXT_USER) {
          Some(m) => {
            for key in m.keys() {
              match user_number_of_name(key) {
                Some(n) =>
                  match m.get(key) {
                    Some(@json.Json::String(s)) => user_vals[n] = s
                    _ => ()
                  }
                None => ()
              }
            }
          }
          None => ()
        }
      None => ()
    }
    user_vals[2] = uid
    let user_body : @buffer.Buffer = @buffer.Buffer()
    for n in sort_uniq(user_vals.keys().to_array()) {
      match user_vals.get(n) {
        Some(v) => write_string_field(user_body, n, v)
        None => ()
      }
    }
    // minVersion（字段 20，结构化子消息；从 iqiyi.min_version 扩展回放）
    let mv_vals : Map[Int, String] = Map([])
    match origin {
      Some(o) =>
        match read_ext_obj(o, @sem.IQIYI_EXT_MIN_VERSION) {
          Some(m) => {
            for key in m.keys().to_array() {
              match min_version_number(key) {
                Some(n) =>
                  match m.get(key) {
                    Some(@json.Json::String(s)) => mv_vals[n] = s
                    _ => ()
                  }
                None => ()
              }
            }
          }
          None => ()
        }
      None => ()
    }
    let mv_body : @buffer.Buffer = @buffer.Buffer()
    for n in sort_uniq(mv_vals.keys().to_array()) {
      match mv_vals.get(n) {
        Some(v) => write_string_field(mv_body, n, v)
        None => ()
      }
    }
    // bulletInfo：按号升序写（wire 不要求字段序）
    let bi_body : @buffer.Buffer = @buffer.Buffer()
    let mut user_written = false
    for n in sort_uniq(field_values.keys().to_array()) {
      if n == 17 {
        continue // userInfo 由 user_body 单独写出（其值不在 field_values 里）
      }
      // 17 号之前先写 userInfo，保持字段整体升序
      if n > 17 && !user_written {
        write_bytes_field(bi_body, 17, user_body.to_bytes())
        user_written = true
      }
      match field_values.get(n) {
        Some(v) => write_string_field(bi_body, n, v)
        None => ()
      }
    }
    if !user_written {
      write_bytes_field(bi_body, 17, user_body.to_bytes())
    }
    // minVersion（20）紧随 userInfo 之后，与官方声明序一致
    if mv_vals.length() > 0 {
      write_bytes_field(bi_body, 20, mv_body.to_bytes())
    }
    // 反向转换器载体（字段 1000）
    let kind = @dan_any.classify_origin_opt_with(
      origin,
      o => is_iqiyi_origin(batch.origin_metas, o),
    )
    let carrier : Bytes? = match
      @dan_any.resolve_carrier_action(origin, kind, t.embed, metas=batch.origin_metas) {
      @dan_any.CarrierAction::Omit => None
      @dan_any.CarrierAction::Lossy => Some(@utf8.encode("lossy"))
      @dan_any.CarrierAction::Embed => Some(@sem.encode_dan_any_bytes(r))
    }
    match carrier {
      Some(c) => write_bytes_field(bi_body, 1000, c)
      None => ()
    }
    // 产物客户端信息（字段 1001，只写首个）
    if !client_written && t.embed != @adapter_api.ExportEmbedPolicy::Pure {
      let info = @sem.client_info(
        IQIYI_PB_TRANSFORMER_ID,
        IQIYI_PB_ADAPTER_VERSION,
        media_id,
      )
      let pairs_json : Array[(String, @json.Json)] = []
      for pair in info.fields() {
        pairs_json.push((pair.0, @json.Json::string(pair.1)))
      }
      let cjson = @json_ext.jobj(pairs_json).stringify()
      write_string_field(bi_body, 1001, cjson)
      client_written = true
    }
    let bucket = (position_ms / 60000U).reinterpret_as_int()
    match buckets.get(bucket) {
      Some(buf) => buf.write_bytesview(encode_entry_bullet(bi_body.to_bytes()))
      None => {
        let buf : @buffer.Buffer = @buffer.Buffer()
        buf.write_bytesview(encode_entry_bullet(bi_body.to_bytes()))
        buckets[bucket] = buf
        bucket_order.push(bucket)
      }
    }
    count += 1
    seq += 1
    }
    if cursor < total {
      return @adapter_api.ExportStep::Running(cursor, total)
    }
    @adapter_api.ExportStep::Done(finish())
  }
  { step_fn, }
}

///|
pub fn IqiyiPbExportSession::step(
  self : IqiyiPbExportSession,
  budget : Int,
) -> @adapter_api.ExportStep raise {
  (self.step_fn)(budget)
}

pub impl @adapter_api.DanmakuTransformer for IqiyiPbTransformer with fn export_bytes(
  self,
  batch : @v3.DanmakuBundle,
) -> Bytes raise {
  let session = IqiyiPbExportSession::new(self, batch)
  match session.step(0) {
    @adapter_api.ExportStep::Done(bytes) => bytes
    @adapter_api.ExportStep::Running(_, _) => Bytes::make(0, b'\x00')
  }}

///|
/// 升序去重（标准库 Array::sort + 相邻去重，不重复实现排序算法）
fn sort_uniq(a : Array[Int]) -> Array[Int] {
  let tmp : Array[Int] = []
  for v in a {
    tmp.push(v)
  }
  tmp.sort()
  let out : Array[Int] = []
  for v in tmp {
    if out.is_empty() || out[out.length() - 1] != v {
      out.push(v)
    }
  }
  out
}

///|
/// 构造 19 位雪花式 contentId
fn synth_content_id(add_time : String, seq : Int) -> String {
  let ts = match @sem.parse_int64_str(add_time) {
    Some(v) =>
      if v > 0L {
        v.to_string()
      } else {
        "0"
      }
    None => "0"
  }
  let mut head = ts
  while head.length() < 13 {
    head = "0" + head
  }
  let mut tail = seq.to_string()
  while tail.length() < 9 {
    tail = "0" + tail
  }
  head + tail
}

///|
/// Entry 消息内的 bulletInfo 字段（number 2）
fn encode_entry_bullet(bi : Bytes) -> Bytes {
  let buf : @buffer.Buffer = @buffer.Buffer()
  write_bytes_field(buf, 2, bi)
  buf.to_bytes()
}

///|
/// minVersion 名字 → 字段号
fn min_version_number(name : String) -> Int? {
  match name {
    "iPhone" => Some(1)
    "iPad" => Some(2)
    "GPhone" => Some(3)
    "GPad" => Some(4)
    _ =>
      match @sem.parse_int_str(name) {
        Some(n) if n > 0 => Some(n)
        _ => None
      }
  }
}

///|
pub fn IqiyiPbExportSession::new_with_config(
  t : IqiyiPbTransformer,
  batch : @v3.DanmakuBundle,
  config : Bytes,
) -> IqiyiPbExportSession raise {
  let policy = @adapter_api.decode_embed_policy_export_option(
    @adapter_api.DanmakuTransformer::info(t).id,
    config,
  )
  let effective = match policy {
    Some(p) => IqiyiPbTransformer::with_options(p)
    None => t
  }
  IqiyiPbExportSession::new(effective, batch)
}

///|
pub impl @adapter_api.DanmakuTransformer for IqiyiPbTransformer with fn export_bytes_with_config(
  self,
  batch : @v3.DanmakuBundle,
  config : Bytes,
) -> Bytes raise {
  let session = IqiyiPbExportSession::new_with_config(self, batch, config)
  match session.step(0) {
    @adapter_api.ExportStep::Done(bytes) => bytes
    @adapter_api.ExportStep::Running(_, _) => Bytes::make(0, b'\x00')
  }
}
