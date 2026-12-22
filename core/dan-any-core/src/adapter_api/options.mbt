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
/// 是否为准许重导入有损产物（仅 allow_lossy_reimport == Some(true)）。
pub fn decode_allow_lossy_reimport(config : Bytes) -> Bool {
  if config.length() == 0 {
    return false
  }
  let opts : @v3.AdapterImportOptions = try {
    @v3.AdapterImportOptions::read(@lib.BytesReader::from_bytes(config))
  } catch {
    _ => return false
  }
  opts.allow_lossy_reimport == Some(true)
}

///|
/// 字节是否与 AdapterExportOptions 的字段号/线型完全一致（排除 AssOptions 等其它配置消息）。
fn is_export_options_wire(config : Bytes) -> Bool {
  let reader = @lib.LimitedReader::LimitedReader(
    @lib.BytesReader::from_bytes(config),
  )
  let mut compatible = true
  try {
    while (reader |> @lib.read_next_message_field())
    is Some((field, wire)) {
      let accepted = match (field, wire) {
        (1, @lib.WIRE_TYPE_VARINT) => (reader |> @lib.read_uint64()) <= 2UL
        (2, @lib.WIRE_TYPE_VARINT) |
        (5, @lib.WIRE_TYPE_VARINT) |
        (6, @lib.WIRE_TYPE_VARINT) |
        (7, @lib.WIRE_TYPE_VARINT) => (reader |> @lib.read_uint64()) <= 1UL
        (3, @lib.WIRE_TYPE_LENGTH_DELIMITED) |
        (4, @lib.WIRE_TYPE_LENGTH_DELIMITED) => {
          reader |> @lib.skip_message_field_by_number(field, wire)
          true
        }
        _ => false
      }
      if !accepted {
        compatible = false
        break
      }
    }
  } catch {
    _ => compatible = false
  }
  compatible
}

///|
/// 解码 AdapterExportOptions 的 (embed_mode, lossy_marker)；空配置或其它配置消息返回 (None, None)。
pub fn decode_lossy_marker_option(
  config : Bytes,
) -> (ExportEmbedPolicy?, Bool?) {
  if config.length() == 0 || !is_export_options_wire(config) {
    return (None, None)
  }
  let opts : @v3.AdapterExportOptions = try {
    decode_export_options(config)
  } catch {
    _ => return (None, None)
  }
  let policy : ExportEmbedPolicy? = try {
    decode_embed_policy("", opts.embed_mode)
  } catch {
    _ => return (None, None)
  }
  (policy, opts.lossy_marker)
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
