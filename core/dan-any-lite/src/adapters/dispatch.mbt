// Unified Lite import dispatcher covering all 38 adapters.

pub fn canonical_adapter_id(id : String) -> String {
  if id.has_prefix("dan_any.adapter.") {
    id
  } else {
    "dan_any.adapter.\{id}"
  }
}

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

/// Import from raw UTF-8/binary bytes for any of the 38 adapters.
/// On JS target, JSON adapters automatically use V8 native JSON.parse via host FFI.
pub fn import_lite_bytes(
  bytes : Bytes,
  adapter_id : String,
) -> Result[Array[@model.LiteRecord], String] {
  let cid = canonical_adapter_id(adapter_id)
  if is_json_adapter(cid) {
    if @scan.is_js_host() {
      match parse_json_bytes_via_js_host(cid, bytes) {
        Some(recs) => return Ok(recs)
        None => return Ok([])
      }
    } else {
      match parse_json_bytes_native(cid, bytes) {
        Some(recs) => return Ok(recs)
        None => return Ok([])
      }
    }
  }
  match cid {
    "dan_any.adapter.bili-pb" | "dan_any.adapter.bili-pb-bstar" => Ok(parse_bili_pb_bytes(bytes))
    "dan_any.adapter.bili-pb-command" => Ok(parse_bili_pb_command_bytes(bytes))
    "dan_any.adapter.iqiyi-pb" => Ok(parse_iqiyi_pb_bytes(bytes))
    "dan_any.adapter.tencent-pb" => Ok(parse_tencent_pb_bytes(bytes))
    "dan_any.adapter.xigua-pb" => Ok(parse_xigua_pb_bytes(bytes))
    "dan_any.adapter.danuni-v2-pb" => Ok(parse_danuni_v2_pb_bytes(bytes))
    "dan_any.adapter.danuni-v3-bundle" => Ok(parse_danuni_v3_bundle_bytes(bytes))
    "dan_any.adapter.bili-xml" => Ok(parse_bili_xml_bytes(bytes))
    "dan_any.adapter.iqiyi-xml" => Ok(parse_iqiyi_xml_bytes(bytes))
    "dan_any.adapter.tucao-xml" => Ok(parse_tucao_xml_bytes(bytes))
    "dan_any.adapter.generic-ass" => Ok(parse_generic_ass_bytes(bytes))
    "dan_any.adapter.generic-delimited" => Ok(parse_generic_delimited_bytes(bytes))
    "dan_any.adapter.animeko-sqlite" => Ok(parse_animeko_sqlite_bytes(bytes))
    _ => Err("unsupported lite adapter: \{adapter_id}")
  }
}

/// Direct JS object import (JS target only; skips JSON.stringify -> re-parse).
pub fn import_lite_object(
  root : @scan.JsVal,
  adapter_id : String,
) -> Result[Array[@model.LiteRecord], String] {
  let cid = canonical_adapter_id(adapter_id)
  match parse_json_object_js(cid, root) {
    Some(recs) => Ok(recs)
    None => Err("importLiteObject requires a JSON adapter on JS target: \{adapter_id}")
  }
}
