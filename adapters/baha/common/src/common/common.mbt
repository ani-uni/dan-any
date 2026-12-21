// 巴哈姆特動畫瘋（Baha / ani.gamer.com.tw）弹幕 JSON 语义映射辅助。
// 本包自含（适配器子包不依赖其它适配器子包，计划 §8）；与 ddplay-common / bili-common/sem
// 同源的通用辅助（数字串解析、hex 编解码）在此独立实现并注明出处。
//
// 字段去向总表（探测义务：v2 源码 git show main:src/adapters/baha.ts +
// v2 语义参照 src/utils/transMode.ts / src/core/dm.ts / src/core/dm-extra.ts，
// 调研结论见仓库外 baha-research/baha-api-research.md）：
//
// | 源字段                        | v2 语义                              | v3 去向 |
// |-------------------------------|--------------------------------------|---------|
// | 根对象 data.danmu[]           | 弹幕数组                              | 逐条 → DanmakuRecord |
// | 根对象 data.totalCount        | 不读（仅结构存在）                    | 不进标准语义；与实际条数不符记 note；原始字节附件兜底 |
// | 根对象 danuni（v2 导出附带）  | fromConverted 元数据 + recSOID        | dan_any.upgrade.tip 扩展（§23）+ note |
// | danmu[i].sn (int)             | extra.baha.sn（弹幕 ID）              | DanmakuRecord.id（平台稳定 ID）+ source_danmaku + baha.extra 扩展 |
// | danmu[i].text (string)        | content                              | content.body Text（空文本跳过 + FieldLoss） |
// | danmu[i].time (int, 100ms)    | progress = time*100 (ms)             | position_ms = time*100（×100 精确，无精度损失，见下"时间"） |
// | danmu[i].color ("#RRGGBB")    | parseInt(hex) → color                | appearance.font.color_argb + 原始串进 baha.raw_color |
// | danmu[i].size 0/1/2           | 18/25/36 px（v2，无官方依据）       | appearance.font.size_px（**官方 16/24/28**）+ 原始枚举进 baha.extra |
// | danmu[i].position 0/1/2       | Normal/Top/Bottom                    | PLACEMENT_SCROLL_RTL/TOP/BOTTOM + 原始值进 baha.origin_position |
// | danmu[i].userid (string)      | senderID（空→anonymous@baha）         | Author{domain="baha"}；原样进 baha.extra |
// | （无发送时间字段）             | ctime=导入时刻（伪造）                | send_time 缺省不伪造（批级 note，计划 §5.2） |
// | （无 weight 字段）             | defaultUniDM.weight=0                | 不发 WeightSignal（格式无原始信号，不伪造） |
// | （无 pool/attr 概念）          | pool=Def、attr=[]                    | 无 tag（默认池语义，不伪造） |
// | 适配器入参 sn（集数编号）      | SOID=`def_baha+{sn}@baha`            | with_media_id() → MediaIdentifier{platform:"baha", media_id} |
//
// 时间（实测确认，2026-11-28：3001 条真实样本 time%10 在 0-9 均匀分布）：接口字段
// 注释为 `time/10 = 秒`，即 time 的单位是 100ms（decisecond）。
// v2 用 `time * 100` 得到毫秒，本适配器同算法（整数 ×100，不经过浮点，无舍入误差）。
// 导出方向 v2 用 `~~(progress / 100)` 截断，v3 改为最近 100ms 舍入（用户 2026-11-28 定案），
// 最大量化误差由 99ms 降为 50ms；不足 100ms 的差异属格式精度边界，在头注释记录。
//
// 字号：**官方渲染值 0/1/2 → 16/24/28 px**（官方 anime_player.js 的 danmuFormatFn +
// Baha-Plus + tiansh/ass-danmaku 三处一致确认）。v2 的 18/25/36 无官方或生态依据，
// 属 dan-any 自造档位；v3 按用户 2026-11-28 定案改用官方值（round-trip 仍无损，
// 因原始 size 枚举保留在 baha.extra 且导出时优先采用）。导出按最近档归类：
// <=20→0、<=26→1、其余→2（阈值取官方三档两两中点；v2 为 <=18/<=25）。
//
// 颜色（v2 导出 `#${color.toString(16).toUpperCase()}` 未补零，"#FF"/"#0" 属缺陷：
// 实测官方 12 色调色板里有 3 色以 00 开头（#0036FA/#00C3FC/#00FF91），样本中
// 5.9% 的弹幕会踩中该 bug）：v3 导出恒 "#"+6 位大写 hex（用户 2026-11-28 定案修复）；
// 导入容忍缺 "#"，但要求 6 位 hex，不合法回退 0xFFFFFF 并记 FieldLoss（原串保留在
// baha.raw_color 扩展）。
//
// position 越界值（>2）v2 transMode 静默折叠为 Normal；v3 不静默——Placement 置
// UNSPECIFIED 并记 FieldLoss（原始值仍在 baha.origin_position 扩展，用户定案）。

