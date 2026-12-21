// DanUni v2 PB 导出 Transformer：records → ListDanResponse → binpb。

///|
#derive(Eq)
pub struct DanuniV2PbTransformer {
  default_domain : String
}

///|
pub fn DanuniV2PbTransformer::new() -> Self {
  { default_domain: "danuni", }
}

///|
pub impl @adapter_api.DanmakuTransformer for DanuniV2PbTransformer with fn info(
  self,
) {
  ignore(self)
  {
    id: "dan_any.transformer.danuni-v2-pb",
    version: PB_ADAPTER_VERSION,
    platform: "danuni", carrier: "binpb", format_version: Some("v2"), source: None,
  }
}

///|
///|
/// 分片导出会话：状态由闭包捕获（游标 + 原始循环的局部变量），每片最多处理 budget 条记录。
pub struct DanuniV2PbExportSession {
  step_fn : (Int) -> @adapter_api.ExportStep raise
}

///|
pub fn DanuniV2PbExportSession::new(t : DanuniV2PbTransformer, batch : @v3.DanmakuBundle) -> DanuniV2PbExportSession raise {
  DanuniV2PbExportSession::new_with_state(t, batch)
}

///|
pub fn DanuniV2PbExportSession::new_with_config(
  t : DanuniV2PbTransformer,
  batch : @v3.DanmakuBundle,
  config : Bytes,
) -> DanuniV2PbExportSession raise {
  let domain = @adapter_api.decode_default_domain_export_option(
    "dan_any.transformer.danuni-v2-pb",
    config,
  )
  let effective : DanuniV2PbTransformer = match domain {
    Some(d) => { default_domain: d }
    None => t
  }
  DanuniV2PbExportSession::new(effective, batch)
}

///|
pub impl @adapter_api.DanmakuTransformer for DanuniV2PbTransformer with fn export_bytes_with_config(
  self,
  batch : @v3.DanmakuBundle,
  config : Bytes,
) -> Bytes raise {
  let session = DanuniV2PbExportSession::new_with_config(self, batch, config)
  match session.step(0) {
    @adapter_api.ExportStep::Done(bytes) => bytes
    @adapter_api.ExportStep::Running(_, _) => Bytes::make(0, b'\x00')
  }
}

///|
pub fn DanuniV2PbExportSession::new_with_state(t : DanuniV2PbTransformer, batch : @v3.DanmakuBundle) -> DanuniV2PbExportSession raise {

  let origin_by_record = @dan_any.select_primary_origins_by(
    batch,
    o => @json_ext.origin_format(batch.origin_metas, o) == "danuni.v2.binpb",
  )
  let weight_by_record : Map[String, UInt32] = Map([])
  for s in batch.weight_signals {
    match weight_by_record.get(s.target_record_id) {
      Some(_) => ()
      None => weight_by_record[s.target_record_id] = (s.value * 100.0).to_uint()
    }
  }
  let danmakus : Array[@danuniv1.Danmaku] = []
  let total = batch.records.length()
  let mut cursor = 0
  let finish = fn() -> Bytes raise {

  let resp : @danuniv1.ListDanResponse = { danmakus, }
  let buf : @buffer.Buffer = Buffer()
  resp.write(buf)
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
    danmakus.push(record_to_pb(t, r, batch.origin_metas, origin_by_record, weight_by_record))
    }
    if cursor < total {
      return @adapter_api.ExportStep::Running(cursor, total)
    }
    @adapter_api.ExportStep::Done(finish())
  }
  { step_fn, }
}

///|
pub fn DanuniV2PbExportSession::step(
  self : DanuniV2PbExportSession,
  budget : Int,
) -> @adapter_api.ExportStep raise {
  (self.step_fn)(budget)
}

pub impl @adapter_api.DanmakuTransformer for DanuniV2PbTransformer with fn export_bytes(
  self,
  batch : @v3.DanmakuBundle,
) -> Bytes raise {
  let session = DanuniV2PbExportSession::new(self, batch)
  match session.step(0) {
    @adapter_api.ExportStep::Done(bytes) => bytes
    @adapter_api.ExportStep::Running(_, _) => Bytes::make(0, b'\x00')
  }}

