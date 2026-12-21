// DanUni v2 JSON 导出 Transformer（映射规范 §1-§7 反向）。
// 全量输出（非 minify）；v2 兼容字段（extra/attr/platform/HighLike 等）从
// OriginRecord.extensions 还原；Compatible 属性由语义保真推导。

///|
#derive(Eq)
pub struct DanuniV2JsonTransformer {
  /// 缺省来源空间（SOID/senderID 无法还原时的兜底）
  default_domain : String
}

///|
pub fn DanuniV2JsonTransformer::new() -> Self {
  { default_domain: "danuni", }
}

///|
pub impl @adapter_api.DanmakuTransformer for DanuniV2JsonTransformer with fn info(
  self,
) -> @adapter_api.AdapterInfo {
  ignore(self)
  {
    id: "dan_any.transformer.danuni-v2-json",
    version: ADAPTER_VERSION,
    platform: "danuni", carrier: "json", format_version: Some("v2"), source: None,
  }
}

///|
///|
/// 分片导出会话：状态由闭包捕获（游标 + 原始循环的局部变量），每片最多处理 budget 条记录。
pub struct DanuniV2JsonExportSession {
  step_fn : (Int) -> @adapter_api.ExportStep raise
}

///|
pub fn DanuniV2JsonExportSession::new(t : DanuniV2JsonTransformer, batch : @v3.DanmakuBundle) -> DanuniV2JsonExportSession raise {
  DanuniV2JsonExportSession::new_with_state(t, batch)
}

///|
pub fn DanuniV2JsonExportSession::new_with_config(
  t : DanuniV2JsonTransformer,
  batch : @v3.DanmakuBundle,
  config : Bytes,
) -> DanuniV2JsonExportSession raise {
  let domain = @adapter_api.decode_default_domain_export_option(
    "dan_any.transformer.danuni-v2-json",
    config,
  )
  let effective : DanuniV2JsonTransformer = match domain {
    Some(d) => { default_domain: d }
    None => t
  }
  DanuniV2JsonExportSession::new(effective, batch)
}

///|
pub impl @adapter_api.DanmakuTransformer for DanuniV2JsonTransformer with fn export_bytes_with_config(
  self,
  batch : @v3.DanmakuBundle,
  config : Bytes,
) -> Bytes raise {
  let session = DanuniV2JsonExportSession::new_with_config(self, batch, config)
  match session.step(0) {
    @adapter_api.ExportStep::Done(bytes) => bytes
    @adapter_api.ExportStep::Running(_, _) => Bytes::make(0, b'\x00')
  }
}

///|
pub fn DanuniV2JsonExportSession::new_with_state(t : DanuniV2JsonTransformer, batch : @v3.DanmakuBundle) -> DanuniV2JsonExportSession raise {

  let origin_by_record = @dan_any.select_primary_origins_by(
    batch,
    o => @json_ext.origin_format(batch.origin_metas, o) == "danuni.v2.json",
  )
  // weight：record_id → 最新 signal 值（computed_at 缺省视为最早）
  let weight_by_record : Map[String, UInt32] = Map([])
  for s in batch.weight_signals {
    match weight_by_record.get(s.target_record_id) {
      Some(_) => ()
      None => weight_by_record[s.target_record_id] = (s.value * 100.0).to_uint()
    }
  }
  let items : Array[@json.Json] = []
  let total = batch.records.length()
  let mut cursor = 0
  let finish = fn() -> Bytes raise {

  utf8(@json.Json::array(items).stringify())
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
    items.push(record_to_json(t, r, batch.origin_metas, origin_by_record, weight_by_record))
    }
    if cursor < total {
      return @adapter_api.ExportStep::Running(cursor, total)
    }
    @adapter_api.ExportStep::Done(finish())
  }
  { step_fn, }
}

///|
pub fn DanuniV2JsonExportSession::step(
  self : DanuniV2JsonExportSession,
  budget : Int,
) -> @adapter_api.ExportStep raise {
  (self.step_fn)(budget)
}

pub impl @adapter_api.DanmakuTransformer for DanuniV2JsonTransformer with fn export_bytes(
  self,
  batch : @v3.DanmakuBundle,
) -> Bytes raise {
  let session = DanuniV2JsonExportSession::new(self, batch)
  match session.step(0) {
    @adapter_api.ExportStep::Done(bytes) => bytes
    @adapter_api.ExportStep::Running(_, _) => Bytes::make(0, b'\x00')
  }}

