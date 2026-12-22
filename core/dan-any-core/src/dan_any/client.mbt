// dan_any 产物客户端信息（唯一归属处，2026-11-28 用户定案）。
//
// 导出某种弹幕格式时，文件里除了弹幕数据本身，还要附带"这个文件是哪个客户端、
// 什么版本产生的"这类元信息（便于后续自动迁移、判断产物来源）。此前三种载体各
// 写各的（旧名为 XML `<danany>` 元素 / PB `danany_client` 字段 / ddplay·baha JSON
// 根级 `danuni` 键，且版本串在三处各自拼接）；现统一收敛到本包。
//
// 命名空间：一律 `dan_any`（能全用下划线就 dan_any；proto package 亦为 dan_any.v3）。
//   - 载体键名：XML `<dan_any .../>` / PB `dan_any_client`(1000) / JSON 根键 `dan_any`
//   - per-record 私有键：XML 属性 `dan_any` / PB `dan_any_ext`(1000)+`dan_any_lossy`(1001)
//     / JSON 字段 `dan_any`（2026-11-30 号段修正：私有扩展一律 ≥1000）
//   - 扩展载荷类型：`dan_any.upgrade.tip`
//   - adapter/transformer id：`dan_any.adapter.*` / `dan_any.transformer.*`
//   保留不改：git 仓库名 dan-any、MoonBit 模块名 ani-uni/dan-any-*、上游 proto 契约。
//
// 内容：结构化客户端信息（不再是 "moonbit dan-any v3 (id/ver)" 单串）：
//   {"client":"dan-any","impl":"mbt","version":"0.1.0",
//    "transformer":"dan_any.transformer.bili-xml","transformer_version":"0.1.0",
//    "data":"<chatid / episodeId / mediaId>"}
// `data` 是来源媒体编号的提示值（各格式自行决定语义），仅供迁移参考。
//
// v1/v2 升级标记另走 `danuni` 键（meassage/version/data，v2 DanUniConvertTip 原样），
// 键名与产品标记分开后，不再需要用 version 字符串前缀猜测是哪一种。

///|
/// 客户端名（产品名；保留连字符形式，与仓库/发布名一致）
pub const CLIENT : String = "dan-any"

///|
/// 实现名：mbt = MoonBit 实现（区分未来的 js/rs 等实现）
pub const IMPL : String = "mbt"

///|
/// 客户端实现版本（唯一处；与 moon.mod 各模块 version 同步，发布时统一更新）
pub const CLIENT_VERSION : String = "3.6.0"

///|
/// 产物标记的载体键名 / per-record 私有键名（XML 元素与属性、PB 字段前缀、JSON 键共用）
pub const DAN_ANY_KEY : String = "dan_any"

///|
/// per-record 有损标记的哨兵值（"dan_any":"lossy"）；重导入将返回
/// AdapterError::LossyReimportRejected（有损产物不允许反向还原）
pub const LOSSY : String = "lossy"

///|
/// v1/v2 升级标记扩展的 payload_type（挂在 OriginRecord.extensions 上）
pub const UPGRADE_TIP_TYPE : String = "dan_any.upgrade.tip"

///|
/// v1/v2 升级标记在载体里的键名（v2 DanUniConvertTip 原样保留，便于迁移工具单套解析）
pub const UPGRADE_TIP_KEY : String = "danuni"

///|
/// 产物客户端信息（结构化；字段顺序即 JSON/XML 的写出顺序）
#derive(Eq, Debug)
pub(all) struct ClientInfo {
  client : String
  /// 字段名避开 MoonBit 关键字 `impl`（JSON/XML 键仍写 "impl"）
  impl_ : String
  version : String
  transformer : String
  transformer_version : String
  data : String
}

///|
/// 显式构造
pub fn ClientInfo::make(
  client : String,
  impl_ : String,
  version : String,
  transformer : String,
  transformer_version : String,
  data : String,
) -> Self {
  { client, impl_, version, transformer, transformer_version, data }
}

