// 红果短剧（hongguo / hongguoduanju.com）弹幕语义映射辅助。
// 本包自含（适配器子包不依赖其它适配器子包）。
//
// == 探测义务落点：官网前端 JS + 官方 APK + 线上真实响应 + 社区实现四方核对 ==
// 依据（2026-11-30，详见仓库外 hongguo-research/、hongguo-gh-research/、
// hongguo-apk-research/）：
//
// 1) **无公开弹幕 API 文档 / 无开放平台**：`hongguoduanju.com` 首页无
//    "开放平台/开发者/API"，`developer/open/api/dev/docs/platform.hongguoduanju.com`
//    等候选子域 TLS 不可达。两个一手载体：
//    - Web `GET https://hongguoduanju.com/api/pc/danmaku`（匿名可用）：
//      `{isSuccess,data:{items:[{offset_time,offset_time_ms,id,content}],
//      has_more,next_cursor,next_query_time_ms,next_offset}}`。
//      官方前端 `js/async/i.b5090d0011.js` 模块 vxB 发请求，模块 z2a 把
//      `start = Number(offset_time_ms)+1000`、`mode:"scroll"`、白色 `#ffffff`、
//      14px、500 字重硬编码进 xgplayer；**没有任何逐条颜色/位置/字号/作者/点赞字段**。
//      线上样本 10 条 + 第 2 页 4 条验证：`offset_time_ms` 是毫秒播放偏移，
//      `offset_time` 是整数秒，`id` 19 位十进制串，`content` 可含 `[尬笑]` 表情码。
//    - App `POST /novel/commentapi/comment/list/{vid}/v1/`（签名）：
//      `data.data_list[].comment`：`common.content.text` / `expand.offset_time`（ms）
//      / `expand.danmaku_position_type` / `stat.digg_count` / `create_timestamp`
//      / `user_info` 等。字段存在性来自官方 APK 7.2.4/7.4.7 反编译模型；
//      真实签名响应本轮未抓到，App fixture 按 APK 模型 + 社区结构化样本合成。
//
// 2) **官方位置枚举**（`com/dragon/read/rpc/model/DanmakuPositionType.java`）：
//      `Rolling(0), Bottom(1), Top(2)`，`findByValue` 只认 0/1/2。
//    社区实现（danmu_api/Tomorrow/iDuanJu 等）按 bili 习惯写 `2=top/3=bottom`
//    与官方冲突 —— 用户定案：社区实现只作数据获取参考，冲突以官方为准，
//    **不做社区兼容分支**（不把 3 猜成底部）。
//
// 3) **`create_timestamp` 是 Unix 秒**（追加一手实测）：官方 APK 在
//    `C72137g0.java:1263`、`C9462e.java:1136`、`CommonCommentCSVHelper.java:906`、
//    `py1/C115269i.java:589` 等处 `createTimestamp * 1000` 后交给只接受毫秒的
//    `DateUtils.parseTimeInCommentRuleV3`；线上 web 评论接口 `create_time` 均为
//    10 位串（1794998625…，对应 2026-11 月），web JS 同样 `1e3*Number(n)`。
//    结论：绝对墙钟 Unix 秒 → send_time（nanos=0）。相对播放位置是
//    `expand.offset_time`（ms），两者不可混用。
//
// 4) **官方 APK 里不进标准语义的字段**：
//    - `DanmakuTextSize`（SMALLER/SMALL/DEFAULT/LARGE/LARGER = 12/14/16/18/20）
//      与 `DanmakuSpeed` 是**本地设置档位**，不随弹幕走；
//    - `DanmakuStyle` 只有 `avatar_bg_image`/`background_image`/`icon`/
//      `username_color`，是装饰，**不含文字颜色**；
//    - `digg_count` 在 APK 里只用于 UI 计数（<10000 原样、<1e8 万、否则亿），
//      **无权重公式** → 不发 WeightSignal。
//
// 5) **社区参考边界**：`huangxd-/danmu_api` HEAD 的 hongguo.js 有完整双通道，
//    但位置硬编码 1、颜色硬编码 16777215、文本附加 `[hongguo]` —— 均不采纳。
//    v2 `ani-uni/dan-any` 各 tag（v2.0.3–v2.3.9）与 `dango` 均无 hongguo adapter。
//
// == 字段去向总表 ==
//
// | 源字段 | 载体 | v3 标准侧 | 扩展 |
// |---|---|---|---|
// | `id` | Web | record.id / source_danmaku.id / origin 材料 | hongguo.raw |
// | `content` | Web | content.body.Text（保留 [emoji] 码） | hongguo.raw |
// | `offset_time_ms` | Web | time.position_ms（优先） | hongguo.raw |
// | `offset_time` | Web | 无 ms 时 ×1000 兜底 | hongguo.raw |
// | 根/data 其余字段 | Web | — | hongguo.doc |
// | `comment_id` | App | record.id / source_danmaku.id | hongguo.raw |
// | `common.content.text` / `text` | App | content.body.Text | hongguo.raw |
// | `expand.offset_time` | App | time.position_ms | hongguo.raw |
// | `expand.danmaku_position_type` | App | placement 0/1/2 | hongguo.raw |
// | `create_timestamp` | App | send_time（Unix 秒） | hongguo.raw |
// | `stat.digg_count` / 其它 | App | — | hongguo.signals |
// | 未知键 | 两者 | — | hongguo.raw |
//
// == 明确不进标准语义 ==
// 1. Web 恒 SCROLL_RTL，前端硬编码白色/14px/scroll 是渲染约定，不写进颜色/字号。
// 2. App 没有 danmaku_position_type 时不猜位置；未知值回退滚动 + FieldLoss。
// 3. 不发 size_px/opacity/bold/WeightSignal/Tag。
// 4. 颜色键只在响应里实际出现时防御性读取，默认白不伪造。
// 5. Web 前端 `offset_time_ms + 1000` 是渲染偏移，不写入接口原值。

