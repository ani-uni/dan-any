// 全体内置 adapter/transformer 注册表。CLI 静态链接此模块。

///| 构造包含全体内置实现的注册表。
pub fn make_registry() -> @adapter_api.Registry {
  let reg = @adapter_api.Registry::new()
  reg.register(@dan_any_adapter_aiyifan_json.AiyifanJsonAdapter::new())
  reg.register_transformer(@dan_any_adapter_aiyifan_json.AiyifanJsonTransformer::new())
  reg.register(@dan_any_adapter_animeko_json.AnimekoJsonAdapter::new())
  reg.register_transformer(@dan_any_adapter_animeko_json.AnimekoJsonTransformer::new())
  reg.register(@dan_any_adapter_animeko_sqlite.AnimekoSqliteAdapter::new())
  reg.register(@dan_any_adapter_artplayer_json.ArtplayerJsonAdapter::new())
  reg.register_transformer(@dan_any_adapter_artplayer_json.ArtplayerJsonTransformer::new())
  reg.register(@dan_any_adapter_baha_json.BahaJsonAdapter::new())
  reg.register_transformer(@dan_any_adapter_baha_json.BahaJsonTransformer::new())
  reg.register(@dan_any_adapter_bili_json_up.BiliJsonUpAdapter::new())
  reg.register(@dan_any_adapter_bili_pb_bstar.BiliPbBstarAdapter::new())
  reg.register_transformer(@dan_any_adapter_bili_pb_bstar.BiliPbBstarTransformer::new())
  reg.register(@dan_any_adapter_bili_pb_command.BiliPbCommandAdapter::new())
  reg.register(@dan_any_adapter_bili_pb.BiliPbAdapter::new())
  reg.register_transformer(@dan_any_adapter_bili_pb.BiliPbTransformer::new())
  reg.register(@dan_any_adapter_bili_xml.BiliXmlAdapter::new())
  reg.register_transformer(@dan_any_adapter_bili_xml.BiliXmlTransformer::new())
  reg.register(@dan_any_adapter_danuni_v2_json.DanuniV2JsonAdapter::new())
  reg.register_transformer(@dan_any_adapter_danuni_v2_json.DanuniV2JsonTransformer::new())
  reg.register(@dan_any_adapter_danuni_v2_pb.DanuniV2PbAdapter::new())
  reg.register_transformer(@dan_any_adapter_danuni_v2_pb.DanuniV2PbTransformer::new())
  reg.register(@dan_any_adapter_danuni_v3_bundle.DanuniV3BundleAdapter::new())
  reg.register_transformer(@dan_any_adapter_danuni_v3_bundle.DanuniV3BundleTransformer::new())
  reg.register(@dan_any_adapter_ddplay_json.DdplayJsonAdapter::new())
  reg.register_transformer(@dan_any_adapter_ddplay_json.DdplayJsonTransformer::new())
  reg.register(@dan_any_adapter_dplayer_json.DplayerJsonAdapter::new())
  reg.register_transformer(@dan_any_adapter_dplayer_json.DplayerJsonTransformer::new())
  reg.register(@dan_any_adapter_hanjutv_json.HanjutvJsonAdapter::new())
  reg.register_transformer(@dan_any_adapter_hanjutv_json.HanjutvJsonTransformer::new())
  reg.register(@dan_any_adapter_hongguo_json.HongguoJsonAdapter::new())
  reg.register_transformer(@dan_any_adapter_hongguo_json.HongguoJsonTransformer::new())
  reg.register(@dan_any_adapter_iqiyi_pb.IqiyiPbAdapter::new())
  reg.register_transformer(@dan_any_adapter_iqiyi_pb.IqiyiPbTransformer::new())
  reg.register(@dan_any_adapter_iqiyi_xml.IqiyiXmlAdapter::new())
  reg.register_transformer(@dan_any_adapter_iqiyi_xml.IqiyiXmlTransformer::new())
  reg.register(@dan_any_adapter_leshi_json.LeshiJsonAdapter::new())
  reg.register_transformer(@dan_any_adapter_leshi_json.LeshiJsonTransformer::new())
  reg.register(@dan_any_adapter_maiduidui_json.MaiduiduiJsonAdapter::new())
  reg.register_transformer(@dan_any_adapter_maiduidui_json.MaiduiduiJsonTransformer::new())
  reg.register(@dan_any_adapter_mgtv_json.MgtvJsonAdapter::new())
  reg.register_transformer(@dan_any_adapter_mgtv_json.MgtvJsonTransformer::new())
  reg.register(@dan_any_adapter_migu_json.MiguJsonAdapter::new())
  reg.register_transformer(@dan_any_adapter_migu_json.MiguJsonTransformer::new())
  reg.register(@dan_any_adapter_renren_json.RenrenJsonAdapter::new())
  reg.register_transformer(@dan_any_adapter_renren_json.RenrenJsonTransformer::new())
  reg.register(@dan_any_adapter_sohu_json.SohuJsonAdapter::new())
  reg.register_transformer(@dan_any_adapter_sohu_json.SohuJsonTransformer::new())
  reg.register(@dan_any_adapter_tencent_json.TencentJsonAdapter::new())
  reg.register_transformer(@dan_any_adapter_tencent_json.TencentJsonTransformer::new())
  reg.register(@dan_any_adapter_tencent_pb.TencentPbAdapter::new())
  reg.register_transformer(@dan_any_adapter_tencent_pb.TencentPbTransformer::new())
  reg.register(@dan_any_adapter_generic_ass.AssAdapter::new())
  reg.register_transformer(@dan_any_adapter_generic_ass.AssTransformer::new())
  reg.register(@dan_any_adapter_tucao_xml.TucaoXmlAdapter::new())
  reg.register_transformer(@dan_any_adapter_tucao_xml.TucaoXmlTransformer::new())
  reg.register(@dan_any_adapter_vod_json.VodJsonAdapter::new())
  reg.register_transformer(@dan_any_adapter_vod_json.VodJsonTransformer::new())
  reg.register(@dan_any_adapter_xigua_json.XiguaJsonAdapter::new())
  reg.register_transformer(@dan_any_adapter_xigua_json.XiguaJsonTransformer::new())
  reg.register(@dan_any_adapter_xigua_pb.XiguaPbAdapter::new())
  reg.register_transformer(@dan_any_adapter_xigua_pb.XiguaPbTransformer::new())
  reg.register(@dan_any_adapter_youku_json.YoukuJsonAdapter::new())
  reg.register_transformer(@dan_any_adapter_youku_json.YoukuJsonTransformer::new())
  reg
}

///|
/// 将指定适配器/组件的 CLI 键值对叠加到可选 binpb 配置并编码为 protobuf 二进制。
pub fn encode_component_params(
  component_id : String,
  base_bytes : Bytes,
  params : Array[(String, String)],
) -> Bytes raise {
  if params.length() == 0 {
    return base_bytes
  }
  match component_id {
    "generic-ass"
    | "generic.ass"
    | "dan_any.adapter.generic-ass"
    | "dan_any.transformer.generic-ass" =>
      @dan_any_adapter_generic_ass.encode_ass_params(base_bytes, params)
    _ =>
      raise @adapter_api.AdapterError::UnsupportedFeature(
        "组件不支持 --param 参数: \{component_id}",
      )
  }
}
