// 韩剧TV / 韩小圈（hanjutv）弹幕语义映射辅助。
// 本包自含（适配器子包不依赖其它适配器子包，计划 §8）。
//
// == 探测义务落点：官方 APK + 官网前端 + 三个第三方实现 + 线上真实样本四方核对 ==
// 依据（2026-11-30，详见仓库外 hanjutv-research/hanjutv-api-research.md）：
//
// 1) 官方 APK（用户指定 `hanxiaoquan_6.9.6.apk`，108 MB）**被乐变加固**：
//    - classes.dex 73 KB（33 类，纯壳）
//    - assets/lbvmrt.jar 的 4.3 MB dex 是乐变运行时本身，零业务代码
//    - assets/nedata.db 32 MB 是加密态业务 payload（熵 7.95，魔数 1eee5a96…）
//    - 另取 apkpure 的 6.8.8 版（100 MB）同样加固：classes.dex 声明 94 MB 但
//      class_defs_size=33、data_size=49812，尾部 94 MB 是字符串/常量转储
//      （map_list 只列 16 个标准 section）→ **字节码被剥离，无法取得渲染逻辑**
//    但字符串池留下了三条确定事实：
//    a) **弹幕渲染库 = DanmakuFlameMaster**（bilibili 开源）。命中 BaseDanmaku /
//       R2LDanmaku / L2RDanmaku / FTDanmaku / FBDanmaku / DanmakuContext /
//       DanmakusRetainer / DanmakuRenderer / DanmakuFilters / AcFunDanmakuLoader /
//       BiliDanmakuLoader / AbsDanmakuSync / IDanmakuIterator / DanmakuTimer。
//       → 位置只能是 R2L(滚动)/FT(顶部)/FB(底部)/L2R(逆向) 四类，
//         **不存在 bili 的高级/特殊弹幕池**，故本适配器不建任何 Tag。
//    b) 完整 API 路由：api/danmu/playItem/{list,submit,like,bomb}、
//       api/danmu/paragraph/{listV2,submit,like,bomb}、api/danmu/openVideo/*、
//       api/danmu/config、api/common/configs、api/complaint/danmu。
//    c) 官方类清单：DanmakuApi.kt / DanmakuConfigHelper.kt / DanmakuConstant.kt /
//       DanmakuSettings.java / DanmakuTypeAndSizeAdapter.kt /
//       DanmakuShowAreaFilter.kt / DanmakuViewAdjuster.kt /
//       SvrDanmakuV3 / SvrDanmakuList / SvrDanmakuConfig / SvrDanmakuColor。
//    发送侧 UI 只有两个类型图标：landscape_danmaku_type_scroll_icon 与
//    landscape_danmaku_type_top_icon（**没有 bottom 图标**），但底部渲染能力存在
//    （danmaku_bottom_block / bottom_danmaku_enable / FBDanmaku）→ 服务端可能发底部，
//    实测未出现，故不主动映射。
//    字号/速度/透明度/描边/显示区域全部是客户端 seek bar 本地设置
//    （danmaku_settings_{size,speed,alpha,stroke,display_area}_seek_bar），
//    **不是弹幕字段** → 不发 size_px / opacity。
//
// 2) 官网前端 **无弹幕代码**（决定性）：hanxiaoquan.com 的 11 个 JS chunk 与
//    hanju.com 的 81 个 chunk 里 danmu/barrage/弹幕 命中全为 0；官网是纯下载站 +
//    详情站（Nuxt3 SSR），播放只在 App 内。故"从官网前端获取弹幕 JS"这条路径
//    客观不存在，已用全量 chunk 抓取穷举确认。
//
// 3) 官方无 API 文档、无开放平台：hanxiaoquan.com/{developers,api,docs} 全部落到
//    SPA/404；hanju.com 只有 /series、/news、/vip 路由；GitHub 全站检索
//    hanjutv + openapi/developer 命中 0。
//
// 4) 三个第三方实现（全部只取 did/tp/sc/con，**全部丢弃 ec/fs/lc/bc/qua**）：
//    - huangxd-/danmu_api    p = "{t/1000},tp===2?5:tp,{sc},[hanjutv]"
//    - Danmaku-Anywhere/dango tp = 2?5:(tp in [1,4,5,6]?tp:1)
//    - MangMax/danmu-admin    p 直写 tp
//    后两者保留 tp∈{4,5,6} 直通分支（bili mode 语法），但实测 65 371 条**只出现 1 和 2**，
//    该分支从未触发 → 属于对 bili 语法的过度拟合，不是韩剧TV 语义，本适配器不采纳。
//    **共同遗漏**：丢弃 ec 导致官方渐变色弹幕（231 条）导出后退化为单色。
//
// 5) 线上真实样本 65 371 条 / 11 集（覆盖 韩剧/综艺/电影 三个 category）：
//    韩剧 黑暗荣耀 ep1-3、眼泪女王 ep1-2、现在拨打的电话 ep1、我的名字是加百列 ep1-2、
//    请回答1994 ep1；综艺 请回答1988 十周年 ep1-2。字段全集：
//    did/t/con/fs/sc/ec/tp 恒在，lc 59%、bc 25%、qua 0.9% 可选。
//
// == 载体形态：只有明文 JSON（无 protobuf / 无 XML / 无 DB）==
// GET https://hxqapi.hiyun.tv/api/danmu/playItem/list
//     ?pid={pid}&prevId={lastId}&fromAxis={ms}&toAxis={ms}&offset=0
// Headers: Content-Type: application/json + 浏览器 UA（**无需签名/身份**）
// → {"rescode":0,"ts":...,"lastId":N,"nextAxis":M,"more":0|1,"danmus":[...]}
// 备用 host hxqapi.zmdcq.com；TV 加密通道 api.xiawen.tv/api/v1/bulletchat/episode/get
// 需 eid（与 pid 不同 ID 空间，要额外搜索配对）且本次实测返回 {"code":2}，
// 故不纳入适配器（多一份同剧弹幕的价值不抵 eid↔pid 配对复杂度，属 Host 层职责）。
// paragraph/listV2 对该剧返回空集（段落弹幕是另一产物）。
//
// == 字段去向总表（65 371 条实测）==
//
// | 源字段 | 出现率 | 实测取值 | v3 去向 |
// |-------|-------|---------|---------|
// | did   | 100% | 425996613–461542603，**全局唯一** | 记录 id + source_danmaku.id + origin_id_v1 材料 |
// | t     | 100% | 0–5 559 394 | time.position_ms（**已是毫秒**，整数直取；超 uint32 置空 + FieldLoss） |
// | con   | 100% | 无空串 | content.text（纯文本） |
// | fs    | 100% | **恒为 5**（65 371/65 371） | **不发 size_px**（不是像素字号：DanmakuFlameMaster 的 textSize 由本地 seek bar 决定，`fs` 是服务端固定档位标记）；原值 → hanjutv.style |
// | sc    | 100% | 10 种官方色板值 | font.color_argb = 0xFF000000|sc（**起始色**） |
// | ec    | 99.99% | 96.9% 与 sc 相同，其余 4 组配对 | sc≠ec → **渐变色弹幕**：color_argb 仍取 sc，ec 原值 → hanjutv.style + FieldLoss（v3 FontStyle 无渐变位） |
// | tp    | 100% | **只有 1 / 2**（1: 95.4%，2: 4.6%） | 1→SCROLL_RTL、2→TOP；其余 → SCROLL_RTL + FieldLoss；原值 → hanjutv.origin_mode |
// | lc    | 59%  | 0–4 742 | **只进 hanjutv.signals**（点赞计数，与 bili `like_count` 同性质，**不发 WeightSignal**） |
// | qua   | 0.9% | 只有 30 / 70 / 90 | 服务端**派生**档位（=lc 分桶），不进 Appearance；原值 → hanjutv.signals |
// | bc    | 25%  | 1–31 长尾 | 语义**未知**（已排除重复内容计数）；原值 → hanjutv.signals，不解释 |
//
// == tp 的三重证据（用户 2026-11-30 定案）==
// ① DanmakuFlameMaster 的 type 只有 R2L/FT/FB/L2R；
// ② APK 发送面板只有"滚动/顶部"两个图标（无 bottom）；
// ③ dango 与 danmu_api 两个独立实现都把 tp=2 → 顶部（bili mode 5）；
// ④ tp=2 仅占 3–5%，与"少数用户刻意选顶部"一致；其颜色分布与内容长度和 tp=1 无显著差异。
// → 1→SCROLL_RTL、2→TOP。**不发 BOTTOM**（实测 0 条，无证据）。
//
// == 渐变色的定案（用户 2026-11-30 定案）==
// `sc`/`ec` 是 start/end color 双色，4 组官方配对全部是预设渐变：
//   #FFA33F→#FBEA72 (170) / #64B3F4→#FBEA71 (47) / #F55BEB→#64B3F4 (9) / #F55BEB→#FBEA72 (5)
// v3 Appearance.FontStyle 没有渐变位 → color_argb 取 sc（标准侧退化为纯色，显式记
// FieldLoss），**sc/ec 双原值同时进 hanjutv.style**，导出可逐字节还原。
// 这是相对三个参考实现（全部丢弃 ec）的实质增量。
//
// == qua 是派生字段，不进 Appearance（实测精确边界）==
//   lc 0–19  → 无 qua（61 267 条）
//   lc 20–49 → qua=70（1 096 条，min 20 max 49）
//   lc ≥50   → qua=90（1 747 条，min 50 max 4 742）
//   qua=30   → 仅 9 条，lc 0–6，属热评榜另一入口
// 故 qua 只能是扩展，且**不重复计入权重**（否则同一信号双计）。
//
// == 明确不进标准语义 ==
// 1. **不发 size_px**：`fs` 恒 5，非像素；字号由客户端 seek bar 决定。
//    （bili 的 `fontsize` 才是真像素，韩剧TV 没有对应字段。）
// 2. **不发 opacity**：透明度同样是客户端 `danmaku_settings_alpha_seek_bar`。
// 3. **不建 Tag**：无字幕/高级/交互/直播/保护概念（DFM 只有三类位置）。
// 4. **不置 send_time**：格式里**没有**任何时间戳字段（不像 aiyifan 有 addTime）。
// 5. **author 留空**：格式里**既无 uid 也无昵称**，不伪造 anonymous 之类的人造身份。
// 6. **不发 BOTTOM**：实测 0 条。
// 7. **不发 WeightSignal**：`lc` 是点赞计数而非平台权重（对齐 bili `like_count` 与
//    aiyifan `good` 的处理）。

