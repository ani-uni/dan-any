// 全体内置 adapter/transformer 注册表。CLI 静态链接此模块。

///| 构造包含全体内置实现的注册表。
pub fn make_registry() -> @adapter_api.Registry {
  let reg = @adapter_api.Registry::new()
  reg.register(@dan_any_adapter_5dm_json.FiveDmJsonAdapter::new())
  reg.register_transformer(@dan_any_adapter_5dm_json.FiveDmJsonTransformer::new())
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
  reg.register(@dan_any_adapter_dongmanguo_json.DongmanguoJsonAdapter::new())
  reg.register_transformer(@dan_any_adapter_dongmanguo_json.DongmanguoJsonTransformer::new())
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
  reg.register(@dan_any_adapter_jiongciyuan_json.JiongciyuanJsonAdapter::new())
  reg.register_transformer(@dan_any_adapter_jiongciyuan_json.JiongciyuanJsonTransformer::new())
  reg.register(@dan_any_adapter_lanerc_json.LanercJsonAdapter::new())
  reg.register_transformer(@dan_any_adapter_lanerc_json.LanercJsonTransformer::new())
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
  reg.register(@dan_any_adapter_generic_delimited.DelimitedAdapter::new())
  reg.register_transformer(@dan_any_adapter_generic_delimited.DelimitedTransformer::new())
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
  register_native_downgrades(reg)
  register_weight_formulas(reg)
  reg
}

///| 汇总各适配器包导出的 native 降级函数（同 platform 多载体共享同一实现）。
pub fn register_native_downgrades(reg : @adapter_api.Registry) -> Unit {
  reg.register_native_downgrade(
    @dan_any_adapter_bili_xml.DOWNGRADE_PLATFORM,
    @dan_any_adapter_bili_xml.downgrade_native,
  )
  reg.register_native_downgrade(
    @dan_any_adapter_bili_pb.DOWNGRADE_PLATFORM,
    @dan_any_adapter_bili_pb.downgrade_native,
  )
  reg.register_native_downgrade(
    @dan_any_adapter_bili_pb_bstar.DOWNGRADE_PLATFORM,
    @dan_any_adapter_bili_pb_bstar.downgrade_native,
  )
  reg.register_native_downgrade(
    @dan_any_adapter_bili_json_up.DOWNGRADE_PLATFORM,
    @dan_any_adapter_bili_json_up.downgrade_native,
  )
  reg.register_native_downgrade(
    @dan_any_adapter_bili_pb_command.DOWNGRADE_PLATFORM,
    @dan_any_adapter_bili_pb_command.downgrade_native,
  )
  reg.register_native_downgrade(
    @dan_any_adapter_iqiyi_xml.DOWNGRADE_PLATFORM,
    @dan_any_adapter_iqiyi_xml.downgrade_native,
  )
  reg.register_native_downgrade(
    @dan_any_adapter_iqiyi_pb.DOWNGRADE_PLATFORM,
    @dan_any_adapter_iqiyi_pb.downgrade_native,
  )
  reg.register_native_downgrade(
    @dan_any_adapter_mgtv_json.DOWNGRADE_PLATFORM,
    @dan_any_adapter_mgtv_json.downgrade_native,
  )
  reg.register_native_downgrade(
    @dan_any_adapter_youku_json.DOWNGRADE_PLATFORM,
    @dan_any_adapter_youku_json.downgrade_native,
  )
  reg.register_native_downgrade(
    @dan_any_adapter_dongmanguo_json.DOWNGRADE_PLATFORM,
    @dan_any_adapter_dongmanguo_json.downgrade_native,
  )
  reg.register_native_downgrade(
    @dan_any_adapter_artplayer_json.DOWNGRADE_PLATFORM,
    @dan_any_adapter_artplayer_json.downgrade_native,
  )
  reg.register_native_downgrade(
    @dan_any_adapter_danuni_v2_json.DOWNGRADE_PLATFORM,
    @dan_any_adapter_danuni_v2_json.downgrade_native,
  )
  reg.register_native_downgrade(
    @dan_any_adapter_danuni_v2_pb.DOWNGRADE_PLATFORM,
    @dan_any_adapter_danuni_v2_pb.downgrade_native,
  )
  reg.register_native_downgrade(
    @dan_any_adapter_tucao_xml.DOWNGRADE_PLATFORM,
    @dan_any_adapter_tucao_xml.downgrade_native,
  )
  reg.register_native_downgrade(
    @dan_any_adapter_ddplay_json.DOWNGRADE_PLATFORM,
    @dan_any_adapter_ddplay_json.downgrade_native,
  )
}

