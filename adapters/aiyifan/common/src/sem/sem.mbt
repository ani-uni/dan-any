// 爱壹帆 / 酷播（aiyifan / iyf.tv / kubb.tv）弹幕语义映射辅助。
// 本包自含（适配器子包不依赖其它适配器子包，计划 §8）。
//
// == 探测义务落点：官方 APK + 官方网页前端 + 线上真实样本三方核对 ==
// 依据（2026-11-29，详见仓库外 iyf-research/aiyifan-api-research.md）：
// - 官方 APK `kubb-1-8-1.apk`（包名 com.ppde.ppcd，jadx 全量反编译）：
//   * com.ppde.ppcd.video.danmaku.b.<init>：position 0→1、1→5、2→4（弹幕引擎 mode）
//   * com.kuaishou.akdanmaku.data.DanmakuItemData：
//     DANMAKU_MODE_ROLLING=1 / DANMAKU_MODE_CENTER_BOTTOM=4 / DANMAKU_MODE_CENTER_TOP=5
//   * com.ppde.ppcd.utils.NormalUtil.v：`^#([0-9a-fA-f]{6}|[0-9a-fA-f]{8})$`（6 位与 8 位都收）
//   * com.ppde.ppcd.bean.BarrageBean：second 是 double、position/type/prefix 是 int
//   * com.ppde.ppcd.video.danmaku.e.h()：字号基准 18dp 由 DanmakuConfig.textSizeScale 缩放
//     （档位 1/2/3 → 0.667/1.0/2.0），**完全不来自弹幕字段**
// - 官方网页前端 https://www.kubb.tv/app/{main,runtime,chunks/*}.js：
//   * 位置枚举 QP6B：Barrel=0 / FixTop=1 / FixBottom=2
//   * 字号 getFontSizeValue：档位 0-4 → 14/18/22/26/30px（本地设置，默认档 2=22px）
//   * 透明度 getOpacityValue：档位 0-4 → 0.1/0.25/0.5/0.75/1（本地设置）
//   * 顶部/底部停留 4200ms；滚动 duration 7000-15000ms（本地速度档）
//   * 发送 payload {Contxt, Color, Font, Second: toFixed(4), position}
// - 线上真实样本（2026-11-29 实测，2986 条去重合集 / 5 个剧集 / 双通道）
//
// == 载体形态：两条通道，同一 item 结构（字段集不同）==
// 1) Web 通道 GET {m10.*}/api/video/getBarrage?cinema=1&page=1&size=N&uniqueKey={lid}_{vid}
//    → {ret:200, data:{code:0, msg, info:[...]}, msg}
//    item 有 addTime/font/gid/lid/vid/cid/id/isDeleted/isOfficalUP/processContext/reportCount
//    且 second 是**毫秒精度浮点**（实测 3 位小数，如 322.605）
// 2) App 通道 GET api.tripdata.app/api/Video/GetBarrages?mediaKey=&videoId=&videoType=
//    → {ret:200, data:{list:[...]}, msg}
//    item 少上述 11 个字段，且 second 被**截断成整型**（实测同一 guid 396/516 条与 Web 不同）
//
// 两通道 `page`/`size` 均被服务端忽略（实测 size=1/10/100/1000/30000 都返回全集），
// 单集最大实测 3214 条（庆余年第2季 ep01），故一次请求即全集、适配器不做分片。
//
// == 已彻底排除 protobuf 载体（2026-11-29）==
// - APK 内 `.proto` 文件数 = 0（unzip -l | grep -i "\.proto"）
// - strings classes*.dex | grep -i barrage 全部是 JSON/UI 字符串
// - GetBarrages 响应解析走 JSONObject.optJSONArray("list") + TypeToken<List<BarrageBean>>
// - 故只做 aiyifan-json，不做 aiyifan-pb
//
// == 字段去向总表 ==
//
// | 源字段            | 类型        | v2 语义                 | v3 去向 |
// |------------------|-------------|-------------------------|---------|
// | second           | num(int/float)| 秒（v2 无此平台）      | time.position_ms = round(second*1000) |
// | position         | int         | —                       | 0→SCROLL_RTL、1→TOP、2→BOTTOM（其余→SCROLL_RTL） |
// | color            | string      | —                       | font.color_argb（`#rrggbb` 补 FF；`#aarrggbb` 保留原 alpha） |
// | contxt           | string      | —                       | content.text（纯文本；Web 端按 innerHTML 渲染但实测无标签） |
// | guid             | string      | —                       | OriginRecord.source_danmaku.id |
// | uid              | int         | —                       | author.id{domain="aiyifan"}（0/缺失 → anonymous） |
// | uniqueKey/lid_vid| string      | —                       | MediaIdentifier.media_id |
// | addTime          | string      | —                       | **不进 send_time**；原串 → aiyifan.time（见下） |
// | font             | string      | —                       | aiyifan.style.font_raw（**不进 FontStyle**：官方无此语义） |
// | nickName/avatar/country/userKey/prefix | — | —                  | aiyifan.author |
// | good             | int         | —                       | aiyifan.signals.good（**不发 WeightSignal**：无官方公式） |
// | gid              | int         | —                       | aiyifan.signals.gid（会员等级徽章，Web getMembership 消费） |
// | lid/vid/cid/id   | num         | —                       | aiyifan.media |
// | type/level/bigV/isOfficalUP/processContext/isDeleted/reportCount/isLike/coin/isDrawCoin/isAdvert/advert* | — | — | aiyifan.raw |
//
// == addTime 的致命语义（2026-11-29 定案，用户确认）==
// 客户端构造式（chunks/2.*.js，sendDanmu 与 sendSameDanmu 各一处）：
//   new Date((new Date).toString().split("GMT")[0] + " UTC").toISOString().split(".")[0]
// 即：取**发送者本地墙钟**，砍掉 "GMT+0800 (...)" 后缀，再拼 " UTC" 当 UTC 解析，
// 最终得到带**伪造 Z**的字符串。UTC+8 用户北京时间 22:27 发弹幕 → 存 `22:27:00Z`。
// 秒数还被服务端截断为 :00（实测 2986/2986 全为 :00）。
// 分国家小时均值验证：corr(UTC 偏移, addTime 均值小时) = +0.48，东方国家小时小、
// 西方国家小时大 —— 正是"存的是发布者本地时间"的特征（单一服务器时区应接近 -1）。
// → 绝对时刻不可恢复，**不置 send_time**（计划 §5.2「未知不得伪造」）；
//   原串进 aiyifan.time 并记 FieldLoss。这与 youku 按 +08:00 解析不同：
//   youku 有单一固定时区，aiyifan 没有。
//
// == 明确不进标准语义（用户 2026-11-29 定案）==
// 1. **不发 size_px**：格式里没有任何字号字段（`font` 恒 ""），
//    APK 与网页都完全由客户端本地档位决定字号。
// 2. **不发 opacity**：同上，网页档位 0-4 → 0.1/0.25/0.5/0.75/1。
// 3. **不发 WeightSignal**：只有 good 点赞计数，无等级折算、无合成公式。
// 4. **addTime 不进 send_time**：见上。
// 5. **contxt 按纯文本**：Web 端 [innerHTML] 渲染，但实测 2986 条 HTML 标签命中 0
//    （仅 2 条用户手打的字面 `<` 剧名），按文本存并原样保留。
//
// == 颜色 alpha（用户 2026-11-29 定案）==
// `#aarrggbb` 形态（10/2986 条）保留原 alpha；空串（57/2986 条）不置 color_argb，
// 原串进 aiyifan.style.color_raw —— 区分"未设置"与"显式白色"，导出时按原形态回写。

