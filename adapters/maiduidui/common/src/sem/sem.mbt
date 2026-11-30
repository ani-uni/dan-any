// 埋堆堆（maiduidui / mddcloud）弹幕语义映射辅助。
// 本包自含（适配器子包不依赖其它适配器子包，计划 §8）。
//
// == 探测义务落点：官方 APK + 官网前端 + 三个第三方实现 + 线上真实样本四方核对 ==
// 依据（2026-11-30，详见仓库外 maiduidui-research/maiduidui-api-research.md）：
//
// 1) **官方无 API 文档、无开放平台**（决定性穷举）：
//    www.mddcloud.com.cn/{developers,open,api} 全部落到 SPA 兜底页（正文含 404 字样）；
//    open.mddcloud.com.cn 返回 200 但响应体 0 字节；GitHub 全站
//    maiduidui+openapi/developer 命中 0；mddcloud 的 1988 条命中**全是去广告规则**
//    （AdGuard/Surge/QuantumultX rewrite），无一条接口文档。
//
// 2) **官网前端有渲染能力、无数据加载代码**（决定性穷举）：
//    官网 24 个 _nuxt/*.js chunk 全量下载（4.1 MB）后逐文件穷举
//    danmu/barrage/弹幕/Danmaku：只有 appv-8d6a2a9945322c8.js 命中 71 处，
//    其余 23 个 chunk 命中 0。该 chunk 内嵌字节跳动 **xgplayer + DanmuPlugin**，
//    依赖声明写死 `"danmu.js": "1.1.13"`、`"@byted/danmu-mask": "0.3.6"`。
//    但弹幕响应的**独有字段名**在 24 个 chunk 里命中全为 0：
//    colorList / isBarrageEmoji / emojiUuidList / barrageList / vodBarrage396
//    → 官网 Web 播放器**没有接弹幕数据通道**，只能拿到渲染侧能力
//      （danmu.js 的 Bullet 支持 scroll/top/bottom 三态、color、duration），
//      拿不到字段定义。字段定义只能从 APK 取得。
//    前端 32 个 $api.* 里唯一沾"barrage"的是 getPostComment，那是**帖子评论**
//    （PostCommentBarrageParam.barrageType 0=帖子/1=评论），与视频弹幕无关。
//
// 3) **APK 未加固，可完整反编译**（包名 com.tvbc.maiduidui，155 MB / 10 个 dex /
//    18 624 个类，jadx 1.5.1 全量成功）。渲染库 = **DanmakuFlameMaster** +
//    官方自建 `R2LRichDanmaku`（支持 createText/createGif/createImg/createRepeat）。
//
// 4) **位置：只有滚动，且没有任何位置字段**（两个独立证据）：
//    a) 唯一入屏函数 `DanmuMainView.o(DanmuModel)` 全文只有
//       `mDanmakuFactory.createDanmaku(1, 0|1|2)` —— 第一个参数恒为 1。
//       DanmakuFactory 的 type 分支：1→R2LDanmaku/R2LRichDanmaku（滚动）、
//       4→FBDanmaku（底）、5→FTDanmaku（顶）、6→L2RDanmaku（逆向）。
//       4/5/6 三个分支是 DFM 上游自带的**死代码**，全 App 无调用
//       （直播侧 LiveDanmuMainView 也是 createDanmaku(1)）。
//    b) `DanmuModel` **没有 type/position/mode 任何字段**；发送面板
//       `DanmuSeekBarOptions` 只有 4 个 seek bar（透明度 DM_ALPHA 70/10-100、
//       显示区域 DANMU_DISPLAY 30/10-70、速度 DANMU_SPEED 9/3-15、
//       字号 DANMU_TEXT_SIZE 2/1-4），**没有位置选择器**。
//    → 标准侧恒为 PLACEMENT_SCROLL_RTL，不记损失（不是"丢失"，是本来就只有一种）。
//
// 5) **不发 size_px**：渲染字号是固定值 `DanmuConfig.f62218e = dp(18)`，
//    用户字号档位是客户端 seek bar 本地设置，**不是弹幕字段**（与 hanjutv 的 fs 同构）。
//    **不发 opacity**：`DM_ALPHA` 同样是客户端本地设置。
//
// 6) **颜色 = 官方配色方案**：`colorList` 是配色方案的双色（或多色）数组，
//    `barrageUuid` 是**配色方案 ID（1–9）而不是弹幕类型**（证据：
//    `DanmuOperateView.x` 里 `mm.n.a(danmuModel.getBarrageUuid())` 拿它去查
//    `DanmuColorModel`，并按 `getIsVip()` 决定是否显示会员配色入口）。
//    `color` 字段是 `@Deprecated` 的冗余旧字段：barrageUuid=1 时与 colorList[0] 相同
//    但大小写可能不同（#ffffff vs #FFFFFF）；barrageUuid=8/9（渐变）时
//    `color` 恒为 "#FFFFFF" 占位、**与真实首色不同** → 必须用 colorList[0]。
//    → 渲染上屏只取首色：`DanmuMainView.o` 里 `createDanmaku.textColor =
//      danmuModel.getStartColorInt()`，而 `getStartColorInt()` 返回 colorList[0]。
//      `getColorIntArray()`（真正的渐变数组）只用于三处**非上屏**场景：
//      发送输入框预览（DanmuOperateView:569）、合并弹幕的计数数字
//      （DanmuDuplicateMergingLayoutView:206）、会员配色提示文案
//      （VideoControllerView:1932）。
//    → 即**官方 App 屏幕上渐变弹幕也只显示起始色**。v3 的 FontStyle 无渐变位，
//      按 2026-11-30 用户定案：color_argb 取首色 + **记 FieldLoss**（对齐 hanjutv 的
//      sc/ec 处理），双色原值全部进 maiduidui.style。
//
// 7) **表情弹幕**：`isBarrageEmoji=1` 时官方按 `$$TOKEN$$` 富文本解析
//    （正则 `\\$\\$[a-zA-Z0-9]+\\$\\$` 是 DanmuAnimResUtil 的编译期常量），
//    按 token 去本地资源表取图/动图。`emojiUuidList` 只是随包携带的 ID 列表，
//    实测**同一 token 的 ID 不唯一**（XPF 出现过 8 种不同 ID）→ 不可作稳定标识，
//    原值保留、不建语义。`isBarrageEmoji=0` 的记录**从不带** emojiUuidList（0 例外）。
//    → 标准侧 content 保留原始 `$$TOKEN$$` 文本（不翻译、不删占位），
//      因为只有官方客户端的资源表才能把它渲染成图。
//
// 8) **角色弹幕**：DanmuModel 有 roleUuid/roleName/roleImage，DanmuMainView.o 的
//    处理是"roleImage 非空 → content = roleName + '：' + content"并带头像。
//    实测 16 811 条三字段**全空**（该剧未启用），语义由代码推出、无线上样本佐证。
//
// 9) **三个第三方实现的共同缺陷**：
//    - huangxd-/danmu_api：搜索走 Web 端盐（实测已失效，返回 1011 签名错误）；
//      弹幕走 App 端签名正确；p = "{times.toFixed(2)},1,{hexToInt(color)},[maiduidui]"
//    - Danmaku-Anywhere/dango：搜索走 App 端 getAllSearchResult4820（实测返回空数组，
//      该路由已废弃或需额外参数）；p = "{times},1,{hexToInt(color)}"
//    - 两者都**用 `color`（弃用字段）而非 colorList[0]** → 对 barrageUuid=8/9 的
//      2 949 条会取到白色而不是真实首色；都丢弃 colorList 第 2 色 / isBarrageEmoji /
//      emojiUuidList / likeNum / unLikeNum / barrageUuid / memberUuid / 角色三字段。
//    - MoonTechLab/Selene-TV-source 把 mddcloud 标为"阻塞：jsonSign 私钥签名未逆"，
//      本次调研已完全逆向并实测通过（见 §10），该阻塞可解除。
//
// 10) **v2 仓库无 maiduidui 支持**：DanUni 的 PlatformDanmakuOnlySource 只有
//    ddplay/tucao，PlatformVideoSource 只有 acfun/baha/bili/bglobal/iqiyi/tencent/youku；
//    全仓 grep maiduidui|mddcloud|tvbc 命中 0。故 v2 在本平台无参考实现可循。
//
// == 载体形态：只有明文 JSON（无 protobuf / 无 XML / 无 DB）==
// POST https://mob.mddcloud.com.cn/api/barrage/vodBarrage396.action
//   body = {channel:"1000", data:{sactionUuid, times, vodUuid}, deviceNum,
//           deviceType:0, jsonSign:0, os:"Android", sign, sourceVersion:0,
//           terminalType:"APP", thirdStatus:0, time, version:"5.8.00", visitorStatus:0}
//   headers = UA "Mdd/5.8.00 (Android+32+)" + version:"5.8.00" + Referer:"mdd"
//   sign = md5("os:Android|version:5.8.00|action:{path}|time:{ms}|appToken:|"
//              "privateKey:{PK}|data:{k1=v1&k2=v2}&")
//   → {"msgType":0,"msg":"操作成功","data":[{"times":N,"barrageList":[...]}, ...]}
// 分片：`times` 是**起始秒**，每次返回 **60 个桶**，窗口 = [times-4, times+55]。
//   按 60 秒步进会重复 4 个桶（times=0 与 times=60 都含 56–59）→ 必须按 uuid 去重。
//
// == 字段去向总表（16 811 条 / 23 集实测）==
//
// | 源字段 | 出现率 | 实测取值 | v3 去向 |
// |-------|-------|---------|---------|
// | uuid   | 100% | 74 229 944–74 412 836，**全局唯一** | 记录 id + source_danmaku.id + origin_id_v1 材料 |
// | times  | 100% | 1–2 649，**秒** | time.position_ms = times × 1000 |
// | content | 100% | 最长 55 字符，6 条含换行 | content.text（含 `$$TOKEN$$` 原样保留） |
// | colorList | 100% | 长度 1 或 2，9 种官方配色 | font.color_argb = colorList[0]；全数组 → maiduidui.style |
// | color  | 100% | `@Deprecated`，8/9 时是白色占位 | **不使用**（不可信）→ maiduidui.raw |
// | barrageUuid | 100% | 1–9 | **配色方案 ID**（不是类型）→ maiduidui.style |
// | isBarrageEmoji | 100% | 0(90.2%)/1(9.8%) | → maiduidui.emoji |
// | emojiUuidList | 9.8% | 长度 1–5 | → maiduidui.emoji（token↔ID 非双射，不建语义） |
// | likeNum | 100% | 0–16 | **不发 WeightSignal** → maiduidui.signals |
// | unLikeNum | 100% | 0–4 | → maiduidui.signals |
// | memberUuid | 100% | 1 355 个不同值 | author.id |
// | roleUuid/roleName/roleImage | 100% | 本剧**恒空** | 有值 → author.name + 扩展；空 → author 只留 id |
// | vodUuid | 100% | 剧集 UUID | 由调用方注入 media_id |
// | sactionUuid | 100% | 23 个（=集数） | 由调用方注入 media_id |
//
// == 明确不进标准语义 ==
// 1. **不发 size_px**：字号是固定 dp(18) + 客户端档位。
// 2. **不发 opacity**：客户端 seek bar。
// 3. **不建 Tag**：无字幕/高级/交互/直播/保护概念（DFM 只有三类位置，且只用到滚动）。
// 4. **不置 send_time**：格式里**没有**任何时间戳字段
//    （`DanmuModel.createTime` 声明了但 JSON 从不发送）。
// 5. **不发 WeightSignal**：likeNum 是用户点赞计数，与 bili `like_count`、
//    hanjutv `lc`、aiyifan `good` 同性质；官方无任何"由 likeNum 折算权重"的公式。
// 6. **不映射 TOP/BOTTOM**：无位置字段（见上 §4）。

