// 搜狐视频（sohu / tv.sohu.com）弹幕语义映射辅助。
// 本包自含（适配器子包不依赖其它适配器子包）。
//
// == 探测义务落点：官方 Web 前端 + 官方 APK 10.2.82 + 线上真实响应 + 社区实现四方核对 ==
// 依据（2026-11-30，详见仓库外 sohu-research/sohu-api-research.md）：
//
// 1) **无公开弹幕 API 文档 / 无开放平台**：`open.sohu.com`、`developer.sohu.com`、
//    `open.tv.sohu.com`、`dev.sohu.com` 全部无 DNS。站点只有内部接口：
//    Web `GET https://api.danmu.tv.sohu.com/dmh5/dmListAll?act=dmlist_v2&...`
//    （300 秒/段，匿名可用）；App `GET .../dm/v3/dmListByTime?dct=2&num=6000&...`
//    （直连返回 status=-3 param error，需要 App 公共参数/签名；schema 相同）。
//
// 2) **响应体**：`{msg, ver:"201707", status:1, info:{vid,pct,tt,dfopt,comments,
//    dfd,pg,dg,th,count,time_interval,begin,end}}`。空分片没有 `comments`；
//    `count` 在 22 个分片中恒 0，不可当条数；`tt` 是分片匹配数，`th` 是全片历史数。
//
// 3) **条目 15 键**（6875/6875 条齐备）：
//    dd, uid, c, star, t, v, created, name, i, photo, fcount, roleType, roleId,
//    userVip, type。`c` 正文；`v` 是**整数秒**；`i` 是 19 位字符串 ID；
//    `uid="0"` 表示匿名；`created` 是 Unix 秒 + 3 位小数的字符串，`dd` 是同一时刻的
//    number（6875/6875 相等）；`fcount` 是点赞数（0–91，无权重公式）；
//    `t` 是 `"df"` 或选项对象 `{c,s,m,p,l[,vip]}`。
//
// 4) **当前官方 Web 解码器**（`danmu_f70e7a.js`，2026-11-23）：
//      color = (t == "df" ? info.dfopt.c : t.c);
//      size  = info.dfopt.s; roll = info.dfopt.m;
//    **不读 t.p / t.s / t.m / t.l**。渲染器把每条都做成右→左滚动轨道
//    （`transform: translateX(-(width+itemWidth+100)px)`，`top: 35*(line-1)px`），
//    字号取用户全局设置（默认 22，档位 14/18/22/26/30），没有顶部/底部固定分支。
//
// 5) **当前官方 App 10.2.82 解码器**（`SohuDanmuParser.parse()`）：
//      type = isTemplateQueenDanmu ? 9 : 1;   // 9=模板特殊弹幕，1=普通滚动
//      t == "df" → color = info.dfopt.c; 否则 JSON.parseObject(t) 只取 vip 与 c;
//      time = (v+1)*1000（VOD）; id = i; fcount = fcount; userVip/type 只作标记。
//    `p/m/s/l` 同样完全不读。发送端 `DanmuRepository.g()` 无条件写
//    `{"c":<十进制>,"s":"m","m":"l","p":"t","l":"n","vip":N}`，且 App 没有任何
//    位置选项 —— 所以 `p="t"` 是新发弹幕的默认值，不能解释成“顶部”。
//
// 6) **社区实现与当前接口脱节**：danmu_api / dango / power721 / cczj / fnos 都假设
//    `t.p` 是数字 1/4/5（bili 风格）；当前接口是字母 t/m/b。它们把 `"df"` 当对象时
//    还会丢掉 `dfopt.c`。它们只能证明端点与分片参数。
//
// == 字段去向总表 ==
//
// | 源字段 | 形态 | v3 标准侧 | 扩展 |
// |---|---|---|---|
// | `c` | 正文 | content.text | sohu.raw（整条原始 item） |
// | `v` | 整数秒 | time.position_ms = v*1000 | sohu.raw |
// | `i` | 字符串 ID | record.id / source_danmaku.id | sohu.raw |
// | `uid` | 字符串 | author.id（`"0"` 保留为不透明 ID；空串 → None） | sohu.raw |
// | `created` | Unix 秒 + 3 位小数 | send_time（十进制精确） | sohu.raw |
// | `dd` | number | —（与 created 同值） | sohu.raw |
// | `t` | `"df"` / object / JSON 字符串 | 仅取颜色：t.c 或 info.dfopt.c | sohu.raw + sohu.style |
// | `t.p/m/s/l` | 字母/px | **不映射**（官方客户端不消费） | sohu.style |
// | `t.vip` | int | — | sohu.style |
// | `fcount` | int | —（官方无权重公式，不发 WeightSignal） | sohu.signals |
// | `star/userVip/roleType/roleId/type` | int | — | sohu.signals |
// | `name/photo` | string | — | sohu.author |
// | 未知键 | 任意 | — | sohu.raw |
// | `info.dfopt` | 响应级默认 | 颜色回退 | sohu.doc |
// | `info` 其它 / 根级字段 | 任意 | — | sohu.doc |
// | `recommend_comments` | 数组 | **不导入为记录**（无真实样本可验证） | sohu.doc |
//
// == 明确不进标准语义 ==
// 1. **位置恒 SCROLL_RTL**：官方 Web/App 当前都只实现滚动；`t.p` 的默认值 `t` 是
//    新发弹幕默认，不是顶部。把 `t.p` 猜成顶部会让 99% 的定制弹幕错位。
// 2. **不发 size_px**：条目级 `t.s` 不被任何官方客户端读取；字号来自响应级
//    `dfopt.s` + 用户全局设置。
// 3. **不发 opacity/bold**：格式没有单条透明度/粗体字段。
// 4. **不建 Tag**：没有高级/交互/保护弹幕证据；模板弹幕（App type=9）在 Web 响应里
//    没有 `templateId`，不能仅凭字段存在建 Tag。
// 5. **不发 WeightSignal**：`fcount` 是点赞计数，官方只在 >=10 时显示 UI，没有折算公式。
// 6. **App 的 (v+1) 秒补偿**不写入标准语义；接口原值 `v` 才是时间轴。

