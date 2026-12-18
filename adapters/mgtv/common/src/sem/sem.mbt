// 芒果TV（MGTV / 芒果TV / hunantv / imgo）弹幕 JSON 语义映射辅助。
// 本包自含（适配器子包不依赖其它适配器子包，计划 §8）。
//
// == 探测义务落点：v2 源码 + 两个官方 APK + 官方 PC 前端 + 线上真实样本四方核对 ==
// 依据（2026-11-29，详见仓库外 mgtv-research/mgtv-api-research.md）：
// - v2 源码：git show main:src/adapters/mgtv.ts（MgtvAdapter / MgtvMetadata）、
//   main:src/core/dm-extra.ts（ExtraMgtv）、main:src/utils/transMode.ts（fmt="mgtv"）
// - 官方 APK（androguard 拆包，两份互证）：
//   * APHONE 9408100（2026-11-13）：com/hunantv/player/barrage/entity/MgtvDanmakusEntity$ItemInfo
//     **58 字段** —— 生产实现，本适配器唯一字段基准
//   * APAD 7516100（2026-02-10）：同名类 **37 字段**（APHONE 的子集，少 21 个字段），
//     com/imgo/vplayer/barrage/entities/... 35 字段
//   * TypeValue / PosValue / FontSize / SpeedSize 枚举常量已从 clinit 解出（见下）
//   * RenderManager.createDanmaku：v2_position 1→TOP、2→BOTTOM、其余→Roll
// - 官方 PC 前端：`https://s1.hitv.com/libs/??vplayer/9.0.8/vplayer.min.js`（内联 libs）
//   含 Ue/ut 枚举、al() 渐变函数、setHover()（v2_hovering*1e3）、setBack()（-1 判据）、
//   loadDanmu() 合并去重（丢 LIGHT_SIGN、按 ids 去重、按 time 排序）
// - 线上真实样本（2026-11-29 实测）：
//   * bullet-ali.hitv.com CDN 分片 342 条（含 v2_up_count 271/uname 86/up_out 4/v2_position 4）
//   * cdn/opbarrage + 全程翻页 235 条（type 分布 0/3/9/12/14/16/18 共 7 种）
//
// == 载体形态：三种 envelope，同一 item 结构 ==
// 1) bullet-{ali,ws}.hitv.com/{cdn_version}/{page}.json       （CDN 分片，60s/片）
// 2) GET galaxy.bz.mgtv.com/cdn/opbarrage?vid&pid&cid&time&allowedRC=1
// 3) GET galaxy.bz.mgtv.com/rdbarrage?vid&cid&time
// 三者都是 {"status":0,"msg":..,"seq":..,"data":{"next","interval","total"?,"items":[...]}}。
// **rdbarrage 的 item 没有 id/uuid/v2_up_count，用 `up` 代替 v2_up_count**（不是可空超集）。
//
// == 已彻底排除 protobuf 载体（2026-11-29，两个 APK 共 54 dex 穷举）==
// - 全部 GeneratedMessageLite 子类只有三组：com.mgtv.im.model.MgImMsg$*（IM 长连接，
//   CMD_TYPE 30 个值无任何 barrage 命令）、com.hunantv.media.drm.protoc.WidevinePsshData、
//   com.dm.sl.Xhdt$*（XHRPData.proto = 埋点请求回放，非弹幕；仅 APHONE 存在）
// - 弹幕包内 protobuf 调用点（parseFrom/newBuilder/CodedInputStream/MessageLite/
//   JsonFormat/application/x-protobuf）命中 0
// - 线上：CDN 的 .pb/.pbf/.bin/.proto/.dat/.gz/.zst 全 404；opbarrage/rdbarrage 用
//   Accept: application/x-protobuf 仍返回 application/json
// - 两个 APK 的 google/protobuf/*.proto 差异全部是上游版本漂移（go_package 路径、
//   注释、空白、Java 示例），零 schema 差异
// 故 **不实现 mgtv-pb**：自造 proto 会违反"绝不占用平台未知字段号"与"不伪造"原则。
//
// == 字段去向总表（58 字段，APHONE 为准）==
//
// | 源字段                | 类型      | v2 语义                    | v3 去向 |
// |----------------------|-----------|----------------------------|---------|
// | id (int64 > 2^53)    | number    | String(item.id) → extra     | **不解析数字**（JS/MoonBit 数字已损精度）；原样进 mgtv.raw.ids |
// | ids (string)         | string    | extra.mgtv.ids              | **DanmakuRecord 来源身份**（source_danmaku.id）+ origin_id_v1 材料（**不进 mgtv.raw**，避免重复） |
// | type                 | number    | **完全丢弃**                | **分层映射 Tag**（见 type_to_tags）+ mgtv.raw.type |
// | uid                  | number    | senderID=UniID(uid)         | Author.id{domain="mgtv"}（0→anonymous）（**不进 mgtv.raw**；导出 Int64 全程——实测 183/342 条超 2^31-1） |
// | uuid                 | string    | extra.mgtv.uuid             | mgtv.raw.uuid（设备 UUID，不是用户身份） |
// | content              | string    | content                     | content.body（空文本跳过 + FieldLoss；type 需特殊渲染时 Native） |
// | time                 | number(ms) | progress=Number(item.time)  | DanmakuTime.position_ms（**已是毫秒**，整数直取） |
// | v2_position          | number    | transMode → Normal/Top/Bottom | Placement（0/缺省→SCROLL_RTL、1→TOP、2→BOTTOM；越界 UNSPECIFIED + FieldLoss）+ mgtv.raw.v2_position |
// | v2_color.color_left  | {r,g,b}   | 左端色（clampColor）        | FontStyle.color_argb（三通道全合法才用）+ mgtv.color 原始双端 |
// | v2_color.color_right | {r,g,b}   | 右端色（仅单色判据）        | 全 = -1 → 纯色；否则渐变 → mgtv.color 完整双端 + FieldLoss |
// | v2_color.color_content | string  | 未映射                      | mgtv.color 原样（颜色中文名） |
// | v2_background        | {r,g,b}   | **丢弃**                    | mgtv.background（任一分量 -1 = 不画背景，官方判据） |
// | v2_hovering          | number(秒) | **丢弃**                   | mgtv.hovering_seconds（官方 ×1000 得停留毫秒） |
// | v2_up_count          | number    | **自造 ceil(log2(n+1))→1..10** | **不生成 WeightSignal**；mgtv.signals 原值（用户 2026-11-29 定案） |
// | up_out               | string    | **丢弃**                    | mgtv.raw.up_out（"1"=点赞外显） |
// | isPraised            | bool      | **丢弃**                    | mgtv.raw.is_praised（客户端状态，非服务端事实） |
// | uname                | string    | **丢弃**                    | Author.name + mgtv.raw.uname（角色/明星弹幕才有，实测 86/342） |
// | avatar               | string    | **丢弃**                    | mgtv.raw.avatar（头像 URL） |
// | avatarFrame          | string    | **丢弃**                    | mgtv.raw.avatar_frame（头像框） |
// | avatarFrameType      | number    | **丢弃**                    | mgtv.raw.avatar_frame_type |
// | badgeBg / badgeIcon / badgeTitle | string | **丢弃**        | mgtv.badge（hasBadge = badgeIcon&&badgeTitle 均非空） |
// | medalId              | number    | **丢弃**                    | mgtv.medal.id（type=12/LOCAL_MEDAL 才有） |
// | medal_level          | string    | **丢弃**                    | mgtv.medal.level |
// | flag                 | number    | **丢弃**                    | mgtv.decor.flag（主题位图，见 flag_to_theme_kind）+ 派生 theme_kind |
// | flag_avatar          | string    | **丢弃**                    | mgtv.raw.flag_avatar |
// | themeId              | string    | **丢弃**                    | mgtv.theme.id |
// | typeData             | string(JSON) | **丢弃**                  | mgtv.type_data（特效参数 JSON-in-string，原样；不解释，避免猜测 bType 语义） |
// | canvasImg            | string    | **丢弃**                    | mgtv.canvas_img（type=9 像素弹幕画布图） |
// | extInfo              | string    | **丢弃**                    | mgtv.raw.ext_info |
// | voice_url            | string    | **丢弃**                    | mgtv.voice_url（type=4 社交明星语音） |
// | pk_id / pk_role_id   | number    | **丢弃**                    | mgtv.raw.pk（PK 阵营） |
// | teamId               | number    | **丢弃**                    | mgtv.raw.team_id |
// | videoId              | string    | **丢弃**                    | mgtv.raw.video_id |
// | isNewYearBarrage     | bool      | **丢弃**                    | mgtv.raw.is_new_year |
// | isLocalResource      | bool      | **丢弃**                    | mgtv.raw.is_local_resource（本地资源标记，配合 flag=9） |
// | fromH5Self           | bool      | **丢弃**                    | mgtv.raw.from_h5_self（H5 端自产） |
// | alpha                | number    | **丢弃**                    | mgtv.raw.alpha（==Lt51/c.b 时为 INVISIBLE；255=正常） |
// | barrageTextSize      | number    | **丢弃**                    | mgtv.raw.barrage_text_size（主题/本地弹幕字号，非通用字号） |
// | duration             | string    | **丢弃**                    | mgtv.raw.duration（停留时长，本地/广告弹幕用） |
// | padding / canScale   | number/bool | **丢弃**                  | mgtv.raw.ad_layout（广告弹幕版式） |
// | left/top/right/bottom | number(px) | **丢弃**                 | mgtv.raw.ad_layout（广告弹幕坐标） |
// | adFirstDuration / adFirstView / adView | num/bool | **丢弃**  | mgtv.raw.ad_layout（广告首屏控制） |
// | ipStationBarrageExtInfo | object | **丢弃**                   | mgtv.raw（保持原键名 `ipStationBarrageExtInfo`，对象原样） |
// | nativeThemeData      | object    | **丢弃**                    | mgtv.raw（保持原键名 `nativeThemeData`，对象原样） |
// | nativeMgCardThemeData | object   | **丢弃**                    | mgtv.raw（保持原键名 `nativeMgCardThemeData`，对象原样） |
// | moodBitmap / medalIconBitmap / avatarBitmap | Bitmap | **丢弃**（本地解码结果）| 不进扩展（二进制资源非线上字段，原始 JSON 无） |
// | specialCallback / view / specialCallback | object | **丢弃**（本地）  | 不进扩展（运行时对象） |
// | （无发送时间字段）    | —         | ctime=导入时刻（伪造）      | **send_time 不置**（不伪造，计划 §5.2） |
// | 适配器入参 vid/cid    | —         | SOID=def_mgtv+{vid}-{cid}   | with_media_id() → MediaIdentifier{platform, media_id="vid-cid"} |
//
// == 与 v2 的有意差异（用户 2026-11-29 定案）==
// 1. **`type` 不再丢弃**：v2 把 36 个 type 值全部折叠成普通弹幕。v3 分层映射：
//    * `TAG_INTERACTIVE`：角色(3)/明星(2)/AI官方(6)/社交明星语音(4)/社交明星文字(5)
//      —— 与观众/角色有交互语义，关系由 Processing 建
//    * `TAG_ADVANCED`（+ content Native）：需要特殊渲染而非纯文本
//      —— 广告(1)/VIP像素(9)/勋章(12)/喊话灯牌(13)/波浪(14)/三段式特效(15)/三段式皮肤(16)/
//      三段式舞台(17)/AI创建(18)/抖动(19)/流星(20)/点赞外露(11)/IP驿站(8)/PK(7)
//    * 无 tag：普通(0)、本地镜像(负数)、直播(400/401/402)
//    原始 type 值一律进 mgtv.raw.type（含负数本地镜像，原样保留）。
// 2. **不发 WeightSignal**：v2 的 `ceil(log2(n+1))` 压到 1..10 是 dan-any 自造公式，
//    官方只有原始点赞计数、无权重概念。原始 v2_up_count 进 mgtv.signals。
// 3. **`v2_background`/`v2_hovering`/`alpha`/`up_out`/`typeData`/`canvasImg`/`medalId`/
//    `themeId`/`uname`/`avatar`/`badge*` 全部补齐**（v2 完全未映射）。
// 4. **双色渐变**：单色（color_right 全 = -1）→ color_argb 取 color_left；
//    双色 → color_argb 取 color_left（保底可渲染）+ 完整双端进 mgtv.color + FieldLoss。
//    对齐官方 al() 的双分支判据（不是"缺省 color_right"）。
// 5. **`id` 不解析为数字**：实测 342/342 条 id 超 2^53，JSON number 精度已损；只用 `ids` 串。
// 6. **`v2_position` 越界不静默折叠**（v2 transMode 静默当 Normal）。