///|
/// 来源平台命名空间（v2 PlatformVideoSource.Baha = "baha"）
pub const BAHA_PLATFORM : String = "baha"

///|
/// 默认字号（官方渲染三档中的"中"= 24px；v2 用 defaultUniDM.fontsize=25，
/// v3 改用官方值，见 size_to_fontsize 注释）
pub const BAHA_DEF_FONTSIZE : UInt32 = 24U

///|
/// v2 默认颜色（defaultUniDM.color = 0xffffff）
pub const BAHA_DEF_COLOR : UInt32 = 16777215U // 0xffffff

///|
/// 官方源的**发送端**限制（2026-11-28 实测/官方前端代码）：单集取数 3001 条硬上限、
/// 单条文本 60 字节（"不得超過20字"）。
///
/// **这两条都只是"提醒"**：官方服务端在取数与发送时施加的限制，弹幕播放器/消费者
/// 一律不检查。dan-any 因此**不据此改变任何转换行为**——不截断、不拆分、不拒绝、
/// 不裁剪导出条数。它们只用于在导入官方源数据时给出提示，作用域到此为止。
pub const BAHA_SERVER_DANMU_CAP : Int64 = 3001L

///|
/// 官方发送端单条文本字节上限（UTF-8）。仅用于提示，不用于校验或截断。
pub const BAHA_SERVER_TEXT_MAX_BYTES : Int = 60

///|
/// 扩展 payload 类型：sn/userid/size 原始值（v2 ExtraBaha 对齐，另含 text 之外的原始枚举）
pub const BAHA_EXT_EXTRA : String = "baha.extra"

///|
/// 扩展 payload 类型：position 原始值（{"position":P}）
pub const BAHA_EXT_ORIGIN_POSITION : String = "baha.origin_position"

///|
/// 扩展 payload 类型：color 原始字符串（{"color":"#RRGGBB"}，非 6 位等畸形形态也原样保留）
pub const BAHA_EXT_RAW_COLOR : String = "baha.raw_color"

// ---------------------------------------------------------------------------
// 字段映射：size / position / color / time
// ---------------------------------------------------------------------------

///|
/// size 枚举（0=小 1=中 2=大）→ 字号像素。
/// **官方渲染值 16/24/28**（依据：官方 `anime_player.js` 的 danmuFormatFn
/// `case 0: size=16; case 2: size=28; default: size=24`；开源实现
/// `InternetBugs/Baha-Plus` 与 `tiansh/ass-danmaku` 两处独立确认同值）。
/// v2 的 18/25/36 无官方或生态依据（dan-any 自造档位），v3 按用户 2026-11-28
/// 定案改用官方值。未知值返回 None（调用方记 FieldLoss 并回退默认 24px）。
pub fn size_to_fontsize(size : Int) -> UInt32? {
  match size {
    0 => Some(16U)
    1 => Some(24U)
    2 => Some(28U)
    _ => None
  }
}

///|
/// 字号像素 → size 枚举（最近档：<=20→0、<=26→1、其余→2；16/24/28 精确往返）。
/// 阈值取官方三档两两中点（(16+24)/2=20、(24+28)/2=26），使跨格式迁移的字号
/// 落到视觉最接近的档位。v2 用 <=18/<=25（对应它自造的 18/25/36）。
pub fn fontsize_to_size(fontsize : UInt32) -> Int {
  fontsize_tier(fontsize)
}

///|
fn fontsize_tier(fontsize : UInt32) -> Int where {
  proof_require: 0U <= fontsize && fontsize <= 4294967295U,
  proof_ensure: s => 0 <= s && s <= 2,
  proof_ensure: s => (fontsize <= 20U) == (s == 0),
  proof_ensure: s => (20U < fontsize && fontsize <= 26U) == (s == 1),
  proof_ensure: s => (fontsize > 26U) == (s == 2),
} {
  if fontsize <= 20U {
    0
  } else if fontsize <= 26U {
    1
  } else {
    2
  }
}