// ---------------------------------------------------------------------------
// 平台常量
// ---------------------------------------------------------------------------

///|
/// 来源平台命名空间（品牌名，不随域名变；mddcloud 是域名，maiduidui 是品牌）
pub const MAIDUIDUI_PLATFORM : String = "maiduidui"

///|
/// 弹幕正文上限（实测最长 55 字符；这里只用于健壮性判断，不做截断）
pub const MAIDUIDUI_MAX_TEXT_CHARS : Int = 4096

///|
/// `times`（秒）的 uint32 上限（换算成毫秒后）：4 294 967 295 ms ≈ 49.7 天
const POSITION_MS_MAX : Int64 = 4294967295L

///|
/// 秒 → 毫秒的换算基数
const MS_PER_SECOND : Int64 = 1000L

///|
/// 24 位 RGB 上限（0xFFFFFF）
const RGB_MAX : Int64 = 16777215L

///|
/// 不透明掩码（ARGB alpha=FF）
const ARGB_OPAQUE : UInt32 = 4278190080U

// ---------------------------------------------------------------------------
// 位置（恒为滚动）
// ---------------------------------------------------------------------------

///|
/// 官方弹幕位置恒为滚动。
///
/// 两个独立证据（详见头注释 §4）：
/// a) 唯一入屏函数 `DanmuMainView.o` 只调 `createDanmaku(1, ...)`，第一个参数恒为 1；
///    DanmakuFactory 的 4/5/6 分支（FB/FT/L2R）是全 App 无调用的上游死代码。
/// b) `DanmuModel` 无任何位置字段；发送面板 `DanmuSeekBarOptions` 无位置选择器。
///
/// 因为"本来就只有一种"，不是"信息丢失"，故**不记 FieldLoss**。
pub fn placement_of() -> @v3.Placement {
  @v3.Placement::PLACEMENT_SCROLL_RTL
}

