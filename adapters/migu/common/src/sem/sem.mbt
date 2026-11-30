// 咪咕视频（migu / miguvideo）弹幕语义映射辅助。
// 本包自含（适配器子包不依赖其它适配器子包，计划 §8）。
//
// == 探测义务落点：官方 APK + 官网前端 JS + 两个社区实现 + 线上真实样本四方核对 ==
// 依据（2026-11-30，详见仓库外 migu-research/migu-api-research.md）：
//
// 1) **官方无公开弹幕 API 文档 / 开放平台**：`jadeite.migu.cn/search/v3/open-search` 只是官网搜索网关
//    （需 appId/terminalId 头，无文档）。点播弹幕唯一可复现接口：
//    `GET https://webapi.miguvideo.com/gateway/live_barrage/videox/barrage/v2/list/<epsId>/<pId>/<start>/<end>/020`
//    响应 AES-128-ECB 加密（密钥由 base64 `migu_gateway_key` 逐 nibble 代换派生）+ PKCS7，
//    解密后 `{"code":200,"body":{"result":[...]}}`，30 秒一片。
//    官网前端 WWWBulletView.js 与社区实现都指向同一端点。
//
// 2) **官方 APK 未加固、可完整反编译**（com.cmcc.cmvideo 6.8.10，169 MB，jadx 1.5.1）：
//    - `DanmakuQueryBean.ResultBean` 给出 result[] 全部字段：
//      `CEnd, CStart, EPointX, EPointY, SPointX, SPointY, colorList, commentId, hasLike, hp,
//      isComment, msg, pic, playtime, praiseCount, textcolor, textsize, ts, tsl, type, uid,
//      uname, vipLevel`（`numid`/`cid` 响应样本里有但 bean 未声明）。
//    - `DMK_Util.convertChatMessage` 是官方 VOD 字段转换：
//      * textcolor：空或 "FFFFFF" → `#FBFFFF`；否则补 `#`。
//      * `extend.setF(NumberUtils.toInt(resultBean.getType()))` —— 位置数值直接取 `type` 字符串。
//      * cStart/cEnd 同时非空才写并各自补 `#`；colorList 逗号串非空 → extend.setColorList。
//      * SPointX/Y/EPointX/Y → extend（渐变起止点归一化坐标）。
//      * textsize → extend；pic 非空且非 "null" → 头像。
//    - `WrapChatMsg.getType()`：f==4→4（TYPE_FIX_BOTTOM），f==5→5（TYPE_FIX_TOP），
//      其余（含线上 92% 的 "6" 与 "0"）→1（TYPE_SCROLL_RL）。
//      `IBarrageItem` 常量：`TYPE_FIX_BOTTOM=4, TYPE_FIX_TOP=5, TYPE_SCROLL_RL=1`。
//    - `BarrageStyleStuffer.setLinearGradient`：colorList 长度 >1 时按
//      `LinearGradient(SPointX*length, SPointY*height, EPointX*length, EPointY*height, colors, CLAMP)`
//      真实上屏渐变，首末色可由 cStart/cEnd 给出。官网 CSS 同样是 `linear-gradient(90deg,...)`。
//      → v3 FontStyle 只有单一 color_argb → 取首色 + **记 FieldLoss**。
//    - `BarrageTransitionUtil.getDanmaKuTextSize` 是本地字号档位换算（0→12/11,...4→24/20），
//      响应里的 textsize 只写入 extend 后无读取点 → **不发 size_px**（同 hanjutv fs / maiduidui dp18）。
//
// 3) **官网前端弹幕渲染 JS**（WWWBulletView.js，183 KB，内嵌官方 danmu.js）：
//    - `getbullets` 端点同上；`barrageColors` 接口返回 3 套 VIP 渐变配色（0,0→1,0 左到右）。
//    - `colorList` split(",") 长度>1 → `bullet-text-vip` + `linear-gradient(90deg,...)`；
//      否则 `style.color = textcolor || "#FBFFFF"`。→ 渐变真实上屏。
//    - 渲染器三态 scroll/top/bottom（`mode ||= "scroll"`）；`hp` 显示点赞图标、`praiseCount` 显示计数；
//      彩色弹幕屏蔽判据依赖 colorList/textcolor 白名单。
//    - `customFontSize`/`customOpacity`/`speed`/`range`/`highScorePriority` 都是**本地设置**，
//      `prior`/`score` 只用于同刻排序，不是弹幕字段。
//
// 4) **线上真实样本**（dango 保存的《咒术回战》30 秒片，100 条）：
//    type 6:92 / 4:4 / 5:3 / 0:1；textcolor "FBFFFF":65 / "":28 / "#FDA5D9":2 等；
//    textsize "18":83 / "1":17；colorList 16 条（2–3 色）；CStart/CEnd 17 条；
//    SPoint*/EPoint* 85 条（0/0/1）；tsl 毫秒墙钟发送时间；ts 15 位十进制串（语义未知）；
//    praiseCount 68 条；hp 恒 false；vipLevel 0..4；pic 恒空；l 1..40（疑似长度）。
//
// 5) **两个社区实现共同缺陷**（huangxd-/danmu_api、Danmaku-Anywhere/dango）：
//    都把 p 第二字段写死 1（滚动）—— 4/5 的顶部/底部弹幕全错；都用 textcolor 原值
//    （含空串与无 # 形态），丢失官方 #FBFFFF 默认；都丢弃 colorList 渐变、
//    CStart/CEnd、SPoint*/EPoint*、textsize、tsl、type 位置等。
//
// 6) **v2 仓库无 migu 支持**：DanUni 全仓 grep migu|咪咕 命中 0，无参考实现。
//
// == 字段去向总表 ==
// | 字段 | 覆盖 | 形态 | v3 标准侧 | 扩展 |
// | msg | 100% | 正文 | content.text | — |
// | playtime | 100% | 整秒 | time.position_ms = playtime×1000 | migu.raw（原值） |
// | type | 100% | "4"底/"5"顶/其余滚动 | placement（无损失映射） | migu.raw |
// | textcolor | 100% | RRGGBB/#RRGGBB/空 | font.color_argb（空→#FBFFFF） | migu.style |
// | colorList | 16% | 逗号分隔 2–3 色 | 取首色 + FieldLoss | migu.style |
// | CStart/CEnd | 17% | 渐变首末色 | 首色同上；末色无标准位 | migu.style |
// | SPointX/Y EPointX/Y | 85% | 归一化方向 0..1 | 无标准位 → FieldLoss | migu.style |
// | uid | 100% | 用户 ID | author.id | — |
// | commentId | 100% | 弹幕 ID | record.id / source_danmaku.id | — |
// | numid | 100% | 内容 ID | 由调用方注入 media_id | migu.meta |
// | tsl | 100% | 毫秒墙钟发送时间 | send_time（秒+纳秒） | migu.raw |
// | ts | 100% | 15 位十进制串（语义未知） | 不解释 | migu.meta |
// | priority | 100% | 恒 1；前端 prior 仅自发弹幕 | 不建语义 | migu.signals |
// | praiseCount | 68% | 点赞计数（官方 UI 显示） | 不发 WeightSignal | migu.signals |
// | hp | 100% | 是否显示点赞图标 | 不发语义 | migu.signals |
// | vipLevel | 100% | 用户会员等级 0..4 | 不建语义 | migu.meta |
// | textsize | 100% | "18"/"1"（本地字号覆盖） | 不发 size_px | migu.raw |
// | pic | 100% | 头像 URL（样本恒空） | author 无头像位 | migu.meta |
// | hasLike/isComment | 缺 | APK bean 有、样本无 | 不建模 | migu.raw |
// | aiScore/l/z | 部分 | AI 分数/疑似长度/未知 | 不建模 | migu.meta |
//
// == 明确不进标准语义 ==
// 1. **不发 size_px**：响应 textsize 不被官方渲染读取，客户端本地字号档位才是真的。
// 2. **不发 opacity**：customOpacity 是客户端本地设置。
// 3. **不建 Tag**：无字幕/高级/交互/直播/保护概念。
// 4. **不发 WeightSignal**：praiseCount 是点赞计数，官方无换算公式（同 bili/hanjutv）。
// 5. **渐变记 FieldLoss**：真实上屏渐变，v3 单色模型无法表达。
// ---------------------------------------------------------------------------