///|
fn record_to_pb(
  t : DanuniV2PbTransformer,
  r : @v3.DanmakuRecord,
  origin_metas : Array[@v3.OriginMeta],
  origin_by_record : Map[String, @v3.OriginRecord],
  weight_by_record : Map[String, UInt32],
) -> @danuniv1.Danmaku raise {
  let d = match r.data {
    Some(d) => d
    None =>
      raise @adapter_api.AdapterError::MalformedInput(
        "record 缺少 data: \{r.id}",
      )
  }
  // 扩展还原
  let mut extra_json : @json.Json? = None
  let stored_attr : Array[String] = []
  let mut platform_str : String? = None
  let mut sem_lossy = false
  match origin_by_record.get(r.id) {
    Some(o) => {
      match @json_ext.origin_fidelity(origin_metas, o) {
        Some(f) =>
          sem_lossy = f.semantic_fidelity == @v3.FIDELITY_PARTIAL ||
            f.semantic_fidelity == @v3.FIDELITY_UNKNOWN
        None => ()
      }
      for ext in o.extensions {
        match ext.payload_type {
          "danuni.v2.extra" =>
            match @json.parse(bytes_to_string(ext.data)) {
              parsed => extra_json = Some(parsed)
            }
          "danuni.v2.attr" =>
            match @json.parse(bytes_to_string(ext.data)) {
              @json.Json::Array(arr) =>
                for jv in arr {
                  match jv {
                    @json.Json::String(s) => stored_attr.push(s)
                    _ => ()
                  }
                }
              _ => ()
            }
          "danuni.v2.platform" => platform_str = Some(bytes_to_string(ext.data))
          _ => ()
        }
      }
    }
    None => ()
  }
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
  let mode = @common.placement_to_mode(placement, is_native)
  let tags = match d.classification {
    Some(c) => c.tags
    None => []
  }
  let (pool, attr) = @common.pool_attr_from_tags(tags, sem_lossy)
  let attr_names_list = attr
  for a in stored_attr {
    if !attr_names_list.contains(a) {
      attr_names_list.push(a)
    }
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
  let soid = match origin_by_record.get(r.id) {
    Some(o) =>
      match o.source_danmaku {
        Some(id) => "\{id.id}@\{id.domain}"
        None => "anonymous@\{t.default_domain}"
      }
    None => "anonymous@\{t.default_domain}"
  }
  let sender_id = match d.author {
    Some(a) =>
      match a.id {
        Some(id) => "\{id.id}@\{id.domain}"
        None => "anonymous@\{t.default_domain}"
      }
    None => "anonymous@\{t.default_domain}"
  }
  let progress_ms = match d.time {
    Some(t) => t.position_ms
    None => 0U
  }
  let extra_str = match extra_json {
    Some(e) =>
      if tags.contains(@v3.Tag::TAG_DOWNGRADED) {
        match @common.strip_advanced_extra(e) {
          Some(clean) => Some(clean.stringify())
          None => None
        }
      } else {
        Some(e.stringify())
      }
    None => None
  }
  {
    soid,
    dmid: r.id,
    progress: progress_ms.reinterpret_as_int(),
    mode: pb_mode(mode),
    fontsize: match size_px {
      Some(v) => v.reinterpret_as_int()
      None => 25
    },
    color: match color_argb {
      Some(v) => v.reinterpret_as_int()
      None => 16777215
    },
    sender_id,
    content,
    ctime: d.send_time,
    weight: match weight_by_record.get(r.id) {
      Some(w) => w.reinterpret_as_int()
      None => 0
    },
    pool: pb_pool(pool),
    attr: attr_names_list,
    platform: platform_str,
    extra_v1: None,
    extra: extra_str,
  }
}

///|
/// v2 mode 数字 → PB Mode 枚举
fn pb_mode(mode : Int32) -> @danuniv1.Mode {
  @danuniv1.Mode::from_enum(@lib.Enum(mode.reinterpret_as_uint()))
}

///|
/// v2 pool 数字 → PB Pool 枚举
fn pb_pool(pool : Int32) -> @danuniv1.Pool {
  @danuniv1.Pool::from_enum(@lib.Enum(pool.reinterpret_as_uint()))
}
