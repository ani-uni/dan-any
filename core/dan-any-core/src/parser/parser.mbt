// 统一解析器：解压 + 格式识别 + 类型归一，在 adapter 外部完成。
//
// 三种模式：
//   ① 仅文件：detect_all(bytes, allow_slow=true) —— 全量慢速扫描所有已注册 adapter；
//   ② 文件 + 平台：detect_for_platform(bytes, platform, registry) —— 平台收窄候选；
//   ③ 文件 + 指定解析器：parse_for(bytes, adapter_id, registry, idp) —— 解压后按指定 adapter 导入。
//
// 不改动任何 adapter：detect/import_bytes 签名不变；压缩元数据写进 ParsedInput/DetectResult，
// 原始字节由调用方放进 ImportBatch.attachments（EXACT_BYTE）。

///| 魔数/编码嗅探（按优先级：GZIP > ZLIB > BROTLI > DEFLATE > NONE）
///| 注意：zlib(0x78) 与 deflate 无可靠魔数，deflate 靠"以上都不匹配 + 解压成功"确认。
pub fn sniff_codec(bytes : Bytes) -> @parserproto.Codec {
  if bytes.length() >= 2 && bytes[0] == 0x1f && bytes[1] == 0x8b {
    return @parserproto.CODEC_GZIP
  }
  // zlib: CMF=0x78（CM=8, CINFO=7），并满足 (CMF<<8|FLG) % 31 == 0
  if bytes.length() >= 2 && bytes[0] == 0x78 && ((0x7800 | bytes[1].to_int()) % 31 == 0) {
    return @parserproto.CODEC_ZLIB
  }
  // brotli 无普适魔数；仅在 source hint（.br）或显式 codec_hint 下识别（见 decompress）。
  @parserproto.CODEC_NONE
}

///| 按 codec 解压。BROTLI 必须由调用方指定（无可靠魔数）。
pub fn decompress(
  bytes : Bytes,
  codec : @parserproto.Codec,
) -> Result[Bytes, String] {
  match codec {
    @parserproto.CODEC_NONE => Ok(bytes)
    @parserproto.CODEC_GZIP =>
      try Ok(@gzip.gunzip(bytes)) catch {
        _ => Err("gzip 解压失败")
      }
    @parserproto.CODEC_ZLIB =>
      try Ok(@zlib.unzlib(bytes)) catch {
        _ => Err("zlib 解压失败")
      }
    @parserproto.CODEC_DEFLATE =>
      try Ok(@deflate.inflate(bytes)) catch {
        _ => Err("deflate 解压失败")
      }
    @parserproto.CODEC_BROTLI =>
      try Ok(@brotli.unbrotli(bytes)) catch {
        _ => Err("brotli 解压失败")
      }
    @parserproto.CODEC_UNKNOWN => Err("未知 codec")
    @parserproto.Codec::Unknown(_) => Err("未知 codec 数值")
  }
}

///| 从 source hint 推断 codec（文件名后缀 .gz/.z/.br/.zz 等）
pub fn codec_from_hint(hint : @parserproto.SourceHint?) -> @parserproto.Codec {
  let name = match hint {
    Some(h) =>
      match h.filename {
        Some(f) => f
        None => ""
      }
    None => ""
  }
  if name.has_suffix(".br") {
    @parserproto.CODEC_BROTLI
  } else if name.has_suffix(".gz") {
    @parserproto.CODEC_GZIP
  } else if name.has_suffix(".z") || name.has_suffix(".zz") {
    @parserproto.CODEC_ZLIB
  } else {
    @parserproto.CODEC_UNKNOWN
  }
}

///| 决定最终 codec：显式 hint > source hint > 魔数（DEFLATE 不自动猜）
pub fn resolve_codec(
  bytes : Bytes,
  codec_hint : @parserproto.Codec?,
  source_hint : @parserproto.SourceHint?,
) -> @parserproto.Codec {
  match codec_hint {
    Some(c) =>
      if c != @parserproto.CODEC_UNKNOWN {
        return c
      }
    None => ()
  }
  let h = codec_from_hint(source_hint)
  if h != @parserproto.CODEC_UNKNOWN {
    return h
  }
  sniff_codec(bytes)
}

///| 候选排序：置信度降序，同分按 adapter_id 字典序（确定性）
fn sort_candidates(candidates : Array[@parserproto.FormatCandidate]) -> Unit {
  candidates.sort_by(
    fn(a, b) {
      if a.confidence > b.confidence {
        return -1
      }
      if a.confidence < b.confidence {
        return 1
      }
      if a.adapter_id < b.adapter_id {
        return -1
      }
      if a.adapter_id > b.adapter_id {
        return 1
      }
      0
    },
  )
}


