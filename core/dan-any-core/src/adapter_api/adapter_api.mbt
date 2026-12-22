// Adapter / Transformer API（计划 §6.3、§6.4、§9 P3 前三项）。
//
// 约束：
// - Adapter 只接收原始 Bytes，输出 DanmakuBundle；不写数据库、不合并记录。
// - 格式检测（detect）只是优化提示，不能替代真正解析。
// - 导入结果必须包含保真信息（DanmakuBundle.preservation + OriginRecord.fidelity）。
// - 原始字节与 decode 同时发生（runtime 会丢弃未知字段，Raw 层兜底）。
// - 注册表只做显式注册，不扫描自动加载。

///|
/// 适配器元信息
#derive(Eq, Debug)
pub(all) struct AdapterInfo {
  id : String // 不透明唯一标识，如 "dan_any.adapter.danuni-v2-json"
  version : String // 适配器实现版本
  platform : String // 来源平台/命名空间，如 "danuni"
  carrier : String // 载体/载体格式，如 "json" / "pb" / "xml"
  format_version : String? // 载体版本，如 danuni 的 "v2"/"v3"；无版本为 None
  source : String? // 端点/来源细分，如 "segment"/"command"/"up"/"db"；文件导入为 None
}

///|
/// 适配器错误（结构化，计划 §6.2）
#derive(Eq, Debug)
pub(all) suberror AdapterError {
  UnsupportedFormat // detect 未通过 / 结构不符
  MalformedInput(String) // 输入畸形（带定位信息）
  UnsupportedFeature(String)
  /// 有损转换产物（携带 dan-any 有损标记）的重导入被拒绝（2026-11-28 反向转换器定案：
  /// 有损转换的弹幕不允许反向还原，返回专门错误码）
  LossyReimportRejected(String)
}

///|
/// 错误的可读文本
pub fn AdapterError::message(self : AdapterError) -> String {
  match self {
    UnsupportedFormat => "unsupported format"
    MalformedInput(m) => m
    UnsupportedFeature(m) => m
    LossyReimportRejected(m) => m
  }
}

///| 展示用格式标识：`platform.carrier` 或 `platform.version.carrier`
pub fn AdapterInfo::format_string(self : AdapterInfo) -> String {
  let base = match self.format_version {
    Some(v) => "\{self.platform}.\{v}.\{self.carrier}"
    None => "\{self.platform}.\{self.carrier}"
  }
  match self.source {
    Some(s) => "\{base}.\{s}"
    None => base
  }
}

///|
/// 弹幕导入适配器
pub(open) trait DanmakuAdapter : StreamParsable {
  ///| 元信息
  fn info(self : Self) -> AdapterInfo
  ///| 格式检测（提示性；实现仍须对解析失败返回 MalformedInput）
  fn detect(self : Self, bytes : Bytes) -> Bool
  ///| 原始字节 → DanmakuBundle。record id 由 Provider 提供（计划 §5.3）。
  fn import_bytes(self : Self, bytes : Bytes, idp : &@identity.RecordIdProvider) -> @v3.DanmakuBundle raise
  ///| 带可选配置载荷导入（空字节委托 import_bytes）。
  fn import_bytes_with_config(
    self : Self,
    bytes : Bytes,
    idp : &@identity.RecordIdProvider,
    config : Bytes,
  ) -> @v3.DanmakuBundle raise = _
}

impl DanmakuAdapter with fn import_bytes_with_config(
  self,
  bytes : Bytes,
  idp : &@identity.RecordIdProvider,
  config : Bytes,
) -> @v3.DanmakuBundle raise {
  if config.length() > 0 {
    raise AdapterError::UnsupportedFeature("adapter does not accept config: \{self.info().id}")
  }
  self.import_bytes(bytes, idp)
}

///|
/// 导出转换器（Transformer 最小形态；CapabilityReport/严格模式待完整 P3 扩展）
pub(open) trait DanmakuTransformer {
  ///| 元信息
  fn info(self : Self) -> AdapterInfo
  ///| DanmakuBundle（records/origins/links/signals）→ 目标格式字节。
  ///| 不支持的效果由实现报告（损失报告/异常），不静默丢失。
  fn export_bytes(self : Self, batch : @v3.DanmakuBundle) -> Bytes raise
  ///| 带可选配置载荷导出（空字节委托 export_bytes）。
  fn export_bytes_with_config(
    self : Self,
    batch : @v3.DanmakuBundle,
    config : Bytes,
  ) -> Bytes raise = _
}

