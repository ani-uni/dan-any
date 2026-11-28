// DPlayer 弹幕 JSON 语义映射辅助（自含，适配器子包不依赖其它适配器子包，计划 §8）。
//
// 依据（不只依赖 v2，另核对官方仓库源码，2026-11-29）：
// - DIYgod/DPlayer `src/js/api.js` 的 `read`：服务端 v3 API 响应
//   `{"code":0,"data":[[time,type,color,author,text], ...]}` → 映射为
//   `{time:item[0], type:item[1], color:item[2], author:item[3], text:item[4]}`
//   （**time 单位为秒**，直接与 `this.options.time()`（media.currentTime，秒）比较）。
// - DIYgod/DPlayer `src/js/utils.js`：
//   `number2Type`: 0→right（滚动右→左）、1→top、2→bottom，**其它值 → right**（折叠）。
//   `number2Color`: `'#' + ('00000' + number.toString(16)).slice(-6)`（恒 6 位）。
//   `color2Number`: 三位简写展开 + `& 0xffffff`。
// - DIYgod/DPlayer `src/js/danmaku.js` `draw()`：`if (!dan[i].color) dan[i].color = 16777215`
//   （falsy 0 → 白色 0xFFFFFF，即 0 不是合法"透明"值而是缺省值）。
// - DIYgod/DPlayer CSS：`.dplayer-danmaku{font-size:22px}`，窄屏 `.dplayer-arrow` 下 18px。
//   格式无字号字段（DPlayer 全站统一字号）→ 不伪造 size_px。
//
// 字段去向总表（探测义务：v2 源码 git show main:src/adapters/dplayer.ts +
// 上述官方源码逐行核对）：
//
// | 源字段                            | v2 语义                                | v3 去向 |
// |-----------------------------------|----------------------------------------|---------|
// | 根对象 code                       | 非 0 视为失败（api.js read 判 code!==0）| 仅 detect/结构化错误用；code≠0 → MalformedInput（对齐官方 read） |
// | 根对象 danuni（v2 导出 tip）      | fromConverted 元数据                   | dan_any.upgrade.tip 扩展（§23）+ note |
// | 根对象 dan_any（v3 产物信息）     | —                                      | 仅 note 注记（键名与升级标记分开，§27） |
// | data[i][0] time（秒，浮点）       | progress = time * 1000                 | position_ms（十进制精确解析、最近毫秒半值远离零，计划 §5.2） |
// | data[i][1] type 0                 | transMode(dplayer)→Normal              | PLACEMENT_SCROLL_RTL；原始值进 dplayer.extra |
// | data[i][1] type 1                 | Top                                    | PLACEMENT_TOP |
// | data[i][1] type 2                 | Bottom                                 | PLACEMENT_BOTTOM |
// | data[i][1] type 其它              | （v2 折叠为 Normal）                    | PLACEMENT_SCROLL_RTL + FieldLoss（官方 number2Type 同样折叠，但原始值仍可区分） |
// | data[i][2] color（0xRRGGBB 十进制）| color                                 | appearance.font.color_argb；0/缺失 → 0xFFFFFF（官方 draw 缺省） |
// | data[i][3] author                 | midHash → senderID=…@domain            | Author.id{domain="dplayer"}（空→anonymous） |
// | data[i][4] text                   | content                                | content.body Text；空文本跳过（validate_record 拒绝 EMPTY_TEXT） |
// | data[i][5+]（多余段）             | v2 不读                                | 不作语义解释，原始字节保留 + note |
// | （无字号字段）                    | defaultUniDM.fontsize=25               | 不发 size_px（DPlayer 官方字体由播放器 CSS 决定，25 无依据） |
// | （无发送时间字段）                | ctime=导入时刻（伪造）                 | send_time 缺省不伪造（批级 note，计划 §5.2） |
// | （无 weight 字段）                | defaultUniDM.weight=0                  | 不发 WeightSignal（不伪造） |
// | playerID（v2 适配器入参，可空）   | SOID=playerID@domain / fromNull        | MediaIdentifier{platform="dplayer", media_id}（文件不携带媒体编号） |
// | domain（v2 适配器入参，默认 other）| 身份命名空间                            | 固定 "dplayer"（v3 命名空间按平台，不按调用方任意域） |

///|
/// 来源平台命名空间（v2 适配器入参 domain 的 v3 形态：按平台固定）
pub const DPLAYER_PLATFORM : String = "dplayer"

///|
/// v2 默认字号（defaultUniDM.fontsize）——**v3 不写入**（DPlayer 格式无字号字段，
/// 官方 CSS 为 22px/窄屏 18px；v3 不伪造平台未提供的属性）。常量保留仅为文档对照。
pub const DPLAYER_V2_DEF_FONTSIZE : UInt32 = 25U

