// 直接转换器：输入字节 → 输入 adapter（自动/平台/指定/组内）→ DanmakuBundle → 指定输出 adapter。
//
// 输入选择语义：
// - Auto：全量检测后取排序首位（置信度降序、同分 adapter_id 升序）；
// - PlatformAuto：只在 platform_hint 命中的 adapter 中检测；
// - Explicit：直接指定 adapter id，不做预检测（parse_for 仍会做格式校验）；
// - GroupAuto：只在给定 adapter 组内检测，保留组内顺序（前序优先）。
// 输出必须是已注册的 transformer；调用方传 adapter id 时按
// `dan_any.adapter.<slug>` → `dan_any.transformer.<slug>` 解析。

///| 输入 adapter 选择方式
#derive(Eq, Debug)
pub(all) enum InputAdapterSelection {
  Auto
  PlatformAuto(String)
  Explicit(String)
  GroupAuto(Array[String])
}

///| 转换失败原因
#derive(Eq, Debug)
pub(all) suberror ConvertError {
  NoInputAdapter(String)
  InputAdapterNotFound(String)
  OutputAdapterNotFound(String)
  InputDecodeFailed(String)
  OutputEncodeFailed(String)
}

///| 可读错误信息（CLI/宿主展示）
pub fn ConvertError::message(self : ConvertError) -> String {
  match self {
    NoInputAdapter(msg) => "未找到输入 adapter: \{msg}"
    InputAdapterNotFound(id) => "输入 adapter 未注册: \{id}"
    OutputAdapterNotFound(id) => "输出 adapter 未注册: \{id}"
    InputDecodeFailed(msg) => "输入转换失败: \{msg}"
    OutputEncodeFailed(msg) => "输出转换失败: \{msg}"
  }
}

///| 转换结果（输出字节 + 实际选用的输入/输出 adapter 信息）
pub(all) struct ConvertResult {
  bytes : Bytes
  input_adapter_id : String
  input_format : String
  output_transformer_id : String
  output_format : String
}

///| 取检测结果首位；失败转为 ConvertError
fn first_candidate(result : @parserproto.DetectResult) -> @parserproto.FormatCandidate raise ConvertError {
  match result.error {
    Some(e) => raise ConvertError::NoInputAdapter(e)
    None => ()
  }
  if result.candidates.length() == 0 {
    raise ConvertError::NoInputAdapter("未找到匹配的输入 adapter")
  }
  result.candidates[0]
}

///| 选择输入 adapter
pub fn select_input_adapter(
  bytes : Bytes,
  selection : InputAdapterSelection,
  registry : @adapter_api.Registry,
  options : @parserproto.DetectOptions,
) -> @parserproto.FormatCandidate raise ConvertError {
  match selection {
    InputAdapterSelection::Auto => {
      // 尊重调用方在 detect_options 中显式给出的 platform_hint；未给出时全量扫描。
      first_candidate(@parser.detect_all(bytes, registry, options))
    }
    InputAdapterSelection::PlatformAuto(platform) => {
      let opts : @parserproto.DetectOptions = { ..options, platform_hint: Some(platform) }
      first_candidate(@parser.detect_all(bytes, registry, opts))
    }
    InputAdapterSelection::Explicit(id) => {
      let adapter = match registry.get(id) {
        Some(a) => a
        None => raise ConvertError::InputAdapterNotFound(id)
      }
      let info = adapter.info()
      {
        adapter_id: info.id,
        format: info.format_string(),
        platform: info.platform,
        confidence: 1.0,
        codec: options.codec_hint,
        evidence: "调用方指定",
      }
    }
    InputAdapterSelection::GroupAuto(ids) => {
      if ids.length() == 0 {
        raise ConvertError::NoInputAdapter("组内 adapter 列表为空")
      }
      for id in ids {
        if registry.get(id) is None {
          raise ConvertError::InputAdapterNotFound(id)
        }
      }
      let result = @parser.detect_group(bytes, ids, registry, options)
      first_candidate(result)
    }
  }
}

