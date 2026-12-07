// Core 唯一操作入口：detect / import / export / convert。
// 宿主（CLI / ABI / JS-WASM client）只转调这里，不再各自实现业务编排。

///| 统一错误分类（宿主按此映射 exit code / Response.status）。
pub(all) suberror CoreError {
  Usage(String)
  Format(String)
  ImportError(String)
  ExportError(String)
  MergeError(String)
}

///| 导入选项：对应 ImportOptions + DetectOptions 的必要字段。
pub(all) struct ImportOptions {
  adapter_id : String
  source_hint : @parserproto.SourceHint?
  codec_hint : @parserproto.Codec?
  total_bytes : Int64
  attachment : @import_session.ImportAttachmentPolicy
  dedupe : Bool
  created_at_ms : Int64
  ///| 确定性 record ID 种子（通常由输入文件哈希派生）。与 created_at_ms 相互独立。
  seed : Int64
  ///| true 且 seed==0 时由 core 按输入字节哈希自动派生种子（默认 true）。
  ///| 已显式提供 seed 的宿主（CLI）应设为 false，以保留显式 0 的语义。
  auto_seed : Bool
}

pub fn ImportOptions::new(adapter_id : String) -> Self {
  {
    adapter_id,
    source_hint: None,
    codec_hint: None,
    total_bytes: 0L,
    attachment: @import_session.ImportAttachmentPolicy::NoAttachment,
    dedupe: false,
    created_at_ms: @env.now().reinterpret_as_int64(),
    seed: 0L,
    auto_seed: true,
  }
}

///| 检测：三模式统一入口（显式 adapter / 平台提示 / 全量）。
pub fn detect(
  bytes : Bytes,
  registry : @adapter_api.Registry,
  options : @parserproto.DetectOptions,
) -> @parserproto.DetectResult {
  @parser.detect_all(bytes, registry, options)
}

///| 导入：唯一 Whole 路径，返回完整 ImportBatch 字节。
pub fn import_bytes(
  bytes : Bytes,
  options : ImportOptions,
  registry : @adapter_api.Registry,
) -> Bytes raise CoreError {
  let session = @import_session.ImportSession::new({
    adapter_id: options.adapter_id,
    output_mode: @import_session.ImportOutputMode::Batch,
    source_hint: options.source_hint,
    codec_hint: options.codec_hint,
    job_index: 0,
    total_bytes: if options.total_bytes > 0L { options.total_bytes } else { bytes.length().to_int64() },
    attachment: options.attachment,
    dedupe: options.dedupe,
    created_at_ms: options.created_at_ms,
    seed: options.seed,
    auto_seed: options.auto_seed,
  })
  session.push(bytes)
  session.finish(registry)
  match session.peek_error() {
    Some(e) => raise CoreError::ImportError(e)
    None => ()
  }
  session.pull(0)
}

///| 导出：唯一 transformer 调用入口，带统一 batch 进度。
pub fn export_bytes(
  batch_bytes : Bytes,
  transformer_id : String?,
  registry : @adapter_api.Registry,
) -> Bytes raise CoreError {
  let batch = try @v3.ImportBatch::read(@lib.BytesReader::from_bytes(batch_bytes)) catch {
    e => raise CoreError::Format("ImportBatch 解码失败: \{e}")
  }
  let transformer = match transformer_id {
    Some(id) if id != "" && id != "auto" =>
      try @converter.resolve_transformer(id, registry) catch {
        e => raise CoreError::ExportError(@converter.ConvertError::message(e))
      }
    _ =>
      try @converter.infer_transformer(batch, registry) catch {
        e => raise CoreError::ExportError(@converter.ConvertError::message(e))
      }
  }
  let total = batch.records.length()
  @progress.begin_export(transformer.info().id, total, false)
  @progress.begin_batch(total)
  let out = try @adapter_api.DanmakuTransformer::export_bytes(transformer, batch) catch {
    e => {
      @progress.abort_run(e.to_string())
      raise CoreError::ExportError(e.to_string())
    }
  }
  @progress.finish_batch()
  @progress.finish_run()
  out
}