///|
/// 来源平台命名空间（v2 PlatformVideoSource.Mgtv = "mgtv"）
pub const MGTV_PLATFORM : String = "mgtv"

///|
/// 默认颜色（v2 defaultUniDM.color = 0xffffff；官方 v2_color 缺失时 Web 端走 CSS 默认白）
pub const MGTV_DEF_COLOR : UInt32 = 16777215U // 0xffffff

///|
/// 颜色端点不可用哨兵：官方 `PureColor` 用 -1 表示"该端点不提供颜色"。
/// 纯色判据是 **color_right 三通道全 = -1**（不是"省略 color_right"），
/// 见官方前端 `al()` 与 `setBack()`。
pub const MGTV_COLOR_ABSENT : Int = -1

// ---------------------------------------------------------------------------
// type 枚举（APHONE com/hunantv/player/barrage/entity/mgenum/TypeValue 常量 + getType() 中文名）
// ---------------------------------------------------------------------------

///|
/// 普通弹幕
pub const MGTV_TYPE_NORMAL : Int = 0

///|
/// 广告弹幕（Android=1；官方 **Web 端用 10000**，两端不一致，导出时按 Android 口径）
pub const MGTV_TYPE_AD : Int = 1

///|
/// 明星弹幕
pub const MGTV_TYPE_STAR : Int = 2