///| 解析输出 transformer：支持 adapter id、transformer id 与裸 slug
pub fn resolve_transformer(
  output_id : String,
  registry : @adapter_api.Registry,
) -> &@adapter_api.DanmakuTransformer raise ConvertError {
  let candidates : Array[String] = [output_id]
  if output_id.has_prefix("dan_any.adapter.") {
    candidates.push("dan_any.transformer." + output_id[16:].to_owned())
  } else if !output_id.has_prefix("dan_any.transformer.") {
    candidates.push("dan_any.transformer." + output_id)
  }
  for id in candidates {
    match registry.get_transformer(id) {
      Some(t) => return t
      None => ()
    }
  }
  raise ConvertError::OutputAdapterNotFound(output_id)
}

///| 从 DanmakuBundle 的来源信息推断输出 transformer（CLI `export` 未指定 --adapter 时的 auto）。
///| 优先用 OriginRecord.adapter_id；缺失时用 format（点转连字符）作 slug。
pub fn infer_transformer(
  batch : @v3.DanmakuBundle,
  registry : @adapter_api.Registry,
) -> &@adapter_api.DanmakuTransformer raise ConvertError {
  for meta in batch.origin_metas {
    let ids : Array[String] = []
    if meta.adapter_id != "" {
      ids.push(meta.adapter_id)
    }
    if meta.format != "" {
      let slug = meta.format.replace(old=".", new="-")
      ids.push("dan_any.adapter." + slug)
      ids.push(slug)
    }
    for id in ids {
      let found : Result[&@adapter_api.DanmakuTransformer, ConvertError] = try Ok(
        resolve_transformer(id, registry),
      ) catch {
        e => Err(e)
      }
      match found {
        Ok(t) => return t
        Err(_) => ()
      }
    }
  }
  raise ConvertError::OutputAdapterNotFound("auto（DanmakuBundle 无可用来源信息）")
}

///| 直接转换：选择输入 adapter → 导入 → 指定输出 adapter 导出
pub fn convert(
  bytes : Bytes,
  selection : InputAdapterSelection,
  output_adapter_id : String,
  registry : @adapter_api.Registry,
  idp : &@identity.RecordIdProvider,
  options : @parserproto.DetectOptions,
  import_config~ : Bytes = Bytes::make(0, b'\x00'),
  export_config~ : Bytes = Bytes::make(0, b'\x00'),
) -> ConvertResult raise ConvertError {
  let chosen = select_input_adapter(bytes, selection, registry, options)
  // 唯一导入路径：ImportSession（Whole），与 importBatch/CLI import 共享。
  let import_options : @import_session.ImportOptions = {
    ..@import_session.ImportOptions::new(chosen.adapter_id),
    source_hint: options.source_hint,
    codec_hint: options.codec_hint,
    total_bytes: bytes.length().to_int64(),
    attachment: @import_session.ImportAttachmentPolicy::Original,
    // 真实创建时间仅用于业务时间语义，不参与 record ID。
    created_at_ms: @env.now().reinterpret_as_int64(),
    // record ID 种子来自调用方注入的 provider：CLI 有 --seed 时用显式值，
    // 否则由输入文件哈希派生后经 provider 注入。同一 seed 跨多次 convert 稳定。
    seed: idp.seed(),
    adapter_config: import_config,
  }
  let session = @import_session.ImportSession::new(import_options)
  session.push(bytes)
  session.finish(registry)
  match session.peek_error() {
    Some(e) => raise ConvertError::InputDecodeFailed(e)
    None => ()
  }
  let encoded = session.pull(0)
  let batch = try @v3.DanmakuBundle::read(@lib.BytesReader::from_bytes(encoded)) catch {
    e => raise ConvertError::InputDecodeFailed(e.to_string())
  }
  let transformer = resolve_transformer(output_adapter_id, registry)
  let batch = @dan_any.attach_lossy_marker_if_needed(
    batch,
    @adapter_api.DanmakuTransformer::info(transformer),
    export_config,
  )
  let output = try @adapter_api.DanmakuTransformer::export_bytes_with_config(
    transformer,
    batch,
    export_config,
  ) catch {
    e => raise ConvertError::OutputEncodeFailed(e.to_string())
  }
  let info = @adapter_api.DanmakuTransformer::info(transformer)
  {
    bytes: output,
    input_adapter_id: chosen.adapter_id,
    input_format: chosen.format,
    output_transformer_id: info.id,
    output_format: info.format_string(),
  }
}
