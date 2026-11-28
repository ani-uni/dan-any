// iQiyi（爱奇艺）平台语义映射辅助（iqiyi-xml / iqiyi-pb 适配器共享）。
//
// == 探测义务落点：v2 源码 + 官方前端 + 线上真实样本逐字段核对 ==
// 依据（2026-11-29，详见仓库外 iqiyi-research/iqiyi-api-research.md）：
// - v2 源码：git show main:src/adapters/iqiyi.ts、main:src/core/dm-extra.ts（ExtraIqiyi）、
//   main:src/utils/transMode.ts（fmt="iqiyi"）
// - 官方前端：PC 播放器弹幕 SDK `barrage.17.114.js`
//   （https://www.iqiyi.com/pc/player/single/barrageserverv2/barrage.17.114.js）
//   —— 内含 protobufjs 描述符、BarrageType/BarrageSubType 枚举、contentType 定位逻辑、
//   validateAndFormatColor、parseBarrageColor、normalizeEffect 等消费点。
// - 官方 PB 契约：Android APK 内 `Danmu.proto`（见 proto/compat/iqiyi/danmu/v1/danmu.proto）
// - 线上真实样本：`.z`(zlib+XML) 2099 条 + `.br`(brotli+PB) 326 条，同 tvid 交叉比对
//
// == 字段去向总表 ==
//
// | 源字段                       | v2 语义                          | v3 去向 |
// |-----------------------------|----------------------------------|---------|
// | contentId                   | 仅进 extra                        | DanmakuRecord.id + source_danmaku + origin_id_v1 材料；前 13 位=毫秒时间戳 |
// | content                     | content                          | content.body Text（空文本跳过 + FieldLoss） |
// | parentId                    | 仅进 extra                        | ≠"0" → TAG_INTERACTIVE + iqiyi.parent_id 扩展（关系归 Processing） |
// | gagEventId/gagResources     | 未映射（v2 extra 无）              | iqiyi.raw 扩展原样（线上样本未出现） |
// | showTime（秒）              | progress = showTime*1000          | DanmakuTime.position_ms（整数秒 → ×1000） |
// | font                        | 命中 [14,20,24,30,42,50] 否则 24   | **不发 size_px**（官方渲染不读；实为样式组合 ID）→ iqiyi.font 扩展 |
// | color                       | parseInt(color,'16')              | FontStyle.color_argb（严格 6 位 hex；非法回退 0xFFFFFF + FieldLoss） |
// | opacity（0-10）             | 仅进 extra                        | **不进 FontStyle.opacity**（v3 要 0-100，格式无官方语义）→ iqiyi.opacity 扩展 |
// | position                    | **用作定位依据**                   | **不作定位依据**；iqaityi.position 扩展；与 contentType 不一致记 FieldLoss |
// | background                  | 仅进 extra                        | iqiyi.raw 扩展 |
// | contentType                 | 未映射                            | **Placement 唯一依据**：0/2/9/305→SCROLL_RTL、100/108→TOP、200/208→BOTTOM；其余 UNSPECIFIED + FieldLoss |
// | isReply（字符串 "null"）     | 未映射                            | iqiyi.raw 扩展原样（不解析） |
// | likeCount/plusCount/dissCount | 仅进 extra                       | iqiyi.signals 扩展原始值 + WeightSignal 输入 |
// | userInfo.uid                | senderID = UniID.fromUnknown      | Author.id{domain="iqiyi"}（空→anonymous） |
// | userInfo.name/senderAvatar/udid/avatar*/vipLevel/picL/desc/nameColor | 未映射 | iqiyi.user 扩展原样 |
// | isShowLike                  | 仅进 extra                        | iqiyi.raw 扩展 |
// | minVersion                  | 仅进 extra                        | iqiyi.raw 扩展（对象转 JSON） |
// | mentionedTvid/mentionedTitle | 未映射                           | iqiyi.raw 扩展（话题/提及） |
// | subType                     | 仅进 extra                        | iqiyi.sub_type 扩展（官方枚举外的值原样保留） |
// | src                         | 仅进 extra                        | iqiyi.raw 扩展 |
// | spoiler / spoilerGuess      | 仅进 extra（spoilerGuess 未映射）  | iqiyi.spoiler 扩展（官方防剧透过滤依据） |
// | halfScreenShow              | 仅进 extra                        | iqiyi.raw 扩展 |
// | themeId/themeHead/Middle/Tail | 未映射                          | iqiyi.theme 扩展（主题皮肤） |
// | scoreLevel（1/2/3）         | weight 分档依据                    | iqiyi.signals 扩展 + WeightSignal（algorithm_id="dan_any.iqiyi.convert"） |
// | songId/isFirstWaterFall     | 未映射                            | iqiyi.raw 扩展 |
// | votePicture/giftPicture/starPicture/starNickname/grossType | 未映射 | iqiyi.media 扩展（配图 URL） |
// | emotionType                 | 仅进 extra                        | iqiyi.raw 扩展 |
// | rhymeHits/rhymeInfo         | 未映射                            | iqiyi.raw 扩展 |
// | window                      | 未映射                            | iqiyi.raw 扩展 |
// | legendaryWord/legendaryEvent | 未映射                           | iqiyi.raw 扩展 |
// | specialEffectType ∈{1,2,3}  | **未映射**                         | content Native(原文) + TAG_ADVANCED + iqiyi.special_effect 扩展 |
// | isShowLikeTest             | 未映射                            | iqiyi.raw 扩展 |
// | score                      | 未映射                            | iqiyi.raw 扩展（官方首条评论排序用） |
// | plantGrassInfo/extMap/activityId | 未映射                       | iqiyi.raw 扩展 |
// | hitMaskWord                | 未映射                            | iqiyi.raw 扩展 |
// | isShowReplyFlag/replyCnt   | 未映射                            | iqiyi.raw 扩展 |
// | abTestList                 | 未映射                            | iqiyi.ab_test 扩展（AB 实验 JSON） |
// | btnType/btnExtJson         | 未映射                            | iqiyi.raw 扩展 |
// | addTime（13 位毫秒）         | **未映射**（v2 填导入时刻）         | **send_time** Timestamp（毫秒级源 → nanos 精确） |
// | isDirty                    | 未映射                            | iqiyi.raw 扩展 |
// | variableEffectId           | 仅进 extra                        | iqiyi.raw 扩展 |
// | colorInfo（渐变/描边 JSON）  | **未映射**                         | iqiyi.color_info 扩展；渐变退化为首色 → color_argb + FieldLoss |
// | totalCommentCount/commentCount | 未映射                         | iqiyi.raw 扩展 |
// | randomOffset               | 未映射                            | iqiyi.raw 扩展 |
// | clientExt                  | 未映射                            | iqiyi.raw 扩展 |
// | wJDuplicateGroupName       | 未映射                            | iqiyi.raw 扩展 |
// | bulletPictureJson          | 未映射                            | iqiyi.raw 扩展 |
// | imageEmotionType           | 仅进 extra                        | iqiyi.raw 扩展 |
// | 文档级 code/sum/validSum/duration/ts/makeVersion | 未映射 | iqiyi.doc 扩展（段级元数据） |
// | tvid（v2 适配器第二参数，可空）| SOID=def_iqiyi+tvid/fromNull        | MediaIdentifier{platform="iqiyi", media_id}（文件不携带） |
//
// == 与 v2 的有意差异（用户 2026-11-29 定案：不伪造平台未提供的属性）==
// 1. `font` → 不再映射 size_px（官方渲染不读它，实为样式组合 ID；v2 的
//    [14,20,24,30,42,50] 表只命中 3 个值，实测 361 条 "2"、220 条 "0" 被误判为 24px）。
// 2. `opacity`(0-10) → 不进 FontStyle.opacity（v3 尺度是 0-100 百分比，格式无官方语义）。
// 3. `position` → 不作定位依据（官方用 contentType；v2 用 position，实测 34/2099 不一致）。
// 4. `ctime` → v2 填导入时刻属伪造；v3 用官方 `addTime`（毫秒级），XML 源无该字段时
//    由 contentId 前 13 位推导并注明来源，绝不用导入时刻。
// 5. `specialEffectType`/`colorInfo`/`addTime` → v2 完全未映射，v3 补齐。
// 6. 颜色 → v2 `parseInt` 非法得 NaN；v3 严格校验并回退 0xFFFFFF + FieldLoss。
// 7. 越界 contentType → v2 `transMode` 静默折叠为 Normal；v3 置 UNSPECIFIED + FieldLoss。

