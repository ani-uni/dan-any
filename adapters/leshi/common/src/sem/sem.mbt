// 乐视视频（leshi / le.com）弹幕语义映射辅助。
// 本包自含（适配器子包不依赖其它适配器子包）。
//
// == 探测义务落点：官网前端 JS + 官方 APK + 线上真实响应 + 社区实现四方核对 ==
// 依据（2026-11-30，详见仓库外 leshi-research/）：
//
// 1) **无公开弹幕 API 文档 / 无开放平台**：`www.le.com` 是真实主站，`www.letv.com`
//    是空壳页；`open.letv.com`/`api.letv.com`/`developer.letv.com`/`open.le.com`
//    等候选主机均不可达。唯一载体 `GET https://hd-my.le.com/danmu/list`（JSONP，
//    匿名可用）：官方 `player.js` 的 `getTotalData`（字节 386150）发
//    `{vid, start: currentTime+5, amount:2000}`，`parseBarrageVO` 以 300 秒为桶。
//    **无 `end` 参数**：社区 `danmu_api/sources/leshi.js` 的 `start/end` 非官方约定
//    （实测 `end` 被忽略）；响应 `{code:200,data:{list:[...16 键 item...],user:[]}}`，
//    `data.user` 恒空且 bundle 从不读取。
//
// 2) **官方渲染器消费**（`player.js` `insertItem` 字节 388881）：只用
//    `start`/`txt`/`color`/`font`/`position`。`setColor`（字节 388729）：
//    6 位 hex 原样（大小写保留），非 6 位/空/`000000`→`FFFFFF`（UI 行为）；
//    `mapFontsize`（字节 388801）：l→24px、m→20px、s→18px、其它→20px；
//    位置 `1`=顶、`3`=底、**其它（含 2/4）→滚**（样本 1070 条 position=2 走滚）；
//    `innerText` 不做 HTML/emoji 解析。发送面板 `play_v2-index.js` 模块 998
//    让用户选 position(1/3/4)/font(l/m/s)/12 色，原样进 `/danmu/add`。
//
// 3) **线上真实样本**：`leshi-research/samples/seg_*.json` 4000 条/4 桶，
//    16 键恒定：`uid,start,txt,color,font,type,position,addtime,from,vip,
//    version,region,appid,sappid,platid,_id`。`start` 浮点秒（2781/4000），
//    `addtime` Unix 秒（`1795960009` = 2026-11-29 13:46:49 UTC），`_id` 19 位
//    十进制串（全唯一），`uid` 整数。其余 11 键渲染器完全不读，无 vip/from 配色。
//    颜文字（24 种）是 `txt` 里的字面 unicode，无 token/图片替换。
//
// 4) **官方 APK**：10.9.34（APKMirror，92MB）classes.dex 54MB 但
//    danmu/barrage 字符串 0、jadx 仅 5 类 stub，加固不可恢复；资源层 122 个
//    barrage/danmu 名佐证顶/滚/底 + 字号档位 + 颜色选择。7.2（APKPure，53MB）
//    多 DEX 未加固，`classes5.dex` 含 `http://hd.my.letv.com/danmu/list`、
//    `/danmu/add`、`BarrageBean.java`、`master.flame.danmaku.*` → **App 与 Web
//    共用同一 HTTP 载体**，无第二格式模块。
//
// 5) **社区参考边界**：`huangxd-/danmu_api` HEAD `sources/leshi.js` 用
//    `start/end`、`positionMap` 自建编号、`font` 硬编码 25、追加 `[leshi]` 后缀；
//    只用于定位端点，语义不采纳。v2 `ani-uni/dan-any` main 无 leshi adapter。
//
// == 字段去向总表 ==
//
// | 源字段 | v3 标准侧 | 扩展 |
// |---|---|---|
// | `_id` | record.id / source_danmaku.id / origin 材料 | leshi.raw |
// | `txt` | content.body.Text（原文，不 trim） | leshi.raw |
// | `start` | time.position_ms（浮点秒精确转毫秒） | leshi.raw |
// | `position` | placement（1顶/3底/其余滚） | leshi.raw |
// | `color` | appearance.font.color_argb | leshi.raw |
// | `font` | appearance.font.size_px（l24/m20/s18，FieldLoss） | leshi.raw |
// | `addtime` | send_time（Unix 秒，nanos=0） | leshi.raw |
// | `uid` | author.id（Identifier{domain:"leshi"}） | leshi.raw |
// | `from/vip/version/region/appid/sappid/platid/type` | — | leshi.signals + raw |
// | 根/data 其余字段 | — | leshi.doc |
//
// == 明确不进标准语义 ==
// 1. `from`/`vip` 无渲染消费 → 不发 WeightSignal/Tag。
// 2. `data.user` 恒空无消费 → 不解释。
// 3. 12 色板以外的颜色照实读取，不纠正；`000000` 保留黑色并发 FieldLoss。
// 4. 不伪造 opacity/bold/duration；不采纳社区 `[leshi]` 后缀与 `font=25`。
// 5. `font` 档位→像素来自官方 CSS `mapFontsize`，不是数据模型字段，发 FieldLoss。

