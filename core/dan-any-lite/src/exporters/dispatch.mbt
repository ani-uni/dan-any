// Unified Lite exporter dispatcher covering all 35 exportable adapters.

fn canonical_export_id(id : String) -> String {
  if id.has_prefix("dan_any.adapter.") {
    id
  } else {
    "dan_any.adapter.\{id}"
  }
}

pub fn export_lite(
  records : Array[@model.LiteRecord],
  target_adapter_id : String,
  opts : @model.LiteExportOptions,
) -> Result[Bytes, String] {
  match canonical_export_id(target_adapter_id) {
    "dan_any.adapter.bili-xml" => Ok(export_bili_xml(records, opts))
    "dan_any.adapter.iqiyi-xml" => Ok(export_iqiyi_xml(records))
    "dan_any.adapter.tucao-xml" => Ok(export_tucao_xml(records))
    "dan_any.adapter.bili-pb" | "dan_any.adapter.bili-pb-bstar" => Ok(export_bili_pb(records))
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