///|
/// 来源平台命名空间（v2 PlatformVideoSource.Iqiyi = "iqiyi"）
pub const IQIYI_PLATFORM : String = "iqiyi"

///|
/// v2 对齐的 weight 算法 id（§27 命名空间统一：`dan_any.<平台>.convert`）
pub const IQIYI_WEIGHT_ALGO : String = "dan_any.iqiyi.convert"

///|
/// weight 算法版本（对齐 v2 阈值表公式；算法改动必须提升本版本）
pub const IQIYI_WEIGHT_ALGO_VERSION : String = "v1-percentile"

///|
/// 官方缺省颜色（validateAndFormatColor 对空/非法值返回 #FFFFFF）
pub const IQIYI_DEF_COLOR : UInt32 = 16777215U

///|
/// 导出时的 font 缺省值：格式无字号语义，`"14"` 是实测最常见的样式组合 ID
/// （2099 条中 1084 条）。仅在来源记录没有任何 iqiyi.extra 时使用。
pub const DEFAULT_FONT : String = "14"

///|
/// 导出时的 opacity 缺省值：`"5"` 是实测最常见取值（2099 条中 1099 条）。
/// 同上，仅无来源扩展时使用。
pub const DEFAULT_OPACITY : String = "5"

// ---------------------------------------------------------------------------
// contentType → Placement（官方 fixedPosition + BarrageType 枚举）
// ---------------------------------------------------------------------------

