// 直接转换器测试：四种输入选择 + 输出解析 + 错误路径。

///|
fn make_options() -> @parserproto.DetectOptions {
  {
    source_hint: None,
    platform_hint: None,
    adapter_id: None,
    codec_hint: Some(@parserproto.CODEC_NONE),
    allow_slow: Some(true),
  }
}

///|
#derive(Eq)
struct FakeAdapter {
  id : String
  platform : String
  prefix : String
}

///|
fn FakeAdapter::new(id : String, platform : String, prefix : String) -> Self {
  { id, platform, prefix }
}

///|
impl @adapter_api.DanmakuAdapter for FakeAdapter with fn info(self) {
  {
    id: self.id,
    version: "1",
    platform: self.platform,
    carrier: "json",
    format_version: None,
    source: None,
  }
}

///|
impl @adapter_api.DanmakuAdapter for FakeAdapter with fn detect(self, bytes : Bytes) -> Bool {
  let text = try @utf8.decode(bytes.clamped_view()) catch {
    _ => return false
  }
  text.has_prefix(self.prefix)
}

///|
impl @adapter_api.DanmakuAdapter for FakeAdapter with fn import_bytes(
  self,
  bytes : Bytes,
  idp : &@identity.RecordIdProvider,
) -> @v3.DanmakuBundle raise {
  ignore(self)
  ignore(bytes)
  // 用会话注入的 idp 生成一条记录，record ID 由 ImportOptions.seed 决定。
  let records : Array[@v3.DanmakuRecord] = [
    { id: idp.new_record_id(), data: None, content_digest: None },
  ]
  { records, origins: [], origin_links: [], attachments: [], preservation: None, weight_signals: [], relations: [], merge_groups: [], header: None, dedupe_report: None, origin_metas: [] }
}

///|
#derive(Eq)
struct FakeTransformer {
  id : String
}

///|
fn FakeTransformer::new(id : String) -> Self {
  { id, }
}

///|
impl @adapter_api.DanmakuTransformer for FakeTransformer with fn info(self) {
  {
    id: self.id,
    version: "1",
    platform: "fake",
    carrier: "json",
    format_version: None,
    source: None,
  }
}

///|
impl @adapter_api.DanmakuTransformer for FakeTransformer with fn export_bytes(
  self,
  batch : @v3.DanmakuBundle,
) -> Bytes raise {
  ignore(batch)
  @utf8.encode("out:\{self.id}")
}

///|
fn make_registry() -> @adapter_api.Registry {
  let reg = @adapter_api.Registry::new()
  reg.register(FakeAdapter::new("dan_any.adapter.aaa-json", "aaa", "A"))
  reg.register(FakeAdapter::new("dan_any.adapter.bbb-json", "bbb", "B"))
  reg.register_transformer(FakeTransformer::new("dan_any.transformer.aaa-json"))
  reg.register_transformer(FakeTransformer::new("dan_any.transformer.bbb-json"))
  reg
}

///|
fn idp() -> @identity.DeterministicRecordIdProvider {
  @identity.DeterministicRecordIdProvider::new(1L)
}

///|
test "Auto：全量检测并选排序首位" {
  let result = convert(
    @utf8.encode("B-payload"),
    Auto,
    "dan_any.adapter.aaa-json",
    make_registry(),
    idp(),
    make_options(),
  )
  assert_eq(result.input_adapter_id, "dan_any.adapter.bbb-json")
  assert_eq(result.output_transformer_id, "dan_any.transformer.aaa-json")
  assert_eq(@utf8.decode(result.bytes.clamped_view()), "out:dan_any.transformer.aaa-json")
}

///|
test "PlatformAuto：只检测指定平台" {
  let result = convert(
    @utf8.encode("B-payload"),
    PlatformAuto("bbb"),
    "dan_any.adapter.bbb-json",
    make_registry(),
    idp(),
    make_options(),
  )
  assert_eq(result.input_adapter_id, "dan_any.adapter.bbb-json")
}

///|
test "Explicit：直接指定，不依赖 detect 的排序" {
  let result = convert(
    @utf8.encode("A-payload"),
    Explicit("dan_any.adapter.aaa-json"),
    "dan_any.transformer.bbb-json",
    make_registry(),
    idp(),
    make_options(),
  )
  assert_eq(result.input_adapter_id, "dan_any.adapter.aaa-json")
  assert_eq(result.output_transformer_id, "dan_any.transformer.bbb-json")
}

