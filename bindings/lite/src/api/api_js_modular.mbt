// Auto-generated per-adapter & per-exporter Lite JS exports (tree-shakeable).

fn throw_empty_arr(msg : String) -> @scan.JsVal {
  @scan.js_throw_error(msg)
  @scan.js_empty_array()
}

fn throw_empty_bytes(msg : String) -> Bytes {
  @scan.js_throw_error(msg)
  Bytes::make(0, b'\x00')
}

#export_name("js_lite_adapter_aiyifan_json")
pub fn js_lite_adapter_aiyifan_json(bytes : Bytes, allow_lossy : Bool) -> @scan.JsVal {
  match @adapters.import_single_json_bytes_js(bytes, @adapters.parse_aiyifan_json_js, allow_lossy_reimport=allow_lossy) {
    Ok(records) => @liteabi.records_to_js(records)
    Err(msg) => throw_empty_arr(msg)
  }
}

#export_name("js_lite_adapter_aiyifan_json_obj")
pub fn js_lite_adapter_aiyifan_json_obj(parsed : @scan.JsVal, allow_lossy : Bool) -> @scan.JsVal {
  match @adapters.import_single_json_object_js(parsed, @adapters.parse_aiyifan_json_js, allow_lossy_reimport=allow_lossy) {
    Ok(records) => @liteabi.records_to_js(records)
    Err(msg) => throw_empty_arr(msg)
  }
}

#export_name("js_lite_exporter_aiyifan_json")
pub fn js_lite_exporter_aiyifan_json(records_js : @scan.JsVal, opts_bytes : Bytes) -> Bytes {
  let opts = @model.parse_export_options(opts_bytes)
  match @exporters.export_single_lite(@liteabi.js_to_records(records_js), "dan_any.adapter.aiyifan-json", opts, fn(recs, _opts) { @exporters.export_aiyifan_json(recs) }) {
    Ok(out) => out
    Err(msg) => throw_empty_bytes(msg)
  }
}

#export_name("js_lite_adapter_animeko_json")
pub fn js_lite_adapter_animeko_json(bytes : Bytes, allow_lossy : Bool) -> @scan.JsVal {
  match @adapters.import_single_json_bytes_js(bytes, @adapters.parse_animeko_json_js, allow_lossy_reimport=allow_lossy) {
    Ok(records) => @liteabi.records_to_js(records)
    Err(msg) => throw_empty_arr(msg)
  }
}

#export_name("js_lite_adapter_animeko_json_obj")
pub fn js_lite_adapter_animeko_json_obj(parsed : @scan.JsVal, allow_lossy : Bool) -> @scan.JsVal {
  match @adapters.import_single_json_object_js(parsed, @adapters.parse_animeko_json_js, allow_lossy_reimport=allow_lossy) {
    Ok(records) => @liteabi.records_to_js(records)
    Err(msg) => throw_empty_arr(msg)
  }
}

#export_name("js_lite_exporter_animeko_json")
pub fn js_lite_exporter_animeko_json(records_js : @scan.JsVal, opts_bytes : Bytes) -> Bytes {
  let opts = @model.parse_export_options(opts_bytes)
  match @exporters.export_single_lite(@liteabi.js_to_records(records_js), "dan_any.adapter.animeko-json", opts, fn(recs, _opts) { @exporters.export_animeko_json(recs) }) {
    Ok(out) => out
    Err(msg) => throw_empty_bytes(msg)
  }
}

#export_name("js_lite_adapter_animeko_sqlite")
pub fn js_lite_adapter_animeko_sqlite(bytes : Bytes, allow_lossy : Bool) -> @scan.JsVal {
  match @adapters.guard_lossy_reimport(@adapters.parse_animeko_sqlite_bytes(bytes), allow_lossy) {
    Ok(records) => @liteabi.records_to_js(records)
    Err(msg) => throw_empty_arr(msg)
  }
}

#export_name("js_lite_adapter_artplayer_json")
pub fn js_lite_adapter_artplayer_json(bytes : Bytes, allow_lossy : Bool) -> @scan.JsVal {
  match @adapters.import_single_json_bytes_js(bytes, @adapters.parse_artplayer_json_js, allow_lossy_reimport=allow_lossy) {
    Ok(records) => @liteabi.records_to_js(records)
    Err(msg) => throw_empty_arr(msg)
  }
}

#export_name("js_lite_adapter_artplayer_json_obj")
pub fn js_lite_adapter_artplayer_json_obj(parsed : @scan.JsVal, allow_lossy : Bool) -> @scan.JsVal {
  match @adapters.import_single_json_object_js(parsed, @adapters.parse_artplayer_json_js, allow_lossy_reimport=allow_lossy) {
    Ok(records) => @liteabi.records_to_js(records)
    Err(msg) => throw_empty_arr(msg)
  }
}

#export_name("js_lite_exporter_artplayer_json")
pub fn js_lite_exporter_artplayer_json(records_js : @scan.JsVal, opts_bytes : Bytes) -> Bytes {
  let opts = @model.parse_export_options(opts_bytes)
  match @exporters.export_single_lite(@liteabi.js_to_records(records_js), "dan_any.adapter.artplayer-json", opts, fn(recs, _opts) { @exporters.export_artplayer_json(recs) }) {
    Ok(out) => out
    Err(msg) => throw_empty_bytes(msg)
  }
}

#export_name("js_lite_adapter_baha_json")
pub fn js_lite_adapter_baha_json(bytes : Bytes, allow_lossy : Bool) -> @scan.JsVal {
  match @adapters.import_single_json_bytes_js(bytes, @adapters.parse_baha_json_js, allow_lossy_reimport=allow_lossy) {
    Ok(records) => @liteabi.records_to_js(records)
    Err(msg) => throw_empty_arr(msg)
  }
}

