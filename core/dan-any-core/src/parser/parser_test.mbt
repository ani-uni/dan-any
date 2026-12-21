// 统一解析器测试（三模式 + 四种 codec + 错误路径）

///|
/// 测试用 adapter：识别以 "MAGIC:" 开头的文本，import 时把剩余文本作为内容
#derive(Eq)
struct TestAdapter {
  id : String
  platform : String
  carrier : String
  prefix : String
}

///|
fn TestAdapter::new(
  id : String,
  platform : String,
  carrier : String,
  prefix : String,
) -> Self {
  { id, platform, carrier, prefix, }
}

///|
impl @adapter_api.DanmakuAdapter for TestAdapter with fn info(self) {
  {
    id: self.id,
    version: "1",
    platform: self.platform,
    carrier: self.carrier,
    format_version: None,
    source: None,
  }
}

///|
impl @adapter_api.DanmakuAdapter for TestAdapter with fn detect(self, bytes) {
  let s : Result[String, Error] = Ok(@utf8.decode(bytes.clamped_view())) catch {
    e => Err(e)
  }
  match s {
    Ok(v) => v.has_prefix(self.prefix)
    Err(_) => false
  }
}

///|
impl @adapter_api.DanmakuAdapter for TestAdapter with fn import_bytes(
  self,
  bytes,
  idp,
) raise {
  let s = @utf8.decode(bytes.clamped_view())
  let text = s[self.prefix.length():].to_owned()
  let data : @v3.Danmaku = {
    time: Some({ position_ms: 1000U, duration_ms: None, }),
    author: None,
    classification: None,
    appearance: None,
    content: Some({ body: @v3.DanmakuContent_Body::Text(text), }),
    send_time: None,
  }
  let records : Array[@v3.DanmakuRecord] = [
    {
      id: idp.new_record_id(),
      data: Some(data),
      content_digest: Some(@digest.semantic_digest(data)),
    },
  ]
  {
    records,
    origins: [],
    origin_links: [],
    attachments: [],
    preservation: None,
    weight_signals: [],
    relations: [],
    merge_groups: [],
    header: None,
    dedupe_report: None,
    origin_metas: [],
  }
}

///|
/// 测试用重复 adapter：一次 import 产出两条同 digest、无 platform_id 的记录。
struct DupAdapter {
  prefix : String
}

///|
fn DupAdapter::new(prefix : String) -> Self {
  { prefix, }
}

///|
impl @adapter_api.DanmakuAdapter for DupAdapter with fn info(self) {
  ignore(self)
  {
    id: "dan_any.adapter.dup-test",
    version: "1",
    platform: "test",
    carrier: "text",
    format_version: None,
    source: None,
  }
}

///|
impl @adapter_api.DanmakuAdapter for DupAdapter with fn detect(self, bytes) {
  let s : Result[String, Error] = Ok(@utf8.decode(bytes.clamped_view())) catch {
    e => Err(e)
  }
  match s {
    Ok(v) => v.has_prefix(self.prefix)
    Err(_) => false
  }
}

///|
impl @adapter_api.DanmakuAdapter for DupAdapter with fn import_bytes(
  self,
  bytes,
  idp,
) raise {
  let s = @utf8.decode(bytes.clamped_view())
  let text = s[self.prefix.length():].to_owned()
  let data : @v3.Danmaku = {
    time: Some({ position_ms: 1000U, duration_ms: None, }),
    author: None,
    classification: None,
    appearance: None,
    content: Some({ body: @v3.DanmakuContent_Body::Text(text), }),
    send_time: None,
  }
  let digest = @digest.semantic_digest(data)
  let r1 : @v3.DanmakuRecord = {
    id: idp.new_record_id(),
    data: Some(data),
    content_digest: Some(digest),
  }
  let r2 : @v3.DanmakuRecord = {
    id: idp.new_record_id(),
    data: Some(data),
    content_digest: Some(digest),
  }
  let o1 : @v3.OriginRecord = {
    id: "o1",
    meta_index: 0U,
    source_danmaku: None,
    source_author: None,
    fidelity: None,
    imported_at_ms: None,
    extensions: [],
    platform_id: "",
  }
  let o2 : @v3.OriginRecord = { ..o1, id: "o2", }
  let links : Array[@v3.OriginLink] = [
    {
      record_id: r1.id,
      origins: [{ origin_id: o1.id, locator: None, raw: None, }],
    },
    {
      record_id: r2.id,
      origins: [{ origin_id: o2.id, locator: None, raw: None, }],
    },
  ]
  {
    records: [r1, r2],
    origins: [o1, o2],
    origin_links: links,
    attachments: [],
    preservation: None,
    weight_signals: [],
    relations: [],
    merge_groups: [],
    header: None,
    dedupe_report: None,
    origin_metas: [
      {
        platform: "test",
        format: "text",
        source_media: None,
        adapter_id: "dan_any.adapter.dup-test",
        adapter_version: "1",
        default_fidelity: None,
        extensions: [],
      },
    ],
  }
}

