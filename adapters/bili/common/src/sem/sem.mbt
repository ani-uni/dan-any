// bili 平台语义映射辅助（bili-xml / bili-pb 适配器共享）。
//
// 字段去向总表（探测义务：v2 源码 src/adapters/bili/{xml,grpc,command-grpc,up}.ts +
// 2026-11-28 线上抓包与播放器源码挖掘，详见仓库外 dan-any-bili-dm-research.md）：
//
// | 源字段                     | v3 去向 |
// |---------------------------|---------|
// | progress(ms；XML p0 秒)    | DanmakuTime.position_ms（XML 十进制精确舍入最近毫秒） |
// | mode 1/2/3                | PLACEMENT_SCROLL_RTL（1/2/3 折叠，原始值进 bili.origin_mode） |
// | mode 4/5/6                | BOTTOM / TOP / SCROLL_LTR |
// | mode 7/8/9(高级/代码/BAS)  | content Native + TAG_ADVANCED + bili.origin_mode |
// | pool 0/1/2/3              | 无 tag / TAG_SUBTITLE / TAG_ADVANCED / TAG_INTERACTIVE；非标值回退无 tag + 报告 |
// | attr 位图(PB/up)           | 标准投影见 attr 包；原始值进 bili.attr |
// | fontsize / color          | appearance.font.size_px / color_argb |
// | ctime（PB/up 秒、command 东八区字符串、XML p4 秒） | send_time Timestamp（秒级源 nanos=0） |
// | midHash / mid(明文)        | Author.id{domain="bili"} |
// | dmid/id/idStr             | DanmakuRecord.id + origin_id_v1 材料 |
// | weight(PB/XML p8)          | WeightSignal(algorithm_id="dan_any.bili.convert") |
// | like_count(PB15/up)        | seg/up 扩展载荷（v2 无换算公式，不发明）；web 端实际走 thumbup API |
// | command 全量数据           | content Native + TAG_ADVANCED + bili.command 扩展（关系归 Processing） |
// | up JSON 整行               | bili.up 扩展（原样保留） |
// | seg/view Reply 级元数据     | bili.seg.meta / bili.view.meta 扩展 + 原始字节附件兜底 |
// | 非标 pool/mode、缺失 weight | notes + 记录级 semantic PARTIAL（如有损失） |

///|
/// 来源平台命名空间
pub const BILI_PLATFORM : String = "bili"

///|
/// 反向转换器还原载体标记（2026-11-30）：PB restored 导入路径写入；
/// 导出时据此排除「原生回放」并强制重新内嵌 dan_any_ext，
/// 避免“跨格式导入一次后第二次导出静默丢载体”。
pub const BILI_EXT_RESTORED : String = "bili.restored_carrier"

///|
/// v2 对齐权重算法 id
pub const BILI_WEIGHT_ALGO : String = "dan_any.bili.convert"

///|
/// bili 原始权重/互动信号（weight / like_count / attr.high_like）
pub const BILI_EXT_SIGNALS : String = "bili.signals"

///|
/// 线上 bili 颜色是 24 位 RGB（无 alpha）；v3 color_argb 是 0xAARRGGBB，
/// 导入必须补 0xFF，否则渲染端会把所有弹幕当全透明。
pub const BILI_OPAQUE_ALPHA : UInt32 = 4278190080U

///|
/// 24 位 RGB → 不透明 ARGB（bili 全系导入统一走这里）
pub fn rgb_to_argb(rgb : UInt32) -> UInt32 {
  BILI_OPAQUE_ALPHA | (rgb & 16777215U)
}

///|
/// ARGB → 24 位 RGB（导出回 bili 载体时丢弃 alpha）
pub fn argb_to_rgb(argb : UInt32) -> UInt32 {
  argb & 16777215U
}

