// DanDanPlay（弹弹play）注释弹幕 JSON 语义映射辅助。
// 本包自含（适配器子包不依赖其它适配器子包，计划 §8）；与 bili-common/sem 同算法的
// 辅助函数（十进制秒→ms、数字串解析）在此独立实现并注明出处。
//
// 字段去向总表（探测义务：v2 源码 git show main:src/adapters/ddplay.ts +
// 官方 OpenAPI 规范 api.dandanplay.net/swagger/v2/swagger.json + 15+ GitHub 调用软件
// 交叉验证，2026-11-28 调研报告见仓库外 ddplay-research/ddplay-api-research.md）：
//
// | 源字段                               | v2 语义                            | v3 去向 |
// |--------------------------------------|------------------------------------|---------|
// | 根对象 count                         | 透传不校验                         | 不进标准语义；与 comments 数不符时记 note（withRelated 去重后本可不一致）；原始字节附件兜底 |
// | 根对象 danuni（v2 导出附带 tip）     | fromConverted 元数据               | danany.upgrade.tip 扩展（§23 原则）+ note |
// | comments[i].cid (int64)              | extra.ddplay.cid                   | DanmakuRecord.id（平台稳定 ID）+ source_danmaku + ddplay.extra 扩展 |
// | comments[i].m (string?)              | content                            | content.body Text（mode 7/8/9 → Native + TAG_ADVANCED） |
// | p[0] 出现时间（秒，"0.00" 浮点）     | parseFloat*1000 → progress(ms)     | position_ms（十进制精确解析、最近毫秒半值远离零，计划 §5.2） |
// | p[1] 模式 1（普通滚动，右→左）       | transMode(ddplay→bili)→Normal      | PLACEMENT_SCROLL_RTL；原始值进 ddplay.origin_mode |
// | p[1] 模式 4（底部）/ 5（顶部）       | Bottom / Top（官方 GET 文档定论；POST schema 写反系笔误） | PLACEMENT_BOTTOM / PLACEMENT_TOP |
// | p[1] 模式 2/3                        | （v2 委托 bili：Normal）            | PLACEMENT_SCROLL_RTL |
// | p[1] 模式 6（逆向）                  | Reverse                            | PLACEMENT_SCROLL_LTR（官方 JSON 未定义 6，属 v2 的 bili 风格扩展解释） |
// | p[1] 模式 7/8/9（高级/代码/BAS）     | Ext                                | content Native + TAG_ADVANCED（官方 JSON 无高级弹幕表示，schema additionalProperties:false；此为 v2 对野生值的 bili 风格解释，原始内容与 mode 值完整保留） |
// | p[2] 颜色（十进制 0xRRGGBB，无 alpha）| parseInt → color                  | appearance.font.color_argb |
// | p[3] 用户 ID（字符串："通常为数字"，生态中亦有 [来源标签] 形态） | uid → senderID=uid@ddplay | Author.id{domain="ddplay"}（不假定纯数字）；原样进 ddplay.extra 扩展 |
// | p[4+]（非官方多余段）                | v2 不读                            | 不作语义解释（misaka 有"第 5 段当时间戳"野生兜底，不采纳为标准）；原始字节保留 |
// | （无 fontsize 字段）                 | defaultUniDM.fontsize=25           | appearance.font.size_px=25（v2 默认语义对齐） |
// | （无发送时间字段——JSON 4 段 p 无时间戳段） | ctime=导入时刻（伪造）       | send_time 缺省不伪造（批级 note，计划 §5.2） |
// | （无 weight 字段）                   | defaultUniDM.weight=0              | 不发 WeightSignal（格式无原始信号，不伪造） |
// | episodeId（v2 适配器入参，默认 "0"） | SOID=def_ddplay+{episodeId}@ddplay | MediaIdentifier{platform="ddplay", media_id} |
//
// 容器区分（调研报告 §3.4/§9）：弹弹play JSON comment p 为 4 段（本适配器）；
// 弹弹play 本地/远程 XML 用 B 站 8 段 p（由 adapters/bili-xml 承接）。"5 段带发送
// 时间戳"的说法是两者记忆混淆，官方 swagger/安卓/15+ 第三方实现均无此读法。

///|
/// 来源平台命名空间（v2 PlatformDanmakuOnlySource.DanDanPlay）
pub const DDPLAY_PLATFORM : String = "ddplay"

///|
/// v2 默认字号（defaultUniDM.fontsize，ddplay 格式无字号字段时的对齐值）
pub const DDPLAY_DEF_FONTSIZE : UInt32 = 25U

///|
/// v2 默认颜色（defaultUniDM.color，p[2] 缺失/非法时的回退值）
pub const DDPLAY_DEF_COLOR : UInt32 = 16777215U // 0xffffff

///|
/// 扩展 payload 类型：mode/p 原始值（{"mode":M}）
pub const DDPLAY_EXT_ORIGIN_MODE : String = "ddplay.origin_mode"

