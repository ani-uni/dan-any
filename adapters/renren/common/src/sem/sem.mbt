// 人人视频（renren / rrmj.plus）弹幕语义映射辅助。
// 本包自含（适配器子包不依赖其它适配器子包）。
//
// == 探测义务落点：当前官网前端 + 官方 APK + 社区实现 + 真实样本四方核对 ==
// 依据（2026-11-30，详见仓库外 renren-research/renren-api-research.md）：
//
// 1) **无公开 API 文档 / 开放平台**：`open.rrmj.plus` / `open.yichengwlkj.com` 无 DNS；
//    `/open`、`/developer`、`/docs` 等路径均为首页 catch-all 或 404。当前可见的只有
//    官网前端实际调用的内部 API，例如 `static-dm.yichengwlkj.com/v1/produce/danmu/EPISODE/<id>`
//    与 `api.yichengwlkj.com/m-station/danmu/list`。
//
// 2) **官方 Web 当前实现（mapp 1.10.41）**：
//    - 静态 CDN 返回**裸 JSON 数组**，每条 `{d, p, a, e}`；动态接口返回
//      `{requestId, code, msg, recordsTotal, data:{danmuList, guide}}`。
//    - 前端解析器把 `p` 拆成 11 项：
//      seconds / type / fontSize / fontColor / createTime / fixedType /
//      authorId / danmuId / danmuLevel / danmuStyle / danmuLikeCount。
//    - **实际渲染只消费 `d`、`p[0]`（秒）与 `p[3]`（十进制颜色）**。
//      `p[1]`、`p[2]`、`p[4]`、`p[5]`、`p[6]`、`p[7]`、`p[8]`、`p[9]`、`p[10]`
//      均被读入对象，但不参与显示。
//    - Web 端全部按横向滚动轨道渲染，没有把 `p[1]`/`p[5]` 映射到 direction；
//      字号、透明度、速度、显示区域都是用户全局设置。
//    - `p[3] == 14463824`（#DCB350）时渲染为 VIP 金色渐变并显示 VIP 图标；
//      其余普通颜色直接作为文字色，并叠加 1px 黑色描边。
//
// 3) **官方 APK 10.40.2**：`com.example.pptv`，官网直链下载，确认是**爱加密（IJiami）
//    运行时解密壳**。公开 APK 只有一个 13,868 字节壳 DEX，真实业务 DEX 封装在
//    `assets/ijiami.dat` / `ijiami.ajm` 等高熵资源与原生库中，静态无法恢复。
//    资源仍可证明 APK 有独立弹幕层（DanmakuStrokeTextView / PlayletDanmakuLayer /
//    DanmakuMaskView）和 `.json` 弹幕 URL 模板，但**不能证实**其字段模型、位置枚举
//    或是否使用 protobuf。故本适配器不把 APK 的“可能能力”写成已知语义。
//
// 4) **两个社区参考实现均丢字段**：
//    - huangxd-/danmu_api：只取 `p[0,1,2,3,6,7]`，并把 p[1] 当模式、p[2] 当字号；
//    - Danmaku-Anywhere/dango：只输出 `p[0,1,3,6]`，且固定 p[1]=1。
//    两者都丢弃 `p[4]` 发送时间、`p[5]`、`p[8]` 等级、`p[9]` 样式、`p[10]` 点赞
//    以及头像 `a`。它们能证明端点与数据形态，不能证明顶部/底部/字号语义。
//
// 5) **v2 仓库无 renren**：`ani-uni/dan-any` 全历史与本地 v2 工作区 grep 均无
//    renren/rrmj；只有与人人视频无关的通用 `vod.json` 适配器，故无 v2 映射可继承。
//
// == 字段去向总表 ==
//
// | 源字段 | 形态 | v3 标准侧 | 扩展 |
// |---|---|---|---|
// | `d` | 正文 | content.text | — |
// | `p[0]` | 秒（可含小数） | time.position_ms = 十进制精确换算 | renren.raw（整段 p） |
// | `p[1]` | Web 解析名 type，未消费 | **不映射位置**；标准位置恒 SCROLL_RTL | renren.layout.type |
// | `p[2]` | Web 解析名 fontSize，未应用 | **不发 size_px** | renren.style.font_size |
// | `p[3]` | 十进制 RGB | font.color_argb = 0xFFRRGGBB | renren.raw（整段 p） |
// | `p[4]` | 毫秒创建时间 | send_time（合理范围内） | renren.raw |
// | `p[5]` | Web 解析名 fixedType，未消费 | **不映射顶部/底部** | renren.layout.fixed_type |
// | `p[6]` | 作者 ID | author.id | renren.raw |
// | `p[7]` | 弹幕 ID | record.id / source_danmaku.id | renren.raw |
// | `p[8]` | Web 解析名 danmuLevel，未消费 | 不建等级语义 | renren.signals.level |
// | `p[9]` | Web 解析名 danmuStyle，未消费 | **不建高级弹幕 Tag** | renren.style.style |
// | `p[10]` | Web 解析名 danmuLikeCount，未消费 | **不发 WeightSignal** | renren.signals.like_count |
// | `a` | 头像 URL（样本多空） | Author 无头像位 | renren.author.avatar |
// | `e` | 语义未知（样本全空） | 不猜 | renren.raw |
//
// == 明确不进标准语义 ==
// 1. **位置恒为 SCROLL_RTL**：当前官方 Web 只实现滚动；`p[1]`/`p[5]` 被解析但不消费，
//    样本 p[1] 仅有 0/1 两值，无法证明与顶部/底部相关。APK 真实 DEX 被壳保护。
// 2. **不发 size_px**：`p[2]` 被解析但未应用，字号来自用户全局档位。
// 3. **不发 opacity**：格式没有单条透明度字段，透明度是用户全局设置。
// 4. **不建 Tag**：`p[9]` 不参与渲染，没有高级弹幕证据；VIP 金色是颜色值派生效果，
//    不是独立弹幕类型。
// 5. **不发 WeightSignal**：`p[10]` 是点赞计数，官方无折算公式。
// 6. `p[4]` 映射 send_time 的依据是前端变量名 `createTime` 与 13 位毫秒时间戳形态；
//    它不参与播放渲染，但数据本身是可解释的绝对时间。