///|
/// 来源平台命名空间（品牌名，不随域名变）
pub const MIGU_PLATFORM : String = "migu"

///|
/// 官方无色/白弹幕默认色：`DMK_Util` 把空与 "FFFFFF" 都归一化为 `#FBFFFF`。
pub const MIGU_DEFAULT_COLOR : String = "#FBFFFF"

///|
/// `playtime`（秒）→ position_ms 的基数
const MS_PER_SECOND : Int64 = 1000L

///|
/// uint32 毫秒上限
const POSITION_MS_MAX : Int64 = 4294967295L

///|
/// 24 位 RGB 上限
const RGB_MAX : Int64 = 16777215L

///|
/// 不透明掩码（ARGB alpha=FF）。官方列表上屏用不透明色。
const ARGB_OPAQUE : UInt32 = 4278190080U

///|
/// 官方 `type` 字符串 → 标准 Placement。
///
/// 证据：APK DMK_Util `extend.setF(NumberUtils.toInt(type))` +
/// WrapChatMsg.getType()：`f==4→TYPE_FIX_BOTTOM(4)`、`f==5→TYPE_FIX_TOP(5)`、
/// 其余→`TYPE_SCROLL_RL(1)`。线上 type 6/0/4/5 四种都出现。
/// **全部值都有确定映射**（其余一律滚动），不是信息丢失 → 不记 FieldLoss。
pub fn placement_of(type_str : String) -> @v3.Placement {
  if type_str == "4" {
    @v3.Placement::PLACEMENT_BOTTOM
  } else if type_str == "5" {
    @v3.Placement::PLACEMENT_TOP
  } else {
    @v3.Placement::PLACEMENT_SCROLL_RTL
  }
}