// ---------------------------------------------------------------------------
// 平台常量
// ---------------------------------------------------------------------------

///|
/// 来源平台命名空间
pub const HONGGUO_PLATFORM : String = "hongguo"

///|
/// 默认颜色（仅导出跨格式记录时用于重建；不声称源字段）
pub const HONGGUO_DEFAULT_COLOR : String = "16777215"

///|
/// uint32 毫秒上限（约 49.7 天）
const POSITION_MS_MAX : Int64 = 4294967295L

///|
/// 秒的上限：4294967 秒仍在 uint32 毫秒范围内
const POSITION_SECONDS_MAX : Int64 = 4294967L

///|
/// 24 位 RGB 上限
const RGB_MAX : Int64 = 16777215L

///|
/// 不透明 ARGB 掩码
const ARGB_OPAQUE : UInt32 = 4278190080U

///|
/// Timestamp 合法范围 2000-01-01 00:00:00 UTC（秒）
const TIMESTAMP_SECONDS_MIN : Int64 = 946684800L

///|
/// Timestamp 合法范围 2100-01-01 00:00:00 UTC（秒）
const TIMESTAMP_SECONDS_MAX : Int64 = 4102444800L

// ---------------------------------------------------------------------------
// 十进制解析（带溢出保护，不经 Double）
// ---------------------------------------------------------------------------

///|
/// 逐位累计十进制整数（不接受符号/空白）。
/// 超过 Int64 安全上限直接 None，避免回绕后绕过 uint32/时间范围检查。
fn digits_to_i64(text : String, allow_empty : Bool) -> Int64? {
  let len = text.length()
  if len == 0 {
    return if allow_empty { Some(0L) } else { None }
  }
  let mut v : Int64 = 0L
  for i = 0; i < len; i = i + 1 {
    match text.get_char(i) {
      Some(c) =>
        if c < '0' || c > '9' {
          return None
        } else {
          let digit = (c.to_int() - 48).to_int64()
          if v > 922337203685477580L ||
            (v == 922337203685477580L && digit > 7L) {
            return None
          }
          v = v * 10L + digit
        }
      None => return None
    }
  }
  Some(v)
}

