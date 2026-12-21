// DanUni v3 原生适配器：DanmakuBundle ↔ DanmakuBundle 直通。
// v3 bundle 即 dan_any.v3 交换容器；导入时逐条语义验证（计划 §6.1）。

///|
pub const DANUNI_V3_ID : String = "dan_any.adapter.danuni-v3-bundle"

///|
const V3_ADAPTER_VERSION : String = "0.1.0"

///|
#derive(Eq)
pub struct DanuniV3BundleAdapter {
  /// 是否对导入的记录强制执行语义验证（默认 true）
  validate : Bool
  /// 联邦场景自身实例标识（写入 dan_any.instance_id 标准扩展）
  instance_id : String?
}

///|
pub fn DanuniV3BundleAdapter::new() -> Self {
  { validate: true, instance_id: None, }
}

///|
/// 带自身实例标识的构造器：导入时为每个 origin 幂等写入 dan_any.instance_id。
pub fn DanuniV3BundleAdapter::new_with_instance_id(instance_id : String) -> Self {
  { validate: true, instance_id: Some(instance_id), }
}

///|
pub impl @adapter_api.DanmakuAdapter for DanuniV3BundleAdapter with fn info(
  self,
) {
  ignore(self)
  { id: DANUNI_V3_ID, version: V3_ADAPTER_VERSION, platform: "danuni", carrier: "bundle", format_version: Some("v3"), source: None, }
}

///|
/// 检测：整体解码成功即候选
pub impl @adapter_api.DanmakuAdapter for DanuniV3BundleAdapter with fn detect(
  self,
  bytes : Bytes,
) -> Bool {
  ignore(self)
  let r : Result[Bool, Error] = Ok(
    match @v3.DanmakuBundle::read(@lib.BytesReader::from_bytes(bytes)) {
      // 空字节/无关字节也会解码成全默认 bundle → 要求正向证据：
      // 有效的 format_version=1，或任一非空集合。
      b =>
        match b.header {
          Some(h) if h.format_version == 1U => true
          _ =>
            b.records.length() > 0 || b.origins.length() > 0 ||
            b.origin_links.length() > 0 || b.attachments.length() > 0 ||
            b.weight_signals.length() > 0
        }
    },
  ) catch {
    _ => Ok(false)
  }
  match r {
    Ok(v) => v
    Err(_) => false
  }
}

///|
pub impl @adapter_api.DanmakuAdapter for DanuniV3BundleAdapter with fn import_bytes(
  self,
  bytes : Bytes,
  _idp : &@identity.RecordIdProvider,
) -> @v3.DanmakuBundle raise {
  let bundle = @v3.DanmakuBundle::read(@lib.BytesReader::from_bytes(bytes))
  // 未发布阶段只接受当前格式版本；不做未来/旧版本的静默兼容。
  match bundle.header {
    Some(h) =>
      if h.format_version != 1U {
        raise @adapter_api.AdapterError::UnsupportedFeature(
          "不支持的 DanmakuBundle format_version=\{h.format_version}（当前仅 1）",
        )
      }
    None => ()
  }
  if self.validate {
    @progress.begin_import_batch(bundle.records.length())
    for r in bundle.records {
      @progress.report_advance()
      let issues = @validation.validate_record(r)
      if issues.length() > 0 {
        raise @adapter_api.AdapterError::MalformedInput(
          "record \{r.id} 验证失败: \{issues[0].code}@\{issues[0].path}",
        )
      }
    }
    @progress.finish_import_batch()
  }
  // v3 bundle 直通：仅对已有可靠来源 ID 的 origin 补原生 platform_id（幂等）。
  for o in bundle.origins {
    match o.source_danmaku {
      Some(d) if d.id != "" && o.platform_id.is_empty() =>
        o.platform_id = d.id
      _ => ()
    }
  }
  // 联邦自身实例标识优先挂在共享 OriginMeta.extensions 上（幂等：已有不覆盖）；
  // 对 origin_metas 为空或 meta_index 越界的 origin 回退挂到记录级 extensions。
  match self.instance_id {
    Some(id) if !id.is_empty() => {
      for m in bundle.origin_metas {
        let mut has_instance_id = false
        for e in m.extensions {
          if e.payload_type == @json_ext.INSTANCE_ID_EXT_TYPE {
            has_instance_id = true
            break
          }
        }
        if !has_instance_id {
          m.extensions.push(@json_ext.make_instance_id_ext(m.platform, id))
        }
      }
      for o in bundle.origins {
        if @json_ext.origin_meta(bundle.origin_metas, o) is None &&
          @json_ext.read_instance_id(o) is None {
          o.extensions.push(@json_ext.make_instance_id_ext("danuni", id))
        }
      }
    }
    _ => ()
  }
  bundle
}

///|
#derive(Eq)
pub struct DanuniV3BundleTransformer {
  /// 导出 bundle 的标题（可选）
  title : String?
}

///|
pub fn DanuniV3BundleTransformer::new() -> Self {
  { title: None, }
}

///|
pub impl @adapter_api.DanmakuTransformer for DanuniV3BundleTransformer with fn info(
  self,
) {
  ignore(self)
  {
    id: "dan_any.transformer.danuni-v3-bundle",
    version: V3_ADAPTER_VERSION,
    platform: "danuni", carrier: "bundle", format_version: Some("v3"), source: None,
  }
}

///|
pub impl @adapter_api.DanmakuTransformer for DanuniV3BundleTransformer with fn export_bytes(
  self,
  batch : @v3.DanmakuBundle,
) -> Bytes raise {
  let header : @v3.BundleHeader = match batch.header {
    Some(h) => {
      let title = match self.title {
        Some(t) => Some(t)
        None => h.title
      }
      { format_version: 1U, title }
    }
    None => { format_version: 1U, title: self.title }
  }
  let bundle : @v3.DanmakuBundle = {
    ..batch,
    header: Some(header),
  }
  let buf : @buffer.Buffer = Buffer()
  bundle.write(buf)
  buf.to_bytes()
}


///| 统一流式接口：所有 adapter 都以 parse_stream(self) 创建有状态会话。
pub impl @adapter_api.StreamParsable for DanuniV3BundleAdapter with fn new_stream(self) -> @adapter_api.ChunkAccumulatingStream {
  @adapter_api.ChunkAccumulatingStream::new(self)
}

///|
pub impl @adapter_api.DanmakuAdapter for DanuniV3BundleAdapter with fn import_bytes_with_config(
  self,
  bytes : Bytes,
  idp : &@identity.RecordIdProvider,
  config : Bytes,
) -> @v3.DanmakuBundle raise {
  let (validate, instance_id) = @adapter_api.decode_v3_bundle_import_options(
    DANUNI_V3_ID,
    config,
  )
  let target : DanuniV3BundleAdapter = {
    validate: match validate {
      Some(v) => v
      None => self.validate
    },
    instance_id: match instance_id {
      Some(id) => Some(id)
      None => self.instance_id
    },
  }
  @adapter_api.DanmakuAdapter::import_bytes(target, bytes, idp)
}

///|
pub impl @adapter_api.DanmakuTransformer for DanuniV3BundleTransformer with fn export_bytes_with_config(
  self,
  batch : @v3.DanmakuBundle,
  config : Bytes,
) -> Bytes raise {
  let title = @adapter_api.decode_title_export_option(
    @adapter_api.DanmakuTransformer::info(self).id,
    config,
  )
  let target : DanuniV3BundleTransformer = match title {
    Some(t) => { title: Some(t) }
    None => self
  }
  @adapter_api.DanmakuTransformer::export_bytes(target, batch)
}