///|
/// 扩展 payload 类型：v2 ExtraDdPlay 对齐（{"cid":...,"uid":"..."}）
pub const DDPLAY_EXT_EXTRA : String = "ddplay.extra"

///|
/// ddplay 注释模式（wire 数值）→ v3 Placement。
/// 官方定义：1 普通滚动（右→左）、4 底部、5 顶部；2/3 按 v2 的 bili 委托折叠滚动；
/// 6 逆向（左→右，v2 bili 扩展解释）；7/8/9 高级（不进 Placement）；其余未知。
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
/// v3 Placement → ddplay mode（导出方向）。
/// v2 DdplayTransformer 对齐：Top→5、Bottom→4、其余（含 Reverse/Ext 无原始值时）→1。
pub fn placement_to_mode(p : @v3.Placement) -> Int {
  match p {
    @v3.PLACEMENT_TOP => 5
    @v3.PLACEMENT_BOTTOM => 4
    _ => 1
  }
}

///|
/// 模式是否为高级弹幕（7 高级 / 8 代码 / 9 BAS）
pub fn is_advanced_mode(mode : Int) -> Bool {
  mode >= 7 && mode <= 9
}

///|
/// 按逗号拆分 p 属性（保留空段；不 trim，保持原始分段）
pub fn split_p(p : String) -> Array[String] {
  let segs : Array[String] = []
  let mut cur = ""
  let len = p.length()
  let mut i = 0
  while i < len {
    match p.get_char(i) {
      Some(',') => {
        segs.push(cur)
        cur = ""
      }
      Some(c) => cur = cur + c.to_string()
      None => ()
    }
    i += 1
  }
  segs.push(cur)
  segs
}

///|
/// 数字字符串 → Int64（弹幕 cid / 发送时间戳 / 模式 / 颜色）。非法返回 None。
/// 与 bili-common/sem.parse_int64_str 同算法（本包自含实现）。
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
      Some(c) if c >= '0' && c <= '9' =>
        v = v * 10L + (c.to_int() - 48).to_int64()
      _ => return None
    }
    i += 1
  }
  Some(if neg { -v } else { v })
}

///|
/// 十进制精确解析秒（p[0]，如 "236.2440000000"）→ 毫秒（最近毫秒、半值远离零）。
/// 不走浮点累计（计划 §5.2）；负值/非法/超出 UInt32 返回 None。
/// 与 bili-common/sem.parse_decimal_seconds_ms 同算法（本包自含实现）。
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
/// 秒级 unix 时间戳 → Timestamp（秒级源 nanos=0，计划 D1）
pub fn ts_from_seconds(s : Int64) -> @protobuf.Timestamp {
  { seconds: s, nanos: 0 }
}

///|
/// Int64 数值 → UInt32（非负且不越界才有效，供颜色/字号等）
pub fn to_uint32(v : Int64) -> UInt32? {
  if v >= 0L && v <= 4294967295L {
    Some(v.to_uint())
  } else {
    None
  }
}

// ---------------------------------------------------------------------------
// 反向转换器（2026-11-28 用户定案，语义对齐计划 §22/§23 的 bili 实现）：
// - 带原始平台元信息（OriginRecord.format="ddplay.json"）→ 直接还原，无内嵌
// - 无来源 → 语义转换：Embed 模式内嵌标准 DanmakuRecord（无损可还原）；
//   Lossy 模式有损转换，产物带显式标记，重导入被 LossyReimportRejected 拒绝
// - 内嵌载体：每条 comment 的非官方扩展字段 "danany"（JSON 字符串，hex 编码的
//   DanmakuRecord protobuf）。官方 schema 为 additionalProperties:false，但生态
//   先例（uosc_danmaku 读 shift、MoviePilot 读 like/color_v2 等）证明主流客户端
//   宽容处理未知字段；与 bili XML danany 属性 / PB danany_ext(28/29) 同策略。
// - §23：v1/v2 升级产物（danuni tip 检测）+ 运行时检出有损 → 强制显式有损标记
//
// 以下 hex/编解码/摘要复核算法与 bili-common/sem 同源（本包自含实现，适配器
// 子包不依赖其它适配器子包——计划 §8）。
// ---------------------------------------------------------------------------

///|
/// 反向转换器内嵌模式
#derive(Eq, Show)
pub(all) enum DdplayEmbedMode {
  Embed
  Lossy
}

///|
/// dan-any 内嵌记录的 per-comment JSON 载体字段名（非官方扩展字段）
pub const DDPLAY_DANANY_FIELD : String = "danany"

///|
/// dan-any v1/v2 升级标记扩展（OriginRecord.extensions；data=v2 DanUniConvertTip JSON）
pub const DANANY_UPGRADE_TIP_TYPE : String = "danany.upgrade.tip"