///|
/// 十进制字符串 → Int64（容忍符号与首尾空白；空/非法/溢出 → None）
pub fn parse_int64_str(s : String) -> Int64? {
  let t = s.trim().to_owned()
  let len = t.length()
  if len == 0 {
    return None
  }
  let mut neg = false
  let mut i = 0
  if t.get_char(0) == Some('-') {
    neg = true
    i = 1
  } else if t.get_char(0) == Some('+') {
    i = 1
  }
  if i >= len {
    return None
  }
  let digits = if i == 0 {
    t
  } else {
    t.substring(start=i)
  }
  match digits_to_i64(digits, false) {
    Some(v) => Some(if neg { -v } else { v })
    None => None
  }
}

// ---------------------------------------------------------------------------
// 时间：offset_time_ms / offset_time×1000 / expand.offset_time → position_ms
// ---------------------------------------------------------------------------

///|
/// 毫秒十进制串 → position_ms。负数/超 uint32 → None（不回绕）。
pub fn parse_ms_decimal(raw : String) -> UInt32? {
  let t = raw.trim().to_owned()
  if t == "" {
    return None
  }
  let v = match parse_int64_str(t) {
    Some(n) => n
    None => return None
  }
  if v < 0L || v > POSITION_MS_MAX {
    return None
  }
  Some(v.to_uint())
}

///|
/// 整数秒 → position_ms（先判上限再乘，避免回绕绕过 uint32 检查）。
pub fn position_seconds_to_ms(seconds : Int64) -> UInt32? {
  if seconds < 0L || seconds > POSITION_SECONDS_MAX {
    return None
  }
  let total = seconds * 1000L
  if total > POSITION_MS_MAX {
    None
  } else {
    Some(total.to_uint())
  }
}

///|
/// position_ms → 毫秒十进制串（导出用）
pub fn fmt_ms(ms : UInt32) -> String {
  ms.to_int64().to_string()
}

// ---------------------------------------------------------------------------
// 发送时间：Unix 秒 → Timestamp
// ---------------------------------------------------------------------------

///|
/// Unix 秒（十进制）→ Timestamp（nanos=0）。
/// 2000..2100 之外 / 非法 → None（不伪造）。
pub fn unix_seconds_to_timestamp(seconds : Int64) -> @protobuf.Timestamp? {
  if seconds < TIMESTAMP_SECONDS_MIN || seconds > TIMESTAMP_SECONDS_MAX {
    return None
  }
  Some({ seconds, nanos: 0 })
}

///|
/// Timestamp → Unix 秒（秒级源：nanos 四舍五入到整秒）
pub fn timestamp_to_unix_seconds(ts : @protobuf.Timestamp) -> Int64 {
  if ts.nanos >= 500000000 {
    ts.seconds + 1L
  } else {
    ts.seconds
  }
}

// ---------------------------------------------------------------------------
// 位置：官方 DanmakuPositionType 0=Rolling / 1=Bottom / 2=Top
// ---------------------------------------------------------------------------

///|
/// 官方枚举数值 → v3 Placement；未知值 → None（调用方记 FieldLoss 并回退滚动）。
pub fn position_of(value : Int64) -> @v3.Placement? {
  if value == 0L {
    Some(@v3.Placement::PLACEMENT_SCROLL_RTL)
  } else if value == 1L {
    Some(@v3.Placement::PLACEMENT_BOTTOM)
  } else if value == 2L {
    Some(@v3.Placement::PLACEMENT_TOP)
  } else {
    None
  }
}

///|
/// v3 Placement → 官方枚举数值。SCROLL_LTR 在官方没有对应值 → None。
pub fn placement_to_position(p : @v3.Placement) -> Int64? {
  match p {
    @v3.Placement::PLACEMENT_SCROLL_RTL => Some(0L)
    @v3.Placement::PLACEMENT_BOTTOM => Some(1L)
    @v3.Placement::PLACEMENT_TOP => Some(2L)
    _ => None
  }
}

