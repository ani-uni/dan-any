// ArtPlayer 弹幕插件（artplayer-plugin-danmuku）JSON 语义映射辅助。
// 本包自含（适配器子包不依赖其它适配器子包，计划 §8）。
//
// 依据（不只依赖 v2，另核对官方仓库源码，2026-11-29）：
// - zhw2590582/ArtPlayer `packages/artplayer-plugin-danmuku/src/danmuku.js`：
//   每条弹幕的 scheme（`emit()` 内 validator 调用）为
//     { id: '?string', text: 'string', mode: '?number', color: '?string',
//       time: '?number', border: '?boolean', style: '?object' }
//   默认值：`Danmuku.option.color='#FFFFFF'`、`mode=0`、`fontSize=25`（播放器级，非条目级）。
//   - `text` 必填且 `if (!danmu.text.trim()) return this` → **空/纯空白文本整条丢弃**。
//   - `mode` 只允许 0/1/2，其它值 `if (![0,1,2].includes(danmu.mode)) return this`
//     → **整条丢弃**（与 DPlayer 的"折叠为滚动"不同）。
//   - `time` 若为 falsy（缺省/0）：`danmu.time = this.art.currentTime + 0.5`
//     → 0 不是"视频开头"，而是"加载时刻+0.5s"（运行时不确定）。
//   - `color` 为**任意 CSS 颜色串**（不是 hex 数值），直接 `$ref.style.color = danmu.color`。
//   - `border`：`style.border = '1px solid ' + color` + 半透明背景。
//   - `style`：`setStyles($ref, danmu.style)` → 任意 CSS 属性覆盖（v2 视为"高级渲染"）。
//   - `id`：文档未列出，但 scheme 接受 `?string`，用于 `$ref.dataset.id`（悬停标识）。
// - 官方文档 https://artplayer.org/document/plugin/danmuku.html 的 danmuku 条目只列
//   text/time/mode/color/border/style（无 id），与源码的 optional `id` 一致（源码为准）。
//
// 容器形态：官方 `danmuku` 选项接受 **数组**（或返回数组的函数、B 站 XML 链接字符串）。
// v2 适配器使用 `{ danmuku: [...] }` 包装对象（便于携带 danuni tip）；v3 导入两者
// 都接受，导出沿用 v2 的包装对象形态（保留根级 dan_any 产物信息位，见 transformer）。
//
// 字段去向总表（探测义务：v2 源码 git show main:src/adapters/artplayer.ts +
// 上述官方源码逐行核对）：
//
// | 源字段                        | v2 语义                              | v3 去向 |
// |-------------------------------|--------------------------------------|---------|
// | id（官方 optional string）    | v2 不读                              | DanmakuRecord.id（平台稳定 ID）+ source_danmaku |
// | text                          | content                              | content.body Text；空/纯空白 → 跳过 + FieldLoss |
// | time（秒，浮点）              | progress = (time ?? 0) * 1000        | position_ms（十进制精确舍入）；缺省 → 不伪造（None + note） |
// | mode 0/1/2                    | transMode(artplayer)→Normal/Top/Bottom | PLACEMENT_SCROLL_RTL / TOP / BOTTOM |
// | mode 其它                     | （v2 折叠为 Normal）                  | **整条跳过 + FieldLoss**（官方 `emit` 直接 return） |
// | color（CSS 颜色串）           | Number(("#"+hex).replace('#','0x'))  | 可解析的 #RGB/#RRGGBB → color_argb；其它 → 不映射 + FieldLoss，原串进 artplayer.color |
// | border（bool）                | extra.artplayer.border                | artplayer.style 扩展 + TAG_ADVANCED + Native(text)（v2 modeExtCheck） |
// | style（object）               | extra.artplayer.style                 | artplayer.style 扩展 + TAG_ADVANCED + Native(text) |
// | （无字号字段）                | defaultUniDM.fontsize=25 / 插件全局 fontSize=25 | 不发 size_px（条目无字号，插件字号是播放器级设置） |
// | （无发送时间字段）            | ctime=导入时刻（伪造）                | send_time 缺省不伪造 |
// | （无 weight 字段）            | defaultUniDM.weight=0                | 不发 WeightSignal |
// | playerID（v2 入参，可空）     | SOID=playerID@domain / fromNull       | MediaIdentifier{platform="artplayer", media_id} |
// | domain（v2 入参，默认 other） | 身份命名空间                          | 固定 "artplayer"（v3 命名空间按平台） |

///|
/// 来源平台命名空间（v2 适配器入参 domain 的 v3 形态：按平台固定）
pub const ARTPLAYER_PLATFORM : String = "artplayer"