// ---------------------------------------------------------------------------
// 平台常量
// ---------------------------------------------------------------------------

///|
/// 来源平台命名空间（品牌名，不随官网域名变化）
pub const RENREN_PLATFORM : String = "renren"

///|
/// 官方 Web 解析器观察到的 p 段数
pub const RENREN_P_SEGMENTS : Int = 11

///|
/// 官方样本中的默认 type（p[1]）
pub const RENREN_DEFAULT_TYPE : String = "1"

///|
/// 官方样本中的默认 fontSize（p[2]）
pub const RENREN_DEFAULT_FONT_SIZE : String = "25"

///|
/// 官方默认白色十进制颜色（p[3]）
pub const RENREN_DEFAULT_COLOR : String = "16777215"

///|
/// 官方样本中的默认 fixedType（p[5]）
pub const RENREN_DEFAULT_FIXED_TYPE : String = "0"

///|
/// 官方样本中的默认等级（p[8]）
pub const RENREN_DEFAULT_LEVEL : String = "0"

///|
/// 官方样本中的默认样式（p[9]）
pub const RENREN_DEFAULT_STYLE : String = "0"

///|
/// 官方样本中的默认点赞数（p[10]）
pub const RENREN_DEFAULT_LIKE_COUNT : String = "0"

///|
/// uint32 毫秒上限（约 49.7 天）
const POSITION_MS_MAX : Int64 = 4294967295L

///|
/// 秒的上限：4294967 秒仍在 uint32 毫秒范围内，4294968 秒已超出
const POSITION_SECONDS_MAX : Int64 = 4294967L

///|
/// 24 位 RGB 上限
const RGB_MAX : Int64 = 16777215L

///|
/// 不透明 ARGB 掩码
const ARGB_OPAQUE : UInt32 = 4278190080U

// ---------------------------------------------------------------------------
// p 字段拆分
// ---------------------------------------------------------------------------

///|
/// 11 段 p 的命名视图。`parts` 保留全部原始段（可能少于或多于 11），
/// `extra` 保存第 12 段起的未知值；`raw` 保留整段原文用于逐字回放。
pub(all) struct RenrenPFields {
  raw : String
  parts : Array[String]
  seconds : String
  kind : String
  font_size : String
  color : String
  create_time : String
  fixed_type : String
  author_id : String
  danmu_id : String
  level : String
  style : String
  like_count : String
  extra : Array[String]
}

