// VOD JSON 弹幕语义映射辅助（dmku / yzmplayer 原生格式，自含，计划 §48）。
//
// 一手依据（2026-12-01，详见仓库外 vod-research/）：
// - 真正上游消费方：海洋CMS/XYPlayer 的 `dmku` + `yzmplayer.js`（HuaQiPro/seacms、
//   xymov/xyplayer、cairs00/yzmplayer 等多仓库同构）。`dmku/init.php` 构造响应并
//   `array_unshift` 两条系统提示，`danum` 只数真实条数；`yzmplayer.js` 的
//   `apiBackend.read` 只认 code=23，`Danmaku.draw` 只渲染 right/top/bottom 三值，
//   颜色直接赋给 CSS `style.color`，字号直接赋给 `style.fontSize`（默认 27.5px）。
// - v2 `ani-uni/dan-any` `src/adapters/vod.ts` 与 danmu_api `format=vod.json`：
//   code=0、`#RRGGBB`（不自补零）、整数 px、未知 mode 回退滚动、`~~(time*1000)`
//   截断、严格 Zod 检测（会把真实 dmku 的 rgb()/小数 px 数据拒之门外）。
// - 口径定案（用户 2026-12-01）：**以 dmku 原生为准，但 code 放宽**；
//   宽松输入（接受 code 0/23/缺失、#hex/rgb()/裸 hex、整数/小数 px、9 段行），
//   严格输出（code=23、6 位大写 #RRGGBB、整数 px——双方都能解析的交集）。
//
// 字段去向总表：
//
// | 源字段 | v3 标准侧 | 扩展 |
// |---|---|---|
// | 行[0] 秒 | time.position_ms（十进制精确，最近毫秒半值远离零） | vod.raw |
// | 行[1] right/top/bottom | placement（未知回退滚动 + FieldLoss） | vod.raw |
// | 行[2] 颜色 | appearance.font.color_argb（RGB888 补 0xFF alpha） | vod.raw |
// | 行[3] cid（dmku 称弹幕 id，非发送者） | source_danmaku（domain=vod） | vod.raw |
// | 行[4] 文本 | content.body.Text | vod.raw |
// | 行[5] ip / 行[6] 日期 | —（不冒充 send_time：日期是展示用 m-d H:i） | vod.raw |
// | 行[7] 字号 px | appearance.font.size_px（四舍五入整数） | vod.raw |
// | 行[8] user（dmku 第 9 段） | — | vod.raw |
// | 根 code/name/danum | — | vod.doc（+ note） |
// | 开头系统提示（danum 之前） | — | vod.skipped（导出恢复） |
// | 无 send_time/weight/opacity/bold | — | 不伪造 |
//
// 私有扩展：内嵌载体写第 10 段（行[9]，dmku 前端只读 [0..7]、v2 rest(any) 接受）。

///|
/// 来源平台命名空间（v2 domain 参数默认 other，v3 固定按平台）
pub const VOD_PLATFORM : String = "vod"

///|
/// dmku 成功 code（yzmplayer apiBackend.read 判 23 为成功）
pub const VOD_SUCCESS_CODE : Int32 = 23

///|
/// 扩展载荷：整行原文
pub const VOD_EXT_RAW : String = "vod.raw"

///|
/// 扩展载荷：文档级 code/name/danum
pub const VOD_EXT_DOC : String = "vod.doc"

///|
/// 扩展载荷：danum 之前的系统提示行
pub const VOD_EXT_SKIPPED : String = "vod.skipped"

///|
/// v1/v2 升级标记扩展（挂 OriginRecord.extensions）
pub const VOD_UPGRADE_TIP_TYPE : String = @dan_any.UPGRADE_TIP_TYPE

///|
/// 内嵌载体的段位（行[9]，0-based；dmku 只读 [0..7]）
pub const VOD_DAN_ANY_INDEX : Int32 = 9

///|
/// 有损标记哨兵
pub const VOD_LOSSY_FLAG : String = @dan_any.LOSSY

///|
/// 内嵌解码结果（转发 core 唯一归属处）
pub type DanAnyDecodeResult = @dan_any.DanAnyDecodeResult

///|
/// 解析内嵌串（hex(DanmakuRecord) 或 "lossy"）
pub fn decode_dan_any(input : String) -> DanAnyDecodeResult raise {
  @dan_any.decode_embedded(input)
}