///|
/// bili mode（wire 数值）→ v3 Placement。
/// 1/2/3 折叠为 SCROLL_RTL（方向同向）；7/8/9 不进 Placement（走 Native）。
pub fn mode_to_placement(mode : Int) -> @v3.Placement {
  match mode {
    1 | 2 | 3 => @v3.PLACEMENT_SCROLL_RTL
    4 => @v3.PLACEMENT_BOTTOM
    5 => @v3.PLACEMENT_TOP
    6 => @v3.PLACEMENT_SCROLL_LTR
    _ => @v3.PLACEMENT_UNSPECIFIED // 7/8/9 及未知
  }
}

///|
/// v3 Placement → bili mode（导出方向；UNSPECIFIED 折叠为 1）
pub fn placement_to_mode(p : @v3.Placement) -> Int {
  match p {
    @v3.PLACEMENT_SCROLL_RTL => 1
    @v3.PLACEMENT_BOTTOM => 4
    @v3.PLACEMENT_TOP => 5
    @v3.PLACEMENT_SCROLL_LTR => 6
    @v3.PLACEMENT_UNSPECIFIED => 1
    @v3.Placement::Unknown(_) => 1
  }
}

///|
/// bili pool（wire 数值）→ tags。0=普通池无 tag；非标值（如历史 7）回退无 tag。
pub fn pool_to_tags(pool : Int) -> Array[@v3.Tag] {
  let tags = []
  match pool {
    1 => tags.push(@v3.Tag::TAG_SUBTITLE)
    2 => tags.push(@v3.Tag::TAG_ADVANCED)
    3 => tags.push(@v3.Tag::TAG_INTERACTIVE)
    _ => ()
  }
  tags
}

///|
/// tags → bili pool（导出方向；多 tag 时后写覆盖，遍历序确定性）。
/// 返回 0 表示普通池或无池语义。
pub fn tags_to_pool(tags : Array[@v3.Tag]) -> Int {
  let mut pool = 0
  for t in tags {
    match t {
      @v3.Tag::TAG_SUBTITLE => pool = 1
      @v3.Tag::TAG_ADVANCED => pool = 2
      @v3.Tag::TAG_INTERACTIVE => pool = 3
      _ => ()
    }
  }
  pool
}