///|
/// 导出时校验：只有滚动能无损还原成官方形态（官方没有别的形态）。
pub fn is_lossless_placement(p : @v3.Placement) -> Bool {
  match p {
    @v3.Placement::PLACEMENT_SCROLL_RTL => true
    _ => false
  }
}

// ---------------------------------------------------------------------------
// 时间（times 是秒）
// ---------------------------------------------------------------------------

///|
/// `times`（秒）→ position_ms。
///
/// 实测 1–2 649（秒）。负数或换算后超 uint32 → None
/// （调用方记 FieldLoss，时间置空，不截断不伪造）。
pub fn times_to_position_ms(times : Int64) -> UInt32? {
  if times < 0L {
    return None
  }
  // 先按**秒**比较再乘，避免 `times * 1000L` 在 Int64 上回绕：
  // 9223372036854776L × 1000 会溢出成 192，绕过下面的 uint32 上限检查。
  // 4294967 秒 = 4294967000 ms 仍在 uint32 内，4294968 秒即超出。
  if times > 4294967L {
    return None
  }
  let ms = times * MS_PER_SECOND
  if ms > POSITION_MS_MAX {
    None
  } else {
    Some(ms.to_uint())
  }
}

///|
/// position_ms → `times`（导出用）。
///
/// 官方精度是**整秒**：毫秒部分不是官方形态，导出时向下取整
/// （调用方应在非整秒时记 FieldLoss）。
pub fn position_ms_to_times(ms : UInt32) -> Int64 {
  ms.to_int64() / MS_PER_SECOND
}

