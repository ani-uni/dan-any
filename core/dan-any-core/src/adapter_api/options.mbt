// 通用适配器/转换器配置解码与字段能力校验。

///|
pub fn decode_import_options(
  config : Bytes,
) -> @v3.AdapterImportOptions raise {
  if config.length() == 0 {
    return @v3.AdapterImportOptions::default()
  }
  try @v3.AdapterImportOptions::read(@lib.BytesReader::from_bytes(config)) catch {
    e => raise AdapterError::MalformedInput("AdapterImportOptions 解码失败: \{e}")
  }
}

///|
pub fn decode_export_options(
  config : Bytes,
) -> @v3.AdapterExportOptions raise {
  if config.length() == 0 {
    return @v3.AdapterExportOptions::default()
  }
  try @v3.AdapterExportOptions::read(@lib.BytesReader::from_bytes(config)) catch {
    e => raise AdapterError::MalformedInput("AdapterExportOptions 解码失败: \{e}")
  }
}

///|
/// 校验仅允许 media_id 的导入适配器，返回解析出的可选 media_id。
pub fn decode_media_id_import_option(
  adapter_id : String,
  config : Bytes,
) -> String? raise {
  let opts = decode_import_options(config)
  if opts.wal is Some(_) ||
    opts.row_offset is Some(_) ||
    opts.row_limit is Some(_) ||
    opts.default_domain is Some(_) ||
    opts.validate is Some(_) ||
    opts.instance_id is Some(_) {
    raise AdapterError::UnsupportedFeature(
      "adapter \{adapter_id} only accepts media_id in AdapterImportOptions",
    )
  }
  opts.media_id
}

///|
/// 校验 sqlite 导入选项（wal / row_offset / row_limit）。
pub fn decode_sqlite_import_options(
  adapter_id : String,
  config : Bytes,
) -> (Bytes?, UInt?, UInt?) raise {
  let opts = decode_import_options(config)
  if opts.media_id is Some(_) ||
    opts.default_domain is Some(_) ||
    opts.validate is Some(_) ||
    opts.instance_id is Some(_) {
    raise AdapterError::UnsupportedFeature(
      "adapter \{adapter_id} only accepts wal/row_offset/row_limit in AdapterImportOptions",
    )
  }
  (opts.wal, opts.row_offset, opts.row_limit)
}

///|
/// 校验仅允许 default_domain 的导入适配器。
pub fn decode_default_domain_import_option(
  adapter_id : String,
  config : Bytes,
) -> String? raise {
  let opts = decode_import_options(config)
  if opts.media_id is Some(_) ||
    opts.wal is Some(_) ||
    opts.row_offset is Some(_) ||
    opts.row_limit is Some(_) ||
    opts.validate is Some(_) ||
    opts.instance_id is Some(_) {
    raise AdapterError::UnsupportedFeature(
      "adapter \{adapter_id} only accepts default_domain in AdapterImportOptions",
    )
  }
  opts.default_domain
}

///|
/// 校验 danuni-v3-bundle 导入选项（validate / instance_id）。
pub fn decode_v3_bundle_import_options(
  adapter_id : String,
  config : Bytes,
) -> (Bool?, String?) raise {
  let opts = decode_import_options(config)
  if opts.media_id is Some(_) ||
    opts.wal is Some(_) ||
    opts.row_offset is Some(_) ||
    opts.row_limit is Some(_) ||
    opts.default_domain is Some(_) {
    raise AdapterError::UnsupportedFeature(
      "adapter \{adapter_id} only accepts validate/instance_id in AdapterImportOptions",
    )
  }
  (opts.validate, opts.instance_id)
}

///|
/// 转换器导出内嵌策略。
#derive(Eq, Debug)
pub(all) enum ExportEmbedPolicy {
  Embed
  Lossy
  Pure
}

///|
fn decode_embed_policy(
  transformer_id : String,
  mode : @v3.ExportEmbedMode?,
) -> ExportEmbedPolicy? raise {
  match mode {
    Some(@v3.ExportEmbedMode::EXPORT_EMBED_MODE_EMBED) =>
      Some(ExportEmbedPolicy::Embed)
    Some(@v3.ExportEmbedMode::EXPORT_EMBED_MODE_LOSSY) =>
      Some(ExportEmbedPolicy::Lossy)
    Some(@v3.ExportEmbedMode::EXPORT_EMBED_MODE_NONE) =>
      Some(ExportEmbedPolicy::Pure)
    Some(_) =>
      raise AdapterError::MalformedInput(
        "transformer \{transformer_id}: invalid embed_mode",
      )
    None => None
  }
}