#export_name("js_lite_adapter_baha_json_obj")
pub fn js_lite_adapter_baha_json_obj(parsed : @scan.JsVal, allow_lossy : Bool) -> @scan.JsVal {
  match @adapters.import_single_json_object_js(parsed, @adapters.parse_baha_json_js, allow_lossy_reimport=allow_lossy) {
    Ok(records) => @liteabi.records_to_js(records)
    Err(msg) => throw_empty_arr(msg)
  }
}

#export_name("js_lite_exporter_baha_json")
pub fn js_lite_exporter_baha_json(records_js : @scan.JsVal, opts_bytes : Bytes) -> Bytes {
  let opts = @model.parse_export_options(opts_bytes)
  match @exporters.export_single_lite(@liteabi.js_to_records(records_js), "dan_any.adapter.baha-json", opts, fn(recs, _opts) { @exporters.export_baha_json(recs) }) {
    Ok(out) => out
    Err(msg) => throw_empty_bytes(msg)
  }
}

#export_name("js_lite_adapter_bili_json_up")
pub fn js_lite_adapter_bili_json_up(bytes : Bytes, allow_lossy : Bool) -> @scan.JsVal {
  match @adapters.import_single_json_bytes_js(bytes, @adapters.parse_bili_json_up_js, allow_lossy_reimport=allow_lossy) {
    Ok(records) => @liteabi.records_to_js(records)
    Err(msg) => throw_empty_arr(msg)
  }
}

#export_name("js_lite_adapter_bili_json_up_obj")
pub fn js_lite_adapter_bili_json_up_obj(parsed : @scan.JsVal, allow_lossy : Bool) -> @scan.JsVal {
  match @adapters.import_single_json_object_js(parsed, @adapters.parse_bili_json_up_js, allow_lossy_reimport=allow_lossy) {
    Ok(records) => @liteabi.records_to_js(records)
    Err(msg) => throw_empty_arr(msg)
  }
}

#export_name("js_lite_adapter_bili_pb_bstar")
pub fn js_lite_adapter_bili_pb_bstar(bytes : Bytes, allow_lossy : Bool) -> @scan.JsVal {
  match @adapters.guard_lossy_reimport(@adapters.parse_bili_pb_bytes(bytes), allow_lossy) {
    Ok(records) => @liteabi.records_to_js(records)
    Err(msg) => throw_empty_arr(msg)
  }
}

#export_name("js_lite_exporter_bili_pb_bstar")
pub fn js_lite_exporter_bili_pb_bstar(records_js : @scan.JsVal, opts_bytes : Bytes) -> Bytes {
  let opts = @model.parse_export_options(opts_bytes)
  match @exporters.export_single_lite(@liteabi.js_to_records(records_js), "dan_any.adapter.bili-pb-bstar", opts, fn(recs, _opts) { @exporters.export_bili_pb(recs) }) {
    Ok(out) => out
    Err(msg) => throw_empty_bytes(msg)
  }
}

#export_name("js_lite_adapter_bili_pb_command")
pub fn js_lite_adapter_bili_pb_command(bytes : Bytes, allow_lossy : Bool) -> @scan.JsVal {
  match @adapters.guard_lossy_reimport(@adapters.parse_bili_pb_command_bytes(bytes), allow_lossy) {
    Ok(records) => @liteabi.records_to_js(records)
    Err(msg) => throw_empty_arr(msg)
  }
}

#export_name("js_lite_adapter_bili_pb")
pub fn js_lite_adapter_bili_pb(bytes : Bytes, allow_lossy : Bool) -> @scan.JsVal {
  match @adapters.guard_lossy_reimport(@adapters.parse_bili_pb_bytes(bytes), allow_lossy) {
    Ok(records) => @liteabi.records_to_js(records)
    Err(msg) => throw_empty_arr(msg)
  }
}

#export_name("js_lite_exporter_bili_pb")
pub fn js_lite_exporter_bili_pb(records_js : @scan.JsVal, opts_bytes : Bytes) -> Bytes {
  let opts = @model.parse_export_options(opts_bytes)
  match @exporters.export_single_lite(@liteabi.js_to_records(records_js), "dan_any.adapter.bili-pb", opts, fn(recs, _opts) { @exporters.export_bili_pb(recs) }) {
    Ok(out) => out
    Err(msg) => throw_empty_bytes(msg)
  }
}

#export_name("js_lite_adapter_bili_xml")
pub fn js_lite_adapter_bili_xml(bytes : Bytes, allow_lossy : Bool) -> @scan.JsVal {
  match @adapters.guard_lossy_reimport(@adapters.parse_bili_xml_bytes(bytes), allow_lossy) {
    Ok(records) => @liteabi.records_to_js(records)
    Err(msg) => throw_empty_arr(msg)
  }
}

#export_name("js_lite_exporter_bili_xml")
pub fn js_lite_exporter_bili_xml(records_js : @scan.JsVal, opts_bytes : Bytes) -> Bytes {
  let opts = @model.parse_export_options(opts_bytes)
  match @exporters.export_single_lite(@liteabi.js_to_records(records_js), "dan_any.adapter.bili-xml", opts, @exporters.export_bili_xml) {
    Ok(out) => out
    Err(msg) => throw_empty_bytes(msg)
  }
}

#export_name("js_lite_adapter_danuni_v2_json")
pub fn js_lite_adapter_danuni_v2_json(bytes : Bytes, allow_lossy : Bool) -> @scan.JsVal {
  match @adapters.import_single_json_bytes_js(bytes, @adapters.parse_danuni_v2_json_js, allow_lossy_reimport=allow_lossy) {
    Ok(records) => @liteabi.records_to_js(records)
    Err(msg) => throw_empty_arr(msg)
  }
}

#export_name("js_lite_adapter_danuni_v2_json_obj")
pub fn js_lite_adapter_danuni_v2_json_obj(parsed : @scan.JsVal, allow_lossy : Bool) -> @scan.JsVal {
  match @adapters.import_single_json_object_js(parsed, @adapters.parse_danuni_v2_json_js, allow_lossy_reimport=allow_lossy) {
    Ok(records) => @liteabi.records_to_js(records)
    Err(msg) => throw_empty_arr(msg)
  }
}