///|
/// position_ms 是否为官方可无损表达的整秒。
pub fn is_whole_second(ms : UInt32) -> Bool {
  ms.to_int64() % MS_PER_SECOND == 0L
}

// ---------------------------------------------------------------------------
// 颜色（colorList 配色方案）
// ---------------------------------------------------------------------------

///|
/// 官方配色方案实测出现过的 `barrageUuid`（1–9）。
///
/// **这是配色方案 ID，不是弹幕类型**。证据：`DanmuOperateView.x` 里
/// `mm.n.a(danmuModel.getBarrageUuid())` 拿它去查 `DanmuColorModel`，
/// 并按 `getIsVip()` 决定是否显示会员配色入口。
pub fn is_observed_scheme(id : Int64) -> Bool {
  id >= 1L && id <= 9L
}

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
pub fn is_valid_rgb(v : Int64) -> Bool {
  v >= 0L && v <= RGB_MAX
}

///|
/// 数值 → RGB
pub fn rgb_to_uint(v : Int64) -> UInt32 {
  v.to_uint() & 16777215U
}

///|
/// `#RRGGBB` / `#RGB` 形态的 hex 串 → 24 位 RGB。
///
/// 官方发 `#ffffff` / `#FFFFFF` 两种大小写，长度恒为 7（含 `#`）。
/// 非法形态（缺 `#`、长度不符、含非 hex 字符）→ None（调用方记 FieldLoss）。
pub fn parse_hex_rgb(s : String) -> Int64? {
  let chars : Array[Char] = s.to_array()
  if chars.length() != 7 {
    return None
  }
  if chars[0] != '#' {
    return None
  }
  let mut v : Int64 = 0L
  for i = 1; i < 7; i = i + 1 {
    let d = hex_digit(chars[i])
    if d < 0 {
      return None
    }
    v = v * 16L + d.to_int64()
  }
  Some(v)
}