// ---------------------------------------------------------------------------
// 平台常量
// ---------------------------------------------------------------------------

///|
/// 来源平台命名空间（danmu_api 与 dango 两个参考实现都用 aiyifan；品牌不随域名变）
pub const AIYIFAN_PLATFORM : String = "aiyifan"

///|
/// 默认颜色（客户端在 color 缺省/空串/非法时回退白色）
pub const AIYIFAN_DEF_COLOR : UInt32 = 4294967295U

///|
/// 不透明掩码（ARGB 的 alpha 通道）
const ARGB_OPAQUE : UInt32 = 4278190080U

///|
/// 0xFFFFFF 上限（24 位 RGB）
const RGB_MAX : Int64 = 16777215L

///|
/// 0xFFFFFFFF 上限（32 位 ARGB）
const ARGB_MAX : Int64 = 4294967295L

// ---------------------------------------------------------------------------
// 位置映射
// ---------------------------------------------------------------------------

///|
/// 官方 position → Placement。
/// 依据 APK `com.ppde.ppcd.video.danmaku.b.<init>`：
///   position==0 → 9=1（DANMAKU_MODE_ROLLING）
///   position==1 → 9=5（DANMAKU_MODE_CENTER_TOP）
///   position==2 → 9=4（DANMAKU_MODE_CENTER_BOTTOM）
/// 网页枚举 QP6B 印证：Barrel=0 / FixTop=1 / FixBottom=2。
/// 其余值（含负数）官方落滚动，这里同样处理。
pub fn position_to_placement(position : Int) -> @v3.Placement {
  if position == 1 {
    @v3.Placement::PLACEMENT_TOP
  } else if position == 2 {
    @v3.Placement::PLACEMENT_BOTTOM
  } else {
    @v3.Placement::PLACEMENT_SCROLL_RTL
  }
}

