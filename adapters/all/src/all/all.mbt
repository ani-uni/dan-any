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

///| CLI 参数值：支持文本与原始二进制（用于 @filepath 传入 WAL 等非文本关联数据）。
pub(all) enum ParamValue {
  Text(String)
  Raw(Bytes)
}

///|
fn param_text(val : ParamValue) -> String {
  match val {
    ParamValue::Text(s) => s
    ParamValue::Raw(b) => @utf8.decode_lossy(b[:]).trim().to_owned()
  }
}

///|
fn param_bytes(val : ParamValue) -> Bytes {
  match val {
    ParamValue::Raw(b) => b
    ParamValue::Text(s) => @utf8.encode(s)
  }
}

///|
fn param_bool(key : String, val : ParamValue) -> Bool raise {
  let raw = param_text(val)
  match raw.trim().to_owned().to_lower() {
    "true" | "1" | "yes" | "on" => true
    "false" | "0" | "no" | "off" => false
    _ => raise @adapter_api.AdapterError::MalformedInput("无效布尔参数 \{key}=\{raw}")
  }
}

///|
fn param_uint(key : String, val : ParamValue) -> UInt raise {
  let raw = param_text(val).trim().to_owned()
  try @string.parse_uint(raw) catch {
    _ => raise @adapter_api.AdapterError::MalformedInput("无效无符号整数参数 \{key}=\{raw}")
  }
}

///|
fn param_embed_mode(key : String, val : ParamValue) -> @v3.ExportEmbedMode raise {
  let raw = param_text(val)
  match raw.trim().to_owned().to_lower() {
    "embed" | "default" | "0" => @v3.ExportEmbedMode::EXPORT_EMBED_MODE_EMBED
    "lossy" | "1" => @v3.ExportEmbedMode::EXPORT_EMBED_MODE_LOSSY
    _ => raise @adapter_api.AdapterError::MalformedInput("无效导出模式 \{key}=\{raw}")
  }
}

///|
fn canonical_slug(component_id : String) -> String {
  let s = if component_id.has_prefix("dan_any.adapter.") {
    component_id[16:].to_owned()
  } else if component_id.has_prefix("dan_any.transformer.") {
    component_id[20:].to_owned()
  } else {
    component_id
  }
  s.replace(old=".", new="-")
}

///|
fn accepts_media_id_alias(slug : String, key : String) -> Bool {
  if key == "media_id" {
    return match slug {
      "aiyifan-json"
      | "animeko-json"
      | "artplayer-json"
      | "baha-json"
      | "bili-pb-bstar"
      | "ddplay-json"
      | "dplayer-json"
      | "hanjutv-json"
      | "hongguo-json"
      | "iqiyi-pb"
      | "iqiyi-xml"
      | "leshi-json"
      | "maiduidui-json"
      | "mgtv-json"
      | "migu-json"
      | "renren-json"
      | "sohu-json"
      | "tencent-json"
      | "tencent-pb"
      | "tucao-xml"
      | "vod-json"
      | "xigua-json"
      | "xigua-pb"
      | "youku-json" => true
      _ => false
    }
  }
  match (slug, key) {
    ("ddplay-json", "episode_id") | ("ddplay-json", "epid") => true
    ("artplayer-json", "player_id")
    | ("dplayer-json", "player_id")
    | ("tucao-xml", "player_id") => true
    ("iqiyi-xml", "tvid") | ("iqiyi-pb", "tvid") => true
    ("hanjutv-json", "pid") => true
    ("tencent-json", "vid") | ("tencent-pb", "vid") | ("sohu-json", "vid") => true
    ("baha-json", "sn") => true
    _ => false
  }
}