///|
/// contentType（wire 数值）→ v3 Placement。
///
/// 官方 `fixedPosition`：100/108 → "top"、200/208 → "bottom"、其余 → 滚动。
/// 官方 `BarrageType`：NORMAL=0、STAR=2、ROLE=8、VR=9、TOP_NORMAL=100、
/// BOTTOM_NORMAL=200、TOP_ROLE=108、BOTTOM_ROLE=208、STAR_TOPIC=10、SURROUND_PORTRAIT=305。
///
/// 305（环绕/画像）与 10（明星话题）没有 v3 对应位置：置 UNSPECIFIED（不静默当滚动，
/// 调用方负责记 FieldLoss）。官方渲染把 305/10 也当滚动，但 v3 不替平台猜测。
pub fn content_type_to_placement(ct : Int) -> @v3.Placement {
  match ct {
    0 | 2 | 8 | 9 => @v3.PLACEMENT_SCROLL_RTL
    100 | 108 => @v3.PLACEMENT_TOP
    200 | 208 => @v3.PLACEMENT_BOTTOM
    _ => @v3.PLACEMENT_UNSPECIFIED
  }
}

///|
/// contentType 是否被 v3 的标准 Placement 覆盖（用于 FieldLoss 判定）
pub fn is_known_content_type(ct : Int) -> Bool {
  content_type_to_placement(ct) != @v3.PLACEMENT_UNSPECIFIED
}