///|
/// Bytes → 小写 hex（内嵌标准弹幕用）
pub fn hex_encode(b : Bytes) -> String {
  let mut out = ""
  let n = b.length()
  let digits : Array[Char] = [
    '0', '1', '2', '3', '4', '5', '6', '7', '8', '9', 'a', 'b', 'c', 'd', 'e', 'f',
  ]
  for i in 0..<n {
    let v = b[i].to_int()
    out = out + digits[v >> 4].to_string()
    out = out + digits[v & 0xF].to_string()
  }
  out
}

///|
/// hex（大小写兼容）→ Bytes；长度奇数或含非 hex 字符返回 None
pub fn hex_decode(s : String) -> Bytes? {
  let t = s.trim().to_string()
  let n = t.length()
  if n % 2 != 0 {
    return None
  }
  let arr : FixedArray[Byte] = FixedArray::make(n / 2, (0).to_byte())
  let mut i = 0
  while i < n {
    let hi = hex_val_of(t.get_char(i))
    let lo = hex_val_of(t.get_char(i + 1))
    match (hi, lo) {
      (Some(h), Some(l)) => arr[i / 2] = ((h << 4) | l).to_byte()
      _ => return None
    }
    i += 2
  }
  Some(Bytes::from_fixedarray(arr))
}

///|
fn hex_val_of(c : Char?) -> Int? {
  match c {
    Some(ch) => {
      let v = ch.to_int()
      if v >= 48 && v <= 57 {
        Some(v - 48)
      } else if v >= 97 && v <= 102 {
        Some(v - 87)
      } else if v >= 65 && v <= 70 {
        Some(v - 55)
      } else {
        None
      }
    }
    None => None
  }
}

///|
/// dan-any 内嵌解析结果（反向转换器共享）
pub(all) enum DananyDecodeResult {
  /// 无字段/空串：原生弹幕（无内嵌）
  Empty
  /// "lossy"：有损转换标记——重导入必须被拒绝（LossyReimportRejected）
  Lossy
  /// 校验通过的内嵌标准弹幕（content_digest 已复核）
  Restored(@v3.DanmakuRecord)
  /// hex/protobuf 解码或摘要校验失败（输入存在但损坏）
  Invalid(String)
}

///|
/// 解析 comment.danany 字段（hex(DanmakuRecord protobuf)）。
/// Restored 结果已复核 semantic_digest(data) == content_digest。
pub fn decode_danany_record(input : String) -> DananyDecodeResult raise {
  if input == "" {
    return Empty
  }
  if input == "lossy" {
    return Lossy
  }
  let bytes = match hex_decode(input) {
    Some(b) => b
    None => return Invalid("danany hex 解码失败")
  }
  decode_danany_bytes(bytes)
}

///|
/// bytes 版解码（内嵌载体直接携带 protobuf 字节时用）
pub fn decode_danany_bytes(bytes : Bytes) -> DananyDecodeResult raise {
  if bytes.length() == 0 {
    return Empty
  }
  let record : @v3.DanmakuRecord = try {
    @v3.DanmakuRecord::read(@libpb.BytesReader::from_bytes(bytes))
  } catch {
    _ => return Invalid("danany protobuf 解码失败")
  }
  let d = match record.data {
    Some(d) => d
    None => return Invalid("内嵌 DanmakuRecord 缺少 data")
  }
  let computed : @v3.Digest = try {
    @digest.semantic_digest(d)
  } catch {
    _ => return Invalid("内嵌数据 semantic_digest 计算失败")
  }
  match record.content_digest {
    Some(stored) =>
      if stored == computed {
        Restored(record)
      } else {
        Invalid("content_digest 校验失败（内嵌数据被篡改或损坏）")
      }
    None => Invalid("内嵌 DanmakuRecord 缺少 content_digest")
  }
}

///|
/// 序列化标准弹幕记录为内嵌串（hex(DanmakuRecord protobuf)）
pub fn encode_danany_record(r : @v3.DanmakuRecord) -> String raise {
  let buf : @buffer.Buffer = Buffer()
  r.write(buf)
  hex_encode(buf.to_bytes())
}

///|
/// v1/v2 升级产物 + 运行时检出有损（语义 PARTIAL/UNKNOWN）：
/// 反向导出时该记录必须携带显式有损标记（danany="lossy"），不得作为原生
/// ddplay 行直转输出（§23 定案；与 bili-common/sem.is_upgrade_lossy 同义）。
pub fn is_upgrade_lossy(o : @v3.OriginRecord) -> Bool {
  let sem_lossy = match o.fidelity {
    Some(f) =>
      f.semantic_fidelity == @v3.FIDELITY_PARTIAL ||
      f.semantic_fidelity == @v3.FIDELITY_UNKNOWN
    None => false
  }
  sem_lossy && o.extensions.iter().any(e => e.payload_type == DANANY_UPGRADE_TIP_TYPE)
}
