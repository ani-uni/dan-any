// Unified Lite exporter dispatcher covering all 35 exportable adapters.

///|
fn canonical_export_id(id : String) -> String {
  if id.has_prefix("dan_any.adapter.") {
    id
  } else {
    "dan_any.adapter.\{id}"
  }
}

///|
pub const LITE_CLIENT_VERSION : String = "3.6.5"

///|
const LOSSY_MARKER_RECORD_ID : String = "dan_any:marker:lossy_export"

///|
const MARKER_TEXT_PREFIX : String = "DANANY|"

///|
fn export_slug(id : String) -> String {
  let adapter_prefix = "dan_any.adapter."
  let transformer_prefix = "dan_any.transformer."
  let mut slug = id
  if slug.has_prefix(transformer_prefix) {
    slug = slug[transformer_prefix.length():].to_owned()
  }
  if slug.has_prefix(adapter_prefix) {
    slug = slug[adapter_prefix.length():].to_owned()
  }
  slug
}

///|
fn collect_source_tags(records : Array[@model.LiteRecord]) -> Array[String] {
  let tags : Array[String] = []
  for r in records {
    if r.source_tag.length() > 0 && !tags.contains(r.source_tag) {
      tags.push(r.source_tag)
    }
  }
  tags
}

///|
fn contains_export_marker(records : Array[@model.LiteRecord]) -> Bool {
  for r in records {
    if r.text.contains(MARKER_TEXT_PREFIX) &&
      !(@wm.decode_export_marker(r.text) is NotMarker) {
      return true
    }
  }
  false
}

///|
fn lossy_marker_text(
  target_adapter_id : String,
  record_count : Int32,
  has_marker : Bool,
  source_tags : Array[String],
  opts : @model.LiteExportOptions,
) -> String {
  if !opts.lossy_marker || record_count == 0 || has_marker {
    return ""
  }
  let slug = export_slug(target_adapter_id)
  if slug.has_prefix("danuni-") {
    return ""
  }
  @wm.encode_export_marker(LITE_CLIENT_VERSION, "lite", slug, source_tags)
}

///|
pub fn with_lossy_marker(
  records : Array[@model.LiteRecord],
  target_adapter_id : String,
  opts : @model.LiteExportOptions,
) -> Array[@model.LiteRecord] {
  let marker = lossy_marker_text(
    target_adapter_id,
    records.length(),
    contains_export_marker(records),
    collect_source_tags(records),
    opts,
  )
  if marker.is_empty() {
    return records
  }
  let out = Array::make(records.length() + 1, records[0])
  for i in 0..<records.length() {
    out[i] = records[i]
  }
  out[records.length()] = @model.LiteRecord::new(
    id=LOSSY_MARKER_RECORD_ID,
    position_ms=0U,
    placement=@model.PLACEMENT_SCROLL_RTL,
    color_rgb=0xFFFFFFU,
    grad_end_rgb=-1,
    like_count=-1,
    font_size=1,
    opacity=0,
    send_time=0L,
    author="",
    source_tag="",
    flags=0U,
    text=marker,
  )
  out
}

///|
pub const EMBED_MODE_UNSUPPORTED_ERR : String = "dan-any lite: embedMode 'embed' requires Full DanmakuBundle runtime"

///|
/// Single-format export helper: validates embedMode, injects Lite lossy marker, and calls only the given formatter.
pub fn export_single_lite(
  records : Array[@model.LiteRecord],
  target_adapter_id : String,
  opts : @model.LiteExportOptions,
  formatter : (Array[@model.LiteRecord], @model.LiteExportOptions) -> Bytes,
) -> Result[Bytes, String] {
  if opts.embed_mode == "embed" {
    return Err(EMBED_MODE_UNSUPPORTED_ERR)
  }
  let marked = with_lossy_marker(records, target_adapter_id, opts)
  Ok(formatter(marked, opts))
}

///|
pub fn export_lite(
  records : Array[@model.LiteRecord],
  target_adapter_id : String,
  opts : @model.LiteExportOptions,
) -> Result[Bytes, String] {
  if opts.embed_mode == "embed" {
    return Err(EMBED_MODE_UNSUPPORTED_ERR)
  }
  let records = with_lossy_marker(records, target_adapter_id, opts)
  match canonical_export_id(target_adapter_id) {
    "dan_any.adapter.bili-xml" => Ok(export_bili_xml(records, opts))
    "dan_any.adapter.iqiyi-xml" => Ok(export_iqiyi_xml(records))
    "dan_any.adapter.tucao-xml" => Ok(export_tucao_xml(records))
    "dan_any.adapter.bili-pb" | "dan_any.adapter.bili-pb-bstar" =>
      Ok(export_bili_pb(records))
    "dan_any.adapter.iqiyi-pb" => Ok(export_iqiyi_pb(records))
    "dan_any.adapter.tencent-pb" => Ok(export_tencent_pb(records))
    "dan_any.adapter.xigua-pb" => Ok(export_xigua_pb(records))
    "dan_any.adapter.danuni-v2-pb" => Ok(export_danuni_v2_pb(records))
    "dan_any.adapter.danuni-v3-bundle" => Ok(export_danuni_v3_bundle(records))
    "dan_any.adapter.generic-ass" => Ok(export_generic_ass(records, opts))
    "dan_any.adapter.generic-delimited" => Ok(export_generic_delimited(records))
    "dan_any.adapter.ddplay-json" => Ok(export_ddplay_json(records, opts))
    "dan_any.adapter.tencent-json" => Ok(export_tencent_json(records))
    "dan_any.adapter.youku-json" => Ok(export_youku_json(records))
    "dan_any.adapter.mgtv-json" => Ok(export_mgtv_json(records))
    "dan_any.adapter.hanjutv-json" => Ok(export_hanjutv_json(records))
    "dan_any.adapter.hongguo-json" => Ok(export_hongguo_json(records))
    "dan_any.adapter.migu-json" => Ok(export_migu_json(records))
    "dan_any.adapter.sohu-json" => Ok(export_sohu_json(records))
    "dan_any.adapter.renren-json" => Ok(export_renren_json(records))
    "dan_any.adapter.leshi-json" => Ok(export_leshi_json(records))
    "dan_any.adapter.maiduidui-json" => Ok(export_maiduidui_json(records))
    "dan_any.adapter.aiyifan-json" => Ok(export_aiyifan_json(records))
    "dan_any.adapter.xigua-json" => Ok(export_xigua_json(records))
    "dan_any.adapter.baha-json" => Ok(export_baha_json(records))
    "dan_any.adapter.dplayer-json" => Ok(export_dplayer_json(records))
    "dan_any.adapter.artplayer-json" => Ok(export_artplayer_json(records))
    "dan_any.adapter.animeko-json" => Ok(export_animeko_json(records))
    "dan_any.adapter.vod-json" => Ok(export_vod_json(records))
    "dan_any.adapter.5dm-json" => Ok(export_5dm_json(records))
    "dan_any.adapter.lanerc-json" => Ok(export_lanerc_json(records))
    "dan_any.adapter.jiongciyuan-json" => Ok(export_jiongciyuan_json(records))
    "dan_any.adapter.dongmanguo-json" => Ok(export_dongmanguo_json(records))
    "dan_any.adapter.danuni-v2-json" => Ok(export_danuni_v2_json(records))
    _ => Err("unsupported lite export adapter: \{target_adapter_id}")
  }
}