///|
/// 数值形态的 type（兼容线上偶发数字）→ Placement（与字符串同映射）
pub fn placement_of_int(t : Int64) -> @v3.Placement {
  if t == 4L {
    @v3.Placement::PLACEMENT_BOTTOM
  } else if t == 5L {
    @v3.Placement::PLACEMENT_TOP
  } else {
    @v3.Placement::PLACEMENT_SCROLL_RTL
  }
}

///|
/// 导出时 Placement → 官方 type 字符串。
/// 官方没有独立的逆向滚动，SCROLL_LTR 与 UNSPECIFIED 都按滚动发送。
pub fn placement_to_type(p : @v3.Placement) -> String {
  match p {
    @v3.Placement::PLACEMENT_BOTTOM => "4"
    @v3.Placement::PLACEMENT_TOP => "5"
    _ => "6"
  }
}

///|
/// `playtime`（整秒）→ position_ms。负数或超 uint32 → None（不伪造）。
/// 先按秒比较再乘，避免 Int64 回绕绕过范围检查。
pub fn playtime_to_position_ms(t : Int64) -> UInt32? {
  if t < 0L {
    return None
  }
  if t > 4294967L {
    return None
  }
  let ms = t * MS_PER_SECOND
  if ms > POSITION_MS_MAX {
    None
  } else {
    Some(ms.to_uint())
  }
}

///|
/// position_ms → 官方 playtime（整秒，向下取整）
pub fn position_ms_to_playtime(ms : UInt32) -> Int64 {
  ms.to_int64() / MS_PER_SECOND
}

///|
/// 毫秒是否可由官方整秒无损表达。
pub fn is_whole_second(ms : UInt32) -> Bool {
  ms.to_int64() % MS_PER_SECOND == 0L
}

///|
/// `tsl`（毫秒墙钟）→ protobuf Timestamp（秒 + 纳秒）。
/// 负数或超出合理范围 → None（不伪造）。
pub fn tsl_to_timestamp(tsl : Int64) -> @protobuf.Timestamp? {
  if tsl <= 0L {
    return None
  }
  // 2000-01-01..2100-01-01 的毫秒范围，超出视为异常
  if tsl < 946684800000L || tsl > 4102444800000L {
    return None
  }
  let secs = tsl / 1000L
  let millis = tsl % 1000L
  Some({ seconds: secs, nanos: (millis * 1000000L).to_int() })
}

