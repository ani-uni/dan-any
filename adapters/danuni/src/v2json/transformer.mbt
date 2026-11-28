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
  {
    id: "dan_any.transformer.danuni-v2-json",
    version: ADAPTER_VERSION,
    format: "danuni.v2.json",
  }
}

///|
pub impl @adapter_api.DanmakuTransformer for DanuniV2JsonTransformer with fn export_bytes(
  self,
  batch : @v3.ImportBatch,
) -> Bytes raise {
  // record_id → origin
  let origin_by_record : Map[String, @v3.OriginRecord] = Map::new()
  for link in batch.origin_links {
    for att in link.origins {
      for o in batch.origins {
        if o.id == att.origin_id {
          origin_by_record[link.record_id] = o
        }
      }
    }
  }
  // weight：record_id → 最新 signal 值（computed_at 缺省视为最早）
  let weight_by_record : Map[String, UInt32] = Map::new()
  for s in batch.weight_signals {
    match weight_by_record.get(s.target_record_id) {
      Some(_) => ()
      None => weight_by_record[s.target_record_id] = s.value
    }
  }
  let items : Array[@json.Json] = []
  for r in batch.records {
    items.push(record_to_json(self, r, origin_by_record, weight_by_record))
  }
  utf8(@json.Json::array(items).stringify())
}

///|
/// 单条 record → UniDMObj JSON
fn record_to_json(
  t : DanuniV2JsonTransformer,
  r : @v3.DanmakuRecord,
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
  let mut extra_json : @json.Json = @json.Json::object(Map::new())
  let stored_attr : Array[String] = []
  let mut platform_str : String? = None
  let mut sem_lossy = false
  match origin {
    Some(o) => {
      match o.fidelity {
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
        @v3.DanmakuContent_Body::RichText(_) =>
          // RichText 无 v2 等价物：损失报告由调用方（CapabilityReport）处理，此处尽量降级
          ""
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
  let obj : Map[String, @json.Json] = Map::new()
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
  obj["extra"] = extra_json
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
/// Timestamp → ISO8601 UTC（"YYYY-MM-DDTHH:MM:SS.mmmZ"，与 JS Date.toISOString 对齐）
fn ts_to_iso_utc(ts : @protobuf.Timestamp) -> String raise {
  let total_seconds = ts.seconds
  let days = total_seconds / 86400
  let secs_of_day = total_seconds - days * 86400
  let (y, m, d) = civil_from_days(days)
  let hh = secs_of_day / 3600
  let mm = secs_of_day % 3600 / 60
  let ss = secs_of_day % 60
  let ms = ts.nanos / 1000000
  "\{pad4(y)}-\{pad2(m.to_int64())}-\{pad2(d.to_int64())}T\{pad2(hh)}:\{pad2(mm)}:\{pad2(ss)}.\{pad3(ms)}Z"
}

///|
/// Hinnant civil_from_days：1970-01-01 起天数 → (y, m, d)
fn civil_from_days(z : Int64) -> (Int32, Int32, Int32) {
  let z2 = z + 719468L
  let era = (if z2 >= 0 { z2 } else { z2 - 146096L }) / 146097L
  let doe = z2 - era * 146097L // [0, 146096]
  let yoe = (doe - doe / 1460L + doe / 36524L - doe / 146096L) / 365L // [0, 399]
  let y = yoe + era * 400L
  let doy = doe - (365L * yoe + yoe / 4L - yoe / 100L) // [0, 365]
  let mp = (5L * doy + 2L) / 153L // [0, 11]
  let d = doy - (153L * mp + 2L) / 5L + 1L // [1, 31]
  let m = if mp < 10L { mp + 3L } else { mp - 9L } // [1, 12]
  let yy = (if m <= 2L { y + 1L } else { y }).to_int()
  (yy, m.to_int(), d.to_int())
}

///|
fn pad2(v : Int64) -> String {
  if v >= 0 && v < 10 {
    "0\{v}"
  } else {
    "\{v}"
  }
}

///|
fn pad3(v : Int32) -> String {
  if v >= 0 && v < 10 {
    "00\{v}"
  } else if v >= 10 && v < 100 {
    "0\{v}"
  } else {
    "\{v}"
  }
}

///|
fn pad4(v : Int32) -> String {
  let s = "\{v}"
  if v >= 0 && v < 10 {
    "000\{s}"
  } else if v >= 10 && v < 100 {
    "00\{s}"
  } else if v >= 100 && v < 1000 {
    "0\{s}"
  } else {
    s
  }
}
