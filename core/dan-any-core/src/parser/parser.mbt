// 统一解析器：解压 + 格式识别 + 类型归一，在 adapter 外部完成。
//
// 三种模式：
//   ① 仅文件：detect_all(bytes, allow_slow=true) —— 全量慢速扫描所有已注册 adapter；
//   ② 文件 + 平台：detect_for_platform(bytes, platform, registry) —— 平台收窄候选；
//   ③ 文件 + 指定解析器：parse_for(bytes, adapter_id, registry, idp) —— 解压后按指定 adapter 导入。
//
// 不改动任何 adapter：detect/import_bytes 签名不变；压缩元数据写进 ParsedInput/DetectResult，
// 原始字节由调用方放进 DanmakuBundle.attachments（EXACT_BYTE）。

///| 魔数/编码嗅探（按优先级：GZIP > ZLIB > BROTLI > DEFLATE > NONE）

///|
/// 注意：zlib(0x78) 与 deflate 无可靠魔数，deflate 靠"以上都不匹配 + 解压成功"确认。
pub fn sniff_codec(bytes : Bytes) -> @parserproto.Codec {
  if bytes.length() >= 2 && bytes[0] == 0x1f && bytes[1] == 0x8b {
    return @parserproto.CODEC_GZIP
  }
  // zlib: CMF=0x78（CM=8, CINFO=7），并满足 (CMF<<8|FLG) % 31 == 0
  if bytes.length() >= 2 &&
    bytes[0] == 0x78 &&
    (0x7800 | bytes[1].to_int()) % 31 == 0 {
    return @parserproto.CODEC_ZLIB
  }
  // brotli 无普适魔数；仅在 source hint（.br）或显式 codec_hint 下识别（见 decompress）。
  @parserproto.CODEC_NONE
}

///|
/// 按 codec 解压。BROTLI 必须由调用方指定（无可靠魔数）。
pub fn decompress(
  bytes : Bytes,
  codec : @parserproto.Codec,
) -> Result[Bytes, String] {
  match codec {
    @parserproto.CODEC_NONE => Ok(bytes)
    @parserproto.CODEC_GZIP =>
      Ok(@gzip.gunzip(bytes)) catch {
        _ => Err("gzip 解压失败")
      }
    @parserproto.CODEC_ZLIB =>
      Ok(@zlib.unzlib(bytes)) catch {
        _ => Err("zlib 解压失败")
      }
    @parserproto.CODEC_DEFLATE =>
      Ok(@deflate.inflate(bytes)) catch {
        _ => Err("deflate 解压失败")
      }
    @parserproto.CODEC_BROTLI =>
      Ok(@brotli.unbrotli(bytes)) catch {
        _ => Err("brotli 解压失败")
      }
    @parserproto.CODEC_UNKNOWN => Err("未知 codec")
    @parserproto.Codec::Unknown(_) => Err("未知 codec 数值")
  }
}

///|
/// 从文件名后缀推断 codec（.gz/.z/.br/.zz），无匹配返回 UNKNOWN。
pub fn codec_from_filename(name : String?) -> @parserproto.Codec {
  let filename = match name {
    Some(f) => f
    None => return @parserproto.CODEC_UNKNOWN
  }
  if filename.has_suffix(".br") {
    @parserproto.CODEC_BROTLI
  } else if filename.has_suffix(".gz") {
    @parserproto.CODEC_GZIP
  } else if filename.has_suffix(".z") || filename.has_suffix(".zz") {
    @parserproto.CODEC_ZLIB
  } else {
    @parserproto.CODEC_UNKNOWN
  }
}

///|
/// 从 source hint 推断 codec。
pub fn codec_from_hint(hint : @parserproto.SourceHint?) -> @parserproto.Codec {
  let name = match hint {
    Some(h) => h.filename
    None => None
  }
  codec_from_filename(name)
}

///| 共享 codec 嗅探：显式 codec hint > 文件名 hint > 魔数（DEFLATE 不自动猜）。