///|
/// 官方插件默认颜色（Danmuku.option.color）
pub const ARTPLAYER_DEF_COLOR : UInt32 = 16777215U // 0xffffff

///|
/// 扩展 payload 类型：v2 ExtraArtplayer 对齐（{"border":..,"style":{..}}）
pub const ARTPLAYER_EXT_STYLE : String = "artplayer.style"

///|
/// 扩展 payload 类型：color 原始 CSS 串（{"color":"#FFFFFF"}，非 hex 形态也原样保留）
pub const ARTPLAYER_EXT_COLOR : String = "artplayer.color"

///|
/// 扩展 payload 类型：v2 入参对齐（{"domain":"..","player_id":".."}）
pub const ARTPLAYER_EXT_EXTRA : String = "artplayer.extra"

///|
/// ArtPlayer 模式（wire 数值）→ v3 Placement（官方 0/1/2 之外整条丢弃，调用方先判 is_known_mode）
pub fn mode_to_placement(m : Int) -> @v3.Placement {
  match m {
    0 => @v3.PLACEMENT_SCROLL_RTL
    1 => @v3.PLACEMENT_TOP
    2 => @v3.PLACEMENT_BOTTOM
    _ => @v3.PLACEMENT_UNSPECIFIED
  }
}

///|
/// 官方 mode 合法集合（0/1/2）
pub fn is_known_mode(m : Int) -> Bool {
  m >= 0 && m <= 2
}

///|
/// v3 Placement → ArtPlayer mode（导出方向，对齐 v2 ArtplayerTransformer：
/// Top→1、Bottom→2、其余→0；SCROLL_LTR/UNSPECIFIED 折叠为 0——格式无逆向表示）。
pub fn placement_to_mode(p : @v3.Placement) -> Int {
  match p {
    @v3.PLACEMENT_TOP => 1
    @v3.PLACEMENT_BOTTOM => 2
    _ => 0
  }
}

///|
/// 解析 CSS 颜色串中可直接映射到 0xRRGGBB 的形态：
/// "#RGB"（展开）、"#RRGGBB"、无 "#" 的 "RGB"/"RRGGBB"。其它（rgb()/hsl()/命名色/
/// "#RGBA"/"#RRGGBBAA"）返回 None——标准 color_argb 无法无损承载，原串进扩展。
pub fn parse_css_hex_color(s : String) -> UInt32? {
  let t = s.trim().to_string()
  let body = if t.length() > 0 && t.get_char(0) == Some('#') {
    t.substring(start=1).to_string()
  } else {
    t
  }
  let n = body.length()
  let expanded = if n == 3 {
    Some(
      "\{ch_str(body, 0)}\{ch_str(body, 0)}\{ch_str(body, 1)}\{ch_str(body, 1)}\{ch_str(body, 2)}\{ch_str(body, 2)}",
    )
  } else if n == 6 {
    Some(body)
  } else {
    None
  }
  match expanded {
    Some(hex6) =>
      match @dan_any.hex_decode(hex6) {
        Some(b) => {
          let r = b[0].to_int()
          let g = b[1].to_int()
          let bl = b[2].to_int()
          Some((((r << 16) | (g << 8)) | bl).to_uint())
        }
        None => None
      }
    None => None
  }
}

///|
/// 单字符取字符串（越界给空串）
fn ch_str(s : String, i : Int) -> String {
  match s.get_char(i) {
    Some(c) => c.to_string()
    None => ""
  }
}

///|
/// 0xRRGGBB → "#RRGGBB"（恒 6 位大写；官方默认即此形态）
pub fn format_hex_color(color : UInt32) -> String {
  let digits : Array[Char] = [
    '0', '1', '2', '3', '4', '5', '6', '7', '8', '9', 'A', 'B', 'C', 'D', 'E', 'F',
  ]
  let mut out = "#"
  for shift in [20, 16, 12, 8, 4, 0] {
    out = out + digits[((color >> shift) & 0xF).to_int()].to_string()
  }
  out
}

///|
/// 数字字符串 → Int64（mode 等整数段）。非法返回 None。
pub fn parse_int64_str(s : String) -> Int64? {
  let t = s.trim().to_string()
  let len = t.length()
  if len == 0 {
    return None
  }
  let mut neg = false
  let mut i = 0
  match t.get_char(0) {
    Some('-') => {
      neg = true
      i = 1
    }
    Some('+') => i = 1
    _ => ()
  }
  if i >= len {
    return None
  }
  let mut v : Int64 = 0L
  while i < len {
    match t.get_char(i) {
      Some(c) if c >= '0' && c <= '9' => v = v * 10L + (c.to_int() - 48).to_int64()
      _ => return None
    }
    i += 1
  }
  Some(if neg { -v } else { v })
}