// ---------------------------------------------------------------------------
// 平台常量
// ---------------------------------------------------------------------------

///|
/// 来源平台命名空间（品牌名，不随官网域名变化）
pub const SOHU_PLATFORM : String = "sohu"

///|
/// 官方默认白色（十进制 RGB）
pub const SOHU_DEFAULT_COLOR : String = "16777215"

///|
/// 官方响应级默认字号代码（info.dfopt.s）
pub const SOHU_DEFAULT_SIZE : String = "m"

///|
/// 官方响应级默认模式代码（info.dfopt.m）
pub const SOHU_DEFAULT_MODE : String = "l"

///|
/// 官方响应级默认位置代码（info.dfopt.p）
pub const SOHU_DEFAULT_PLACE : String = "t"

///|
/// 官方响应级默认 line 代码（info.dfopt.l）
pub const SOHU_DEFAULT_LINE : String = "n"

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

///|
/// 2000-01-01 00:00:00 UTC（秒）
const TIMESTAMP_SECONDS_MIN : Int64 = 946684800L

///|
/// 2100-01-01 00:00:00 UTC（秒）
const TIMESTAMP_SECONDS_MAX : Int64 = 4102444800L

// ---------------------------------------------------------------------------
// 十进制解析（带溢出保护）
// ---------------------------------------------------------------------------

///|
/// 逐位累计十进制整数（不接受符号/空白）。
/// 超过 Int64 安全上限直接 None，避免回绕后绕过 uint32/时间范围检查。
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
    t[i:].to_owned()
  }
  match digits_to_i64(digits, false) {
    Some(v) => Some(if neg { -v } else { v })
    None => None
  }
}

// ---------------------------------------------------------------------------
// 时间：v 整数秒 → position_ms
// ---------------------------------------------------------------------------