///|
/// position（0=滚动 1=顶部 2=底部）→ v3 Placement（v2 transMode(…,"baha")：
/// 1→Top、2→Bottom、其余→Normal，Normal 在 v3 展开为方向显式的 SCROLL_RTL）。
/// 越界/未知返回 None（调用方记 FieldLoss，不静默折叠）。
pub fn position_to_placement(position : Int) -> @v3.Placement? {
  match position {
    0 => Some(@v3.PLACEMENT_SCROLL_RTL)
    1 => Some(@v3.PLACEMENT_TOP)
    2 => Some(@v3.PLACEMENT_BOTTOM)
    _ => None
  }
}

///|
/// v3 Placement → position（v2 BahaTransformer：Top→1、Bottom→2、其余→0）。
/// SCROLL_LTR（Baha 无逆向表示）与 UNSPECIFIED 一并折叠为 0（滚动）——
/// 格式边界，头注释记录该损失。
pub fn placement_to_position(p : @v3.Placement) -> Int {
  match p {
    @v3.PLACEMENT_TOP => 1
    @v3.PLACEMENT_BOTTOM => 2
    _ => 0
  }
}

///|
/// 解析颜色串（"#RRGGBB"，容忍缺 "#" 与大小写）→ 0xRRGGBB。
/// 要求恰好 6 位 hex；不合法（长度不符/含非 hex 字符）返回 None。
pub fn parse_hex_color(s : String) -> UInt32? {
  let t = s.trim().to_owned()
  let body = if t.length() > 0 && t.get_char(0) == Some('#') {
    t[1:].to_owned()
  } else {
    t
  }
  if body.length() != 6 {
    return None
  }
  // 复用 core dan_any 的 hex 解码（6 位 → 3 字节 → 0xRRGGBB）
  match @dan_any.hex_decode(body) {
    Some(b) => {
      let r = b[0].to_int()
      let g = b[1].to_int()
      let bl = b[2].to_int()
      Some((((r << 16) | (g << 8)) | bl).reinterpret_as_uint())
    }
    None => None
  }
}

///|
/// 0xRRGGBB → "#RRGGBB"（恒 6 位大写 hex；修复 v2 未补零缺陷）
pub fn format_hex_color(color : UInt32) -> String {
  @json_ext.format_hex_color(color)
}

///|
/// time（100ms 单位）→ position_ms（v2 `time * 100`）。负数/溢出 UInt32 返回 None。
pub fn time_units_to_ms(time : Int64) -> UInt32? {
  match time_units_to_ms_checked(time) {
    Some(ms) => Some(ms.to_uint())
    None => None
  }
}

///|
fn time_units_to_ms_checked(time : Int64) -> Int64? where {
  proof_ensure: result => time_units_to_ms_ok(time, result),
} {
  if time < 0L || time > 42949672L {
    None
  } else {
    Some(time * 100L)
  }
}

///|
/// position_ms → time（100ms 单位，最近舍入半值远离零；v2 为 `~~(ms/100)` 截断）
pub fn ms_to_time_units(ms : UInt32) -> UInt32 {
  ms_to_time_units_checked(ms)
}

///|
fn ms_to_time_units_checked(ms : UInt32) -> UInt32 where {
  proof_require: 0U <= ms && ms <= 4294967295U,
  proof_ensure: u => 0U <= u && u <= 42949673U,
  proof_ensure: u => u * 100U <= ms + 50U && ms < u * 100U + 50U,
} {
  let q = ms / 100U
  let r = ms % 100U
  if r >= 50U { q + 1U } else { q }
}

///|
/// UTF-8 字节数（用于与官方发送端 60 字节上限比对；**仅提示，不校验不截断**）。
/// 纯 ASCII 每字符 1 字节；2 字节首字节 0xC0-0xDF；3 字节 0xE0-0xEF；4 字节 0xF0-0xF7。
/// 继续字节（0x80-0xBF）不计入（MoonBit String 迭代出的是码点字符）。
pub fn utf8_byte_len(s : String) -> Int {
  let mut n = 0
  for ch in s {
    let c = ch.to_int()
    n += if c < 0x80 {
      1
    } else if c < 0x800 {
      2
    } else if c < 0x10000 {
      3
    } else {
      4
    }
  }
  n
}

// ---------------------------------------------------------------------------
// 通用辅助（与 ddplay-common / bili-common/sem 同算法，本包自含实现）
// ---------------------------------------------------------------------------

///|
/// 十进制字符串 → Int64（容忍首尾空白与正负号；空串/含非数字 → None）。
/// 实现已收拢至 core `json_ext` 包（唯一归属处），此处保留薄转发以免调用点大改。
pub fn parse_int64_str(s : String) -> Int64? {
  @json_ext.parse_int64_str(s)
}