///|
/// v3 Placement → contentType（导出方向）。
/// 与官方 positionContentType 一致：滚动 → 0、顶部 → 100、底部 → 200。
/// SCROLL_LTR（逆向滚动）在 iqiyi 无对应值，退化为滚动 0（原始值由
/// iqiyi.content_type 扩展优先还原）。
pub fn placement_to_content_type(p : @v3.Placement) -> Int {
  match p {
    @v3.PLACEMENT_TOP => 100
    @v3.PLACEMENT_BOTTOM => 200
    _ => 0
  }
}

///|
/// contentType → 官方语义族（文案/过滤用；不影响 Placement）。
/// 仅作扩展与 note 注记，不进 tag。
pub fn content_type_family(ct : Int) -> String {
  match ct {
    0 => "normal"
    2 => "star"
    8 => "role"
    9 => "vr"
    10 => "star_topic"
    100 => "top_normal"
    108 => "top_role"
    200 => "bottom_normal"
    208 => "bottom_role"
    305 => "surround_portrait"
    _ => "unknown"
  }
}

// ---------------------------------------------------------------------------
// 高级/特效判定（官方 normalizeEffect：仅 1/2/3 会走 BarrageEffectView）
// ---------------------------------------------------------------------------

///|
/// specialEffectType 是否为官方认可的特效值（1/2/3）。
/// 官方 `normalizeEffect`：`1===t||2===t||3===t ? t : 0`——其余一律按 0（无特效）。
pub fn is_effect_type(v : Int) -> Bool {
  v == 1 || v == 2 || v == 3
}

// ---------------------------------------------------------------------------
// 数值与颜色解析
// ---------------------------------------------------------------------------

///|
/// 十进制数字串 → Int（PB/XML 全字段都是字符串，含数值型）。
/// 允许前导 +/- 与空白；非法返回 None。
pub fn parse_int_str(s : String) -> Int? {
  match parse_int64_str(s) {
    Some(v) => {
      // Int 为 32 位；超界不静默截断
      if v >= -2147483648L && v <= 2147483647L {
        Some(v.to_int())
      } else {
        None
      }
    }
    None => None
  }
}

///|
/// 十进制数字串 → Int64。允许前导 +/- 号与首尾空白；非法返回 None。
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
/// 严格 6 位十六进制颜色（`RRGGBB`，无 # 前缀；大小写均可）→ RGB888。
/// 与官方 validateAndFormatColor 的 `^#?([A-Fa-f0-9]{3,8})$` 相比更严格：
/// iqiyi 弹幕 color 实测恒 6 位（ffffff/FFFFFF/20fff3…），3/4/8 位（含 alpha）
/// 不在弹幕字段的实际取值域，出现即视为异常并回退，不猜测 alpha 语义。
pub fn parse_color_argb(s : String) -> UInt32? {
  let t = s.trim().to_string()
  if t.length() != 6 {
    return None
  }
  let mut v : UInt32 = 0U
  let mut i = 0
  while i < 6 {
    match t.get_char(i) {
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
        v = v * 16U + d.to_uint()
      }
      None => return None
    }
    i += 1
  }
  Some(v)
}

///|
/// RGB888 → 6 位大写十六进制（无 #，导出用；官方大小写混用，v3 统一大写保证可解析）
pub fn format_color_hex(color : UInt32) -> String {
  let digits = "0123456789ABCDEF"
  let mut out = ""
  let mut shift = 20
  while shift >= 0 {
    let nibble = ((color >> shift) & 0xF).to_int()
    match digits.get_char(nibble) {
      Some(c) => out = out + c.to_string()
      None => ()
    }
    shift -= 4
  }
  out
}

// ---------------------------------------------------------------------------
// 时间
// ---------------------------------------------------------------------------

///|
/// 秒整数串 → 毫秒（showTime 是整数字符串；非整数/负/溢出 → None）。
pub fn seconds_to_ms(s : String) -> UInt32? {
  match parse_int64_str(s) {
    Some(v) =>
      if v >= 0L && v <= 4294967295L / 1000L {
        Some((v * 1000L).to_uint())
      } else {
        None
      }
    None => None
  }
}

