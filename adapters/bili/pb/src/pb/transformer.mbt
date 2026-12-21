// bili PB 导出 Transformer：records → DmSegMobileReply → binpb。
// 反向转换器（2026-11-28 定案）：带 bili 来源元数据的记录直接还原；无来源记录走
// 语义转换——Embed 模式经 dan_any_ext(field 1000) 内嵌标准 DanmakuRecord（重导入经
// content_digest 校验无损还原）；Lossy 模式 dan_any_lossy(field 1001)=true（重导入被
// LossyReimportRejected 拒绝）。command 弹幕默认跳过。
// 对齐 v2 BiliGrpcTransformer 导出行为（普通弹幕往返；mode/pool/attr 从扩展还原）。

///|
fn is_bili_seg_origin(metas : Array[@v3.OriginMeta], o : @v3.OriginRecord) -> Bool {
  @json_ext.origin_platform(metas, o) == @sem.BILI_PLATFORM &&
  (@json_ext.origin_format(metas, o) == "bili.xml" || @json_ext.origin_format(metas, o) == "bili.pb")
}

///|
#derive(Eq, Debug)
pub struct BiliPbTransformer {
  /// 跳过 command 弹幕（默认 true；command 卡片不可映射进 seg 格式）
  skip_command : Bool
  /// 无 bili 来源记录的语义转换模式（默认 Embed=内嵌标准 DanmakuRecord 无损还原；
  /// Lossy=有损转换，dan_any_lossy=true 标记，重导入被拒绝）
  embed : @adapter_api.ExportEmbedPolicy
}

///|
pub fn BiliPbTransformer::new() -> Self {
  { skip_command: true, embed: @adapter_api.ExportEmbedPolicy::Embed }
}

///|
pub fn BiliPbTransformer::with_options(
  skip_command : Bool,
  embed : @adapter_api.ExportEmbedPolicy,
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

  let origin_by_record = @dan_any.select_primary_origins_by(
    batch,
    o => is_bili_seg_origin(batch.origin_metas, o),
  )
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
        match @json_ext.origin_source_media(batch.origin_metas, o) {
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
    dan_any_client: if t.embed == @adapter_api.ExportEmbedPolicy::Pure {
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
    let kind = @dan_any.classify_origin_opt_with(
      origin,
      o => is_bili_seg_origin(batch.origin_metas, o),
    )
    let (dan_any_ext, dan_any_lossy) : (Bytes?, Bool?) = match
      @dan_any.resolve_carrier_action(origin, kind, t.embed, metas=batch.origin_metas) {
      @dan_any.CarrierAction::Omit => (None, None)
      @dan_any.CarrierAction::Lossy => (None, Some(true))
      @dan_any.CarrierAction::Embed => {
        let buf : @buffer.Buffer = Buffer()
        r.write(buf)
        (Some(buf.to_bytes()), None)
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
    let is_downgraded = tags.contains(@v3.Tag::TAG_DOWNGRADED)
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
              Some(v) => if !(is_downgraded && v == 2) { pool = v }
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
          @v3.DanmakuContent_Body::RichText(rich) => {
            let sb = StringBuilder()
            for block in rich.blocks {
              match block.block {
                @v3.RichTextBlock_Block::Text(t) => sb.write_string(t)
                _ => ()
              }
            }
            sb.to_string()
          }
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
        match @json_ext.origin_source_media(batch.origin_metas, o) {
          Some(m) =>
            match @sem.parse_int64_str(m.media_id) {
              Some(v) => v
              None => 0L
            }
          None => 0L
        }
      None => 0L
    }
    let export_dmid : String = if kind is @dan_any.OriginKind::Native {
      match origin {
        Some(o) =>
          match o.source_danmaku {
            Some(sd) if sd.id != "" && sd.id != "0" => sd.id
            _ => ""
          }
        None => ""
      }
    } else {
      ""
    }
    let dmid : Int64 = match @sem.parse_int64_str(export_dmid) {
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
      id_str: export_dmid,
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
    Some(p) => p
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