#export_name("js_lite_exporter_danuni_v2_json")
pub fn js_lite_exporter_danuni_v2_json(records_js : @scan.JsVal, opts_bytes : Bytes) -> Bytes {
  let opts = @model.parse_export_options(opts_bytes)
  match @exporters.export_single_lite(@liteabi.js_to_records(records_js), "dan_any.adapter.danuni-v2-json", opts, fn(recs, _opts) { @exporters.export_danuni_v2_json(recs) }) {
    Ok(out) => out
    Err(msg) => throw_empty_bytes(msg)
  }
}

#export_name("js_lite_adapter_danuni_v2_pb")
pub fn js_lite_adapter_danuni_v2_pb(bytes : Bytes, allow_lossy : Bool) -> @scan.JsVal {
  match @adapters.guard_lossy_reimport(@adapters.parse_danuni_v2_pb_bytes(bytes), allow_lossy) {
    Ok(records) => @liteabi.records_to_js(records)
    Err(msg) => throw_empty_arr(msg)
  }
}

#export_name("js_lite_exporter_danuni_v2_pb")
pub fn js_lite_exporter_danuni_v2_pb(records_js : @scan.JsVal, opts_bytes : Bytes) -> Bytes {
  let opts = @model.parse_export_options(opts_bytes)
  match @exporters.export_single_lite(@liteabi.js_to_records(records_js), "dan_any.adapter.danuni-v2-pb", opts, fn(recs, _opts) { @exporters.export_danuni_v2_pb(recs) }) {
    Ok(out) => out
    Err(msg) => throw_empty_bytes(msg)
  }
}

#export_name("js_lite_adapter_danuni_v3_bundle")
pub fn js_lite_adapter_danuni_v3_bundle(bytes : Bytes, allow_lossy : Bool) -> @scan.JsVal {
  match @adapters.guard_lossy_reimport(@adapters.parse_danuni_v3_bundle_bytes(bytes), allow_lossy) {
    Ok(records) => @liteabi.records_to_js(records)
    Err(msg) => throw_empty_arr(msg)
  }
}

#export_name("js_lite_exporter_danuni_v3_bundle")
pub fn js_lite_exporter_danuni_v3_bundle(records_js : @scan.JsVal, opts_bytes : Bytes) -> Bytes {
  let opts = @model.parse_export_options(opts_bytes)
  match @exporters.export_single_lite(@liteabi.js_to_records(records_js), "dan_any.adapter.danuni-v3-bundle", opts, fn(recs, _opts) { @exporters.export_danuni_v3_bundle(recs) }) {
    Ok(out) => out
    Err(msg) => throw_empty_bytes(msg)
  }
}

#export_name("js_lite_adapter_ddplay_json")
pub fn js_lite_adapter_ddplay_json(bytes : Bytes, allow_lossy : Bool) -> @scan.JsVal {
  match @adapters.import_single_json_bytes_js(bytes, @adapters.parse_ddplay_json_js, allow_lossy_reimport=allow_lossy) {
    Ok(records) => @liteabi.records_to_js(records)
    Err(msg) => throw_empty_arr(msg)
  }
}

#export_name("js_lite_adapter_ddplay_json_obj")
pub fn js_lite_adapter_ddplay_json_obj(parsed : @scan.JsVal, allow_lossy : Bool) -> @scan.JsVal {
  match @adapters.import_single_json_object_js(parsed, @adapters.parse_ddplay_json_js, allow_lossy_reimport=allow_lossy) {
    Ok(records) => @liteabi.records_to_js(records)
    Err(msg) => throw_empty_arr(msg)
  }
}

#export_name("js_lite_exporter_ddplay_json")
pub fn js_lite_exporter_ddplay_json(records_js : @scan.JsVal, opts_bytes : Bytes) -> Bytes {
  let opts = @model.parse_export_options(opts_bytes)
  match @exporters.export_single_lite(@liteabi.js_to_records(records_js), "dan_any.adapter.ddplay-json", opts, @exporters.export_ddplay_json) {
    Ok(out) => out
    Err(msg) => throw_empty_bytes(msg)
  }
}

#export_name("js_lite_adapter_dplayer_json")
pub fn js_lite_adapter_dplayer_json(bytes : Bytes, allow_lossy : Bool) -> @scan.JsVal {
  match @adapters.import_single_json_bytes_js(bytes, @adapters.parse_dplayer_json_js, allow_lossy_reimport=allow_lossy) {
    Ok(records) => @liteabi.records_to_js(records)
    Err(msg) => throw_empty_arr(msg)
  }
}

#export_name("js_lite_adapter_dplayer_json_obj")
pub fn js_lite_adapter_dplayer_json_obj(parsed : @scan.JsVal, allow_lossy : Bool) -> @scan.JsVal {
  match @adapters.import_single_json_object_js(parsed, @adapters.parse_dplayer_json_js, allow_lossy_reimport=allow_lossy) {
    Ok(records) => @liteabi.records_to_js(records)
    Err(msg) => throw_empty_arr(msg)
  }
}

#export_name("js_lite_exporter_dplayer_json")
pub fn js_lite_exporter_dplayer_json(records_js : @scan.JsVal, opts_bytes : Bytes) -> Bytes {
  let opts = @model.parse_export_options(opts_bytes)
  match @exporters.export_single_lite(@liteabi.js_to_records(records_js), "dan_any.adapter.dplayer-json", opts, fn(recs, _opts) { @exporters.export_dplayer_json(recs) }) {
    Ok(out) => out
    Err(msg) => throw_empty_bytes(msg)
  }
}

#export_name("js_lite_adapter_hanjutv_json")
pub fn js_lite_adapter_hanjutv_json(bytes : Bytes, allow_lossy : Bool) -> @scan.JsVal {
  match @adapters.import_single_json_bytes_js(bytes, @adapters.parse_hanjutv_json_js, allow_lossy_reimport=allow_lossy) {
    Ok(records) => @liteabi.records_to_js(records)
    Err(msg) => throw_empty_arr(msg)
  }
}