///|
/// 序列化标准弹幕记录为内嵌串
pub fn encode_dan_any(r : @v3.DanmakuRecord) -> String raise {
  @dan_any.encode_embedded(r)
}

///|
/// v1/v2 升级产物 + 运行时检出有损 → 强制显式有损标记
pub fn is_upgrade_lossy(o : @v3.OriginRecord) -> Bool {
  @dan_any.is_upgrade_lossy(o)
}

///|
/// 产物客户端信息
pub type ClientInfo = @dan_any.ClientInfo

///|
/// 当前 transformer → 客户端信息
pub fn client_info(
  transformer : String,
  transformer_version : String,
  data : String,
) -> ClientInfo {
  @dan_any.ClientInfo::for_transformer(transformer, transformer_version, data)
}

///|
/// dmku mode → v3 Placement（未知回退滚动，调用方记 FieldLoss）
pub fn mode_to_placement(mode : String) -> @v3.Placement {
  match mode {
    "right" => @v3.PLACEMENT_SCROLL_RTL
    "top" => @v3.PLACEMENT_TOP
    "bottom" => @v3.PLACEMENT_BOTTOM
    _ => @v3.PLACEMENT_SCROLL_RTL
  }
}

///|
/// 已知 dmku mode（右/顶/底）
pub fn is_known_mode(mode : String) -> Bool {
  mode == "right" || mode == "top" || mode == "bottom"
}

///|
/// v3 Placement → dmku mode（严格输出：SCROLL_LTR/UNSPECIFIED 折叠为 right）
pub fn placement_to_mode(p : @v3.Placement) -> String {
  match p {
    @v3.PLACEMENT_TOP => "top"
    @v3.PLACEMENT_BOTTOM => "bottom"
    _ => "right"
  }
}

///|
/// 宽松颜色解析：#RRGGBB / #RGB / rgb(r,g,b) / 裸 hex → 不透明 ARGB。
/// RGB888 一律补 0xFF000000（否则 alpha=0 全透明，计划 §46.3 共性坑）。
pub fn parse_color(raw : String) -> UInt32? {
  let s = raw.trim().to_owned()
  if s == "" {
    return None
  }
  let hex = if s.has_prefix("#") {
    s.substring(start=1).to_string()
  } else if s.has_prefix("rgb(") && s.has_suffix(")") {
    let inner = s.substring(start=4, end=s.length() - 1).to_string()
    let parts : Array[StringView] = inner.split(",").collect()
    if parts.length() != 3 {
      return None
    }
    let mut out = ""
    for part in parts {
      let comp = part.trim().to_owned()
      // 审查 Minor：core parse_int64_str 无预乘上限，超长十进制会回绕成小值；
      // rgb 分量合法范围 0..255，先按位数与首字符拦截，不依赖共享 helper。
      if comp.length() == 0 || comp.length() > 3 {
        return None
      }
      let v = @json_ext.parse_int64_str(comp)
      match v {
        Some(n) if n >= 0L && n <= 255L => out = out + hex_byte(n.to_int())
        _ => return None
      }
    }
    out
  } else {
    s
  }
  let h = hex.trim().to_string()
  if h.length() == 3 {
    let mut expanded = ""
    for ch in h {
      expanded = expanded + ch.to_string() + ch.to_string()
    }
    parse_hex6(expanded)
  } else if h.length() == 6 {
    parse_hex6(h)
  } else {
    None
  }
}

///|
fn hex_byte(v : Int32) -> String {
  let digits = "0123456789ABCDEF"
  let a = v / 16
  let b = v % 16
  match (digits.get_char(a), digits.get_char(b)) {
    (Some(c1), Some(c2)) => c1.to_string() + c2.to_string()
    _ => "00"
  }
}

///|
fn parse_hex6(h : String) -> UInt32? {
  let mut v : UInt32 = 0U
  for ch in h {
    let code = ch.to_int()
    let d : UInt32 = if code >= 0x30 && code <= 0x39 {
      (code - 0x30).reinterpret_as_uint()
    } else if code >= 0x41 && code <= 0x46 {
      (code - 0x41 + 10).reinterpret_as_uint()
    } else if code >= 0x61 && code <= 0x66 {
      (code - 0x61 + 10).reinterpret_as_uint()
    } else {
      return None
    }
    v = v * 16U + d
  }
  Some(0xFF000000U + v)
}

