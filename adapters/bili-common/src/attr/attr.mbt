// bili 弹幕 attr 位提取子模块。
//
// 语义来源（2026-11-28 定证）：
// - web 播放器源码（core.d166dff4.js / npd.491.js）：
//     isHighLike = !!(4 & attr)          → bit2
//     isMine     = !!(attr >> 18 & 1)    → bit18
//     合成直播转点播占位弹幕 LiveToVodDanmaku：attr=1048576(bit20) + weight=11
// - bilibili-API-collect issue #1347（创作中心 attrs 位号字符串，位号 = bit+1）：
//     位1 保护 / 位2 直播 / 位3 高赞 / 位9 表情弹幕(前方高能/ohhhh) /
//     位11、13、15 UP弹幕（位15 不出现在创作中心接口）/ 位19 自己发的 /
//     位20 刷屏（bilby 实测另为 pool=3 指令弹幕标记 0x80000）/ 位22 UP主觉得很赞?
// - wire 实测 2026-11-28：bit20 在新弹幕近全量置位；bit6 等仍有未命名位。
//
// v3 投影规则（对齐 dan-any-v2-compat-mapping §3 三段规则）：
// - bit0/bit1 → TAG_PROTECTED/TAG_FROM_LIVE（标准投影）
// - bit19 指令弹幕 → TAG_INTERACTIVE（互动投票衍生）
// - bit2 高赞/like_count → WeightSignal 输入信号（不产生 tag，本模块只暴露位）
// - bit20 不做 FROM_LIVE 投影：2026 起服务端近乎全量置位，盲目映射会污染全部弹幕
// - 其余位进 OriginRecord.extensions 原样保留（payload_type="bili.attr"）
//
// 位号字符串与 raw 的换算同 v2 up.ts：bin |= 1 << (位号 - 1)。

///|
/// attr 已命名位常量（bit 从 0 计，与 wire int32 一致）
pub const ATTR_PROTECT : Int = 1 // bit0
///|
pub const ATTR_FROM_LIVE : Int = 2 // bit1
///|
pub const ATTR_HIGH_LIKE : Int = 4 // bit2
///|
pub const ATTR_EMOTICON : Int = 256 // bit8 表情弹幕（位号9）
///|
pub const ATTR_UP_A : Int = 1024 // bit10 UP弹幕（位号11）
///|
pub const ATTR_UP_B : Int = 4096 // bit12 UP弹幕（位号13）
///|
pub const ATTR_UP_C : Int = 16384 // bit14 UP弹幕（位号15）
///|
pub const ATTR_IS_MINE : Int = 262144 // bit18 自己发的（位号19）
///|
pub const ATTR_CMD_FLOOD : Int = 524288 // bit19 指令弹幕/刷屏（位号20, 0x80000）
///|
pub const ATTR_LIVE_TO_VOD : Int = 1048576 // bit20 直播转点播标记（位号21, 0x100000）
///|
pub const ATTR_UP_LIKED : Int = 2097152 // bit21 UP主觉得很赞?（位号22）

///|
/// attr 位提取结果。raw 永远保留原值；known 未覆盖的置位进 unknown_bits。
#derive(Eq, Debug)
pub(all) struct AttrBits {
  /// 原始 attr 值（保真兜底，进 extensions 时用它）
  raw : Int
  /// bit0 保护
  protect : Bool
  /// bit1 直播
  from_live : Bool
  /// bit2 高赞
  high_like : Bool
  /// bit8 表情弹幕
  emoticon : Bool
  /// bit10/12/14 UP 弹幕标记（任一置位）
  up_marked : Bool
  /// bit18 自己发的（观看者视角位）
  is_mine : Bool
  /// bit19 指令弹幕（互动投票衍生）/刷屏
  cmd_flood : Bool
  /// bit20 直播转点播标记（2026 新弹幕近全量，勿单独映射 tag）
  live_to_vod : Bool
  /// bit21 UP主觉得很赞?
  up_liked : Bool
  /// 未归类的置位 bit 序号（升序）
  unknown_bits : Array[Int]
}