// ---------------------------------------------------------------------------
// 平台常量
// ---------------------------------------------------------------------------

///|
/// 来源平台命名空间
pub const LESHI_PLATFORM : String = "leshi"

///|
/// uint32 毫秒上限（约 49.7 天）
const POSITION_MS_MAX : Int64 = 4294967295L

///|
/// 秒的上限：4294967 秒仍在 uint32 毫秒范围内
const POSITION_SECONDS_MAX : Int64 = 4294967L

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
// 时间：浮点秒字符串 → (秒, 纳秒) → position_ms
// ---------------------------------------------------------------------------

///|
/// 手扫十进制整数（非负），溢出返回 None。
fn digits_to_i64(s : String) -> Int64? {
  if s == "" {
    return None
  }
  let mut v : Int64 = 0L
  for ch in s {
    let code = ch.to_int()
    if code < 0x30 || code > 0x39 {
      return None
    }
    v = v * 10L + (code - 0x30).to_int64()
    if v > 9007199254740992L {
      return None
    }
  }
  Some(v)
}

///|
/// 浮点秒十进制串 → (秒, 纳秒)。不经 Double；负号/非法 → None。
/// 小数部分最多取 9 位，右补零到纳秒；超长部分截断。
pub fn parse_seconds_decimal(raw : String) -> (Int64, Int64)? {
  let t = raw.trim().to_owned()
  if t == "" {
    return None
  }
  if t.get_char(0).unwrap_or('x') == '-' {
    return None
  }
  let dot = t.find(".")
  let (sec_part, frac_part) : (String, String) = match dot {
    Some(i) => { let out : (String, String) = (t.substring(start=0, end=i), t.substring(start=i + 1)); out }
    None => { let out : (String, String) = (t, ""); out }
  }
  let sec = match digits_to_i64(sec_part) {
    Some(v) => v
    None => return None
  }
  if frac_part == "" {
    return Some((sec, 0L))
  }
  let mut frac : Int64 = 0L
  let mut count = 0
  for ch in frac_part {
    let code = ch.to_int()
    if code < 0x30 || code > 0x39 {
      return None
    }
    if count < 9 {
      frac = frac * 10L + (code - 0x30).to_int64()
      count += 1
    }
  }
  while count < 9 {
    frac *= 10L
    count += 1
  }
  Some((sec, frac))
}