///| 内置支持 native 降级的平台列表（不构造完整适配器实例，利于 DCE）。
pub fn native_downgrade_platforms() -> Array[String] {
  [
    @dan_any_adapter_bili_pb.DOWNGRADE_PLATFORM,
    @dan_any_adapter_iqiyi_pb.DOWNGRADE_PLATFORM,
    @dan_any_adapter_mgtv_json.DOWNGRADE_PLATFORM,
    @dan_any_adapter_youku_json.DOWNGRADE_PLATFORM,
    @dan_any_adapter_dongmanguo_json.DOWNGRADE_PLATFORM,
    @dan_any_adapter_artplayer_json.DOWNGRADE_PLATFORM,
    @dan_any_adapter_danuni_v2_json.DOWNGRADE_PLATFORM,
    @dan_any_adapter_tucao_xml.DOWNGRADE_PLATFORM,
    @dan_any_adapter_ddplay_json.DOWNGRADE_PLATFORM,
  ]
}

///| 按 platform 查找内置降级函数（不构造完整适配器实例，利于 DCE）。
pub fn native_downgrade_lookup(
  platform : String,
) -> @adapter_api.NativeDowngradeFn? {
  if platform == @dan_any_adapter_bili_pb.DOWNGRADE_PLATFORM {
    Some(@dan_any_adapter_bili_pb.downgrade_native)
  } else if platform == @dan_any_adapter_iqiyi_pb.DOWNGRADE_PLATFORM {
    Some(@dan_any_adapter_iqiyi_pb.downgrade_native)
  } else if platform == @dan_any_adapter_mgtv_json.DOWNGRADE_PLATFORM {
    Some(@dan_any_adapter_mgtv_json.downgrade_native)
  } else if platform == @dan_any_adapter_youku_json.DOWNGRADE_PLATFORM {
    Some(@dan_any_adapter_youku_json.downgrade_native)
  } else if platform == @dan_any_adapter_dongmanguo_json.DOWNGRADE_PLATFORM {
    Some(@dan_any_adapter_dongmanguo_json.downgrade_native)
  } else if platform == @dan_any_adapter_artplayer_json.DOWNGRADE_PLATFORM {
    Some(@dan_any_adapter_artplayer_json.downgrade_native)
  } else if platform == @dan_any_adapter_danuni_v2_json.DOWNGRADE_PLATFORM {
    Some(@dan_any_adapter_danuni_v2_json.downgrade_native)
  } else if platform == @dan_any_adapter_tucao_xml.DOWNGRADE_PLATFORM {
    Some(@dan_any_adapter_tucao_xml.downgrade_native)
  } else if platform == @dan_any_adapter_ddplay_json.DOWNGRADE_PLATFORM {
    Some(@dan_any_adapter_ddplay_json.downgrade_native)
  } else {
    None
  }
}

///| 跨模块批量二进制调用总打包表中的平台降级函数。
pub fn native_downgrade_call_bytes(
  platform : String,
  input : Bytes,
) -> Bytes {
  match native_downgrade_lookup(platform) {
    Some(f) => @adapter_api.call_downgrade_batch_bytes(f, input)
    None => Bytes::make(0, b'\x00')
  }
}

///| 汇总各适配器包导出的默认权重公式与点赞计数字段（同 platform 多载体共享同一声明）。
pub fn register_weight_formulas(reg : @adapter_api.Registry) -> Unit {
  for p in weight_formula_profiles() {
    reg.register_weight_formula(p.platform, p)
  }
}

///| 内置支持默认权重公式/点赞提取的全部平台配置列表（不构造完整适配器实例，利于 DCE）。
pub fn weight_formula_profiles() -> Array[@adapter_api.WeightFormulaProfile] {
  [
    @dan_any_adapter_danuni_v2_json.weight_formula_profile(),
    @dan_any_adapter_bili_pb.weight_formula_profile(),
    @dan_any_adapter_iqiyi_pb.weight_formula_profile(),
    @dan_any_adapter_maiduidui_json.weight_formula_profile(),
    @dan_any_adapter_youku_json.weight_formula_profile(),
    @dan_any_adapter_mgtv_json.weight_formula_profile(),
    @dan_any_adapter_renren_json.weight_formula_profile(),
    @dan_any_adapter_hanjutv_json.weight_formula_profile(),
    @dan_any_adapter_aiyifan_json.weight_formula_profile(),
    @dan_any_adapter_migu_json.weight_formula_profile(),
    @dan_any_adapter_sohu_json.weight_formula_profile(),
    @dan_any_adapter_hongguo_json.weight_formula_profile(),
    @dan_any_adapter_xigua_pb.weight_formula_profile(),
    @dan_any_adapter_tencent_pb.weight_formula_profile(),
  ]
}