#export_name("js_lite_adapter_hanjutv_json_obj")
pub fn js_lite_adapter_hanjutv_json_obj(parsed : @scan.JsVal, allow_lossy : Bool) -> @scan.JsVal {
  match @adapters.import_single_json_object_js(parsed, @adapters.parse_hanjutv_json_js, allow_lossy_reimport=allow_lossy) {
    Ok(records) => @liteabi.records_to_js(records)
    Err(msg) => throw_empty_arr(msg)
  }
}

#export_name("js_lite_exporter_hanjutv_json")
pub fn js_lite_exporter_hanjutv_json(records_js : @scan.JsVal, opts_bytes : Bytes) -> Bytes {
  let opts = @model.parse_export_options(opts_bytes)
  match @exporters.export_single_lite(@liteabi.js_to_records(records_js), "dan_any.adapter.hanjutv-json", opts, fn(recs, _opts) { @exporters.export_hanjutv_json(recs) }) {
    Ok(out) => out
    Err(msg) => throw_empty_bytes(msg)
  }
}

#export_name("js_lite_adapter_hongguo_json")
pub fn js_lite_adapter_hongguo_json(bytes : Bytes, allow_lossy : Bool) -> @scan.JsVal {
  match @adapters.import_single_json_bytes_js(bytes, @adapters.parse_hongguo_json_js, allow_lossy_reimport=allow_lossy) {
    Ok(records) => @liteabi.records_to_js(records)
    Err(msg) => throw_empty_arr(msg)
  }
}

#export_name("js_lite_adapter_hongguo_json_obj")
pub fn js_lite_adapter_hongguo_json_obj(parsed : @scan.JsVal, allow_lossy : Bool) -> @scan.JsVal {
  match @adapters.import_single_json_object_js(parsed, @adapters.parse_hongguo_json_js, allow_lossy_reimport=allow_lossy) {
    Ok(records) => @liteabi.records_to_js(records)
    Err(msg) => throw_empty_arr(msg)
  }
}

#export_name("js_lite_exporter_hongguo_json")
pub fn js_lite_exporter_hongguo_json(records_js : @scan.JsVal, opts_bytes : Bytes) -> Bytes {
  let opts = @model.parse_export_options(opts_bytes)
  match @exporters.export_single_lite(@liteabi.js_to_records(records_js), "dan_any.adapter.hongguo-json", opts, fn(recs, _opts) { @exporters.export_hongguo_json(recs) }) {
    Ok(out) => out
    Err(msg) => throw_empty_bytes(msg)
  }
}

#export_name("js_lite_adapter_iqiyi_pb")
pub fn js_lite_adapter_iqiyi_pb(bytes : Bytes, allow_lossy : Bool) -> @scan.JsVal {
  match @adapters.guard_lossy_reimport(@adapters.parse_iqiyi_pb_bytes(bytes), allow_lossy) {
    Ok(records) => @liteabi.records_to_js(records)
    Err(msg) => throw_empty_arr(msg)
  }
}

#export_name("js_lite_exporter_iqiyi_pb")
pub fn js_lite_exporter_iqiyi_pb(records_js : @scan.JsVal, opts_bytes : Bytes) -> Bytes {
  let opts = @model.parse_export_options(opts_bytes)
  match @exporters.export_single_lite(@liteabi.js_to_records(records_js), "dan_any.adapter.iqiyi-pb", opts, fn(recs, _opts) { @exporters.export_iqiyi_pb(recs) }) {
    Ok(out) => out
    Err(msg) => throw_empty_bytes(msg)
  }
}

#export_name("js_lite_adapter_iqiyi_xml")
pub fn js_lite_adapter_iqiyi_xml(bytes : Bytes, allow_lossy : Bool) -> @scan.JsVal {
  match @adapters.guard_lossy_reimport(@adapters.parse_iqiyi_xml_bytes(bytes), allow_lossy) {
    Ok(records) => @liteabi.records_to_js(records)
    Err(msg) => throw_empty_arr(msg)
  }
}

#export_name("js_lite_exporter_iqiyi_xml")
pub fn js_lite_exporter_iqiyi_xml(records_js : @scan.JsVal, opts_bytes : Bytes) -> Bytes {
  let opts = @model.parse_export_options(opts_bytes)
  match @exporters.export_single_lite(@liteabi.js_to_records(records_js), "dan_any.adapter.iqiyi-xml", opts, fn(recs, _opts) { @exporters.export_iqiyi_xml(recs) }) {
    Ok(out) => out
    Err(msg) => throw_empty_bytes(msg)
  }
}

#export_name("js_lite_adapter_leshi_json")
pub fn js_lite_adapter_leshi_json(bytes : Bytes, allow_lossy : Bool) -> @scan.JsVal {
  match @adapters.import_single_json_bytes_js(bytes, @adapters.parse_leshi_json_js, allow_lossy_reimport=allow_lossy) {
    Ok(records) => @liteabi.records_to_js(records)
    Err(msg) => throw_empty_arr(msg)
  }
}

#export_name("js_lite_adapter_leshi_json_obj")
pub fn js_lite_adapter_leshi_json_obj(parsed : @scan.JsVal, allow_lossy : Bool) -> @scan.JsVal {
  match @adapters.import_single_json_object_js(parsed, @adapters.parse_leshi_json_js, allow_lossy_reimport=allow_lossy) {
    Ok(records) => @liteabi.records_to_js(records)
    Err(msg) => throw_empty_arr(msg)
  }
}

#export_name("js_lite_exporter_leshi_json")
pub fn js_lite_exporter_leshi_json(records_js : @scan.JsVal, opts_bytes : Bytes) -> Bytes {
  let opts = @model.parse_export_options(opts_bytes)
  match @exporters.export_single_lite(@liteabi.js_to_records(records_js), "dan_any.adapter.leshi-json", opts, fn(recs, _opts) { @exporters.export_leshi_json(recs) }) {
    Ok(out) => out
    Err(msg) => throw_empty_bytes(msg)
  }
}