// ---------------------------------------------------------------------------
// 平台常量
// ---------------------------------------------------------------------------

///|
/// 来源平台命名空间（danmu_api 与 dango 两个参考实现都用 hanjutv；品牌不随域名变）
pub const HANJUTV_PLATFORM : String = "hanjutv"

///|
/// 弹幕正文上限（实测最长 73 字符；这里只用于健壮性判断，不做截断）
pub const HANJUTV_MAX_TEXT_CHARS : Int = 4096

///|
/// `t`（毫秒）的 uint32 上限：4 294 967 295 ms ≈ 49.7 天
const POSITION_MS_MAX : Int64 = 4294967295L

///|
/// RGB 上限（0xFFFFFF）
const RGB_MAX : Int64 = 16777215L

///|
/// 不透明掩码（ARGB alpha=FF）
const ARGB_OPAQUE : UInt32 = 4278190080U

// ---------------------------------------------------------------------------
// 位置映射（tp）
// ---------------------------------------------------------------------------

///|
/// 官方 tp → Placement。
///
/// 证据链见头注释「tp 的三重证据」。实测只有 1 与 2；
/// 其余值（含负数、bili 风格的 4/5/6）→ 滚动 + 调用方记 FieldLoss。
/// 注意**不发 BOTTOM**：虽然 DanmakuFlameMaster 具备 FBDanmaku，
/// 但线上 65 371 条中 tp 从未取过除 1/2 之外的值，底部弹幕无任何证据。
pub fn tp_to_placement(tp : Int) -> @v3.Placement {
  if tp == 2 {
    @v3.Placement::PLACEMENT_TOP
  } else {
    @v3.Placement::PLACEMENT_SCROLL_RTL
  }
}

