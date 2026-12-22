///|
/// 有损重导入来源标注扩展的 payload_type（挂在 OriginMeta.extensions 上）
pub const LOSSY_REIMPORT_EXT_TYPE : String = "dan_any.lossy_reimport"

///|
/// 有损导出标记弹幕的记录 id
pub const LOSSY_MARKER_RECORD_ID : String = "dan_any:marker:lossy_export"

///|
const MARKER_MODE_PURE : String = "pure"

///|
const MARKER_MODE_LOSSY : String = "lossy"

///|
const LOSSLESS_PLATFORM : String = "danuni"

///|
const DAN_ANY_NAMESPACE : String = "dan_any"

///|
const BARE_LOSSY_SUMMARY : String = "bare_lossy"

///|
const REIMPORT_MARKED_REASON : String = "lossy_reimport_marked"

///|
const REIMPORT_ALLOWED_REASON : String = "lossy_reimport_allowed"

///|
let id_prefixes : Array[String] = [
  "dan_any.transformer.",
  "dan_any.adapter.",
]

///|
/// 在显式准许范围内运行导入：裸 dan_any="lossy" 标记按原生行放行并计数。
pub fn[T] run_with_lossy_reimport_scope(
  allow : Bool,
  f : () -> T raise,
) -> (T, Int) raise {
  let previous_allow = allow_lossy_reimport_scope.val
  let previous_hits = bare_lossy_hits.val
  allow_lossy_reimport_scope.val = allow
  bare_lossy_hits.val = 0
  let outcome : Result[T, Error] = try {
    Ok(f())
  } catch {
    e => Err(e)
  }
  let hits = bare_lossy_hits.val
  allow_lossy_reimport_scope.val = previous_allow
  bare_lossy_hits.val = previous_hits
  match outcome {
    Ok(result) => (result, hits)
    Err(e) => raise e
  }
}

///|
/// PB 适配器的 dan_any_lossy 位是否应拒绝重导入。
pub fn check_pb_lossy_flag(flag : Bool?) -> Bool {
  match flag {
    Some(true) =>
      if allow_lossy_reimport_scope.val {
        bare_lossy_hits.val += 1
        false
      } else {
        true
      }
    _ => false
  }
}

///|
/// 平台的标准格式本身无损（danuni）。
pub fn is_lossless_standard_format(platform : String) -> Bool {
  platform == LOSSLESS_PLATFORM
}

///|
fn record_text(record : @v3.DanmakuRecord) -> String? {
  match record.data {
    Some(d) =>
      match d.content {
        Some(c) =>
          match c.body {
            @v3.DanmakuContent_Body::Text(t) => Some(t)
            _ => None
          }
        None => None
      }
    None => None
  }
}

///|
fn decode_record_marker(record : @v3.DanmakuRecord) -> @wm.ExportMarkerDecode {
  match record_text(record) {
    Some(text) => @wm.decode_export_marker(text)
    None => @wm.ExportMarkerDecode::NotMarker
  }
}

///|
fn record_has_marker(record : @v3.DanmakuRecord) -> Bool {
  !(decode_record_marker(record) is @wm.ExportMarkerDecode::NotMarker)
}

///|
fn has_lossy_reimport_ext(extensions : Array[@v3.ExtensionPayload]) -> Bool {
  extensions
  .iter()
  .any(e => e.payload_type == LOSSY_REIMPORT_EXT_TYPE)
}

///|
/// 记录是否存在与目标格式一致、非内嵌还原且非升级有损的原生来源。
fn record_has_native_origin(
  bundle : @v3.DanmakuBundle,
  record_id : String,
  origins_by_id : Map[String, @v3.OriginRecord],
  target_platform : String,
  target_format : String,
) -> Bool {
  for link in bundle.origin_links {
    if link.record_id != record_id {
      continue
    }
    for att in link.origins {
      match origins_by_id.get(att.origin_id) {
        Some(o) =>
          if classify_origin(
            bundle.origin_metas,
            o,
            target_platform,
            target_format,
          ) is OriginKind::Native &&
            !is_upgrade_lossy(o, metas=bundle.origin_metas) {
            return true
          }
        None => ()
      }
    }
  }
  false
}