///|
/// 角色弹幕（实测最常见的非普通类型：342 条里 86 条）
pub const MGTV_TYPE_ROLE : Int = 3

///|
/// 社交明星语音弹幕
pub const MGTV_TYPE_MEET_STAR_VOICE : Int = 4

///|
/// 社交明星文字弹幕（官方 Web 枚举名 MANG_TEXT）
pub const MGTV_TYPE_MEET_STAR_TEXT : Int = 5

///|
/// AI 官方弹幕
pub const MGTV_TYPE_AI_OFFICIAL : Int = 6

///|
/// PK 弹幕
pub const MGTV_TYPE_PK : Int = 7

///|
/// IP 驿站弹幕（Android `isIpStation()` 用 type==8 判定）
pub const MGTV_TYPE_IP_STATION : Int = 8

///|
/// VIP 像素弹幕（canvasImg 画布图；**官方 Web 端 loadDanmu 明确丢弃该类型**）
pub const MGTV_TYPE_VIP_PIXEL : Int = 9

///|
/// 点赞外露弹幕
pub const MGTV_TYPE_NORMAL_LIKE : Int = 11

///|
/// 勋章弹幕
pub const MGTV_TYPE_MEDAL : Int = 12

///|
/// 喊话灯牌弹幕
pub const MGTV_TYPE_VOD_SHOUTING : Int = 13