///|
/// Placement → 官方 position（aiyifan 无逆向滚动，LTR 折叠成滚动 0）
pub fn placement_to_position(p : @v3.Placement) -> Int {
  match p {
    @v3.Placement::PLACEMENT_TOP => 1
    @v3.Placement::PLACEMENT_BOTTOM => 2
    _ => 0
  }
}

///|
/// 位置值是否合法（0/1/2）。非法的 position 记 FieldLoss 后按滚动处理。
pub fn is_valid_position(position : Int) -> Bool {
  position == 0 || position == 1 || position == 2
}

// ---------------------------------------------------------------------------
// 时间
// ---------------------------------------------------------------------------

///|
/// second（秒，浮点；App 通道为整型）→ position_ms。
/// 官方 Web 样本 second 最多 3 位小数（2986 条无 >3 位），round 后无精度争议。
/// 负数 / 超 uint32 → None（调用方记 FieldLoss，不截断）。
pub fn second_to_position_ms(second : Double) -> UInt32? {
  if second < 0.0 {
    return None
  }
  let ms = (second * 1000.0).round()
  if ms < 0.0 || ms > 4294967295.0 {
    return None
  }
  Some(ms.to_uint())
}

///|
/// position_ms → second（导出用；秒为浮点，最多 3 位小数）
pub fn position_ms_to_second(ms : UInt32) -> Double {
  ms.to_double() / 1000.0
}

///|
/// 形如 `"YYYY-MM-DDTHH:mm:ss"` 的结构校验（**不做时区解析**）。
///
/// addTime 是发送者本地墙钟 + 伪造 Z，绝对时刻不可恢复（见文件头注释），
/// 因此这里只校验结构，供调用方决定是否记录 FieldLoss；不产出 epoch。
pub fn is_plausible_add_time(s : String) -> Bool {
  if s.length() != 19 {
    return false
  }
  if s.get_char(4).unwrap_or('x') != '-' || s.get_char(7).unwrap_or('x') != '-' {
    return false
  }
  if s.get_char(10).unwrap_or('x') != 'T' {
    return false
  }
  if s.get_char(13).unwrap_or('x') != ':' || s.get_char(16).unwrap_or('x') != ':' {
    return false
  }
  for i in [0, 1, 2, 3, 5, 6, 8, 9, 11, 12, 14, 15, 17, 18] {
    match s.get_char(i) {
      Some(c) =>
        if c < '0' || c > '9' {
          return false
        }
      None => return false
    }
  }
  true
}

// ---------------------------------------------------------------------------
// 颜色
// ---------------------------------------------------------------------------

///|
/// `#rrggbb` / `#aarrggbb` → ARGB。
///
/// 官方 APK `NormalUtil.v` 的判据是 `^#([0-9a-fA-f]{6}|[0-9a-fA-f]{8})$`，
/// 6 位补不透明 FF、8 位保留原 alpha（实测 10/2986 条是 8 位，如 `#ff00bacf`）。
/// 空串、缺 `#`、长度不符、含非 hex 字符 → None（调用方不置 color_argb，不伪造白色）。
pub fn parse_color_argb(raw : String) -> UInt32? {
  if raw.length() == 0 {
    return None
  }
  if raw.get_char(0).unwrap_or('x') != '#' {
    return None
  }
  let hex_len = raw.length() - 1
  if hex_len != 6 && hex_len != 8 {
    return None
  }
  let mut acc : UInt32 = 0U
  for i in 1..<raw.length() {
    let c = match raw.get_char(i) {
      Some(c) => c
      None => return None
    }
    let nibble : UInt32 = if c >= '0' && c <= '9' {
      (c.to_int() - '0'.to_int()).to_uint()
    } else if c >= 'a' && c <= 'f' {
      (c.to_int() - 'a'.to_int() + 10).to_uint()
    } else if c >= 'A' && c <= 'F' {
      (c.to_int() - 'A'.to_int() + 10).to_uint()
    } else {
      return None
    }
    acc = acc * 16U + nibble
  }
  if hex_len == 6 {
    Some(ARGB_OPAQUE | acc)
  } else {
    Some(acc)
  }
}

///|
/// 取 color 的 RGB 部分（丢 alpha）
pub fn rgb_of(argb : UInt32) -> UInt32 {
  argb & 16777215U
}

///|
/// 取 color 的 alpha 部分
pub fn alpha_of(argb : UInt32) -> UInt32 {
  (argb >> 24) & 255U
}

