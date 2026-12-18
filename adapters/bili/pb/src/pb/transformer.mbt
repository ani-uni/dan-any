// bili PB 导出 Transformer：records → DmSegMobileReply → binpb。
// 反向转换器（2026-11-28 定案）：带 bili 来源元数据的记录直接还原；无来源记录走
// 语义转换——Embed 模式经 dan_any_ext(field 1000) 内嵌标准 DanmakuRecord（重导入经
// content_digest 校验无损还原）；Lossy 模式 dan_any_lossy(field 1001)=true（重导入被
// LossyReimportRejected 拒绝）。command 弹幕默认跳过。
// 对齐 v2 BiliGrpcTransformer 导出行为（普通弹幕往返；mode/pool/attr 从扩展还原）。

///|
#derive(Eq, Debug)
pub struct BiliPbTransformer {
  /// 跳过 command 弹幕（默认 true；command 卡片不可映射进 seg 格式）
  skip_command : Bool
  /// 无 bili 来源记录的语义转换模式（默认 Embed=内嵌标准 DanmakuRecord 无损还原；
  /// Lossy=有损转换，dan_any_lossy=true 标记，重导入被拒绝）
  embed : @sem.BiliEmbedMode
}

///|
pub fn BiliPbTransformer::new() -> Self {
  { skip_command: true, embed: @sem.BiliEmbedMode::Embed }
}

///|
pub fn BiliPbTransformer::with_options(
  skip_command : Bool,
  embed : @sem.BiliEmbedMode,
) -> Self {
  { skip_command, embed }
}

///|
pub impl @adapter_api.DanmakuTransformer for BiliPbTransformer with fn info(
  self,
) -> @adapter_api.AdapterInfo {
  ignore(self)
  {
    id: "dan_any.transformer.bili-pb",
    version: PB_ADAPTER_VERSION,
    platform: "bili", carrier: "pb", format_version: None, source: None,
  }
}