impl DanmakuTransformer with fn export_bytes_with_config(
  self,
  batch : @v3.DanmakuBundle,
  config : Bytes,
) -> Bytes raise {
  if config.length() > 0 {
    raise AdapterError::UnsupportedFeature("transformer does not accept config: \{self.info().id}")
  }
  self.export_bytes(batch)
}

///| 分片导出的一步：Running 表示还没跑完（processed/total 供进度显示），Done 表示已产出完整结果。
pub(all) enum ExportStep {
  Running(Int, Int)
  Done(Bytes)
}

///|
/// 显式注册表：只注册需要的适配器，不强制加载全部实现（计划 §8）
pub struct Registry {
  adapters : Map[String, &DanmakuAdapter]
  transformers : Map[String, &DanmakuTransformer]
  native_downgrades : Map[String, NativeDowngradeFn]
  weight_formulas : Map[String, WeightFormulaProfile]
}

///|
pub fn Registry::new() -> Self {
  {
    adapters: Map([]),
    transformers: Map([]),
    native_downgrades: Map([]),
    weight_formulas: Map([]),
  }
}

///|
pub fn Registry::register(self : Registry, adapter : &DanmakuAdapter) -> Unit {
  self.adapters[adapter.info().id] = adapter
}

///|
/// 按 id 取已注册适配器
pub fn Registry::get(self : Registry, id : String) -> &DanmakuAdapter? {
  self.adapters.get(id)
}

///|
/// 已注册适配器列表（注册序）
pub fn Registry::list(self : Registry) -> Array[AdapterInfo] {
  self.adapters.values().map(a => a.info()).collect()
}

///|
/// 注册导出转换器（`info().id` 为 transformer id）
pub fn Registry::register_transformer(self : Registry, transformer : &DanmakuTransformer) -> Unit {
  self.transformers[transformer.info().id] = transformer
}

///|
/// 按 transformer id 取已注册转换器
pub fn Registry::get_transformer(self : Registry, id : String) -> &DanmakuTransformer? {
  self.transformers.get(id)
}

///|
/// 已注册转换器列表（注册序）
pub fn Registry::list_transformers(self : Registry) -> Array[AdapterInfo] {
  self.transformers.values().map(t => t.info()).collect()
}

///| 依次尝试所有已注册适配器的 detect，返回首个命中的适配器（无则 None）。

///|
/// 命中结果仍需以真正解析为准（detect 不可替代解析）。
pub fn Registry::detect(self : Registry, bytes : Bytes) -> &DanmakuAdapter? {
  for adapter in self.adapters.values() {
    if adapter.detect(bytes) {
      return Some(adapter)
    }
  }
  None
}

///| 统一流式导入能力：所有 adapter 实现此 trait，返回有状态的流式会话。
///|
/// `parse_stream(adapter)` 是统一入口，返回 `ChunkAccumulatingStream`：
/// 逐块累积后委托 adapter.import_bytes，保真/语义与整块路径完全一致。
/// 载体特化（SQLite / ASS / PB 分段）可在自己的 new_stream 中返回自定义会话对象
/// （实现 StreamSession trait），接口与调度保持不变。
pub(open) trait StreamParsable {
  ///| 创建该 adapter 的流式会话（有状态；由调用方持有直到 EOF）。
  fn new_stream(self : Self) -> ChunkAccumulatingStream
}

///| 统一入口：任何 adapter 都以同一方式创建流式会话。
pub fn parse_stream(adapter : &DanmakuAdapter) -> ChunkAccumulatingStream {
  StreamParsable::new_stream(adapter)
}

///| 通用流式会话：所有 adapter 共用。
///| 逐块累积后委托 adapter.import_bytes（等价性由 chunk 边界测试保证）。
pub struct ChunkAccumulatingStream {
  adapter : &DanmakuAdapter
  normalized : Buffer
}

pub fn ChunkAccumulatingStream::new(adapter : &DanmakuAdapter) -> Self {
  { adapter, normalized: Buffer() }
}

pub fn ChunkAccumulatingStream::info(self : Self) -> AdapterInfo {
  self.adapter.info()
}

///| 喂一块输入（可在任意字节边界切分）。
pub fn ChunkAccumulatingStream::push(self : Self, chunk : Bytes) -> Unit {
  self.normalized.write_bytesview(chunk[:])
}

///| EOF：返回 DanmakuBundle。
pub fn ChunkAccumulatingStream::finish(self : Self, idp : &@identity.RecordIdProvider) -> @v3.DanmakuBundle raise {
  self.adapter.import_bytes(self.normalized.to_bytes(), idp)
}