///|
/// 从 wire int32 提取各位
pub fn AttrBits::from_raw(raw : Int) -> AttrBits {
  let unknown : Array[Int] = []
  let known = ATTR_PROTECT |
    ATTR_FROM_LIVE |
    ATTR_HIGH_LIKE |
    ATTR_EMOTICON |
    ATTR_UP_A |
    ATTR_UP_B |
    ATTR_UP_C |
    ATTR_IS_MINE |
    ATTR_CMD_FLOOD |
    ATTR_LIVE_TO_VOD |
    ATTR_UP_LIKED
  for bit in 0..<32 {
    let mask = 1 << bit
    if (raw & mask) != 0 && (known & mask) == 0 {
      unknown.push(bit)
    }
  }
  {
    raw,
    protect: (raw & ATTR_PROTECT) != 0,
    from_live: (raw & ATTR_FROM_LIVE) != 0,
    high_like: (raw & ATTR_HIGH_LIKE) != 0,
    emoticon: (raw & ATTR_EMOTICON) != 0,
    up_marked: (raw & (ATTR_UP_A | ATTR_UP_B | ATTR_UP_C)) != 0,
    is_mine: (raw & ATTR_IS_MINE) != 0,
    cmd_flood: (raw & ATTR_CMD_FLOOD) != 0,
    live_to_vod: (raw & ATTR_LIVE_TO_VOD) != 0,
    up_liked: (raw & ATTR_UP_LIKED) != 0,
    unknown_bits: unknown,
  }
}

///|
pub fn AttrBits::to_raw(self : AttrBits) -> Int {
  self.raw
}

///|
/// 存在未命名置位（保真报告需提示 PARTIAL 的依据之一）
pub fn AttrBits::has_unknown(self : AttrBits) -> Bool {
  self.unknown_bits.length() > 0
}

///|
/// v3 Tag 标准投影。只映射有把握的位：protect/from_live/cmd_flood；
/// high_like 走 WeightSignal、live_to_vod 因全量置位不做投影（见文件头规则）。
pub fn AttrBits::to_v3_tags(self : AttrBits) -> Array[@v3.Tag] {
  let tags : Array[@v3.Tag] = []
  if self.protect {
    tags.push(@v3.Tag::TAG_PROTECTED)
  }
  if self.from_live {
    tags.push(@v3.Tag::TAG_FROM_LIVE)
  }
  if self.cmd_flood {
    tags.push(@v3.Tag::TAG_INTERACTIVE)
  }
  tags
}

///|
/// 序列化为创作中心 attrs 位号字符串（1-based 逗号分隔，升序）。
/// 未命名置位同样输出位号，保证可往返。
pub fn AttrBits::to_creator_attr_string(self : AttrBits) -> String {
  let mut out = ""
  let mut first = true
  for bit in 0..<32 {
    if (self.raw & (1 << bit)) != 0 {
      if first {
        first = false
      } else {
        out = out + ","
      }
      out = out + (bit + 1).to_string()
    }
  }
  out
}

///|
/// 解析创作中心 attrs 位号字符串（如 "1,21"；位号 = bit+1，与 v2 up.ts 换算一致）。
/// 非法段（非数字/<=0/>32）跳过；结果中的未命名置位进 unknown_bits。
pub fn parse_creator_attr(s : String) -> AttrBits {
  let mut raw = 0
  for seg_view in s.split(",") {
    let seg = seg_view.trim().to_string()
    if seg == "" {
      continue
    }
    let mut valid = true
    let mut value = 0
    for ch in seg {
      let code = ch.to_int()
      if code >= 0x30 && code <= 0x39 {
        value = value * 10 + (code - 0x30)
      } else {
        valid = false
        break
      }
    }
    // 位号合法域 [1, 32]；超出视为脏数据跳过
    if valid && value >= 1 && value <= 32 {
      raw = raw | (1 << (value - 1))
    }
  }
  AttrBits::from_raw(raw)
}

///|
/// 创作中心 attrs 字符串往返一致性（解析后重新序列化等于规范化输入）
pub fn parse_creator_attr_lossless(s : String) -> Bool {
  let bits = parse_creator_attr(s)
  let canonical = bits.to_creator_attr_string()
  let reparsed = parse_creator_attr(canonical)
  bits.raw == reparsed.raw && bits.unknown_bits == reparsed.unknown_bits
}