///|
/// 当前实现的 transformer 产出的客户端信息（CLIENT/IMPL/CLIENT_VERSION 自动填充）
pub fn ClientInfo::for_transformer(
  transformer : String,
  transformer_version : String,
  data : String,
) -> Self {
  {
    client: CLIENT,
    impl_: IMPL,
    version: CLIENT_VERSION,
    transformer,
    transformer_version,
    data,
  }
}

///|
/// 字段列表（唯一写出口径：JSON 与 XML 均由此派生，保证两者键名一致）
pub fn ClientInfo::fields(self : ClientInfo) -> Array[(String, String)] {
  [
    ("client", self.client),
    ("impl", self.impl_),
    ("version", self.version),
    ("transformer", self.transformer),
    ("transformer_version", self.transformer_version),
    ("data", self.data),
  ]
}

///|
/// 人类可读描述（用于导入侧 preservation note）
pub fn ClientInfo::describe(self : ClientInfo) -> String {
  "\{self.client} (\{self.impl_}) \{self.version} / transformer \{self.transformer} \{self.transformer_version}"
}

///|
/// JSON 编码（PB `dan_any_client` 与 ddplay/baha 根级 `dan_any` 键共用）
pub fn ClientInfo::to_json(self : ClientInfo) -> String {
  let m : Map[String, @json.Json] = Map([])
  for pair in self.fields() {
    m[pair.0] = @json.Json::string(pair.1)
  }
  @json.Json::object(m).stringify()
}

///|
/// 便捷构造：当前实现的 transformer → JSON 字符串
pub fn client_json(
  transformer : String,
  transformer_version : String,
  data : String,
) -> String {
  ClientInfo::for_transformer(transformer, transformer_version, data).to_json()
}

///|
/// JSON 解析（缺字段按空串；非对象/解析失败 → None，导入侧据此认为"不是 dan-any 产物"）
pub fn ClientInfo::from_json(text : String) -> Self? {
  if text == "" {
    return None
  }
  let parsed : Result[@json.Json, Error] = try Ok(@json.parse(text)) catch {
    e => Err(e)
  }
  match parsed {
    Ok(@json.Json::Object(m)) => {
      // 结构化产物的六个字段恒存在：缺任一字段视为非本实现产物，
      // 不为旧口径/手写 JSON 做缺省填充（v3 未发布，无旧产物需要兼容）。
      let get = fn(k : String) -> String? {
        match m.get(k) {
          Some(@json.Json::String(s)) => Some(s)
          _ => None
        }
      }
      match (
        get("client"),
        get("impl"),
        get("version"),
        get("transformer"),
        get("transformer_version"),
        get("data"),
      ) {
        (Some(client), Some(impl_), Some(version), Some(transformer), Some(tv), Some(data)) =>
          Some(ClientInfo::make(client, impl_, version, transformer, tv, data))
        _ => None
      }
    }
    _ => None
  }
}

///|
/// 便捷解析：JSON 字符串 → 客户端信息
pub fn client_info_from_json(text : String) -> ClientInfo? {
  ClientInfo::from_json(text)
}

///|
/// v1/v2 升级产物 + 运行时检出有损（语义 PARTIAL/UNKNOWN）——该记录反向导出时
/// 必须携带显式有损标记（dan_any="lossy" / dan_any_lossy=true），不得作为原生行直转。
///
/// 原生平台行（无升级标记）即使有损也不带标记（行本身是原始证据，EXACT_BYTE 兜底）。
pub fn is_upgrade_lossy(
  o : @v3.OriginRecord,
  metas? : Array[@v3.OriginMeta] = [],
) -> Bool {
  let eff_fid = @json_ext.origin_fidelity(metas, o)
  let sem_lossy = match eff_fid {
    Some(f) =>
      f.semantic_fidelity == @v3.FIDELITY_PARTIAL ||
      f.semantic_fidelity == @v3.FIDELITY_UNKNOWN
    None => false
  }
  sem_lossy && @json_ext.find_origin_ext(metas, o, UPGRADE_TIP_TYPE) is Some(_)
}