///|
/// 官方 draw() 的缺省颜色（falsy color → 0xFFFFFF）
pub const DPLAYER_DEF_COLOR : UInt32 = 16777215U // 0xffffff

///|
/// 扩展 payload 类型：v2 适配器入参对齐（{"type":T,"domain":"..","player_id":".."}）
pub const DPLAYER_EXT_EXTRA : String = "dplayer.extra"

///|
/// DPlayer 弹幕类型（wire 数值）→ v3 Placement。
/// 官方 number2Type：0 滚动右→左、1 顶部、2 底部，其它折叠为滚动（调用方需记 FieldLoss）。
pub fn type_to_placement(t : Int) -> @v3.Placement {
  match t {
    0 => @v3.PLACEMENT_SCROLL_RTL
    1 => @v3.PLACEMENT_TOP
    2 => @v3.PLACEMENT_BOTTOM
    _ => @v3.PLACEMENT_SCROLL_RTL
  }
}

///|
/// 类型值是否为官方定义（0/1/2）
pub fn is_known_type(t : Int) -> Bool {
  t >= 0 && t <= 2
}

///|
/// v3 Placement → DPlayer type（导出方向，对齐 v2 DplayerTransformer：
/// Top→1、Bottom→2、其余→0；SCROLL_LTR/UNSPECIFIED 折叠为 0——格式无逆向表示）。
pub fn placement_to_type(p : @v3.Placement) -> Int {
  match p {
    @v3.PLACEMENT_TOP => 1
    @v3.PLACEMENT_BOTTOM => 2
    _ => 0
  }
}

///|
/// 数字字符串 → Int64 或十进制 Double 文本 → 毫秒（data[i][0] time 为 JSON 数字，
/// 由调用方给出它的原文 repr 以保持精度）。非法/负/溢出返回 None。
/// 与 bili-common/sem、ddplay/common 的十进制解析同算法（本包自含实现）。
pub fn parse_decimal_seconds_ms(s : String) -> UInt32? {
  let text = s.trim().to_string()
  let len = text.length()
  if len == 0 {
    return None
  }
  let mut int_part : Int64 = 0L
  let frac : Array[Int] = [] // 小数位数字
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
      Some('e') | Some('E') => return None // 科学计数法：DPlayer 输出不用，拒绝而非猜测
      _ => return None
    }
    i += 1
  }
  // 取三位小数；第四位起四舍五入（半值远离零）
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
/// 数字字符串 → Int64（type/color 等整数段）。非法返回 None。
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
/// Int64 → UInt32（非负且不越界才有效，供颜色）
pub fn to_uint32(v : Int64) -> UInt32? {
  if v >= 0L && v <= 4294967295L {
    Some(v.to_uint())
  } else {
    None
  }
}

///|
/// 毫秒 → 秒的十进制原文（导出用，v2 `progress / 1000` 的最短形态：
/// 65000→"65"、65500→"65.5"、65012→"65.012"）；负毫秒不可能（UInt32）。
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
// - 带原始平台元信息（OriginRecord.format="dplayer.json"）→ 直接还原，无内嵌
// - 无来源 → 语义转换：Embed 内嵌标准 DanmakuRecord（无损可还原）；
//   Lossy 有损转换，产物带显式标记，重导入被 LossyReimportRejected 拒绝
// - 内嵌载体：data[i][5] —— 官方 `read` 只消费前 5 段，第 6 段起为"多余段"，
//   官方解析器不会读到（这是本格式天然存在的未知数据扩展位，与 ddplay 的
//   per-comment 字段、bili XML 属性同理）。该段为 JSON 字符串：hex(DanmakuRecord)
//   或 "lossy"。
// - §23：v1/v2 升级产物（danuni tip 检测）+ 运行时检出有损 → 强制显式有损标记
// ---------------------------------------------------------------------------

///|
/// 反向转换器内嵌模式
#derive(Eq, Show)
pub(all) enum DplayerEmbedMode {
  Embed
  Lossy
}

///|
/// 内嵌记录的段位（data[i][5]，0-based；官方只读 [0..4]）
pub const DPLAYER_DAN_ANY_INDEX : Int = 5

///|
/// 内嵌 carrier 的标记串（有损）
pub const DPLAYER_LOSSY_FLAG : String = @dan_any.LOSSY

///|
/// v1/v2 升级标记扩展（OriginRecord.extensions；data=v2 DanUniConvertTip JSON）
pub const DPLAYER_UPGRADE_TIP_TYPE : String = @dan_any.UPGRADE_TIP_TYPE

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