///|
/// Web 载体恒定滚动（前端硬编码 mode:"scroll"；官方未实现其它位置）。
pub fn web_placement() -> @v3.Placement {
  @v3.Placement::PLACEMENT_SCROLL_RTL
}

// ---------------------------------------------------------------------------
// 颜色（防御性：只在源响应实际出现颜色键时使用）
// ---------------------------------------------------------------------------

///|
fn hex_digit(c : Char) -> Int {
  if c >= '0' && c <= '9' {
    c.to_int() - 48
  } else if c >= 'a' && c <= 'f' {
    c.to_int() - 87
  } else if c >= 'A' && c <= 'F' {
    c.to_int() - 55
  } else {
    -1
  }
}

///|
/// 6 位十六进制 → 24 位 RGB（不接受前缀）
fn hex_rgb(text : String) -> Int64? {
  if text.length() != 6 {
    return None
  }
  let mut v : Int64 = 0L
  for i = 0; i < 6; i = i + 1 {
    let d = match text.get_char(i) {
      Some(c) => hex_digit(c)
      None => -1
    }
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
fn is_all_digits(text : String) -> Bool {
  if text.length() == 0 {
    return false
  }
  for i = 0; i < text.length(); i = i + 1 {
    match text.get_char(i) {
      Some(c) =>
        if c < '0' || c > '9' {
          return false
        }
      None => return false
    }
  }
  true
}

///|
/// 颜色原值 → 24 位 RGB。十进制 / #RRGGBB / 裸 6 位 hex；空/非法 → None。
pub fn parse_color(raw : String) -> Int64? {
  let text = raw.trim().to_owned()
  if text == "" {
    return None
  }
  if text.has_prefix("#") {
    return hex_rgb(text.substring(start=1))
  }
  if is_all_digits(text) {
    match parse_int64_str(text) {
      Some(v) =>
        if v >= 0L && v <= RGB_MAX {
          Some(v)
        } else {
          None
        }
      None => None
    }
  } else {
    hex_rgb(text)
  }
}

///|
/// 24 位 RGB → 不透明 ARGB
pub fn rgb_to_argb(rgb : UInt32) -> UInt32 {
  ARGB_OPAQUE | (rgb & 16777215U)
}

///|
/// 数值 RGB → ARGB
pub fn rgb_value_to_argb(rgb : Int64) -> UInt32 {
  rgb_to_argb((rgb & RGB_MAX).to_uint())
}

///|
/// ARGB → 24 位 RGB
pub fn rgb_of(argb : UInt32) -> UInt32 {
  argb & 16777215U
}

///|
/// 24 位 RGB → 十进制字符串
pub fn rgb_to_decimal(rgb : UInt32) -> String {
  rgb.to_int().to_string()
}

// ---------------------------------------------------------------------------
// 扩展载荷
// ---------------------------------------------------------------------------

///|
/// 整条原始 item（含未知键）
pub const HONGGUO_EXT_RAW : String = "hongguo.raw"

///|
/// 点赞与状态信号：digg_count/status/comment_type/user_info 等
pub const HONGGUO_EXT_SIGNALS : String = "hongguo.signals"

///|
/// envelope 级元数据（根/data 键序 + 非条目字段）
pub const HONGGUO_EXT_DOC : String = "hongguo.doc"

///|
/// 导入时跳过的原始条目（空文本/非对象/c 缺失），保留原始序位
pub const HONGGUO_EXT_SKIPPED : String = "hongguo.skipped"

///|
/// 反向转换器内嵌还原标记
pub const HONGGUO_EXT_RESTORED : String = "hongguo.restored_carrier"

///|
/// 内嵌载体字段名（per-item）
pub const HONGGUO_DAN_ANY_FIELD : String = @dan_any.DAN_ANY_KEY

///|
/// 有损标记值
pub const HONGGUO_LOSSY_FLAG : String = @dan_any.LOSSY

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
pub fn client_info(
  transformer : String,
  transformer_version : String,
  data : String,
) -> ClientInfo {
  @dan_any.ClientInfo::for_transformer(transformer, transformer_version, data)
}