#export_name("js_lite_adapter_maiduidui_json")
pub fn js_lite_adapter_maiduidui_json(bytes : Bytes, allow_lossy : Bool) -> @scan.JsVal {
  match @adapters.import_single_json_bytes_js(bytes, @adapters.parse_maiduidui_json_js, allow_lossy_reimport=allow_lossy) {
    Ok(records) => @liteabi.records_to_js(records)
    Err(msg) => throw_empty_arr(msg)
  }
}

#export_name("js_lite_adapter_maiduidui_json_obj")
pub fn js_lite_adapter_maiduidui_json_obj(parsed : @scan.JsVal, allow_lossy : Bool) -> @scan.JsVal {
  match @adapters.import_single_json_object_js(parsed, @adapters.parse_maiduidui_json_js, allow_lossy_reimport=allow_lossy) {
    Ok(records) => @liteabi.records_to_js(records)
    Err(msg) => throw_empty_arr(msg)
  }
}

#export_name("js_lite_exporter_maiduidui_json")
pub fn js_lite_exporter_maiduidui_json(records_js : @scan.JsVal, opts_bytes : Bytes) -> Bytes {
  let opts = @model.parse_export_options(opts_bytes)
  match @exporters.export_single_lite(@liteabi.js_to_records(records_js), "dan_any.adapter.maiduidui-json", opts, fn(recs, _opts) { @exporters.export_maiduidui_json(recs) }) {
    Ok(out) => out
    Err(msg) => throw_empty_bytes(msg)
  }
}

#export_name("js_lite_adapter_mgtv_json")
pub fn js_lite_adapter_mgtv_json(bytes : Bytes, allow_lossy : Bool) -> @scan.JsVal {
  match @adapters.import_single_json_bytes_js(bytes, @adapters.parse_mgtv_json_js, allow_lossy_reimport=allow_lossy) {
    Ok(records) => @liteabi.records_to_js(records)
    Err(msg) => throw_empty_arr(msg)
  }
}

#export_name("js_lite_adapter_mgtv_json_obj")
pub fn js_lite_adapter_mgtv_json_obj(parsed : @scan.JsVal, allow_lossy : Bool) -> @scan.JsVal {
  match @adapters.import_single_json_object_js(parsed, @adapters.parse_mgtv_json_js, allow_lossy_reimport=allow_lossy) {
    Ok(records) => @liteabi.records_to_js(records)
    Err(msg) => throw_empty_arr(msg)
  }
}

#export_name("js_lite_exporter_mgtv_json")
pub fn js_lite_exporter_mgtv_json(records_js : @scan.JsVal, opts_bytes : Bytes) -> Bytes {
  let opts = @model.parse_export_options(opts_bytes)
  match @exporters.export_single_lite(@liteabi.js_to_records(records_js), "dan_any.adapter.mgtv-json", opts, fn(recs, _opts) { @exporters.export_mgtv_json(recs) }) {
    Ok(out) => out
    Err(msg) => throw_empty_bytes(msg)
  }
}

#export_name("js_lite_adapter_migu_json")
pub fn js_lite_adapter_migu_json(bytes : Bytes, allow_lossy : Bool) -> @scan.JsVal {
  match @adapters.import_single_json_bytes_js(bytes, @adapters.parse_migu_json_js, allow_lossy_reimport=allow_lossy) {
    Ok(records) => @liteabi.records_to_js(records)
    Err(msg) => throw_empty_arr(msg)
  }
}

#export_name("js_lite_adapter_migu_json_obj")
pub fn js_lite_adapter_migu_json_obj(parsed : @scan.JsVal, allow_lossy : Bool) -> @scan.JsVal {
  match @adapters.import_single_json_object_js(parsed, @adapters.parse_migu_json_js, allow_lossy_reimport=allow_lossy) {
    Ok(records) => @liteabi.records_to_js(records)
    Err(msg) => throw_empty_arr(msg)
  }
}

#export_name("js_lite_exporter_migu_json")
pub fn js_lite_exporter_migu_json(records_js : @scan.JsVal, opts_bytes : Bytes) -> Bytes {
  let opts = @model.parse_export_options(opts_bytes)
  match @exporters.export_single_lite(@liteabi.js_to_records(records_js), "dan_any.adapter.migu-json", opts, fn(recs, _opts) { @exporters.export_migu_json(recs) }) {
    Ok(out) => out
    Err(msg) => throw_empty_bytes(msg)
  }
}

#export_name("js_lite_adapter_renren_json")
pub fn js_lite_adapter_renren_json(bytes : Bytes, allow_lossy : Bool) -> @scan.JsVal {
  match @adapters.import_single_json_bytes_js(bytes, @adapters.parse_renren_json_js, allow_lossy_reimport=allow_lossy) {
    Ok(records) => @liteabi.records_to_js(records)
    Err(msg) => throw_empty_arr(msg)
  }
}

#export_name("js_lite_adapter_renren_json_obj")
pub fn js_lite_adapter_renren_json_obj(parsed : @scan.JsVal, allow_lossy : Bool) -> @scan.JsVal {
  match @adapters.import_single_json_object_js(parsed, @adapters.parse_renren_json_js, allow_lossy_reimport=allow_lossy) {
    Ok(records) => @liteabi.records_to_js(records)
    Err(msg) => throw_empty_arr(msg)
  }
}

#export_name("js_lite_exporter_renren_json")
pub fn js_lite_exporter_renren_json(records_js : @scan.JsVal, opts_bytes : Bytes) -> Bytes {
  let opts = @model.parse_export_options(opts_bytes)
  match @exporters.export_single_lite(@liteabi.js_to_records(records_js), "dan_any.adapter.renren-json", opts, fn(recs, _opts) { @exporters.export_renren_json(recs) }) {
    Ok(out) => out
    Err(msg) => throw_empty_bytes(msg)
  }
}