///| 内置支持默认权重公式/点赞提取的平台名列表（不构造完整适配器实例，利于 DCE）。
pub fn weight_formula_platforms() -> Array[String] {
  weight_formula_profiles().map(fn(p) { p.platform })
}

///| 按 platform 查找内置权重公式与点赞配置（不构造完整适配器实例，利于 DCE）。
pub fn weight_formula_lookup(
  platform : String,
) -> @adapter_api.WeightFormulaProfile? {
  for p in weight_formula_profiles() {
    if p.platform == platform {
      return Some(p)
    }
  }
  None
}

///| 跨模块二进制查询单平台权重配置（PlatformWeightSpec 编码字节）。
pub fn weight_formula_profile_bytes(platform : String) -> Bytes {
  match weight_formula_lookup(platform) {
    Some(p) => @adapter_api.encode_weight_formula_profile(p)
    None => Bytes::make(0, b'\x00')
  }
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
    "none" | "pure" | "2" => @v3.ExportEmbedMode::EXPORT_EMBED_MODE_NONE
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
      "5dm-json"
      | "aiyifan-json"
      | "animeko-json"
      | "artplayer-json"
      | "baha-json"
      | "bili-pb-bstar"
      | "ddplay-json"
      | "dongmanguo-json"
      | "dplayer-json"
      | "generic-delimited"
      | "hanjutv-json"
      | "hongguo-json"
      | "iqiyi-pb"
      | "iqiyi-xml"
      | "jiongciyuan-json"
      | "lanerc-json"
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
    "5dm-json"
    | "aiyifan-json"
    | "animeko-json"
    | "artplayer-json"
    | "baha-json"
    | "bili-pb"
    | "bili-pb-bstar"
    | "bili-xml"
    | "ddplay-json"
    | "dongmanguo-json"
    | "dplayer-json"
    | "hanjutv-json"
    | "hongguo-json"
    | "iqiyi-pb"
    | "iqiyi-xml"
    | "jiongciyuan-json"
    | "lanerc-json"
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
    if key == "allow_lossy_reimport" {
      proto.allow_lossy_reimport = Some(param_bool(key, val))
    } else if accepts_media_id_alias(slug, key) {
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
    } else if supports_embed_mode(slug) && key == "lossy_marker" {
      proto.lossy_marker = Some(param_bool(key, val))
    } else if (slug == "bili-xml" || slug == "bili-pb" || slug == "bili-pb-bstar") &&
      key == "skip_command" {
      proto.skip_command = Some(param_bool(key, val))
    } else if slug == "bili-xml" && key == "bili_xml_legacy_p8" {
      proto.bili_xml_legacy_p8 = Some(param_bool(key, val))
    } else if slug == "ddplay-json" && key == "ddplay_emit_color_v2" {
      proto.ddplay_emit_color_v2 = Some(param_bool(key, val))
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

///|
fn media_id_aliases(slug : String) -> Array[String] {
  match slug {
    "ddplay-json" => ["episode_id", "epid"]
    "artplayer-json" | "dplayer-json" | "tucao-xml" => ["player_id"]
    "iqiyi-xml" | "iqiyi-pb" => ["tvid"]
    "hanjutv-json" => ["pid"]
    "tencent-json" | "tencent-pb" | "sohu-json" => ["vid"]
    "baha-json" => ["sn"]
    _ => []
  }
}

///|
fn ass_export_fields() -> Array[String] {
  [
    "play_res_x",
    "play_res_y",
    "font_name",
    "base_font_size",
    "scroll_time_ms",
    "fix_time_ms",
    "bottom_reserve_px",
    "max_delay_ms",
    "width_scale",
    "include_raw",
    "outline",
    "shadow",
    "bold",
    "opacity",
    "line_gap",
    "side_margin",
    "drop_overflow",
    "font_size_mode",
    "override_opacity",
    "override_bold",
    "scroll_area",
    "reference_height",
  ]
}

///|
fn option_capability_json(
  schema : String,
  fields : Array[String],
  aliases : Array[(String, Array[String])],
) -> @json.Json {
  let pairs : Array[(String, @json.Json)] = [
    ("schema", @json.Json::string(schema)),
    ("fields", @json.Json::array(fields.map(fn(f) { @json.Json::string(f) }))),
  ]
  if aliases.length() > 0 {
    let alias_pairs : Array[(String, @json.Json)] = []
    for pair in aliases {
      alias_pairs.push((
        pair.0,
        @json.Json::array(pair.1.map(fn(a) { @json.Json::string(a) })),
      ))
    }
    pairs.push(("aliases", @json_ext.jobj(alias_pairs)))
  }
  @json_ext.jobj(pairs)
}

///|
fn import_capability_json(slug : String) -> @json.Json {
  if accepts_media_id_alias(slug, "media_id") {
    let aliases = media_id_aliases(slug)
    let alias_entries : Array[(String, Array[String])] = if aliases.length() > 0 {
      [("media_id", aliases)]
    } else {
      []
    }
    return option_capability_json(
      "dan_any.v3.AdapterImportOptions",
      ["media_id"],
      alias_entries,
    )
  }
  match slug {
    "animeko-sqlite" =>
      option_capability_json(
        "dan_any.v3.AdapterImportOptions",
        ["wal", "row_offset", "row_limit"],
        [],
      )
    "danuni-v2-json" | "danuni-v2-pb" =>
      option_capability_json(
        "dan_any.v3.AdapterImportOptions",
        ["default_domain"],
        [],
      )
    "danuni-v3-bundle" =>
      option_capability_json(
        "dan_any.v3.AdapterImportOptions",
        ["validate", "instance_id"],
        [],
      )
    _ => option_capability_json("", [], [])
  }
}

///|
fn export_capability_json(slug : String, can_export : Bool) -> @json.Json {
  if !can_export {
    return option_capability_json("", [], [])
  }
  if slug == "generic-ass" {
    return option_capability_json(
      "dan_any.v3.AssOptions",
      ass_export_fields(),
      [],
    )
  }
  if slug == "bili-xml" {
    return option_capability_json(
      "dan_any.v3.AdapterExportOptions",
      ["embed_mode", "skip_command", "bili_xml_legacy_p8"],
      [("embed_mode", ["embed"])],
    )
  }
  if slug == "bili-pb" || slug == "bili-pb-bstar" {
    return option_capability_json(
      "dan_any.v3.AdapterExportOptions",
      ["embed_mode", "skip_command"],
      [("embed_mode", ["embed"])],
    )
  }
  if slug == "ddplay-json" {
    return option_capability_json(
      "dan_any.v3.AdapterExportOptions",
      ["embed_mode", "ddplay_emit_color_v2"],
      [("embed_mode", ["embed"])],
    )
  }
  if supports_embed_mode(slug) {
    return option_capability_json(
      "dan_any.v3.AdapterExportOptions",
      ["embed_mode"],
      [("embed_mode", ["embed"])],
    )
  }
  match slug {
    "danuni-v2-json" | "danuni-v2-pb" =>
      option_capability_json(
        "dan_any.v3.AdapterExportOptions",
        ["default_domain"],
        [],
      )
    "danuni-v3-bundle" =>
      option_capability_json(
        "dan_any.v3.AdapterExportOptions",
        ["title"],
        [],
      )
    _ => option_capability_json("", [], [])
  }
}

///|
/// 全部内置适配器的自描述能力清单 JSON（供 CLI `adapter --list` 与 check-exports 校验共用）。
pub fn adapter_capabilities_json() -> String {
  let reg = make_registry()
  let items : Array[@json.Json] = []
  for info in reg.list() {
    let slug = canonical_slug(info.id)
    let transformer_id = "dan_any.transformer." + slug
    let can_export = reg.get_transformer(transformer_id) is Some(_)
    items.push(@json_ext.jobj([
      ("id", @json.Json::string(info.id)),
      ("platform", @json.Json::string(info.platform)),
      ("carrier", @json.Json::string(info.carrier)),
      ("format", @json.Json::string(info.format_string())),
      ("can_export", @json.Json::boolean(can_export)),
      ("import_options", import_capability_json(slug)),
      ("export_options", export_capability_json(slug, can_export)),
    ]))
  }
  @json.Json::array(items).stringify()
}