///|
/// 按目标格式导出时是否会发生有损转换。
pub fn bundle_has_lossy_conversion(
  bundle : @v3.DanmakuBundle,
  target_platform : String,
  target_format : String,
) -> Bool {
  if bundle.records.length() == 0 || is_lossless_standard_format(target_platform) {
    return false
  }
  let has_field_losses = match bundle.preservation {
    Some(p) => p.field_losses.length() > 0
    None => false
  }
  if has_field_losses {
    return true
  }
  for meta in bundle.origin_metas {
    if has_lossy_reimport_ext(meta.extensions) {
      return true
    }
  }
  let origins_by_id = index_origins_by_id(bundle.origins)
  for record in bundle.records {
    if !record_has_native_origin(
      bundle,
      record.id,
      origins_by_id,
      target_platform,
      target_format,
    ) {
      return true
    }
  }
  false
}

///|
fn transformer_slug(transformer_id : String) -> String {
  for prefix in id_prefixes {
    if transformer_id.has_prefix(prefix) {
      return transformer_id[prefix.length():].to_owned()
    }
  }
  transformer_id
}

///|
fn upstream_platforms(bundle : @v3.DanmakuBundle) -> Array[String] {
  let platforms : Array[String] = []
  for meta in bundle.origin_metas {
    if meta.platform != DAN_ANY_NAMESPACE && !platforms.contains(meta.platform) {
      platforms.push(meta.platform)
    }
  }
  platforms.sort()
  platforms
}

///|
/// 构造携带导出标记的弹幕记录。
pub fn build_lossy_marker_record(
  bundle : @v3.DanmakuBundle,
  transformer_id : String,
  mode : String,
) -> @v3.DanmakuRecord {
  let marker = @wm.encode_export_marker(
    CLIENT_VERSION,
    mode,
    transformer_slug(transformer_id),
    upstream_platforms(bundle),
  )
  let data : @v3.Danmaku = {
    time: Some({ position_ms: 0U, duration_ms: None }),
    author: None,
    classification: None,
    appearance: Some({
      placement: @v3.PLACEMENT_SCROLL_RTL,
      font: Some({
        size_px: Some(1U),
        color_argb: Some(0x00FFFFFFU),
        opacity: Some(0U),
        bold: None,
        gradient: None,
      }),
    }),
    content: Some({ body: @v3.DanmakuContent_Body::Text(marker) }),
    send_time: None,
  }
  {
    id: LOSSY_MARKER_RECORD_ID,
    data: Some(data),
    content_digest: Some(@digest.semantic_digest(data)),
  }
}

///|
/// 按导出配置决定是否为有损转换产物追加 DANANY 导出标记记录。
pub fn attach_lossy_marker_if_needed(
  bundle : @v3.DanmakuBundle,
  info : @adapter_api.AdapterInfo,
  config : Bytes,
) -> @v3.DanmakuBundle {
  let (embed_opt, marker_opt) = @adapter_api.decode_lossy_marker_option(config)
  if is_lossless_standard_format(info.platform) ||
    bundle.records.length() == 0 ||
    bundle.records.iter().any(record_has_marker) {
    return bundle
  }
  let mode : String? = match marker_opt {
    Some(false) => None
    Some(true) =>
      Some(
        if embed_opt is Some(@adapter_api.ExportEmbedPolicy::Pure) {
          MARKER_MODE_PURE
        } else {
          MARKER_MODE_LOSSY
        },
      )
    None =>
      if embed_opt is Some(@adapter_api.ExportEmbedPolicy::Pure) &&
        bundle_has_lossy_conversion(
          bundle,
          info.platform,
          info.format_string(),
        ) {
        Some(MARKER_MODE_PURE)
      } else {
        None
      }
  }
  match mode {
    None => bundle
    Some(mode) => {
      let records = bundle.records.copy()
      records.push(build_lossy_marker_record(bundle, info.id, mode))
      { ..bundle, records }
    }
  }
}

///|
fn partial_fidelity(fidelity : @v3.FidelitySummary) -> @v3.FidelitySummary {
  let byte_fidelity = if fidelity.byte_fidelity is @v3.Fidelity::FIDELITY_UNSPECIFIED {
    @v3.FIDELITY_EXACT_BYTE
  } else {
    fidelity.byte_fidelity
  }
  { ..fidelity, byte_fidelity, semantic_fidelity: @v3.FIDELITY_PARTIAL }
}

///|
fn lossy_reimport_ext(summary : String) -> @v3.ExtensionPayload {
  { payload_type: LOSSY_REIMPORT_EXT_TYPE, data: @utf8.encode(summary) }
}