///|
/// 波浪弹幕
pub const MGTV_TYPE_WAVY : Int = 14

///|
/// 三段式特效弹幕
pub const MGTV_TYPE_TRIPLE_EFFECT : Int = 15

///|
/// 三段式皮肤弹幕
pub const MGTV_TYPE_TRIPLE_SKIN : Int = 16

///|
/// 三段式舞台弹幕
pub const MGTV_TYPE_TOW_STAGE : Int = 17

///|
/// AI 创建弹幕
pub const MGTV_TYPE_AI_CREATED : Int = 18

///|
/// 字体抖动特效弹幕
pub const MGTV_TYPE_TREMBLE : Int = 19

///|
/// 流星弹幕
pub const MGTV_TYPE_FALL : Int = 20

///|
/// 直播间用户弹幕
pub const MGTV_TYPE_LIVE_ROOM_USER : Int = 400

///|
/// 直播间主持人弹幕
pub const MGTV_TYPE_LIVE_ROOM_PRESENTER : Int = 401

///|
/// 直播喊话弹幕
pub const MGTV_TYPE_LIVE_ROOM_YELLING : Int = 402

///|
/// type 中文名（官方 `TypeValue.getType(int)` 解出的中文串；未知值返回空串）。
/// 仅用于扩展载荷的可读性与调试，不参与任何语义判断。
pub fn type_label(t : Int) -> String {
  match t {
    0 => "普通弹幕"
    1 => "广告弹幕"
    2 => "明星弹幕"
    3 => "角色弹幕"
    4 => "社交明星语音弹幕"
    5 => "社交明星文字弹幕"
    6 => "AI官方弹幕"
    7 => "PK弹幕"
    8 => "IP驿站弹幕"
    9 => "VIP像素弹幕"
    11 => "点赞外露弹幕"
    12 => "勋章弹幕"
    13 => "喊话灯牌弹幕"
    14 => "波浪弹幕"
    15 => "三段式特效弹幕"
    16 => "三段式皮肤弹幕"
    17 => "三段式舞台弹幕"
    18 => "AI创建弹幕"
    19 => "字体抖动特效弹幕"
    20 => "流星弹幕"
    400 => "直播间用户弹幕"
    401 => "直播间主持人弹幕"
    402 => "直播喊话弹幕"
    -1 => "普通弹幕-本地"
    -2 => "明星弹幕-本地"
    -3 => "角色弹幕-本地"
    -7 => "PK弹幕-本地"
    -12 => "勋章弹幕-本地"
    -13 => "喊话灯牌弹幕-本地"
    -14 => "波浪弹幕-本地"
    -15 => "三段式特效弹幕-本地"
    -16 => "三段式皮肤弹幕-本地"
    -17 => "三段式舞台弹幕-本地"
    -18 => "AI创建弹幕-本地"
    -19 => "抖动弹幕-本地"
    -20 => "流星弹幕-本地"
    236 => "流星弹幕-本地"
    237 => "抖动弹幕-本地"
    238 => "AI创建弹幕-本地"
    239 => "三段式舞台弹幕-本地"
    240 => "三段式皮肤弹幕-本地"
    241 => "三段式特效弹幕-本地"
    242 => "波浪弹幕-本地"
    243 => "喊话灯牌弹幕-本地"
    244 => "勋章弹幕-本地"
    249 => "PK弹幕-本地"
    253 => "角色弹幕-本地"
    254 => "明星弹幕-本地"
    255 => "普通弹幕-本地"
    _ => ""
  }
}