///|
impl @adapter_api.StreamParsable for DupAdapter with fn new_stream(self) -> @adapter_api.ChunkAccumulatingStream {
  @adapter_api.ChunkAccumulatingStream::new(self)
}

///|
fn make_registry() -> @adapter_api.Registry {
  let reg = @adapter_api.Registry::new()
  reg.register(
    TestAdapter::new("dan_any.adapter.bili-xml", "bili", "xml", "MAGIC:BILI"),
  )
  reg.register(
    TestAdapter::new(
      "dan_any.adapter.iqiyi-xml", "iqiyi", "xml", "MAGIC:IQIXML",
    ),
  )
  reg.register(
    TestAdapter::new("dan_any.adapter.iqiyi-pb", "iqiyi", "pb", "MAGIC:IQIPB"),
  )
  reg.register(DupAdapter::new("MAGIC:DUP"))
  reg
}

///|
fn bytes_of(s : String) -> Bytes {
  @utf8.encode(s)
}

///|
fn idp() -> &@identity.RecordIdProvider {
  @identity.DeterministicRecordIdProvider::new(1764312000000L)
}

///|
test "codec 嗅探：gzip/zlib 魔数 + NONE" {
  assert_eq(
    sniff_codec(Bytes::from_array([0x1f, 0x8b, 0x08])),
    @parserproto.CODEC_GZIP,
  )
  assert_eq(
    sniff_codec(Bytes::from_array([0x78, 0x9c])),
    @parserproto.CODEC_ZLIB,
  )
  assert_eq(sniff_codec(bytes_of("MAGIC:BILI hello")), @parserproto.CODEC_NONE)
}

///|
test "source hint 推断 codec：.br/.gz/.z" {
  let h1 : @parserproto.SourceHint = {
    filename: Some("a.br"),
    url: None,
    content_type: None,
    content_encoding: None,
  }
  assert_eq(codec_from_hint(Some(h1)), @parserproto.CODEC_BROTLI)
  let h2 : @parserproto.SourceHint = {
    filename: Some("a.z"),
    url: None,
    content_type: None,
    content_encoding: None,
  }
  assert_eq(codec_from_hint(Some(h2)), @parserproto.CODEC_ZLIB)
  let h3 : @parserproto.SourceHint = {
    filename: Some("a.gz"),
    url: None,
    content_type: None,
    content_encoding: None,
  }
  assert_eq(codec_from_hint(Some(h3)), @parserproto.CODEC_GZIP)
}

///|
test "decompress：gzip/zlib/deflate/brotli 往返（四目标由 moon test 保证）" {
  let raw = bytes_of("MAGIC:BILI hello world")
  let gz = @gzip.gzip(raw)
  assert_eq(decompress(gz, @parserproto.CODEC_GZIP), Ok(raw))
  let zl = @zlib.zlib(raw)
  assert_eq(decompress(zl, @parserproto.CODEC_ZLIB), Ok(raw))
  let df = @deflate.deflate(raw)
  assert_eq(decompress(df, @parserproto.CODEC_DEFLATE), Ok(raw))
  let br = @brotli.brotli(raw)
  assert_eq(decompress(br, @parserproto.CODEC_BROTLI), Ok(raw))
  // 解压失败：用 gzip 数据按 zlib 解
  assert_true(decompress(gz, @parserproto.CODEC_ZLIB) is Err(_))
}

