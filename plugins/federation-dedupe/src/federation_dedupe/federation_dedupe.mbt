// 联邦去重插件：自身实例来源原样保留，外部实例来源按内容摘要判重。
// 摘要形态不合法（非 sha256/32 字节）的外部记录也原样保留。

const ALGO_ID : String = "dan_any.plugin.federation-dedupe"

const ALGO_VERSION : String = "1"

const FEDERATION_PLUGIN_ID : String = "dan_any.plugin.federation-dedupe"

///| 长度前缀拼接，避免分隔符歧义。
fn key_part(s : String) -> String {
  "\{s.length()}:\{s}"
}

///| 合法 digest（sha256 + 32 字节）→ hex 字符串；否则 None。
fn digest_hex(r : @v3.DanmakuRecord) -> String? {
  match r.content_digest {
    Some(d) =>
      if d.algorithm == "sha256" && d.value.length() == 32 {
        Some(@crypto.bytes_to_hex_string(d.value))
      } else {
        None
      }
    None => None
  }
}

///| 关联按 record_id 归组。
fn links_by_record(links : Array[@v3.OriginLink]) -> Map[String, Array[@v3.OriginAttachment]] {
  let out : Map[String, Array[@v3.OriginAttachment]] = Map([])
  for l in links {
    match out.get(l.record_id) {
      Some(arr) =>
        for a in l.origins { arr.push(a) }
      None => out[l.record_id] = l.origins.copy()
    }
  }
  out
}

///| origin_id → OriginRecord
fn origins_by_id(origins : Array[@v3.OriginRecord]) -> Map[String, @v3.OriginRecord] {
  let out : Map[String, @v3.OriginRecord] = Map([])
  for o in origins { out[o.id] = o }
  out
}

///| 从扩展载荷读取实例 ID。instance_ext_type 为空时走 @json_ext 的缺省标准类型。
fn instance_id_of(
  metas : Array[@v3.OriginMeta],
  o : @v3.OriginRecord,
  ext_type : String,
) -> String? {
  if ext_type.is_empty() {
    return @json_ext.read_origin_instance_id(metas, o)
  }
  match @json_ext.find_origin_ext(metas, o, ext_type) {
    Some(e) => {
      let mut out : String? = None
      let r : Result[Unit, Error] = try {
        let s = @utf8.decode(e.data.clamped_view())
        if !s.is_empty() { out = Some(s) }
        Ok(())
      } catch {
        _ => Ok(())
      }
      ignore(r)
      out
    }
    None => None
  }
}

///| 记录的首个来源实例 ID：只读标准/指定扩展（dan_any.instance_id）。
///| source_danmaku.domain 是平台命名空间而非实例 ID，不再作为回退。
fn source_instance_id(
  record_id : String,
  links : Map[String, Array[@v3.OriginAttachment]],
  by_id : Map[String, @v3.OriginRecord],
  metas : Array[@v3.OriginMeta],
  ext_type : String,
) -> String? {
  match links.get(record_id) {
    Some(arr) =>
      for a in arr {
        match by_id.get(a.origin_id) {
          Some(o) =>
            match instance_id_of(metas, o, ext_type) {
              Some(id) => return Some(id)
              None => ()
            }
          None => ()
        }
      }
    None => ()
  }
  None
}

///| 把 dup_id 的来源关联并入 keep_id；同 origin_id 只保留一条。
fn merge_links(
  keep_id : String,
  dup_id : String,
  links : Map[String, Array[@v3.OriginAttachment]],
) -> Unit {
  match (links.get(keep_id), links.get(dup_id)) {
    (Some(dst), Some(src)) =>
      for a in src {
        let mut exists = false
        for x in dst {
          if x.origin_id == a.origin_id { exists = true }
        }
        if !exists { dst.push(a) }
      }
    _ => ()
  }
}