///|
/// `isLocal(type)` 判定集合（官方 `TypeValue.isLocal`）：
/// {-1,-2,-3,-7,-12,-13,-14,-15,-16,-17,-18,-19,-20}
pub fn type_is_local(t : Int) -> Bool {
  match t {
    -1 | -2 | -3 | -7 | -12 | -13 | -14 | -15 | -16 | -17 | -18 | -19 | -20 => true
    _ => false
  }
}

///|
/// type → v3 Tag 分层（用户 2026-11-29 定案）。
///
/// 语义（不是标签字面意思，而是"这条记录在标准模型里最接近哪一类"）：
/// - **TAG_INTERACTIVE**：与观众或剧中角色有交互关系的内容（角色/明星/AI官方/社交明星）。
///   关联目标（回复谁、绑定哪个角色）由 processing 层表达，tag 本身不带 target（§5.3）。
/// - **TAG_ADVANCED**：需要非纯文本渲染的内容（特效/皮肤/主题/画布/语音/广告）。
///   Content 同步置 Native（validator 要求 TAG_ADVANCED 与 native 内容共存）。
/// - 空数组：普通文本弹幕（含全部本地镜像与直播类型）。
///
/// **不使用 TAG_SUBTITLE**（芒果无字幕池概念）与 **TAG_PROTECTED/FROM_LIVE**
/// （`fromH5Self` 等不是受保护/直播来源的等价物，直播 type 400-402 是内容分类不是来源）。
pub fn type_to_tags(t : Int) -> Array[@v3.Tag] {
  let tags : Array[@v3.Tag] = []
  match t {
    // 交互类：角色/明星/AI官方/社交明星语音/社交明星文字
    2 | 3 | 4 | 5 | 6 => tags.push(@v3.Tag::TAG_INTERACTIVE)
    // 特殊渲染类
    1 | 7 | 8 | 9 | 11 | 12 | 13 | 14 | 15 | 16 | 17 | 18 | 19 | 20 =>
      tags.push(@v3.Tag::TAG_ADVANCED)
    // 本地镜像的各特效类型同样需要特殊渲染
    -12 | -13 | -14 | -15 | -16 | -17 | -18 | -19 | -20 | 236 | 237 | 238 | 239 | 240 |
    241 | 242 | 243 | 244 =>
      tags.push(@v3.Tag::TAG_ADVANCED)
    // 普通 / 本地普通 / 本地明星 / 本地角色 / PK本地 / 直播类型：纯文本
    _ => ()
  }
  tags
}