///|
/// 0xAARRGGBB → `"#rrggbb"`（alpha 为 FF）或 `"#aarrggbb"`（alpha 非 FF），小写。
///
/// 与原始形态一致：源侧 6 位颜色导出成 6 位、8 位导出成 8 位，保证往返字节等价。
pub fn format_color_argb(argb : UInt32) -> String {
  let digits : Array[Char] = [
    '0', '1', '2', '3', '4', '5', '6', '7', '8', '9', 'a', 'b', 'c', 'd', 'e', 'f',
  ]
  let out = StringBuilder::new()
  out.write_char('#')
  if alpha_of(argb) != 255U {
    out.write_char(digits[((argb >> 28) & 0xFU).to_int()])
    out.write_char(digits[((argb >> 24) & 0xFU).to_int()])
  }
  for shift in [20, 16, 12, 8, 4, 0] {
    out.write_char(digits[((argb >> shift) & 0xFU).to_int()])
  }
  out.to_string()
}

// ---------------------------------------------------------------------------
// 作者前缀样式（prefix）
// ---------------------------------------------------------------------------

///|
/// prefix 是否合法（0/1/2/3）。
/// APK `h.e()/h.f()`：0→「昵称:」、1→「昵称」、2→国家、3→无前缀；
/// Web 模板：仅 0/1 渲染头像+昵称，2 渲染国家，3 不渲染。
/// 属纯渲染样式开关，不承载内容语义。
pub fn is_valid_prefix(prefix : Int) -> Bool {
  prefix >= 0 && prefix <= 3
}

///|
/// prefix 是否会让客户端渲染作者头像（Web：1 或 0；APK：0/1 时加载头像）
pub fn prefix_shows_avatar(prefix : Int) -> Bool {
  prefix == 0 || prefix == 1
}

// ---------------------------------------------------------------------------
// 扩展载荷键（每个键唯一归属，不重复不丢弃；未列出者兜底进 aiyifan.raw）
// ---------------------------------------------------------------------------

///|
/// 未建模的原始顶层字段（type/level/bigV/isOfficalUP/processContext/isDeleted/
/// reportCount/isLike/coin/isDrawCoin/isLive/isAdvert/advertId/advertLinkUrl/
/// advertCallback/advertButtonDesc）
pub const AIYIFAN_EXT_RAW : String = "aiyifan.raw"

///|
/// 平台计数信号（good 点赞数、gid 会员等级）——不生成 WeightSignal（无官方公式）
pub const AIYIFAN_EXT_SIGNALS : String = "aiyifan.signals"

///|
/// 作者展示信息（nickName/avatar/country/userKey/prefix）
pub const AIYIFAN_EXT_AUTHOR : String = "aiyifan.author"

///|
/// 发送端样式原值（color_raw 保留大小写与 6/8 位形态、font_raw 恒 ""）
pub const AIYIFAN_EXT_STYLE : String = "aiyifan.style"

///|
/// 媒体身份副本（lid/vid/cid/id）——便于不依赖 OriginRecord 读取
pub const AIYIFAN_EXT_MEDIA : String = "aiyifan.media"

///|
/// 时间原值（add_time_raw）——**不进 send_time**（见文件头注释）
pub const AIYIFAN_EXT_TIME : String = "aiyifan.time"

///|
/// envelope 级文档元数据（ret/msg/data.code/data.msg）
pub const AIYIFAN_EXT_DOC : String = "aiyifan.doc"

///|
/// 标记：该 origin 的标准语义来自 `dan_any` 内嵌载体（导出侧据此继续写载体）
pub const AIYIFAN_EXT_RESTORED : String = "aiyifan.restored_carrier"

// ---------------------------------------------------------------------------
// 反向转换器载体（命名空间 dan_any，core 唯一归属的实现薄转发）
// ---------------------------------------------------------------------------

///|
/// 内嵌记录的 per-item JSON 载体字段名
pub const AIYIFAN_DAN_ANY_FIELD : String = @dan_any.DAN_ANY_KEY

///|
/// 内嵌 carrier 的有损标记串
pub const AIYIFAN_LOSSY_FLAG : String = @dan_any.LOSSY

///|
/// 反向转换器内嵌模式
#derive(Eq, Show)
pub(all) enum AiyifanEmbedMode {
  Embed
  Lossy
}

///|
/// 内嵌解析结果（转发 core dan_any 同名类型）
pub type DanAnyDecodeResult = @dan_any.DanAnyDecodeResult

///|
/// 解析内嵌串（hex(DanmakuRecord) 或 "lossy"）；Restored 已复核 content_digest
pub fn decode_dan_any(input : String) -> DanAnyDecodeResult raise {
  @dan_any.decode_embedded(input)
}

///|
/// 序列化标准弹幕记录为内嵌串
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
/// 当前实现的 transformer → 客户端信息（data=媒体编号 uniqueKey）
pub fn client_info(
  transformer : String,
  transformer_version : String,
  data : String,
) -> ClientInfo {
  @dan_any.ClientInfo::for_transformer(transformer, transformer_version, data)
}