///|
/// Whole 导入与 FRAMES 流式共用，避免各自维护一份判定口径。
pub fn resolve_codec_from_hint_and_bytes(
  bytes : Bytes,
  codec_hint : @parserproto.Codec?,
  filename : String?,
) -> @parserproto.Codec {
  match codec_hint {
    Some(c) => if c != @parserproto.CODEC_UNKNOWN { return c }
    None => ()
  }
  let h = codec_from_filename(filename)
  if h != @parserproto.CODEC_UNKNOWN {
    return h
  }
  sniff_codec(bytes)
}

///|
/// 决定最终 codec：显式 hint > source hint > 魔数（DEFLATE 不自动猜）
pub fn resolve_codec(
  bytes : Bytes,
  codec_hint : @parserproto.Codec?,
  source_hint : @parserproto.SourceHint?,
) -> @parserproto.Codec {
  let filename = match source_hint {
    Some(h) => h.filename
    None => None
  }
  resolve_codec_from_hint_and_bytes(bytes, codec_hint, filename)
}

///|
/// 候选排序：hint 匹配分降序，再置信度降序，同分按 adapter_id 字典序（确定性）。
fn sort_candidates(
  candidates : Array[@parserproto.FormatCandidate],
  ranks : Map[String, Int32],
) -> Unit {
  candidates.sort_by(fn(a, b) {
    let ra = ranks.get(a.adapter_id).unwrap_or(0)
    let rb = ranks.get(b.adapter_id).unwrap_or(0)
    if ra > rb {
      return -1
    }
    if ra < rb {
      return 1
    }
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
  })
}

///|
/// 文件名/URL/content_type 提示 → 候选排序的依据文本（统一小写）。
fn hint_text(hint : @parserproto.SourceHint?) -> String {
  match hint {
    Some(h) => {
      let f = match h.filename {
        Some(f) => f.to_lower()
        None => ""
      }
      let u = match h.url {
        Some(u) => u.to_lower()
        None => ""
      }
      let ct = match h.content_type {
        Some(c) => c.to_lower()
        None => ""
      }
      "\{f} \{u} \{ct}"
    }
    None => ""
  }
}

///|
/// 文本提示 → 载体集合（扩展名 / MIME 形态）。
fn hint_carriers(name : String) -> Array[String] {
  let extension_carriers : Array[String] = []
  // 同时识别扩展名（.xml/.json）与 MIME 形态（application/xml、text/json、
  // application/x-sqlite3 等），否则浏览器 File.type 永远无法用于收窄。
  let carrier_tokens : Array[(String, String)] = [
    (".xml", "xml"),
    ("xml", "xml"),
    (".json", "json"),
    ("json", "json"),
    (".ass", "ass"),
    ("ass", "ass"),
    (".db", "sqlite"),
    (".sqlite", "sqlite"),
    ("sqlite", "sqlite"),
    (".pb", "pb"),
    (".binpb", "binpb"),
    (".protobuf", "pb"),
    // ".pb.bin" 是 protobuf 二进制的常见双后缀（danuni v2 导出物即此形态）。
    // 命中时与 ".pb" 一起并入候选载体集，binpb adapter 不会被排除。
    (".pb.bin", "binpb"),
  ]
  for (token, carrier) in carrier_tokens {
    // 扩展名需带点匹配（避免 "nojsonfile" 误命中）；MIME 用子串即可。
    let matched = if token.has_prefix(".") {
      name.contains(token)
    } else {
      // 仅当 token 作为 MIME 子类型/类型出现（被 / ; 空格 包围）才算命中，
      // 避免文件名 "bili-pb.xml" 里的 "pb" 把 carrier 误判为 pb。
      name.contains("/\{token}") ||
      name.contains("/\{token};") ||
      name.contains(" \{token}/") ||
      name.contains(";\{token}")
    }
    if matched && !extension_carriers.contains(carrier) {
      extension_carriers.push(carrier)
    }
  }
  extension_carriers
}