///|
/// 该 type 是否需要 content 走 Native（与 TAG_ADVANCED 共存，validator 一致性要求）。
/// 直接复用 type_to_tags 里的 TAG_ADVANCED 判定，保证两者永不分歧。
pub fn type_needs_native(t : Int) -> Bool {
  type_to_tags(t).contains(@v3.Tag::TAG_ADVANCED)
}

// ---------------------------------------------------------------------------
// v2_position → Placement
// ---------------------------------------------------------------------------

///|
/// v2_position → v3 Placement。
/// 官方 `ut = {ROLL:0, TOP:1, BOTTOM:2}`，`YJ=[ROLL,BOTTOM,TOP]` 白名单；
/// Android `PosValue{SCROLL_RL=0, FIX_TOP=1, FIX_BOTTOM=2}` 且 `createDanmaku` 里
/// 1→DFM5(Top)、2→DFM4(Bottom)、其余→DFM1(Roll)。
/// 越界/未知返回 None（v2 transMode 静默折叠为 Normal；v3 记 FieldLoss 不静默）。
pub fn position_to_placement(pos : Int) -> @v3.Placement? {
  match pos {
    0 => Some(@v3.PLACEMENT_SCROLL_RTL)
    1 => Some(@v3.PLACEMENT_TOP)
    2 => Some(@v3.PLACEMENT_BOTTOM)
    _ => None
  }
}

///|
/// v3 Placement → v2_position（导出用）。
/// 芒果无逆向弹幕表示：SCROLL_LTR 折叠为 0（滚动）。UNSPECIFIED 也写作 0
/// 而不是省略字段——省略会让 Web 端 `e.v2_position &&` 短路，语义等价但字节不同；
/// 恒写 0 保证产物形态与官方原生最接近。
pub fn placement_to_position(p : @v3.Placement) -> Int {
  match p {
    @v3.PLACEMENT_TOP => 1
    @v3.PLACEMENT_BOTTOM => 2
    _ => 0
  }
}

// ---------------------------------------------------------------------------
// flag 位图（主题类）
// ---------------------------------------------------------------------------

///|
/// `flag` 值 → 主题种类名（官方 `isTheme`/`isMgCardTheme`/`isSuperVipTheme`/`isSuper`）。
/// 官方判定还要求 themeId 非空（flag=6/7）或 isLocalResource（flag=9），
/// 本函数只看 flag 值，条件在扩展里原样保留，不做合并判断。
pub fn flag_to_theme_kind(flag : Int) -> String {
  match flag {
    4 => "super"
    6 => "theme"
    7 => "mg_card_theme"
    9 => "super_vip_theme"
    _ => ""
  }
}

// ---------------------------------------------------------------------------
// 颜色
// ---------------------------------------------------------------------------

///|
/// 单个颜色通道合法（官方 `clampColor`：整数且 0..=255）。
/// -1 是"该端点不提供颜色"的哨兵，不算合法通道。
pub fn channel_is_valid(v : Int) -> Bool {
  v >= 0 && v <= 255
}

///|
/// r/g/b 三通道 → **不透明 ARGB** 0xAARRGGBB（v3 FontStyle.color_argb 的约定）。
/// 任一通道非法（含 -1 哨兵与非整数值）返回 None。
/// 注意：不能直接返回 0xRRGGBB —— alpha=0 会让渲染端把弹幕当全透明
/// （与 bili 适配器同一教训，见 bili-common/sem.mbt `rgb_to_argb`）。
pub fn rgb_to_color(r : Int, g : Int, b : Int) -> UInt32? {
  if !channel_is_valid(r) || !channel_is_valid(g) || !channel_is_valid(b) {
    return None
  }
  Some(0xFF000000U | (((r << 16) | (g << 8)) | b).reinterpret_as_uint())
}