///|
/// 读取扩展载荷 JSON 对象（缺失/坏数据返回 None）
fn read_ext_object(
  o : @v3.OriginRecord,
  payload_type : String,
) -> Map[String, @json.Json]? {
  for e in o.extensions {
    if e.payload_type == payload_type {
      let r : Result[Map[String, @json.Json]?, Error] = try Ok(
        match @json.parse(bytes_to_string(e.data)) {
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
fn ext_int(m : Map[String, @json.Json], key : String) -> Int? {
  match m.get(key) {
    Some(@json.Json::Number(n, ..)) => Some(n.to_int())
    _ => None
  }
}

///|
///|
/// 分片导出会话：状态由闭包捕获（游标 + 原始循环的局部变量），每片最多处理 budget 条记录。
pub struct BiliPbExportSession {
  step_fn : (Int) -> @adapter_api.ExportStep raise
}

///|
pub fn BiliPbExportSession::new(t : BiliPbTransformer, batch : @v3.DanmakuBundle) -> BiliPbExportSession raise {
  BiliPbExportSession::new_with_state(t, batch)
}

///|
pub fn BiliPbExportSession::new_with_state(t : BiliPbTransformer, batch : @v3.DanmakuBundle) -> BiliPbExportSession raise {

  let origin_by_record : Map[String, @v3.OriginRecord] = Map([])
  for link in batch.origin_links {
    for att in link.origins {
      for o in batch.origins {
        if o.id == att.origin_id {
          origin_by_record[link.record_id] = o
        }
      }
    }
  }
  let weight_by_record : Map[String, UInt] = Map([])
  for s in batch.weight_signals {
    match weight_by_record.get(s.target_record_id) {
      Some(_) => ()
      None => weight_by_record[s.target_record_id] = (s.value * 100.0).to_uint()
    }
  }
  let elems : Array[@bilidm.DanmakuElem] = []
  let total = batch.records.length()
  let mut cursor = 0
  let finish = fn() -> Bytes raise {

  // dan-any v3 产品标记（对齐 v2 tip 结构，便于后续自动迁移）
  let mut chatid = ""
  for r in batch.records {
    match origin_by_record.get(r.id) {
      Some(o) =>
        match o.source_media {
          Some(m) => if chatid == "" { chatid = m.media_id }
          None => ()
        }
      None => ()
    }
  }
  let reply : @bilidm.DmSegMobileReply = {
    elems,
    state: 0,
    ai_flag: None,
    segment_rules: [],
    colorful_src: [],
    context_src: "",
    dan_any_client: if t.embed == @sem.BiliEmbedMode::Pure {
      None
    } else {
      Some(
        @sem.client_json("dan_any.transformer.bili-pb", PB_ADAPTER_VERSION, chatid),
      )
    },
  }
  let buf : @buffer.Buffer = Buffer()
  reply.write(buf)
  buf.to_bytes()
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
    // command 弹幕不可映射进 seg 格式 → 跳过
    match origin {
      Some(o) =>
        if o.extensions.iter().any(e => e.payload_type == "bili.command") &&
          t.skip_command {
          continue
        }
      None => ()
    }
    // 反向转换器：有 bili 来源 → 直接还原；无来源 → 语义转换（内嵌/有损）
    // "直接还原"仅限 seg 同族来源（bili.xml / bili.pb），且排除“还原载体”来源：
    // 后者没有可回放的原始行，必须重新内嵌 dan_any_ext（否则第二次导出静默丢载体）。
    // command/up 来源不可原生映射进 seg 格式，走语义转换（内嵌/有损）
    let has_restored_carrier = match origin {
      Some(o) => o.extensions.any(e => e.payload_type == @sem.BILI_EXT_RESTORED)
      None => false
    }
    let has_bili_origin = match origin {
      Some(o) =>
        o.platform == @sem.BILI_PLATFORM &&
        (o.format == "bili.xml" || o.format == "bili.pb") &&
        !has_restored_carrier
      None => false
    }
    // v1/v2 升级产物 + 运行时检出有损 → 显式有损标记（不作为原生 bili 行直转输出）
    let (dan_any_ext, dan_any_lossy) : (Bytes?, Bool?) = if t.embed == @sem.BiliEmbedMode::Pure {
      (None, None)
    } else if has_restored_carrier {
      // 还原来源：强制重嵌（即使策略为 Lossy，也不能把无损载体误标有损）
      let buf : @buffer.Buffer = Buffer()
      r.write(buf)
      (Some(buf.to_bytes()), None)
    } else if has_bili_origin {
      match origin {
        Some(o) if @sem.is_upgrade_lossy(o) => (None, Some(true))
        _ => (None, None)
      }
    } else {
      match t.embed {
        @sem.BiliEmbedMode::Embed => {
          let buf : @buffer.Buffer = Buffer()
          r.write(buf)
          (Some(buf.to_bytes()), None)
        }
        @sem.BiliEmbedMode::Lossy => (None, Some(true))
        @sem.BiliEmbedMode::Pure => (None, None)
      }
    }
    // ---- mode / pool（优先扩展原始值）----
    let placement = match d.appearance {
      Some(a) => a.placement
      None => @v3.PLACEMENT_UNSPECIFIED
    }
    let is_native = match d.content {
      Some(c) =>
        match c.body {
          @v3.DanmakuContent_Body::Native(_) => true
          _ => false
        }
      None => false
    }
    let tags = match d.classification {
      Some(c) => c.tags
      None => []
    }
    let mut mode = @sem.placement_to_mode(placement)
    let mut pool = @sem.tags_to_pool(tags)
    match origin {
      Some(o) =>
        match read_ext_object(o, "bili.origin_mode") {
          Some(m) => {
            match ext_int(m, "mode") {
              Some(v) =>
                if (is_native && v >= 7 && v <= 9) || (!is_native && v >= 1 && v <= 6) {
                  mode = v
                } else if is_native && v == 0 {
                  // 高级弹幕但无原始 mode：回退 1（v2 行为）
                  mode = 1
                }
              None => ()
            }
            match ext_int(m, "pool") {
              Some(v) => pool = v
              None => ()
            }
          }
          None => ()
        }
      None => ()
    }
    // ---- attr（扩展原始值还原）----
    let mut attr = 0
    match origin {
      Some(o) =>
        match read_ext_object(o, "bili.attr") {
          Some(m) =>
            match ext_int(m, "attr") {
              Some(v) => attr = v
              None => ()
            }
          None => ()
        }
      None => ()
    }
    // ---- like_count 等（bili.elem 扩展还原）----
    let mut like_count : Int64 = 0L
    let mut dm_from : @bilidm.DmFromType = @bilidm.DmFromType::from_enum(
      @lib.Enum(0U),
    )
    match origin {
      Some(o) =>
        match read_ext_object(o, "bili.elem") {
          Some(m) => {
            match m.get("like_count") {
              Some(@json.Json::Number(n, ..)) => like_count = n.to_int64()
              _ => ()
            }
            match ext_int(m, "dm_from") {
              Some(v) =>
                dm_from = @bilidm.DmFromType::from_enum(@lib.Enum(v.reinterpret_as_uint()))
              None => ()
            }
          }
          None => ()
        }
      None => ()
    }
    let content = match d.content {
      Some(c) =>
        match c.body {
          @v3.DanmakuContent_Body::Text(text) => text
          @v3.DanmakuContent_Body::Native(data) => bytes_to_string(data)
          _ => ""
        }
      None => ""
    }
    let (size_px, color_argb) = match d.appearance {
      Some(a) =>
        match a.font {
          Some(f) => (f.size_px, f.color_argb)
          None => (None, None)
        }
      None => (None, None)
    }
    let mid_hash = match d.author {
      Some(a) =>
        match a.id {
          Some(id) => id.id
          None => ""
        }
      None => ""
    }
    let oid : Int64 = match origin {
      Some(o) =>
        match o.source_media {
          Some(m) =>
            match @sem.parse_int64_str(m.media_id) {
              Some(v) => v
              None => 0L
            }
          None => 0L
        }
      None => 0L
    }
    let dmid : Int64 = match @sem.parse_int64_str(r.id) {
      Some(v) => v
      None => 0L
    }
    elems.push({
      id: dmid,
      progress: match d.time {
        Some(t) => t.position_ms.reinterpret_as_int()
        None => 0
      },
      mode,
      fontsize: match size_px {
        Some(v) => v.reinterpret_as_int()
        None => 25
      },
      color: match color_argb {
        Some(v) => @sem.argb_to_rgb(v)
        None => 16777215U
      },
      mid_hash,
      content,
      ctime: match d.send_time {
        Some(ts) => ts.seconds
        None => 0L
      },
      weight: match weight_by_record.get(r.id) {
        Some(w) => w.reinterpret_as_int()
        None => 0
      },
      action: "",
      pool,
      id_str: r.id,
      attr,
      like_count,
      animation: "",
      extra: "",
      colorful: @bilidm.DmColorfulType::from_enum(@lib.Enum(0U)),
      type_: 1,
      oid,
      dm_from,
      dan_any_ext,
      dan_any_lossy,
    })
    }
    if cursor < total {
      return @adapter_api.ExportStep::Running(cursor, total)
    }
    @adapter_api.ExportStep::Done(finish())
  }
  { step_fn, }
}

///|
pub fn BiliPbExportSession::step(
  self : BiliPbExportSession,
  budget : Int,
) -> @adapter_api.ExportStep raise {
  (self.step_fn)(budget)
}

pub impl @adapter_api.DanmakuTransformer for BiliPbTransformer with fn export_bytes(
  self,
  batch : @v3.DanmakuBundle,
) -> Bytes raise {
  let session = BiliPbExportSession::new(self, batch)
  match session.step(0) {
    @adapter_api.ExportStep::Done(bytes) => bytes
    @adapter_api.ExportStep::Running(_, _) => Bytes::make(0, b'\x00')
  }
}

///|
pub fn BiliPbExportSession::new_with_config(
  t : BiliPbTransformer,
  batch : @v3.DanmakuBundle,
  config : Bytes,
) -> BiliPbExportSession raise {
  let (policy, skip_cmd) = @adapter_api.decode_bili_export_options(
    "dan_any.transformer.bili-pb",
    config,
  )
  let embed = match policy {
    Some(@adapter_api.ExportEmbedPolicy::Lossy) => @sem.BiliEmbedMode::Lossy
    Some(@adapter_api.ExportEmbedPolicy::Embed) => @sem.BiliEmbedMode::Embed
    Some(@adapter_api.ExportEmbedPolicy::Pure) => @sem.BiliEmbedMode::Pure
    None => t.embed
  }
  let skip_command = match skip_cmd {
    Some(v) => v
    None => t.skip_command
  }
  BiliPbExportSession::new(
    BiliPbTransformer::with_options(skip_command, embed),
    batch,
  )
}

///|
pub impl @adapter_api.DanmakuTransformer for BiliPbTransformer with fn export_bytes_with_config(
  self,
  batch : @v3.DanmakuBundle,
  config : Bytes,
) -> Bytes raise {
  let session = BiliPbExportSession::new_with_config(self, batch, config)
  match session.step(0) {
    @adapter_api.ExportStep::Done(bytes) => bytes
    @adapter_api.ExportStep::Running(_, _) => Bytes::make(0, b'\x00')
  }
}