///| 解压后按给定 adapter 顺序检测；`sorted=true` 时按置信度/id 排序（模式①）。
fn detect_candidates(
  bytes : Bytes,
  adapter_ids : Array[String],
  registry : @adapter_api.Registry,
  options : @parserproto.DetectOptions,
  sorted : Bool,
) -> @parserproto.DetectResult {
  let codec = resolve_codec(bytes, options.codec_hint, options.source_hint)
  let normalized = match decompress(bytes, codec) {
    Ok(b) => b
    Err(e) =>
      return {
        candidates: [],
        codec,
        original_size: bytes.length(),
        normalized_size: 0,
        error: Some(e),
      }
  }
  let candidates : Array[@parserproto.FormatCandidate] = []
  for id in adapter_ids {
    match registry.get(id) {
      Some(adapter) => {
        let info = adapter.info()
        // 平台收窄（模式②）：仅在 platform_hint 存在时过滤
        match options.platform_hint {
          Some(p) =>
            if info.platform != p {
              continue
            }
          None => ()
        }
        if adapter.detect(normalized) {
          candidates.push({
            adapter_id: info.id,
            format: info.format_string(),
            platform: info.platform,
            confidence: 1.0,
            codec: Some(codec),
            evidence: "adapter.detect() 命中",
          })
        }
      }
      None => ()
    }
  }
  if sorted {
    sort_candidates(candidates)
  }
  {
    candidates,
    codec,
    original_size: bytes.length(),
    normalized_size: normalized.length(),
    error: None,
  }
}

///| 模式①：仅文件，全量扫描所有已注册 adapter（耗时路径）。
pub fn detect_all(
  bytes : Bytes,
  registry : @adapter_api.Registry,
  options : @parserproto.DetectOptions,
) -> @parserproto.DetectResult {
  let ids = registry.list().map(info => info.id)
  detect_candidates(bytes, ids, registry, options, true)
}

///| 组内 auto：只检测给定 adapter（保留给定顺序，便于调用方按优先级选择）。
pub fn detect_group(
  bytes : Bytes,
  adapter_ids : Array[String],
  registry : @adapter_api.Registry,
  options : @parserproto.DetectOptions,
) -> @parserproto.DetectResult {
  detect_candidates(bytes, adapter_ids, registry, options, false)
}

///| 模式②：文件 + 平台（platform_hint 必填）。
pub fn detect_for_platform(
  bytes : Bytes,
  platform : String,
  registry : @adapter_api.Registry,
  options : @parserproto.DetectOptions,
) -> @parserproto.DetectResult {
  let opts : @parserproto.DetectOptions = {
    ..options,
    platform_hint: Some(platform),
  }
  detect_all(bytes, registry, opts)
}

///| 模式③：文件 + 指定解析器 → 解压 + 归一（ParsedInput）。
pub fn parse_for(
  bytes : Bytes,
  adapter_id : String,
  registry : @adapter_api.Registry,
  options : @parserproto.DetectOptions,
) -> Result[@parserproto.ParsedInput, String] {
  let codec = resolve_codec(bytes, options.codec_hint, options.source_hint)
  let normalized = match decompress(bytes, codec) {
    Ok(b) => b
    Err(e) => return Err(e)
  }
  let adapter = match registry.get(adapter_id) {
    Some(a) => a
    None => return Err("未注册的 adapter: \{adapter_id}")
  }
  let info = adapter.info()
  if !adapter.detect(normalized) {
    return Err("指定 adapter 的格式检测未命中: \{adapter_id}")
  }
  Ok({
    original_bytes: bytes,
    normalized_bytes: normalized,
    codec,
    source_hint: options.source_hint,
    chosen: Some({
      adapter_id,
      format: info.format_string(),
      platform: info.platform,
      confidence: 1.0,
      codec: Some(codec),
      evidence: "调用方指定 + detect 命中",
    }),
  })
}

///| 模式③ 完整导入：parse_for → adapter.import_bytes（调用方自行把原始字节入附件）。
pub fn import_parsed(
  parsed : @parserproto.ParsedInput,
  registry : @adapter_api.Registry,
  idp : &@identity.RecordIdProvider,
) -> Result[@v3.ImportBatch, String] raise {
  let id = match parsed.chosen {
    Some(c) => c.adapter_id
    None => return Err("ParsedInput 缺少 chosen")
  }
  let adapter = match registry.get(id) {
    Some(a) => a
    None => return Err("未注册的 adapter: \{id}")
  }
  let batch = adapter.import_bytes(parsed.normalized_bytes, idp)
  // 原始字节内嵌附件（EXACT_BYTE）；若 batch 已有附件则追加（去重由调用方负责）
  let attachments = batch.attachments
  attachments.push({
    sha256: Bytes::from_array(@crypto.sha256(parsed.original_bytes)),
    data: parsed.original_bytes,
  })
  Ok({ ..batch, attachments })
}