///|
/// 严格输出：6 位大写 #RRGGBB（双方都能解析）。
/// 输入是 ARGB；取低 24 位，补零到 6 位。
pub fn format_color(argb : UInt32) -> String {
  let rgb = (argb & 0x00FFFFFFU).reinterpret_as_int()
  "#" + hex_byte(rgb >> 16) + hex_byte((rgb >> 8) & 0xFF) + hex_byte(rgb & 0xFF)
}

///|
/// 十进制秒 → position_ms（最近毫秒半值远离零；先按上限比较再乘，避免回绕）。
/// 拒绝科学计数法与负数（dmku/v2 线上均无此形态，不猜测）。
pub fn parse_seconds_ms(raw : String) -> UInt32? {
  let text = raw.trim()
  if text == "" {
    return None
  }
  let mut int_part : Int64 = 0L
  let frac : Array[Int32] = []
  let mut dot_seen = false
  let mut i = 0
  while i < text.length() {
    match text.get_char(i) {
      Some(c) if c >= '0' && c <= '9' => {
        let d = c.to_int() - 48
        if dot_seen {
          frac.push(d)
        } else {
          if int_part > 4294967L {
            return None
          }
          int_part = int_part * 10L + d.to_int64()
        }
      }
      Some('.') => if dot_seen { return None } else { dot_seen = true }
      _ => return None
    }
    i += 1
  }
  if int_part > 4294967L {
    return None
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
  if base > 4294967295L {
    None
  } else {
    Some(base.to_uint())
  }
}

///|
/// 宽松字号：\d+(\.\d+)?px → 四舍五入整数 px（小数丢失由调用方记 FieldLoss）。
pub fn parse_font_size(raw : String) -> UInt32? {
  let t = raw.trim().to_owned()
  if !t.has_suffix("px") || t.length() <= 2 {
    return None
  }
  // 直接按十进制整数部分 + 首位小数四舍五入，不经 ms 中转（避免双重舍入：
  // 24.4995px 经 ms 会先舍入成 24500ms 再变 25px，正确应为 24px）。
  let num = t[:t.length() - 2].to_owned()
  let dot = num.find(".")
  let (int_part, first_frac) : (String, Int32) = match dot {
    Some(i) => {
      let frac = num.substring(start=i + 1)
      (
        num.substring(start=0, end=i),
        match frac.get_char(0) {
          Some(c) if c >= '0' && c <= '9' => c.to_int() - 48
          _ => 0
        },
      )
    }
    None => (num, 0)
  }
  let whole = @json_ext.parse_int64_str(int_part)
  match whole {
    Some(n) if n >= 0L && n <= 4294967295L => {
      let q = n.to_uint()
      Some(if first_frac >= 5 { q + 1U } else { q })
    }
    _ => None
  }
}

///|
/// 毫秒 → 秒的最短十进制串（严格输出，整数不带小数点）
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

///|
/// 从扩展载荷读整行原文（导出/测试用）
pub fn raw_of(exts : Array[@v3.ExtensionPayload]) -> String {
  for e in exts {
    if e.payload_type == VOD_EXT_RAW {
      let decoded : Result[String, Error] = Ok(
        @utf8.decode(e.data.clamped_view()),
      ) catch {
        _ => Err(Failure("bad utf8 in vod.raw"))
      }
      match decoded {
        Ok(s) => return s
        Err(_) => return ""
      }
    }
  }
  ""
}

///|
/// 从扩展载荷读系统提示数组（测试/导出用），返回原始 JSON 行字符串数组
pub fn skipped_of(exts : Array[@v3.ExtensionPayload]) -> Array[String] {
  let out : Array[String] = []
  for e in exts {
    if e.payload_type == VOD_EXT_SKIPPED {
      let text : String = @utf8.decode(e.data.clamped_view()) catch {
        _ => return out
      }
      let parsed : Result[@jsonlib.Json, Error] = Ok(@jsonlib.parse(text)) catch {
        _ => Err(Failure("bad vod.skipped"))
      }
      match parsed {
        Ok(@jsonlib.Json::Array(arr)) =>
          for item in arr {
            match item {
              @jsonlib.Json::String(s) => out.push(s)
              _ => ()
            }
          }
        _ => ()
      }
    }
  }
  out
}

///|
/// 反向转换器内嵌模式
#derive(Eq, Show)
pub(all) enum VodEmbedMode {
  Embed
  Lossy
}
