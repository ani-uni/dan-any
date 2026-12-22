// Native/WASM JSON bytes dispatcher (excluded from JS target where host V8 JSON.parse is used).

///|
pub fn parse_json_bytes_native(
  cid : String,
  bytes : Bytes,
) -> Array[@model.LiteRecord]? {
  match cid {
    "dan_any.adapter.tencent-json" => Some(parse_tencent_json_bytes(bytes))
    "dan_any.adapter.youku-json" => Some(parse_youku_json_bytes(bytes))
    "dan_any.adapter.mgtv-json" => Some(parse_mgtv_json_bytes(bytes))
    "dan_any.adapter.ddplay-json" => Some(parse_ddplay_json_bytes(bytes))
    "dan_any.adapter.hanjutv-json" => Some(parse_hanjutv_json_bytes(bytes))
    "dan_any.adapter.hongguo-json" => Some(parse_hongguo_json_bytes(bytes))
    "dan_any.adapter.migu-json" => Some(parse_migu_json_bytes(bytes))
    "dan_any.adapter.sohu-json" => Some(parse_sohu_json_bytes(bytes))
    "dan_any.adapter.renren-json" => Some(parse_renren_json_bytes(bytes))
    "dan_any.adapter.leshi-json" => Some(parse_leshi_json_bytes(bytes))
    "dan_any.adapter.maiduidui-json" => Some(parse_maiduidui_json_bytes(bytes))
    "dan_any.adapter.aiyifan-json" => Some(parse_aiyifan_json_bytes(bytes))
    "dan_any.adapter.xigua-json" => Some(parse_xigua_json_bytes(bytes))
    "dan_any.adapter.baha-json" => Some(parse_baha_json_bytes(bytes))
    "dan_any.adapter.dplayer-json" => Some(parse_dplayer_json_bytes(bytes))
    "dan_any.adapter.artplayer-json" => Some(parse_artplayer_json_bytes(bytes))
    "dan_any.adapter.animeko-json" => Some(parse_animeko_json_bytes(bytes))
    "dan_any.adapter.vod-json" => Some(parse_vod_json_bytes(bytes))
    "dan_any.adapter.5dm-json" => Some(parse_5dm_json_bytes(bytes))
    "dan_any.adapter.lanerc-json" => Some(parse_lanerc_json_bytes(bytes))
    "dan_any.adapter.jiongciyuan-json" =>
      Some(parse_jiongciyuan_json_bytes(bytes))
    "dan_any.adapter.dongmanguo-json" =>
      Some(parse_dongmanguo_json_bytes(bytes))
    "dan_any.adapter.bili-json-up" => Some(parse_bili_json_up_bytes(bytes))
    "dan_any.adapter.danuni-v2-json" => Some(parse_danuni_v2_json_bytes(bytes))
    _ => None
  }
}