///|
/// Placement → 官方 tp（导出用）。TOP→2，其余→1。
pub fn placement_to_tp(p : @v3.Placement) -> Int {
  match p {
    @v3.Placement::PLACEMENT_TOP => 2
    _ => 1
  }
}

///|
/// 官方实测出现过的 tp 值（只有 1 与 2）
pub fn is_observed_tp(tp : Int) -> Bool {
  tp == 1 || tp == 2
}

///|
/// tp 是否为顶部（导出时判断是否需要还原 tp=2）
pub fn tp_is_top(tp : Int) -> Bool {
  tp == 2
}

// ---------------------------------------------------------------------------
// 时间（t 已是毫秒）
// ---------------------------------------------------------------------------

///|
/// `t` 已是毫秒，直取为 position_ms。
/// 负数或超 uint32 → None（调用方记 FieldLoss，时间置空，不截断不伪造）。
pub fn t_to_position_ms(t : Int64) -> UInt32? {
  if t < 0L || t > POSITION_MS_MAX {
    None
  } else {
    Some(t.to_uint())
  }
}

///|
/// 毫秒 → `t`（导出用）
pub fn position_ms_to_t(ms : UInt32) -> Int64 {
  ms.to_int64()
}

// ---------------------------------------------------------------------------
// 颜色（sc 起始色 / ec 结束色）
// ---------------------------------------------------------------------------