///| 联邦去重主逻辑。
fn dedupe(
  batch : @v3.DanmakuBundle,
  config : @v3.FederationDedupeConfig,
) -> (@v3.DanmakuBundle, @v3.FederationDedupeReport) {
  let by_id = origins_by_id(batch.origins)
  let links = links_by_record(batch.origin_links)
  let ext_type = match config.instance_ext_type {
    Some(t) => t
    None => ""
  }
  let record_of : Map[String, @v3.DanmakuRecord] = Map([])
  for r in batch.records { record_of[r.id] = r }
  let keep : Array[String] = []
  let digest_head : Map[String, String] = Map([])
  let mut self_source_count = 0U
  let mut external_unique_count = 0U
  let mut external_duplicate_count = 0U
  let mut without_digest_count = 0U
  for r in batch.records {
    let instance_id = source_instance_id(r.id, links, by_id, batch.origin_metas, ext_type)
    let is_self = instance_id == Some(config.self_instance_id) && !config.self_instance_id.is_empty()
    let hex_opt = if is_self { None } else { digest_hex(r) }
    let key = match hex_opt {
      Some(hex) => key_part("federation") + key_part(hex)
      None => ""
    }
    let head_opt = match hex_opt {
      Some(_) => digest_head.get(key)
      None => None
    }
    match @rules.classify_record(is_self, hex_opt is Some(_), head_opt is Some(_)) {
      0 => {
        self_source_count += 1U
        keep.push(r.id)
      }
      1 => {
        without_digest_count += 1U
        keep.push(r.id)
      }
      2 => {
        external_duplicate_count += 1U
        match head_opt {
          Some(head) => merge_links(head, r.id, links)
          None => ()
        }
      }
      _ => {
        digest_head[key] = r.id
        external_unique_count += 1U
        keep.push(r.id)
      }
    }
  }
  let records : Array[@v3.DanmakuRecord] = []
  for id in keep { records.push(record_of[id]) }
  let origin_links : Array[@v3.OriginLink] = []
  let referenced : Map[String, Bool] = Map([]) // 仍被保留记录引用的 origin_id
  for id in keep {
    match links.get(id) {
      Some(arr) =>
        if arr.length() > 0 {
          origin_links.push({ record_id: id, origins: arr.copy() })
          for a in arr { referenced[a.origin_id] = true }
        }
      None => ()
    }
  }
  // 清理无引用的孤儿 origins（被删记录的来源已并入保留记录的 links）
  let origins : Array[@v3.OriginRecord] = []
  for o in batch.origins {
    if referenced.contains(o.id) { origins.push(o) }
  }
  let report : @v3.FederationDedupeReport = @v3.FederationDedupeReport::{
    input_count: batch.records.length().reinterpret_as_uint(),
    output_count: records.length().reinterpret_as_uint(),
    self_source_count,
    external_unique_count,
    external_duplicate_count,
    without_digest_count,
    algorithm_id: ALGO_ID,
    algorithm_version: ALGO_VERSION,
  }
  ({ ..batch, records, origin_links, origins }, report)
}

///| 把结果编码到字节（编码失败返回 None）。
fn[T : @lib.Write] encode_message(msg : T) -> Bytes? {
  let buf : @buffer.Buffer = Buffer()
  let r : Result[Unit, Error] = try Ok(msg.write(buf)) catch {
    e => Err(e)
  }
  match r {
    Ok(_) => Some(buf.to_bytes())
    Err(_) => None
  }
}

///| 插件能力声明。
pub fn plugin_manifest() -> @v3.PluginManifest {
  @v3.PluginManifest::PluginManifest(FEDERATION_PLUGIN_ID, "0.1.0", [
    @v3.PluginMethodSpec::PluginMethodSpec(
      "dedupe",
      "dan_any.v3.DanmakuBundle",
      "dan_any.v3.FederationDedupeConfig",
      "dan_any.v3.FederationDedupeReport",
      true,
      false,
    ),
  ])
}

///| 插件入口：PluginRequest 二进制 → PluginResponse 二进制。
pub fn run_plugin(req : @v3.PluginRequest) -> @v3.PluginResponse {
  if req.plugin_id != FEDERATION_PLUGIN_ID {
    return @v3.PluginResponse::{
      ..Default::default(),
      status: @v3.PluginStatus::PLUGIN_STATUS_UNKNOWN_PLUGIN,
      error: "unknown plugin_id: \{req.plugin_id}",
    }
  }
  if req.method_ != "dedupe" {
    return @v3.PluginResponse::{
      ..Default::default(),
      status: @v3.PluginStatus::PLUGIN_STATUS_UNKNOWN_METHOD,
      error: "unknown method: \{req.method_}",
    }
  }
  let batch = try @v3.DanmakuBundle::read(@lib.BytesReader::from_bytes(req.payload)) catch {
    _ => return @v3.PluginResponse::{
      ..Default::default(),
      status: @v3.PluginStatus::PLUGIN_STATUS_BAD_INPUT,
      error: "batch decode failed",
    }
  }
  let config = if req.config.length() == 0 {
    @v3.FederationDedupeConfig::{ self_instance_id: "", instance_ext_type: None }
  } else {
    try @v3.FederationDedupeConfig::read(@lib.BytesReader::from_bytes(req.config)) catch {
      _ => return @v3.PluginResponse::{
        ..Default::default(),
        status: @v3.PluginStatus::PLUGIN_STATUS_BAD_INPUT,
            error: "config decode failed",
      }
    }
  }
  if config.self_instance_id.is_empty() {
    return @v3.PluginResponse::{
      ..Default::default(),
      status: @v3.PluginStatus::PLUGIN_STATUS_BAD_INPUT,
      error: "self_instance_id 不可为空",
    }
  }
  let (out_batch, report) = dedupe(batch, config)
  let batch_bytes = match encode_message(out_batch) {
    Some(v) => v
    None => return @v3.PluginResponse::{
      ..Default::default(),
      status: @v3.PluginStatus::PLUGIN_STATUS_INTERNAL,
      error: "batch encode failed",
    }
  }
  let report_bytes = match encode_message(report) {
    Some(v) => v
    None => return @v3.PluginResponse::{
      ..Default::default(),
      status: @v3.PluginStatus::PLUGIN_STATUS_INTERNAL,
      error: "report encode failed",
    }
  }
  @v3.PluginResponse::{
    status: @v3.PluginStatus::PLUGIN_STATUS_OK,
    output_bundle: batch_bytes,
    report: report_bytes,
    error: "",
  }
}