///|
fn part_at(parts : Array[String], index : Int) -> String {
  if index < parts.length() {
    parts[index]
  } else {
    ""
  }
}

///|
/// `p` 逗号串拆分（逐段去首尾空白，不做数值解释）
pub fn split_p(p : String) -> Array[String] {
  let out : Array[String] = []
  for part in p.split(",") {
    out.push(part.trim().to_owned())
  }
  out
}

///|
/// 解析 11 段 p。缺段按空串处理（不伪造），多余段进 `extra`。
pub fn fields_of(p : String) -> RenrenPFields {
  let parts = split_p(p)
  let extra : Array[String] = []
  let mut i = RENREN_P_SEGMENTS
  while i < parts.length() {
    extra.push(parts[i])
    i = i + 1
  }
  {
    raw: p,
    parts,
    seconds: part_at(parts, 0),
    kind: part_at(parts, 1),
    font_size: part_at(parts, 2),
    color: part_at(parts, 3),
    create_time: part_at(parts, 4),
    fixed_type: part_at(parts, 5),
    author_id: part_at(parts, 6),
    danmu_id: part_at(parts, 7),
    level: part_at(parts, 8),
    style: part_at(parts, 9),
    like_count: part_at(parts, 10),
    extra,
  }
}

///|
/// p 是否达到当前官方 11 段形态（仅用于提示，不阻止解析）
pub fn is_full_p(p : String) -> Bool {
  split_p(p).length() == RENREN_P_SEGMENTS
}

///|
/// 字符串数组 → 逗号串（导出用）
pub fn join_p(parts : Array[String]) -> String {
  parts.join(",")
}

// ---------------------------------------------------------------------------
// 时间：p[0] 秒 → position_ms
// ---------------------------------------------------------------------------

///|
/// 逐位累计十进制整数（不接受符号/空白）。
/// 超过 Int64 安全上限直接 None，避免回绕后绕过 uint32 边界检查。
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
/// 官方 p[0] 是秒，可能带小数（样本为 3 位）。这里按十进制精确换算到毫秒，
/// 超过 3 位的小数做四舍五入（半值远离零；负数直接拒绝），不经 Double。
/// 非负、可解析且换算后不超过 uint32 → Some。
pub fn seconds_to_position_ms(raw : String) -> UInt32? {
  let text = raw.trim().to_owned()
  if text == "" {
    return None
  }
  if text.get_char(0) == Some('-') {
    return None
  }
  let t = if text.get_char(0) == Some('+') {
    text.substring(start=1)
  } else {
    text
  }
  let dot = match t.find(".") {
    Some(i) => i
    None => t.length()
  }
  let int_part = t.substring(start=0, end=dot)
  let frac_part = if dot < t.length() {
    t.substring(start=dot + 1)
  } else {
    ""
  }
  let seconds = match digits_to_i64(int_part, true) {
    Some(v) => v
    None => return None
  }
  if seconds > POSITION_SECONDS_MAX {
    return None
  }
  // 小数最多读 3 位；第 4 位用于四舍五入。
  let frac_len = frac_part.length()
  let mut millis : Int64 = 0L
  let mut j = 0
  while j < 3 {
    let digit = if j < frac_len {
      match frac_part.get_char(j) {
        Some(c) if c >= '0' && c <= '9' => c.to_int() - 48
        _ => return None
      }
    } else {
      0
    }
    millis = millis * 10L + digit.to_int64()
    j = j + 1
  }
  if frac_len > 3 {
    match frac_part.get_char(3) {
      Some(c) if c >= '0' && c <= '9' =>
        if c >= '5' {
          millis = millis + 1L
        }
      _ => return None
    }
  }
  // 第 5 位起只做合法性检查，不参与舍入。
  let mut k = 4
  while k < frac_len {
    match frac_part.get_char(k) {
      Some(c) if c >= '0' && c <= '9' => ()
      _ => return None
    }
    k = k + 1
  }
  let total = seconds * 1000L + millis
  if total < 0L || total > POSITION_MS_MAX {
    None
  } else {
    Some(total.to_uint())
  }
}