#export_name("js_lite_adapter_sohu_json")
pub fn js_lite_adapter_sohu_json(bytes : Bytes, allow_lossy : Bool) -> @scan.JsVal {
  match @adapters.import_single_json_bytes_js(bytes, @adapters.parse_sohu_json_js, allow_lossy_reimport=allow_lossy) {
    Ok(records) => @liteabi.records_to_js(records)
    Err(msg) => throw_empty_arr(msg)
  }
}

#export_name("js_lite_adapter_sohu_json_obj")
pub fn js_lite_adapter_sohu_json_obj(parsed : @scan.JsVal, allow_lossy : Bool) -> @scan.JsVal {
  match @adapters.import_single_json_object_js(parsed, @adapters.parse_sohu_json_js, allow_lossy_reimport=allow_lossy) {
    Ok(records) => @liteabi.records_to_js(records)
    Err(msg) => throw_empty_arr(msg)
  }
}

#export_name("js_lite_exporter_sohu_json")
pub fn js_lite_exporter_sohu_json(records_js : @scan.JsVal, opts_bytes : Bytes) -> Bytes {
  let opts = @model.parse_export_options(opts_bytes)
  match @exporters.export_single_lite(@liteabi.js_to_records(records_js), "dan_any.adapter.sohu-json", opts, fn(recs, _opts) { @exporters.export_sohu_json(recs) }) {
    Ok(out) => out
    Err(msg) => throw_empty_bytes(msg)
  }
}

#export_name("js_lite_adapter_tencent_json")
pub fn js_lite_adapter_tencent_json(bytes : Bytes, allow_lossy : Bool) -> @scan.JsVal {
  match @adapters.import_single_json_bytes_js(bytes, @adapters.parse_tencent_json_js, allow_lossy_reimport=allow_lossy) {
    Ok(records) => @liteabi.records_to_js(records)
    Err(msg) => throw_empty_arr(msg)
  }
}

#export_name("js_lite_adapter_tencent_json_obj")
pub fn js_lite_adapter_tencent_json_obj(parsed : @scan.JsVal, allow_lossy : Bool) -> @scan.JsVal {
  match @adapters.import_single_json_object_js(parsed, @adapters.parse_tencent_json_js, allow_lossy_reimport=allow_lossy) {
    Ok(records) => @liteabi.records_to_js(records)
    Err(msg) => throw_empty_arr(msg)
  }
}

#export_name("js_lite_exporter_tencent_json")
pub fn js_lite_exporter_tencent_json(records_js : @scan.JsVal, opts_bytes : Bytes) -> Bytes {
  let opts = @model.parse_export_options(opts_bytes)
  match @exporters.export_single_lite(@liteabi.js_to_records(records_js), "dan_any.adapter.tencent-json", opts, fn(recs, _opts) { @exporters.export_tencent_json(recs) }) {
    Ok(out) => out
    Err(msg) => throw_empty_bytes(msg)
  }
}

#export_name("js_lite_adapter_tencent_pb")
pub fn js_lite_adapter_tencent_pb(bytes : Bytes, allow_lossy : Bool) -> @scan.JsVal {
  match @adapters.guard_lossy_reimport(@adapters.parse_tencent_pb_bytes(bytes), allow_lossy) {
    Ok(records) => @liteabi.records_to_js(records)
    Err(msg) => throw_empty_arr(msg)
  }
}

#export_name("js_lite_exporter_tencent_pb")
pub fn js_lite_exporter_tencent_pb(records_js : @scan.JsVal, opts_bytes : Bytes) -> Bytes {
  let opts = @model.parse_export_options(opts_bytes)
  match @exporters.export_single_lite(@liteabi.js_to_records(records_js), "dan_any.adapter.tencent-pb", opts, fn(recs, _opts) { @exporters.export_tencent_pb(recs) }) {
    Ok(out) => out
    Err(msg) => throw_empty_bytes(msg)
  }
}

#export_name("js_lite_adapter_tucao_xml")
pub fn js_lite_adapter_tucao_xml(bytes : Bytes, allow_lossy : Bool) -> @scan.JsVal {
  match @adapters.guard_lossy_reimport(@adapters.parse_tucao_xml_bytes(bytes), allow_lossy) {
    Ok(records) => @liteabi.records_to_js(records)
    Err(msg) => throw_empty_arr(msg)
  }
}

#export_name("js_lite_exporter_tucao_xml")
pub fn js_lite_exporter_tucao_xml(records_js : @scan.JsVal, opts_bytes : Bytes) -> Bytes {
  let opts = @model.parse_export_options(opts_bytes)
  match @exporters.export_single_lite(@liteabi.js_to_records(records_js), "dan_any.adapter.tucao-xml", opts, fn(recs, _opts) { @exporters.export_tucao_xml(recs) }) {
    Ok(out) => out
    Err(msg) => throw_empty_bytes(msg)
  }
}

#export_name("js_lite_adapter_vod_json")
pub fn js_lite_adapter_vod_json(bytes : Bytes, allow_lossy : Bool) -> @scan.JsVal {
  match @adapters.import_single_json_bytes_js(bytes, @adapters.parse_vod_json_js, allow_lossy_reimport=allow_lossy) {
    Ok(records) => @liteabi.records_to_js(records)
    Err(msg) => throw_empty_arr(msg)
  }
}

#export_name("js_lite_adapter_vod_json_obj")
pub fn js_lite_adapter_vod_json_obj(parsed : @scan.JsVal, allow_lossy : Bool) -> @scan.JsVal {
  match @adapters.import_single_json_object_js(parsed, @adapters.parse_vod_json_js, allow_lossy_reimport=allow_lossy) {
    Ok(records) => @liteabi.records_to_js(records)
    Err(msg) => throw_empty_arr(msg)
  }
}

#export_name("js_lite_exporter_vod_json")
pub fn js_lite_exporter_vod_json(records_js : @scan.JsVal, opts_bytes : Bytes) -> Bytes {
  let opts = @model.parse_export_options(opts_bytes)
  match @exporters.export_single_lite(@liteabi.js_to_records(records_js), "dan_any.adapter.vod-json", opts, fn(recs, _opts) { @exporters.export_vod_json(recs) }) {
    Ok(out) => out
    Err(msg) => throw_empty_bytes(msg)
  }
}