///|
/// 24 位 RGB → 不透明 ARGB（补 0xFF alpha）。
pub fn rgb_to_argb(rgb : UInt32) -> UInt32 {
  ARGB_OPAQUE | (rgb & 16777215U)
}

///|
/// ARGB → 24 位 RGB（丢弃 alpha）
pub fn rgb_of(argb : UInt32) -> UInt32 {
  argb & 16777215U
}

///|
/// 数值是否为合法 RGB（0..0xFFFFFF）。
/// 实测 10 种官方色板值全部在此范围内，**没有任何一条**带 alpha 分量。
pub fn is_valid_rgb(v : Int64) -> Bool {
  v >= 0L && v <= RGB_MAX
}

///|
/// 数值 → RGB
pub fn rgb_to_uint(v : Int64) -> UInt32 {
  v.to_uint() & 16777215U
}

///|
/// 是否为渐变色弹幕：sc 与 ec 都存在且不相等。
///
/// 实测 65 371 条里 231 条为渐变（4 组官方预设配对）。
/// v3 的 FontStyle 没有渐变位 → 标准侧 color_argb 取 sc，ec 原值进扩展 + FieldLoss。
pub fn is_gradient(sc : Int64, ec : Int64) -> Bool {
  sc != ec
}

///|
/// 渐变的起始色（进 font.color_argb）
pub fn gradient_start(sc : Int64, ec : Int64) -> Int64 {
  let _ = ec
  sc
}

// ---------------------------------------------------------------------------
// fs（字号档位，非像素）
// ---------------------------------------------------------------------------

///|
/// `fs` 是否为实测唯一取值 5。
///
/// `fs` **不是像素字号**：DanmakuFlameMaster 的 textSize 由客户端
/// `danmaku_settings_size_seek_bar` 决定，`fs` 是服务端固定档位标记。
/// 故标准侧不发 size_px，原值进 hanjutv.style。
pub fn is_observed_font_scale(fs : Int) -> Bool {
  fs == 5
}

// ---------------------------------------------------------------------------
// qua（质量档位，派生自 lc）
// ---------------------------------------------------------------------------