///|
/// 单条 record → UniDMObj JSON
fn record_to_json(
  t : DanuniV2JsonTransformer,
  r : @v3.DanmakuRecord,
  origin_metas : Array[@v3.OriginMeta],
  origin_by_record : Map[String, @v3.OriginRecord],
  weight_by_record : Map[String, UInt32],
) -> @json.Json raise {
  let d = match r.data {
    Some(d) => d
    None =>
      raise @adapter_api.AdapterError::MalformedInput(
        "record 缺少 data: \{r.id}",
      )
  }
  let origin = origin_by_record.get(r.id)
  // ---- 还原扩展字段 ----
  let mut extra_json : @json.Json = @json.Json::object(Map([]))
  let stored_attr : Array[String] = []
  let mut platform_str : String? = None
  let mut sem_lossy = false
  match origin {
    Some(o) => {
      match @json_ext.origin_fidelity(origin_metas, o) {
        Some(f) => sem_lossy = semantic_lossy(f)
        None => ()
      }
      for ext in o.extensions {
        match ext.payload_type {
          "danuni.v2.extra" =>
            match @json.parse(bytes_to_string(ext.data)) {
              parsed => extra_json = parsed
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
  let d_data = d
  // ---- 模式与外观 ----
  let placement = match d_data.appearance {
    Some(a) => a.placement
    None => @v3.PLACEMENT_UNSPECIFIED
  }
  let is_native = match d_data.content {
    Some(c) =>
      match c.body {
        @v3.DanmakuContent_Body::Native(_) => true
        _ => false
      }
    None => false
  }
  let mode = @common.placement_to_mode(placement, is_native)
  let (size_px, color_argb) = match d_data.appearance {
    Some(a) =>
      match a.font {
        Some(f) => (f.size_px, f.color_argb)
        None => (None, None)
      }
    None => (None, None)
  }
  // ---- tags → pool/attr ----
  let tags = match d_data.classification {
    Some(c) => c.tags
    None => []
  }
  let (pool, attr) = @common.pool_attr_from_tags(tags, sem_lossy)
  // 合并扩展中的原始 attr（保序去重；Protect/FromLive/Compatible 可能重复）
  for a in stored_attr {
    if !attr.contains(a) {
      attr.push(a)
    }
  }
  // ---- 内容 ----
  let content = match d_data.content {
    Some(c) =>
      match c.body {
        @v3.DanmakuContent_Body::Text(text) => text
        @v3.DanmakuContent_Body::Native(data) => bytes_to_string(data)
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
        @v3.DanmakuContent_Body::NotSet => ""
      }
    None => ""
  }
  // ---- 身份 ----
  let (soid_id, soid_domain) = match origin {
    Some(o) =>
      match o.source_danmaku {
        Some(id) => (id.id, id.domain)
        None => ("anonymous", t.default_domain)
      }
    None => ("anonymous", t.default_domain)
  }
  let sender = match d_data.author {
    Some(a) =>
      match a.id {
        Some(id) => "\{id.id}@\{id.domain}"
        None => "anonymous@\{t.default_domain}"
      }
    None => "anonymous@\{t.default_domain}"
  }
  let progress_ms = match d_data.time {
    Some(t) => t.position_ms
    None => 0U
  }
  let ctime_json = match d_data.send_time {
    Some(ts) => @json.Json::string(ts_to_iso_utc(ts))
    None => @json.Json::null()
  }
  let weight = match weight_by_record.get(r.id) {
    Some(w) => w
    None => 0U
  }
  // ---- 组装（字段序与 v2 全量输出一致）----
  let obj : Map[String, @json.Json] = Map([])
  obj["SOID"] = @json.Json::string("\{soid_id}@\{soid_domain}")
  obj["progress"] = @json.Json::number(progress_ms.to_double())
  obj["mode"] = @json.Json::number(mode.to_double())
  obj["fontsize"] = @json.Json::number(
    match size_px {
      Some(v) => v.to_double()
      None => DEF_FONTSIZE.to_double()
    },
  )
  obj["color"] = @json.Json::number(
    match color_argb {
      Some(v) => v.to_double()
      None => DEF_COLOR.to_double()
    },
  )
  obj["senderID"] = @json.Json::string(sender)
  obj["content"] = @json.Json::string(content)
  obj["ctime"] = ctime_json
  obj["weight"] = @json.Json::number(weight.to_double())
  obj["pool"] = @json.Json::number(pool.to_double())
  obj["attr"] = @json.Json::array(attr.map(n => @json.Json::string(n)))
  obj["platform"] = match platform_str {
    Some(p) => @json.Json::string(p)
    None => @json.Json::null()
  }
  obj["extra"] = if tags.contains(@v3.Tag::TAG_DOWNGRADED) {
    match @common.strip_advanced_extra(extra_json) {
      Some(clean) => clean
      None => @json.Json::empty_object()
    }
  } else {
    extra_json
  }
  obj["DMID"] = @json.Json::string(r.id)
  @json.Json::object(obj)
}

///|
/// 语义损失判定（与 core/provenance.semantic_lossy 同义；导出侧独立实现避免包依赖）
fn semantic_lossy(f : @v3.FidelitySummary) -> Bool {
  f.semantic_fidelity == @v3.FIDELITY_PARTIAL ||
  f.semantic_fidelity == @v3.FIDELITY_UNKNOWN
}

///|
/// Timestamp → ISO8601 UTC（"YYYY-MM-DDTHH:MM:SS.mmmZ"，与 JS Date.toISOString 对齐）。
/// 用 moonbitlang/x/time 的日历格式化，不再手写 Hinnant 历法换算与补零。
/// x/time 在毫秒为 0 时省略小数部分（输出 "...T12:00:00Z"），而 JS toISOString 恒带
/// ".mmm"，故此处补零到 3 位，保持与 v2 逐字符一致。
fn ts_to_iso_utc(ts : @protobuf.Timestamp) -> String raise {
  let zoned = @time.unix(ts.seconds, nanosecond=ts.nanos, zone=@time.utc_zone)
  let s = zoned.to_string()
  // 形态：YYYY-MM-DDTHH:MM:SS[.fff]Z
  if s.length() > 0 && s.get_char(s.length() - 1) == Some('Z') {
    let body = s[:s.length() - 1].to_owned()
    let dot = body.find(".")
    match dot {
      Some(_) => s
      None => {
        // 无小数部分：补 ".000"
        body + ".000Z"
      }
    }
  } else {
    s
  }
}