///|
/// 单个 hex 字符 → 0..15；非 hex → -1
fn hex_digit(c : Char) -> Int {
  let code = c.to_int()
  if code >= 48 && code <= 57 {
    // '0'..'9'
    code - 48
  } else if code >= 97 && code <= 102 {
    // 'a'..'f'
    code - 87
  } else if code >= 65 && code <= 70 {
    // 'A'..'F'
    code - 55
  } else {
    -1
  }
}

///|
/// 24 位 RGB → `#RRGGBB`（大写，与官方 8/9 号配色及 3–7 号配色的写法一致）。
pub fn rgb_to_hex(rgb : UInt32) -> String {
  let digits : Array[Char] = [
    '0', '1', '2', '3', '4', '5', '6', '7',
    '8', '9', 'A', 'B', 'C', 'D', 'E', 'F',
  ]
  let v = rgb.reinterpret_as_int()
  let out : Array[Char] = ['#']
  let mut shift = 20
  while shift >= 0 {
    out.push(digits[(v >> shift) & 15])
    shift = shift - 4
  }
  String::from_array(out)
}

///|
/// 是否为渐变色弹幕：`colorList` 长度 ≥ 2。
///
/// 实测只有两种双色方案：barrageUuid=9 `["#49DAFA","#ED58FF"]`（2 350 条）与
/// barrageUuid=8 `["#F6E2BE","#D5AD6E"]`（599 条），合计 17.6%。
///
/// **官方 App 屏幕上也只显示首色**（`DanmuMainView.o` 只 set
/// `textColor = getStartColorInt()`，渐变数组仅用于发送预览/UI 装饰）。
/// v3 FontStyle 无渐变位 → color_argb 取首色 + 记 FieldLoss（2026-11-30 用户定案）。
pub fn is_gradient(color_list_len : Int) -> Bool {
  color_list_len > 1
}

///|
/// 渐变的起始色索引（进 font.color_argb）
pub fn gradient_start_index(color_list_len : Int) -> Int {
  let _ = color_list_len
  0
}

// ---------------------------------------------------------------------------
// 表情弹幕
// ---------------------------------------------------------------------------