///|
/// qua 是否为实测出现过的档位（30 / 70 / 90）。
/// qua 由服务端按 lc 分桶派生，**不是发送者声明**，故不进 Appearance。
pub fn is_observed_qua(qua : Int) -> Bool {
  qua == 30 || qua == 70 || qua == 90
}

///|
/// 按 lc 推导 qua 的实测分桶边界（仅供测试与文档校验；适配器不自行推导 qua）：
/// lc 0–19 → None、20–49 → 70、≥50 → 90。
pub fn qua_bucket_of_like_count(lc : Int64) -> Int? {
  if lc < 20L {
    None
  } else if lc < 50L {
    Some(70)
  } else {
    Some(90)
  }
}

// ---------------------------------------------------------------------------
// 计数字段（不是权重）
// ---------------------------------------------------------------------------

///|
/// 计数值是否为合法非负数（lc / bc 共用；原值保真，不做缩放）。
///
/// **不发 WeightSignal**（2026-11-30 用户定案，对齐 bili 适配器）：
/// bili 的 `like_count`（PB field 15）**只进扩展载荷**，只有 `weight`（PB field 9，
/// 平台自己算好的排序权重）才发 WeightSignal（见 adapters/bili/pb/src/pb/adapter.mbt:342
/// 与 :175-183）。`lc` 是用户点赞计数，与 bili 的 `like_count` 同性质，
/// aiyifan 的 `good` 也是同样处理（aiyifan adapter.mbt:204「不发 WeightSignal」）。
/// 韩剧TV 官方没有任何"由 lc 折算权重"的公式，自行发明会制造假信号。
pub fn is_valid_counter(v : Int64) -> Bool {
  v >= 0L && v <= POSITION_MS_MAX
}

// ---------------------------------------------------------------------------
// 扩展载荷划分
// ---------------------------------------------------------------------------

///|
/// 未建模的顶层键兜底载荷
pub const HANJUTV_EXT_RAW : String = "hanjutv.raw"

///|
/// 计数信号：lc（点赞）/ bc（未知累计计数）/ qua（派生档位）
pub const HANJUTV_EXT_SIGNALS : String = "hanjutv.signals"

///|
/// 渲染样式原值：fs（字号档位）/ sc / ec（起止双色）
pub const HANJUTV_EXT_STYLE : String = "hanjutv.style"

///|
/// 位置原值：tp
pub const HANJUTV_EXT_ORIGIN_MODE : String = "hanjutv.origin_mode"

///|
/// envelope 级文档元数据：rescode / ts / lastId / nextAxis / more
pub const HANJUTV_EXT_DOC : String = "hanjutv.doc"

///|
/// 反向转换器内嵌还原标记
pub const HANJUTV_EXT_RESTORED : String = "hanjutv.restored_carrier"

// ---------------------------------------------------------------------------
// 反向转换器载体（与 tencent/mgtv/youku/aiyifan 同构）
// ---------------------------------------------------------------------------

///|
/// 内嵌载体字段名（per-item）
pub const HANJUTV_DAN_ANY_FIELD : String = @dan_any.DAN_ANY_KEY

///|
/// 有损标记值
pub const HANJUTV_LOSSY_FLAG : String = @dan_any.LOSSY

///|
pub type DanAnyDecodeResult = @dan_any.DanAnyDecodeResult

///|
pub fn decode_dan_any(input : String) -> DanAnyDecodeResult raise {
  @dan_any.decode_embedded(input)
}

///|
pub fn encode_dan_any(r : @v3.DanmakuRecord) -> String raise {
  @dan_any.encode_embedded(r)
}

///|
pub fn is_upgrade_lossy(o : @v3.OriginRecord) -> Bool {
  @dan_any.is_upgrade_lossy(o)
}

///|
pub type ClientInfo = @dan_any.ClientInfo

///|
/// 当前实现的 transformer → 客户端信息（data=媒体编号 pid）
pub fn client_info(
  transformer : String,
  transformer_version : String,
  data : String,
) -> ClientInfo {
  @dan_any.ClientInfo::for_transformer(transformer, transformer_version, data)
}