#export_name("js_lite_adapter_xigua_json")
pub fn js_lite_adapter_xigua_json(bytes : Bytes, allow_lossy : Bool) -> @scan.JsVal {
  match @adapters.import_single_json_bytes_js(bytes, @adapters.parse_xigua_json_js, allow_lossy_reimport=allow_lossy) {
    Ok(records) => @liteabi.records_to_js(records)
    Err(msg) => throw_empty_arr(msg)
  }
}

#export_name("js_lite_adapter_xigua_json_obj")
pub fn js_lite_adapter_xigua_json_obj(parsed : @scan.JsVal, allow_lossy : Bool) -> @scan.JsVal {
  match @adapters.import_single_json_object_js(parsed, @adapters.parse_xigua_json_js, allow_lossy_reimport=allow_lossy) {
    Ok(records) => @liteabi.records_to_js(records)
    Err(msg) => throw_empty_arr(msg)
  }
}

#export_name("js_lite_exporter_xigua_json")
pub fn js_lite_exporter_xigua_json(records_js : @scan.JsVal, opts_bytes : Bytes) -> Bytes {
  let opts = @model.parse_export_options(opts_bytes)
  match @exporters.export_single_lite(@liteabi.js_to_records(records_js), "dan_any.adapter.xigua-json", opts, fn(recs, _opts) { @exporters.export_xigua_json(recs) }) {
    Ok(out) => out
    Err(msg) => throw_empty_bytes(msg)
  }
}

#export_name("js_lite_adapter_xigua_pb")
pub fn js_lite_adapter_xigua_pb(bytes : Bytes, allow_lossy : Bool) -> @scan.JsVal {
  match @adapters.guard_lossy_reimport(@adapters.parse_xigua_pb_bytes(bytes), allow_lossy) {
    Ok(records) => @liteabi.records_to_js(records)
    Err(msg) => throw_empty_arr(msg)
  }
}

#export_name("js_lite_exporter_xigua_pb")
pub fn js_lite_exporter_xigua_pb(records_js : @scan.JsVal, opts_bytes : Bytes) -> Bytes {
  let opts = @model.parse_export_options(opts_bytes)
  match @exporters.export_single_lite(@liteabi.js_to_records(records_js), "dan_any.adapter.xigua-pb", opts, fn(recs, _opts) { @exporters.export_xigua_pb(recs) }) {
    Ok(out) => out
    Err(msg) => throw_empty_bytes(msg)
  }
}

#export_name("js_lite_adapter_youku_json")
pub fn js_lite_adapter_youku_json(bytes : Bytes, allow_lossy : Bool) -> @scan.JsVal {
  match @adapters.import_single_json_bytes_js(bytes, @adapters.parse_youku_json_js, allow_lossy_reimport=allow_lossy) {
    Ok(records) => @liteabi.records_to_js(records)
    Err(msg) => throw_empty_arr(msg)
  }
}

#export_name("js_lite_adapter_youku_json_obj")
pub fn js_lite_adapter_youku_json_obj(parsed : @scan.JsVal, allow_lossy : Bool) -> @scan.JsVal {
  match @adapters.import_single_json_object_js(parsed, @adapters.parse_youku_json_js, allow_lossy_reimport=allow_lossy) {
    Ok(records) => @liteabi.records_to_js(records)
    Err(msg) => throw_empty_arr(msg)
  }
}

#export_name("js_lite_exporter_youku_json")
pub fn js_lite_exporter_youku_json(records_js : @scan.JsVal, opts_bytes : Bytes) -> Bytes {
  let opts = @model.parse_export_options(opts_bytes)
  match @exporters.export_single_lite(@liteabi.js_to_records(records_js), "dan_any.adapter.youku-json", opts, fn(recs, _opts) { @exporters.export_youku_json(recs) }) {
    Ok(out) => out
    Err(msg) => throw_empty_bytes(msg)
  }
}

#export_name("js_lite_adapter_generic_ass")
pub fn js_lite_adapter_generic_ass(bytes : Bytes, allow_lossy : Bool) -> @scan.JsVal {
  match @adapters.guard_lossy_reimport(@adapters.parse_generic_ass_bytes(bytes), allow_lossy) {
    Ok(records) => @liteabi.records_to_js(records)
    Err(msg) => throw_empty_arr(msg)
  }
}

#export_name("js_lite_exporter_generic_ass")
pub fn js_lite_exporter_generic_ass(records_js : @scan.JsVal, opts_bytes : Bytes) -> Bytes {
  let opts = @model.parse_export_options(opts_bytes)
  match @exporters.export_single_lite(@liteabi.js_to_records(records_js), "dan_any.adapter.generic-ass", opts, @exporters.export_generic_ass) {
    Ok(out) => out
    Err(msg) => throw_empty_bytes(msg)
  }
}

#export_name("js_lite_adapter_generic_delimited")
pub fn js_lite_adapter_generic_delimited(bytes : Bytes, allow_lossy : Bool) -> @scan.JsVal {
  match @adapters.guard_lossy_reimport(@adapters.parse_generic_delimited_bytes(bytes), allow_lossy) {
    Ok(records) => @liteabi.records_to_js(records)
    Err(msg) => throw_empty_arr(msg)
  }
}

#export_name("js_lite_exporter_generic_delimited")
pub fn js_lite_exporter_generic_delimited(records_js : @scan.JsVal, opts_bytes : Bytes) -> Bytes {
  let opts = @model.parse_export_options(opts_bytes)
  match @exporters.export_single_lite(@liteabi.js_to_records(records_js), "dan_any.adapter.generic-delimited", opts, fn(recs, _opts) { @exporters.export_generic_delimited(recs) }) {
    Ok(out) => out
    Err(msg) => throw_empty_bytes(msg)
  }
}

