// Animeko 弹幕语义映射（dan-any v3）。
// 本包自含（适配器子包不依赖其它适配器子包，计划 §8）。
//
// == 依据（open-ani/animeko @ 5bc9006 官方仓库）==
// - danmaku/api/src/commonMain/kotlin/DanmakuInfo.kt
//     DanmakuContent{playTimeMillis: Long, color: Int, text: String, location: DanmakuLocation}
//     DanmakuLocation = TOP / BOTTOM / NORMAL
//     DanmakuInfo{id, serviceId, senderId, content}
// - danmaku/ui/src/commonMain/kotlin/StyledDanmaku.kt:53-55
//     Color(0xFF_00_00_00L or presentation.danmaku.color.toUInt().toLong())
//   → color 是 RGB Int，渲染时补 0xFF alpha；-1(0xFFFFFFFF) 与 16777215(0x00FFFFFF) 都成不透明白
// - danmaku/ui/src/commonMain/kotlin/FloatingDanmakuTrack.kt
//     left() = trackWidth - distanceX；isGone() = right() <= 0
//   → NORMAL 从右向左消失 = PLACEMENT_SCROLL_RTL
// - client/src/commonMain/gen/me/him188/ani/client/apis/DanmakuAniApi.kt
//     GET /v1/danmaku/{episodeId}?maxCount&fromTime&toTime → {"danmakuList":[...]}
//     maxCount 默认 8000、fromTime 默认 0、toTime 默认 -1（负数=不限）
// - app-data/src/commonMain/kotlin/domain/danmaku/DanmakuSanitizer.kt
//     换行 → 空格 是**渲染层**行为（只在播放时调用），不改数据 → v3 保留原文
// - app-data/schemas/*/AniDatabase/*.json（v18–v29 逐版 diff）
//     danmaku 表 10 列，列集自 v18 起未变
//
// == 字段去向总表（详见设计文档 §5/§6）==
//
// | 源字段                                   | v3 去向 |
// |-----------------------------------------|---------|
// | id (UUID)                               | DanmakuRecord.id + source_danmaku.id |
// | senderId (UUID)                         | Author.id{domain="animeko"}；空→anonymous |
// | danmakuInfo.playTime (ms)               | time.position_ms（负数/超 uint32 → FieldLoss + 置空） |
// | danmakuInfo.color (RGB int)             | font.color_argb = 0xFF000000 | 低24位；原值进 animeko.raw |
// | danmakuInfo.text                        | content.body = Text（原文，不 trim） |
// | danmakuInfo.location                    | Placement（TOP/BOTTOM/NORMAL；其它 → FieldLoss + 跳过） |
// | 整个原始 item / 整行                     | animeko.raw（整段 JSON，保 -1 与未建模键） |
// | subjectId/episodeId (db)                | source_media.media_id = "subjectId:episodeId" + animeko.source |
// | serviceId/presentationServiceId (db)    | animeko.source（presentationServiceId 是真来源平台） |
// | —                                       | 不发 send_time/size_px/opacity/bold/WeightSignal（来源无此数据） |

///|
/// 来源平台命名空间
pub const ANIMEKO_PLATFORM : String = "animeko"

///|
/// 记录级原始数据载荷（json：整个 item；db：整行 {列名: 原值}）
pub const ANIMEKO_EXT_RAW : String = "animeko.raw"

///|
/// DB 来源列载荷（serviceId / presentationServiceId / subjectId / episodeId）
pub const ANIMEKO_EXT_SOURCE : String = "animeko.source"

///|
/// DB WAL 处理事实（{"wal":bool}）
pub const ANIMEKO_EXT_WAL : String = "animeko.wal"

///|
/// 内嵌还原标记载荷（导出→重导入路径识别）
pub const ANIMEKO_EXT_RESTORED : String = "animeko.restored_carrier"

///|
/// 内嵌记录的 per-item JSON 载体字段名
pub const ANIMEKO_DAN_ANY_FIELD : String = @dan_any.DAN_ANY_KEY

///|
/// 内嵌 carrier 的有损标记串
pub const ANIMEKO_LOSSY_FLAG : String = @dan_any.LOSSY

///|
/// 不透明掩码（ARGB 的 alpha 通道）
const ARGB_OPAQUE : UInt32 = 4278190080U

///|
/// 0xRRGGBB 上限
const RGB_MAX : Int64 = 16777215L