///|
/// Int64 数值 → UInt32（非负且不越界才有效）
pub fn to_uint32(v : Int64) -> UInt32? {
  if v >= 0L && v <= 4294967295L {
    Some(v.to_uint())
  } else {
    None
  }
}

// ---------------------------------------------------------------------------
// 反向转换器（语义对齐计划 §22/§23 的 bili / ddplay 实现，用户 2026-11-28 定案：
// 反向转换是 adapter/transformer 的能力升级，不是独立功能）：
// - 带原始平台元信息（OriginRecord.format="baha.json"）→ 直接还原，无内嵌
// - 无来源 → 语义转换：Embed 模式内嵌标准 DanmakuRecord（无损可还原）；
//   Lossy 模式有损转换，产物带显式标记，重导入被 LossyReimportRejected 拒绝
// - 内嵌载体：每条 danmu 元素的非官方扩展字段 "dan_any"（JSON 字符串，hex 编码的
//   DanmakuRecord protobuf）。官方 schema 无此字段，但生态先例（bili XML dan_any
//   属性 / PB dan_any_ext / ddplay comment.dan_any）证明主流客户端宽容处理未知字段。
// - §23：v1/v2 升级产物（danuni tip 检测）+ 运行时检出有损 → 强制显式有损标记
// ---------------------------------------------------------------------------

///|
/// 内嵌记录的 per-danmu JSON 载体字段名（非官方扩展字段；命名空间统一 dan_any）
pub const BAHA_DAN_ANY_FIELD : String = @dan_any.DAN_ANY_KEY

///|
/// v1/v2 升级标记扩展（OriginRecord.extensions；data=v2 DanUniConvertTip JSON）
pub const DAN_ANY_UPGRADE_TIP_TYPE : String = @dan_any.UPGRADE_TIP_TYPE

///|
/// Bytes → 小写 hex（内嵌标准弹幕用；实现收拢至 core dan_any 包）
pub fn hex_encode(b : Bytes) -> String {
  @dan_any.hex_encode(b)
}

///|
/// hex（大小写兼容）→ Bytes；长度奇数或含非 hex 字符返回 None
pub fn hex_decode(s : String) -> Bytes? {
  @dan_any.hex_decode(s)
}

///|
/// 内嵌解析结果（转发 core dan_any 同名类型）
pub type DanAnyDecodeResult = @dan_any.DanAnyDecodeResult

///|
/// 解析 danmu.dan_any 字段（hex(DanmakuRecord protobuf)）。
/// Restored 结果已复核 semantic_digest(data) == content_digest。
pub fn decode_dan_any(input : String) -> DanAnyDecodeResult {
  @dan_any.decode_embedded(input)
}

///|
/// bytes 版解码（内嵌载体直接携带 protobuf 字节时用）
pub fn decode_dan_any_bytes(bytes : Bytes) -> DanAnyDecodeResult {
  @dan_any.decode_embedded_bytes(bytes)
}

///|
/// 序列化标准弹幕记录为内嵌串（hex(DanmakuRecord protobuf)）
pub fn encode_dan_any(r : @v3.DanmakuRecord) -> String raise {
  @dan_any.encode_embedded(r)
}

///|
/// v1/v2 升级产物 + 运行时检出有损（语义 PARTIAL/UNKNOWN）：
/// 反向导出时该记录必须携带显式有损标记（dan_any="lossy"），不得作为原生
/// baha 行直转输出（§23 定案；与 core is_upgrade_lossy 同一实现）。
pub fn is_upgrade_lossy(o : @v3.OriginRecord) -> Bool {
  @dan_any.is_upgrade_lossy(o)
}

///|
/// 产物客户端信息（转发 core dan_any.ClientInfo）
pub type ClientInfo = @dan_any.ClientInfo

///|
/// 当前实现的 transformer → 客户端信息（data=mediaId）
pub fn client_info(
  transformer : String,
  transformer_version : String,
  data : String,
) -> ClientInfo {
  @dan_any.ClientInfo::for_transformer(transformer, transformer_version, data)
}

///|
/// 秒级 unix 时间戳 → Timestamp（秒级源 nanos=0，计划 D1）。
/// Baha 格式无发送时间字段；此函数供反向内嵌记录的构造与测试使用。
pub fn ts_from_seconds(s : Int64) -> @protobuf.Timestamp {
  { seconds: s, nanos: 0 }
}