///|
test "模式① 仅文件：全量扫描命中所有候选" {
  let bytes = bytes_of("MAGIC:IQIXML hello")
  let options : @parserproto.DetectOptions = {
    source_hint: None,
    platform_hint: None,
    adapter_id: None,
    codec_hint: None,
    allow_slow: Some(true),
  }
  let result = detect_all(bytes, make_registry(), options)
  assert_eq(result.candidates.length(), 1)
  assert_eq(result.candidates[0].adapter_id, "dan_any.adapter.iqiyi-xml")
  assert_eq(result.codec, @parserproto.CODEC_NONE)
  assert_eq(result.original_size, bytes.length())
  assert_eq(result.normalized_size, bytes.length())
}

///|
test "模式② 文件+平台：平台收窄候选" {
  let bytes = bytes_of("MAGIC:IQIPB hello")
  let options : @parserproto.DetectOptions = {
    source_hint: None,
    platform_hint: None,
    adapter_id: None,
    codec_hint: None,
    allow_slow: Some(true),
  }
  let bili = detect_for_platform(bytes, "bili", make_registry(), options)
  assert_eq(bili.candidates.length(), 0) // 平台不匹配
  let iqiyi = detect_for_platform(bytes, "iqiyi", make_registry(), options)
  assert_eq(iqiyi.candidates.length(), 1)
  assert_eq(iqiyi.candidates[0].adapter_id, "dan_any.adapter.iqiyi-pb")
}

///|
test "模式③ 指定解析器：gzip 压缩文件 → 解压 → import + 原始字节附件" {
  let raw = bytes_of("MAGIC:BILI compressed hello")
  let gz = @gzip.gzip(raw)
  let hint : @parserproto.SourceHint = {
    filename: Some("bili.xml.gz"),
    url: None,
    content_type: None,
    content_encoding: None,
  }
  let options : @parserproto.DetectOptions = {
    source_hint: Some(hint),
    platform_hint: None,
    adapter_id: None,
    codec_hint: None,
    allow_slow: None,
  }
  let parsed = parse_for(
    gz,
    "dan_any.adapter.bili-xml",
    make_registry(),
    options,
  ).unwrap()
  assert_eq(parsed.codec, @parserproto.CODEC_GZIP)
  assert_eq(parsed.normalized_bytes, raw)
  let batch = import_parsed(parsed, make_registry(), idp()).unwrap()
  assert_eq(batch.records.length(), 1)
  guard! batch.records[0].data.unwrap().content.unwrap().body
    is @v3.DanmakuContent_Body::Text(text)
  assert_eq(text, " compressed hello")
  // 原始（压缩）字节内嵌附件
  assert_eq(batch.attachments.length(), 1)
  assert_eq(batch.attachments[0].data, gz)
}

///|
test "模式③：brotli（iqiyi .br）经 source hint 解压" {
  let raw = bytes_of("MAGIC:IQIPB brotli payload")
  let br = @brotli.brotli(raw)
  let hint : @parserproto.SourceHint = {
    filename: Some("seg_60_1.br"),
    url: None,
    content_type: None,
    content_encoding: None,
  }
  let options : @parserproto.DetectOptions = {
    source_hint: Some(hint),
    platform_hint: None,
    adapter_id: None,
    codec_hint: None,
    allow_slow: None,
  }
  let parsed = parse_for(
    br,
    "dan_any.adapter.iqiyi-pb",
    make_registry(),
    options,
  ).unwrap()
  assert_eq(parsed.codec, @parserproto.CODEC_BROTLI)
  assert_eq(parsed.normalized_bytes, raw)
}

///|
test "错误路径：未注册 adapter / detect 未命中 / 解压失败" {
  let options : @parserproto.DetectOptions = {
    source_hint: None,
    platform_hint: None,
    adapter_id: None,
    codec_hint: None,
    allow_slow: None,
  }
  // 未注册
  assert_true(
    parse_for(bytes_of("x"), "nonexistent", make_registry(), options) is Err(_),
  )
  // detect 未命中
  assert_true(
    parse_for(
      bytes_of("OTHER"),
      "dan_any.adapter.bili-xml",
      make_registry(),
      options,
    )
    is Err(_),
  )
  // 解压失败（错误 codec）
  let gz = @gzip.gzip(bytes_of("MAGIC:BILI x"))
  let bad_opts : @parserproto.DetectOptions = {
    ..options,
    codec_hint: Some(@parserproto.CODEC_BROTLI),
  }
  let result = detect_all(gz, make_registry(), bad_opts)
  assert_true(result.error is Some(_))
  assert_eq(result.candidates.length(), 0)
}