///|
/// 接口 `v` 是整数秒。超过 uint32 毫秒上限的秒值先拒绝，避免乘法回绕。
pub fn position_seconds_to_ms(seconds : Int64) -> UInt32? {
  if seconds < 0L || seconds > POSITION_SECONDS_MAX {
    return None
  }
  let total = seconds * 1000L
  if total > POSITION_MS_MAX {
    None
  } else {
    Some(total.to_uint())
  }
}

///|
/// position_ms → 最近的整数秒（导出用；源格式只有秒精度）。
pub fn position_ms_to_seconds_rounded(ms : UInt32) -> Int64 {
  rounded_seconds(ms.to_int64())
}

///|
fn rounded_seconds(ms : Int64) -> Int64 where {
  proof_require: 0L <= ms && ms <= 4294967295L,
  proof_ensure: s => 0L <= s && s <= 4294967L,
  proof_ensure: s => s * 1000L - 500L <= ms && ms < s * 1000L + 500L,
} {
  (ms + 500L) / 1000L
}

// ---------------------------------------------------------------------------
// 发送时间：created 十进制 Unix 秒 → Timestamp
// ---------------------------------------------------------------------------

///|
/// `created` 形如 `"1673187892.772"`：Unix 秒 + 最多 3 位小数（官方恒 3 位）。
/// 按十进制精确解析到纳秒，不经 Double；小数超过 9 位时第 10 位四舍五入。
/// 负数/非法/超出 2000..2100 年范围 → None（不伪造）。
pub fn decimal_seconds_to_timestamp(raw : String) -> @protobuf.Timestamp? {
  let text = raw.trim().to_owned()
  if text == "" {
    return None
  }
  if text.get_char(0) == Some('-') {
    return None
  }
  let t = if text.get_char(0) == Some('+') {
    text[1:].to_owned()
  } else {
    text
  }
  let dot = match t.find(".") {
    Some(i) => i
    None => t.length()
  }
  let int_part = t[:dot].to_owned()
  let frac_part = if dot < t.length() {
    t[dot + 1:].to_owned()
  } else {
    ""
  }
  let seconds = match digits_to_i64(int_part, true) {
    Some(v) => v
    None => return None
  }
  if seconds < TIMESTAMP_SECONDS_MIN || seconds > TIMESTAMP_SECONDS_MAX {
    return None
  }
  let frac_len = frac_part.length()
  let mut nanos : Int64 = 0L
  let mut j = 0
  while j < 9 {
    let digit = if j < frac_len {
      match frac_part.get_char(j) {
        Some(c) if c >= '0' && c <= '9' => c.to_int() - 48
        _ => return None
      }
    } else {
      0
    }
    nanos = nanos * 10L + digit.to_int64()
    j = j + 1
  }
  if frac_len > 9 {
    match frac_part.get_char(9) {
      Some(c) if c >= '0' && c <= '9' =>
        if c >= '5' {
          nanos = nanos + 1L
        }
      _ => return None
    }
  }
  let mut k = 10
  while k < frac_len {
    match frac_part.get_char(k) {
      Some(c) if c >= '0' && c <= '9' => ()
      _ => return None
    }
    k = k + 1
  }
  let mut secs = seconds
  if nanos >= 1000000000L {
    nanos = 0L
    secs = secs + 1L
  }
  // 纳秒进位后可能越过 2100 年上界；再次校验，避免导出被自己的导入器拒绝。
  if secs > TIMESTAMP_SECONDS_MAX {
    return None
  }
  Some({ seconds: secs, nanos: nanos.to_int() })
}

///|
/// 三位补零
fn pad3(n : Int64) -> String {
  let v = n.to_int()
  let digits : Array[Char] = [
    '0', '1', '2', '3', '4', '5', '6', '7', '8', '9',
  ]
  String::from_array([digits[v / 100], digits[(v / 10) % 10], digits[v % 10]])
}

///|
/// Timestamp → `created` 字符串（恒三位小数，如 `"1673187892.772"`）。
/// 纳秒部分截断到毫秒（官方源只有毫秒精度）。
pub fn timestamp_to_decimal_seconds(ts : @protobuf.Timestamp) -> String {
  let ms = ts.seconds * 1000L + (ts.nanos.to_int64() / 1000000L)
  let mut sec = ms / 1000L
  let mut frac = ms % 1000L
  // MoonBit 的 % 保留被除数符号；负时间戳要归一到 [0,1000)
  if frac < 0L {
    sec = sec - 1L
    frac = frac + 1000L
  }
  sec.to_string() + "." + pad3(frac)
}