///|
/// (秒, 纳秒) → position_ms。先按秒上限判断再乘，避免回绕绕过 uint32 检查。
pub fn seconds_to_ms(seconds : Int64, nanos : Int64) -> UInt32? {
  if seconds < 0L || seconds > POSITION_SECONDS_MAX {
    return None
  }
  let total = seconds * 1000L + nanos / 1000000L
  if total < 0L || total > POSITION_MS_MAX {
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

///|
/// 整数秒 + 纳秒 → 秒的十进制串（导出 start 用，保留 3 位毫秒精度）
pub fn fmt_seconds(seconds : Int64, nanos : Int64) -> String {
  if nanos == 0L {
    return seconds.to_string()
  }
  let ms = nanos / 1000000L
  let s = seconds.to_string()
  if ms == 0L {
    return s + ".0"
  }
  let ms_text = ms.to_string()
  let zeros = 3 - ms_text.length()
  s + "." + "0".repeat(zeros) + ms_text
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
// 位置：官方 1=顶 / 3=底 / 其余（含 2/4）=滚
// ---------------------------------------------------------------------------

///|
/// 平台 position → Placement。官方 insertItem 的 else 分支即滚动，恒有值。
pub fn position_of(position : Int64) -> @v3.Placement {
  if position == 1L {
    @v3.Placement::PLACEMENT_TOP
  } else if position == 3L {
    @v3.Placement::PLACEMENT_BOTTOM
  } else {
    @v3.Placement::PLACEMENT_SCROLL_RTL
  }
}

///|
/// Placement → 平台 position（导出用；官方发送面板只有 1/3/4）
pub fn placement_to_position(p : @v3.Placement) -> Int64 {
  match p {
    @v3.Placement::PLACEMENT_TOP => 1L
    @v3.Placement::PLACEMENT_BOTTOM => 3L
    _ => 4L
  }
}

// ---------------------------------------------------------------------------
// 颜色：6 位 hex → ARGB
// ---------------------------------------------------------------------------

///|
/// 单个 hex digit → 数值，非法 → None。
fn hex_digit(ch : Char) -> Int? {
  let code = ch.to_int()
  if code >= 0x30 && code <= 0x39 {
    Some(code - 0x30)
  } else if code >= 0x41 && code <= 0x46 {
    Some(code - 0x41 + 10)
  } else if code >= 0x61 && code <= 0x66 {
    Some(code - 0x61 + 10)
  } else {
    None
  }
}

///|
/// 6 位 hex 字符串 → ARGB（大小写不敏感）。非法 → None。
pub fn hex_color_to_argb(s : String) -> UInt32? {
  if s.length() != 6 {
    return None
  }
  let mut rgb : UInt32 = 0U
  for i in 0..<6 {
    let d = match hex_digit(s.get_char(i).unwrap_or('x')) {
      Some(v) => v
      None => return None
    }
    rgb = rgb * 16U + d.reinterpret_as_uint()
  }
  Some(rgb | ARGB_OPAQUE)
}

///|
/// ARGB → 小写 6 位 hex（导出跨格式记录时用）
///|
/// ARGB → 小写 6 位 hex（导出跨格式记录时用）
pub fn argb_to_hex(argb : UInt32) -> String {
  let digits : Array[Char] = ['0', '1', '2', '3', '4', '5', '6', '7', '8', '9', 'a', 'b', 'c', 'd', 'e', 'f']
  let rgb = argb & 0xFFFFFFU
  let mut out = ""
  for shift in [20, 16, 12, 8, 4, 0] {
    let nibble : Int = ((rgb >> shift) & 0xFU).reinterpret_as_int()
    out = out + digits[nibble].to_string()
  }
  out
}

// ---------------------------------------------------------------------------
// 字号：官方 mapFontsize 的档位（CSS 像素，非数据字段）
// ---------------------------------------------------------------------------

///|
/// 官方 font 档位 → CSS 像素。未知 → None。
pub fn font_to_px(font : String) -> UInt32? {
  match font {
    "l" => Some(24U)
    "m" => Some(20U)
    "s" => Some(18U)
    _ => None
  }
}

///|
/// CSS 像素 → 官方 font 档位（精确匹配；导出用）
pub fn px_to_font(px : UInt32) -> String? {
  match px {
    24U => Some("l")
    20U => Some("m")
    18U => Some("s")
    _ => None
  }
}

// ---------------------------------------------------------------------------
// 扩展载荷
// ---------------------------------------------------------------------------

///|
/// 整条原始 item（16 键原样）
pub const LESHI_EXT_RAW : String = "leshi.raw"

///|
/// 元数据信号：from/vip/version/region/appid/sappid/platid/type
pub const LESHI_EXT_SIGNALS : String = "leshi.signals"

///|
/// envelope 级元数据（根/data 键序 + 非条目字段）
pub const LESHI_EXT_DOC : String = "leshi.doc"

///|
/// 反向转换器内嵌还原标记
pub const LESHI_EXT_RESTORED : String = "leshi.restored_carrier"

///|
/// 内嵌载体字段名（per-item）
pub const LESHI_DAN_ANY_FIELD : String = @dan_any.DAN_ANY_KEY

///|
/// 有损标记值
pub const LESHI_LOSSY_FLAG : String = @dan_any.LOSSY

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