///|
/// 提示无法匹配任何已注册 adapter 时不收窄（回退全量扫描），由 magic/detect 兜底。
/// 旧行为会在 has_hint=true 且 hinted=[] 时把候选清空，导致
/// "data.dat" 这类未知扩展名文件恒检测失败。
test "文件名提示无法匹配时回退全量扫描而非清空候选" {
  let bytes = bytes_of("MAGIC:BILI hello")
  let hint : @parserproto.SourceHint = {
    filename: Some("a.json"),
    url: None,
    content_type: None,
    content_encoding: None,
  }
  let options : @parserproto.DetectOptions = {
    source_hint: Some(hint),
    platform_hint: None,
    adapter_id: None,
    codec_hint: None,
    allow_slow: Some(true),
  }
  let result = detect_all(bytes, make_registry(), options)
  // registry 中无 json adapter → 提示无法命中 → 回退全量 → bili-xml 命中
  assert_eq(result.candidates.length(), 1)
  assert_eq(result.candidates[0].adapter_id, "dan_any.adapter.bili-xml")
}

///|
/// 文件名 ".pb.bin" 是 protobuf 二进制的常见后缀（danuni v2 导出物即为 .pb.bin）。
/// 旧表名只认 ".pb"/".binpb"：".pb" 被映射为 pb 载体，而 danuni-v2-pb 的 carrier
/// 是 binpb，导致 auto detect 把候选清空 → 导入报"无法识别格式"。
test "文件名 .pb.bin 提示可收窄到 binpb 载体" {
  let bytes = bytes_of("MAGIC:BINPB hello")
  let hint : @parserproto.SourceHint = {
    filename: Some("sample.pb.bin"),
    url: None,
    content_type: None,
    content_encoding: None,
  }
  let options : @parserproto.DetectOptions = {
    source_hint: Some(hint),
    platform_hint: None,
    adapter_id: None,
    codec_hint: None,
    allow_slow: Some(true),
  }
  let reg = make_registry()
  reg.register(
    TestAdapter::new(
      "dan_any.adapter.danuni-v2-pb", "danuni", "binpb", "MAGIC:BINPB",
    ),
  )
  let result = detect_all(bytes, reg, options)
  assert_eq(result.candidates.length(), 1)
  assert_eq(result.candidates[0].adapter_id, "dan_any.adapter.danuni-v2-pb")
}

///|
test "MIME content_type 提示可收窄到 json 载体" {
  let bytes = bytes_of("MAGIC:BILI hello")
  let hint : @parserproto.SourceHint = {
    filename: None,
    url: None,
    content_type: Some("application/json"),
    content_encoding: None,
  }
  let options : @parserproto.DetectOptions = {
    source_hint: Some(hint),
    platform_hint: None,
    adapter_id: None,
    codec_hint: None,
    allow_slow: Some(true),
  }
  let reg = make_registry()
  reg.register(
    TestAdapter::new("dan_any.adapter.test-json", "test", "json", "MAGIC:JSON"),
  )
  let result = detect_all(bytes, reg, options)
  // application/json 命中 json carrier，但内容是 BILI → magic 不收窄（纯文本），
  // json adapter detect 不命中 → 0 候选；验证 MIME 确实被用于收窄（bili-xml 被排除）。
  assert_eq(result.candidates.length(), 0)
}

///|
test "文件名提示收窄：adapter slug 命中时优先" {
  let bytes = bytes_of("MAGIC:BILI hello")
  let hint : @parserproto.SourceHint = {
    filename: Some("bili.xml"),
    url: None,
    content_type: None,
    content_encoding: None,
  }
  let options : @parserproto.DetectOptions = {
    source_hint: Some(hint),
    platform_hint: None,
    adapter_id: None,
    codec_hint: None,
    allow_slow: Some(true),
  }
  let result = detect_all(bytes, make_registry(), options)
  assert_eq(result.candidates.length(), 1)
  assert_eq(result.candidates[0].adapter_id, "dan_any.adapter.bili-xml")
}

///|
test "文件头 magic 收窄：JSON 文本只检测 json 载体" {
  let bytes = bytes_of("{\"x\":1}")
  let options : @parserproto.DetectOptions = {
    source_hint: None,
    platform_hint: None,
    adapter_id: None,
    codec_hint: None,
    allow_slow: Some(true),
  }
  let result = detect_all(bytes, make_registry(), options)
  assert_eq(result.candidates.length(), 0)
}