///|
fn annotate_metas(
  metas : Array[@v3.OriginMeta],
  summaries : Array[String],
) -> Array[@v3.OriginMeta] {
  let out : Array[@v3.OriginMeta] = []
  for meta in metas {
    let default_fidelity = Some(
      partial_fidelity(
        match meta.default_fidelity {
          Some(f) => f
          None => {
            byte_fidelity: @v3.FIDELITY_EXACT_BYTE,
            semantic_fidelity: @v3.FIDELITY_EXACT_SEMANTIC,
            note: None,
          }
        },
      ),
    )
    let extensions = meta.extensions.copy()
    for summary in summaries {
      let ext = lossy_reimport_ext(summary)
      if !extensions.contains(ext) {
        extensions.push(ext)
      }
    }
    out.push({ ..meta, default_fidelity, extensions })
  }
  out
}

///|
/// 有损重导入守卫：校验 DANANY 导出标记、剥离标记记录并如实标注来源保真度。
pub fn guard_lossy_reimport(
  bundle : @v3.DanmakuBundle,
  allow_lossy_reimport : Bool,
  bare_lossy_hits~ : Int = 0,
) -> @v3.DanmakuBundle raise @adapter_api.AdapterError {
  let valid_markers : Array[@wm.ExportMarkerInfo] = []
  let corrupted_markers : Array[String] = []
  let marker_ids : Array[String] = []
  for record in bundle.records {
    match decode_record_marker(record) {
      @wm.ExportMarkerDecode::Valid(info) => {
        valid_markers.push(info)
        marker_ids.push(record.id)
      }
      @wm.ExportMarkerDecode::Corrupted(raw) => {
        corrupted_markers.push(raw)
        marker_ids.push(record.id)
      }
      @wm.ExportMarkerDecode::NotMarker => ()
    }
  }
  if corrupted_markers.length() > 0 && !allow_lossy_reimport {
    raise @adapter_api.AdapterError::LossyReimportRejected(
      "corrupted dan-any lossy export marker detected; pass allow_lossy_reimport=true to import explicitly",
    )
  }
  if valid_markers.length() == 0 &&
    corrupted_markers.length() == 0 &&
    bare_lossy_hits == 0 {
    return bundle
  }
  let records = bundle.records.filter(r => !marker_ids.contains(r.id))
  let origin_links = bundle.origin_links.filter(l => !marker_ids.contains(l.record_id))
  let weight_signals = bundle.weight_signals.filter(s =>
    !marker_ids.contains(s.target_record_id),
  )
  let stripped_origin_ids : Array[String] = []
  for link in bundle.origin_links {
    if marker_ids.contains(link.record_id) {
      for att in link.origins {
        if !stripped_origin_ids.contains(att.origin_id) {
          stripped_origin_ids.push(att.origin_id)
        }
      }
    }
  }
  let origins = bundle.origins.filter(o =>
    !stripped_origin_ids.contains(o.id) ||
    origin_links.iter().any(l => l.origins.iter().any(att => att.origin_id == o.id)),
  )
  let origins = origins.map(o =>
    match o.fidelity {
      Some(f) => { ..o, fidelity: Some(partial_fidelity(f)) }
      None => o
    },
  )
  let summaries : Array[String] = valid_markers.map(m => m.raw)
  if summaries.length() == 0 {
    summaries.push(BARE_LOSSY_SUMMARY)
  }
  let origin_metas = annotate_metas(bundle.origin_metas, summaries)
  let reason = if valid_markers.length() > 0 {
    REIMPORT_MARKED_REASON
  } else {
    REIMPORT_ALLOWED_REASON
  }
  let field_losses = match bundle.preservation {
    Some(p) => p.field_losses.copy()
    None => []
  }
  let loss : @v3.FieldLoss = { field_path: "bundle", reason }
  if !field_losses.contains(loss) {
    field_losses.push(loss)
  }
  let note = "dan-any 有损重导入：已剥离导出标记记录，来源语义保真度降为 PARTIAL（\{reason}）"
  let previous_note = match bundle.preservation {
    Some(p) => p.note
    None => None
  }
  let note = match previous_note {
    Some(n) => if n.contains(note) { n } else { "\{n}；\{note}" }
    None => note
  }
  let preservation : @v3.PreservationReport? = Some({
    field_losses,
    note: Some(note),
  })
  {
    ..bundle,
    records,
    origins,
    origin_links,
    weight_signals,
    origin_metas,
    preservation,
  }
}