#export_name("js_lite_adapter_lanerc_json")
pub fn js_lite_adapter_lanerc_json(bytes : Bytes, allow_lossy : Bool) -> @scan.JsVal {
  match @adapters.import_single_json_bytes_js(bytes, @adapters.parse_lanerc_json_js, allow_lossy_reimport=allow_lossy) {
    Ok(records) => @liteabi.records_to_js(records)
    Err(msg) => throw_empty_arr(msg)
  }
}

#export_name("js_lite_adapter_lanerc_json_obj")
pub fn js_lite_adapter_lanerc_json_obj(parsed : @scan.JsVal, allow_lossy : Bool) -> @scan.JsVal {
  match @adapters.import_single_json_object_js(parsed, @adapters.parse_lanerc_json_js, allow_lossy_reimport=allow_lossy) {
    Ok(records) => @liteabi.records_to_js(records)
    Err(msg) => throw_empty_arr(msg)
  }
}

#export_name("js_lite_exporter_lanerc_json")
pub fn js_lite_exporter_lanerc_json(records_js : @scan.JsVal, opts_bytes : Bytes) -> Bytes {
  let opts = @model.parse_export_options(opts_bytes)
  match @exporters.export_single_lite(@liteabi.js_to_records(records_js), "dan_any.adapter.lanerc-json", opts, fn(recs, _opts) { @exporters.export_lanerc_json(recs) }) {
    Ok(out) => out
    Err(msg) => throw_empty_bytes(msg)
  }
}

#export_name("js_lite_adapter_5dm_json")
pub fn js_lite_adapter_5dm_json(bytes : Bytes, allow_lossy : Bool) -> @scan.JsVal {
  match @adapters.import_single_json_bytes_js(bytes, @adapters.parse_5dm_json_js, allow_lossy_reimport=allow_lossy) {
    Ok(records) => @liteabi.records_to_js(records)
    Err(msg) => throw_empty_arr(msg)
  }
}

#export_name("js_lite_adapter_5dm_json_obj")
pub fn js_lite_adapter_5dm_json_obj(parsed : @scan.JsVal, allow_lossy : Bool) -> @scan.JsVal {
  match @adapters.import_single_json_object_js(parsed, @adapters.parse_5dm_json_js, allow_lossy_reimport=allow_lossy) {
    Ok(records) => @liteabi.records_to_js(records)
    Err(msg) => throw_empty_arr(msg)
  }
}

#export_name("js_lite_exporter_5dm_json")
pub fn js_lite_exporter_5dm_json(records_js : @scan.JsVal, opts_bytes : Bytes) -> Bytes {
  let opts = @model.parse_export_options(opts_bytes)
  match @exporters.export_single_lite(@liteabi.js_to_records(records_js), "dan_any.adapter.5dm-json", opts, fn(recs, _opts) { @exporters.export_5dm_json(recs) }) {
    Ok(out) => out
    Err(msg) => throw_empty_bytes(msg)
  }
}

#export_name("js_lite_adapter_jiongciyuan_json")
pub fn js_lite_adapter_jiongciyuan_json(bytes : Bytes, allow_lossy : Bool) -> @scan.JsVal {
  match @adapters.import_single_json_bytes_js(bytes, @adapters.parse_jiongciyuan_json_js, allow_lossy_reimport=allow_lossy) {
    Ok(records) => @liteabi.records_to_js(records)
    Err(msg) => throw_empty_arr(msg)
  }
}

#export_name("js_lite_adapter_jiongciyuan_json_obj")
pub fn js_lite_adapter_jiongciyuan_json_obj(parsed : @scan.JsVal, allow_lossy : Bool) -> @scan.JsVal {
  match @adapters.import_single_json_object_js(parsed, @adapters.parse_jiongciyuan_json_js, allow_lossy_reimport=allow_lossy) {
    Ok(records) => @liteabi.records_to_js(records)
    Err(msg) => throw_empty_arr(msg)
  }
}

#export_name("js_lite_exporter_jiongciyuan_json")
pub fn js_lite_exporter_jiongciyuan_json(records_js : @scan.JsVal, opts_bytes : Bytes) -> Bytes {
  let opts = @model.parse_export_options(opts_bytes)
  match @exporters.export_single_lite(@liteabi.js_to_records(records_js), "dan_any.adapter.jiongciyuan-json", opts, fn(recs, _opts) { @exporters.export_jiongciyuan_json(recs) }) {
    Ok(out) => out
    Err(msg) => throw_empty_bytes(msg)
  }
}

#export_name("js_lite_adapter_dongmanguo_json")
pub fn js_lite_adapter_dongmanguo_json(bytes : Bytes, allow_lossy : Bool) -> @scan.JsVal {
  match @adapters.import_single_json_bytes_js(bytes, @adapters.parse_dongmanguo_json_js, allow_lossy_reimport=allow_lossy) {
    Ok(records) => @liteabi.records_to_js(records)
    Err(msg) => throw_empty_arr(msg)
  }
}

#export_name("js_lite_adapter_dongmanguo_json_obj")
pub fn js_lite_adapter_dongmanguo_json_obj(parsed : @scan.JsVal, allow_lossy : Bool) -> @scan.JsVal {
  match @adapters.import_single_json_object_js(parsed, @adapters.parse_dongmanguo_json_js, allow_lossy_reimport=allow_lossy) {
    Ok(records) => @liteabi.records_to_js(records)
    Err(msg) => throw_empty_arr(msg)
  }
}

#export_name("js_lite_exporter_dongmanguo_json")
pub fn js_lite_exporter_dongmanguo_json(records_js : @scan.JsVal, opts_bytes : Bytes) -> Bytes {
  let opts = @model.parse_export_options(opts_bytes)
  match @exporters.export_single_lite(@liteabi.js_to_records(records_js), "dan_any.adapter.dongmanguo-json", opts, fn(recs, _opts) { @exporters.export_dongmanguo_json(recs) }) {
    Ok(out) => out
    Err(msg) => throw_empty_bytes(msg)
  }
}