///|
/// uint32 毫秒上限（约 49.7 天）
const POS_MAX : Int64 = 4294967295L

///|
/// Animeko `DanmakuLocation` → v3 Placement。
/// NORMAL 走 FloatingDanmakuTrack（从右向左消失）→ SCROLL_RTL。
/// 非法值返回 None：调用方记 FieldLoss 并跳过该条，不静默折叠（计划「不静默丢字段」）。
pub fn location_to_placement(s : String) -> @v3.Placement? {
  match s {
    "TOP" => Some(@v3.Placement::PLACEMENT_TOP)
    "BOTTOM" => Some(@v3.Placement::PLACEMENT_BOTTOM)
    "NORMAL" => Some(@v3.Placement::PLACEMENT_SCROLL_RTL)
    _ => None
  }
}

///|
/// v3 Placement → Animeko `DanmakuLocation`。
/// Animeko 只有单向滚动：SCROLL_LTR 无对应值 → 折叠为 NORMAL，调用方记导出损失。
pub fn placement_to_location(p : @v3.Placement) -> String {
  match p {
    @v3.Placement::PLACEMENT_TOP => "TOP"
    @v3.Placement::PLACEMENT_BOTTOM => "BOTTOM"
    _ => "NORMAL"
  }
}

///|
/// Animeko `color`（Int，RGB）→ v3 `color_argb`。
/// 渲染端 `Color(0xFF000000 or color.toUInt())`：-1 与 16777215 都成不透明白，
/// 故只取低 24 位再补 0xFF alpha。
pub fn color_to_argb(c : Int64) -> UInt32 {
  ARGB_OPAQUE | (c & RGB_MAX).to_uint()
}

///|
/// v3 `color_argb` → Animeko `color`（低 24 位）。
/// 原始 -1 形态由导出侧回放 `animeko.raw` 保证，此函数只给无原始值时用。
pub fn argb_to_color(a : UInt32) -> Int64 {
  (a & 16777215U).to_int64()
}

///|
/// 颜色原值是否落在官方语义内（-1 或 0..0xFFFFFF）
pub fn is_legal_color(c : Int64) -> Bool {
  c == -1L || (c >= 0L && c <= RGB_MAX)
}

///|
/// 毫秒时间 → position_ms。负数/超 uint32 → None（不静默截断，计划 §5.2）。
pub fn playtime_to_position_ms(v : Int64) -> UInt32? {
  if v >= 0L && v <= POS_MAX {
    Some(v.to_uint())
  } else {
    None
  }
}

///|
/// DB 行 → 媒体标识。Animeko 的媒体粒度是「条目 + 剧集」，两列都参与身份材料。
pub fn subject_episode_media_id(subject_id : Int64, episode_id : Int64) -> String {
  "\{subject_id}:\{episode_id}"
}

///|
/// 内嵌解析结果（转发 core dan_any 同名类型）
pub type DanAnyDecodeResult = @dan_any.DanAnyDecodeResult

///|
/// 解析内嵌串（hex(DanmakuRecord) 或 "lossy"）；Restored 已复核 content_digest
pub fn decode_dan_any(input : String) -> DanAnyDecodeResult {
  @dan_any.decode_embedded(input)
}

///|
/// 序列化标准弹幕记录为内嵌串
pub fn encode_dan_any(r : @v3.DanmakuRecord) -> String raise {
  @dan_any.encode_embedded(r)
}

///|
/// v1/v2 升级产物 + 运行时检出有损 → 反向导出必须带显式有损标记（计划 §23）
pub fn is_upgrade_lossy(o : @v3.OriginRecord) -> Bool {
  @dan_any.is_upgrade_lossy(o)
}

///|
/// 产物客户端信息（转发 core dan_any.ClientInfo）
pub type ClientInfo = @dan_any.ClientInfo

///|
/// 当前实现的 transformer → 客户端信息（data = 媒体编号）
pub fn client_info(
  transformer : String,
  transformer_version : String,
  data : String,
) -> ClientInfo {
  @dan_any.ClientInfo::for_transformer(transformer, transformer_version, data)
}

///|
/// 反向转换器内嵌模式（与 youku/baha 同构）
#derive(Eq, Debug)
pub(all) enum AnimekoEmbedMode {
  Embed
  Lossy
  Pure
}