///|
/// 单个 adapter 的提示匹配分：完整 slug/format > 平台名 > 载体扩展名。
fn hint_score(
  name : String,
  carriers : Array[String],
  info : @adapter_api.AdapterInfo,
) -> Int32 {
  let id = info.id.to_lower()
  let slug = if id.has_prefix("dan_any.adapter.") {
    id[16:].to_owned()
  } else {
    id
  }
  let format = info.format_string().to_lower()
  let platform = info.platform.to_lower()
  let mut score = 0
  if !name.trim().is_empty() {
    if !slug.is_empty() && name.contains(slug) {
      score = 8
    } else if name.contains(id) {
      score = 7
    } else if !format.is_empty() && name.contains(format) {
      score = 6
    } else if !platform.is_empty() && name.contains(platform) {
      score = 4
    }
  }
  if carriers.length() > 0 && carriers.contains(info.carrier) {
    score = if score > 0 { score + 2 } else { 2 }
  }
  score
}

///|
/// 提示 → adapter 排名表（仅包含命中项）。
fn hint_ranks(
  hint : @parserproto.SourceHint?,
  registry : @adapter_api.Registry,
) -> Map[String, Int32] {
  let name = hint_text(hint)
  let carriers = hint_carriers(name)
  let ranks : Map[String, Int32] = Map([])
  for info in registry.list() {
    let score = hint_score(name, carriers, info)
    if score > 0 {
      ranks[info.id] = score
    }
  }
  ranks
}

///| 文件名/URL/content_type 提示 → 候选 adapter id（按匹配分降序）。

///|
/// 只做收窄与排序，不作最终判定。
pub fn adapters_from_hint(
  hint : @parserproto.SourceHint?,
  registry : @adapter_api.Registry,
) -> Array[String] {
  let name = hint_text(hint)
  if name.trim() == "" {
    return []
  }
  let carriers = hint_carriers(name)
  let entries : Array[(String, Int32, Int32)] = []
  let mut index = 0
  for info in registry.list() {
    let score = hint_score(name, carriers, info)
    if score > 0 {
      entries.push((info.id, score, index))
    }
    index += 1
  }
  entries.sort_by(fn(a, b) {
    if a.1 > b.1 {
      return -1
    }
    if a.1 < b.1 {
      return 1
    }
    if a.2 < b.2 {
      return -1
    }
    if a.2 > b.2 {
      return 1
    }
    0
  })
  entries.map(fn(e) { e.0 })
}

///| 文件头魔数/文本签名 → 允许的 carrier 集合（空表示不作收窄）。

///| XML/JSON/SQLite 有明确签名；PB 无统一魔数，仅在首字节为二进制/控制字符时提示。

///|
/// 纯文本但不像 XML/JSON（如测试夹具的 "MAGIC:..."）不收窄，避免误排除。
fn magic_carriers(bytes : Bytes) -> Array[String] {
  if bytes.length() >= 16 &&
    bytes[0] == b'S' &&
    bytes[1] == b'Q' &&
    bytes[2] == b'L' &&
    bytes[3] == b'i' {
    return ["sqlite"]
  }
  let text_start = if bytes.length() >= 3 &&
    bytes[0] == 0xEF &&
    bytes[1] == 0xBB &&
    bytes[2] == 0xBF {
    3
  } else {
    0
  }
  let mut i = text_start
  while i < bytes.length() &&
        (
          bytes[i] == b' ' ||
          bytes[i] == b'\n' ||
          bytes[i] == b'\r' ||
          bytes[i] == b'\t'
        ) {
    i += 1
  }
  if i >= bytes.length() {
    return []
  }
  let c = bytes[i]
  if c == b'<' {
    return ["xml"]
  }
  if c == b'{' {
    return ["json"]
  }
  if c == b'[' {
    let mut j = i + 1
    while j < bytes.length() &&
          (
            bytes[j] == b' ' ||
            bytes[j] == b'\n' ||
            bytes[j] == b'\r' ||
            bytes[j] == b'\t'
          ) {
      j += 1
    }
    if j < bytes.length() {
      let d = bytes[j]
      let di = d.to_int()
      if d == b'"' ||
        d == b'{' ||
        d == b'[' ||
        d == b']' ||
        d == b'-' ||
        (di >= 48 && di <= 57) ||
        d == b't' ||
        d == b'f' ||
        d == b'n' {
        return ["json"]
      }
    }
    return []
  }
  if c >= 0x20 && c < 0x7F {
    return []
  }
  if bytes.length() > 0 {
    return ["pb", "binpb"]
  }
  []
}