///|
/// 校验仅允许 embed_mode 的平台转换器。
pub fn decode_embed_policy_export_option(
  transformer_id : String,
  config : Bytes,
) -> ExportEmbedPolicy? raise {
  let opts = decode_export_options(config)
  if opts.skip_command is Some(_) ||
    opts.default_domain is Some(_) ||
    opts.title is Some(_) ||
    opts.bili_xml_legacy_p8 is Some(_) ||
    opts.ddplay_emit_color_v2 is Some(_) {
    raise AdapterError::UnsupportedFeature(
      "transformer \{transformer_id} only accepts embed_mode in AdapterExportOptions",
    )
  }
  decode_embed_policy(transformer_id, opts.embed_mode)
}

///|
/// 校验 bili 系列转换器选项（embed_mode / skip_command）。
pub fn decode_bili_export_options(
  transformer_id : String,
  config : Bytes,
) -> (ExportEmbedPolicy?, Bool?) raise {
  let opts = decode_export_options(config)
  if opts.default_domain is Some(_) ||
    opts.title is Some(_) ||
    opts.bili_xml_legacy_p8 is Some(_) ||
    opts.ddplay_emit_color_v2 is Some(_) {
    raise AdapterError::UnsupportedFeature(
      "transformer \{transformer_id} only accepts embed_mode/skip_command in AdapterExportOptions",
    )
  }
  (decode_embed_policy(transformer_id, opts.embed_mode), opts.skip_command)
}

///|
/// 校验 bili-xml 转换器选项（embed_mode / skip_command / bili_xml_legacy_p8）。
pub fn decode_bili_xml_export_options(
  transformer_id : String,
  config : Bytes,
) -> (ExportEmbedPolicy?, Bool?, Bool?) raise {
  let opts = decode_export_options(config)
  if opts.default_domain is Some(_) ||
    opts.title is Some(_) ||
    opts.ddplay_emit_color_v2 is Some(_) {
    raise AdapterError::UnsupportedFeature(
      "transformer \{transformer_id} only accepts embed_mode/skip_command/bili_xml_legacy_p8 in AdapterExportOptions",
    )
  }
  (
    decode_embed_policy(transformer_id, opts.embed_mode),
    opts.skip_command,
    opts.bili_xml_legacy_p8,
  )
}

///|
/// 校验 ddplay-json 转换器选项（embed_mode / ddplay_emit_color_v2）。
pub fn decode_ddplay_export_options(
  transformer_id : String,
  config : Bytes,
) -> (ExportEmbedPolicy?, Bool?) raise {
  let opts = decode_export_options(config)
  if opts.skip_command is Some(_) ||
    opts.default_domain is Some(_) ||
    opts.title is Some(_) ||
    opts.bili_xml_legacy_p8 is Some(_) {
    raise AdapterError::UnsupportedFeature(
      "transformer \{transformer_id} only accepts embed_mode/ddplay_emit_color_v2 in AdapterExportOptions",
    )
  }
  (
    decode_embed_policy(transformer_id, opts.embed_mode),
    opts.ddplay_emit_color_v2,
  )
}

///|
/// 校验仅允许 default_domain 的导出转换器。
pub fn decode_default_domain_export_option(
  transformer_id : String,
  config : Bytes,
) -> String? raise {
  let opts = decode_export_options(config)
  if opts.embed_mode is Some(_) ||
    opts.skip_command is Some(_) ||
    opts.title is Some(_) ||
    opts.bili_xml_legacy_p8 is Some(_) ||
    opts.ddplay_emit_color_v2 is Some(_) {
    raise AdapterError::UnsupportedFeature(
      "transformer \{transformer_id} only accepts default_domain in AdapterExportOptions",
    )
  }
  opts.default_domain
}

///|
/// 校验仅允许 title 的导出转换器（danuni-v3-bundle）。
pub fn decode_title_export_option(
  transformer_id : String,
  config : Bytes,
) -> String? raise {
  let opts = decode_export_options(config)
  if opts.embed_mode is Some(_) ||
    opts.skip_command is Some(_) ||
    opts.default_domain is Some(_) ||
    opts.bili_xml_legacy_p8 is Some(_) ||
    opts.ddplay_emit_color_v2 is Some(_) {
    raise AdapterError::UnsupportedFeature(
      "transformer \{transformer_id} only accepts title in AdapterExportOptions",
    )
  }
  opts.title
}