///|
/// 十进制秒文本（"12.34" / "1.2e1" 拒绝）→ 毫秒（最近毫秒半值远离零）。
/// 与 bili-common/sem、ddplay/common 同算法（本包自含实现）。
pub fn parse_decimal_seconds_ms(s : String) -> UInt32? {
  let text = s.trim().to_string()
  let len = text.length()
  if len == 0 {
    return None
  }
  let mut int_part : Int64 = 0L
  let frac : Array[Int] = []
  let mut dot_seen = false
  let mut i = 0
  while i < len {
    match text.get_char(i) {
      Some(c) if c >= '0' && c <= '9' => {
        let d = c.to_int() - 48
        if dot_seen {
          frac.push(d)
        } else {
          int_part = int_part * 10L + d.to_int64()
        }
      }
      Some('.') =>
        if dot_seen {
          return None
        } else {
          dot_seen = true
        }
      _ => return None
    }
    i += 1
  }
  let mut base = int_part * 1000L
  let weights : Array[Int64] = [100L, 10L, 1L]
  for idx in 0..<3 {
    let d = if idx < frac.length() { frac[idx] } else { 0 }
    base += d.to_int64() * weights[idx]
  }
  if frac.length() > 3 && frac[3] >= 5 {
    base += 1L
  }
  if base < 0L || base > 4294967295L {
    return None
  }
  Some(base.to_uint())
}

///|
/// 毫秒 → 秒的十进制原文（"65"/"65.5"/"65.012"，对齐 v2 `progress/1000`）
pub fn format_seconds(ms : UInt32) -> String {
  let sec = ms / 1000U
  let rem = ms % 1000U
  if rem == 0U {
    return sec.to_string()
  }
  let mut frac = rem.to_string()
  while frac.length() < 3 {
    frac = "0" + frac
  }
  let mut end = frac.length()
  while end > 1 && frac.get_char(end - 1) == Some('0') {
    end -= 1
  }
  let mut out = ""
  for i in 0..<end {
    match frac.get_char(i) {
      Some(c) => out = out + c.to_string()
      None => ()
    }
  }
  "\{sec}.\{out}"
}

// ---------------------------------------------------------------------------
// 反向转换器（2026-11-29，语义对齐计划 §22/§23/§27）
// - 带原始平台元信息（OriginRecord.format="artplayer.json"）→ 直接还原，无内嵌
// - 无来源 → 语义转换：Embed 内嵌标准 DanmakuRecord；Lossy 有损带标记
// - 内嵌载体：每条 danmuku 条目的非官方扩展字段 `dan_any`（官方 scheme 由
//   option-validator 校验，**未声明的键被忽略**——`option-validator` 的
//   `f()` 只遍历 scheme 声明的键，多余键不报错；因此该字段对官方插件透明）。
// - §23：v1/v2 升级产物（danuni tip）+ 运行时检出有损 → 强制显式有损标记
// ---------------------------------------------------------------------------

///|
/// 反向转换器内嵌模式
#derive(Eq, Show)
pub(all) enum ArtplayerEmbedMode {
  Embed
  Lossy
}

///|
/// 内嵌记录的 per-item JSON 载体字段名（命名空间统一 dan_any）
pub const ARTPLAYER_DAN_ANY_FIELD : String = @dan_any.DAN_ANY_KEY

///|
/// 有损标记哨兵值
pub const ARTPLAYER_LOSSY_FLAG : String = @dan_any.LOSSY

///|
/// v1/v2 升级标记扩展（OriginRecord.extensions；data=v2 DanUniConvertTip JSON）
pub const ARTPLAYER_UPGRADE_TIP_TYPE : String = @dan_any.UPGRADE_TIP_TYPE

///|
/// 内嵌解析结果（转发 core dan_any 同名类型）
pub type DanAnyDecodeResult = @dan_any.DanAnyDecodeResult

///|
/// 解析内嵌串（hex(DanmakuRecord) 或 "lossy"）；Restored 已复核 content_digest。
pub fn decode_dan_any(input : String) -> DanAnyDecodeResult raise {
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
/// 当前实现的 transformer → 客户端信息（data=playerID/媒体编号）
pub fn client_info(
  transformer : String,
  transformer_version : String,
  data : String,
) -> ClientInfo {
  @dan_any.ClientInfo::for_transformer(transformer, transformer_version, data)
}