///|
/// `isBarrageEmoji` 是否为"按富文本解析"。
///
/// 官方只有 0/1 两值（实测 0: 15 158 条、1: 1 653 条）。
/// 1 时 `DanmuAnimResUtil` 用正则 `\$\$[a-zA-Z0-9]+\$\$` 切分 content，
/// 按 token 去本地资源表取图/动图；0 时当纯文本。
pub fn is_emoji_flag(v : Int64) -> Bool {
  v == 1L
}

///|
/// 表情占位符的定界符（官方 `DanmuAnimResUtil.f62194i = "\\$\\$[a-zA-Z0-9]+\\$\\$"`）。
pub fn emoji_token_delimiter() -> String {
  "$$"
}

///|
/// content 里是否含至少一个 `$$TOKEN$$` 占位。
///
/// 只做形态判定（供文档校验与测试），**不解析 token 语义**：
/// `emojiUuidList` 与 token 不是双射（XPF 出现过 8 种不同 ID），
/// 且 token→图片的映射只在官方客户端资源表里。
pub fn has_emoji_token(content : String) -> Bool {
  let d = emoji_token_delimiter()
  // String::find 无 from 参数：先定位首个定界符，再对剩余子串定位第二个。
  match content.find(d) {
    Some(i) => {
      let rest = content.substring(start=i + 2)
      match rest.find(d) {
        Some(_) => true
        None => false
      }
    }
    None => false
  }
}

// ---------------------------------------------------------------------------
// 计数字段（不是权重）
// ---------------------------------------------------------------------------

///|
/// 计数值是否为合法非负数（likeNum / unLikeNum 共用；原值保真，不做缩放）。
///
/// **不发 WeightSignal**（对齐 bili 的 `like_count`、hanjutv 的 `lc`、
/// aiyifan 的 `good`）：官方没有任何"由点赞数折算排序权重"的公式，
/// 自行发明会制造假信号。原值全部进 maiduidui.signals。
pub fn is_valid_counter(v : Int64) -> Bool {
  v >= 0L && v <= POSITION_MS_MAX
}

// ---------------------------------------------------------------------------
// 扩展载荷划分
// ---------------------------------------------------------------------------

///|
/// 未建模的顶层键兜底载荷
pub const MAIDUIDUI_EXT_RAW : String = "maiduidui.raw"

///|
/// 计数信号：likeNum / unLikeNum
pub const MAIDUIDUI_EXT_SIGNALS : String = "maiduidui.signals"

///|
/// 配色样式原值：colorList / color / barrageUuid
pub const MAIDUIDUI_EXT_STYLE : String = "maiduidui.style"

///|
/// 表情载荷：isBarrageEmoji / emojiUuidList
pub const MAIDUIDUI_EXT_EMOJI : String = "maiduidui.emoji"

///|
/// 角色弹幕载荷：roleUuid / roleName / roleImage（本剧恒空，有值时保留）
pub const MAIDUIDUI_EXT_ROLE : String = "maiduidui.role"

///|
/// 反向转换器内嵌还原标记
pub const MAIDUIDUI_EXT_RESTORED : String = "maiduidui.restored_carrier"

// ---------------------------------------------------------------------------
// 反向转换器载体（与 tencent/mgtv/youku/aiyifan/hanjutv 同构）
// ---------------------------------------------------------------------------

///|
/// 内嵌载体字段名（per-item）
pub const MAIDUIDUI_DAN_ANY_FIELD : String = @dan_any.DAN_ANY_KEY

///|
/// 有损标记值
pub const MAIDUIDUI_LOSSY_FLAG : String = @dan_any.LOSSY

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
/// 当前实现的 transformer → 客户端信息（data=媒体编号 sactionUuid）
pub fn client_info(
  transformer : String,
  transformer_version : String,
  data : String,
) -> ClientInfo {
  @dan_any.ClientInfo::for_transformer(transformer, transformer_version, data)
}