///|
/// 该颜色端点是否"不存在"（官方判据：三通道全 = -1）。
/// 只有全 -1 才算不存在；部分 -1 属畸形数据（记 FieldLoss）。
pub fn color_is_absent(r : Int, g : Int, b : Int) -> Bool {
  r == MGTV_COLOR_ABSENT && g == MGTV_COLOR_ABSENT && b == MGTV_COLOR_ABSENT
}

///|
/// 双色渐变判断：右端存在且与左端不同 → 是渐变。
/// 纯色（右端全 -1）返回 false；右端与左端完全相同也视为纯色（视觉等价，不算损失）。
pub fn is_gradient(
  lr : Int,
  lg : Int,
  lb : Int,
  rr : Int,
  rg : Int,
  rb : Int,
) -> Bool {
  if color_is_absent(rr, rg, rb) {
    return false
  }
  !(lr == rr && lg == rg && lb == rb)
}

///|
/// 0xRRGGBB → "#RRGGBB"（恒 6 位大写 hex）
pub fn format_hex_color(color : UInt32) -> String {
  @json_ext.format_hex_color(color)
}

// ---------------------------------------------------------------------------
// 时间
// ---------------------------------------------------------------------------

///|
/// `time` 是**毫秒**（三方证据：Web 分页 `next/1e3`、Web 发送 `currentTime()*1e3`、
/// Android `div-long p1, 0x3e8`）。负数/溢出 UInt32 → None。
/// 注：v2 用 `Number(item.time) || 0` 把 NaN 静默当 0；v3 不伪造，置空 + FieldLoss。
pub fn time_ms_to_position_ms(t : Int64) -> UInt32? {
  if t < 0L {
    return None
  }
  if t > 4294967295L {
    return None
  }
  Some(t.to_uint())
}

// ---------------------------------------------------------------------------
// 扩展载荷
// ---------------------------------------------------------------------------

///|
/// 未被任何专用载荷**实际收下**的原始字段（id/uuid/up_out/uname/avatar/avatarFrame/…）
/// —— 原样保留，保证可往返。payload_type = "mgtv.raw"
///
/// 成员不是按字段名静态决定，而是按"专用载荷是否真的存下了这个键"动态决定：
/// `v2_color: null`、非字符串 `ids`、非数值 `uid` 这类"存在但形态不符"的值会被
/// 专用分支跳过，此时它们回落到本载荷而不是被静默丢弃（2026-11-29 代码审查修正）。
/// `ids`/`uid`/`id`/`content`/`time` 等已进标准语义的键不进本载荷。
pub const MGTV_EXT_RAW : String = "mgtv.raw"

///|
/// 颜色原始双端 + color_content（{"color_left":{...},"color_right":{...},"color_content":".."}）
/// payload_type = "mgtv.color"
pub const MGTV_EXT_COLOR : String = "mgtv.color"

///|
/// 背景色原始值（{"r":..,"g":..,"b":..}）；任一分量 -1 = 不画背景
pub const MGTV_EXT_BACKGROUND : String = "mgtv.background"

///|
/// 原始热度信号（{"v2_up_count":N,"up_out":"1"?,"is_praised":bool?}）
/// **不由此生成 WeightSignal**（用户定案：v2 公式是自造，官方无权重概念）
pub const MGTV_EXT_SIGNALS : String = "mgtv.signals"

///|
/// 主题/勋章/徽章/特效参数集合（{"theme_id","flag","theme_kind","medal_id",
/// "medal_level","badge_bg","badge_icon","badge_title","type_data","canvas_img",
/// "voice_url"}）—— 空值键不写出
pub const MGTV_EXT_DECOR : String = "mgtv.decor"

///|
/// 渲染时序提示（{"hovering_seconds":N,"duration":".."}`，官方 ×1000 得毫秒）
pub const MGTV_EXT_RENDER : String = "mgtv.render"

///|
/// 广告弹幕版式（left/top/right/bottom/padding/canScale/adFirstDuration/adFirstView/adView）
pub const MGTV_EXT_AD_LAYOUT : String = "mgtv.ad_layout"

///|
/// 段级文档/信封元数据（status/msg/seq/next/interval/total + 抽取来源标识）
pub const MGTV_EXT_DOC : String = "mgtv.doc"