///|
/// position_ms → 官方 p[0] 字符串（恒三位小数，如 "1.000"）
pub fn position_ms_to_seconds(ms : UInt32) -> String {
  let total = ms.to_int64()
  let sec = total / 1000L
  let frac = total % 1000L
  let digits : Array[Char] = ['0', '1', '2', '3', '4', '5', '6', '7', '8', '9']
  let frac_text : Array[Char] = [
    digits[(frac / 100L).to_int()],
    digits[((frac / 10L) % 10L).to_int()],
    digits[(frac % 10L).to_int()],
  ]
  sec.to_string() + "." + String::from_array(frac_text)
}

// ---------------------------------------------------------------------------
// 发送时间：p[4] 毫秒时间戳
// ---------------------------------------------------------------------------

///|
/// p[4] 毫秒时间戳 → protobuf Timestamp。
/// `0`/负数/超出 2000..2100 年范围 → None（不伪造）。
pub fn create_time_to_timestamp(raw : String) -> @protobuf.Timestamp? {
  let t = raw.trim().to_owned()
  if t == "" {
    return None
  }
  let ms = match parse_int64_str(t) {
    Some(v) => v
    None => return None
  }
  if ms <= 0L {
    return None
  }
  if ms < 946684800000L || ms > 4102444800000L {
    return None
  }
  let secs = ms / 1000L
  let millis = ms % 1000L
  Some({ seconds: secs, nanos: (millis * 1000000L).to_int() })
}

///|
/// protobuf Timestamp → p[4] 毫秒时间戳字符串
pub fn timestamp_to_create_time(ts : @protobuf.Timestamp) -> String {
  let ms = ts.seconds * 1000L + (ts.nanos.to_int64() / 1000000L)
  ms.to_string()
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
// 颜色：p[3] 十进制 RGB
// ---------------------------------------------------------------------------

///|
/// 十进制 RGB 字符串（0..16777215）→ 24 位 RGB。
pub fn parse_rgb_decimal(raw : String) -> Int64? {
  match parse_int64_str(raw) {
    Some(v) =>
      if v >= 0L && v <= RGB_MAX {
        Some(v)
      } else {
        None
      }
    None => None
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
/// 24 位 RGB → 十进制字符串（导出 p[3] 用）
pub fn rgb_to_decimal(rgb : UInt32) -> String {
  rgb.to_int().to_string()
}

// ---------------------------------------------------------------------------
// 位置
// ---------------------------------------------------------------------------

///|
/// 当前官方 Web 端只实现横向滚动；p[1]/p[5] 均被解析但不消费。
/// 因“无法证实”而不是“已丢失”，不记 FieldLoss。
pub fn placement_of() -> @v3.Placement {
  @v3.Placement::PLACEMENT_SCROLL_RTL
}

///|
/// 导出时只有滚动能由当前官方形态无损表达。
pub fn is_lossless_placement(p : @v3.Placement) -> Bool {
  p is @v3.Placement::PLACEMENT_SCROLL_RTL
}

// ---------------------------------------------------------------------------
// 扩展载荷
// ---------------------------------------------------------------------------

///|
/// 未建模/需要原样回放的字段：完整 p、e、未知键、以及非法形态
pub const RENREN_EXT_RAW : String = "renren.raw"

///|
/// 未消费的位置候选字段：p[1] type、p[5] fixedType
pub const RENREN_EXT_LAYOUT : String = "renren.layout"

///|
/// 未参与渲染的样式字段：p[2] fontSize、p[9] danmuStyle
pub const RENREN_EXT_STYLE : String = "renren.style"

///|
/// 互动/等级字段：p[8] level、p[10] likeCount
pub const RENREN_EXT_SIGNALS : String = "renren.signals"

///|
/// 作者附属信息：a 头像 URL
pub const RENREN_EXT_AUTHOR : String = "renren.author"

///|
/// envelope 级元数据（动态接口的 requestId/code/msg/recordsTotal/guide 等）
pub const RENREN_EXT_DOC : String = "renren.doc"

///|
/// 导入时跳过的原始条目（空文本/非对象/d 缺失），保留原始序位供导出合并回放
pub const RENREN_EXT_SKIPPED : String = "renren.skipped"

///|
/// 反向转换器内嵌还原标记
pub const RENREN_EXT_RESTORED : String = "renren.restored_carrier"

///|
/// 内嵌载体字段名（per-item）
pub const RENREN_DAN_ANY_FIELD : String = @dan_any.DAN_ANY_KEY

///|
/// 有损标记值
pub const RENREN_LOSSY_FLAG : String = @dan_any.LOSSY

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