///|
fn supports_embed_mode(slug : String) -> Bool {
  match slug {
    "aiyifan-json"
    | "animeko-json"
    | "artplayer-json"
    | "baha-json"
    | "bili-pb"
    | "bili-pb-bstar"
    | "bili-xml"
    | "ddplay-json"
    | "dplayer-json"
    | "hanjutv-json"
    | "hongguo-json"
    | "iqiyi-pb"
    | "iqiyi-xml"
    | "leshi-json"
    | "maiduidui-json"
    | "mgtv-json"
    | "migu-json"
    | "renren-json"
    | "sohu-json"
    | "tencent-json"
    | "tencent-pb"
    | "tucao-xml"
    | "vod-json"
    | "xigua-json"
    | "xigua-pb"
    | "youku-json" => true
    _ => false
  }
}

///|
/// 将导入侧 CLI 参数叠加到可选 binpb 配置并编码为 AdapterImportOptions 二进制。
pub fn encode_import_params(
  component_id : String,
  base_bytes : Bytes,
  params : Array[(String, ParamValue)],
) -> Bytes raise {
  if params.length() == 0 {
    return base_bytes
  }
  let slug = canonical_slug(component_id)
  let proto = @adapter_api.decode_import_options(base_bytes)
  for pair in params {
    let (key, val) = pair
    if accepts_media_id_alias(slug, key) {
      proto.media_id = Some(param_text(val))
    } else if slug == "animeko-sqlite" {
      match key {
        "wal" => proto.wal = Some(param_bytes(val))
        "row_offset" => proto.row_offset = Some(param_uint(key, val))
        "row_limit" => proto.row_limit = Some(param_uint(key, val))
        _ => raise @adapter_api.AdapterError::UnsupportedFeature("组件 \{slug} 不支持导入参数: \{key}")
      }
    } else if slug == "danuni-v2-json" || slug == "danuni-v2-pb" {
      match key {
        "default_domain" => proto.default_domain = Some(param_text(val))
        _ => raise @adapter_api.AdapterError::UnsupportedFeature("组件 \{slug} 不支持导入参数: \{key}")
      }
    } else if slug == "danuni-v3-bundle" {
      match key {
        "validate" => proto.validate = Some(param_bool(key, val))
        "instance_id" => proto.instance_id = Some(param_text(val))
        _ => raise @adapter_api.AdapterError::UnsupportedFeature("组件 \{slug} 不支持导入参数: \{key}")
      }
    } else {
      raise @adapter_api.AdapterError::UnsupportedFeature("组件 \{slug} 不支持导入参数: \{key}")
    }
  }
  let buf : @buffer.Buffer = Buffer()
  proto.write(buf)
  buf.to_bytes()
}

///|
/// 将导出侧 CLI 参数叠加到可选 binpb 配置并编码为目标配置二进制（AssOptions 或 AdapterExportOptions）。
pub fn encode_export_params(
  component_id : String,
  base_bytes : Bytes,
  params : Array[(String, ParamValue)],
) -> Bytes raise {
  if params.length() == 0 {
    return base_bytes
  }
  let slug = canonical_slug(component_id)
  if slug == "generic-ass" {
    let text_params : Array[(String, String)] = []
    for pair in params {
      text_params.push((pair.0, param_text(pair.1)))
    }
    return @dan_any_adapter_generic_ass.encode_ass_params(base_bytes, text_params)
  }
  let proto = @adapter_api.decode_export_options(base_bytes)
  for pair in params {
    let (key, val) = pair
    if supports_embed_mode(slug) && (key == "embed_mode" || key == "embed") {
      proto.embed_mode = Some(param_embed_mode(key, val))
    } else if (slug == "bili-xml" || slug == "bili-pb" || slug == "bili-pb-bstar") &&
      key == "skip_command" {
      proto.skip_command = Some(param_bool(key, val))
    } else if (slug == "danuni-v2-json" || slug == "danuni-v2-pb") &&
      key == "default_domain" {
      proto.default_domain = Some(param_text(val))
    } else if slug == "danuni-v3-bundle" && key == "title" {
      proto.title = Some(param_text(val))
    } else {
      raise @adapter_api.AdapterError::UnsupportedFeature("组件 \{slug} 不支持导出参数: \{key}")
    }
  }
  let buf : @buffer.Buffer = Buffer()
  proto.write(buf)
  buf.to_bytes()
}