///|
test "文件头 magic：[Script Info] 不按 JSON 收窄" {
  let bytes = bytes_of(
    "[Script Info]\n[Events]\nDialogue: 0,0:00:00.00,0:00:01.00,x,,0,0,0,,x\n",
  )
  let reg = make_registry()
  reg.register(
    TestAdapter::new("dan_any.adapter.ass", "generic", "ass", "[Script Info]"),
  )
  let options : @parserproto.DetectOptions = {
    source_hint: None,
    platform_hint: None,
    adapter_id: None,
    codec_hint: None,
    allow_slow: Some(true),
  }
  let result = detect_all(bytes, reg, options)
  assert_eq(result.candidates.length(), 1)
  assert_eq(result.candidates[0].adapter_id, "dan_any.adapter.ass")
}

///|
impl @adapter_api.StreamParsable for TestAdapter with fn new_stream(self) -> @adapter_api.ChunkAccumulatingStream {
  @adapter_api.ChunkAccumulatingStream::new(self)
}

///|
test "detect_all 写统一进度：DETECT→DONE，total=尝试数、processed=实际测试数" {
  @progress.clear_run()
  let n = make_registry().list().length()
  let bytes = @utf8.encode("MAGIC:BILI hello")
  let result = detect_all(
    bytes,
    make_registry(),
    @parserproto.DetectOptions::default(),
  )
  assert_true(result.candidates.length() > 0)
  let s = @progress.snapshot()
  assert_eq(s.operation.to_enum().0, 7U)
  assert_eq(s.phase.to_enum().0, 9U)
  assert_eq(s.unit.to_enum().0, 3U)
  assert_eq(s.total, n.to_uint64())
  // 没有命中即停的适配器列表：全部尝试。
  assert_eq(s.processed, n.to_uint64())
}

///|
test "模式③ 默认不导入去重：重复记录原样保留；显式 dedupe 才折叠" {
  let options : @parserproto.DetectOptions = {
    source_hint: None,
    platform_hint: None,
    adapter_id: None,
    codec_hint: None,
    allow_slow: None,
  }
  let parsed = parse_for(
    bytes_of("MAGIC:DUP dup"),
    "dan_any.adapter.dup-test",
    make_registry(),
    options,
  ).unwrap()
  let batch = import_parsed(parsed, make_registry(), idp()).unwrap()
  assert_eq(batch.records.length(), 2)
  let (deduped, stats) = import_parsed_with_stats(
    parsed,
    make_registry(),
    idp(),
  ).unwrap()
  assert_eq(deduped.records.length(), 1)
  assert_eq(stats.content_key_removed, 1)
}

///|
test "detect: 文件名提示把同名候选排前" {
  let reg = @adapter_api.Registry::new()
  reg.register(
    TestAdapter::new("dan_any.adapter.aaa-json", "aaa", "json", "MAGIC:JSON"),
  )
  reg.register(
    TestAdapter::new("dan_any.adapter.zzz-json", "zzz", "json", "MAGIC:JSON"),
  )
  let bytes = @utf8.encode("MAGIC:JSON {}")
  let options : @parserproto.DetectOptions = {
    source_hint: Some({
      filename: Some("zzz.json"),
      url: None,
      content_type: None,
      content_encoding: None,
    }),
    platform_hint: None,
    adapter_id: None,
    codec_hint: None,
    allow_slow: None,
  }
  let result = detect_all(bytes, reg, options)
  assert_eq(result.candidates.length(), 2)
  assert_eq(result.candidates[0].adapter_id, "dan_any.adapter.zzz-json")
  assert_eq(result.candidates[1].adapter_id, "dan_any.adapter.aaa-json")
}

///|
test "detect/parse_for：UTF-16LE BOM 输入归一化为 UTF-8" {
  let text = "MAGIC:BILI你好"
  let raw : Array[Byte] = [b'\xff', b'\xfe']
  for ch in text {
    let cp = ch.to_int()
    raw.push((cp & 0xFF).to_byte())
    raw.push(((cp >> 8) & 0xFF).to_byte())
  }
  let bytes = Bytes::from_iter(raw.iter())
  let options : @parserproto.DetectOptions = {
    source_hint: None,
    platform_hint: None,
    adapter_id: None,
    codec_hint: None,
    allow_slow: None,
  }
  let result = detect_all(bytes, make_registry(), options)
  assert_eq(result.candidates.length(), 1)
  assert_eq(result.candidates[0].adapter_id, "dan_any.adapter.bili-xml")
  assert_eq(result.original_size, bytes.length())
  assert_eq(result.normalized_size, @utf8.encode(text).length())
  let parsed = parse_for(
    bytes,
    "dan_any.adapter.bili-xml",
    make_registry(),
    options,
  ).unwrap()
  assert_eq(parsed.original_bytes, bytes)
  assert_eq(parsed.normalized_bytes, @utf8.encode(text))
}