///|
/// protobuf Timestamp → `tsl` 字符串（毫秒）
pub fn timestamp_to_tsl(ts : @protobuf.Timestamp) -> String {
  let ms = ts.seconds * 1000L + (ts.nanos.to_int64() / 1000000L)
  ms.to_string()
}

///|
/// `#RRGGBB` / `RRGGBB` → 24 位 RGB（官方两种写法都发）。
/// 空串/非法 → None。
pub fn parse_color(s : String) -> Int64? {
  let text = if s.has_prefix("#") { s.substring(start=1) } else { s }
  if text.length() != 6 {
    return None
  }
  let mut v : Int64 = 0L
  for i = 0; i < 6; i = i + 1 {
    let d = hex_digit(text.get_char(i))
    if d < 0 {
      return None
    }
    v = v * 16L + d.to_int64()
  }
  if v > RGB_MAX {
    None
  } else {
    Some(v)
  }
}

///|
/// 单个 hex 字符 → 0..15；非 hex → -1
fn hex_digit(c : Char?) -> Int {
  match c {
    None => -1
    Some(ch) => {
      let code = ch.to_int()
      if code >= 48 && code <= 57 {
        code - 48
      } else if code >= 97 && code <= 102 {
        code - 87
      } else if code >= 65 && code <= 70 {
        code - 55
      } else {
        -1
      }
    }
  }
}

///|
/// 24 位 RGB → 不透明 ARGB
pub fn rgb_to_argb(rgb : UInt32) -> UInt32 {
  ARGB_OPAQUE | (rgb & 16777215U)
}

///|
/// 数值 RGB → ARGB（先掩码再补 alpha）
pub fn rgb_value_to_argb(rgb : Int64) -> UInt32 {
  rgb_to_argb((rgb & RGB_MAX).to_uint())
}

///|
/// ARGB → 24 位 RGB
pub fn rgb_of(argb : UInt32) -> UInt32 {
  argb & 16777215U
}

///|
/// 24 位 RGB → `#RRGGBB`（大写）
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
/// `colorList` 逗号串 → 各色 hex 数组（保留原写法，不规范化）
pub fn split_color_list(s : String) -> Array[String] {
  let out : Array[String] = []
  for part in s.split(",") {
    let t = part.trim().to_owned()
    if t != "" {
      out.push(t)
    }
  }
  out
}

///|
/// 是否官方渐变（colorList 长度 ≥ 2）
pub fn is_gradient(color_count : Int) -> Bool {
  color_count > 1
}

///|
/// 归一化渐变方向坐标是否合法（0..1 的浮点）
pub fn is_valid_point(v : Double) -> Bool {
  v >= 0.0 && v <= 1.0
}

///|
/// 计数字段是否合法非负（praiseCount）
pub fn is_valid_counter(v : Int64) -> Bool {
  v >= 0L && v <= POSITION_MS_MAX
}

///|
/// 未建模的顶层键兜底载荷
pub const MIGU_EXT_RAW : String = "migu.raw"

///|
/// 配色/样式原值：textcolor / colorList / CStart / CEnd / SPoint*/EPoint*
pub const MIGU_EXT_STYLE : String = "migu.style"

///|
/// 信号原值：praiseCount / hp / priority
pub const MIGU_EXT_SIGNALS : String = "migu.signals"

///|
/// 其它平台语义原值：numid / ts / vipLevel / pic / aiScore / l / z / hasLike / isComment
pub const MIGU_EXT_META : String = "migu.meta"

///|
/// 反向转换器内嵌还原标记
pub const MIGU_EXT_RESTORED : String = "migu.restored_carrier"

///|
/// 内嵌载体字段名（per-item）
pub const MIGU_DAN_ANY_FIELD : String = @dan_any.DAN_ANY_KEY

///|
/// 有损标记值
pub const MIGU_LOSSY_FLAG : String = @dan_any.LOSSY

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
/// 当前实现的 transformer → 客户端信息（data=媒体编号）
pub fn client_info(
  transformer : String,
  transformer_version : String,
  data : String,
) -> ClientInfo {
  @dan_any.ClientInfo::for_transformer(transformer, transformer_version, data)
}