///|
/// 交集合并：优先取允许集合内的 adapter；若文件头提示为空则不过滤。
/// `keep_binary` 为真时保留全部二进制适配器，避免编码转码产物的前导字符误删二进制候选。
fn narrow_by_magic(
  ids : Array[String],
  bytes : Bytes,
  registry : @adapter_api.Registry,
  keep_binary : Bool,
) -> Array[String] {
  let carriers = magic_carriers(bytes)
  if carriers.length() == 0 {
    return ids
  }
  let out : Array[String] = []
  for id in ids {
    match registry.get(id) {
      Some(a) => {
        let info = a.info()
        if carriers.contains(info.carrier) ||
          (keep_binary && is_binary_adapter(info)) {
          out.push(id)
        }
      }
      None => ()
    }
  }
  if out.length() == 0 {
    ids
  } else {
    out
  }
}

///|
/// 解压后按给定 adapter 顺序检测；`sorted=true` 时按置信度/id 排序（模式①）。
fn detect_candidates(
  bytes : Bytes,
  adapter_ids : Array[String],
  registry : @adapter_api.Registry,
  options : @parserproto.DetectOptions,
  sorted : Bool,
) -> @parserproto.DetectResult {
  let codec = resolve_codec(bytes, options.codec_hint, options.source_hint)
  let decompressed = match decompress(bytes, codec) {
    Ok(b) => b
    Err(e) => {
      @progress.begin_detect(0)
      @progress.abort_run(e)
      return {
        candidates: [],
        codec,
        original_size: bytes.length(),
        normalized_size: 0,
        error: Some(e),
      }
    }
  }
  let (normalized, enc) = normalize_text_encoding(decompressed)
  let encoding_changed = enc != "utf-8" && enc != "binary"
  let has_hint = match options.source_hint {
    Some(h) => {
      let has_filename = match h.filename {
        Some(f) => f != ""
        None => false
      }
      let fu = match h.url {
        Some(u) => u != ""
        None => false
      }
      let fc = match h.content_type {
        Some(c) => c != ""
        None => false
      }
      has_filename || fu || fc
    }
    None => false
  }
  let hinted = adapters_from_hint(options.source_hint, registry)
  let ranks = hint_ranks(options.source_hint, registry)
  // 提示未命中任何 adapter（如未知扩展名 data.dat、或仅 content_type 而无文件名）时
  // 不收窄：否则 has_hint=true 且 hinted=[] 会让候选恒空，调用方无从降级。
  // 由 magic_carriers 与 adapter.detect 兜底做真实判定。
  let ids = if has_hint && hinted.length() > 0 {
    adapter_ids.filter(id => hinted.contains(id))
  } else {
    adapter_ids
  }
  let ids = narrow_by_magic(ids, normalized, registry, encoding_changed)
  // 预过滤 adapter_id / 平台不符的，total 才是「实际会尝试」的数量。
  let testable = ids.filter(fn(id) {
    let passes_adapter = match options.adapter_id {
      Some(only) => only == id
      None => true
    }
    if !passes_adapter {
      return false
    }
    match registry.get(id) {
      Some(adapter) =>
        match options.platform_hint {
          Some(p) => adapter.info().platform == p
          None => true
        }
      None => false
    }
  })
  let total = testable.length()
  @progress.begin_detect(total)
  let mut tested = 0
  let candidates : Array[@parserproto.FormatCandidate] = []
  for id in testable {
    match registry.get(id) {
      Some(adapter) => {
        let info = adapter.info()
        @progress.detect_adapter(info.id)
        @progress.report_progress("detect", tested, total)
        let detect_input = if is_binary_adapter(info) {
          decompressed
        } else {
          normalized
        }
        if adapter.detect(detect_input) {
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
    tested = tested + 1
    @progress.advance(1UL)
  }
  @progress.finish_run_exact()
  @progress.report_progress("detect", tested, total)
  if sorted {
    sort_candidates(candidates, ranks)
  }
  {
    candidates,
    codec,
    original_size: bytes.length(),
    normalized_size: normalized.length(),
    error: None,
  }
}

///|
/// 模式①：仅文件，全量扫描所有已注册 adapter（耗时路径）。
pub fn detect_all(
  bytes : Bytes,
  registry : @adapter_api.Registry,
  options : @parserproto.DetectOptions,
) -> @parserproto.DetectResult {
  let ids = registry.list().map(info => info.id)
  detect_candidates(bytes, ids, registry, options, true)
}

///|
/// 组内 auto：只检测给定 adapter（保留给定顺序，便于调用方按优先级选择）。
pub fn detect_group(
  bytes : Bytes,
  adapter_ids : Array[String],
  registry : @adapter_api.Registry,
  options : @parserproto.DetectOptions,
) -> @parserproto.DetectResult {
  detect_candidates(bytes, adapter_ids, registry, options, false)
}

///|
/// 模式②：文件 + 平台（platform_hint 必填）。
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

///|
/// 模式③：文件 + 指定解析器 → 解压 + 归一（ParsedInput）。
pub fn parse_for(
  bytes : Bytes,
  adapter_id : String,
  registry : @adapter_api.Registry,
  options : @parserproto.DetectOptions,
) -> Result[@parserproto.ParsedInput, String] {
  let codec = resolve_codec(bytes, options.codec_hint, options.source_hint)
  let decompressed = match decompress(bytes, codec) {
    Ok(b) => b
    Err(e) => return Err(e)
  }
  let adapter = match registry.get(adapter_id) {
    Some(a) => a
    None => return Err("未注册的 adapter: \{adapter_id}")
  }
  let info = adapter.info()
  let normalized = if is_binary_adapter(info) {
    decompressed
  } else {
    let (norm, _) = normalize_text_encoding(decompressed)
    norm
  }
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

///| 模式③ 完整导入：parse_for → adapter.import_bytes + 原始字节入附件。

///| 默认不做任何去重（文件里有什么就返回什么）；需要入库唯一性约束时显式调用

///|
/// import_parsed_with_stats / import_dedupe。
pub fn import_parsed(
  parsed : @parserproto.ParsedInput,
  registry : @adapter_api.Registry,
  idp : &@identity.RecordIdProvider,
) -> Result[@v3.DanmakuBundle, String] {
  let id = match parsed.chosen {
    Some(c) => c.adapter_id
    None => return Err("ParsedInput 缺少 chosen")
  }
  let adapter = match registry.get(id) {
    Some(a) => a
    None => return Err("未注册的 adapter: \{id}")
  }
  let (raw_batch, bare_hits) = @dan_any.run_with_lossy_reimport_scope(
    false,
    fn() raise { adapter.import_bytes(parsed.normalized_bytes, idp) },
  ) catch {
    e => return Err(e.to_string())
  }
  let guarded : Result[@v3.DanmakuBundle, @adapter_api.AdapterError] = try {
    Ok(
      @dan_any.guard_lossy_reimport(raw_batch, false, bare_lossy_hits=bare_hits),
    )
  } catch {
    e => Err(e)
  }
  let batch = match guarded {
    Ok(b) => b
    Err(e) => return Err(e.message())
  }
  // 原始字节内嵌附件（EXACT_BYTE）；若 batch 已有附件则追加（去重由调用方负责）
  let attachments = batch.attachments
  attachments.push({
    sha256: Bytes::from_array(@crypto.sha256(parsed.original_bytes)),
    data: parsed.original_bytes,
  })
  Ok({ ..batch, attachments, })
}

///| 显式导入去重：在默认 faithful 导入上执行 import_dedupe。

///|
/// 返回去重的 batch 与统计（统计同时写入 batch.dedupe_report）。
pub fn import_parsed_with_stats(
  parsed : @parserproto.ParsedInput,
  registry : @adapter_api.Registry,
  idp : &@identity.RecordIdProvider,
) -> Result[(@v3.DanmakuBundle, @processing.ImportDedupeStats), String] {
  let batch = match import_parsed(parsed, registry, idp) {
    Ok(b) => b
    Err(e) => return Err(e)
  }
  let (deduped, stats) = @processing.import_dedupe(batch)
  Ok((deduped, stats))
}