///|
/// 十进制精确解析秒（XML p[0]，如 "9.02100"）→ 毫秒（最近毫秒、半值远离零）。
/// 不走浮点累计（计划 §5.2）；负值/非法/超出 UInt32 返回 None。
pub fn parse_decimal_seconds_ms(s : String) -> UInt32? {
  let text = s.trim().to_owned()
  let len = text.length()
  if len == 0 {
    return None
  }
  let mut int_part : Int64 = 0L
  let frac : Array[Int] = [] // 小数位数字（push 不需要 mut 绑定）
  let mut dot_seen = false
  let mut i = 0
  while i < len {
    match text.get_char(i) {
      Some(c) if c >= '0' && c <= '9' => {
        let d = c.to_int() - 48
        if dot_seen {
          frac.push(d)
        } else {
          // 先按 uint32 上限比较再乘（避免 Int64 回绕把超大秒数变成合法值）
          if int_part > 4294967L || (int_part == 4294967L && d > 295) {
            return None
          }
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
  // 取三位小数；第四位起判定四舍五入（半值远离零）
  let mut base = int_part * 1000L
  let weights : Array[Int64] = [100L, 10L, 1L]
  for idx in 0..<3 {
    let d = if idx < frac.length() { frac[idx] } else { 0 }
    base += d.to_int64() * weights[idx]
  }
  let mut round_up = false
  if frac.length() > 3 {
    // 0.4xxx 永远 < 0.5 不进位；frac[3] >= 5（含恰好半值 0.5）按半值远离零进位
    round_up = frac[3] >= 5
  }
  if round_up {
    base += 1L
  }
  if base < 0L || base > 4294967295L {
    return None
  }
  Some(base.to_uint())
}

///|
/// hex 颜色字符串（创作中心 "ffffff"，可带 # 前缀）→ RGB888 uint32。非法返回 None。
pub fn parse_hex_color(s : String) -> UInt32? {
  let text = s.trim().to_owned()
  let start = if text.length() > 0 && text.get_char(0) == Some('#') {
    1
  } else {
    0
  }
  let len = text.length() - start
  if len <= 0 || len > 8 {
    return None
  }
  let mut v : UInt32 = 0U
  let mut i = start
  while i < text.length() {
    match text.get_char(i) {
      Some(c) => {
        let code = c.to_int()
        let d : Int = if code >= 48 && code <= 57 {
          code - 48
        } else if code >= 97 && code <= 102 {
          code - 87
        } else if code >= 65 && code <= 70 {
          code - 55
        } else {
          return None
        }
        v = v * 16U + d.reinterpret_as_uint()
      }
      None => return None
    }
    i += 1
  }
  Some(v)
}

///|
/// 儒略日数算法（Howard Hinnant days_from_civil）：1970-01-01 起天数
pub fn days_from_civil(y : Int, m : Int, d : Int) -> Int {
  let y2 = if m <= 2 { y - 1 } else { y }
  let era = (if y2 >= 0 { y2 } else { y2 - 399 }) / 400
  let yoe = y2 - era * 400 // [0, 399]
  let mp = (m + 9) % 12 // [0, 11]
  let doy = (153 * mp + 2) / 5 + d - 1 // [0, 365]
  let doe = yoe * 365 + yoe / 4 - yoe / 100 + doy // [0, 146096]
  era * 146097 + doe - 719468
}

///|
/// 解析 command 弹幕 ctime（"YYYY-MM-DD HH:mm:ss"，B 站东八区墙钟）→ UTC Timestamp。
/// 精度秒（nanos=0）；格式不符返回 None（调用方记损失，不伪造）。
pub fn parse_creator_ctime(s : String) -> @protobuf.Timestamp? {
  let t = s.trim().to_owned()
  if t.length() != 19 {
    return None
  }
  let num_at = fn(start : Int, n : Int) -> Int? {
    let v = Ref(0)
    for i in 0..<n {
      match t.get_char(start + i) {
        Some(c) if c >= '0' && c <= '9' => v.val = v.val * 10 + (c.to_int() - 48)
        _ => return None
      }
    }
    Some(v.val)
  }
  guard! num_at(0, 4) is Some(year)
  guard! t.get_char(4) == Some('-')
  guard! num_at(5, 2) is Some(month)
  guard! t.get_char(7) == Some('-')
  guard! num_at(8, 2) is Some(day)
  guard! t.get_char(10) == Some(' ')
  guard! num_at(11, 2) is Some(hour)
  guard! t.get_char(13) == Some(':')
  guard! num_at(14, 2) is Some(minute)
  guard! t.get_char(16) == Some(':')
  guard! num_at(17, 2) is Some(second)
  // 严格范围校验（原实现只检查数字形状，会把 "2026-13-45 99:99:99" 当成有效时间，
  // 违反 §5.2「未知时间不得伪造」；此处用 @time 的日历解析统一校验）。
  if month < 1 || month > 12 || day < 1 || day > 31 ||
    hour > 23 || minute > 59 || second > 59 {
    return None
  }
  let iso : String = [
    s[:10].to_owned(), "T", s[11:19].to_owned(),
  ].join("")
  let parsed : Result[@time.PlainDateTime, Error] = try {
    Ok(@string.FromStr::from_str(iso))
  } catch {
    _ => return None
  }
  match parsed {
    Ok(_) => ()
    Err(_) => return None
  }
  let wall = days_from_civil(year, month, day).to_int64() * 86400L +
    hour.to_int64() * 3600L +
    minute.to_int64() * 60L +
    second.to_int64()
  // 东八区 → UTC
  let utc = wall - 8L * 3600L
  Some({ seconds: utc, nanos: 0 })
}

///|
/// 秒级 unix 时间戳 → Timestamp（秒级源 nanos=0，计划 D1）
pub fn ts_from_seconds(s : Int64) -> @protobuf.Timestamp {
  { seconds: s, nanos: 0 }
}

///|
/// 十进制字符串 → Int64（容忍首尾空白与正负号；空串/含非数字 → None）。
/// 实现已收拢至 core `json_ext` 包（唯一归属处），此处保留薄转发以免调用点大改。
pub fn parse_int64_str(s : String) -> Int64? {
  @json_ext.parse_int64_str(s)
}

///|
/// 反向转换器内嵌模式（2026-11-28 定案）：
/// - Embed：语义转换时内嵌标准 dan-any DanmakuRecord（无损，可还原）
/// - Lossy：不携带标准信息，有损转换；产物带标记，重导入被拒绝
#derive(Eq, Debug)
pub(all) enum BiliEmbedMode {
  Embed
  Lossy
  Pure
}

///|
/// Bytes → 小写 hex（内嵌标准弹幕用）。
/// 实现已收拢至 core `dan_any` 包（唯一归属处），此处保留薄转发以免调用点大改。
pub fn hex_encode(b : Bytes) -> String {
  @dan_any.hex_encode(b)
}

///|
/// hex（大小写兼容）→ Bytes；长度奇数或含非 hex 字符返回 None
pub fn hex_decode(s : String) -> Bytes? {
  @dan_any.hex_decode(s)
}

///|
/// dan-any 内嵌解析结果（转发 core `dan_any` 的同名类型；三处适配器同构）
pub type DanAnyDecodeResult = @dan_any.DanAnyDecodeResult

///|
/// 解析 XML dan_any 属性 / PB dan_any_ext（hex(DanmakuRecord protobuf)）。
/// Restored 结果已复核 semantic_digest(data) == content_digest。
pub fn decode_dan_any(input : String) -> DanAnyDecodeResult {
  @dan_any.decode_embedded(input)
}

///|
/// bytes 版解码（PB dan_any_ext 直接携带 protobuf 字节）
pub fn decode_dan_any_bytes(bytes : Bytes) -> DanAnyDecodeResult {
  @dan_any.decode_embedded_bytes(bytes)
}

///|
/// 序列化标准弹幕记录为内嵌串（hex(DanmakuRecord protobuf)）
pub fn encode_dan_any(r : @v3.DanmakuRecord) -> String raise {
  @dan_any.encode_embedded(r)
}

///|
/// dan-any v1/v2 升级标记扩展（OriginRecord.extensions；data=v2 DanUniConvertTip JSON）
pub const DAN_ANY_UPGRADE_TIP_TYPE : String = @dan_any.UPGRADE_TIP_TYPE

///|
/// v1/v2 升级产物 + 运行时检出有损（语义 PARTIAL/UNKNOWN）：
/// 反向导出时该记录必须携带显式有损标记（dan_any="lossy" / dan_any_lossy=true），
/// 不得作为原生 bili 行直转输出（2026-11-28 用户定案，标记经 v2 danuni tip 检测）。
pub fn is_upgrade_lossy(o : @v3.OriginRecord) -> Bool {
  @dan_any.is_upgrade_lossy(o)
}

///|
/// 产物客户端信息（转发 core `dan_any.ClientInfo`；XML/PB 两种载体共用）
pub type ClientInfo = @dan_any.ClientInfo

///|
/// 当前实现的 transformer → 客户端信息
pub fn client_info(
  transformer : String,
  transformer_version : String,
  data : String,
) -> ClientInfo {
  @dan_any.ClientInfo::for_transformer(transformer, transformer_version, data)
}

///|
/// 客户端信息 → JSON（PB `dan_any_client` 载体）
pub fn client_json(
  transformer : String,
  transformer_version : String,
  data : String,
) -> String {
  @dan_any.client_json(transformer, transformer_version, data)
}