// ---------------------------------------------------------------------------
// 反向转换器（语义对齐计划 §22/§23/§27）
// - 带 mgtv 来源元信息（OriginRecord.platform="mgtv" && format="mgtv.json"）→ 直接还原
// - 无来源 → 语义转换：Embed 内嵌标准 DanmakuRecord（无损可还原）；
//   Lossy 有损转换，产物带显式标记，重导入被 LossyReimportRejected 拒绝
// - 载体：每条 item 的非官方扩展字段 "dan_any"（hex(DanmakuRecord) 或 "lossy"）
//   官方 Gson 解析（MgtvDanmakusEntity）对未知键宽容忽略，与 bili XML dan_any 属性、
//   ddplay comment.dan_any、artplayer dan_any 字段同构。
// ---------------------------------------------------------------------------

///|
/// 标记：该 origin 的标准语义来自 `dan_any` 内嵌载体，而**不是**原生芒果字段。
///
/// 为什么需要它：`dan_any` 无损还原时仍会合成一条 `format="mgtv.json"` 的 origin
/// （保留 ids/uid/媒体等来源身份）。但若导出侧只按 `format` 判断"这是原生记录、
/// 直接转回原生字段"，就会从 `mgtv.raw` 里未必存在的 `type` 回退成 0，
/// 把 `TAG_ADVANCED`/Native 内容降级成普通文本 —— 二次导出即失语义。
/// 带上本标记的 origin，导出时必须继续写 `dan_any` 载体。
pub const MGTV_EXT_RESTORED : String = "mgtv.restored_carrier"

///|
/// 反向转换器内嵌模式
#derive(Eq, Debug)
pub(all) enum MgtvEmbedMode {
  Embed
  Lossy
  Pure
}

///|
/// 内嵌记录的 per-item JSON 载体字段名（命名空间统一 dan_any）
pub const MGTV_DAN_ANY_FIELD : String = @dan_any.DAN_ANY_KEY

///|
/// 内嵌 carrier 的有损标记串
pub const MGTV_LOSSY_FLAG : String = @dan_any.LOSSY

///|
/// v1/v2 升级标记扩展（OriginRecord.extensions；data=v2 DanUniConvertTip JSON）
pub const MGTV_UPGRADE_TIP_TYPE : String = @dan_any.UPGRADE_TIP_TYPE

///|
/// 内嵌解析结果（转发 core dan_any 同名类型）
pub type DanAnyDecodeResult = @dan_any.DanAnyDecodeResult

///|
/// 解析内嵌串（hex(DanmakuRecord) 或 "lossy"）；Restored 已复核 content_digest
pub fn decode_dan_any(input : String) -> DanAnyDecodeResult {
  @dan_any.decode_embedded(input)
}

///|
/// 序列化标准弹幕记录为内嵌串（hex(DanmakuRecord protobuf)）
pub fn encode_dan_any(r : @v3.DanmakuRecord) -> String raise {
  @dan_any.encode_embedded(r)
}

///|
/// v1/v2 升级产物 + 运行时检出有损 → 反向导出必须带显式有损标记（§23）
pub fn is_upgrade_lossy(o : @v3.OriginRecord) -> Bool {
  @dan_any.is_upgrade_lossy(o)
}

///|
/// 产物客户端信息（转发 core dan_any.ClientInfo）
pub type ClientInfo = @dan_any.ClientInfo

///|
/// 当前实现的 transformer → 客户端信息（data=媒体编号 "vid-cid"）
pub fn client_info(
  transformer : String,
  transformer_version : String,
  data : String,
) -> ClientInfo {
  @dan_any.ClientInfo::for_transformer(transformer, transformer_version, data)
}

// ---------------------------------------------------------------------------
// 通用辅助
// ---------------------------------------------------------------------------

///|
/// 十进制字符串 → Int64（容忍首尾空白与正负号；空串/含非数字 → None）。
/// 实现收拢在 core `json_ext`（唯一归属处），此处薄转发以免调用点大改。
pub fn parse_int64_str(s : String) -> Int64? {
  @json_ext.parse_int64_str(s)
}

///|
/// Int64 → UInt32（非负且不越界才有效）
pub fn to_uint32(v : Int64) -> UInt32? {
  if v >= 0L && v <= 4294967295L {
    Some(v.to_uint())
  } else {
    None
  }
}
