// Unified Lite import dispatcher covering all 38 adapters.

///|
pub fn canonical_adapter_id(id : String) -> String {
  if id.has_prefix("dan_any.adapter.") {
    id
  } else {
    "dan_any.adapter.\{id}"
  }
}

///|
pub fn is_json_adapter(adapter_id : String) -> Bool {
  match canonical_adapter_id(adapter_id) {
    "dan_any.adapter.tencent-json"
    | "dan_any.adapter.youku-json"
    | "dan_any.adapter.mgtv-json"
    | "dan_any.adapter.ddplay-json"
    | "dan_any.adapter.hanjutv-json"
    | "dan_any.adapter.hongguo-json"
    | "dan_any.adapter.migu-json"
    | "dan_any.adapter.sohu-json"
    | "dan_any.adapter.renren-json"
    | "dan_any.adapter.leshi-json"
    | "dan_any.adapter.maiduidui-json"
    | "dan_any.adapter.aiyifan-json"
    | "dan_any.adapter.xigua-json"
    | "dan_any.adapter.baha-json"
    | "dan_any.adapter.dplayer-json"
    | "dan_any.adapter.artplayer-json"
    | "dan_any.adapter.animeko-json"
    | "dan_any.adapter.vod-json"
    | "dan_any.adapter.5dm-json"
    | "dan_any.adapter.lanerc-json"
    | "dan_any.adapter.jiongciyuan-json"
    | "dan_any.adapter.dongmanguo-json"
    | "dan_any.adapter.bili-json-up"
    | "dan_any.adapter.danuni-v2-json" => true
    _ => false
  }
}

///|
const LOSSY_REIMPORT_REJECTED : String = "lossy reimport rejected: corrupted dan-any export marker"

///|
const MARKER_TEXT_PREFIX : String = "DANANY|"

///|
fn is_marker_record(text : String) -> Bool {
  text.contains(MARKER_TEXT_PREFIX) &&
  !(@wm.decode_export_marker(text) is NotMarker)
}

///|
pub fn guard_lossy_reimport(
  records : Array[@model.LiteRecord],
  allow_corrupted : Bool,
) -> Result[Array[@model.LiteRecord], String] {
  let mut has_marker = false
  for r in records {
    if is_marker_record(r.text) {
      if !allow_corrupted && @wm.decode_export_marker(r.text) is Corrupted(_) {
        return Err(LOSSY_REIMPORT_REJECTED)
      }
      has_marker = true
    }
  }
  if !has_marker {
    return Ok(records)
  }
  let kept : Array[@model.LiteRecord] = []
  for r in records {
    if !is_marker_record(r.text) {
      kept.push({ ..r, flags: r.flags | @model.FLAG_LOSSY_REIMPORT, })
    }
  }
  Ok(kept)
}

///|
/// Import from raw UTF-8/binary bytes for any of the 38 adapters.
/// On JS target, JSON adapters automatically use V8 native JSON.parse via host FFI.
pub fn import_lite_bytes(
  bytes : Bytes,
  adapter_id : String,
  allow_lossy_reimport~ : Bool = false,
) -> Result[Array[@model.LiteRecord], String] {
  let cid = canonical_adapter_id(adapter_id)
  let parsed : Result[Array[@model.LiteRecord], String] = if is_json_adapter(
      cid,
    ) {
    let recs = if @scan.is_js_host() {
      parse_json_bytes_via_js_host(cid, bytes)
    } else {
      parse_json_bytes_native(cid, bytes)
    }
    Ok(recs.unwrap_or([]))
  } else {
    match cid {
      "dan_any.adapter.bili-pb" | "dan_any.adapter.bili-pb-bstar" =>
        Ok(parse_bili_pb_bytes(bytes))
      "dan_any.adapter.bili-pb-command" =>
        Ok(parse_bili_pb_command_bytes(bytes))
      "dan_any.adapter.iqiyi-pb" => Ok(parse_iqiyi_pb_bytes(bytes))
      "dan_any.adapter.tencent-pb" => Ok(parse_tencent_pb_bytes(bytes))
      "dan_any.adapter.xigua-pb" => Ok(parse_xigua_pb_bytes(bytes))
      "dan_any.adapter.danuni-v2-pb" => Ok(parse_danuni_v2_pb_bytes(bytes))
      "dan_any.adapter.danuni-v3-bundle" =>
        Ok(parse_danuni_v3_bundle_bytes(bytes))
      "dan_any.adapter.bili-xml" => Ok(parse_bili_xml_bytes(bytes))
      "dan_any.adapter.iqiyi-xml" => Ok(parse_iqiyi_xml_bytes(bytes))
      "dan_any.adapter.tucao-xml" => Ok(parse_tucao_xml_bytes(bytes))
      "dan_any.adapter.generic-ass" => Ok(parse_generic_ass_bytes(bytes))
      "dan_any.adapter.generic-delimited" =>
        Ok(parse_generic_delimited_bytes(bytes))
      "dan_any.adapter.animeko-sqlite" => Ok(parse_animeko_sqlite_bytes(bytes))
      _ => Err("unsupported lite adapter: \{adapter_id}")
    }
  }
  match parsed {
    Err(e) => Err(e)
    Ok(records) => guard_lossy_reimport(records, allow_lossy_reimport)
  }
}

///|
/// Single-adapter JSON bytes helper on JS target (parses via host JSON.parse without linking other adapters).
pub fn import_single_json_bytes_js(
  bytes : Bytes,
  parser : (@scan.JsVal) -> Array[@model.LiteRecord],
  allow_lossy_reimport~ : Bool = false,
) -> Result[Array[@model.LiteRecord], String] {
  let clean = strip_jsonp_wrapper(bytes)
  let root = @scan.js_parse_json_utf8(clean)
  if @scan.js_is_nullish(root) {
    return Ok([])
  }
  guard_lossy_reimport(parser(root), allow_lossy_reimport)
}

///|
/// Single-adapter JSON object helper on JS target.
pub fn import_single_json_object_js(
  root : @scan.JsVal,
  parser : (@scan.JsVal) -> Array[@model.LiteRecord],
  allow_lossy_reimport~ : Bool = false,
) -> Result[Array[@model.LiteRecord], String] {
  if @scan.js_is_nullish(root) {
    return Ok([])
  }
  guard_lossy_reimport(parser(root), allow_lossy_reimport)
}

///|
/// Direct JS object import (JS target only; skips JSON.stringify -> re-parse).
pub fn import_lite_object(
  root : @scan.JsVal,
  adapter_id : String,
  allow_lossy_reimport~ : Bool = false,
) -> Result[Array[@model.LiteRecord], String] {
  let cid = canonical_adapter_id(adapter_id)
  match parse_json_object_js(cid, root) {
    Some(recs) => guard_lossy_reimport(recs, allow_lossy_reimport)
    None =>
      Err(
        "importLiteObject requires a JSON adapter on JS target: \{adapter_id}",
      )
  }
}