///|
struct BinaryPrefixAdapter {
  id : String
  prefix : Bytes
}

///|
impl @adapter_api.DanmakuAdapter for BinaryPrefixAdapter with fn info(self) {
  {
    id: self.id,
    version: "1",
    platform: "iqiyi",
    carrier: "pb",
    format_version: None,
    source: None,
  }
}

///|
impl @adapter_api.DanmakuAdapter for BinaryPrefixAdapter with fn detect(
  self,
  bytes,
) {
  if bytes.length() < self.prefix.length() {
    return false
  }
  for i in 0..<self.prefix.length() {
    if bytes[i] != self.prefix[i] {
      return false
    }
  }
  true
}

///|
impl @adapter_api.DanmakuAdapter for BinaryPrefixAdapter with fn import_bytes(
  self,
  _bytes,
  _idp,
) raise {
  ignore(self)
  {
    records: [],
    origins: [],
    origin_links: [],
    attachments: [],
    preservation: None,
    weight_signals: [],
    relations: [],
    merge_groups: [],
    header: None,
    dedupe_report: None,
    origin_metas: [],
  }
}

///|
impl @adapter_api.StreamParsable for BinaryPrefixAdapter with fn new_stream(self) -> @adapter_api.ChunkAccumulatingStream {
  @adapter_api.ChunkAccumulatingStream::new(self)
}

///|
test "detect/parse_for：二进制载体不走文本编码归一（含 NUL 序列与 BOM 前缀原样透传）" {
  let options : @parserproto.DetectOptions = {
    source_hint: None,
    platform_hint: None,
    adapter_id: None,
    codec_hint: None,
    allow_slow: None,
  }
  let pb_bytes = Bytes::from_array([
    b'\x0a', b'\x06', b'A', b'0', b'0', b'0', b'0', b'0',
    b'\x00', b'\x12', b'\x00', b'\x12', b'\x00', b'\x12', b'\x00', b'\x12',
    b'\x3a',
  ])
  let reg = @adapter_api.Registry::new()
  reg.register(
    BinaryPrefixAdapter::{
      id: "dan_any.adapter.iqiyi-pb",
      prefix: Bytes::from_array([b'\x0a', b'\x06', b'A', b'0', b'0', b'0', b'0', b'0']),
    },
  )
  let detected = detect_all(pb_bytes, reg, options)
  assert_eq(detected.candidates.length(), 1)
  assert_eq(detected.candidates[0].adapter_id, "dan_any.adapter.iqiyi-pb")
  assert_eq(detected.normalized_size, pb_bytes.length())
  let parsed = parse_for(
    pb_bytes,
    "dan_any.adapter.iqiyi-pb",
    reg,
    options,
  ).unwrap()
  assert_eq(parsed.normalized_bytes, pb_bytes)

  let bom_pb = Bytes::from_array([
    b'\xff', b'\xfe', b'\x3c', b'\x00', b'\x64', b'\x00',
  ])
  let reg_bom = @adapter_api.Registry::new()
  reg_bom.register(
    TestAdapter::new("dan_any.adapter.bili-xml", "bili", "xml", "MAGIC:XML"),
  )
  reg_bom.register(
    BinaryPrefixAdapter::{
      id: "dan_any.adapter.iqiyi-pb",
      prefix: Bytes::from_array([b'\xff', b'\xfe', b'\x3c', b'\x00']),
    },
  )
  let det_bom = detect_all(bom_pb, reg_bom, options)
  assert_eq(det_bom.candidates.length(), 1)
  assert_eq(det_bom.candidates[0].adapter_id, "dan_any.adapter.iqiyi-pb")
  let parsed_bom = parse_for(
    bom_pb,
    "dan_any.adapter.iqiyi-pb",
    reg_bom,
    options,
  ).unwrap()
  assert_eq(parsed_bom.normalized_bytes, bom_pb)
}