///|
/// 毫秒 → 秒整数串（导出；官方 showTime 恒整数秒，取最近秒、半值向上）
pub fn ms_to_seconds_str(ms : UInt32) -> String {
  ((ms + 500U) / 1000U).to_string()
}

///|
/// 13 位毫秒时间戳串 → @protobuf.Timestamp（秒 + nanos）。
/// `addTime` 官方语义即发送时间（实测 326/326 等于 contentId 前 13 位）。
/// 非法/越界/非正 → None（不伪造）。
pub fn parse_add_time_ms(s : String) -> @protobuf.Timestamp? {
  match parse_int64_str(s) {
    Some(v) =>
      if v > 0L && v <= 9999999999999L {
        Some(ms_to_timestamp(v))
      } else {
        None
      }
    None => None
  }
}

///|
/// 毫秒 → Timestamp（秒 + 余数×1e6；负毫秒调用方保证不出现）
pub fn ms_to_timestamp(ms : Int64) -> @protobuf.Timestamp {
  let sec = ms / 1000L
  let rem = ms % 1000L
  { seconds: sec, nanos: (rem * 1000000L).to_int(), }
}

///|
/// 从 contentId 推导毫秒时间戳：19 位雪花 ID 的前 13 位。
/// XML 旧格式没有 addTime 字段，但 contentId 结构相同 → 可精确还原发送时间。
/// 长度不足 13 或前 13 位非数字 → None。
pub fn timestamp_from_content_id(content_id : String) -> Int64? {
  let t = content_id.trim().to_string()
  if t.length() < 13 {
    return None
  }
  let mut v : Int64 = 0L
  let mut i = 0
  while i < 13 {
    match t.get_char(i) {
      Some(c) if c >= '0' && c <= '9' => v = v * 10L + (c.to_int() - 48).to_int64()
      _ => return None
    }
    i += 1
  }
  if v <= 0L {
    None
  } else {
    Some(v)
  }
}

// ---------------------------------------------------------------------------
// weight（v2 阈值表算法，可 fixture 比对）
// ---------------------------------------------------------------------------

///|
/// 单条弹幕的 like/diss 净分（v2 like_diss_map：like + plus - diss）
pub fn like_diss_score(
  like_count : Int,
  plus_count : Int,
  diss_count : Int,
) -> Int {
  like_count + plus_count - diss_count
}

///|
/// v2 百分位取点：`like_diss_950` 的 90%/50% 分位 + 最小值。
/// 输入必须已升序排序；空数组返回 None。
pub fn percentile_950(sorted : Array[Int]) -> (Int, Int, Int)? {
  let n = sorted.length()
  if n == 0 {
    return None
  }
  let hi = sorted[(n * 9 / 10).to_int()]
  let mid = sorted[(n / 2).to_int()]
  let lo = sorted[0]
  Some((hi, mid, lo))
}

///|
/// v2 weight 映射：给定 scoreLevel(1/2/3) 与各档阈值，返回 2..10；其余 → 0。
/// v2 原文：
///   level 1: > p1.hi → 10, > p1.mid → 9, else 8
///   level 2: > p2.hi → 7,  > p2.mid → 6, else 5
///   level 3: > p3.hi → 4,  > p3.mid → 3, else 2
///   其它 scoreLevel → 0
pub fn level_to_weight(
  level : Int,
  score : Int,
  p1 : (Int, Int, Int)?,
  p2 : (Int, Int, Int)?,
  p3 : (Int, Int, Int)?,
) -> Int {
  match level {
    1 =>
      match p1 {
        Some((hi, mid, _)) =>
          if score > hi {
            10
          } else if score > mid {
            9
          } else {
            8
          }
        None => 8
      }
    2 =>
      match p2 {
        Some((hi, mid, _)) =>
          if score > hi {
            7
          } else if score > mid {
            6
          } else {
            5
          }
        None => 5
      }
    3 =>
      match p3 {
        Some((hi, mid, _)) =>
          if score > hi {
            4
          } else if score > mid {
            3
          } else {
            2
          }
        None => 2
      }
    _ => 0
  }
}