// ---------------------------------------------------------------------------
// 颜色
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
fn hex_digit(c : Char) -> Int {
  if c >= '0' && c <= '9' {
    c.to_int() - 48
  } else if c >= 'a' && c <= 'f' {
    c.to_int() - 87
  } else if c >= 'A' && c <= 'F' {
    c.to_int() - 55
  } else {
    -1
  }
}

///|
/// 6 位十六进制 → 24 位 RGB（不接受前缀）
fn hex_rgb(text : String) -> Int64? {
  if text.length() != 6 {
    return None
  }
  let mut v : Int64 = 0L
  for i = 0; i < 6; i = i + 1 {
    let d = match text.get_char(i) {
      Some(c) => hex_digit(c)
      None => -1
    }
    if d < 0 {
      return None
    }
    v = v * 16L + d.to_int64()
  }
  if v > RGB_MAX {
    None
  } else {
    Some(v)
  }
}

///|
fn is_all_digits(text : String) -> Bool {
  if text.length() == 0 {
    return false
  }
  for i = 0; i < text.length(); i = i + 1 {
    match text.get_char(i) {
      Some(c) =>
        if c < '0' || c > '9' {
          return false
        }
      None => return false
    }
  }
  true
}

///|
/// 颜色原值 → 24 位 RGB。当前接口 100% 十进制；
/// 防御性兼容 `#RRGGBB` / 裸 6 位十六进制（社区实现提到过旧响应）。
/// 空串/非法 → None。
pub fn parse_color(raw : String) -> Int64? {
  let text = raw.trim().to_owned()
  if text == "" {
    return None
  }
  if text.has_prefix("#") {
    return hex_rgb(text[1:].to_owned())
  }
  if is_all_digits(text) {
    return parse_rgb_decimal(text)
  }
  hex_rgb(text)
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
/// 24 位 RGB → 十进制字符串（导出 `t.c` 用）
pub fn rgb_to_decimal(rgb : UInt32) -> String {
  rgb.reinterpret_as_int().to_string()
}

// ---------------------------------------------------------------------------
// 位置
// ---------------------------------------------------------------------------

///|
/// 当前官方 Web/App 都只实现横向滚动；t.p/t.m/t.s/t.l 均不被消费。
/// 因“官方未实现”而不是“字段不可解析”，不记 FieldLoss。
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
/// 整条原始 item（15 键 + 未知键）。`t` 的字符串/对象两种形态都原样保留。
pub const SOHU_EXT_RAW : String = "sohu.raw"

///|
/// `t` 选项的命名镜像：c/s/m/p/l/vip（不参与标准语义）
pub const SOHU_EXT_STYLE : String = "sohu.style"

///|
/// 点赞与角色信号：fcount/star/userVip/roleType/roleId/type
pub const SOHU_EXT_SIGNALS : String = "sohu.signals"

///|
/// 旧作者字段：name/photo
pub const SOHU_EXT_AUTHOR : String = "sohu.author"

///|
/// envelope 级元数据（根级字段 + info 除 comments 外的全部字段 + 键序）
pub const SOHU_EXT_DOC : String = "sohu.doc"

///|
/// 导入时跳过的原始条目（空文本/非对象/c 缺失），保留原始序位供导出合并回放
pub const SOHU_EXT_SKIPPED : String = "sohu.skipped"

///|
/// 内嵌载体字段名（per-item）
pub const SOHU_DAN_ANY_FIELD : String = @dan_any.DAN_ANY_KEY

///|
/// 有损标记值
pub const SOHU_LOSSY_FLAG : String = @dan_any.LOSSY

///|
pub type DanAnyDecodeResult = @dan_any.DanAnyDecodeResult

///|
pub fn decode_dan_any(input : String) -> DanAnyDecodeResult {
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