///|
test "GroupAuto：只检测组内，保留组内顺序" {
  let result = convert(
    @utf8.encode("BA"),
    GroupAuto(["dan_any.adapter.bbb-json", "dan_any.adapter.aaa-json"]),
    "dan_any.adapter.aaa-json",
    make_registry(),
    idp(),
    make_options(),
  )
  assert_eq(result.input_adapter_id, "dan_any.adapter.bbb-json")
}

///|
test "无候选 / 未注册输入 / 未注册输出 → 错误" {
  let reg = make_registry()
  let options = make_options()
  let r1 : Result[@converter.ConvertResult, ConvertError] = Ok(
    convert(@utf8.encode("?"), Auto, "aaa-json", reg, idp(), options),
  ) catch {
    e => Err(e)
  }
  assert_true(r1 is Err(NoInputAdapter(_)))
  let r2 : Result[@converter.ConvertResult, ConvertError] = Ok(
    convert(@utf8.encode("A"), Explicit("nope"), "aaa-json", reg, idp(), options),
  ) catch {
    e => Err(e)
  }
  assert_true(r2 is Err(InputAdapterNotFound(_)))
  let r3 : Result[@converter.ConvertResult, ConvertError] = Ok(
    convert(@utf8.encode("A"), Auto, "nope", reg, idp(), options),
  ) catch {
    e => Err(e)
  }
  assert_true(r3 is Err(OutputAdapterNotFound(_)))
}

impl @adapter_api.StreamParsable for FakeAdapter with fn new_stream(self) -> @adapter_api.ChunkAccumulatingStream {
  @adapter_api.ChunkAccumulatingStream::new(self)
}

///| 把 batch 内全部 record id 用逗号拼接输出，用于观测 seed → record id 的派生。
struct IdEchoTransformer {
  id : String
}

///|
fn IdEchoTransformer::new(id : String) -> Self {
  { id, }
}

///|
impl @adapter_api.DanmakuTransformer for IdEchoTransformer with fn info(self) {
  {
    id: self.id,
    version: "1",
    platform: "fake",
    carrier: "json",
    format_version: None,
    source: None,
  }
}

///|
impl @adapter_api.DanmakuTransformer for IdEchoTransformer with fn export_bytes(
  self,
  batch : @v3.DanmakuBundle,
) -> Bytes raise {
  ignore(self)
  let sb = StringBuilder()
  let mut first = true
  for r in batch.records {
    if !first {
      sb.write_char(',')
    }
    first = false
    sb.write_string(r.id)
  }
  @utf8.encode(sb.to_string())
}

///|
fn id_echo_registry() -> @adapter_api.Registry {
  let reg = @adapter_api.Registry::new()
  reg.register(FakeAdapter::new("test.id.aaa", "aaa", "A"))
  reg.register_transformer(IdEchoTransformer::new("test.id.out"))
  reg
}

///|
test "convert：record id 由注入 provider 的 seed 决定——同 seed 同 id，异 seed 异 id" {
  let reg = id_echo_registry()
  let same1 = convert(
    @utf8.encode("A-one"),
    Explicit("test.id.aaa"),
    "test.id.out",
    reg,
    @identity.DeterministicRecordIdProvider::new(11L),
    make_options(),
  )
  let same2 = convert(
    @utf8.encode("A-one"),
    Explicit("test.id.aaa"),
    "test.id.out",
    reg,
    @identity.DeterministicRecordIdProvider::new(11L),
    make_options(),
  )
  let diff = convert(
    @utf8.encode("A-one"),
    Explicit("test.id.aaa"),
    "test.id.out",
    reg,
    @identity.DeterministicRecordIdProvider::new(22L),
    make_options(),
  )
  let ids_same1 = @utf8.decode(same1.bytes.clamped_view())
  let ids_same2 = @utf8.decode(same2.bytes.clamped_view())
  let ids_diff = @utf8.decode(diff.bytes.clamped_view())
  // 同 seed → 同 record id
  assert_eq(ids_same1, ids_same2)
  // 异 seed → 异 record id。若 convert 忽略注入 provider（回归为固定种子），
  // 此处相等而失败——正可捕获该回归。
  assert_true(ids_same1 != ids_diff)
}