// ---------------------------------------------------------------------------
// 扩展载荷
// ---------------------------------------------------------------------------

///|
/// 扩展 payload 类型常量（payload_type 一律 `<平台>.<名词>`）
pub const IQIYI_EXT_EXTRA : String = "iqiyi.extra"

///|
/// contentType/position 原始值（定位依据与不一致证据）
pub const IQIYI_EXT_POSITION : String = "iqiyi.position"

///|
/// likeCount/plusCount/dissCount/scoreLevel 原始信号
pub const IQIYI_EXT_SIGNALS : String = "iqiyi.signals"

///|
/// 未单独建模的其余原始字段（原样保留，可往返）
pub const IQIYI_EXT_RAW : String = "iqiyi.raw"

///|
/// userInfo 全量原始字段
pub const IQIYI_EXT_USER : String = "iqiyi.user"

///|
/// 段级文档元数据（code/sum/validSum/duration/ts/makeVersion）
pub const IQIYI_EXT_DOC : String = "iqiyi.doc"

///|
/// minVersion 结构化子元素（iPhone/iPad/GPhone/GPad）
pub const IQIYI_EXT_MIN_VERSION : String = "iqiyi.min_version"

// ---------------------------------------------------------------------------
// 反向转换器（语义对齐计划 §22/§23/§27）
// - 带平台来源元信息（OriginRecord.format="iqiyi.xml"/"iqiyi.pb"）→ 直接还原，无内嵌
// - 无来源 → 语义转换：Embed 内嵌标准 DanmakuRecord（无损可还原）；
//   Lossy 有损转换，产物带显式标记，重导入被 LossyReimportRejected 拒绝
// ---------------------------------------------------------------------------

///|
/// 反向转换器内嵌模式
#derive(Eq, Show)
pub(all) enum IqiyiEmbedMode {
  Embed
  Lossy
}

///|
/// 内嵌 carrier 的有损标记串
pub const IQIYI_LOSSY_FLAG : String = @dan_any.LOSSY

///|
/// v1/v2 升级标记扩展（OriginRecord.extensions；data=v2 DanUniConvertTip JSON）
pub const IQIYI_UPGRADE_TIP_TYPE : String = @dan_any.UPGRADE_TIP_TYPE

///|
/// 内嵌解析结果（转发 core dan_any 同名类型）
pub type DanAnyDecodeResult = @dan_any.DanAnyDecodeResult

///|
/// 解析内嵌串（hex(DanmakuRecord) 或 "lossy"）；Restored 已复核 content_digest。
pub fn decode_dan_any(input : String) -> DanAnyDecodeResult raise {
  @dan_any.decode_embedded(input)
}

///|
/// 解析内嵌字节（pb carrier 用）
pub fn decode_dan_any_bytes(input : Bytes) -> DanAnyDecodeResult raise {
  @dan_any.decode_embedded_bytes(input)
}

///|
/// 序列化标准弹幕记录为内嵌串（hex(DanmakuRecord protobuf)）
pub fn encode_dan_any(r : @v3.DanmakuRecord) -> String raise {
  @dan_any.encode_embedded(r)
}

///|
/// 序列化标准弹幕记录为内嵌字节（pb carrier 用）
pub fn encode_dan_any_bytes(r : @v3.DanmakuRecord) -> Bytes raise {
  @dan_any.encode_embedded_bytes(r)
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
/// 当前实现的 transformer → 客户端信息（data=媒体编号）
pub fn client_info(
  transformer : String,
  transformer_version : String,
  data : String,
) -> ClientInfo {
  @dan_any.ClientInfo::for_transformer(transformer, transformer_version, data)
}