///| 转换：唯一 import → export 编排（不保留独立 parse_for 导入路径）。
pub fn convert_bytes(
  bytes : Bytes,
  selection : @converter.InputAdapterSelection,
  output_id : String,
  registry : @adapter_api.Registry,
  options : @parserproto.DetectOptions,
  idp : &@identity.RecordIdProvider,
) -> Bytes raise CoreError {
  let result = try @converter.convert(bytes, selection, output_id, registry, idp, options) catch {
    e => raise CoreError::ImportError(@converter.ConvertError::message(e))
  }
  result.bytes
}

///| 合并：多条 ImportBatch 字节 → 合并后 ImportBatch 字节（core 唯一实现）。
pub fn merge_batches(
  batches_bytes : Array[Bytes],
  dedupe~ : Bool = false,
) -> Bytes raise CoreError {
  @progress.begin_merge(batches_bytes.length(), false)
  let batches : Array[@v3.ImportBatch] = []
  for bytes in batches_bytes {
    let batch = try @v3.ImportBatch::read(@lib.BytesReader::from_bytes(bytes)) catch {
      e => {
        @progress.abort_run("merge decode failed")
        raise CoreError::Format("ImportBatch 解码失败: \{e}")
      }
    }
    batches.push(batch)
    @progress.advance(1UL)
  }
  @progress.merge_serialize()
  let (merged, _report) = try @processing.merge_import_batches(batches, dedupe=dedupe) catch {
    e => {
      @progress.abort_run("merge failed")
      match e {
        @processing.MergeError::RecordIdCollision(id) =>
          raise CoreError::MergeError("record id 冲突: \{id}")
      }
    }
  }
  let buf : @buffer.Buffer = Buffer()
  try merged.write(buf) catch {
    e => {
      @progress.abort_run("merge encode failed")
      raise CoreError::Format("ImportBatch 编码失败: \{e}")
    }
  }
  @progress.finish_run()
  buf.to_bytes()
}

///| 字节级 ImportBatch 摘要（不 Decode 成对象）。
pub fn batch_summary(
  batch_bytes : Bytes,
  include_items : Array[String],
) -> @batch_wire.BatchStats raise CoreError {
  match @batch_wire.summarize(batch_bytes, include_items) {
    Ok(stats) => stats
    Err(e) => raise CoreError::Format(e)
  }
}

///| 字节级 ImportBatch 投影：只保留指定字段号，值字节原样拷贝。
pub fn project_batch(
  batch_bytes : Bytes,
  top_level_fields : Array[UInt],
  record_fields : Array[UInt],
  origin_fields : Array[UInt],
  link_fields : Array[UInt],
) -> Bytes raise CoreError {
  match @batch_wire.project(
    batch_bytes,
    top_level_fields,
    record_fields,
    origin_fields,
    link_fields,
  ) {
    Ok(bytes) => bytes
    Err(e) => raise CoreError::Format(e)
  }
}

///| 字节级 ImportBatch 分片；mode 0=recordsOnly, 1=fullMetadata。
pub fn split_batch(
  batch_bytes : Bytes,
  records_per_chunk : Int,
  mode : Int,
) -> Result[Array[Bytes], String] {
  let split_mode = if mode == 1 {
    @batch_wire.SplitMode::FullMetadata
  } else {
    @batch_wire.SplitMode::RecordsOnly
  }
  @batch_wire.split(batch_bytes, records_per_chunk, split_mode)
}

///| CoreError → 宿主可显示文本。
pub fn CoreError::message(self : CoreError) -> String {
  match self {
    Usage(m) => "参数错误: \{m}"
    Format(m) => "格式错误: \{m}"
    ImportError(m) => "导入失败: \{m}"
    ExportError(m) => "导出失败: \{m}"
    MergeError(m) => "合并失败: \{m}"
  }
}
